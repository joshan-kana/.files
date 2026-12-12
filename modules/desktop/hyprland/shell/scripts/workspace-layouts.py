#!/usr/bin/env python3
"""Keep user-selected workspace layouts in Hyprland's native Lua configuration."""

import contextlib
import fcntl
import json
import os
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path

CONFIG = Path(os.environ.get("XDG_CONFIG_HOME", str(Path.home() / ".config"))) / "hypr/workspace-layouts.lua"
LOCK = Path(os.environ["XDG_RUNTIME_DIR"]) / "desktop-shell-workspace-layouts.lock"
HEADER = "-- Generated desktop workspace layouts; edit through the desktop controls.\n"
LAYOUTS = ("dwindle", "master", "scrolling", "monocle")
RULE = re.compile(r'hl\.workspace_rule\(\{ workspace = "([1-9]|10)", layout = "(dwindle|master|scrolling|monocle)" \}\)')


def command(*args):
    """Use the supported compositor utility with a bounded deadline."""
    return subprocess.run(args, check=True, capture_output=True, text=True, timeout=8).stdout.strip()


def read():
    """Reject non-generated Lua instead of overwriting user-authored rules."""
    if not CONFIG.exists():
        return {}
    if CONFIG.is_symlink():
        raise ValueError("The workspace layout file is a symlink")
    source = CONFIG.read_text()
    if not source.startswith(HEADER):
        raise ValueError("Workspace layout file is not managed by the desktop")
    layouts = {}
    for line in source.removeprefix(HEADER).splitlines():
        if not line.strip():
            continue
        match = RULE.fullmatch(line.strip())
        if not match or match[1] in layouts:
            raise ValueError("Unrecognized workspace layout rule")
        layouts[match[1]] = match[2]
    return layouts


def write(layouts):
    """Update only the dedicated native file, using atomic replace."""
    CONFIG.parent.mkdir(parents=True, exist_ok=True)
    contents = HEADER + "".join(
        f'hl.workspace_rule({{ workspace = "{workspace}", layout = "{layouts[workspace]}" }})\n' for workspace in sorted(layouts, key=int)
    )
    descriptor, temporary = tempfile.mkstemp(prefix="workspace-layout-", dir=CONFIG.parent)
    try:
        with os.fdopen(descriptor, "w") as stream:
            stream.write(contents)
            stream.flush()
            os.fsync(stream.fileno())
            os.fchmod(stream.fileno(), 0o600)
        os.replace(temporary, CONFIG)
    finally:
        with contextlib.suppress(FileNotFoundError):
            os.unlink(temporary)


def active():
    """Read actual compositor workspace layout names."""
    return {str(item["id"]): item["tiledLayout"] for item in json.loads(command("hyprctl", "-j", "workspaces")) if item["id"] > 0}


def status():
    """Separate stored rules and actual active workspace layouts."""
    return {"overrides": read(), "current": active()}


def change(workspace, layout):
    """Reload the native config and revert atomically if activation fails."""
    if workspace not in {str(number) for number in range(1, 11)} or layout not in (*LAYOUTS, "default"):
        raise ValueError("Unsupported workspace layout")
    before = read()
    after = dict(before)
    if layout == "default":
        after.pop(workspace, None)
    else:
        after[workspace] = layout
    if before == after:
        return
    previous_content = CONFIG.read_text() if CONFIG.exists() else None
    write(after)
    try:
        command("hyprctl", "reload")
        if layout != "default":
            for _ in range(8):
                current = active()
                if workspace not in current or current[workspace] == layout:
                    break
                time.sleep(0.15)
            else:
                raise ValueError("Compositor did not apply the workspace layout")
    except (OSError, ValueError, subprocess.SubprocessError):
        if previous_content is None:
            CONFIG.unlink(missing_ok=True)
        else:
            write(before)
        with contextlib.suppress(subprocess.SubprocessError):
            command("hyprctl", "reload")
        raise


def main(args):
    """Serialize edits and always return actual state after a requested change."""
    with LOCK.open("a") as handle:
        fcntl.flock(handle, fcntl.LOCK_EX)
        if len(args) == 3 and args[0] == "set":
            change(args[1], args[2])
        elif args not in ([], ["status"]):
            raise ValueError("Unknown workspace layout action")
        print(json.dumps(status()))


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except (ValueError, KeyError, OSError, subprocess.SubprocessError) as error:
        print(error, file=sys.stderr)
        sys.exit(1)
