"""Native approvals and per-session permission modes for human-controlled agent operations."""

import contextlib
import hashlib
import json
import logging
import os
import re
import shlex
import uuid
from collections.abc import Mapping
from pathlib import Path

logger = logging.getLogger(__name__)

RULE_CONFIG = json.loads((Path(__file__).parent / "patterns.json").read_text())
RULES = {name: [re.compile(pattern) for pattern in patterns] for name, patterns in RULE_CONFIG["rules"].items()}
FAMILY_RULES = frozenset(RULE_CONFIG["families"])
SCRATCH = RULE_CONFIG["scratch"]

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

PERMISSION_MODES = ("read-only", "read-write", "scratch")
APPROVAL_EXCEPTIONS = ("ask", "block")
DEFAULT_MODE = "read-write"
DEFAULT_EXCEPTIONS = "block"
LEGACY_MODES = {
    "read-only": ("read-only", "block"),
    "read-only-ask": ("read-only", "ask"),
    "read-write": ("read-write", "ask"),
    "read-write-block": ("read-write", "block"),
    "scratch": ("scratch", DEFAULT_EXCEPTIONS),
}
EXTRA_READ_ONLY_TOOLS = frozenset({"clarify", "video_analyze", "x_search"})


def _source_key(conversation_id):
    return f"source:{hashlib.sha256(conversation_id.encode('utf-8')).hexdigest()}"


def _scratch_source(state, conversation_id):
    if not conversation_id:
        return None
    value = state.get(_source_key(conversation_id))
    if not isinstance(value, str) or not os.path.isdir(value):
        return None
    return value


def _scratch_command(command, source, conversation_id):
    scratch = Path(SCRATCH["root"]) / hashlib.sha256((conversation_id + "\0" + source).encode()).hexdigest()
    scratch.mkdir(parents=True, exist_ok=True, mode=0o700)
    scratch.chmod(0o700)
    argv = [
        SCRATCH["bwrap"],
        "--unshare-user",
        "--unshare-pid",
        "--unshare-net",
        "--die-with-parent",
        "--ro-bind",
        "/nix/store",
        "/nix/store",
        "--ro-bind",
        "/nix/var/nix/daemon-socket",
        "/nix/var/nix/daemon-socket",
        "--ro-bind",
        source,
        "/source",
        "--bind",
        str(scratch),
        "/workspace",
        "--proc",
        "/proc",
        "--dev",
        "/dev",
        "--tmpfs",
        "/tmp",
        "--clearenv",
        "--setenv",
        "HOME",
        "/workspace",
        "--setenv",
        "PATH",
        SCRATCH["path"],
        "--setenv",
        "GIT_OPTIONAL_LOCKS",
        "0",
        "--setenv",
        "NIX_REMOTE",
        "daemon",
        "--chdir",
        "/workspace",
        "--",
        SCRATCH["shell"],
        "-c",
        command,
    ]
    return shlex.join(argv)


def _mode_key(conversation_id):
    return f"mode:{hashlib.sha256(conversation_id.encode('utf-8')).hexdigest()}"


def _exceptions_key(conversation_id):
    return f"exceptions:{hashlib.sha256(conversation_id.encode('utf-8')).hexdigest()}"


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


def _read_policy(state, conversation_id):
    """Return ``(mode, exceptions, problem)`` from schema-validated plugin-owned state."""
    if not conversation_id:
        return "read-only", "block", "session identity unavailable"
    problem = _ensure_state(state)
    if problem:
        return "read-only", "block", problem
    try:
        with open(state.path, encoding="utf-8-sig") as handle:
            data = json.load(handle)
    except FileNotFoundError:
        return "read-only", "block", "permission mode state missing"
    except Exception as exc:
        logger.warning("permission mode state unavailable; restricting session: %s", exc)
        return "read-only", "block", "permission mode state unavailable"
    schema = data.get("schema") if isinstance(data, dict) else None
    if not isinstance(schema, int) or isinstance(schema, bool) or schema != 1:
        return "read-only", "block", "permission mode state schema invalid"
    value = data.get(_mode_key(conversation_id))
    if value is None:
        mode, legacy_exceptions = DEFAULT_MODE, DEFAULT_EXCEPTIONS
    elif isinstance(value, str) and value in LEGACY_MODES:
        mode, legacy_exceptions = LEGACY_MODES[value]
    else:
        logger.warning("unknown stored permission mode; restricting session")
        return "read-only", "block", "unknown stored permission mode"
    stored = data.get(_exceptions_key(conversation_id))
    if stored is None:
        exceptions = legacy_exceptions
    elif isinstance(stored, str) and stored in APPROVAL_EXCEPTIONS:
        exceptions = stored
    else:
        logger.warning("unknown stored approval exceptions; restricting session")
        return mode, "block", "unknown stored approval exceptions"
    return mode, exceptions, ""


