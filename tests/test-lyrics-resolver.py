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
