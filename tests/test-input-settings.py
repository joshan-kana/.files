"""Native compositor input preferences, validation, rollback and session zoom."""

import importlib.util
import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

SOURCE = Path(__file__).resolve().parents[1] / "modules/desktop/hyprland/shell/scripts/input-settings.py"
with mock.patch.dict(os.environ, {"XDG_RUNTIME_DIR": tempfile.gettempdir()}):
    spec = importlib.util.spec_from_file_location("native_input_settings", SOURCE)
    inputs = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(inputs)


class InputSettingsTests(unittest.TestCase):
    """Never allow invalid values to run compositor Lua or mutate declared defaults."""

    def setUp(self):
        """Isolate every test from the actual runtime configuration."""
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.path = Path(self.tmp.name) / "desktop-input.lua"
        patch = mock.patch.object(inputs, "CONFIG", self.path)
        patch.start()
        self.addCleanup(patch.stop)

    def test_native_structure_and_private_roundtrip(self):
        """Render deterministic, limited Lua with private file permissions."""
        values = {"sensitivity": 0.25, "tap_to_click": True, "natural_scroll": False, "repeat_rate": 40, "workspace_swipe_distance": 350}
        rendered = inputs.render(values)
        self.assertIn("touchpad = { natural_scroll = false, tap_to_click = true }", rendered)
        self.assertIn("workspace_swipe_distance = 350", rendered)
        inputs.write(values)
        self.assertEqual(inputs.read(), values)
        self.assertEqual(self.path.stat().st_mode & 0o777, 0o600)
        inputs.write({})
        self.assertFalse(self.path.exists())

    def test_reject_unmanaged_code_and_invalid_values(self):
        """Reject malicious values, unowned files and symlink redirects."""
        for key, value in (
            ("sensitivity", 4),
            ("repeat_rate", 3.14),
            ("natural_scroll", "true"),
            ("accel_profile", 'adaptive"; os.execute("bad")'),
            ("unexpected", 1),
            ("workspace_swipe_distance", -1),
        ):
            with self.assertRaises(ValueError):
                inputs.render({key: value})
        self.path.write_text("hl.config({ input = { sensitivity = 1 } })")
        with self.assertRaises(ValueError):
            inputs.read()
        self.path.unlink()
        self.path.symlink_to(SOURCE)
        with self.assertRaises(ValueError):
            inputs.read()

    def test_verified_native_update_and_failed_reload_restore(self):
        """Apply only confirmed native changes and roll back failed reloads."""
        with mock.patch.object(inputs, "native", return_value=""), mock.patch.object(inputs, "option", return_value=0.45):
            inputs.edit("sensitivity", "0.45")
        self.assertEqual(inputs.read(), {"sensitivity": 0.45})
        before = self.path.read_bytes()
        with mock.patch.object(inputs, "native", side_effect=["ok", "Compositor error", "ok"]), self.assertRaises(RuntimeError):
            inputs.edit("repeat_rate", "55")
        self.assertEqual(self.path.read_bytes(), before)
        with mock.patch.object(inputs, "native", return_value=""):
            inputs.reset()
        self.assertFalse(self.path.exists())

    def test_scoped_restore_preserves_sibling_overrides(self):
        """Resetting one input field must not discard unrelated user values."""
        effective = {"sensitivity": 0.45, "repeat_rate": 44}
        with (
            mock.patch.object(inputs, "native", return_value=""),
            mock.patch.object(inputs, "option", side_effect=lambda key: effective[key]),
        ):
            inputs.edit("sensitivity", "0.45")
            inputs.edit("repeat_rate", "44")
            inputs.edit("sensitivity", "default")
        self.assertEqual(inputs.read(), {"repeat_rate": 44})

    def test_exact_zoom_accepts_in_range_fractional_values(self):
        """The editable centre readback can set exact values between the step keys."""
        with mock.patch.object(
            inputs,
            "native",
            side_effect=[
                json.dumps({"float": 1.0}),
                "ok",
                json.dumps({"float": 1.37}),
            ],
        ):
            inputs.zoom("1.37")

    def test_session_magnification_requires_hardware_readback(self):
        """Verify live compositor zoom and reject invalid or unconfirmed edits."""
        samples = [json.dumps({"float": 1.0}), "ok", json.dumps({"float": 2.0})]
        with mock.patch.object(inputs, "native", side_effect=samples) as run:
            inputs.zoom("2")
            self.assertEqual(run.call_args_list[1].args[0:2], ("hyprctl", "eval"))
        for invalid in ("0", "100", "nan", "inf"):
            with self.assertRaises(ValueError):
                inputs.zoom(invalid)
        with (
            mock.patch.object(inputs, "native", side_effect=[json.dumps({"float": 1.0}), "ok", json.dumps({"float": 1.0}), "ok"]),
            self.assertRaises(RuntimeError),
        ):
            inputs.zoom("2")


if __name__ == "__main__":
    unittest.main()
