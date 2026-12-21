#!/usr/bin/env python3
"""Resolve timed lyrics for a selected MPRIS recording without capturing audio."""

import argparse
import hashlib
import json
import os
import re
import tempfile
import time
import unicodedata
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode
from urllib.request import Request, urlopen
from xml.etree import ElementTree

import yaml

MAX_DOCUMENT = 512 * 1024
MAX_LINES = 2048
MISSING_TTL = 600
WORD_PARSER_VERSION = 1
STAMP = re.compile(r"[\[<](\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?[\]>]")
LINE_STAMP = re.compile(r"\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]")
WORD_STAMP = re.compile(r"<(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?>")
FEATURE = re.compile(r"\s+(?:feat\.?|ft\.?|featuring)\s+.*$", re.IGNORECASE)


def normalize(value):
    """Normalize metadata for conservative identity comparisons."""
    text = unicodedata.normalize("NFKC", str(value or "")).casefold()
    return " ".join(re.findall(r"\w+", FEATURE.sub("", text), re.UNICODE))


def text_direction(value):
    """Use the first strong Unicode bidi character, not the desktop locale."""
    for character in value:
        direction = unicodedata.bidirectional(character)
        if direction in ("R", "AL"):
            return "rtl"
        if direction == "L":
            return "ltr"
    return "ltr"


def tag_name(value):
    """Return a local XML element or attribute name without its namespace."""
    return value.rsplit("}", 1)[-1]


def ttml_seconds(value):
    """Read standard TTML clock and offset time expressions."""
    if not isinstance(value, str):
        return None
    raw = value.strip()
    if raw.endswith("ms"):
        try:
            return float(raw[:-2]) / 1000
        except ValueError:
            return None
    if raw.endswith("s"):
        try:
            return float(raw[:-1])
        except ValueError:
            return None
    components = raw.split(":")
    if len(components) not in (1, 2, 3):
        return None
    try:
        fields = [float(part) for part in components]
    except ValueError:
        return None
    if len(fields) > 1 and any(part >= 60 for part in fields[1:]):
        return None
    result = 0
    for field in fields:
        result = result * 60 + field
    return result if 0 <= result <= 36000 and result != float("inf") else None


def parse_ttml(document):
    """Read timed TTML paragraphs and inline spans using W3C time syntax.

    Inline AMLL/Apple-style translation and romanization roles are optional;
    unsupported extensions are not guessed from the lyric text.
    """
    if "<!DOCTYPE" in document.upper() or "<!ENTITY" in document.upper():
        return []
    try:
        root = ElementTree.fromstring(document)
    except ElementTree.ParseError:
        return []
    if tag_name(root.tag) != "tt":
        return []
    translations = {}
    romanizations = {}
    for group in root.iter():
        name = tag_name(group.tag)
        if name not in ("translation", "transliteration"):
            continue
        target = translations if name == "translation" else romanizations
        for item in group:
            if tag_name(item.tag) == "text" and item.get("for"):
                target[item.get("for")] = "".join(item.itertext()).strip()
    lines = []
    speakers = {}
    for element in root.iter():
        if tag_name(element.tag) != "p" or len(lines) >= MAX_LINES:
            continue
        start = ttml_seconds(element.get("begin"))
        if start is None:
            continue
        end = ttml_seconds(element.get("end"))
        if end is None:
            duration = ttml_seconds(element.get("dur"))
            end = start + duration if duration is not None else None
        segments = []
        words = []
        backgrounds = []
        translation = ""
        romanization = ""
        has_untimed_text = bool((element.text or "").strip())
        if has_untimed_text:
            segments.append(element.text)
        for child in element:
            role = next((value for key, value in child.attrib.items() if tag_name(key) == "role"), "")
            value = "".join(child.itertext())
            tail = child.tail if child.tail and "\n" not in child.tail else ""
            if role == "x-translation":
                translation = value.strip()
                continue
            if role in ("x-roman", "x-romanization"):
                romanization = value.strip()
                continue
            if role == "x-bg":
                # Keep the independent background-vocal timeline rather than
                # pretending that these words are the lead singer's syllables.
                background_text = "".join(
                    span.text or ""
                    for span in child.iter()
                    if not any(tag_name(key) == "role" and value in ("x-translation", "x-roman") for key, value in span.attrib.items())
                ).strip()
                if background_text:
                    backgrounds.append(
                        {
                            "text": background_text,
                            "at": ttml_seconds(child.get("begin")) or start,
                            "end": ttml_seconds(child.get("end")) or end,
                        }
                    )
                continue
            segment = value + tail
            segments.append(segment)
            onset = ttml_seconds(child.get("begin"))
            finish = ttml_seconds(child.get("end"))
            if onset is not None and finish is not None and finish >= onset and segment:
                words.append({"text": segment, "from": onset, "to": finish})
            elif segment.strip():
                has_untimed_text = True
        text = "".join(segments).strip()
        if not text:
            continue
        if has_untimed_text or normalize("".join(word["text"] for word in words)) != normalize(text):
            words = []
        key = next((value for attr, value in element.attrib.items() if tag_name(attr) == "key"), "")
        speaker = next((value for attr, value in element.attrib.items() if tag_name(attr) == "agent"), "")
        if speaker and speaker not in speakers:
            speakers[speaker] = len(speakers)
        lines.append(
            {
                "at": start,
                "end": end,
                "text": text,
                "words": words,
                "direction": text_direction(text),
                "translation": translation or translations.get(key, ""),
                "romanization": romanization or romanizations.get(key, ""),
                "speakerIndex": speakers.get(speaker, -1),
                "backgrounds": backgrounds,
            }
        )
    lines.sort(key=lambda item: item["at"])
    duet = len(speakers) > 1
    for index, line in enumerate(lines):
        if line["end"] is None or line["end"] <= line["at"]:
            line["end"] = lines[index + 1]["at"] if index + 1 < len(lines) else line["at"] + 4
        line["duet"] = duet
        for voice in line["backgrounds"]:
            if voice["end"] is None:
                voice["end"] = line["end"]
    return lines


