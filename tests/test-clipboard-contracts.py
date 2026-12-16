"""Verify private clipboard-pin storage through the command interface."""

import fcntl
import hashlib
import importlib.util
import io
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

SOURCE = Path(__file__).resolve().parents[1] / "modules/desktop/hyprland/shell/scripts/clipboard-operations.py"
PAYLOAD = b"Private clipboard entry"


class ClipboardContracts(unittest.TestCase):
    """Exercise clipboard operations without touching the live selection."""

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
            '  decode) [ "$2" = 42 ] || exit 2; '
            '[ "$FAKE_DECODE_FAIL" != 1 ] || exit 7; '
            'cat "$XDG_STATE_HOME/history-entry" ;;\n'
            "  list) printf '42\\tPrivate clipboard entry\\n' ;;\n"
            '  wipe) printf "wipe\\n" >>"$XDG_STATE_HOME/actions" ;;\n'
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

    def test_copy_keeps_existing_selection_when_history_decode_fails(self):
        """Missing or corrupt history never clears the previously offered content."""
        current = self.root / "state/clipboard-entry"
        current.write_bytes(b"Still-pasteable previous selection")
        actions = self.root / "state/actions"

        for identifier, env in (
            ("999999999", self.env),
            ("42", {**self.env, "FAKE_DECODE_FAIL": "1"}),
        ):
            failed = self.run_command("copy", identifier, env=env)
            self.assertNotEqual(failed.returncode, 0)
            self.assertEqual(current.read_bytes(), b"Still-pasteable previous selection")
            self.assertFalse(actions.exists())

        copied = self.run_command("copy", "42")
        self.assertEqual(copied.returncode, 0, copied.stderr)
        self.assertEqual(current.read_bytes(), PAYLOAD)
        self.assertEqual(actions.read_text().splitlines(), ["copy"])

    def test_bulk_clear_keeps_pins_unless_explicitly_requested(self):
        """Clearing history and deleting all pinned data are distinct operations."""
        self.assertEqual(self.run_command("pin", "42", "TEXT").returncode, 0)
        folder = self.root / "state/desktop-shell/clipboard-pins"
        self.assertEqual(self.run_command("wipe").returncode, 0)
        self.assertEqual(len(list(folder.glob("*.bin"))), 1)
        self.assertEqual(self.run_command("wipe-all").returncode, 0)
        self.assertEqual(list(folder.iterdir()), [])
        self.assertEqual((self.root / "state/actions").read_text().splitlines(), ["wipe", "wipe"])

    def test_decode_above_payload_ceiling_never_replaces_selection(self):
        """Reject oversize entries before copying them to the Wayland clipboard."""
        existing = self.root / "state/clipboard-entry"
        existing.write_bytes(b"previous value")
        (self.root / "state/history-entry").write_bytes(b"x" * (8 * 1024 * 1024 + 1))
        result = self.run_command("copy", "42")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(existing.read_bytes(), b"previous value")
        self.assertFalse((self.root / "state/actions").exists())

    def test_listing_pins_does_not_read_the_payload(self):
        """The list is metadata-only; actual copy still verifies integrity."""
        created = self.run_command("pin", "42", "TEXT")
        self.assertEqual(created.returncode, 0, created.stderr)
        folder = self.root / "state/desktop-shell/clipboard-pins"
        binary = next(folder.glob("*.bin"))
        binary.write_bytes(b"corrupt after saving")
        listing = self.run_command("list")
        self.assertEqual(listing.returncode, 0, listing.stderr)
        self.assertIn("pin:", listing.stdout)
        identifier = next(line.split("\t", 1)[0] for line in listing.stdout.splitlines() if line.startswith("pin:"))
        copied = self.run_command("copy", identifier)
        self.assertNotEqual(copied.returncode, 0)

    def test_old_sensitive_copy_timer_cannot_clear_a_newer_identical_copy(self):
        """Only the most recently scheduled copy can expire the selection."""
        source = SOURCE.with_name("clipboard-privacy.py")
        spec = importlib.util.spec_from_file_location("clipboard_privacy_contract", source)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        mime = "text/plain;charset=utf-8"
        payload = b"same synthetic password"
        commands = []

        def assert_locked():
            with (module.expiry_directory() / "lock").open("rb") as contender, self.assertRaises(BlockingIOError):
                fcntl.flock(contender, fcntl.LOCK_EX | fcntl.LOCK_NB)

        def run(args, **kwargs):
            assert_locked()
            commands.append(args)

        def read_selection(mime):
            assert_locked()
            return hashlib.sha256(payload).hexdigest()

        with (
            patch.dict(os.environ, {"XDG_RUNTIME_DIR": str(self.root)}, clear=False),
            patch.object(sys, "stdin", io.TextIOWrapper(io.BytesIO(payload))),
            patch.object(module.subprocess, "run", side_effect=run),
            patch.object(module, "checked_selection", side_effect=read_selection),
        ):
            module.copy(mime)
            folder = module.expiry_directory()
            first = next(path.name for path in folder.glob("expiry-*"))
            sys.stdin.buffer.seek(0)
            module.copy(mime)
            second = (folder / "current").read_text()
            self.assertNotEqual(first, second)
            module.main(["clear", mime, first])
            self.assertFalse(any(command == ["wl-copy", "--clear"] for command in commands))
            module.main(["clear", mime, second])
            self.assertEqual(sum(command == ["wl-copy", "--clear"] for command in commands), 1)

    def test_unsupported_binary_pins_are_rejected_before_storage(self):
        """A caller cannot retain an item without a supported restore format."""
        rejected = self.run_command("pin", "42", "BINARY")
        self.assertNotEqual(rejected.returncode, 0)
        self.assertFalse((self.root / "state/desktop-shell/clipboard-pins").exists())

    def test_unrecognized_history_identifier_never_reaches_cliphist(self):
        """Reject malformed history identifiers before accessing native history."""
        result = self.run_command("pin", "../42", "TEXT")
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse((self.root / "state" / "desktop-shell" / "clipboard-pins").exists())


if __name__ == "__main__":
    unittest.main()
