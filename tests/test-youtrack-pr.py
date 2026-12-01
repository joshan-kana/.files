"""Tests for technical pull request work-item association."""

import importlib.util
import os
from pathlib import Path
import unittest
from unittest import mock

source = Path(__file__).resolve().parents[1] / ".github/scripts/youtrack-pr.py"
spec = importlib.util.spec_from_file_location("youtrack_pr", source)
subject = importlib.util.module_from_spec(spec)
spec.loader.exec_module(subject)


class LinkingTests(unittest.TestCase):
    def setUp(self):
        self.environment = mock.patch.dict(
            os.environ, {"GITHUB_REPOSITORY": "joshan-kana/.files", "YOUTRACK_TOKEN": "fake"},
        )
        self.environment.start()
        self.addCleanup(self.environment.stop)

    def test_existing_issue_updates_title_without_closing(self):
        pr = {
            "title": "INFRA-450: Old title",
            "body": "https://infrastructure.youtrack.cloud/issue/INFRA-450",
            "url": "https://github.com/joshan-kana/.files/pull/831",
            "isDraft": False,
        }
        with (
            mock.patch.object(subject, "github", return_value=pr),
            mock.patch.object(subject, "youtrack", return_value={
                "idReadable": "INFRA-450", "summary": "Current title",
            }),
            mock.patch.object(subject.subprocess, "run") as edit,
        ):
            subject.link(831)
            arguments = edit.call_args.args[0]
            self.assertIn("INFRA-450: Current title", arguments)
            self.assertNotIn("--body", arguments)
            self.assertNotIn("--add-label", arguments)

    def test_submission_creates_one_issue_and_normalizes_body(self):
        pr = {
            "title": "Fix slider keyhint",
            "body": "The slider keyhint remains stationary.",
            "url": "https://github.com/joshan-kana/.files/pull/900",
            "isDraft": True,
        }
        created = []

        def youtrack(path, method="GET", data=None):
            if path.startswith("/api/issues?query="):
                return []
            if method == "POST":
                created.append(data)
                return {"idReadable": "INFRA-900"}
            return {"idReadable": "INFRA-900", "summary": pr["title"]}

        with (
            mock.patch.object(subject, "github", return_value=pr),
            mock.patch.object(subject, "youtrack", side_effect=youtrack),
            mock.patch.object(subject.subprocess, "run") as edit,
        ):
            subject.link(900)
            self.assertEqual(len(created), 1)
            self.assertIn("Source PR:", created[0]["description"])
            self.assertEqual(created[0]["customFields"][0]["value"]["name"], "In Progress")
            self.assertIn("https://infrastructure.youtrack.cloud/issue/INFRA-900",
                          edit.call_args.args[0])

    def test_legacy_pr_reuses_migrated_issue(self):
        pr = {
            "title": "Update system",
            "body": "",
            "url": "https://github.com/joshan-kana/.files/pull/830",
            "isDraft": False,
        }

        def youtrack(path, method="GET", data=None):
            if path.startswith("/api/issues?query="):
                return [{"idReadable": "INFRA-363", "description": "Source PR: " + pr["url"]}]
            return {"idReadable": "INFRA-363", "summary": "Update system dependencies"}

        with (
            mock.patch.object(subject, "github", return_value=pr),
            mock.patch.object(subject, "youtrack", side_effect=youtrack),
            mock.patch.object(subject.subprocess, "run") as edit,
        ):
            subject.link(830, complete=True)
            args = edit.call_args.args[0]
            self.assertIn("INFRA-363: Update system dependencies", args)
            self.assertIn("--add-label", args)
            self.assertIn("complete-issue-on-merge", args)


if __name__ == "__main__":
    unittest.main()