def _write_policy(state, conversation_id, mode, exceptions):
    """Persist *mode* and *exceptions*; returns ``(error, uncertain)``."""
    if not conversation_id:
        return "session identity unavailable", False
    problem = _ensure_state(state)
    if problem:
        return problem, False
    try:
        state.set(_mode_key(conversation_id), None if mode == DEFAULT_MODE else mode)
        state.set(_exceptions_key(conversation_id), exceptions)
    except Exception as exc:
        return str(exc), True
    actual_mode, actual_exceptions, problem = _read_policy(state, conversation_id)
    if problem or actual_mode != mode or actual_exceptions != exceptions:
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

        return bool(getattr(gate, "_YOLO_MODE_FROZEN", False) or gate.is_current_session_yolo_enabled())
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
        from tools.terminal_tool import (
            _get_env_config,
            resolve_task_overrides,
            tool_session_cwd,
        )

        task_id = task_id or None
        cwd = tool_session_cwd(task_id)
        if cwd:
            return cwd
        overrides = resolve_task_overrides(task_id)
        config = _get_env_config()
        # Before the first command, the local terminal uses its configured
        # workspace. Do not guess a remote/container working directory.
        if overrides.get("env_type", config["env_type"]) == "local":
            return overrides.get("cwd") or config["cwd"]
        return None
    except Exception:
        return None


def _terminal_scope(args, kwargs, cwd):
    """Resolve the execution target before Hermes dispatches the terminal call."""
    device = args.get("device")
    task_id = kwargs.get("task_id") or None
    try:
        from tools.terminal_tool import (
            _get_env_config,
            resolve_task_overrides,
            tool_session_cwd,
        )
        from tools.user_device.binding import (
            device_env_key,
            route_for_task,
            ssh_machine_env_key,
        )
        from tools.user_device.machines import find_agent_machine

        if device in (None, "", "agent"):
            config = _get_env_config() | resolve_task_overrides(task_id)
            if config["env_type"] == "local":
                return ("agent",), cwd
            if config["env_type"] == "ssh":
                return ("agent-ssh", config["ssh_host"], config["ssh_user"], config["ssh_port"]), cwd
        elif device == "user":
            route = route_for_task(task_id)
            if route and (device_id := route.descriptor.get("device_id")):
                return ("user", device_id), tool_session_cwd(device_env_key(route, task_id or "default"))
        elif isinstance(device, str) and (machine := find_agent_machine(device)):
            return ("ssh", device, machine["host"], machine["user"], machine["port"]), tool_session_cwd(
                ssh_machine_env_key(device, task_id or "default")
            )
    except Exception as exc:
        logger.debug("Could not resolve terminal approval target: %s", exc)
    # An unresolved target cannot inherit a remembered approval.
    return ("unresolved", uuid.uuid4().hex), None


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


def _restricted_approval_available():
    """Do not use a native approval route that can bypass restricted-mode consent."""
    try:
        from approval import gate

        return not (gate.is_approval_bypass_active() or gate._yolo_active() or gate._unattended_contexts())
    except Exception:
        return False


def _approval_key(*parts):
    value = json.dumps(parts, sort_keys=True, separators=(",", ":"), ensure_ascii=False)
    return f"agent-approval-policy:{hashlib.sha256(value.encode()).hexdigest()[:32]}"


