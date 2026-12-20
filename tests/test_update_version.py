"""Regression tests for metadata-driven release discovery."""

import importlib.util
import json
import os
import unittest
from pathlib import Path
from unittest import mock

SCRIPT = Path(os.environ.get("UPDATE_VERSION_SCRIPT", Path(__file__).resolve().parents[1] / "scripts" / "update-version.py"))
SPEC = importlib.util.spec_from_file_location("update_version", SCRIPT)
update_version = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(update_version)


class ReleaseMetadataTests(unittest.TestCase):
    """Cover ordinary releases, extra fields, and archive indexes."""

    def test_existing_single_version_capture(self):
        """Preserve support for unnamed version captures."""
        self.assertEqual(
            update_version.release_values('"version": "7.86"', r'"version": "([^"]+)"'),
            ("7.86", {}),
        )

    def test_named_version_only(self):
        """Accept a named version without extra fields."""
        self.assertEqual(
            update_version.release_values("version=3.2.8", r"version=(?P<version>[0-9.]+)"),
            ("3.2.8", {}),
        )

    def test_arc_version_and_build(self):
        """Update an independent build identifier."""
        version, fields = update_version.release_values(
            '"version": "1.175.0,91669"',
            r'"version": "(?P<version>[0-9.]+),(?P<build>[0-9]+)"',
        )
        self.assertEqual((version, fields), ("1.175.0", {"build": "91669"}))
        self.assertEqual(
            update_version.replace_release_fields('  build = "90936";\n', fields),
            '  build = "91669";\n',
        )

    def test_bambu_version_and_build(self):
        """Extract a version and build from a release asset."""
        version, fields = update_version.release_values(
            '"name": "Bambu_Studio_mac-v02.09.02.62-20261124164959.dmg"',
            r"Bambu_Studio_mac-v(?P<version>[0-9.]+)-(?P<build>[0-9]+)\.dmg",
        )
        self.assertEqual((version, fields), ("02.09.02.62", {"build": "20261124164959"}))
        self.assertEqual(
            update_version.replace_release_fields('build = "20261103183404";\nupdateGroup = pname;\n', fields),
            'build = "20261124164959";\nupdateGroup = pname;\n',
        )

    def test_multiple_asset_patterns(self):
        """Combine fields from distinct assets independent of response order."""
        contents = "asset=linux-v3.2.1-567.zip asset=mac-v3.2.1-123.dmg"
        version, fields = update_version.release_values(
            contents,
            [
                r"mac-v(?P<version>[0-9.]+)-(?P<macBuild>[0-9]+)\.dmg",
                r"linux-v(?P<version>[0-9.]+)-(?P<linuxBuild>[0-9]+)\.zip",
            ],
        )
        self.assertEqual((version, fields), ("3.2.1", {"macBuild": "123", "linuxBuild": "567"}))

    def test_multiple_asset_patterns_must_agree_on_version(self):
        """Reject inconsistent version identifiers across required assets."""
        with self.assertRaisesRegex(ValueError, "different versions"):
            update_version.release_values(
                "mac-v3.2.1-123 linux-v3.2.2-567",
                [
                    r"mac-v(?P<version>[0-9.]+)-(?P<macBuild>[0-9]+)",
                    r"linux-v(?P<version>[0-9.]+)-(?P<linuxBuild>[0-9]+)",
                ],
            )

    def test_multiple_asset_patterns_require_every_asset(self):
        """Do not accept partial matches when an asset disappears."""
        with self.assertRaisesRegex(ValueError, "No matching vendor release"):
            update_version.release_values(
                "mac-v3.2.1-123",
                [r"mac-v(?P<version>[0-9.]+)-(?P<macBuild>[0-9]+)", r"linux-v(?P<version>[0-9.]+)"],
            )

    def test_multiple_asset_patterns_reject_overlapping_fields(self):
        """Avoid overwriting named release fields from another pattern."""
        with self.assertRaisesRegex(ValueError, "Duplicate release field"):
            update_version.release_values(
                "mac-v3.2.1-123 linux-v3.2.1-567",
                [
                    r"mac-v(?P<version>[0-9.]+)-(?P<build>[0-9]+)",
                    r"linux-v(?P<version>[0-9.]+)-(?P<build>[0-9]+)",
                ],
            )

    def test_multiple_asset_patterns_cannot_be_empty(self):
        """Require an explicit release selection pattern."""
        with self.assertRaisesRegex(ValueError, "At least one release pattern"):
            update_version.release_values("", [])

    def test_latest_numeric_version(self):
        """Choose the numerically newest archive release."""
        self.assertEqual(
            update_version.release_values(
                'href="26.8.3.1/" href="26.2.9.4/" href="26.8.10.1/"',
                r'href="(?P<version>[0-9]+(?:\.[0-9]+){3})/"',
                latest=True,
            ),
            ("26.8.10.1", {}),
        )

    def test_missing_version_capture_rejected(self):
        """Fail if the vendor version is empty."""
        with self.assertRaisesRegex(ValueError, "No valid vendor release version"):
            update_version.release_values("v", r"v(?P<version>[0-9.]*)")

    def test_nonnumeric_latest_rejected(self):
        """Require numeric versions when sorting releases."""
        with self.assertRaisesRegex(ValueError, "dotted numeric"):
            update_version.release_values("version=abc", r"version=(?P<version>\w+)", latest=True)

    def test_multiple_declarations_rejected(self):
        """Reject ambiguous source fields."""
        with self.assertRaisesRegex(ValueError, "Expected one"):
            update_version.replace_release_fields('build = "old";\nbuild = "other";\n', {"build": "123"})

    def test_missing_declaration_rejected(self):
        """Fail if the named field is absent from the source."""
        with self.assertRaisesRegex(ValueError, "Expected one"):
            update_version.replace_release_fields('version = "1.0";\n', {"build": "123"})

    def test_missing_optional_capture_rejected(self):
        """Fail when an extra named field is unmatched."""
        with self.assertRaisesRegex(ValueError, "Invalid release field"):
            update_version.release_values("v1.0", r"v(?P<version>[0-9.]+)(?:-(?P<build>[0-9]+))?")


