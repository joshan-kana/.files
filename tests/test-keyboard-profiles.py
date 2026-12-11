"""Contract checks for the desktop's own format adapters, not upstream parser internals."""

import importlib.util
import json
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "modules/desktop/hyprland/shell/scripts/keyboard-profiles.py"
spec = importlib.util.spec_from_file_location("keyboard_profiles", SOURCE)
profiles = importlib.util.module_from_spec(spec)
spec.loader.exec_module(profiles)


class ImportContracts(unittest.TestCase):
    """Use independent source fixtures to catch lost or misassigned physical actions."""

    def setUp(self):
        """Isolate each adapter check from the user profile directory."""
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.directory = Path(self.temporary.name)

    def source(self, name, data):
        """Write an independent source-format fixture."""
        path = self.directory / name
        path.write_text(json.dumps(data))
        return path

    def test_via_matrix_is_not_visual_order(self):
        """Geometry order must not silently determine electrical matrix assignments."""
        physical = self.source(
            "info.json",
            {
                "layouts": {
                    "LAYOUT": {
                        "layout": [
                            {"x": 0, "y": 0, "matrix": [1, 1]},
                            {"x": 1, "y": 0, "matrix": [0, 0]},
                            {"x": 2, "y": 0, "matrix": [1, 0]},
                            {"x": 3, "y": 0, "matrix": [0, 1]},
                        ]
                    }
                }
            },
        )
        saved = self.source(
            "via.json",
            {
                "layers": [
                    ["KC_A", "KC_B", "KC_C", "KC_D"],
                    ["KC_E", "KC_F", "KC_G", "KC_H"],
                ]
            },
        )
        keys = profiles.geometry(physical)
        layers = profiles.firmware_layers(saved, keys)
        self.assertEqual(
            layers[0]["codes"],
            {
                "m1-1": "KC_D",
                "m0-0": "KC_A",
                "m1-0": "KC_C",
                "m0-1": "KC_B",
            },
        )
        self.assertEqual(layers[1]["codes"]["m1-1"], "KC_H")

    def test_vial_duplicate_disabled_switches_are_removed(self):
        """A firmware placeholder overlapping a real switch is not a separate key."""
        physical = self.source(
            "info.json",
            {
                "layouts": {
                    "LAYOUT": {
                        "layout": [
                            {"x": 0, "y": 0, "matrix": [0, 0], "label": "Physical A"},
                            {"x": 0, "y": 0, "matrix": [0, 1], "label": "Unused"},
                            {"x": 1, "y": 0, "matrix": [1, 0], "label": "Physical B"},
                        ]
                    }
                }
            },
        )
        saved = self.source(
            "vial.json",
            {
                "layout": [
                    [["KC_A", -1], ["KC_B", -1]],
                    [["KC_C", -1], ["KC_D", -1]],
                ]
            },
        )
        keys = profiles.geometry(physical)
        layers = profiles.firmware_layers(saved, keys)
        self.assertEqual([key["id"] for key in keys], ["m0-0", "m1-0"])
        self.assertEqual(layers[1]["codes"], {"m0-0": "KC_C", "m1-0": "KC_D"})
        self.assertEqual(keys[0]["label"], "Physical A")

    def test_oryx_actions_keep_modifiers_macros_and_labels(self):
        """A macro with KC_TRANSPARENT must not silently become an inherited key."""
        physical = self.source(
            "info.json",
            {
                "layouts": {
                    "LAYOUT": {
                        "layout": [
                            {"x": 0, "y": 0},
                            {"x": 1, "y": 0},
                        ]
                    }
                }
            },
        )
        saved = self.source(
            "oryx.json",
            {
                "layout": {
                    "revision": {
                        "layers": [
                            {
                                "title": "Base",
                                "keys": [
                                    {"customLabel": "Capture", "tap": {"code": "KC_TRANSPARENT", "macro": {"keys": [{"code": "KC_C"}]}}},
                                    {"tap": {"code": "KC_1", "modifiers": {"leftGui": True}}, "hold": {"code": "MO", "layer": 3}},
                                ],
                            }
                        ]
                    }
                }
            },
        )
        keys = profiles.geometry(physical)
        layers = profiles.firmware_layers(saved, keys)
        self.assertEqual(layers[0]["labels"]["k0"], "Capture")
        self.assertEqual(layers[0]["taps"]["k0"]["macro"]["keys"][0]["code"], "KC_C")
        self.assertEqual(layers[0]["taps"]["k1"]["modifiers"], {"leftGui": True})
        self.assertEqual(layers[0]["holds"]["k1"]["layer"], 3)


if __name__ == "__main__":
    unittest.main()
