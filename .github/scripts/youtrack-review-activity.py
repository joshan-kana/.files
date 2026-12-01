"""Keep actionable GitHub pull request discussion visible in YouTrack."""

import argparse
import json
import os
import re
import subprocess
import urllib.parse
import urllib.request

BASE = "https://infrastructure.youtrack.cloud"
REPO = "joshan-kana/.files"
CANONICAL = re.compile(r"https://infrastructure\.youtrack\.cloud/issue/(infra-[1-9][0-9]*)", re.IGNORECASE)
TITLE = re.compile(r"^(infra-[1-9][0-9]*): ", re.IGNORECASE)
MARKER = "github-pr-activity:v1"


class GitHubNotFound(Exception):
    pass


def github(path):
    result = subprocess.run(
        ["gh", "api", "--method", "GET", f"repos/{REPO}/{path}"],
        capture_output=True, text=True, check=False,
    )
    if result.returncode:
        if "HTTP 404" in result.stderr:
            raise GitHubNotFound(path)
        raise RuntimeError("GitHub API request failed: " + result.stderr[:400])
    return json.loads(result.stdout)


def graph(query, number, cursor=None):
    args = ["gh", "api", "graphql", "-f", "query=" + query,
            "-F", "number=" + str(number)]
    if cursor:
        args.extend(["-f", "cursor=" + cursor])
    return json.loads(subprocess.check_output(args))["data"]["repository"]["pullRequest"]


def youtrack(path, method="GET", payload=None):
    data = json.dumps(payload).encode() if payload is not None else None
    request = urllib.request.Request(
        BASE + path,
        headers={"Authorization": "Bearer " + os.environ["YOUTRACK_TOKEN"],
                 "Accept": "application/json", "Content-Type": "application/json"},
        data=data,
        method=method,
    )
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.load(response) if method != "DELETE" else None


def issue_for_pr(number):
    pr = github(f"pulls/{number}")
    if ((pr.get("head") or {}).get("repo") or {}).get("full_name") != REPO:
        return None
    match = CANONICAL.fullmatch((pr.get("body") or "").strip())
    title = TITLE.match(pr.get("title") or "")
    if not match or not title or title.group(1).lower() != match.group(1).lower():
        return None
    return match.group(1).lower()


def existing_comments(issue):
    comments = []
    offset = 0
    while True:
        query = urllib.parse.urlencode({"fields": "id,text,deleted", "$top": 100, "$skip": offset})
        page = youtrack(f"/api/issues/{issue}/comments?{query}")
        comments.extend(page)
        if len(page) < 100:
            return comments
        offset += len(page)


def marker(pr, kind, identifier):
    return f"<!-- {MARKER}:{REPO}:pr-{pr}:{kind}-{identifier} -->"


def update_comment(issue, source, text, comments):
    """Update one mirrored object; a stable source marker makes retries idempotent."""
    found = [item for item in comments if source in (item.get("text") or "")]
    if len(found) > 1:
        raise ValueError("Duplicate mirrored GitHub activity records")
    if found:
        current = found[0]
        if not text:
            if not current.get("deleted"):
                youtrack(f"/api/issues/{issue}/comments/{current['id']}?fields=id", "POST", {"deleted": True})
        elif current.get("text") != text or current.get("deleted"):
            youtrack(f"/api/issues/{issue}/comments/{current['id']}?fields=id", "POST",
                     {"text": text, "deleted": False})
    elif text:
        youtrack(f"/api/issues/{issue}/comments?fields=id", "POST", {"text": text})


def original_comment(event, pr, kind):
    item = event.get("comment") if kind == "conversation" else event.get("review")
    if not item or not item.get("id"):
        raise ValueError("Missing comment/review ID in event")
    source = marker(pr, kind, item["id"])
    author = item.get("user") or {}
    if author.get("type") == "Bot" or (author.get("login") or "").endswith("[bot]"):
        return source, None
    if event.get("action") == "deleted":
        return source, None
    if kind == "conversation":
        try:
            current = github(f"issues/comments/{item['id']}")
        except GitHubNotFound:
            return source, None  # Deleted before a create/edit event could be processed.
        state = "PR discussion"
    else:
        current = github(f"pulls/{pr}/reviews/{item['id']}")
        state = {"APPROVED": "Approved", "CHANGES_REQUESTED": "Changes requested",
                 "DISMISSED": "Review dismissed", "COMMENTED": "Review comment"}.get(
                     current.get("state", "").upper(), "Review")
    author = current.get("user") or author
    if author.get("type") == "Bot" or (author.get("login") or "").endswith("[bot]"):
        return source, None
    body = (current.get("body") or "").strip().replace("@", "@\u200b")
    if not body and kind == "conversation":
        return source, None
    if not body and state == "Review comment":
        return source, None
    url = current.get("html_url") or f"https://github.com/{REPO}/pull/{pr}"
    caption = (f"**[{state} on PR #{pr}]({url})** by "
               f"[{author.get('login', 'unknown')}](https://github.com/{author.get('login', 'unknown')})")
    if current.get("created_at"):
        caption += f" · {current['created_at']}"
    return source, caption + ("\n\n" + body if body else "") + "\n\n" + source


THREADS_QUERY = """query($number:Int!,$cursor:String){
  repository(owner:"joshan-kana",name:".files"){
    pullRequest(number:$number){
      reviewThreads(first:100,after:$cursor){
        nodes{isResolved comments(first:1){nodes{url}}}
        pageInfo{hasNextPage endCursor}
      }
    }
  }
}"""


