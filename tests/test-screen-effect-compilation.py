"""Compile generated GLSL for every supported effect combination."""

import importlib.util
import itertools
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SHELL = Path(__file__).resolve().parents[1] / "modules/desktop/hyprland/shell"
SOURCE = SHELL / "scripts/compose-screen-effects.py"
spec = importlib.util.spec_from_file_location("screen_effects", SOURCE)
effects = importlib.util.module_from_spec(spec)
spec.loader.exec_module(effects)

NORMAL = {name: 1.15 if name == "speed" else 0.41 for name in effects.PARAMS}
VHS = {name: 1.15 if name == "vhsSpeed" else 0.41 for name in effects.VHS}
DEFAULTS = {"screen": {name: NORMAL for name in effects.ORDER if name != "vhs"}, "vhs": VHS}
BOUNDS = {
    "screenEffectTuning": {name: {"min": 0.25 if name == "speed" else 0, "max": 2.5 if name == "speed" else 1} for name in effects.PARAMS},
    "vhs": {name: {"min": 0.25 if name == "vhsSpeed" else 0, "max": 2.5 if name == "vhsSpeed" else 1} for name in effects.VHS},
}
SHADERS = {name: SHELL / "shaders" / (name + ".frag") for name in effects.ORDER}


class ShaderContracts(unittest.TestCase):
    """Check generated effect combinations using a GLSL compiler."""

    def test_supported_combinations_compile_and_include_enabled_stages(self):
        """Every supported combination produces valid and distinct GLSL."""
        compiler = sys.argv[1] if len(sys.argv) > 1 else "glslangValidator"
        with tempfile.TemporaryDirectory() as folder:
            output = Path(folder) / "combined.frag"
            generated = set()
            for mask in itertools.product((False, True), repeat=len(effects.ORDER)):
                enabled = dict(zip(effects.ORDER, mask, strict=True))
                with self.subTest(enabled=enabled):
                    glsl, _animated, included = effects.generate({"enabled": enabled, "tuning": {}}, SHADERS, DEFAULTS, BOUNDS)
                    self.assertEqual(included, sum(mask))
                    generated.add(glsl)
                    output.write_text(glsl)
                    result = subprocess.run(
                        [compiler, "-S", "frag", str(output)],
                        capture_output=True,
                        text=True,
                        timeout=15,
                    )
                    self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(len(generated), 2 ** len(effects.ORDER))


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])
