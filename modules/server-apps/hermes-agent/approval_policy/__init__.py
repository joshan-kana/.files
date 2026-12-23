"""Native approvals and per-session permission modes for human-controlled agent operations."""

import hashlib
import json
import logging
import os
import re
import shlex
from collections.abc import Mapping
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
EXTRA_READ_ONLY_TOOLS = frozenset({"clarify", "video_analyze", "x_search"})


def _mode_key(conversation_id):
    return f"mode:{hashlib.sha256(conversation_id.encode('utf-8')).hexdigest()}"


def _open_store():
    from persistence_assembly import open_persistence, profile_scope

    return open_persistence(profile_scope())


def _resolve_identity(store, session_id):
    """Return ``(conversation_id, problem)`` using the native prompt-cache scope rule.

    Compression lineage root, then the tool-source rotation root when the session
    is its own compression root. Lookup failures are uncertainty, not a new identity.
    """
    if not isinstance(session_id, str) or not session_id.strip():
        return "", "session identity unavailable"
    sid = session_id.strip()
    try:
        lineage = store.lineage.lineage(sid)
    except Exception:
        return "", "session lineage unavailable"
    root = lineage[0] if isinstance(lineage, (list, tuple)) and lineage else None
    if not isinstance(root, str) or not root:
        root = None
    if root == sid:
        try:
            rotated = store.lineage.tool_rotation_root(sid)
        except Exception:
            return "", "session rotation identity unavailable"
        if isinstance(rotated, str) and rotated:
            root = rotated
    return root or sid, ""


def _ensure_state(state):
    if state is None:
        return "permission mode state unavailable"
    try:
        if not state.path.exists():
            if state.data_dir.exists():
                probe = state.get("schema")
                if probe is None and not state.path.exists():
                    return "permission mode state missing"
            else:
                state.set("schema", 1)
    except Exception:
        return "permission mode state unavailable"
    return ""


def _read_mode(state, conversation_id):
    """Return ``(mode, problem)`` from schema-validated plugin-owned state."""
    if not conversation_id:
        return "read-only", "session identity unavailable"
    problem = _ensure_state(state)
    if problem:
        return "read-only", problem
    try:
        with open(state.path, encoding="utf-8-sig") as handle:
            data = json.load(handle)
    except FileNotFoundError:
        return "read-only", "permission mode state missing"
    except Exception as exc:
        logger.warning("permission mode state unavailable; restricting session: %s", exc)
        return "read-only", "permission mode state unavailable"
    schema = data.get("schema") if isinstance(data, dict) else None
    if not isinstance(schema, int) or isinstance(schema, bool) or schema != 1:
        return "read-only", "permission mode state schema invalid"
    value = data.get(_mode_key(conversation_id))
    if value is None:
        return DEFAULT_MODE, ""
    if isinstance(value, str) and value in PERMISSION_MODES:
        return value, ""
    logger.warning("unknown stored permission mode; restricting session")
    return "read-only", "unknown stored permission mode"


def _write_mode(state, conversation_id, mode):
    """Persist *mode*; returns ``(error, uncertain)``."""
    if not conversation_id:
        return "session identity unavailable", False
    problem = _ensure_state(state)
    if problem:
        return problem, False
    try:
        state.set(_mode_key(conversation_id), "read-only" if mode == "read-only" else None)
    except Exception as exc:
        return str(exc), True
    actual, problem = _read_mode(state, conversation_id)
    if problem or actual != mode:
        return (problem or "permission mode did not persist"), True
    return None, False


def _live_yolo_active_now():
    """Native process/session YOLO for the active pre-tool-call context.

    Deliberately excludes the profile-wide ``approvals.mode: off`` bypass: that
    is a separate native approval policy and must not remove a session's strict
    read-only block or be reported as session YOLO.
    """
    try:
        from approval import gate

        return bool(
            getattr(gate, "_YOLO_MODE_FROZEN", False)
            or gate.is_current_session_yolo_enabled()
        )
    except Exception:
        return False


