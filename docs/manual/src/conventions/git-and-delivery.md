# Git and delivery

Work items, pull requests, and completion follow the [repository work workflow](https://github.com/joshan-kana/infrastructure-docs/blob/main/docs/REPOSITORY_WORKFLOW.md).

## Working changes

Use an isolated worktree and a topic branch for each change. Coordinate overlapping edits and preserve unrelated work. Commit only source and intentional deliverables.

## History and review

- Keep a pull request focused on one coherent change. Separate mechanical moves from behavioral changes where practical.
- Give each commit a single reviewable purpose.
- Reconcile with the target branch without discarding concurrent changes. Use lease-protected force pushes after an intentional rebase.
- Preserve published default-branch history; make corrections through reviewable follow-up changes.

## Delivery

Record [validation](validation.md) results in the pull request. Follow the relevant deployment runbook.
