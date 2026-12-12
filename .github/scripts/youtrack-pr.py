#!/usr/bin/env python3
"""Associate a GitHub pull request with its Infrastructure work item."""

import argparse
import json
import os
import re
import subprocess
import sys
import urllib.parse
import urllib.request

BASE = "https://infrastructure.youtrack.cloud"
ISSUE_URL = BASE + "/issue/"
LINK = re.compile(r"https://infrastructure\.youtrack\.cloud/issue/(infra-[1-9][0-9]*)\b", re.IGNORECASE)
TITLE = re.compile(r"\b(infra-[1-9][0-9]*)\b", re.IGNORECASE)
REVIEW_LINK = re.compile(r"(?m)^- \[PR #(\d+)\]\(https://github\.com/joshan-kana/\.files/pull/\1\)$")
REVIEW_STATUS_TAG = "Sync PR review status"


def github(*args):
    """Read the configured pull request fields through the GitHub CLI."""
    return json.loads(
        subprocess.check_output(
            [
                "gh",
                "pr",
                "view",
                os.environ["PR_NUMBER"],
                "--repo",
                os.environ["GITHUB_REPOSITORY"],
                "--json",
                *args,
            ]
        )
    )


def youtrack(path, method="GET", data=None):
    """Send an authenticated JSON request to the YouTrack API."""
    request = urllib.request.Request(
        BASE + path,
        headers={
            "Authorization": "Bearer " + os.environ["YOUTRACK_TOKEN"],
            "Accept": "application/json",
            "Content-Type": "application/json",
        },
        method=method,
        data=json.dumps(data).encode() if data is not None else None,
    )
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.load(response)


def review_status_tag():
    """Find the tag that permits PR review readiness to update work-item status."""
    query = urllib.parse.urlencode({"query": REVIEW_STATUS_TAG, "fields": "id,name"})
    tags = youtrack("/api/tags?" + query)
    matches = [tag["id"] for tag in tags if tag["name"] == REVIEW_STATUS_TAG]
    if len(matches) != 1:
        raise ValueError("Expected one YouTrack review-status tag")
    return matches[0]


def review_section(description):
    """Locate the PR backlinks within the Code reviews section."""
    heading = re.search(r"(?m)^## Code reviews$", description)
    if not heading:
        return None
    following = re.search(r"(?m)^#{1,6} ", description[heading.end() :])
    return heading.end(), heading.end() + following.start() if following else len(description)


def managed_review(issue, number):
    """Check whether this issue delegates review readiness to its first PR."""
    description = issue.get("description") or ""
    section = review_section(description)
    if not section:
        return False
    links = REVIEW_LINK.findall(description, *section)
    return links[:1] == [str(number)] and any(tag["name"] == REVIEW_STATUS_TAG for tag in issue.get("tags") or [])


def existing_issue(number, source):
    """Recover the primary work item without mistaking a contextual backlink for ownership."""
    backlink = f"- [PR #{number}]({source})"
    offset = 0
    matches = []
    owners = []
    while True:
        query = urllib.parse.urlencode(
            {
                "query": f"project: infra description: {{{source}}}",
                "fields": "idReadable,description,tags(name)",
                "$top": 100,
                "$skip": offset,
            }
        )
        issues = youtrack("/api/issues?" + query)
        for issue in issues:
            if backlink not in (issue.get("description") or "").splitlines():
                continue
            matches.append(issue["idReadable"])
            if managed_review(issue, number):
                owners.append(issue["idReadable"])
        if len(issues) < 100:
            break
        offset += len(issues)
    if len(owners) == 1:
        return owners[0]
    if len(owners) > 1 or len(matches) > 1:
        raise ValueError("Multiple YouTrack issues link this PR; restore its canonical issue URL in the PR body")
    return matches[0] if matches else None


def preserve_description(issue_id, source, original):
    """Save a prior PR description as a YouTrack comment once."""
    content = LINK.sub("", original).strip()
    if not content:
        return
    marker = "Original PR description from " + source
    query = urllib.parse.urlencode({"fields": "text", "$top": 100})
    comments = youtrack(f"/api/issues/{issue_id}/comments?{query}")
    if not any(marker in (comment.get("text") or "") for comment in comments):
        youtrack(f"/api/issues/{issue_id}/comments?fields=id", "POST", {"text": marker + "\n\n" + content})


