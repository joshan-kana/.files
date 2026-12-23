"""Native approvals for human-controlled agent operations."""

import hashlib
import json
import re
from pathlib import Path

PATTERNS = [re.compile(pattern) for pattern in json.loads((Path(__file__).parent / "patterns.json").read_text())]

TOOL_FIELDS = {
    "terminal": ("command", "workdir"),
    "process_manage": ("data",),
    "computer_use": ("text",),
    "execute_code": ("code",),
    "browser_exec": ("code",),
    "read_file": ("path",),
    "write_file": ("path", "content"),
    "patch": ("path", "new_string"),
    "search_files": ("path",),
}


def _session_cwd(kwargs):
    """Return the calling session's terminal working directory."""
    task_id = kwargs.get("task_id")
    if not isinstance(task_id, str) or not task_id:
        return None
    try:
        from tools.terminal_tool import tool_session_cwd

        return tool_session_cwd(task_id)
    except Exception:
        return None


def approve(tool_name, args, **kwargs):
    """Request approval for matching tool arguments."""
    fields = TOOL_FIELDS.get(tool_name)
    if not fields:
        return None
    values = [value for field in fields if isinstance((value := args.get(field)), str)]
    if not values:
        return None
    cwd = _session_cwd(kwargs)
    if isinstance(cwd, str) and cwd:
        values.append(cwd)
    text = "\n".join(values)
    for pattern in PATTERNS:
        if pattern.search(text):
            rule = hashlib.sha256(f"{tool_name}:{text}".encode()).hexdigest()[:16]
            return {
                "action": "approve",
                "message": f"Tool call requires manual approval: {text[:2000]}",
                "rule_key": f"agent-approval-policy:{rule}",
            }
    return None


def register(ctx):
    """Register the native pre-tool approval hook."""
    ctx.register_hook("pre_tool_call", approve)
