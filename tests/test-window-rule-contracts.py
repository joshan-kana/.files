"""Native window-rule serialization and rollback contracts."""

import importlib.util
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

os.environ.setdefault("XDG_RUNTIME_DIR", tempfile.gettempdir())
SOURCE = Path(__file__).resolve().parents[1] / "modules/desktop/hyprland/shell/scripts/window-rules.py"
spec = importlib.util.spec_from_file_location("window_rules", SOURCE)
rules = importlib.util.module_from_spec(spec)
spec.loader.exec_module(rules)


class WindowRuleContracts(unittest.TestCase):
    """Check private window-rule state and rejection handling."""

    def setUp(self):
        """Isolate generated rules from the desktop's real configuration."""
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        root = Path(directory.name)
        self.config = root / "desktop-window-rules.lua"
        for name, value in (("ROOT", root), ("CONFIG", self.config)):
            patcher = patch.object(rules, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)

    def test_generated_rule_is_private_and_roundtrips(self):
        """Generated configuration is private and can be read back."""
        rules.write({"com.example.Player": {"no_screen_share": True, "workspace": "3"}})
        self.assertEqual(self.config.stat().st_mode & 0o777, 0o600)
        self.assertEqual(rules.read(), {"com.example.Player": {"no_screen_share": True, "workspace": "3"}})

    def test_arbitrary_lua_and_unmanaged_files_are_rejected(self):
        """Reject untrusted native rules and unowned configuration files."""
        for application in ('player"; os.execute("bad")', "a.*", "quickshell"):
            with self.subTest(application=application), self.assertRaises(ValueError):
                rules.render(application, {"float": True})
        self.config.write_text("hl.window_rule({ match = { class = '.*' } })")
        with self.assertRaises(ValueError):
            rules.read()

    def test_failed_reload_preserves_previous_configuration(self):
        """Restore the previous saved state after native configuration rejection."""
        with patch.object(rules, "native", return_value=""):
            rules.update("com.example.Player", "float", "true")
        before = self.config.read_bytes()
        with (
            patch.object(rules, "native", side_effect=["", "rejected native rule", ""]),
            self.assertRaisesRegex(ValueError, "rejected"),
        ):
            rules.update("com.example.Player", "workspace", "7")
        self.assertEqual(self.config.read_bytes(), before)
        self.assertEqual(rules.read(), {"com.example.Player": {"float": True}})


if __name__ == "__main__":
    unittest.main()
