"""Protect the command palette's indexed filesystem boundaries."""

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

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


if __name__ == "__main__":
    unittest.main()
