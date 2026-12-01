#!/usr/bin/env python3
"""Associate a GitHub pull request with its Infrastructure work item."""

import argparse
import json
import os
import re
import subprocess
import urllib.parse
import urllib.request

BASE = "https://infrastructure.youtrack.cloud"
ISSUE_URL = BASE + "/issue/"
LINK = re.compile(r"https://infrastructure\.youtrack\.cloud/issue/(infra-[1-9][0-9]*)\b", re.I)
TITLE = re.compile(r"^(infra-[1-9][0-9]*): ", re.I)


def github(*args):
    return json.loads(subprocess.check_output([
        "gh", "pr", "view", os.environ["PR_NUMBER"],
        "--repo", os.environ["GITHUB_REPOSITORY"], "--json", *args,
    ]))


def youtrack(path, method="GET", data=None):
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


def existing_issue(source):
    offset = 0
    while True:
        query = urllib.parse.urlencode({
            "query": "project: infra", "fields": "idReadable,description",
            "$top": 100, "$skip": offset,
        })
        issues = youtrack("/api/issues?" + query)
        for issue in issues:
            if re.search(r"^Source PR: " + re.escape(source) + r"$",
                         issue.get("description") or "", re.M):
                return issue["idReadable"]
        if len(issues) < 100:
            return None
        offset += len(issues)


def preserve_description(issue_id, source, original):
    content = LINK.sub("", original).strip()
    if not content:
        return
    marker = "Original PR description from " + source
    query = urllib.parse.urlencode({"fields": "text", "$top": 100})
    comments = youtrack(f"/api/issues/{issue_id}/comments?{query}")
    if not any(marker in (comment.get("text") or "") for comment in comments):
        youtrack(f"/api/issues/{issue_id}/comments?fields=id", "POST",
                 {"text": marker + "\n\n" + content})


def link_review(issue_id, number, source):
    issue = youtrack(f"/api/issues/{issue_id}?fields=description")
    description = issue.get("description") or ""
    backlink = f"- [PR #{number}]({source})"
    if backlink in description:
        return
    section = "" if "Code reviews\n" in description else "Code reviews\n\n"
    description = description.rstrip() + "\n\n" + section + backlink
    youtrack(f"/api/issues/{issue_id}?fields=idReadable", "POST",
             {"description": description})


def link(number, complete=False, suggested_summary=None):
    os.environ["PR_NUMBER"] = str(number)
    pr = github("title,body,isDraft,url")
    source = pr["url"]
    body = pr.get("body") or ""
    linked = LINK.search(body)
    titled = TITLE.match(pr["title"])
    issue_id = (linked.group(1) if linked else None) or (
        titled.group(1) if titled else None
    ) or existing_issue(source)

    if not issue_id:
        description = body.strip()
        if description:
            description += "\n\n"
        issue = youtrack("/api/issues?fields=idReadable", "POST", {
            "project": {"id": "0-8"},
            "summary": suggested_summary or pr["title"],
            "description": description + "Source PR: " + source,
            "customFields": [{
                "name": "Status", "$type": "StateIssueCustomField",
                "value": {"name": "In Progress" if pr["isDraft"] else "Review"},
            }],
        })
        issue_id = issue["idReadable"]
        body = ""

    issue = youtrack(f"/api/issues/{issue_id}?fields=idReadable,summary")
    if issue["idReadable"].lower() != issue_id.lower():
        raise ValueError("Work item identity mismatch")
    issue_id = issue["idReadable"]

    link_review(issue_id, number, source)
    title = (issue_id + ": " + " ".join(issue["summary"].split()))[:256]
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
        subprocess.run([
            "gh", "pr", "edit", str(number),
            "--repo", os.environ["GITHUB_REPOSITORY"], *changes,
        ], check=True)
    print(issue_id)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("number", type=int)
    parser.add_argument("--complete-on-merge", action="store_true")
    parser.add_argument("--summary")
    args = parser.parse_args()
    if not os.environ.get("YOUTRACK_TOKEN"):
        raise SystemExit("YOUTRACK_TOKEN is not configured")
    link(args.number, args.complete_on_merge, args.summary)
