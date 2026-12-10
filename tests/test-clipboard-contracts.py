"""Verify private clipboard-pin storage through the command interface."""

import hashlib
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SOURCE = Path(__file__).resolve().parents[1] / "modules/desktop/hyprland/shell/scripts/clipboard-operations.py"
PAYLOAD = b"Private clipboard entry"


class ClipboardContracts(unittest.TestCase):
    """Exercise the pin command without using the user's clipboard."""

    def setUp(self):
        """Isolate clipboard history, retained data, and external commands."""
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        state = self.root / "state"
        state.mkdir()
        (state / "history-entry").write_bytes(PAYLOAD)
        cliphist = self.bin / "cliphist"
        cliphist.write_text(
            "#!/bin/sh\n"
            'case "$1" in\n'
            '  decode) [ "$2" = 42 ] || exit 2; cat "$XDG_STATE_HOME/history-entry" ;;\n'
            "  list) printf '42\\tPrivate clipboard entry\\n' ;;\n"
            '  delete) printf "delete\\n" >>"$XDG_STATE_HOME/actions"; '
            '[ "$FAKE_DELETE_FAIL" != 1 ] || exit 7; '
            'cat >"$XDG_STATE_HOME/deleted-ids" ;;\n'
            "  *) exit 2 ;;\n"
            "esac\n"
        )
        cliphist.chmod(0o755)
        wl_copy = self.bin / "wl-copy"
        wl_copy.write_text(
            "#!/bin/sh\n"
            'printf "copy\\n" >>"$XDG_STATE_HOME/actions"\n'
            "has_sensitive=; has_once=\n"
            "for argument do\n"
            '  [ "$argument" != "--sensitive" ] || has_sensitive=1\n'
            '  [ "$argument" != "--paste-once" ] || has_once=1\n'
            "done\n"
            '[ -n "$has_sensitive" ] && [ -n "$has_once" ] || exit 9\n'
            '[ "$FAKE_COPY_FAIL" != 1 ] || exit 8\n'
            'cat >"$XDG_STATE_HOME/clipboard-entry"\n'
        )
        wl_copy.chmod(0o755)
        self.env = {
            **os.environ,
            "HOME": str(self.root),
            "XDG_STATE_HOME": str(self.root / "state"),
            "PATH": str(self.bin) + os.pathsep + os.environ["PATH"],
        }

    def run_command(self, *arguments, env=None):
        """Invoke the production command with private state and bounded time."""
        return subprocess.run(
            [sys.executable, str(SOURCE), *arguments],
            env=env or self.env,
            capture_output=True,
            text=True,
            timeout=12,
        )

    def test_pin_roundtrip_has_private_permissions_and_scoped_removal(self):
        """Pins remain private and can only be removed by valid identity."""
        created = self.run_command("pin", "42", "TEXT")
        self.assertEqual(created.returncode, 0, created.stderr)
        directory = self.root / "state" / "desktop-shell" / "clipboard-pins"
        listing = self.run_command("list")
        self.assertEqual(listing.returncode, 0, listing.stderr)
        identifier = next(line.split("\t", 1)[0] for line in listing.stdout.splitlines() if line.startswith("pin:"))
        files = list(directory.iterdir())
        self.assertGreater(len(files), 0)
        self.assertEqual(directory.stat().st_mode & 0o777, 0o700)
        for file in files:
            self.assertEqual(file.stat().st_mode & 0o777, 0o600)
        self.assertIn(PAYLOAD, [file.read_bytes() for file in files])
        invalid = self.run_command("unpin", "pin:../../escape")
        self.assertNotEqual(invalid.returncode, 0)
        self.assertEqual(set(directory.iterdir()), set(files))
        removed = self.run_command("unpin", identifier)
        self.assertEqual(removed.returncode, 0, removed.stderr)
        self.assertEqual(list(directory.iterdir()), [])

    def test_expiry_removes_only_the_original_history_payload(self):
        """A reused native history ID must not authorize deletion of new content."""
        state = self.root / "state"
        entry = state / "history-entry"
        deleted = state / "deleted-ids"
        original_hash = hashlib.sha256(PAYLOAD).hexdigest()

        entry.write_bytes(b"A replacement for the same numeric ID")
        stale = self.run_command("expire-now", "42", original_hash)
        self.assertEqual(stale.returncode, 0, stale.stderr)
        self.assertFalse(deleted.exists())

        entry.write_bytes(PAYLOAD)
        unchanged = self.run_command("expire-now", "42", original_hash)
        self.assertEqual(unchanged.returncode, 0, unchanged.stderr)
        self.assertEqual(deleted.read_bytes(), b"42\n")

    def test_private_copy_exposes_sensitive_data_before_history_deletion(self):
        """Only a successful sensitive paste-once handoff permits deletion."""
        result = self.run_command("private-copy", "42", "TEXT")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.root / "state/clipboard-entry").read_bytes(), PAYLOAD)
        self.assertEqual((self.root / "state/deleted-ids").read_bytes(), b"42\n")
        self.assertEqual((self.root / "state/actions").read_text().splitlines(), ["copy", "delete"])

    def test_private_copy_failure_preserves_history(self):
        """A failing clipboard handoff must never destroy the original entry."""
        result = self.run_command("private-copy", "42", "TEXT", env={**self.env, "FAKE_COPY_FAIL": "1"})
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse((self.root / "state/deleted-ids").exists())
        self.assertFalse((self.root / "state/clipboard-entry").exists())
        self.assertEqual((self.root / "state/actions").read_text().splitlines(), ["copy"])

    def test_private_copy_reports_failed_cleanup_without_claiming_copy_failed(self):
        """When deletion fails after copying, expose that partial success distinctly."""
        result = self.run_command("private-copy", "42", "TEXT", env={**self.env, "FAKE_DELETE_FAIL": "1"})
        self.assertEqual(result.returncode, 3, result.stderr)
        self.assertIn("history removal failed", result.stderr)
        self.assertEqual((self.root / "state/clipboard-entry").read_bytes(), PAYLOAD)
        self.assertFalse((self.root / "state/deleted-ids").exists())

    def test_unrecognized_history_identifier_never_reaches_cliphist(self):
        """Reject malformed history identifiers before accessing native history."""
        result = self.run_command("pin", "../42", "TEXT")
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse((self.root / "state" / "desktop-shell" / "clipboard-pins").exists())


if __name__ == "__main__":
    unittest.main()