def seconds(stamp):
    """Convert an LRC timestamp to seconds, rejecting invalid values."""
    minute, second, decimal = stamp.groups()
    if int(second) >= 60:
        raise ValueError("Invalid lyric timestamp")
    return int(minute) * 60 + int(second) + (int(decimal) / 10 ** len(decimal) if decimal else 0)


def valid_time(value):
    """Accept finite millisecond timestamps within the supported range."""
    return isinstance(value, (int, float)) and not isinstance(value, bool) and 0 <= value <= 36000000


def parse_lyricsfile(document):
    """Read timed lines and verified word segments from Lyricsfile YAML."""
    data = yaml.safe_load(document)
    if not isinstance(data, dict) or not isinstance(data.get("lines"), list):
        return []
    result = []
    for row in data["lines"][:MAX_LINES]:
        if not isinstance(row, dict) or not valid_time(row.get("start_ms")):
            continue
        start = row["start_ms"] / 1000
        end_ms = row.get("end_ms")
        end = end_ms / 1000 if valid_time(end_ms) and end_ms > row["start_ms"] else start + 3
        text = str(row.get("text") or "").strip()
        if not text:
            continue
        words = []
        items = row.get("words")
        if isinstance(items, list):
            for i, item in enumerate(items[:256]):
                if not isinstance(item, dict) or not valid_time(item.get("start_ms")):
                    continue
                onset = item["start_ms"] / 1000
                if onset < start - 0.5 or onset > end + 0.5:
                    continue
                finish = item.get("end_ms")
                if valid_time(finish):
                    finish /= 1000
                else:
                    finish = end
                    for future in items[i + 1 :]:
                        if isinstance(future, dict) and valid_time(future.get("start_ms")):
                            finish = future["start_ms"] / 1000
                            break
                if finish < onset:
                    continue
                segment = str(item.get("text") or "")
                if segment:
                    words.append({"text": segment, "from": onset, "to": finish})
        # Reject a corrupt word array rather than showing unrelated highlighted fragments.
        if words and normalize("".join(w["text"] for w in words)) != normalize(text):
            words = []
        result.append(
            {
                "at": start,
                "end": end,
                "text": text,
                "words": words,
                "direction": text_direction(text),
                "translation": str(row.get("translation") or ""),
                "romanization": str(row.get("romanization") or ""),
            }
        )
    return sorted(result, key=lambda row: row["at"])


