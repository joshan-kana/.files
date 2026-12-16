"""Protect the command palette's indexed filesystem boundaries."""

import contextlib
import importlib.util
import json
import os
import sqlite3
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

SOURCE = Path(__file__).resolve().parents[1] / "modules/desktop/hyprland/shell/scripts/palette-search.py"


class PaletteIndexContracts(unittest.TestCase):
    """Check the production indexer against isolated user-selected directories."""

    def test_hidden_and_external_entries_are_never_searchable(self):
        """Index explicit files, but exclude private, hidden, and symlinked entries."""
        with tempfile.TemporaryDirectory() as directory:
            home = Path(directory) / "home"
            selected = home / "chosen"
            selected.mkdir(parents=True)
            public = selected / "visible-notes.txt"
            public.write_text("ordinary text")
            private = selected / ".vault"
            private.mkdir()
            (private / "secret-credential.txt").write_text("do not index")
            ssh = selected / ".ssh"
            ssh.mkdir()
            (ssh / "private-key.txt").write_text("do not index")
            outside = home / "outside"
            outside.mkdir()
            (outside / "outside-notes.txt").write_text("not selected")
            (selected / "external-link").symlink_to(outside / "outside-notes.txt")

            runtime = home / "config" / "desktop-shell" / "runtime.json"
            runtime.parent.mkdir(parents=True)
            runtime.write_text(json.dumps({"palette": {"fileRoots": [str(selected)]}}))
            env = {
                **os.environ,
                "HOME": str(home),
                "XDG_CONFIG_HOME": str(home / "config"),
                "XDG_CACHE_HOME": str(home / "cache"),
                "XDG_DATA_HOME": str(home / "data"),
                "DESKTOP_SHELL_RUNTIME": str(runtime),
            }

            def run(*args):
                """Invoke the real index and query commands without user data."""
                result = subprocess.run(
                    [sys.executable, str(SOURCE), *args],
                    env=env,
                    capture_output=True,
                    text=True,
                    timeout=15,
                )
                self.assertEqual(result.returncode, 0, result.stderr)
                return result.stdout

            run("index")
            allowed = json.loads(run("search", "visible-notes.txt"))
            self.assertEqual([result["path"] for result in allowed], [str(public)])
            for query in ("secret-credential", "private-key", "external-link", "outside-notes"):
                with self.subTest(query=query):
                    self.assertEqual(json.loads(run("search", query)), [])

    def test_search_roots_never_index_or_preview_private_directories(self):
        """Configured traversal and symlink ancestors cannot bypass private exclusions."""
        with tempfile.TemporaryDirectory() as directory:
            home = Path(directory) / "home"
            selected = home / "Documents"
            selected.mkdir(parents=True)
            public = selected / "visible-public-note.txt"
            public.write_text("public")
            private = home / ".ssh"
            nested = private / "inside"
            nested.mkdir(parents=True)
            secret = nested / "private-hidden-note.txt"
            secret.write_text("private")
            (home / "shortcut").symlink_to(private, target_is_directory=True)

            runtime = home / ".config/desktop-shell/runtime.json"
            runtime.parent.mkdir(parents=True)
            runtime.write_text(
                json.dumps(
                    {
                        "palette": {
                            "fileRoots": [
                                "Documents",
                                "Documents/../.ssh",
                                ".ssh",
                                "shortcut/inside",
                            ]
                        }
                    }
                )
            )
            env = {
                **os.environ,
                "HOME": str(home),
                "XDG_CONFIG_HOME": str(home / ".config"),
                "XDG_CACHE_HOME": str(home / "cache"),
                "XDG_DATA_HOME": str(home / "data"),
                "DESKTOP_SHELL_RUNTIME": str(runtime),
            }
            with patch.dict(os.environ, env), patch("pathlib.Path.home", return_value=home):
                spec = importlib.util.spec_from_file_location("palette_private_roots", SOURCE)
                indexer = importlib.util.module_from_spec(spec)
                spec.loader.exec_module(indexer)
                indexer.index()

                self.assertEqual([item["path"] for item in indexer.query("visible-public-note")], [str(public)])
                self.assertEqual(indexer.query("private-hidden-note"), [])
                self.assertIsNone(indexer.preview_indexed_file(str(secret)))

    def test_incremental_changes_respect_the_same_global_limit_as_a_clean_scan(self):
        """Directory events must not evade the file cap or strand emptied slots."""
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory) / "selected"
            root.mkdir()
            first = root / "first"
            second = root / "second"
            first.mkdir()
            second.mkdir()
            for index in range(4):
                (first / f"a-{index}.txt").write_text("a")
                (second / f"b-{index}.txt").write_text("b")

            spec = importlib.util.spec_from_file_location("palette_contract", SOURCE)
            indexer = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(indexer)
            indexer.BASE = Path(directory) / "cache"
            indexer.DB = indexer.BASE / "search.sqlite3"

            with (
                patch.object(indexer, "MAX_ITEMS", 5),
                patch.object(indexer, "search_roots", return_value=[root]),
                patch.object(indexer, "bookmarks", return_value=iter(())),
            ):
                indexer.index()

                def indexed_files():
                    with contextlib.closing(sqlite3.connect(indexer.DB)) as connection:
                        return {path for (path,) in connection.execute("SELECT path FROM items WHERE kind != 2 ORDER BY path")}

                initial = indexed_files()
                self.assertEqual(len(initial), 5)
                # Repeated partial rescan events must preserve the cap.
                indexer.update_changed_files([first], [root], {first})
                indexer.update_changed_files([second], [root], {second})
                self.assertEqual(indexed_files(), initial)

                # Saturation should not permanently exclude later entries
                # when one of the selected files is removed.
                removed = next(Path(path) for path in sorted(initial) if path.endswith(".txt"))
                removed.unlink()
                indexer.update_changed_files([removed], [root])
                self.assertEqual(len(indexed_files()), 5)

                incremental = indexed_files()
                indexer.index()
                self.assertEqual(incremental, indexed_files())

    def test_unreadable_browser_candidate_does_not_abort_discovery(self):
        """An inaccessible application's profile is skipped, not fatal."""
        spec = importlib.util.spec_from_file_location("palette_unreadable", SOURCE)
        indexer = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(indexer)
        with tempfile.TemporaryDirectory() as directory:
            home = Path(directory)
            blocked = home / "unreadable"
            blocked.mkdir()
            allowed = home / "browser"
            (allowed / "Default").mkdir(parents=True)
            (allowed / "Default/Bookmarks").write_text('{"roots": {}}')

            original_glob = Path.glob

            def guarded_glob(path, pattern):
                if path == blocked:
                    raise PermissionError("Profile directory inaccessible")
                return original_glob(path, pattern)

            with (
                patch("pathlib.Path.home", return_value=home),
                patch.object(Path, "glob", guarded_glob),
            ):
                self.assertIn(allowed, list(indexer.browser_profile_roots()))


if __name__ == "__main__":
    unittest.main()