def _approve(tool_name, args, state=None, **kwargs):
    """Apply the session restriction before the configured approval rules."""
    args = args if isinstance(args, Mapping) else {}
    if _live_yolo_active_now():
        return None

    conversation_id = kwargs.get("conversation_id", "")
    conversation_id = conversation_id.strip() if isinstance(conversation_id, str) else ""
    mode, exceptions, problem = _read_policy(state, conversation_id)
    cwd = _session_cwd(kwargs)
    if mode == "scratch":
        if problem:
            return {"action": "block", "message": f"Scratch permission state unavailable: {problem}."}
        if tool_name == "terminal":
            if args.get("device") not in (None, "", "agent"):
                return {"action": "block", "message": "Scratch forbids remote-device execution."}
            target, _ = _terminal_scope(args, kwargs, cwd)
            command = args.get("command")
            if target != ("agent",) or not isinstance(command, str) or not command.strip():
                return {"action": "block", "message": "Scratch terminal requires a local agent command."}
            try:
                source = _scratch_source(state, conversation_id)
                if source is None:
                    return {"action": "block", "message": "Scratch source unavailable; reselect it with /permission scratch <directory>."}
                return {
                    "action": "modify",
                    "args": {
                        "command": _scratch_command(command, source, conversation_id),
                        "workdir": SCRATCH["host_cwd"],
                        "background": False,
                    },
                }
            except Exception as exc:
                logger.warning("Scratch command preparation failed: %s", exc)
                return {"action": "block", "message": "Scratch execution environment unavailable."}
        if not _is_read_only_tool(tool_name, args):
            return {"action": "block", "message": f"Scratch blocks host-side tool: {tool_name}. Use terminal for disposable writes."}
    target, terminal_cwd = _terminal_scope(args, kwargs, cwd) if tool_name == "terminal" else (None, None)
    scope_parts = (target, terminal_cwd) if target else ()
    if mode == "read-only" and not _is_read_only_tool(tool_name, args):
        if exceptions == "ask" and not problem and _restricted_approval_available():
            return {
                "action": "approve",
                "message": (
                    f"Read-only exception requested: {tool_name}\n"
                    f"Working directory: {terminal_cwd or cwd or 'unknown'}\n{json.dumps(args, ensure_ascii=False)[:2000]}\n"
                    + (
                        "Execution target is unresolved; approval will not be remembered."
                        if target and target[0] == "unresolved"
                        else "Remembered approval covers this exact call in this conversation."
                    )
                ),
                "rule_key": _approval_key("read-only-exception", conversation_id, tool_name, cwd, *scope_parts, args),
            }
        reason = f" ({problem})" if problem else ""
        return {
            "action": "block",
            "message": f"Blocked by read-only permission mode{reason}: {tool_name}. "
            "The operator can enable exceptions with /permission a; "
            "exceptions require an available native human approval route.",
        }

    fields = TOOL_FIELDS.get(tool_name)
    if not fields:
        return None
    values = [value for field in fields if isinstance((value := args.get(field)), str)]
    if not values:
        return None
    if isinstance(cwd, str) and cwd:
        for path in (cwd, *_resolved_paths(tool_name, args, cwd)):
            if path and path not in values:
                values.append(path)
    text = "\n".join(values)
    matches = sorted(name for name, patterns in RULES.items() if any(pattern.search(text) for pattern in patterns))
    if not matches:
        return None
    labels = ", ".join(matches)
    if exceptions == "block":
        return {"action": "block", "message": f"Blocked by configured approval rules: {labels}."}
    # A family grant is scoped to a known target and absolute working directory.
    workdir = args.get("workdir")
    if isinstance(workdir, str) and os.path.isabs(workdir):
        workdir = os.path.normpath(workdir)
    elif terminal_cwd and os.path.isabs(terminal_cwd):
        workdir = _resolve_path(workdir, terminal_cwd) or terminal_cwd
    else:
        workdir = None
    if (
        mode == "read-write"
        and tool_name == "terminal"
        and target[0] != "unresolved"
        and workdir
        and all(name in FAMILY_RULES for name in matches)
    ):
        key = _approval_key(
            "family",
            tool_name,
            target,
            terminal_cwd if target[0] in ("agent", "agent-ssh") else None,
            workdir,
            {name: [pattern.pattern for pattern in RULES[name]] for name in matches},
        )
        target_label = ":".join(map(str, target))
        scope = f"Remembered approval covers the rule family ({labels}) on {target_label} in {workdir}."
    else:
        key = _approval_key(
            "exact",
            mode,
            conversation_id if mode == "read-only" else "",
            tool_name,
            cwd,
            *scope_parts,
            args,
            matches,
        )
        scope = (
            "Remembered approval covers this exact tool call."
            if not target or target[0] != "unresolved"
            else "Execution target is unresolved; approval will not be remembered."
        )
    if mode == "read-only" and not _restricted_approval_available():
        return {"action": "block", "message": "Approval is unavailable in the current read-only context."}
    return {
        "action": "approve",
        "message": f"Tool call requires manual approval ({labels}): {text[:2000]}\n{scope}",
        "rule_key": key,
    }


def _policy_message(mode, exceptions):
    if mode == "scratch":
        return "Commands execute in isolated disposable scratch; selected source is read-only."
    if mode == "read-only":
        if exceptions == "ask":
            return "Non-read tools and configured approval rules require explicit approval; read-only tools remain available."
        return "Non-read tools and shell/process execution are blocked; operations matching configured approval rules are also blocked."
    if exceptions == "ask":
        return "Configured approval rules ask for approval."
    return "Operations matching configured approval rules are blocked."


