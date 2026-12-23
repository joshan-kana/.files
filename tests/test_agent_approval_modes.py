"""Behavioral tests for per-session agent approval modes."""

import importlib.util
import json
import os
import tempfile
from pathlib import Path

PLUGIN_DIR = Path(os.environ["HERMES_APPROVAL_POLICY_DIR"])


class FakeState:
    """In-memory permission mode state."""

    def __init__(self, values=None):
        """Initialize with optional stored values."""
        self.values = dict(values or {})

    def get(self, key, default=None):
        """Read a stored value."""
        return self.values.get(key, default)

    def set(self, key, value):
        """Store a value."""
        self.values[key] = value


class BrokenState:
    """Permission state that fails on every access."""

    def get(self, key, default=None):
        """Fail the read."""
        raise RuntimeError("unreadable state")

    def set(self, key, value):
        """Fail the write."""
        raise RuntimeError("unwritable state")


class FakeContext:
    """Capture plugin registrations."""

    def __init__(self):
        """Initialize an empty plugin context."""
        self.hooks = {}
        self.commands = {}
        self.state = FakeState()

    def register_hook(self, name, callback):
        """Record a hook callback."""
        self.hooks[name] = callback

    def register_command(self, name, handler, **kwargs):
        """Record a command handler."""
        self.commands[name] = handler


def load_plugin():
    """Load the approval plugin with temporary generated patterns."""
    temp = tempfile.TemporaryDirectory()
    plugin = Path(temp.name) / "__init__.py"
    plugin.write_text((PLUGIN_DIR / "__init__.py").read_text())
    (Path(temp.name) / "patterns.json").write_text(json.dumps(["gh\\s+pr\\s+merge", "/secret/"]))
    spec = importlib.util.spec_from_file_location("hermes_approval_policy_test", plugin)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module, temp


def make_plugin():
    """Load and register the approval plugin with a fake context."""
    module, temp = load_plugin()
    ctx = FakeContext()
    module.register(ctx)
    return module, ctx, temp


def main():
    """Exercise default, read-only, YOLO, and fail-closed behavior."""
    module, ctx, temp = make_plugin()
    try:
        # Unit tests supply the session identity directly; the runtime identity
        # path is exercised against the packaged Hermes modules separately.
        module._conversation_identity = lambda session_agent=None, session_id="": (session_id, "")
        hook = ctx.hooks["pre_tool_call"]
        command = ctx.commands["permission"]

        # Default read-write mode retains the existing approval rules and no block.
        assert hook("write_file", {"path": "notes.txt", "content": "x"}, conversation_id="conv-1") is None
        answer = hook("terminal", {"command": "gh pr merge 42"}, conversation_id="conv-1")
        assert answer["action"] == "approve"
        assert answer["rule_key"].startswith("agent-approval-policy:")

        # Strict read-only blocks mutating and unbounded execution tools.
        result = command("read-only", session_id="conv-1")
        assert "read-only" in result
        assert "Effective permission mode: read-only" in command("status", session_id="conv-1")
        for tool_name, args in [
            ("write_file", {"path": "notes.txt", "content": "x"}),
            ("patch", {"path": "notes.txt", "new_string": "x"}),
            ("terminal", {"command": "ls"}),
            ("execute_code", {"code": "print(1)"}),
            ("process_manage", {"data": "{}"}),
            ("computer_use", {"text": "click"}),
            ("browser_exec", {"code": "..."}),
            ("delegate_task", {"prompt": "do work"}),
            ("mcp__agent-tools__write", {"path": "/tmp/x"}),
        ]:
            result = hook(tool_name, args, conversation_id="conv-1", session_id="session-a")
            assert result and result["action"] == "block", (tool_name, result)
            assert "read-only" in result["message"]

        # Read-only investigation tools stay available; configured rules still ask for approval.
        assert hook("read_file", {"path": "src/app.py"}, conversation_id="conv-1") is None
        assert hook("search_files", {"path": "src"}, conversation_id="conv-1") is None
        assert hook("web_search", {"query": "nix"}, conversation_id="conv-1") is None
        answer = hook("read_file", {"path": "/secret/key"}, conversation_id="conv-1")
        assert answer and answer["action"] == "approve"

        # Restrictions are session-scoped and survive a fresh plugin/state instance.
        assert hook("write_file", {"path": "b.txt", "content": "x"}, conversation_id="conv-2") is None
        persisted = FakeState(ctx.state.values)
        second_module, _, second_temp = make_plugin()
        try:
            assert second_module._approve("write_file", {"path": "x"}, state=persisted, conversation_id="conv-1")["action"] == "block"
            assert second_module._approve("write_file", {"path": "x"}, state=persisted, conversation_id="conv-2") is None
        finally:
            second_temp.cleanup()

        # Missing identity and unavailable state fail closed rather than granting
        # default write access.
        missing_identity = hook("write_file", {"path": "x"})
        assert missing_identity["action"] == "block"
        unavailable_state = module._approve(
            "write_file",
            {"path": "x"},
            state=None,
            conversation_id="conv-default",
        )
        assert unavailable_state["action"] == "block"
        assert "Effective permission mode: read-only" in module._permission_command("status", state=None, session_id="conv-default")
        assert (
            module._approve(
                "read_file",
                {"path": "x"},
                state=None,
                conversation_id="conv-default",
            )
            is None
        )
        missing_identity_status = command("status")
        assert "Cannot verify this session's identity" in missing_identity_status

        # Native full access (YOLO) overrides the custom policy; removing it restores restrictions.
        original_yolo = module._native_yolo_active
        module._native_yolo_active = lambda *args, **kwargs: True
        try:
            assert hook("write_file", {"path": "x"}, conversation_id="conv-1") is None
            assert hook("terminal", {"command": "gh pr merge 42"}, conversation_id="conv-1") is None
            status = command("status", session_id="conv-1")
            assert "Effective permission mode: full (native YOLO)" in status
            before = dict(ctx.state.values)
            result = command("read-only", session_id="conv-1")
            assert "use /yolo to leave full access before changing" in result
            assert ctx.state.values == before
        finally:
            module._native_yolo_active = original_yolo

        # A restriction stored before entering YOLO returns when YOLO is left.
        assert hook("write_file", {"path": "x"}, conversation_id="conv-1")["action"] == "block"

        # Switching back to read-write clears the restriction.
        result = command("read-write", session_id="conv-1")
        assert "read-write" in result
        assert hook("write_file", {"path": "x"}, conversation_id="conv-1") is None
        answer = hook("terminal", {"command": "gh pr merge 42"}, conversation_id="conv-1")
        assert answer and answer["action"] == "approve"

        # Unknown, review, full, and invalid selections do not change state.
        before = dict(ctx.state.values)
        for arg in ["review", "full", "bogus"]:
            result = command(arg, session_id="conv-2")
            assert isinstance(result, str) and result
        assert ctx.state.values == before

        # Corrupt or unknown stored state fails closed toward strict read-only.
        ctx.state.values[module._mode_key("conv-3")] = "unexpected"
        assert hook("write_file", {"path": "x"}, conversation_id="conv-3")["action"] == "block"
        assert hook("read_file", {"path": "x"}, conversation_id="conv-3") is None

        broken = BrokenState()
        assert module._approve("write_file", {"path": "x"}, state=broken, conversation_id="conv-4")["action"] == "block"
    finally:
        temp.cleanup()

    print("Hermes approval mode tests passed")


if __name__ == "__main__":
    main()