def parse_lrc(document):
    """Parse line and enhanced-LRC word timestamps."""
    offset_match = re.search(r"\[offset:\s*([+-]?\d+)\s*\]", document, re.IGNORECASE)
    offset = int(offset_match.group(1)) / 1000 if offset_match else 0
    result = []
    for raw in document.splitlines():
        marks = list(LINE_STAMP.finditer(raw))
        if not marks:
            continue
        body = LINE_STAMP.sub("", raw)
        word_marks = list(WORD_STAMP.finditer(body))
        plain = WORD_STAMP.sub("", body).strip()
        if not plain:
            # Empty timestamped LRC rows explicitly signal a vocal break.
            # Preserve the break rather than holding the previous verse
            # highlighted until the next nonempty line begins.
            for mark in marks:
                try:
                    result.append({"at": max(0, seconds(mark) - offset), "text": "", "words": [], "silent": True})
                except ValueError:
                    continue
            if len(result) >= MAX_LINES:
                break
            continue
        for mark in marks:
            try:
                start = max(0, seconds(mark) - offset)
                words = []
                for index, word in enumerate(word_marks):
                    fragment = body[word.end() : word_marks[index + 1].start() if index + 1 < len(word_marks) else len(body)]
                    if not fragment:
                        continue
                    onset = max(0, seconds(word) - offset)
                    end = max(onset, seconds(word_marks[index + 1]) - offset) if index + 1 < len(word_marks) else None
                    words.append({"text": fragment, "from": onset, "to": end})
                if words and normalize("".join(w["text"] for w in words)) != normalize(plain):
                    words = []
                result.append({"at": start, "text": plain, "words": words, "direction": text_direction(plain)})
            except ValueError:
                continue
            if len(result) >= MAX_LINES:
                break
        if len(result) >= MAX_LINES:
            break
    result.sort(key=lambda row: row["at"])
    for index, row in enumerate(result):
        end = result[index + 1]["at"] if index + 1 < len(result) else row["at"] + 4
        row["end"] = max(row["at"], end)
        for word in row["words"]:
            if word["to"] is None:
                # No source end timestamp: fill at the exact word onset,
                # rather than stretching the last syllable over a long pause.
                word["to"] = word["from"]
    return result


def lyric_data(record):
    """Select the highest precision supported payload in a provider record."""
    document = record.get("lyricsfile")
    if isinstance(document, str) and len(document) <= MAX_DOCUMENT:
        try:
            lines = parse_lyricsfile(document)
            if lines:
                return lines, "word" if any(line["words"] for line in lines) else "line"
        except (ValueError, yaml.YAMLError, TypeError, OverflowError):
            pass
    document = record.get("syncedLyrics")
    if isinstance(document, str) and len(document) <= MAX_DOCUMENT:
        lines = parse_lrc(document)
        if any(line["text"] for line in lines):
            return lines, "word" if any(line["words"] for line in lines) else "line"
    document = record.get("plainLyrics")
    if isinstance(document, str) and len(document) <= MAX_DOCUMENT:
        lines = [{"text": text.strip(), "words": [], "direction": text_direction(text)} for text in document.splitlines() if text.strip()]
        if lines:
            return lines[:MAX_LINES], "plain"
    return [], ""


def candidate_score(item, title, artist, album, duration):
    """Reject mismatched recordings and prefer accurate album and duration matches."""
    name = normalize(item.get("trackName"))
    requested = normalize(title)
    if not name or name != requested:
        return None
    candidate_artists = normalize(item.get("artistName"))
    expected_artist = normalize(artist)
    if (
        not candidate_artists
        or not expected_artist
        or not (
            candidate_artists == expected_artist
            or candidate_artists.startswith(expected_artist + " ")
            or expected_artist.startswith(candidate_artists + " ")
        )
    ):
        return None
    recorded = item.get("duration")
    if duration > 0 and isinstance(recorded, (float, int)) and recorded > 0:
        delta = abs(duration - recorded)
        if delta > max(3, duration * 0.025):
            return None
    else:
        delta = 3
    record_album = normalize(item.get("albumName"))
    album_match = bool(album and record_album and normalize(album) == record_album)
    return (10 if album_match else 0) - delta


QUALITY_SCORES = {"word": 30, "line": 15, "plain": 1}


def choose_result(candidates, title, artist, album, duration):
    """Rank validated matches by synchronization quality and recording identity."""
    best = None
    instrumental = False
    for item in candidates[:100]:
        if not isinstance(item, dict):
            continue
        match_score = candidate_score(item, title, artist, album, duration)
        if match_score is None:
            continue
        if item.get("instrumental") is True:
            instrumental = True
            continue
        lines, quality = lyric_data(item)
        if not lines:
            continue
        score = QUALITY_SCORES[quality] + match_score
        if best is None or score > best[0]:
            best = (score, {"status": "ready", "source": "LRCLIB", "recordId": item.get("id", 0), "quality": quality, "lines": lines})
    return (
        best[1]
        if best
        else {
            "status": "instrumental" if instrumental else "unavailable",
            "source": "LRCLIB" if instrumental else "",
            "quality": "",
            "lines": [],
        }
    )