def _permission_command(raw_args, *, state=None, session_id="", session_key="", **_kwargs):
    original_arg = (raw_args or "").strip()
    arg = original_arg.lower()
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
        mode, exceptions, state_problem = _read_policy(state, conversation_id)
        live_yolo = _live_yolo_for_command(session_key, session_id)
        saved_yolo, yolo_problem = _persisted_yolo_for_command(store, conversation_id, session_id)

        shortcuts = {
            "ro": "read-only",
            "rw": "read-write",
            "n": "read-write",
            "normal": "read-write",
            "s": "scratch",
            "a": "exceptions ask",
            "ask": "exceptions ask",
            "b": "exceptions block",
            "block": "exceptions block",
        }
        arg = shortcuts.get(arg, arg)
        if arg == "scratch" or arg.startswith(("scratch ", "s ")):
            source_arg = original_arg.split(maxsplit=1)[1].strip() if " " in original_arg else ""
            if source_arg:
                source = os.path.realpath(os.path.expanduser(source_arg))
            else:
                source = _scratch_source(state, conversation_id)
                if not source:
                    try:
                        from tools.terminal_tool import get_session_cwd

                        source = get_session_cwd(session_key or session_id)
                    except Exception:
                        source = None
                source = source or SCRATCH["host_cwd"]
            if not os.path.isdir(source) or not os.access(source, os.R_OK | os.X_OK):
                return "Scratch source unavailable. Specify /permission s <directory>; permission unchanged."
            arg = "scratch"
        else:
            source = None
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
            if not state_problem:
                if mode == "scratch":
                    parts.append(f"Scratch source: {_scratch_source(state, conversation_id) or 'unavailable'}.")
                    parts.append("Approval exceptions: not applicable.")
                else:
                    parts.append(f"Approval exceptions: {exceptions}.")
            if arg == "":
                parts.append("Choose: ro (read only), s (scratch), rw (read-write), a (ask), b (block); /yolo for full.")
            if state_problem:
                parts.append(f"Recorded permission state could not be verified ({state_problem}).")
                state_path = getattr(state, "path", None)
                if state_path is not None:
                    parts.append(
                        f"Recovery: restore {state_path} if available first. Only if a full reset is "
                        "intended, the operator can remove its plugin data directory, which resets all "
                        "saved session permissions to the default read-write mode with blocked "
                        "approval exceptions, not only this chat."
                    )
            elif live_yolo or saved_yolo:
                parts.append(f"Recorded session mode: {mode}.")
            if yolo_problem:
                parts.append(f"{yolo_problem}.")
            return " ".join(parts)

        if arg == "full":
            return "Full access is controlled by the native /yolo command for this session; use /yolo to toggle it. Nothing changed."

        changing_exceptions = arg in ("exceptions ask", "exceptions block")
        if changing_exceptions:
            if mode == "scratch":
                return "Scratch uses a disposable execution environment and has no host approval exceptions. Choose another mode explicitly first."
        elif arg not in PERMISSION_MODES:
            return "Usage: /permission [ro|s [directory]|rw|a|b|status]. Full access uses /yolo."

        if live_yolo or saved_yolo:
            return (
                "Native YOLO full access is active or saved for this session; use /yolo to leave "
                "full access before changing the /permission mode. Nothing changed."
            )
        if yolo_problem:
            return f"Cannot verify native YOLO state ({yolo_problem}); nothing changed."
        if state_problem:
            return (
                f"Cannot update this session's permission state ({state_problem}); nothing changed. "
                "Restore the plugin state file first; only if a full reset is intended may the operator "
                "remove its data directory, which resets all saved session permissions to the "
                "default read-write mode with blocked approval exceptions."
            )

        if arg == "scratch":
            try:
                state.set(_source_key(conversation_id), source)
                if _scratch_source(state, conversation_id) != source:
                    return "Scratch source could not be verified; permission unchanged."
            except Exception:
                return "Scratch source could not be saved; permission unchanged."
        if changing_exceptions:
            new_mode = mode
            new_exceptions = "ask" if arg.endswith("ask") else "block"
        else:
            new_mode = arg
            new_exceptions = exceptions
        write_problem, uncertain = _write_policy(state, conversation_id, new_mode, new_exceptions)
        if write_problem:
            if uncertain:
                return (
                    f"Could not confirm permission mode change ({write_problem}); the change may have been "
                    "saved. Check /permission status before retrying."
                )
            return f"Could not set permission mode ({write_problem}); nothing changed."
        exception_display = "not applicable" if new_mode == "scratch" else new_exceptions
        return f"Permission mode: {new_mode}. Approval exceptions: {exception_display}. {_policy_message(new_mode, new_exceptions)}"

    finally:
        with contextlib.suppress(Exception):
            store.close()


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
            args_hint="[ro|s|rw|a|b|status]",
            argument_mode="mixed",
        )
