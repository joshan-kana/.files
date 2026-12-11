"""Behavioural checks for arbitrary keyboard profile imports."""

import importlib.util
import json
import tempfile
import unittest
from pathlib import Path

SOURCE = Path(__file__).resolve().parents[1] / "modules/desktop/hyprland/shell/scripts/keyboard-profiles.py"
spec = importlib.util.spec_from_file_location("keyboard_profiles", SOURCE)
profiles = importlib.util.module_from_spec(spec)
spec.loader.exec_module(profiles)


class KeyboardProfileTests(unittest.TestCase):
    """Exercise real importer operations against independent test layouts."""

    def setUp(self):
        """Give each import its own writable profile directory."""
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.directory = Path(self.temp.name)

    def file(self, name, data):
        """Create a JSON fixture inside the isolated directory."""
        path = self.directory / name
        path.write_text(json.dumps(data))
        return path

    def test_geometry_uses_matrix_identity_and_variable_dimensions(self):
        """Preserve matrix identity, key dimensions and orientation."""
        geometry = self.file(
            "geometry.json",
            {
                "layouts": {
                    "LAYOUT": {
                        "layout": [
                            {"matrix": [1, 2], "x": 2.5, "y": 0.25, "w": 0.5, "h": 1.75},
                            {"matrix": [0, 0], "x": 1, "y": 0, "r": 90, "rx": 0, "ry": 0},
                        ]
                    }
                }
            },
        )
        keys = profiles.physical_keys(geometry)
        self.assertEqual([key["id"] for key in keys], ["m1-2", "m0-0"])
        self.assertEqual((keys[0]["x"], keys[0]["w"], keys[0]["h"]), (2.5, 0.5, 1.75))
        self.assertEqual(keys[1]["angle"], 90)
        self.assertEqual((keys[1]["x"], keys[1]["y"]), (-1, 1))

    def test_via_flat_matrix_does_not_use_visual_order(self):
        """VIA positions follow matrix coordinates, not visual key order."""
        geometry = self.file(
            "matrix.json",
            {
                "layouts": {
                    "LAYOUT": {
                        "layout": [
                            {"matrix": [1, 2], "x": 0, "y": 0},
                            {"matrix": [0, 0], "x": 1, "y": 0},
                            {"matrix": [0, 2], "x": 2, "y": 0},
                        ]
                    }
                }
            },
        )
        codes = self.file(
            "via.json",
            {
                "layers": [
                    ["KC_Q", "KC_W", "KC_E", "KC_R", "KC_T", "KC_Y"],
                ]
            },
        )
        keys = profiles.physical_keys(geometry)
        mapped = profiles.mapping_layers(codes, keys)[0]["codes"]
        self.assertEqual(mapped, {"m1-2": "KC_Y", "m0-0": "KC_Q", "m0-2": "KC_E"})

    def test_vial_nested_matrix_preserves_complex_keycodes(self):
        """Keep Vial layers and tap-hold expressions intact."""
        keys = [{"id": f"m{r}-{c}", "matrix": [r, c]} for r in range(2) for c in range(2)]
        config = self.file(
            "vial.json",
            {
                "layout": [
                    [["KC_A", "LT(1,KC_B)"], ["KC_C", "KC_D"]],
                    [["KC_Q", "KC_W"], ["KC_E", "KC_R"]],
                ]
            },
        )
        result = profiles.mapping_layers(config, keys)
        self.assertEqual(len(result), 2)
        self.assertEqual(result[0]["codes"]["m0-1"], "LT(1,KC_B)")
        self.assertEqual(result[1]["codes"]["m1-1"], "KC_R")

    def test_oryx_cached_revision_imports_key_order_and_names(self):
        """Use physical ordering and layer names from Oryx exports."""
        keys = [{"id": "k0"}, {"id": "k1"}]
        source = self.file(
            "oryx.json",
            {
                "layout": {
                    "revision": {
                        "layers": [
                            {
                                "title": "Base",
                                "keys": [
                                    {"tap": {"code": "KC_A"}},
                                    {"tap": None, "hold": {"code": "MO", "layer": 3, "description": "Navigation"}},
                                ],
                            },
                            {"title": "Symbols", "keys": [{"tap": {"code": "TG", "layer": 4}}, {"tap": {"code": "MEH_T"}}]},
                        ]
                    }
                }
            },
        )
        layers = profiles.mapping_layers(source, keys)
        self.assertEqual([layer["name"] for layer in layers], ["Base", "Symbols"])
        self.assertEqual(layers[0]["codes"], {"k0": "KC_A"})
        self.assertEqual(layers[0]["holds"], {"k1": {"code": "MO", "layer": 3, "description": "Navigation"}})
        self.assertEqual(layers[1]["taps"], {"k0": {"code": "TG", "layer": 4}})
        self.assertEqual(layers[1]["codes"]["k1"], "MEH_T")

    def test_missing_or_invalid_data_is_rejected(self):
        """Reject layer/geometry mismatches instead of guessing positions."""
        keys = [{"id": "k0"}, {"id": "k1"}]
        bad = self.file("mismatch.json", {"layers": [["KC_A"]]})
        with self.assertRaisesRegex(ValueError, "cannot map"):
            profiles.mapping_layers(bad, keys)
        empty = self.file("empty.json", {"layouts": {"LAYOUT": {"layout": []}}})
        with self.assertRaisesRegex(ValueError, "no keys"):
            profiles.physical_keys(empty)

    def test_zmk_geometry_handles_stagger_and_rotation(self):
        """Normalize the official seven-field centi-unit physical layout."""
        path = self.directory / "layout.dtsi"
        path.write_text("""
        physical_layout: physical_layout {
          keys = <&key_physical_attrs 100 100 200 100 0 0 0>
               , <&key_physical_attrs 100 100 100 300 (-3000) 100 300>;
        };
        """)
        keys = profiles.physical_keys(path)
        self.assertEqual(len(keys), 2)
        self.assertEqual((keys[0]["x"], keys[0]["y"], keys[0]["angle"]), (2, 1, 0))
        self.assertEqual(keys[1]["angle"], -30)
        self.assertAlmostEqual(keys[1]["x"], 1.183, places=3)
        self.assertAlmostEqual(keys[1]["y"], 2.683, places=3)

    def test_zmk_keymap_keeps_tap_hold_and_transparent_bindings(self):
        """Parse a two-key ZMK keymap without synthesizing firmware behavior."""
        path = self.directory / "layers.keymap"
        path.write_text("""
        / { keymap {
          compatible = "zmk,keymap";
          base_layer { bindings = <&kp A &mo 1>; };
          nav_layer { bindings = <&trans &mt LGUI B>; };
        }; };
        """)
        keys = [{"id": "k0"}, {"id": "k1"}]
        layers = profiles.mapping_layers(path, keys)
        self.assertEqual([layer["name"] for layer in layers], ["base_layer", "nav_layer"])
        self.assertEqual(layers[0]["codes"], {"k0": "KC_A"})
        self.assertEqual(layers[0]["holds"], {"k1": {"code": "MO", "layer": 1}})
        self.assertEqual(layers[1]["codes"], {"k0": "KC_TRNS", "k1": "KC_B"})
        self.assertEqual(layers[1]["holds"], {"k1": {"code": "LGUI"}})

    def test_invalid_saved_profile_cannot_replace_existing_files(self):
        """Reject overlapping identifiers and nonfinite geometry before writing."""
        profile = {
            "version": 1,
            "id": "sample",
            "name": "Sample",
            "keys": [
                {"id": "a", "x": 0, "y": 0, "w": 1, "h": 1},
                {"id": "a", "x": 1, "y": 0, "w": 1, "h": 1},
            ],
            "layers": [],
        }
        with self.assertRaisesRegex(ValueError, "uniquely"):
            profiles.save_profile(self.directory, profile)
        self.assertFalse((self.directory / "sample.json").exists())
        profile["keys"][1]["id"] = "b"
        profile["keys"][1]["x"] = float("nan")
        with self.assertRaisesRegex(ValueError, "finite"):
            profiles.save_profile(self.directory, profile)
        self.assertFalse((self.directory / "sample.json").exists())

    def test_generic_us_layout_is_complete_and_persists(self):
        """Persist the complete ANSI shape without a firmware export."""
        keys, layers = profiles.us_ansi()
        self.assertEqual(len(keys), 104)
        self.assertEqual(len(layers[0]["codes"]), 104)
        self.assertEqual({key["id"] for key in keys}, set(layers[0]["codes"]))
        profile = {"version": 1, "id": "us-ansi", "name": "US ANSI", "keys": keys, "layers": layers}
        profiles.save_profile(self.directory, profile)
        with self.assertRaisesRegex(ValueError, "exists"):
            profiles.save_profile(self.directory, profile)
        self.assertEqual(len(json.loads((self.directory / "index.json").read_text())["profiles"]), 1)


if __name__ == "__main__":
    unittest.main()
