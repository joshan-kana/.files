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

import yaml

MAX_DOCUMENT = 512 * 1024
MAX_LINES = 2048
MISSING_TTL = 600
STAMP = re.compile(r"[\[<](\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?[\]>]")
LINE_STAMP = re.compile(r"\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]")
WORD_STAMP = re.compile(r"<(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?>")
FEATURE = re.compile(r"\s+(?:feat\.?|ft\.?|featuring)\s+.*$", re.IGNORECASE)


def normalize(value):
    """Normalize metadata for conservative identity comparisons."""
    text = unicodedata.normalize("NFKC", str(value or "")).casefold()
    return " ".join(re.findall(r"\w+", FEATURE.sub("", text), re.UNICODE))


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
        result.append({"at": start, "end": end, "text": text, "words": words})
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
                result.append({"at": start, "text": plain, "words": words})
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
                word["to"] = row["end"]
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
        if lines:
            return lines, "word" if any(line["words"] for line in lines) else "line"
    document = record.get("plainLyrics")
    if isinstance(document, str) and len(document) <= MAX_DOCUMENT:
        lines = [{"text": text.strip(), "words": []} for text in document.splitlines() if text.strip()]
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


def choose_result(candidates, title, artist, album, duration):
    """Rank validated matches by synchronization quality and recording identity."""
    best = None
    for item in candidates[:100]:
        if not isinstance(item, dict):
            continue
        match_score = candidate_score(item, title, artist, album, duration)
        if match_score is None:
            continue
        lines, quality = lyric_data(item)
        if not lines:
            continue
        score = {"word": 30, "line": 15, "plain": 1}[quality] + match_score
        if best is None or score > best[0]:
            best = (score, {"status": "ready", "source": "LRCLIB", "quality": quality, "lines": lines})
    return best[1] if best else {"status": "unavailable", "source": "", "quality": "", "lines": []}


def fetch(title, artist):
    """Query LRCLIB's documented search endpoint with bounded response size."""
    url = "https://lrclib.net/api/search?" + urlencode({"track_name": title, "artist_name": artist})
    request = Request(
        url, headers={"User-Agent": "desktop-shell/1.0 (https://github.com/joshan-kana/.files)", "Accept": "application/json"}
    )
    with urlopen(request, timeout=9) as response:
        if response.status != 200:
            raise URLError("Unexpected lyrics response")
        data = response.read(MAX_DOCUMENT + 1)
    if len(data) > MAX_DOCUMENT:
        raise ValueError("Oversized lyrics response")
    records = json.loads(data)
    if not isinstance(records, list):
        raise TypeError("Invalid lyrics response")
    return records


def cache_path(title, artist, album, duration):
    """Derive a private cache filename without exposing track metadata in paths."""
    home = Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache"))
    key = json.dumps([normalize(title), normalize(artist), normalize(album), round(duration)], ensure_ascii=False)
    return home / "desktop-shell" / "lyrics" / (hashlib.sha256(key.encode()).hexdigest() + ".json")


def load_cache(path):
    """Read usable lyric records and expire negative search results."""
    try:
        if path.stat().st_size > MAX_DOCUMENT * 2:
            return None
        data = json.loads(path.read_text(encoding="utf-8"))
        if not isinstance(data, dict) or data.get("status") not in ("ready", "unavailable"):
            return None
        if data["status"] == "unavailable" and time.time() - path.stat().st_mtime >= MISSING_TTL:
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
            json.dump(response, output, ensure_ascii=False, separators=(",", ":"))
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
        for source in (path.with_suffix(".lyricsfile"), path):
            try:
                if source.stat().st_size > MAX_DOCUMENT:
                    continue
                content = source.read_text(encoding="utf-8")
                lines, quality = (
                    lyric_data({"lyricsfile": content}) if source.suffix == ".lyricsfile" else lyric_data({"syncedLyrics": content})
                )
                if lines:
                    return {"status": "ready", "source": "Local", "quality": quality, "lines": lines}
            except (OSError, UnicodeError):
                pass
    target = cache_path(args.title, args.artist, args.album, args.duration)
    if not args.refresh:
        cached = load_cache(target)
        if cached is not None:
            return cached
    if not args.online:
        return {"status": "unavailable", "source": "", "quality": "", "lines": []}
    try:
        response = choose_result(fetch(args.title, args.artist), args.title, args.artist, args.album, args.duration)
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
    args = parser.parse_args()
    print(json.dumps(resolve(args), ensure_ascii=False, separators=(",", ":")))


if __name__ == "__main__":
    main()
