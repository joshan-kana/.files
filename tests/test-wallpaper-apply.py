"""Exercise wallpaper restoration with and without a declared theme wallpaper."""

import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

SHELL = Path(__file__).resolve().parents[1] / "modules/desktop/hyprland/shell/scripts"


class WallpaperApplyContracts(unittest.TestCase):
    """Run the wallpaper service's production shell sources with isolated native commands."""

    def setUp(self):
        """Create isolated XDG paths and stub only the Wayland side effects."""
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.config = self.root / "config/desktop-shell"
        self.state = self.root / "state/desktop-shell/wallpapers"
        self.runtime = self.root / "run"
        self.commands = self.root / "bin"
        for directory in (self.config, self.state, self.runtime, self.commands):
            directory.mkdir(parents=True)

        (self.config / "runtime.json").write_text(json.dumps({"appearance": {"wallpaperResizeMode": "crop"}}))
        self.actions = self.root / "actions"
        self.script = self.root / "wallpaper-apply.sh"
        self.script.write_text(
            "#!/usr/bin/env bash\nset -euo pipefail\n"
            + (SHELL / "wallpaper-common.sh").read_text()
            + "\n"
            + (SHELL / "wallpaper-apply.sh").read_text()
        )
        for name, command in {
            "awww": (
                "#!/bin/sh\n"
                'if [ "$1" = query ]; then printf ": Virtual-1: 1920x1080\\n"; '
                'else printf "%s\\n" "$*" >> "$WALLPAPER_TEST_ACTIONS"; fi\n'
            ),
            "systemctl": '#!/bin/sh\nprintf "systemctl %s\\n" "$*" >> "$WALLPAPER_TEST_ACTIONS"\n',
        }.items():
            wrapper = self.commands / name
            wrapper.write_text(command)
            wrapper.chmod(0o755)

    def apply(self):
        """Execute the service sources with production Bash error handling."""
        env = {
            **os.environ,
            "HOME": str(self.root),
            "XDG_CONFIG_HOME": str(self.root / "config"),
            "XDG_STATE_HOME": str(self.root / "state"),
            "XDG_RUNTIME_DIR": str(self.runtime),
            "WALLPAPER_TEST_ACTIONS": str(self.actions),
            "PATH": str(self.commands) + os.pathsep + os.environ["PATH"],
        }
        return subprocess.run(
            ["bash", str(self.script)],
            env=env,
            capture_output=True,
            text=True,
            timeout=5,
        )

    def test_empty_theme_wallpaper_restores_saved_selection(self):
        """An optional empty default must not prevent the saved wallpaper from being applied."""
        (self.config / "theme.json").write_text(json.dumps({"wallpaper": ""}))
        selected = self.root / "selected.png"
        selected.touch()
        (self.state / "Virtual-1.wall").write_text(f"crop\n{selected}\n")

        result = self.apply()

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("img --outputs Virtual-1 --resize crop", self.actions.read_text())
        self.assertIn(str(selected), self.actions.read_text())

    def test_nonempty_default_still_applies(self):
        """A valid declared wallpaper remains the default for an uncovered output."""
        selected = self.root / "default.png"
        selected.touch()
        (self.config / "theme.json").write_text(json.dumps({"wallpaper": str(selected)}))

        result = self.apply()

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(str(selected), self.actions.read_text())

    def test_invalid_theme_wallpaper_rejects_before_painting(self):
        """Malformed data is an error, unlike a deliberately empty wallpaper."""
        (self.config / "theme.json").write_text(json.dumps({"wallpaper": 123}))

        result = self.apply()

        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(self.actions.exists())


if __name__ == "__main__":
    unittest.main()
