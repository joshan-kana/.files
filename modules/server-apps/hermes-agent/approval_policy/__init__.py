"""Native approvals and per-session permission modes for human-controlled agent operations."""

import hashlib
import json
import logging
import os
import re
import shlex
from pathlib import Path

logger = logging.getLogger(__name__)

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

PERMISSION_MODES = ("read-only", "read-write")
DEFAULT_MODE = "read-write"
# Fail-closed allowlist for strict read-only sessions. Everything else,
# including shell execution, file mutation, process control, browser
# automation, MCP/plugin tools, and delegation, is blocked.
READ_ONLY_TOOLS = frozenset(
    {
        "clarify",
        "desktop_preview",
        "kanban_attachments",
        "kanban_list",
        "kanban_show",
        "read_file",
        "read_terminal",
        "read_window_below",
        "search_files",
        "session_search",
        "skill_view",
        "skills_list",
        "video_analyze",
        "vision_analyze",
        "web_extract",
        "web_search",
        "x_search",
    }
)


def _mode_key(conversation_id):
    """Return the plugin-state key for one compression-stable conversation."""
    digest = hashlib.sha256(conversation_id.encode("utf-8")).hexdigest()
    return f"mode:{digest}"


def _lineage_root(session_id):
    """Resolve a compressed session id back to its conversation root."""
    try:
        from persistence_assembly import open_persistence, profile_scope

        store = open_persistence(profile_scope())
        try:
            lineage = store.lineage.lineage(session_id)
            root = lineage[0] if isinstance(lineage, (list, tuple)) and lineage else None
            if isinstance(root, str) and root == session_id:
                try:
                    rotated = store.lineage.tool_rotation_root(session_id)
                    if isinstance(rotated, str) and rotated:
                        root = rotated
                except Exception:
                    pass
            return root if isinstance(root, str) and root else ""
        finally:
            store.close()
    except Exception:
        return ""


def _resolve_conversation_id(conversation_id, session_id=""):
    if isinstance(conversation_id, str) and conversation_id.strip():
        return conversation_id.strip()
    sid = session_id.strip() if isinstance(session_id, str) else ""
    if not sid:
        return ""
    return _lineage_root(sid) or sid


def _conversation_identity(session_agent, session_id=""):
    if session_agent is not None:
        try:
            from agent.prompt_cache_scope import conversation_id

            value = conversation_id(session_agent)
            if isinstance(value, str) and value:
                return value
        except Exception:
            pass
    return _resolve_conversation_id("", session_id)


def _native_yolo_active(session_key=""):
    """Return whether Hermes' native full-access bypass is active."""
    try:
        from approval import gate

        if getattr(gate, "_YOLO_MODE_FROZEN", False):
            return True
        if isinstance(session_key, str) and session_key:
            return bool(gate.is_session_yolo_enabled(session_key))
        return bool(gate.is_current_session_yolo_enabled())
    except Exception:
        return False


def _stored_mode(state, conversation_id):
    """Return ``(mode, problem)``; unavailable/unknown state restricts access."""
    if state is None or not conversation_id:
        return DEFAULT_MODE, ""
    try:
        value = state.get(_mode_key(conversation_id))
    except Exception as exc:
        logger.warning("permission mode state unavailable; restricting session: %s", exc)
        return "read-only", "permission mode state unavailable"
    if value is None:
        return DEFAULT_MODE, ""
    if isinstance(value, str) and value in PERMISSION_MODES:
        return value, ""
    logger.warning("unknown stored permission mode; restricting session")
    return "read-only", "unknown stored permission mode"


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


def _approve(tool_name, args, state=None, **kwargs):
    """Request approval, or block mutations under strict read-only mode."""
    if _native_yolo_active():
        return None

    conversation_id = _resolve_conversation_id(kwargs.get("conversation_id"), kwargs.get("session_id"))
    mode, problem = _stored_mode(state, conversation_id)
    if mode == "read-only" and tool_name not in READ_ONLY_TOOLS:
        if problem:
            return {
                "action": "block",
                "message": (
                    f"Blocked: session permission mode could not be verified ({problem}); "
                    f"{tool_name} is not allowed while restricted to read-only access."
                ),
            }
        return {
            "action": "block",
            "message": (
                f"Blocked by this session's read-only permission mode: {tool_name} is not allowed. "
                "Read-only investigation tools remain available; the operator can switch the session "
                "to read-write with /permission read-write."
            ),
        }

    fields = TOOL_FIELDS.get(tool_name)
    if not fields:
        return None
    args = args if isinstance(args, dict) else {}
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


def approve(tool_name, args, **kwargs):
    """Request approval for matching tool arguments."""
    return _approve(tool_name, args, **kwargs)


def _permission_command(raw_args, *, state=None, session_agent=None, session_id="", session_key="", **_kwargs):
    arg = (raw_args or "").strip().lower()
    conversation_id = _conversation_identity(session_agent, session_id)
    if not conversation_id:
        return "This command needs an active session."

    yolo = _native_yolo_active(session_key or session_id)
    if arg in ("", "status", "show", "current"):
        mode, problem = _stored_mode(state, conversation_id)
        effective = "full (native YOLO)" if yolo else mode
        parts = [f"Effective permission mode: {effective}."]
        if yolo:
            parts.append(f"Recorded session mode: {mode}; use /yolo to leave full access.")
        if problem:
            parts.append(f"{problem}.")
        return " ".join(parts)

    if arg in ("read-only", "readonly", "strict"):
        if state is None:
            return "Permission mode state is unavailable; nothing changed."
        try:
            state.set(_mode_key(conversation_id), "read-only")
        except Exception as exc:
            return f"Could not set permission mode: {exc}"
        if yolo:
            return (
                "Recorded session mode: read-only. Native YOLO full access is still active; "
                "use /yolo to leave full access for the restriction to apply."
            )
        return (
            "Permission mode for this session: read-only. Non-read tools and shell/process execution "
            "are blocked until the operator switches back to read-write."
        )

    if arg in ("read-write", "readwrite", "default", "reset"):
        if state is None:
            return "Permission mode state is unavailable; nothing changed."
        try:
            state.set(_mode_key(conversation_id), None)
        except Exception as exc:
            return f"Could not set permission mode: {exc}"
        if yolo:
            return "Recorded session mode: read-write. Native YOLO full access is still active; use /yolo to leave full access."
        return "Permission mode for this session: read-write. Configured approval rules apply."

    if arg in ("full", "yolo", "yolo-mode"):
        return "Full access is controlled by the native /yolo command for this session; use /yolo to toggle it. Nothing changed."

    if arg in ("review", "review-and-validate", "review-validate"):
        return "Review & validate requires an isolated Hermes terminal backend/profile and is not an in-session mode; nothing changed."

    return "Usage: /permission [status|read-only|read-write]. Full access uses the native /yolo command."


def register(ctx):
    """Register the native pre-tool approval hook and permission command."""
    state = getattr(ctx, "state", None)
    ctx.register_hook(
        "pre_tool_call",
        lambda tool_name, args, **kwargs: _approve(tool_name, args, state=state, **kwargs),
    )
    register_command = getattr(ctx, "register_command", None)
    if register_command is not None:
        register_command(
            "permission",
            lambda raw_args, **kwargs: _permission_command(raw_args, state=state, **kwargs),
            description="Show or set this session's permission mode",
            args_hint="[status|read-only|read-write]",
            argument_mode="text",
        )
