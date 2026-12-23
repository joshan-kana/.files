"""Runtime integration check for the Hermes approval policy plugin.

Run with a Python interpreter that carries Hermes' dependencies and point
``HERMES_AGENT_SITE_PACKAGES`` at the packaged Hermes source tree.
"""

import os
import shutil
import sys
import tempfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
PLUGIN_SOURCE = Path(
    os.environ.get(
        "HERMES_APPROVAL_POLICY_DIR",
        REPO_ROOT / "modules/server-apps/hermes-agent/approval_policy",
    )
)
if site_packages := os.environ.get("HERMES_AGENT_SITE_PACKAGES"):
    sys.path.insert(0, site_packages)


def _prepare_environment(base):
    """Isolate HOME/HERMES_HOME and install the plugin fixture."""
    home = base / "home"
    hermes_home = base / ".hermes"
    home.mkdir()
    hermes_home.mkdir()
    os.environ["HOME"] = str(home)
    os.environ["HERMES_HOME"] = str(hermes_home)
    os.environ["HERMES_MANAGED"] = "false"

    plugin_dir = hermes_home / "plugins" / "agent-approval-policy"
    plugin_dir.mkdir(parents=True)
    shutil.copy2(PLUGIN_SOURCE / "__init__.py", plugin_dir / "__init__.py")
    shutil.copy2(PLUGIN_SOURCE / "plugin.yaml", plugin_dir / "plugin.yaml")
    (plugin_dir / "patterns.json").write_text('["echo approval-probe"]')
    (hermes_home / "config.yaml").write_text("plugins:\n  enabled:\n    - agent-approval-policy\n")
    (hermes_home / ".env").write_text("")
    return base / "home", hermes_home


def main():
    """Exercise visible and compressed identities, restart, YOLO, and rules."""
    base = Path(tempfile.mkdtemp(prefix="hermes-approval-runtime-"))
    try:
        _, hermes_home = _prepare_environment(base)

        from agent.prompt_cache_scope import conversation_id
        from approval import context as approval_context
        from approval import gate as approval_gate
        from hermes_cli.plugins import (
            _dispatch_pre_tool_call_hooks,
            discover_plugins,
            get_plugin_command_handler,
        )
        from persistence.conversation.sessions import NewSession
        from persistence_assembly import open_persistence, profile_scope

        discover_plugins(force=True)
        handler = get_plugin_command_handler("permission")
        assert handler is not None

        store = open_persistence(profile_scope(), eager=True)
        root = "runtime-root"
        child = "runtime-child"
        store.sessions.create(NewSession(session_id=root, source="cli"))
        store.sessions.end(root, "compression")
        store.sessions.create(NewSession(session_id=child, source="cli", parent_session_id=root))

        from types import SimpleNamespace

        agent = SimpleNamespace(session_id=child, _session_db=store, persistence=store)
        cid = conversation_id(agent)
        assert cid == root
        assert list(store.lineage.lineage(child)) == [root, child]

        def hook(tool_name, args):
            """Dispatch a real plugin hook with the runtime identity context."""
            return _dispatch_pre_tool_call_hooks(
                tool_name,
                args,
                session_id=child,
                conversation_id=cid,
                task_id="runtime-task",
            )[0]

        assert "Effective permission mode: read-write" in handler("status", session_id=child, session_key=child, session_agent=agent)
        assert "Effective permission mode: read-write" in handler("status", session_id="brand-new", session_key="brand-new")
        assert "read-only" in handler("read-only", session_id=child, session_key=child, session_agent=agent)
        assert "Blocked by this session's read-only permission mode" in hook("write_file", {"path": "x", "content": "y"})
        assert hook("read_file", {"path": "x"}) is None

        from tools.mcp.models import _resolve_server_key, get_runtime_store
        from tools.mcp.schema import mcp_prefixed_tool_name

        mcp = get_runtime_store()
        server = "probe"
        key = _resolve_server_key(server)
        read_tool = mcp_prefixed_tool_name(server, "read")
        write_tool = mcp_prefixed_tool_name(server, "write")
        with mcp.lock:
            mcp.tool_server_names[read_tool] = server
            mcp.tool_server_names[write_tool] = server
            mcp.tool_read_only_hints[key] = {"read": True, "write": False}
            mcp.trust_levels[key] = "full"
        assert hook(read_tool, {}) is None
        assert "Blocked by this session's read-only permission mode" in hook(write_tool, {})
        with mcp.lock:
            mcp.trust_levels[key] = "untrusted"
        assert "Blocked by this session's read-only permission mode" in hook(read_tool, {})
        with mcp.lock:
            mcp.trust_levels.pop(key, None)
            mcp.tool_read_only_hints.pop(key, None)
            mcp.tool_server_names.pop(read_tool, None)
            mcp.tool_server_names.pop(write_tool, None)

        # A forced plugin reload and fresh persistence handle preserve the mode.
        discover_plugins(force=True)
        assert "Blocked by this session's read-only permission mode" in hook("write_file", {"path": "x", "content": "y"})

        # Native YOLO is the single full-access authority and coordinates with /permission.
        route = "runtime-route"
        token = approval_context.set_current_session_key(route)
        approval_gate.enable_session_yolo(route)
        try:
            status = handler("status", session_id=child, session_key=route, session_agent=agent)
            assert "Effective permission mode: full (native YOLO)" in status
            before = {str(path): path.read_text() for path in (hermes_home / "plugin-data").glob("*/state.json")}
            rejected = handler("read-only", session_id=child, session_key=route, session_agent=agent)
            assert "use /yolo to leave full access before changing" in rejected
            after = {str(path): path.read_text() for path in (hermes_home / "plugin-data").glob("*/state.json")}
            assert after == before
            assert hook("write_file", {"path": "x", "content": "y"}) is None
            assert hook("terminal", {"command": "echo approval-probe"}) is None
        finally:
            approval_gate.disable_session_yolo(route)
            approval_context.reset_current_session_key(token)

        assert "Blocked by this session's read-only permission mode" in hook("write_file", {"path": "x", "content": "y"})

        assert "read-write" in handler("read-write", session_id=child, session_key=child, session_agent=agent)
        message = hook("terminal", {"command": "echo approval-probe"})
        assert message and ("approval" in message.lower() or "BLOCKED" in message), message
        store.close()
    finally:
        shutil.rmtree(base, ignore_errors=True)
    print("Hermes approval runtime integration check passed")


if __name__ == "__main__":
    main()
