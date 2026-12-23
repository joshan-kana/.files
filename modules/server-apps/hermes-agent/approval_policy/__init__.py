"""Native approvals for human-controlled agent operations."""

import hashlib
import json
import os
import re
import shlex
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

PATH_FIELDS = {
    "read_file": ("path",),
    "write_file": ("path",),
    "patch": ("path",),
    "search_files": ("path",),
}


def _session_cwd(kwargs):
    """Return the calling session's terminal working directory."""
    task_id = kwargs.get("task_id")
    if task_id is not None and not isinstance(task_id, str):
        return None
    try:
        from tools.terminal_tool import tool_session_cwd

        return tool_session_cwd(task_id or None)
    except Exception:
        return None


def _resolve_path(value, cwd):
    """Resolve a path-like argument against the session working directory."""
    if not isinstance(value, str) or not value or not cwd:
        return None
    expanded = os.path.expanduser(value)
    if not os.path.isabs(expanded):
        expanded = os.path.join(cwd, expanded)
    return os.path.normpath(expanded)


def _resolved_paths(tool_name, args, cwd):
    """Return cwd-resolved paths mentioned by a tool call."""
    paths = []
    if tool_name == "terminal":
        workdir = _resolve_path(args.get("workdir"), cwd)
        if workdir:
            paths.append(workdir)
        command = args.get("command")
        if isinstance(command, str):
            try:
                tokens = shlex.split(command)
            except ValueError:
                tokens = []
            for token in tokens:
                if "/" not in token and not token.startswith((".", "~")):
                    continue
                path = _resolve_path(token, cwd)
                if path and path not in paths:
                    paths.append(path)
        return paths
    for field in PATH_FIELDS.get(tool_name, ()):
        path = _resolve_path(args.get(field), cwd)
        if path and path not in paths:
            paths.append(path)
    return paths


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
        for path in (cwd, *_resolved_paths(tool_name, args, cwd)):
            if path and path not in values:
                values.append(path)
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
