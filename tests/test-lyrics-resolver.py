#!/usr/bin/env python3
"""Behavioral checks for automatic timed-lyrics resolution."""

import importlib.util
import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

SOURCE = Path(__file__).resolve().parents[1] / "modules/desktop/hyprland/shell/scripts/lyrics-resolve.py"
SPEC = importlib.util.spec_from_file_location("lyrics_resolver", SOURCE)
lyrics = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(lyrics)


class ResolverTests(unittest.TestCase):
    """Exercise the lyric parser, provider selection and cache policy."""

    def test_enhanced_lrc_keeps_real_word_timing(self):
        """Preserve actual enhanced-LRC word onsets and ending tags."""
        lines = lyrics.parse_lrc("[00:04.00]<00:04.00>Sing <00:04.45>together<00:05.10>")
        self.assertEqual(len(lines), 1)
        self.assertEqual(lines[0]["text"], "Sing together")
        self.assertEqual([item["from"] for item in lines[0]["words"]], [4, 4.45])
        self.assertEqual(lines[0]["words"][-1]["to"], 5.1)

    def test_empty_lrc_timestamp_silences_the_previous_line(self):
        """Preserve vocal pauses from explicit empty LRC timestamps."""
        lines = lyrics.parse_lrc("[00:02.00]Sing along\n[00:05.00]\n[00:09.00]Next verse")
        self.assertEqual([line["at"] for line in lines], [2, 5, 9])
        self.assertTrue(lines[1]["silent"])
        self.assertEqual(lines[1]["text"], "")
        self.assertEqual(lines[0]["end"], 5)
        self.assertEqual(lines[1]["end"], 9)
        self.assertEqual(lyrics.lyric_data({"syncedLyrics": "[00:02.00]"}), ([], ""))

    def test_line_lrc_is_not_automatically_word_timed(self):
        """Keep ordinary LRC lines without invented per-word timing."""
        lines = lyrics.parse_lrc("[00:03.15]Original words\n[00:07.00]Next verse")
        self.assertEqual(len(lines), 2)
        self.assertEqual(lines[0]["words"], [])
        self.assertAlmostEqual(lines[0]["end"], 7)

    def test_lyricsfile_parses_precise_word_milliseconds(self):
        """Resolve word onset and ending times from Lyricsfile milliseconds."""
        document = """version: '1.0'
lines:
- text: Sing together
  start_ms: 4000
  end_ms: 5200
  words:
  - text: 'Sing '
    start_ms: 4000
  - text: together
    start_ms: 4450
"""
        lines = lyrics.parse_lyricsfile(document)
        self.assertEqual(lines[0]["text"], "Sing together")
        self.assertEqual(lines[0]["words"][0]["to"], 4.45)
        self.assertEqual(lines[0]["words"][-1]["to"], 5.2)

    def test_corrupt_word_text_does_not_gain_false_word_timing(self):
        """Fall back when a purported word stream conflicts with its line."""
        document = """lines:
- text: The correct verse
  start_ms: 3000
  words:
  - text: Wrong phrase
    start_ms: 3000
"""
        self.assertEqual(lyrics.parse_lyricsfile(document)[0]["words"], [])

    def test_ttml_parses_real_word_timing_and_optional_translation(self):
        """Parse timed TTML segments and separate source-provided translations."""
        document = """<tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata"
        xmlns:itunes="http://music.apple.com/lyric-ttml-internal">
          <body><div><p begin="00:04.000" end="00:06.000" itunes:key="L1">
            <span begin="00:04.000" end="00:04.500">Hello </span>
            <span begin="00:04.500" end="00:06.000">world</span>
            <span ttm:role="x-translation">Bonjour le monde</span>
          </p></div></body>
        </tt>"""
        lines = lyrics.parse_ttml(document)
        self.assertEqual(len(lines), 1)
        self.assertEqual(lines[0]["text"], "Hello world")
        self.assertEqual(lines[0]["translation"], "Bonjour le monde")
        self.assertEqual(len(lines[0]["words"]), 2)
        self.assertEqual(lines[0]["words"][1]["from"], 4.5)

    def test_ttml_does_not_invent_word_timestamps_and_rejects_dtd(self):
        """Keep untimed TTML lines honest and reject entity declarations."""
        document = """<tt xmlns="http://www.w3.org/ns/ttml">
        <body><div><p begin="2s" end="4s">An untimed span <span>text</span></p></div></body></tt>"""
        lines = lyrics.parse_ttml(document)
        self.assertEqual(lines[0]["text"], "An untimed span text")
        self.assertEqual(lines[0]["words"], [])
        self.assertEqual(lyrics.parse_ttml("<!DOCTYPE tt [<!ENTITY foo 'x'>]><tt/>"), [])

    def test_ttml_preserves_duets_and_independent_background_voice(self):
        """Separate duet speakers and backing vocals from lead timing."""
        document = """<tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata">
          <body><div>
            <p begin="1s" end="2s" ttm:agent="v1"><span begin="1s" end="2s">Lead</span></p>
            <p begin="3s" end="4s" ttm:agent="v2"><span begin="3s" end="4s">Reply</span>
              <span ttm:role="x-bg" begin="3.5s" end="4s">
                <span begin="3.5s" end="4s">Harmony</span>
                <span ttm:role="x-translation">Translation</span>
              </span>
            </p>
          </div></body>
        </tt>"""
        lines = lyrics.parse_ttml(document)
        self.assertEqual([line["speakerIndex"] for line in lines], [0, 1])
        self.assertTrue(all(line["duet"] for line in lines))
        self.assertEqual(lines[1]["text"], "Reply")
        self.assertEqual(lines[1]["backgrounds"][0]["text"], "Harmony")
        self.assertEqual(lines[1]["backgrounds"][0]["at"], 3.5)

    def test_instrumental_is_distinct_from_missing_lyrics(self):
        """Distinguish instrumental recordings from missing lyric matches."""
        candidate = {"trackName": "Instrumental", "artistName": "Composer", "duration": 120, "instrumental": True}
        self.assertEqual(lyrics.choose_result([candidate], "Instrumental", "Composer", "", 120)["status"], "instrumental")
        self.assertEqual(lyrics.choose_result([], "Instrumental", "Composer", "", 120)["status"], "unavailable")

    def test_direction_uses_unicode_bidi_not_system_locale(self):
        """Find direction from lyric text rather than environment locale."""
        self.assertEqual(lyrics.text_direction("موسيقى"), "rtl")
        self.assertEqual(lyrics.text_direction("Hello עולם"), "ltr")

    def test_wrong_recording_or_artist_is_rejected(self):
        """Require artist, title and duration compatibility."""
        record = {"trackName": "Original", "artistName": "Artist", "albumName": "Album", "duration": 200}
        self.assertIsNone(lyrics.candidate_score(record, "Original", "Other Artist", "Album", 200))
        self.assertIsNone(lyrics.candidate_score(record, "Original", "Artist", "Album", 240))
        self.assertIsNone(lyrics.candidate_score(record, "Original (Live)", "Artist", "Album", 200))

    def test_word_timed_lyrics_win_over_line_only_candidates(self):
        """Prefer real word timing over equivalent line-only records."""
        line = {
            "trackName": "Original",
            "artistName": "Artist",
            "albumName": "Album",
            "duration": 200,
            "syncedLyrics": "[00:01.00]Sing together",
        }
        words = {
            **line,
            "lyricsfile": """lines:
- text: Sing together
  start_ms: 1000
  end_ms: 2000
  words:
  - text: 'Sing '
    start_ms: 1000
  - text: together
    start_ms: 1500
""",
        }
        selected = lyrics.choose_result([line, words], "Original", "Artist", "Album", 200)
        self.assertEqual(selected["quality"], "word")

    def test_local_sidecar_works_offline_and_cache_is_private(self):
        """Use sidecar lyrics without contacting providers or creating cache files."""
        with tempfile.TemporaryDirectory() as directory:
            audio = Path(directory) / "track.lrc"
            audio.write_text("[00:01.00]Original words", encoding="utf-8")
            args = type(
                "Args",
                (),
                {
                    "title": "Original",
                    "artist": "Artist",
                    "album": "Album",
                    "duration": 200,
                    "local": str(audio),
                    "online": False,
                    "refresh": False,
                },
            )()
            with patch.dict(os.environ, {"XDG_CACHE_HOME": directory}):
                result = lyrics.resolve(args)
                self.assertEqual(result["source"], "Local")
                self.assertEqual(result["quality"], "line")
                self.assertEqual(list(Path(directory).glob("desktop-shell/lyrics/*.json")), [])

    def test_cache_avoids_repeated_online_lookup(self):
        """Reuse validated lyrics and keep the saved file private."""
        with tempfile.TemporaryDirectory() as directory:
            args = type(
                "Args",
                (),
                {"title": "Original", "artist": "Artist", "album": "Album", "duration": 200, "local": "", "online": True, "refresh": False},
            )()
            payload = [
                {
                    "trackName": "Original",
                    "artistName": "Artist",
                    "albumName": "Album",
                    "duration": 200,
                    "syncedLyrics": "[00:01.00]Original words",
                }
            ]
            with patch.dict(os.environ, {"XDG_CACHE_HOME": directory}), patch.object(lyrics, "fetch", return_value=payload) as query:
                self.assertEqual(lyrics.resolve(args)["status"], "ready")
                self.assertEqual(lyrics.resolve(args)["status"], "ready")
                self.assertEqual(query.call_count, 1)
                cache = list(Path(directory).glob("desktop-shell/lyrics/*.json"))
                self.assertEqual(len(cache), 1)
                self.assertEqual(cache[0].stat().st_mode & 0o777, 0o600)
                self.assertEqual(json.loads(cache[0].read_text())["quality"], "line")

    def test_source_choices_use_metadata_only_search_and_recording_match(self):
        """Fetch candidate metadata and reject mismatched recordings."""
        candidates = [
            {"id": 18, "trackName": "Original", "artistName": "Artist", "albumName": "Album", "duration": 200, "hasWordSync": True},
            {"id": 19, "trackName": "Original", "artistName": "Other", "albumName": "Album", "duration": 200},
            {"id": 20, "trackName": "Original", "artistName": "Artist", "albumName": "Live", "duration": 250},
        ]
        with patch.object(lyrics, "urlopen") as open_url:
            response = open_url.return_value.__enter__.return_value
            response.status = 200
            response.read.return_value = json.dumps(candidates).encode()
            result = lyrics.search_candidates("Original", "Artist", "Album", 200)
        self.assertEqual([item["id"] for item in result], [18])
        self.assertEqual(result[0]["quality"], "word")
        self.assertIn("/api/v2/search?", open_url.call_args.args[0].full_url)

    def test_selected_lyric_record_cannot_reuse_other_recording_cache(self):
        """Scope selected lyrics to their explicit record identifier."""
        with tempfile.TemporaryDirectory() as directory:
            args = type(
                "Args",
                (),
                {
                    "title": "Original",
                    "artist": "Artist",
                    "album": "Album",
                    "duration": 200,
                    "local": "",
                    "online": True,
                    "refresh": False,
                    "record_id": 77,
                    "candidates": False,
                },
            )()
            selected = {
                "id": 77,
                "trackName": "Original",
                "artistName": "Artist",
                "albumName": "Album",
                "duration": 200,
                "syncedLyrics": "[00:01.00]Original words",
            }
            with (
                patch.dict(os.environ, {"XDG_CACHE_HOME": directory}),
                patch.object(lyrics, "fetch_record", return_value=selected) as record,
                patch.object(lyrics, "fetch") as search,
            ):
                self.assertEqual(lyrics.resolve(args)["recordId"], 77)
                self.assertEqual(lyrics.resolve(args)["recordId"], 77)
                self.assertEqual(record.call_count, 1)
                search.assert_not_called()
                self.assertNotEqual(
                    lyrics.cache_path("Original", "Artist", "Album", 200, 77),
                    lyrics.cache_path("Original", "Artist", "Album", 200),
                )

    def test_source_candidates_never_query_network_when_online_is_disabled(self):
        """Never consult the provider when online lookup is disabled."""
        args = type(
            "Args",
            (),
            {
                "title": "Original",
                "artist": "Artist",
                "album": "Album",
                "duration": 200,
                "local": "",
                "online": False,
                "refresh": False,
                "candidates": True,
            },
        )()
        with patch.object(lyrics, "search_candidates") as search:
            self.assertEqual(lyrics.resolve(args)["candidates"], [])
            search.assert_not_called()

    def test_offline_refresh_preserves_cached_record_instead_of_erasing_lyrics(self):
        """Refresh a local cache without attempting a disabled network query."""
        with tempfile.TemporaryDirectory() as directory:
            args = type(
                "Args",
                (),
                {
                    "title": "Recording",
                    "artist": "Artist",
                    "album": "Album",
                    "duration": 180,
                    "local": "",
                    "online": False,
                    "refresh": True,
                },
            )()
            with patch.dict(os.environ, {"XDG_CACHE_HOME": directory}):
                target = lyrics.cache_path("Recording", "Artist", "Album", 180)
                cached = {"status": "ready", "source": "LRCLIB", "quality": "line", "lines": [{"text": "Known verse", "at": 1}]}
                lyrics.save_cache(target, cached)
                with patch.object(lyrics, "fetch") as fetch:
                    self.assertEqual(lyrics.resolve(args), cached)
                    fetch.assert_not_called()

    def test_provider_failure_does_not_poison_cache(self):
        """Avoid caching temporary network failures as missing lyrics."""
        with tempfile.TemporaryDirectory() as directory:
            args = type(
                "Args",
                (),
                {"title": "Original", "artist": "Artist", "album": "Album", "duration": 200, "local": "", "online": True, "refresh": False},
            )()
            with patch.dict(os.environ, {"XDG_CACHE_HOME": directory}), patch.object(lyrics, "fetch", side_effect=TimeoutError):
                self.assertEqual(lyrics.resolve(args)["status"], "error")
                self.assertEqual(list(Path(directory).glob("desktop-shell/lyrics/*.json")), [])


if __name__ == "__main__":
    unittest.main()
