"""Native approvals for human-controlled agent operations."""

import hashlib
import json
import re
from pathlib import Path

PATTERNS = [re.compile(pattern) for pattern in json.loads((Path(__file__).parent / "patterns.json").read_text())]


def approve(tool_name, args, **kwargs):
    """Request approval for matching terminal commands."""
    if tool_name != "terminal":
        return None
    command = args.get("command")
    if not isinstance(command, str):
        return None
    for pattern in PATTERNS:
        if pattern.search(command):
            rule = hashlib.sha256(command.encode()).hexdigest()[:16]
            return {
                "action": "approve",
                "message": f"Command requires manual approval: {command}",
                "rule_key": f"agent-approval-policy:{rule}",
            }
    return None


def register(ctx):
    """Register the native pre-tool approval hook."""
    ctx.register_hook("pre_tool_call", approve)
