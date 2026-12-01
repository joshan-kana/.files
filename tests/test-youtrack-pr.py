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
            "title": "infra-450: Old title",
            "body": "https://infrastructure.youtrack.cloud/issue/infra-450",
            "url": "https://github.com/joshan-kana/.files/pull/831",
            "isDraft": False,
        }
        with (
            mock.patch.object(subject, "github", return_value=pr),
            mock.patch.object(subject, "youtrack", return_value={
                "idReadable": "infra-450", "summary": "Current title",
            }),
            mock.patch.object(subject, "link_review"),
            mock.patch.object(subject.subprocess, "run") as edit,
        ):
            subject.link(831)
            arguments = edit.call_args.args[0]
            self.assertIn("infra-450: Current title", arguments)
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
                return {"idReadable": "infra-900"}
            return {"idReadable": "infra-900", "summary": pr["title"]}

        with (
            mock.patch.object(subject, "github", return_value=pr),
            mock.patch.object(subject, "youtrack", side_effect=youtrack),
            mock.patch.object(subject, "link_review"),
            mock.patch.object(subject.subprocess, "run") as edit,
        ):
            subject.link(900)
            self.assertEqual(len(created), 1)
            self.assertIn("Source PR:", created[0]["description"])
            self.assertEqual(created[0]["customFields"][0]["value"]["name"], "In Progress")
            self.assertIn("https://infrastructure.youtrack.cloud/issue/infra-900",
                          edit.call_args.args[0])

    def test_old_uppercase_alias_uses_canonical_issue_id(self):
        pr = {
            "title": "INFRA-450: Retire Gerrit",
            "body": "https://infrastructure.youtrack.cloud/issue/INFRA-450",
            "url": "https://github.com/joshan-kana/.files/pull/831",
            "isDraft": False,
        }
        with (
            mock.patch.object(subject, "github", return_value=pr),
            mock.patch.object(subject, "youtrack", return_value={
                "idReadable": "infra-450", "summary": "Retire Gerrit",
            }),
            mock.patch.object(subject, "link_review"),
            mock.patch.object(subject.subprocess, "run") as edit,
        ):
            subject.link(831)
            args = edit.call_args.args[0]
            self.assertIn("infra-450: Retire Gerrit", args)
            self.assertIn("https://infrastructure.youtrack.cloud/issue/infra-450", args)

    def test_backlink_is_added_only_once(self):
        issue_id = "infra-450"
        source = "https://github.com/joshan-kana/.files/pull/831"
        initial = {"description": "Existing acceptance criteria"}
        updates = []

        def youtrack(path, method="GET", data=None):
            if method == "POST":
                updates.append(data["description"])
                initial["description"] = data["description"]
                return {"idReadable": issue_id}
            return initial

        with mock.patch.object(subject, "youtrack", side_effect=youtrack):
            subject.link_review(issue_id, 831, source)
            subject.link_review(issue_id, 831, source)
        self.assertEqual(len(updates), 1)
        self.assertIn(f"- [PR #831]({source})", updates[0])
        self.assertIn("Existing acceptance criteria", updates[0])

    def test_legacy_pr_reuses_migrated_issue(self):
        pr = {
            "title": "Update system",
            "body": "",
            "url": "https://github.com/joshan-kana/.files/pull/830",
            "isDraft": False,
        }

        def youtrack(path, method="GET", data=None):
            if path.startswith("/api/issues?query="):
                return [{"idReadable": "infra-363", "description": "Source PR: " + pr["url"]}]
            return {"idReadable": "infra-363", "summary": "Update system dependencies"}

        with (
            mock.patch.object(subject, "github", return_value=pr),
            mock.patch.object(subject, "youtrack", side_effect=youtrack),
            mock.patch.object(subject, "link_review"),
            mock.patch.object(subject.subprocess, "run") as edit,
        ):
            subject.link(830, complete=True)
            args = edit.call_args.args[0]
            self.assertIn("infra-363: Update system dependencies", args)
            self.assertIn("--add-label", args)
            self.assertIn("complete-issue-on-merge", args)


if __name__ == "__main__":
    unittest.main()
