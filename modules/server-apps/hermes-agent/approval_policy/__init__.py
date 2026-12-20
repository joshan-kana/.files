"""Native approvals for human-controlled agent operations."""

import hashlib
import json
import re
from pathlib import Path

RULES = [
    (
        rule["reason"],
        [re.compile(pattern) for pattern in rule["patterns"]],
    )
    for rule in json.loads((Path(__file__).parent / "patterns.json").read_text())
]


def approve(tool_name, args, **kwargs):
    """Request approval for matching terminal commands."""
    if tool_name != "terminal":
        return None
    command = args.get("command")
    if not isinstance(command, str):
        return None
    for reason, patterns in RULES:
        if any(pattern.search(command) for pattern in patterns):
            rule = hashlib.sha256(f"{reason}\0{command}".encode()).hexdigest()[:16]
            return {
                "action": "approve",
                "message": f"{reason}: {command}",
                "rule_key": f"agent-approval-policy:{rule}",
            }
    return None


def register(ctx):
    """Register the native pre-tool approval hook."""
    ctx.register_hook("pre_tool_call", approve)
