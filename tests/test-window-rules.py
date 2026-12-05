"""Native Hyprland Lua per-application rule generation and transaction tests."""

import importlib.util
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

SOURCE = Path(__file__).resolve().parents[1] / "modules/desktop/hyprland/shell/scripts/window-rules.py"
spec = importlib.util.spec_from_file_location("window_rules_under_test", SOURCE)
module = importlib.util.module_from_spec(spec)
with mock.patch.dict(os.environ, {"XDG_RUNTIME_DIR": tempfile.gettempdir()}):
    spec.loader.exec_module(module)


class WindowRulesTests(unittest.TestCase):
    """Keep rule generation bounded, native and reversible."""

    def setUp(self):
        """Create a private generated-rule file for each test."""
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        folder = Path(self.tmp.name)
        self.config = folder / "desktop-window-rules.lua"
        self.root_patch = mock.patch.object(module, "ROOT", folder)
        self.config_patch = mock.patch.object(module, "CONFIG", self.config)
        self.root_patch.start()
        self.config_patch.start()
        self.addCleanup(self.root_patch.stop)
        self.addCleanup(self.config_patch.stop)

    def test_legal_native_lua_rule_fields(self):
        """Write a deterministic, exact-class rule in Hyprland's Lua syntax."""
        fields = {"float": True, "no_screen_share": True, "workspace": "3", "size": [800, 640], "monitor": "DP-1", "opacity": 0.75}
        module.write({"com.example.App": fields})
        contents = self.config.read_text()
        self.assertIn('class = "^com[.]example[.]App$"', contents)
        self.assertIn("no_screen_share = true", contents)
        self.assertIn('workspace = "3"', contents)
        self.assertIn("size = { 800, 640 }", contents)
        self.assertIn('monitor = "DP-1"', contents)
        self.assertIn('opacity = "0.75"', contents)
        self.assertEqual(module.read(), {"com.example.App": fields})
        self.assertEqual(self.config.stat().st_mode & 0o777, 0o600)

    def test_reject_unmanaged_or_corrupt_rules_and_injection(self):
        """Never overwrite hand-written rules or execute untrusted Lua text."""
        self.config.write_text("hl.window_rule({match={class='.*'},float=true})")
        with self.assertRaises(ValueError):
            module.read()
        self.config.unlink()
        for name in ("all.*", '"; os.execute("rm")', "quickshell"):
            with self.assertRaises(ValueError):
                module.render(name, {"float": True})
        with self.assertRaises(ValueError):
            module.render("firefox", {"exec": "shutdown"})
        with self.assertRaises(ValueError):
            module.render("firefox", {"size": [3, 5]})

    def test_set_reset_and_failed_reload_restore(self):
        """Restore exactly the previous rule when the compositor rejects a change."""
        with mock.patch.object(module, "native", return_value=""):
            module.update("firefox", "no_screen_share", "true")
        self.assertTrue(module.read()["firefox"]["no_screen_share"])
        before = self.config.read_bytes()
        with mock.patch.object(module, "native", side_effect=["", "invalid hyprland rule", ""]), self.assertRaises(ValueError):
            module.update("firefox", "workspace", "5")
        self.assertEqual(self.config.read_bytes(), before)
        with mock.patch.object(module, "native", return_value=""):
            module.update("firefox", "reset", "default")
        self.assertEqual(module.read(), {})


if __name__ == "__main__":
    unittest.main()