def metadata_quality(record):
    """Classify a metadata-only search result before fetching its lyrics."""
    if record.get("instrumental") is True:
        return "instrumental"
    if record.get("hasWordSync"):
        return "word"
    if record.get("hasSyncedLyrics") or record.get("hasLyricsfile"):
        return "line"
    if record.get("hasPlainLyrics"):
        return "plain"
    return "unavailable"


def rank_metadata(candidates, title, artist, album, duration):
    """Order metadata-only candidates by synchronization quality and recording identity."""
    ranked = []
    for position, item in enumerate(candidates[:100]):
        if not isinstance(item, dict):
            continue
        match_score = candidate_score(item, title, artist, album, duration)
        if match_score is None:
            continue
        score = QUALITY_SCORES.get(metadata_quality(item), 0) + match_score
        ranked.append((score, position, item))
    ranked.sort(key=lambda entry: (-entry[0], entry[1]))
    return [item for _, _, item in ranked]


def search_metadata(title, artist):
    """Query LRCLIB v2's metadata-only search with a bounded response."""
    url = "https://lrclib.net/api/v2/search?" + urlencode({"track_name": title, "artist_name": artist})
    request = Request(
        url, headers={"User-Agent": "desktop-shell/1.0 (https://github.com/joshan-kana/.files)", "Accept": "application/json"}
    )
    with urlopen(request, timeout=9) as response:
        if response.status != 200:
            raise URLError("Unexpected lyrics response")
        data = response.read(MAX_DOCUMENT + 1)
    if len(data) > MAX_DOCUMENT:
        raise ValueError("Oversized lyrics response")
    results = json.loads(data)
    if not isinstance(results, list):
        raise TypeError("Invalid lyrics response")
    return results


def search_candidates(title, artist, album, duration):
    """Use LRCLIB v2's metadata-only search for explicit user selection."""
    selected = []
    for record in search_metadata(title, artist)[:100]:
        if not isinstance(record, dict) or candidate_score(record, title, artist, album, duration) is None:
            continue
        identifier = record.get("id")
        if not isinstance(identifier, int) or isinstance(identifier, bool) or identifier <= 0:
            continue
        selected.append(
            {
                "id": identifier,
                "title": str(record.get("trackName") or ""),
                "artist": str(record.get("artistName") or ""),
                "album": str(record.get("albumName") or ""),
                "duration": record.get("duration") if isinstance(record.get("duration"), (int, float)) else 0,
                "quality": metadata_quality(record),
            }
        )
    return selected


def fetch_record(identifier):
    """Fetch a selected official LRCLIB record without additional providers."""
    url = f"https://lrclib.net/api/get/{identifier}"
    request = Request(
        url, headers={"User-Agent": "desktop-shell/1.0 (https://github.com/joshan-kana/.files)", "Accept": "application/json"}
    )
    with urlopen(request, timeout=9) as response:
        if response.status != 200:
            raise URLError("Unexpected lyrics response")
        data = response.read(MAX_DOCUMENT + 1)
    if len(data) > MAX_DOCUMENT:
        raise ValueError("Oversized lyrics response")
    record = json.loads(data)
    if not isinstance(record, dict):
        raise TypeError("Invalid lyrics record")
    return record


def fetch(title, artist, album, duration):
    """Fetch only matching records until a word-synced result is found."""
    ranked = rank_metadata(search_metadata(title, artist), title, artist, album, duration)
    records = []
    last_error = None
    for item in ranked[:3]:
        identifier = item.get("id")
        if not isinstance(identifier, int) or isinstance(identifier, bool) or identifier <= 0:
            continue
        try:
            record = fetch_record(identifier)
        except (HTTPError, URLError, TimeoutError, ValueError, TypeError, UnicodeError) as error:
            last_error = error
            continue
        records.append(record)
        lines, quality = lyric_data(record)
        if lines and quality == "word":
            break
    if not records and last_error is not None:
        raise last_error
    return records