class BranchPinnedSourceTests(unittest.TestCase):
    """Cover a commit-pinned GitHub source whose version lives in a repository file."""

    def test_github_repository_url(self):
        """Return the repository slug from ordinary and .git URLs."""
        self.assertEqual(
            update_version.github_repository("https://github.com/example/project"),
            ("example", "project"),
        )
        self.assertEqual(
            update_version.github_repository("https://github.com/example/project.git"),
            ("example", "project"),
        )

    def test_github_repository_rejects_other_urls(self):
        """Do not treat a raw file URL as the repository."""
        with self.assertRaisesRegex(ValueError, "Not a GitHub repository"):
            update_version.github_repository("https://raw.githubusercontent.com/example/project/main/metadata.yml")

    def test_branch_head_discovery(self):
        """Read the branch head and the version file at that commit."""
        payloads = [json.dumps({"sha": "abc123"}).encode(), b"version: 1.2.3\n"]
        requests = []

        class Response:
            def __init__(self, body):
                self.body = body

            def __enter__(self):
                return self

            def __exit__(self, *args):
                return False

            def read(self):
                return self.body

        def fake_urlopen(request, timeout=None):
            requests.append(request)
            return Response(payloads.pop(0))

        with mock.patch.object(update_version, "urlopen", side_effect=fake_urlopen):
            version, fields = update_version.discover(
                {
                    "updateUrl": "https://github.com/example/project",
                    "updateRegex": r"(?m)^version: (?P<version>[0-9.]+)$",
                    "updateBranch": "release",
                    "updateVersionFile": "metadata/version.yml",
                    "latest": False,
                }
            )
        self.assertEqual(version, "1.2.3")
        self.assertEqual(fields, {"rev": "abc123"})
        self.assertEqual(
            [request.full_url for request in requests],
            [
                "https://api.github.com/repos/example/project/commits/release",
                "https://raw.githubusercontent.com/example/project/abc123/metadata/version.yml",
            ],
        )

    def test_branch_pin_replaces_revision(self):
        """Write the commit pin without touching the version declaration."""
        source = 'version = "1.2.3";\nrev = "oldsource";\n'
        self.assertEqual(
            update_version.replace_release_fields(source, {"rev": "abc123"}),
            'version = "1.2.3";\nrev = "abc123";\n',
        )

    def test_branch_pin_requires_regex(self):
        """Require an explicit extraction pattern for the version file."""
        with self.assertRaisesRegex(ValueError, "updateRegex"):
            update_version.version_file_fields(
                {
                    "updateUrl": "https://github.com/example/project",
                    "updateBranch": "main",
                    "updateVersionFile": "metadata.yml",
                }
            )

    def test_branch_pin_requires_branch(self):
        """Require the branch to read from rather than assume a default."""
        with self.assertRaisesRegex(ValueError, "updateBranch"):
            update_version.version_file_fields(
                {
                    "updateUrl": "https://github.com/example/project",
                    "updateRegex": r"(?m)^version: (?P<version>[0-9.]+)$",
                    "updateVersionFile": "metadata.yml",
                }
            )


if __name__ == "__main__":
    unittest.main()
