"""Test capture/export behavior without touching a real Wayland clipboard."""

import os
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPTS = ROOT / "modules/desktop/hyprland/shell/scripts"


class CaptureTests(unittest.TestCase):
    """Verify screenshot export against controlled native commands."""

    def setUp(self):
        """Create isolated capture, clipboard, and notification destinations."""
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.runtime = self.root / "runtime"
        self.runtime.mkdir()
        self.shots = self.root / "screenshots"
        self.snapshot = self.runtime / "desktop-shell-capture-abcdefgh.png"
        self.snapshot.write_bytes(b"ORIGINAL FRAME")
        binaries = self.root / "bin"
        binaries.mkdir()
        stubs = {
            "desktop-shell-capture-locations": 'if [ "${TEST_LOCATIONS_FAIL:-0}" = 1 ]; then exit 1; fi\nprintf "%s\\n" "$TEST_SHOTS"',
            "magick": 'if [ "$1" = identify ]; then printf "20 20\\n"; exit; fi\n[ "${TEST_MAGICK_FAIL:-0}" != 1 ] || exit 7\nfor arg do output="$arg"; done\nif [ "$output" = png:- ]; then printf "CROPPED PNG"; else printf "EXPORTED FILE" > "$output"; fi',
            "wl-copy": '[ "${TEST_COPY_FAIL:-0}" != 1 ] || exit 8\ncat > "$TEST_CLIPBOARD"',
            "notify-send": 'printf "notify %s\\n" "$*" >> "$TEST_ACTIONS"',
            "systemd-run": 'printf "systemd-run %s\\n" "$*" >> "$TEST_ACTIONS"',
            "desktop-shell-markup": 'printf "markup %s\\n" "$*" >> "$TEST_ACTIONS"',
        }
        for name, body in stubs.items():
            path = binaries / name
            path.write_text("#!/bin/sh\n" + body + "\n")
            path.chmod(0o755)
        self.environment = dict(
            os.environ,
            PATH=str(binaries) + os.pathsep + os.environ["PATH"],
            XDG_RUNTIME_DIR=str(self.runtime),
            TEST_SHOTS=str(self.shots),
            TEST_CLIPBOARD=str(self.root / "clipboard"),
            TEST_ACTIONS=str(self.root / "actions"),
            DESKTOP_CAPTURE_DEFAULTS='{"imageFormat":"jpg","jpegQuality":95}',
            DESKTOP_CAPTURE_CONSTRAINTS='{"imageFormat":{"values":["png","jpg"]},"jpegQuality":{"values":[75,95]}}',
        )

    def capture(self, mode, **extra):
        """Execute the production capture script with the evaluated encoding interface."""
        return subprocess.run(
            [
                "bash",
                "-c",
                'source "$1"; source "$2" "${@:3}"',
                "_",
                str(SCRIPTS / "capture-encoding.sh"),
                str(SCRIPTS / "frozen-capture.sh"),
                mode,
                str(self.snapshot),
                "0",
                "0",
                "10",
                "10",
            ],
            env=dict(self.environment, **extra),
            capture_output=True,
            text=True,
            check=False,
        )

    def test_copy_only_updates_clipboard(self):
        """Copy exports lossless pixels without using the screenshots location."""
        result = self.capture("copy", TEST_LOCATIONS_FAIL="1")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.root / "clipboard").read_bytes(), b"CROPPED PNG")
        self.assertFalse(self.shots.exists())
        self.assertFalse(self.snapshot.exists())
        self.assertIn("Screenshot copied", (self.root / "actions").read_text())

    def test_copy_failure_preserves_snapshot_for_retry(self):
        """Failed encoding or clipboard delivery leaves the snapshot recoverable."""
        for failure in ("TEST_MAGICK_FAIL", "TEST_COPY_FAIL"):
            with self.subTest(failure=failure):
                result = self.capture("copy", **{failure: "1"})
                self.assertNotEqual(result.returncode, 0)
                self.assertTrue(self.snapshot.exists())
                self.assertFalse(self.shots.exists())

    def test_save_and_markup_keep_saved_capture_contract(self):
        """Save and markup still produce persistent, notified image files."""
        result = self.capture("save")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(len(list(self.shots.glob("Screenshot-*.jpg"))), 1)
        self.assertFalse(self.snapshot.exists())
        self.assertIn("systemd-run", (self.root / "actions").read_text())

        self.snapshot.write_bytes(b"ORIGINAL FRAME")
        result = self.capture("annotate")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(len(list(self.shots.glob("Screenshot-*.png"))), 1)
        self.assertIn("markup", (self.root / "actions").read_text())


if __name__ == "__main__":
    unittest.main()
