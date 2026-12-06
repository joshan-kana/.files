"""Behavioural contracts for native input preferences and session zoom.

Use a synthetic compositor with its own declared defaults and readbacks.
Nothing depends on the developer's devices or the repository's active values.
"""

import importlib.util
import json
import os
import re
import tempfile
import unittest
from pathlib import Path
from unittest import mock

SOURCE = Path(__file__).resolve().parents[1] / "modules/desktop/hyprland/shell/scripts/input-settings.py"
with mock.patch.dict(os.environ, {"XDG_RUNTIME_DIR": tempfile.gettempdir()}):
    spec = importlib.util.spec_from_file_location("native_input_settings", SOURCE)
    inputs = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(inputs)


class Compositor:
    """Separate the declared baseline, active compositor and saved overrides."""

    def __init__(self, defaults):
        """Initialize independent native state and failure-injection controls."""
        self.defaults = defaults
        self.builtin = {"workspace_swipe_distance": 300}
        self.active = {}
        self.assigned = {}
        self.zoom = 1.0
        self.reloads = 0
        self.freeze_reload = False
        self.bad_readback = None
        self.bad_reload = False
        self.malformed_option = None
        self.malformed_zoom = False
        self.reload({})

    def declared(self, key):
        """Find the field in the synthetic declared configuration."""
        path, field = inputs.OPTIONS[key][:2]
        state = self.defaults
        for segment in (*path.split("."), field):
            if not isinstance(state, dict) or segment not in state:
                return self.builtin.get(key), False
            state = state[segment]
        return state, True

    def reload(self, overrides):
        """Rebuild effective state separately from persisted overrides."""
        if self.freeze_reload:
            return
        for key in inputs.OPTIONS:
            original, assigned = self.declared(key)
            self.active[key] = overrides.get(key, original)
            self.assigned[key] = key in overrides or assigned

    def native(self, *args):
        """Emulate typed Hyprland readbacks and explicit native commands."""
        if args[:3] == ("hyprctl", "getoption", "-j"):
            name = args[3]
            if name == "cursor:zoom_factor":
                return json.dumps({"float": None if self.malformed_zoom else self.zoom, "set": True})
            if name == self.malformed_option:
                return "null"
            key = next(key for key, (path, field, *_) in inputs.OPTIONS.items() if path.replace(".", ":") + ":" + field == name)
            kind = inputs.OPTIONS[key][2]
            attr = {"float": "float", "int": "int", "bool": "bool", "choice": "str"}[kind]
            value = None if self.bad_readback == key else self.active[key]
            return json.dumps({attr: value, "set": self.assigned[key]})
        if args == ("hyprctl", "reload", "config-only"):
            self.reloads += 1
            self.reload(inputs.read())
            return "error" if self.bad_reload else "ok"
        if args == ("hyprctl", "configerrors"):
            return "invalid" if self.bad_reload else ""
        if args == ("hyprctl", "-j", "devices"):
            return json.dumps({"mice": [{"name": "A synthetic pointer"}], "keyboards": [], "touchpads": []})
        if args[:3] == ("hyprctl", "eval", args[2]):
            match = re.search(r"zoom_factor = ([0-9.]+)", args[2])
            if match:
                self.zoom = float(match.group(1))
                return "ok"
        raise AssertionError(f"Unexpected native command: {args}")


