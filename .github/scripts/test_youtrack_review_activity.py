"""Exercise GitHub discussion synchronization without external credentials."""

import importlib.util
import pathlib
import unittest
from unittest.mock import patch

source = pathlib.Path(__file__).with_name("youtrack-review-activity.py")
spec = importlib.util.spec_from_file_location("youtrack_review_activity", source)
activity = importlib.util.module_from_spec(spec)
spec.loader.exec_module(activity)


class ReviewActivityTests(unittest.TestCase):
    def setUp(self):
        self.calls = []
        self.comments = []
        self.pr = {"head": {"repo": {"full_name": activity.REPO}},
                   "body": activity.BASE + "/issue/infra-455",
                   "title": "infra-455: Review an implementation"}
        self.gh_comment = {"id": 101, "body": "Please check @alice", "user": {"login": "josh", "type": "User"},
                           "html_url": "https://github.com/joshan-kana/.files/pull/836#issuecomment-101"}
        self.review = {"id": 202, "state": "APPROVED", "body": "Ready to land",
                       "user": {"login": "reviewer", "type": "User"},
                       "html_url": "https://github.com/joshan-kana/.files/pull/836#pullrequestreview-202"}
        self.threads = [{"isResolved": False, "comments": {"nodes": [{"url": "https://github.com/joshan-kana/.files/pull/836#discussion_r3"}]}},
                        {"isResolved": True, "comments": {"nodes": []}}]
        self.graph_calls = 0

        def github(path):
            if path == "pulls/836":
                return self.pr
            if path == "issues/comments/101":
                return self.gh_comment
            if path == "pulls/836/reviews/202":
                return self.review
            raise AssertionError(path)

        def youtrack(path, method="GET", payload=None):
            self.calls.append((path, method, payload))
            if method == "GET":
                return [dict(c) for c in self.comments]
            if method == "POST" and "/comments/" in path:
                number = path.split("/comments/")[1].split("?")[0]
                old = next(c for c in self.comments if c["id"] == number)
                old.update(payload)
                return dict(old)
            if method == "POST":
                new = {"id": f"7-{len(self.comments)+1}", "text": payload["text"], "deleted": False}
                self.comments.append(new)
                return new
            raise AssertionError(method)

        def graph(*args):
            self.graph_calls += 1
            return {"reviewThreads": {"nodes": list(self.threads),
                                      "pageInfo": {"hasNextPage": False, "endCursor": None}}}

        self.patchers = [patch.object(activity, "github", side_effect=github),
                         patch.object(activity, "youtrack", side_effect=youtrack),
                         patch.object(activity, "graph", side_effect=graph)]
        for patched in self.patchers:
            patched.start()
            self.addCleanup(patched.stop)

    def conversation(self, action="created"):
        return {"action": action, "issue": {"number": 836, "pull_request": {}},
                "comment": dict(self.gh_comment)}

    def review_event(self, action="submitted"):
        return {"action": action, "pull_request": {"number": 836}, "review": dict(self.review)}

    def test_comment_create_edit_delete_and_idempotency(self):
        event = self.conversation()
        activity.handle("issue_comment", event)
        assert len(self.comments) == 1
        assert "Please check @\u200balice" in self.comments[0]["text"]
        assert "github-pr-activity:v1" in self.comments[0]["text"]
        activity.handle("issue_comment", event)
        assert len(self.comments) == 1
        self.gh_comment["body"] = "Issue identified; please check"
        activity.handle("issue_comment", self.conversation("edited"))
        assert len(self.comments) == 1
        assert "Issue identified" in self.comments[0]["text"]
        activity.handle("issue_comment", self.conversation("deleted"))
        assert self.comments[0]["deleted"]
        activity.handle("issue_comment", self.conversation("deleted"))
        assert len(self.comments) == 1

    def test_replies_to_normal_issues_not_mirrored(self):
        event = self.conversation()
        del event["issue"]["pull_request"]
        activity.handle("issue_comment", event)
        assert not self.comments

    def test_only_strictly_linked_same_repo_prs(self):
        for pr in [{**self.pr, "body": "An unlinked PR"},
                   {**self.pr, "title": "infra-999: Wrong"},
                   {**self.pr, "head": {"repo": {"full_name": "someone/else"}}},
                   {**self.pr, "head": {"repo": None}}]:
            self.pr = pr
            activity.handle("issue_comment", self.conversation())
            assert not self.comments

    def test_review_and_inline_summary_reused_and_updated(self):
        activity.handle("pull_request_review", self.review_event())
        assert len(self.comments) == 2
        assert "Approved" in self.comments[0]["text"]
        assert "1 unresolved of 2" in self.comments[1]["text"]
        assert "discussion_r3" in self.comments[1]["text"]
        self.review["state"] = "DISMISSED"
        self.review["body"] = "Review withdrawn"
        self.threads[0]["isResolved"] = True
        activity.handle("pull_request_review", self.review_event("dismissed"))
        assert len(self.comments) == 2
        assert "Review dismissed" in self.comments[0]["text"]
        assert "0 unresolved of 2" in self.comments[1]["text"]

    def test_inline_comment_keeps_only_compact_summary(self):
        event = {"action": "created", "pull_request": {"number": 836}, "comment": {"id": 99}}
        activity.handle("pull_request_review_comment", event)
        assert len(self.comments) == 1
        assert "Inline review discussions" in self.comments[0]["text"]
        assert "#discussion_r3" in self.comments[0]["text"]

    def test_comment_removed_before_event_is_processed(self):
        event = self.conversation()
        activity.handle("issue_comment", event)
        original = activity.github
        def missing(path):
            if path == "issues/comments/101":
                raise activity.GitHubNotFound(path)
            return original(path)
        with patch.object(activity, "github", side_effect=missing):
            activity.handle("issue_comment", self.conversation("edited"))
        assert self.comments[0]["deleted"]

    def test_removed_inline_threads_remove_their_summary(self):
        event = {"action": "deleted", "pull_request": {"number": 836}, "comment": {"id": 99}}
        activity.handle("pull_request_review_comment", event)
        assert len(self.comments) == 1
        self.threads.clear()
        activity.handle("pull_request_review_comment", event)
        assert self.comments[0]["deleted"]

    def test_bot_and_empty_review_suppressed(self):
        self.gh_comment["user"] = {"login": "ci[bot]", "type": "Bot"}
        activity.handle("issue_comment", self.conversation())
        self.review["state"] = "COMMENTED"
        self.review["body"] = ""
        activity.handle("pull_request_review", self.review_event())
        assert len(self.comments) == 1
        assert "Inline review discussions" in self.comments[0]["text"]

    def test_ci_failure_recovers_without_success_spam(self):
        run = {"workflow_id": 88, "id": 1001, "name": "Nix build cache", "conclusion": "success",
               "event": "pull_request", "html_url": "https://github.com/joshan-kana/.files/actions/runs/1001",
               "pull_requests": [{"number": 836}]}
        event = {"workflow_run": run}
        activity.handle("workflow_run", event)
        assert not self.comments
        run["conclusion"] = "failure"
        activity.handle("workflow_run", event)
        assert len(self.comments) == 1
        assert "Failed" in self.comments[0]["text"]
        run["conclusion"] = "success"
        run["id"] = 1002
        activity.handle("workflow_run", event)
        assert len(self.comments) == 1
        assert "Recovered" in self.comments[0]["text"]
        run["pull_requests"] = []
        activity.handle("workflow_run", event)
        assert len(self.comments) == 1

    def test_backfill_uses_existing_records_and_does_not_duplicate(self):
        def pages(path):
            if path.startswith("issues/"):
                return [dict(self.gh_comment)]
            if path.startswith("pulls/"):
                return [dict(self.review)]
            raise AssertionError(path)
        with patch.object(activity, "pages", side_effect=pages):
            activity.backfill(836)
            assert len(self.comments) == 3
            activity.backfill(836)
            assert len(self.comments) == 3
        assert len([x for x in self.comments if "Inline review discussions" in x["text"]]) == 1

    def test_ci_out_of_order_delivery_does_not_overwrite_newer_result(self):
        run = {"workflow_id": 88, "id": 1002, "name": "Nix build cache", "conclusion": "failure",
               "event": "pull_request", "html_url": "https://github.com/joshan-kana/.files/actions/runs/1002",
               "pull_requests": [{"number": 836}]}
        activity.handle("workflow_run", {"workflow_run": run})
        run["id"] = 1001
        run["conclusion"] = "success"
        activity.handle("workflow_run", {"workflow_run": run})
        assert "Failed" in self.comments[0]["text"]
        assert "1002" in self.comments[0]["text"]

    def test_initial_push_reconciles_open_pull_requests(self):
        with patch.object(activity, "pages", return_value=[{"number": 836}, {"number": 691}]), \
             patch.object(activity, "backfill") as sync:
            activity.handle("push", {"ref": "refs/heads/main"})
        assert [call.args for call in sync.call_args_list] == [(836,), (691,)]

    def test_manual_reconciliation_targets_one_pr(self):
        with patch.object(activity, "backfill") as sync:
            activity.handle("workflow_dispatch", {"inputs": {"pr_number": "836"}})
        sync.assert_called_once_with(836)

    def test_ci_workflow_dispatch_associates_exact_source_branch_sha(self):
        original = activity.github
        def github(path):
            if path.startswith("pulls?state=open&head="):
                return [{"number": 836, "head": {"sha": "abc123"}},
                        {"number": 999, "head": {"sha": "other"}}]
            return original(path)
        run = {"workflow_id": 88, "id": 1002, "name": "Nix build cache",
               "conclusion": "failure", "event": "workflow_dispatch",
               "html_url": "https://github.com/joshan-kana/.files/actions/runs/1002",
               "head_repository": {"full_name": activity.REPO},
               "head_branch": "feature/example", "head_sha": "abc123", "pull_requests": []}
        with patch.object(activity, "github", side_effect=github):
            activity.handle("workflow_run", {"workflow_run": run})
        assert len(self.comments) == 1
        assert "PR #836" in self.comments[0]["text"]

    def test_duplicate_marker_fails_closed(self):
        event = self.conversation()
        activity.handle("issue_comment", event)
        self.comments.append(dict(self.comments[0], id="7-999"))
        with self.assertRaises(ValueError):
            activity.handle("issue_comment", event)

    def test_user_comments_not_mutated_by_unrelated_source_id(self):
        self.comments.append({"id": "7-1", "text": "Normal YouTrack discussion", "deleted": False})
        activity.handle("issue_comment", self.conversation())
        assert len(self.comments) == 2
        assert self.comments[0]["text"] == "Normal YouTrack discussion"


if __name__ == "__main__":
    unittest.main()