def thread_summary(pr):
    count = unresolved = 0
    links = []
    cursor = None
    while True:
        result = graph(THREADS_QUERY, pr, cursor)["reviewThreads"]
        for thread in result["nodes"]:
            count += 1
            if not thread["isResolved"]:
                unresolved += 1
                if len(links) < 5:
                    comments = thread.get("comments") or {}
                    nodes = comments.get("nodes") or []
                    if nodes:
                        links.append(nodes[0]["url"])
        if not result["pageInfo"]["hasNextPage"]:
            break
        cursor = result["pageInfo"]["endCursor"]
    if not count:
        return None
    summary = (f"**[Inline review discussions on PR #{pr}]"
               f"(https://github.com/{REPO}/pull/{pr}/files)**\n\n"
               f"{unresolved} unresolved of {count} threads at the last review event. "
               "Resolve and reply on GitHub; thread details are not duplicated here.")
    if links:
        summary += "\n\nOpen threads: " + ", ".join(f"[#{i}]({url})" for i, url in enumerate(links, 1))
    return summary + "\n\n" + marker(pr, "threads", 0)


def sync_threads(issue, number, comments):
    update_comment(issue, marker(number, "threads", 0), thread_summary(number), comments)


def sync_ci(event, comments, issue, number):
    run = event["workflow_run"]
    if run.get("conclusion") not in ("success", "failure", "timed_out"):
        return
    if run.get("event") not in ("pull_request", "pull_request_target", "push", "workflow_dispatch"):
        return
    identity = run["workflow_id"]
    label = {"success": "Recovered", "failure": "Failed", "timed_out": "Timed out"}[run["conclusion"]]
    url = run["html_url"]
    source = marker(number, "ci", identity)
    previous = next((item for item in comments if source in (item.get("text") or "")), None)
    if run["conclusion"] == "success" and not previous:
        return
    if previous:
        earlier = re.search(r"Last completed run: ([0-9]+), attempt ([0-9]+)", previous.get("text") or "")
        if earlier and ((int(earlier.group(1)), int(earlier.group(2))) >
                        (int(run["id"]), int(run.get("run_attempt", 1)))):
            return
    note = (f"**[{run['name']} on PR #{number}]({url}): {label}**\n\n"
            f"Last completed run: {run['id']}, attempt {run.get('run_attempt', 1)}. "
            "Review the checks and logs in GitHub.\n\n" + source)
    update_comment(issue, source, note, comments)


def pages(path):
    """Enumerate GitHub results without relying on the REST default page size."""
    page = 1
    while True:
        separator = "&" if "?" in path else "?"
        batch = github(f"{path}{separator}per_page=100&page={page}")
        yield from batch
        if len(batch) < 100:
            return
        page += 1


def backfill(number):
    issue = issue_for_pr(number)
    if not issue:
        return
    comments = existing_comments(issue)
    for comment in pages(f"issues/{number}/comments"):
        source, text = original_comment({"action": "created", "comment": comment}, number, "conversation")
        update_comment(issue, source, text, comments)
    for review in pages(f"pulls/{number}/reviews"):
        if review.get("state", "").upper() == "PENDING":
            continue
        source, text = original_comment({"action": "submitted", "review": review}, number, "review")
        update_comment(issue, source, text, comments)
    sync_threads(issue, number, existing_comments(issue))


def handle(event_name, event):
    if event_name == "issue_comment":
        if "pull_request" not in (event.get("issue") or {}):
            return
        number = event["issue"]["number"]
        kind = "conversation"
    elif event_name in ("pull_request_review", "pull_request_review_comment"):
        number = event["pull_request"]["number"]
        kind = "review" if event_name == "pull_request_review" else "threads"
    elif event_name in ("workflow_dispatch", "push"):
        requested = (event.get("inputs") or {}).get("pr_number") or ""
        if requested:
            if not requested.isdecimal() or int(requested) < 1:
                raise ValueError("Expected a pull request number")
            backfill(int(requested))
        else:
            for pr in pages("pulls?state=open"):
                backfill(pr["number"])
        return
    elif event_name == "workflow_run":
        run = event.get("workflow_run") or {}
        linked = run.get("pull_requests") or []
        if not linked and (run.get("head_repository") or {}).get("full_name") == REPO:
            branch = run.get("head_branch") or ""
            if branch:
                candidates = github("pulls?state=open&head=" + urllib.parse.quote("joshan-kana:" + branch))
                linked = [p for p in candidates if (p.get("head") or {}).get("sha") == run.get("head_sha")]
        for pr in linked:
            number = pr.get("number")
            if not number:
                continue
            issue = issue_for_pr(number)
            if issue:
                sync_ci(event, existing_comments(issue), issue, number)
        return
    else:
        raise ValueError("Unsupported GitHub event")

    issue = issue_for_pr(number)
    if not issue:
        return
    comments = existing_comments(issue)
    if kind in ("conversation", "review"):
        source, text = original_comment(event, number, kind)
        update_comment(issue, source, text, comments)
    else:
        sync_threads(issue, number, comments)
        return
    if kind == "review":
        sync_threads(issue, number, existing_comments(issue))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--event")
    parser.add_argument("--payload")
    parser.add_argument("--backfill-pr", type=int)
    args = parser.parse_args()
    if os.environ.get("GITHUB_REPOSITORY") != REPO or not os.environ.get("YOUTRACK_TOKEN"):
        raise SystemExit("Expected repository and YouTrack credentials are required")
    if args.backfill_pr is not None:
        if args.backfill_pr < 1:
            parser.error("Expected a positive pull request number")
        backfill(args.backfill_pr)
    elif args.event and args.payload:
        with open(args.payload, encoding="utf-8") as source:
            handle(args.event, json.load(source))
    else:
        parser.error("Expected an event and payload, or a pull request to reconcile")