def link_review(issue_id, number, source, generated_description=None):
    """Synchronize the review backlink and its optional generated description."""
    issue = youtrack(f"/api/issues/{issue_id}?fields=description")
    original = issue.get("description") or ""
    description = original
    backlink = f"- [PR #{number}]({source})"
    if backlink not in description.splitlines():
        section = review_section(description)
        if not section:
            prefix = description.rstrip()
            description = (prefix + "\n\n" if prefix else "") + "## Code reviews\n\n" + backlink
        else:
            start, end = section
            reviews = list(REVIEW_LINK.finditer(description, start, end))
            position = reviews[-1].end() if reviews else start
            description = description[:position] + ("\n" if reviews else "\n\n") + backlink + description[position:]

    if generated_description is not None:
        start = f"<!-- generated-pr-description:{number} -->"
        end = f"<!-- /generated-pr-description:{number} -->"
        report = f"{start}\n\n{generated_description.strip()}\n\n{end}"
        if start in description or end in description:
            before, opening, remainder = description.partition(start)
            _, closing, after = remainder.partition(end)
            if not opening or not closing or description.count(start) != 1 or description.count(end) != 1:
                raise ValueError("Invalid generated description markers")
            description = before + report + after
        else:
            description = report + "\n\n" + description

    if description != original:
        youtrack(f"/api/issues/{issue_id}?fields=idReadable", "POST", {"description": description})


def sync_review_status(issue_id, number, event):
    """Update review readiness only for the delegated originating PR."""
    transitions = {
        "ready_for_review": ("In Progress", "Review"),
        "converted_to_draft": ("Review", "In Progress"),
    }
    if event not in transitions:
        return

    issue = youtrack(f"/api/issues/{issue_id}?fields=description,tags(name),customFields(name,value(name))")
    if not managed_review(issue, number):
        return

    current, target = transitions[event]
    if not any(
        field["name"] == "Status" and (field.get("value") or {}).get("name") == current for field in issue.get("customFields") or []
    ):
        return

    youtrack(
        f"/api/issues/{issue_id}?fields=idReadable",
        "POST",
        {
            "customFields": [
                {
                    "name": "Status",
                    "$type": "StateIssueCustomField",
                    "value": {"name": target},
                }
            ],
        },
    )


def link(number, complete=False, suggested_summary=None, review_event=None, generated_description=None):
    """Associate a PR with its issue and synchronize review metadata."""
    os.environ["PR_NUMBER"] = str(number)
    pr = github("title,body,isDraft,url")
    source = pr["url"]
    body = pr.get("body") or ""
    linked = LINK.search(body)
    titled = TITLE.search(pr["title"])
    issue_id = (linked.group(1) if linked else None) or (titled.group(1) if titled else None) or existing_issue(number, source)

    if not issue_id:
        description = body.strip()
        if description:
            description += "\n\n"
        issue = youtrack(
            "/api/issues?fields=idReadable",
            "POST",
            {
                "project": {"id": "0-8"},
                "summary": suggested_summary or pr["title"],
                "description": description + f"## Code reviews\n\n- [PR #{number}]({source})",
                "tags": [{"id": review_status_tag()}],
                "customFields": [
                    {
                        "name": "Status",
                        "$type": "StateIssueCustomField",
                        "value": {"name": "In Progress" if pr["isDraft"] else "Review"},
                    }
                ],
            },
        )
        issue_id = issue["idReadable"]
        body = ""

    issue = youtrack(f"/api/issues/{issue_id}?fields=idReadable,summary")
    if issue["idReadable"].lower() != issue_id.lower():
        raise ValueError("Work item identity mismatch")
    issue_id = issue["idReadable"]

    link_review(issue_id, number, source, generated_description)
    sync_review_status(issue_id, number, review_event)
    title = issue_id + ": " + " ".join(issue["summary"].split())
    if titled and titled.group(1).lower() == issue_id.lower():
        _, separator, subtitle = pr["title"].partition(" · ")
        if separator and not title.endswith(" · " + subtitle):
            title += separator + subtitle
    title = title[:256]
    url = ISSUE_URL + issue_id
    changes = []
    if pr["title"] != title:
        changes.extend(["--title", title])
    if body.strip() != url:
        preserve_description(issue_id, source, body)
        changes.extend(["--body", url])
    if complete:
        changes.extend(["--add-label", "complete-issue-on-merge"])
    if changes:
        subprocess.run(
            [
                "gh",
                "pr",
                "edit",
                str(number),
                "--repo",
                os.environ["GITHUB_REPOSITORY"],
                *changes,
            ],
            check=True,
        )
    print(issue_id)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("number", type=int)
    parser.add_argument("--complete-on-merge", action="store_true")
    parser.add_argument("--summary")
    parser.add_argument("--description", help="Markdown description, or - to read from stdin")
    parser.add_argument("--review-event", choices=("ready_for_review", "converted_to_draft"))
    args = parser.parse_args()
    if not os.environ.get("YOUTRACK_TOKEN"):
        raise SystemExit("YOUTRACK_TOKEN is not configured")
    description = sys.stdin.read() if args.description == "-" else args.description
    link(args.number, args.complete_on_merge, args.summary, args.review_event, description)
