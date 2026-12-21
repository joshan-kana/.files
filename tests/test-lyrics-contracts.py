"""Timed lyric parsing and recording-identity contracts."""

import importlib.util
import unittest
from pathlib import Path
from unittest import mock
from urllib.error import HTTPError

SOURCE = Path(__file__).resolve().parents[1] / "modules/desktop/hyprland/shell/scripts/lyrics-resolve.py"
spec = importlib.util.spec_from_file_location("lyrics_resolve", SOURCE)
lyrics = importlib.util.module_from_spec(spec)
spec.loader.exec_module(lyrics)


class LyricsContracts(unittest.TestCase):
    """Check the timing and identity of parsed lyric records."""

    def test_enhanced_lrc_preserves_timestamps_and_silence(self):
        """Preserve explicit word timing and vocal breaks."""
        source = "[00:02.00]<00:02.00>First <00:02.40>phrase<00:02.85>\n[00:04.00]\n[00:06.00]After the break"
        lines = lyrics.parse_lrc(source)
        self.assertEqual([entry["at"] for entry in lines], [2, 4, 6])
        self.assertEqual(lines[0]["text"], "First phrase")
        self.assertEqual([word["from"] for word in lines[0]["words"]], [2, 2.4])
        self.assertEqual(lines[0]["words"][-1]["to"], 2.85)
        self.assertTrue(lines[1]["silent"])
        self.assertEqual(lines[1]["text"], "")

    def test_plain_lrc_does_not_invent_word_timing(self):
        """Never synthesize per-word timestamps for ordinary LRC."""
        lines = lyrics.parse_lrc("[00:01.15]One untimed sentence\n[00:04.00]Another")
        self.assertEqual(lines[0]["at"], 1.15)
        self.assertEqual(lines[0]["words"], [])

    def test_ttml_preserves_explicit_word_boundaries(self):
        """Preserve source-provided TTML span timing."""
        source = (
            '<tt xmlns="http://www.w3.org/ns/ttml"><body><div>'
            '<p begin="1s" end="3s">'
            '<span begin="1s" end="2s">Hello </span>'
            '<span begin="2s" end="3s">world</span>'
            "</p></div></body></tt>"
        )
        lines = lyrics.parse_ttml(source)
        self.assertEqual(len(lines), 1)
        self.assertEqual(lines[0]["text"], "Hello world")
        self.assertEqual([(word["from"], word["to"]) for word in lines[0]["words"]], [(1, 2), (2, 3)])

    def test_ttml_rejects_entities_and_unmarked_words(self):
        """Reject XML entities and avoid fabricated word timing."""
        self.assertEqual(lyrics.parse_ttml("<!DOCTYPE tt [<!ENTITY secret 'leak'>]><tt/>"), [])
        source = '<tt xmlns="http://www.w3.org/ns/ttml"><body><div><p begin="2s" end="4s">Plain line</p></div></body></tt>'
        self.assertEqual(lyrics.parse_ttml(source)[0]["words"], [])

    def test_unrelated_recordings_are_not_substituted(self):
        """Reject records whose identity or duration does not match."""
        record = {"trackName": "Song", "artistName": "Singer", "albumName": "Album", "duration": 180}
        self.assertIsNone(lyrics.candidate_score(record, "Song", "Another Singer", "Album", 180))
        self.assertIsNone(lyrics.candidate_score(record, "Song", "Singer", "Album", 230))
        self.assertIsNone(lyrics.candidate_score(record, "Song (Live)", "Singer", "Album", 180))

    def test_metadata_ranking_prefers_word_sync_and_album_match(self):
        """Rank metadata-only candidates without downloading their lyric payloads."""
        records = [
            {
                "id": 1,
                "trackName": "Humble",
                "artistName": "Kendrick Lamar",
                "albumName": "Compilation",
                "duration": 177,
                "hasSyncedLyrics": True,
            },
            {"id": 2, "trackName": "Humble", "artistName": "Kendrick Lamar", "albumName": "DAMN.", "duration": 177, "hasWordSync": True},
            {"id": 3, "trackName": "Humble", "artistName": "Someone Else", "albumName": "DAMN.", "duration": 177, "hasWordSync": True},
            {"id": 4, "trackName": "Humble.", "artistName": "Kendrick Lamar", "albumName": "DAMN.", "duration": 177, "hasWordSync": True},
        ]
        ranked = lyrics.rank_metadata(records, "HUMBLE.", "Kendrick Lamar", "DAMN.", 177)
        self.assertEqual([record["id"] for record in ranked], [2, 4, 1])

    def test_fetch_uses_metadata_search_and_bounded_record_fetches(self):
        """Avoid downloading full lyrics for every search result."""
        metadata = [
            {"id": index, "trackName": "Humble", "artistName": "Kendrick Lamar", "albumName": "DAMN.", "duration": 177, "hasWordSync": True}
            for index in range(1, 6)
        ]
        fetched = []

        def record(identifier):
            fetched.append(identifier)
            return {"id": identifier}

        with (
            mock.patch.object(lyrics, "search_metadata", return_value=metadata),
            mock.patch.object(lyrics, "fetch_record", side_effect=record),
        ):
            records = lyrics.fetch("Humble", "Kendrick Lamar", "DAMN.", 177)

        self.assertEqual(fetched, [1, 2, 3])
        self.assertEqual([item["id"] for item in records], [1, 2, 3])

    def test_fetch_skips_unavailable_candidates(self):
        """Continue to later candidates when one record fetch fails."""
        metadata = [
            {"id": 1, "trackName": "Humble", "artistName": "Kendrick Lamar", "albumName": "DAMN.", "duration": 177, "hasWordSync": True},
            {"id": 2, "trackName": "Humble", "artistName": "Kendrick Lamar", "albumName": "DAMN.", "duration": 177, "hasWordSync": True},
        ]

        def record(identifier):
            if identifier == 1:
                raise HTTPError("https://lrclib.net/api/get/1", 404, "Not Found", {}, None)
            return {"id": identifier, "syncedLyrics": "[00:01.00]One line"}

        with (
            mock.patch.object(lyrics, "search_metadata", return_value=metadata),
            mock.patch.object(lyrics, "fetch_record", side_effect=record),
        ):
            records = lyrics.fetch("Humble", "Kendrick Lamar", "DAMN.", 177)

        self.assertEqual([item["id"] for item in records], [2])

    def test_fetch_surfaces_error_when_all_candidates_fail(self):
        """Report an error only when every record fetch failed."""
        metadata = [
            {"id": 1, "trackName": "Humble", "artistName": "Kendrick Lamar", "albumName": "DAMN.", "duration": 177, "hasWordSync": True},
        ]

        def record(_identifier):
            raise HTTPError("https://lrclib.net/api/get/1", 503, "Unavailable", {}, None)

        with (
            mock.patch.object(lyrics, "search_metadata", return_value=metadata),
            mock.patch.object(lyrics, "fetch_record", side_effect=record),
            self.assertRaises(HTTPError),
        ):
            lyrics.fetch("Humble", "Kendrick Lamar", "DAMN.", 177)

    def test_fetch_stops_after_word_synced_record(self):
        """Stop fetching once the best available word-synced lyrics are found."""
        metadata = [
            {"id": index, "trackName": "Humble", "artistName": "Kendrick Lamar", "albumName": "DAMN.", "duration": 177, "hasWordSync": True}
            for index in range(1, 4)
        ]
        fetched = []

        def record(identifier):
            fetched.append(identifier)
            return {"id": identifier, "syncedLyrics": "[00:01.00]<00:01.00>One <00:01.40>line"}

        with (
            mock.patch.object(lyrics, "search_metadata", return_value=metadata),
            mock.patch.object(lyrics, "fetch_record", side_effect=record),
        ):
            records = lyrics.fetch("Humble", "Kendrick Lamar", "DAMN.", 177)

        self.assertEqual(fetched, [1])
        self.assertEqual([item["id"] for item in records], [1])


if __name__ == "__main__":
    unittest.main()