class InputSettingsTests(unittest.TestCase):
    """Exercise input contracts through an independent synthetic compositor."""

    def setUp(self):
        """Isolate saved state and evaluated defaults per test."""
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        home = Path(self.directory.name)
        self.config = home / "desktop-input.lua"
        self.runtime = home / "runtime.json"
        # Deliberately unrelated to a developer host's live configuration.
        self.defaults = {
            "input": {
                "sensitivity": -0.24,
                "repeat_rate": 47,
                "repeat_delay": 360,
                "accel_profile": "adaptive",
                "touchpad": {
                    "natural_scroll": False,
                    "tap_to_click": False,
                    "scroll_factor": 1.15,
                },
            },
            "gestures": {},
        }
        self.runtime.write_text(json.dumps({"inputDefaults": self.defaults, "defaults": {"terminal": "synthetic"}}))
        self.compositor = Compositor(self.defaults)
        for attribute, value in (
            ("CONFIG", self.config),
            ("RUNTIME", self.runtime),
            ("native", self.compositor.native),
        ):
            patch = mock.patch.object(inputs, attribute, value)
            patch.start()
            self.addCleanup(patch.stop)

    def test_private_file_roundtrip_and_managed_code(self):
        """Persist only owned Lua and protect saved file permissions."""
        settings = {"sensitivity": 0.18, "tap_to_click": True, "repeat_rate": 63}
        inputs.write(settings)
        self.assertEqual(inputs.read(), settings)
        self.assertEqual(self.config.stat().st_mode & 0o777, 0o600)
        self.assertIn("touchpad = { tap_to_click = true }", inputs.render(settings))
        inputs.write({})
        self.assertFalse(self.config.exists())

    def test_rejects_unmanaged_code_symlinks_and_invalid_values(self):
        """Reject arbitrary Lua, symlinks and unsupported field values."""
        for key, value in (
            ("sensitivity", 4),
            ("repeat_rate", 3.14),
            ("tap_to_click", "false"),
            ("accel_profile", 'flat"; os.execute("bad")'),
            ("unknown", 1),
            ("scroll_factor", float("nan")),
        ):
            with self.assertRaises(ValueError):
                inputs.render({key: value})
        self.config.write_text("hl.config({ input = { sensitivity = 1 } })")
        with self.assertRaises(ValueError):
            inputs.read()
        self.config.unlink()
        self.config.symlink_to(SOURCE)
        with self.assertRaises(ValueError):
            inputs.read()

    def test_setting_inherited_value_is_a_noop(self):
        """Do not pin already-inherited values or perform a reload."""
        inputs.edit("sensitivity", json.dumps(self.defaults["input"]["sensitivity"]))
        inputs.edit("accel_profile", json.dumps(self.defaults["input"]["accel_profile"]))
        self.assertFalse(self.config.exists())
        self.assertEqual(self.compositor.reloads, 0)

    def test_updates_confirm_native_value_and_ignore_siblings(self):
        """Apply two independent changes and verify both native readbacks."""
        inputs.edit("sensitivity", "0.18")
        inputs.edit("repeat_rate", "63")
        self.assertEqual(inputs.read(), {"sensitivity": 0.18, "repeat_rate": 63})
        self.assertAlmostEqual(self.compositor.active["sensitivity"], 0.18)
        self.assertEqual(self.compositor.active["repeat_rate"], 63)

    def test_no_type_mismatch_can_escape_rollback(self):
        """Unreadable native values must always restore the saved file."""
        inputs.edit("sensitivity", "0.18")
        before = self.config.read_bytes()
        self.compositor.bad_readback = "repeat_rate"
        with self.assertRaises(ValueError):
            inputs.edit("repeat_rate", "63")
        self.assertEqual(self.config.read_bytes(), before)
        self.compositor.bad_readback = None

    def test_reload_error_rolls_back_saved_file(self):
        """Reject compositor reload errors without persisting a new override."""
        inputs.edit("sensitivity", "0.18")
        before = self.config.read_bytes()
        self.compositor.bad_reload = True
        with self.assertRaises(RuntimeError):
            inputs.edit("repeat_rate", "63")
        self.assertEqual(self.config.read_bytes(), before)

    def test_scoped_reset_checks_independent_declared_baseline(self):
        """Restore a single field while preserving unrelated explicit overrides."""
        inputs.edit("sensitivity", "0.18")
        inputs.edit("repeat_rate", "63")
        inputs.edit("sensitivity", "default")
        self.assertEqual(inputs.read(), {"repeat_rate": 63})
        self.assertAlmostEqual(self.compositor.active["sensitivity"], -0.24)

    def test_stale_native_reset_rolls_back_file(self):
        """Reject reset success when native state remains stale after reload."""
        inputs.edit("sensitivity", "0.18")
        previous = self.config.read_bytes()
        self.compositor.freeze_reload = True
        with self.assertRaises(RuntimeError):
            inputs.edit("sensitivity", "default")
        self.assertEqual(self.config.read_bytes(), previous)
        with self.assertRaises(RuntimeError):
            inputs.reset()
        self.assertEqual(self.config.read_bytes(), previous)

    def test_undeclared_native_option_must_be_unset(self):
        """Reset unconfigured fields only after Hyprland marks them unset."""
        inputs.edit("workspace_swipe_distance", "420")
        inputs.edit("workspace_swipe_distance", "default")
        self.assertFalse(self.config.exists())
        self.assertFalse(self.compositor.assigned["workspace_swipe_distance"])
        inputs.edit("workspace_swipe_distance", "420")
        self.compositor.freeze_reload = True
        with self.assertRaises(RuntimeError):
            inputs.edit("workspace_swipe_distance", "default")

    def test_no_default_baseline_fails_closed(self):
        """Missing evaluated configuration must not silently drop overrides."""
        inputs.edit("sensitivity", "0.18")
        previous = self.config.read_bytes()
        self.runtime.unlink()
        with self.assertRaises(OSError):
            inputs.reset()
        self.assertEqual(self.config.read_bytes(), previous)

    def test_runtime_input_defaults_missing_or_malformed_rolls_back(self):
        """Unrelated runtime data cannot substitute for declared input defaults."""
        inputs.edit("workspace_swipe_distance", "420")
        previous = self.config.read_bytes()
        for config in (
            {"defaults": {"terminal": "synthetic"}},
            {"inputDefaults": None},
            {"inputDefaults": {"input": {}, "gestures": []}},
        ):
            with self.subTest(config=config):
                self.runtime.write_text(json.dumps(config))
                with self.assertRaises((KeyError, ValueError)):
                    inputs.reset()
                self.assertEqual(self.config.read_bytes(), previous)

    def test_reset_rejects_native_reload_error_response(self):
        """The compositor's reload response must not report an error."""
        inputs.edit("sensitivity", "0.18")
        previous = self.config.read_bytes()
        original = self.compositor.native

        def native(*args):
            result = original(*args)
            if args == ("hyprctl", "reload", "config-only"):
                return "error: reload rejected"
            return result

        with mock.patch.object(inputs, "native", native), self.assertRaises(RuntimeError):
            inputs.reset()
        self.assertEqual(self.config.read_bytes(), previous)

    def test_status_returns_boundaries_and_hardware_without_guessing(self):
        """Read current hardware and constraints without using live host state."""
        snapshot = inputs.status()
        self.assertEqual(snapshot["values"]["sensitivity"], -0.24)
        self.assertEqual(snapshot["devices"]["mice"], ["A synthetic pointer"])
        self.assertEqual(snapshot["bounds"]["scroll_factor"], {"min": 0.1, "max": 3.0})
        self.assertEqual(snapshot["zoomBounds"], {"min": 1.0, "max": 10.0})
        self.compositor.bad_readback = "repeat_delay"
        self.assertIsNone(inputs.status()["values"]["repeat_delay"])

    def test_compositor_malformed_payloads_fail_closed(self):
        """Reject non-object native JSON and nonnumeric magnification readbacks."""
        self.compositor.malformed_option = "input:sensitivity"
        self.assertIsNone(inputs.status()["values"]["sensitivity"])
        with self.assertRaises(ValueError):
            inputs.edit("sensitivity", "0.18")
        self.assertEqual(inputs.read(), {})
        self.compositor.malformed_option = None
        self.compositor.malformed_zoom = True
        self.assertIsNone(inputs.status()["zoom"])
        with self.assertRaises(ValueError):
            inputs.zoom("1.7")

    def test_reset_tracks_a_changed_declarative_baseline(self):
        """Evaluate restore expectations against updated declarations, not fixtures."""
        inputs.edit("sensitivity", "0.18")
        self.defaults["input"]["sensitivity"] = 0.73
        self.runtime.write_text(json.dumps({"inputDefaults": self.defaults, "defaults": {"terminal": "synthetic"}}))
        inputs.edit("sensitivity", "default")
        self.assertAlmostEqual(self.compositor.active["sensitivity"], 0.73)

    def test_zoom_invalid_post_apply_readback_rolls_back(self):
        """Attempt to revert session magnification if the compositor reply is bad."""
        responses = [
            json.dumps({"float": 1.0}),
            "ok",
            json.dumps({"float": None}),
            "ok",
        ]
        with mock.patch.object(inputs, "native", side_effect=responses) as send, self.assertRaises(ValueError):
            inputs.zoom("2.3")
        self.assertEqual(len(send.call_args_list), 4)
        self.assertIn("zoom_factor = 1.0", send.call_args_list[-1].args[2])

    def test_keyboard_inventory_excludes_non_keyboard_power_controls(self):
        """Count actual keyboard-class devices independently of compositor main flags."""
        snapshot = {
            "mice": [{"name": "Synthetic pointer"}],
            "keyboards": [
                {"name": "power-button", "main": True, "capsLock": False, "numLock": False},
                {"name": "Keyboard Alpha", "capsLock": False, "numLock": True},
                {"name": "Keyboard Beta", "numLock": False},
                {"name": "Unknown button", "main": False},
            ],
            "touchpads": [],
        }
        with mock.patch.object(inputs, "native", return_value=json.dumps(snapshot)):
            inventory = inputs.devices()
        self.assertEqual(inventory["keyboards"], ["Keyboard Alpha", "Keyboard Beta"])
        self.assertEqual(inventory["mice"], ["Synthetic pointer"])

    def test_device_inventory_rejects_malformed_native_responses(self):
        """Reject invalid compositor device lists instead of leaking attribute errors."""
        with mock.patch.object(inputs, "native", return_value="null"), self.assertRaises(ValueError):
            inputs.devices()
        with mock.patch.object(inputs, "native", return_value='{"mice":[null]}'), self.assertRaises(ValueError):
            inputs.devices()

    def test_zoom_bounds_exact_entry_and_compositor_confirmation(self):
        """Confirm exact magnification and reject out-of-range values."""
        inputs.zoom("1.37")
        self.assertEqual(self.compositor.zoom, 1.37)
        inputs.zoom("10")
        self.assertEqual(self.compositor.zoom, 10)
        for invalid in ("0", "11", "nan", "inf"):
            with self.assertRaises(ValueError):
                inputs.zoom(invalid)


if __name__ == "__main__":
    unittest.main()