def cache_path(title, artist, album, duration, record_id=0):
    """Derive a private cache filename without exposing track metadata in paths."""
    home = Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache"))
    key = json.dumps([normalize(title), normalize(artist), normalize(album), round(duration), record_id], ensure_ascii=False)
    return home / "desktop-shell" / "lyrics" / (hashlib.sha256(key.encode()).hexdigest() + ".json")


def load_cache(path):
    """Read reusable lyric records and expire negative search results."""
    try:
        if path.stat().st_size > MAX_DOCUMENT * 2:
            return None
        data = json.loads(path.read_text(encoding="utf-8"))
        if not isinstance(data, dict) or data.get("status") not in ("ready", "unavailable", "instrumental"):
            return None
        if data.get("quality") == "word" and data.get("_wordParserVersion") != WORD_PARSER_VERSION:
            return None
        data.pop("_wordParserVersion", None)
        if data["status"] in ("unavailable", "instrumental") and time.time() - path.stat().st_mtime >= MISSING_TTL:
            return None
        return data
    except (OSError, ValueError, TypeError):
        return None


def save_cache(path, response):
    """Atomically persist validated lyric results with private permissions."""
    try:
        path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
        with tempfile.NamedTemporaryFile("w", encoding="utf-8", dir=path.parent, prefix=".lyrics-", delete=False) as output:
            name = output.name
            os.chmod(name, 0o600)
            json.dump({"_wordParserVersion": WORD_PARSER_VERSION, **response}, output, ensure_ascii=False, separators=(",", ":"))
        os.replace(name, path)
    except OSError:
        # Rendering must not depend on a writable cache.
        pass


def resolve(args):
    """Prefer local and cached records before optional online lookup."""
    if not args.title.strip() or not args.artist.strip():
        return {"status": "unavailable", "source": "", "quality": "", "lines": []}
    if args.local:
        path = Path(args.local)
        for source in (path.with_suffix(".ttml"), path.with_suffix(".lyricsfile"), path):
            try:
                if source.stat().st_size > MAX_DOCUMENT:
                    continue
                content = source.read_text(encoding="utf-8")
                if source.suffix == ".ttml":
                    lines = parse_ttml(content)
                    quality = "word" if any(line["words"] for line in lines) else "line"
                elif source.suffix == ".lyricsfile":
                    lines, quality = lyric_data({"lyricsfile": content})
                else:
                    lines, quality = lyric_data({"syncedLyrics": content})
                if lines:
                    return {"status": "ready", "source": "Local", "quality": quality, "lines": lines}
            except (OSError, UnicodeError):
                pass
    if getattr(args, "candidates", False):
        if not args.online:
            return {"status": "unavailable", "candidates": []}
        try:
            return {"status": "ready", "candidates": search_candidates(args.title, args.artist, args.album, args.duration)}
        except (HTTPError, URLError, TimeoutError, ValueError, TypeError, UnicodeError) as error:
            return {"status": "error", "candidates": [], "message": type(error).__name__}
    record_id = getattr(args, "record_id", 0)
    target = cache_path(args.title, args.artist, args.album, args.duration, record_id)
    if not args.refresh or not args.online:
        cached = load_cache(target)
        if cached is not None:
            return cached
    if not args.online:
        return {"status": "unavailable", "source": "", "quality": "", "lines": []}
    try:
        candidates = [fetch_record(record_id)] if record_id > 0 else fetch(args.title, args.artist, args.album, args.duration)
        response = choose_result(candidates, args.title, args.artist, args.album, args.duration)
    except (HTTPError, URLError, TimeoutError, ValueError, TypeError, UnicodeError) as error:
        return {"status": "error", "source": "", "quality": "", "lines": [], "message": type(error).__name__}
    save_cache(target, response)
    return response


def main():
    """Resolve one song from command-line track metadata and print JSON."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--title", required=True)
    parser.add_argument("--artist", required=True)
    parser.add_argument("--album", default="")
    parser.add_argument("--duration", type=float, default=0)
    parser.add_argument("--local", default="")
    parser.add_argument("--online", action="store_true")
    parser.add_argument("--refresh", action="store_true")
    parser.add_argument("--candidates", action="store_true")
    parser.add_argument("--record-id", type=int, default=0)
    args = parser.parse_args()
    if args.record_id < 0:
        parser.error("--record-id must be a positive LRCLIB ID")
    print(json.dumps(resolve(args), ensure_ascii=False, separators=(",", ":")))


if __name__ == "__main__":
    main()
