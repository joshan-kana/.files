"""Check evaluated compositor shortcuts for conflicting physical chords."""

import json
import subprocess
import unittest
from pathlib import Path

SOURCE = Path(__file__).resolve().parents[1] / "modules/desktop/hyprland/keybindings.nix"


def physical_chord(binding):
    """Normalize aliases and modifier order into a physical key identity."""
    modifiers = set()
    for modifier in binding["mods"]:
        if modifier == "main":
            modifiers.add("SUPER")
        elif modifier == "meh":
            modifiers.update(("CTRL", "ALT", "SHIFT"))
        else:
            modifiers.add(modifier.upper())
    return (binding["submap"] or "global", tuple(sorted(modifiers)), binding["key"].upper())


def collisions(bindings):
    """Return physical chords claimed more than once in the same submap."""
    seen = set()
    duplicates = []
    for binding in bindings:
        chord = physical_chord(binding)
        if chord in seen:
            duplicates.append(chord)
        seen.add(chord)
    return duplicates


class ShortcutContracts(unittest.TestCase):
    """Detect conflicting evaluated compositor shortcuts."""

    def test_evaluated_compositor_bindings_have_unique_chords(self):
        """Every physical chord is unique within its compositor submap."""
        result = subprocess.run(
            [
                "nix",
                "eval",
                "--json",
                "--file",
                str(SOURCE),
                "--apply",
                'registry: registry.bindings { terminal = "example-terminal"; browser = "example-browser"; }',
            ],
            check=True,
            capture_output=True,
            text=True,
            timeout=40,
        )
        bindings = json.loads(result.stdout)
        self.assertGreater(len(bindings), 0)
        self.assertEqual(collisions(bindings), [])


if __name__ == "__main__":
    unittest.main()
