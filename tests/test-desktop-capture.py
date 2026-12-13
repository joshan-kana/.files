"""Exercise screenshot export with actual pixels and isolated external services."""

import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parents[1] / "modules/desktop/hyprland/shell/scripts"
CROPPED_PIXELS = bytes((255, 0, 0, 0, 255, 0, 0, 0, 255, 255, 255, 0))


class CaptureTests(unittest.TestCase):
    """Verify observable exports without accessing the user's clipboard or files."""

    def setUp(self):
        """Prepare an asymmetric image and stubs for external side effects."""
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.runtime = self.root / "runtime"
        self.runtime.mkdir()
        self.shots = self.root / "screenshots"
        self.snapshot = self.runtime / "desktop-shell-capture-abcdefgh.png"
        subprocess.run(
            [
                "magick",
                "-size",
                "4x4",
                "xc:red",
                "-fill",
                "lime",
                "-draw",
                "rectangle 2,0 3,1",
                "-fill",
                "blue",
                "-draw",
                "rectangle 0,2 1,3",
                "-fill",
                "yellow",
                "-draw",
                "rectangle 2,2 3,3",
                "PNG24:" + str(self.snapshot),
            ],
            check=True,
            capture_output=True,
        )
        bin_dir = self.root / "bin"
        bin_dir.mkdir()
        stubs = {
            "desktop-shell-capture-locations": 'if [ "${TEST_LOCATIONS_FAIL:-0}" = 1 ]; then exit 1; fi\nprintf "%s\\n" "$TEST_SHOTS"',
            "wl-copy": 'printf "%s\\n" "$*" > "$TEST_MIME"\n[ "${TEST_COPY_FAIL:-0}" != 1 ] || exit 8\ncat > "$TEST_CLIPBOARD"',
            "notify-send": 'printf "notify %s\\n" "$*" >> "$TEST_ACTIONS"',
            "systemd-run": 'printf "systemd-run %s\\n" "$*" >> "$TEST_ACTIONS"',
            "desktop-shell-markup": 'printf "markup %s\\n" "$*" >> "$TEST_ACTIONS"',
        }
        for name, body in stubs.items():
            command = bin_dir / name
            command.write_text("#!/bin/sh\n" + body + "\n")
            command.chmod(0o755)
        self.environment = dict(
            os.environ,
            PATH=str(bin_dir) + os.pathsep + os.environ["PATH"],
            XDG_RUNTIME_DIR=str(self.runtime),
            TEST_SHOTS=str(self.shots),
            TEST_CLIPBOARD=str(self.root / "clipboard.png"),
            TEST_MIME=str(self.root / "mime"),
            TEST_ACTIONS=str(self.root / "actions"),
            DESKTOP_CAPTURE_DEFAULTS='{"imageFormat":"jpg","jpegQuality":95}',
            DESKTOP_CAPTURE_CONSTRAINTS='{"imageFormat":{"values":["png","jpg"]},"jpegQuality":{"values":[75,95]}}',
        )

    def capture(self, mode, **environment):
        """Run the installed script's executable source with its encoding inputs."""
        return subprocess.run(
            [
                "bash",
                "-e",
                "-u",
                "-o",
                "pipefail",
                "-c",
                'source "$1"; source "$2" "${@:3}"',
                "_",
                str(SCRIPTS / "capture-encoding.sh"),
                str(SCRIPTS / "frozen-capture.sh"),
                mode,
                str(self.snapshot),
                "1",
                "1",
                "2",
                "2",
            ],
            env=dict(self.environment, **environment),
            capture_output=True,
            text=True,
            timeout=10,
        )

    def image_pixels(self, file):
        """Decode the completed file to independent dimensions and RGB pixels."""
        identity = subprocess.check_output(["magick", str(file), "-format", "%m %w %h", "info:"], text=True)
        raw = subprocess.check_output(["magick", str(file), "-depth", "8", "rgb:-"])
        return identity, raw

    def test_copy_exports_only_selected_pixels_with_correct_mime(self):
        """Clipboard-only PNG contains the requested region and no saved image."""
        result = self.capture("copy", TEST_LOCATIONS_FAIL="1")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.root / "mime").read_text().strip(), "--type image/png")
        self.assertEqual(self.image_pixels(self.root / "clipboard.png"), ("PNG 2 2", CROPPED_PIXELS))
        self.assertFalse(self.shots.exists())
        self.assertFalse(self.snapshot.exists())
        self.assertIn("Screenshot copied", (self.root / "actions").read_text())
        self.assertNotIn("systemd-run", (self.root / "actions").read_text())

    def test_failed_copy_preserves_source_and_never_saves(self):
        """Clipboard failure and invalid source pixels preserve the frozen snapshot."""
        result = self.capture("copy", TEST_COPY_FAIL="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertTrue(self.snapshot.exists())
        self.assertFalse(self.shots.exists())
        self.assertFalse((self.root / "clipboard.png").exists())

        command = self.root / "bin/magick"
        command.write_text('#!/bin/sh\nif [ "$1" = identify ]; then exec "$REAL_MAGICK" "$@"; fi\nexit 7\n')
        command.chmod(0o755)
        result = self.capture("copy", REAL_MAGICK=shutil.which("magick"))
        self.assertNotEqual(result.returncode, 0)
        self.assertTrue(self.snapshot.exists())
        self.assertFalse(self.shots.exists())
        self.assertFalse((self.root / "actions").exists())

        self.snapshot.write_bytes(b"not an image")
        result = self.capture("copy")
        self.assertNotEqual(result.returncode, 0)
        self.assertTrue(self.snapshot.exists())
        self.assertFalse(self.shots.exists())

    def test_nondefault_save_encoding(self):
        """Non-default output format and JPEG quality remain configurable."""
        source = self.snapshot.read_bytes()
        result = self.capture(
            "save",
            DESKTOP_CAPTURE_DEFAULTS='{"imageFormat":"png","jpegQuality":75}',
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        saved = list(self.shots.glob("Screenshot-*.png"))
        self.assertEqual(len(saved), 1)
        self.assertEqual(self.image_pixels(saved[0]), ("PNG 2 2", CROPPED_PIXELS))

        self.snapshot.write_bytes(source)
        result = self.capture(
            "save",
            DESKTOP_CAPTURE_DEFAULTS='{"imageFormat":"jpg","jpegQuality":75}',
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        encoded = list(self.shots.glob("Screenshot-*.jpg"))
        self.assertEqual(len(encoded), 1)
        quality = subprocess.check_output(["magick", str(encoded[0]), "-format", "%Q", "info:"], text=True)
        self.assertEqual(quality, "75")

    def test_save_and_markup_persist_correct_image_formats(self):
        """Save uses configured JPEG while markup retains lossless pixels."""
        source = self.snapshot.read_bytes()
        result = self.capture("save")
        self.assertEqual(result.returncode, 0, result.stderr)
        saved = list(self.shots.glob("Screenshot-*.jpg"))
        self.assertEqual(len(saved), 1)
        dimensions, _pixels = self.image_pixels(saved[0])
        self.assertEqual(dimensions, "JPEG 2 2")
        self.assertIn("systemd-run", (self.root / "actions").read_text())
        self.assertFalse((self.root / "mime").exists())
        self.assertFalse(self.snapshot.exists())

        self.snapshot.write_bytes(source)
        result = self.capture("annotate")
        self.assertEqual(result.returncode, 0, result.stderr)
        marked = list(self.shots.glob("Screenshot-*.png"))
        self.assertEqual(len(marked), 1)
        self.assertEqual(self.image_pixels(marked[0]), ("PNG 2 2", CROPPED_PIXELS))
        self.assertIn(f"markup {marked[0]}", (self.root / "actions").read_text())


if __name__ == "__main__":
    unittest.main()