def _live_yolo_for_command(session_key="", session_id=""):
    key = session_key.strip() if isinstance(session_key, str) and session_key.strip() else ""
    if not key and isinstance(session_id, str) and session_id.strip():
        key = session_id.strip()
    try:
        from approval import gate

        if getattr(gate, "_YOLO_MODE_FROZEN", False):
            return True
        return bool(key and gate.is_session_yolo_enabled(key))
    except Exception:
        return False


def _persisted_yolo_for_command(store, identity, session_id):
    """Return ``(saved, problem)`` with surface-specific precedence.

    A gateway routing entry owns yolo for gateway-owned sessions; a local session
    row's ``model_config.yolo_mode`` owns it otherwise. Never OR both sources.
    """
    if isinstance(session_id, str) and session_id.strip():
        try:
            entry = store.routing.routing_entry_for_session(session_id.strip())
        except Exception:
            return False, "persisted YOLO state unavailable"
        if isinstance(entry, Mapping):
            if "yolo_toggle" in entry:
                return entry.get("yolo_toggle") is True, ""
            return entry.get("yolo") is True, ""
    if not identity:
        return False, ""
    try:
        tip = store.lineage.tip(identity) or identity
        row = store.sessions.get(tip)
    except Exception:
        return False, "persisted YOLO state unavailable"
    if row is None:
        return False, ""
    config = getattr(row, "model_config", None)
    if not isinstance(config, Mapping):
        return False, "persisted YOLO state unavailable"
    return bool(config.get("yolo_mode")), ""


def _is_read_only_tool(tool_name, args):
    """Read-only gate: native no-effect classification plus explicit safe reads.

    This is a tool-call gate, not an OS or credential isolation boundary.
    """
    if tool_name in EXTRA_READ_ONLY_TOOLS:
        return True
    if tool_name == "desktop_preview":
        # Mixed-action desktop tool: only its read action is read-only.
        return isinstance(args, Mapping) and args.get("action") == "read"
    if tool_name == "kanban_list":
        # Handler runs recompute_ready, which can promote/wake tasks in the board DB.
        return False
    try:
        from tools.results import tool_may_have_side_effect

        if not tool_may_have_side_effect(tool_name):
            return True
    except Exception:
        return False
    return _trusted_mcp_read_only(tool_name)


def _trusted_mcp_read_only(tool_name):
    """Use native public retry-safety classification for trusted MCP readOnlyHint tools."""
    try:
        from tools.mcp import get_runtime_store
        from tools.mcp.policy import RetrySafety, classify_retry_safety
        from tools.mcp.schema import mcp_prefixed_tool_name

        store = get_runtime_store()
        server_name = store.tool_server_names.get(tool_name)
        if not server_name:
            return False
        for hints in store.tool_read_only_hints.values():
            for raw_name in hints:
                if mcp_prefixed_tool_name(server_name, raw_name) == tool_name:
                    return classify_retry_safety(server_name, raw_name) is RetrySafety.SAFE_READ_ONLY
        return False
    except Exception:
        return False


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
    args = args if isinstance(args, Mapping) else {}
    if _live_yolo_active_now():
        return None

    conversation_id = kwargs.get("conversation_id", "")
    if isinstance(conversation_id, str) and conversation_id.strip():
        conversation_id = conversation_id.strip()
        identity_problem = ""
    else:
        conversation_id = ""
        identity_problem = "session identity unavailable"
    mode, problem = _read_mode(state, conversation_id)
    problem = identity_problem or problem

    if mode == "read-only" and not _is_read_only_tool(tool_name, args):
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


def _single_principal_source(source):
    """Gateway session contains one principal (local/CLI sources have no source)."""
    if source is None:
        return True
    try:
        from gateway.session import is_single_principal_session

        return bool(is_single_principal_session(source))
    except Exception:
        return False


