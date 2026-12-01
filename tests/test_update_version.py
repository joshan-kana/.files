"""Regression tests for vendor release field discovery."""

import importlib.util
import os
import unittest
from pathlib import Path

SCRIPT = Path(os.environ.get("UPDATE_VERSION_SCRIPT", Path(__file__).resolve().parents[1] / "scripts" / "update-version.py"))
SPEC = importlib.util.spec_from_file_location("update_version", SCRIPT)
update_version = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(update_version)


class ReleaseMetadataTests(unittest.TestCase):
    """Validate multi-field and backwards-compatible version extraction."""

    def test_existing_single_version_capture(self):
        """Existing updater metadata remains supported."""
        version, fields = update_version.release_values('"version": "7.86"', r'"version": "([^"]+)"', {})
        self.assertEqual((version, fields), ("7.86", {}))

    def test_arc_version_and_build(self):
        """A vendor version containing a build is split by named captures."""
        version, fields = update_version.release_values(
            '"version": "1.175.0,91669"',
            r'"version": "(?P<version>[0-9.]+),(?P<build>[0-9]+)"',
            ["build"],
        )
        self.assertEqual(version, "1.175.0")
        self.assertEqual(fields, {"build": "91669"})
        self.assertEqual(
            update_version.replace_release_fields('  build = "90936";\n', fields),
            '  build = "91669";\n',
        )

    def test_release_fields_do_not_overlap_metadata(self):
        """A field list is not confused with a matching release declaration."""
        version, fields = update_version.release_values(
            '"name": "Bambu_Studio_mac-v02.09.02.62-20261124164959.dmg"',
            r"Bambu_Studio_mac-v(?P<version>[0-9.]+)-(?P<build>[0-9]+)\.dmg",
            ["build"],
        )
        self.assertEqual(version, "02.09.02.62")
        self.assertEqual(
            update_version.replace_release_fields('build = "20261103183404";\nupdateFields = [ "build" ];\n', fields),
            'build = "20261124164959";\nupdateFields = [ "build" ];\n',
        )

    def test_latest_numeric_version(self):
        """Archive indexes can expose many release directories in arbitrary order."""
        version, fields = update_version.release_values(
            'href="26.8.3.1/" href="26.2.9.4/" href="26.8.10.1/"',
            r'href="(?P<version>[0-9]+(?:\.[0-9]+){3})/"',
            {},
            latest=True,
        )
        self.assertEqual((version, fields), ("26.8.10.1", {}))

    def test_multiple_field_declarations_fail_closed(self):
        """Ambiguous source edits must not silently touch multiple declarations."""
        with self.assertRaisesRegex(ValueError, "Expected one"):
            update_version.replace_release_fields('build = "old";\nbuild = "other";\n', {"build": "123"})

    def test_missing_capture_fails(self):
        """Declared captures cannot be silently ignored."""
        with self.assertRaisesRegex(ValueError, "Missing release capture"):
            update_version.release_values('"version": "1.2.3"', r'"version": "(?P<version>[0-9.]+)"', {"build": "build"})


if __name__ == "__main__":
    unittest.main()