def _permission_command(raw_args, *, state=None, session_id="", session_key="", source=None, **_kwargs):
    arg = (raw_args or "").strip().lower()
    if not isinstance(session_id, str) or not session_id.strip():
        return (
            "This chat has no session yet. Run /status (or /context) to create the "
            "session route without starting a model turn, then run /permission read-only."
        )
    try:
        store = _open_store()
    except Exception:
        return "Cannot verify this session's permission state (session store unavailable); nothing changed."
    try:
        conversation_id, identity_problem = _resolve_identity(store, session_id)
        if identity_problem:
            return f"Cannot verify this session's identity ({identity_problem}); nothing changed."
        mode, mode_problem = _read_mode(state, conversation_id)
        live_yolo = _live_yolo_for_command(session_key, session_id)
        saved_yolo, yolo_problem = _persisted_yolo_for_command(store, conversation_id, session_id)

        if arg in ("", "status"):
            parts = []
            if live_yolo:
                parts.append("Effective permission mode: full (native YOLO is active).")
            else:
                parts.append(f"Effective permission mode: {mode}.")
                if saved_yolo:
                    parts.append(
                        "Saved native YOLO state is on and may restore full access on the next "
                        "turn or restart; use /yolo to leave full access."
                    )
            if mode_problem:
                parts.append(f"Recorded permission mode could not be verified ({mode_problem}).")
                state_path = getattr(state, "path", None)
                if state_path is not None:
                    parts.append(
                        f"Recovery: restore {state_path} if available first. Only if a full reset is "
                        "intended, the operator can remove its plugin data directory, which resets all "
                        "saved session permissions to the read-write default, not only this chat."
                    )
            elif live_yolo or saved_yolo:
                parts.append(f"Recorded session mode: {mode}.")
            if yolo_problem:
                parts.append(f"{yolo_problem}.")
            return " ".join(parts)

        if arg == "full":
            return "Full access is controlled by the native /yolo command for this session; use /yolo to toggle it. Nothing changed."

        if arg == "review":
            return (
                "Review & validate is not an in-session Hermes mode: it requires a separately "
                "isolated terminal backend/profile (for example rootless Docker or a remote "
                "sandbox backend) with disposable scratch and no forwarded production credentials; "
                "switching to one is an operator setup decision. Nothing changed."
            )

        if arg not in ("read-only", "read-write"):
            return "Usage: /permission [status|read-only|read-write]. Full access uses the native /yolo command."

        if live_yolo or saved_yolo:
            return (
                "Native YOLO full access is active or saved for this session; use /yolo to leave "
                "full access before changing the /permission mode. Nothing changed."
            )
        if yolo_problem:
            return f"Cannot verify native YOLO state ({yolo_problem}); nothing changed."
        if mode_problem:
            return (
                f"Cannot update this session's permission mode ({mode_problem}); nothing changed. "
                "Restore the plugin state file first; only if a full reset is intended may the operator "
                "remove its data directory, which resets all saved session permissions to read-write defaults."
            )

        if arg == "read-write" and mode == "read-only" and not _single_principal_source(source):
            return (
                "Cannot switch to read-write in a shared session; widening is limited to single-principal "
                "sessions. Nothing changed."
            )

        write_problem, uncertain = _write_mode(state, conversation_id, arg)
        if write_problem:
            if uncertain:
                return (
                    f"Could not confirm permission mode change ({write_problem}); the change may have been "
                    "saved. Check /permission status before retrying."
                )
            return f"Could not set permission mode ({write_problem}); nothing changed."
        if arg == "read-only":
            return (
                "Permission mode for this session: read-only. Non-read tools and shell/process execution "
                "are blocked until the operator switches back to read-write."
            )
        return "Permission mode for this session: read-write. Configured approval rules apply."
    finally:
        try:
            store.close()
        except Exception:
            pass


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
