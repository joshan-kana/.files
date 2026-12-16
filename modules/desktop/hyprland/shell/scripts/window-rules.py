#!/usr/bin/env python3
"""Manage explicitly requested per-app rules through Hyprland's native Lua API."""

import contextlib
import fcntl
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(os.environ.get("XDG_CONFIG_HOME", str(Path.home() / ".config"))) / "hypr"
CONFIG = ROOT / "desktop-window-rules.lua"
LOCK = Path(os.environ["XDG_RUNTIME_DIR"]) / "desktop-shell-window-rules.lock"
HEADER = "-- Generated desktop application rules; edit through the desktop controls.\n"
CLASS_RE = re.compile(r"[A-Za-z0-9._-]{1,96}")
OUTPUT_RE = re.compile(r"[A-Za-z0-9._-]{1,96}")
KEYS = ("float", "no_screen_share", "workspace", "monitor", "size", "opacity")
MAX_APPS = 128


def native(*args):
    """Call the running compositor with a bounded deadline."""
    return subprocess.run(args, capture_output=True, check=True, text=True, timeout=6).stdout.strip()


def accepted(app, options):
    """Restrict native rule fields and prevent untrusted Lua or regex syntax."""
    if not isinstance(app, str) or not CLASS_RE.fullmatch(app):
        raise ValueError("Invalid application class")
    if app.lower() in {"hyprland", "quickshell", "desktop-shell", "desktopshellthemeswitch"}:
        raise ValueError("Desktop system windows cannot be overridden")
    if not isinstance(options, dict) or not options or set(options) - set(KEYS):
        raise ValueError("Unsupported window rule")
    for key, value in options.items():
        if key in ("float", "no_screen_share"):
            if type(value) is not bool:
                raise ValueError("Expected a boolean rule")
        elif key == "workspace":
            if value not in [str(n) for n in range(1, 11)]:
                raise ValueError("Invalid workspace")
        elif key == "monitor":
            if not isinstance(value, str) or not OUTPUT_RE.fullmatch(value):
                raise ValueError("Invalid output")
        elif key == "size":
            if not isinstance(value, list) or len(value) != 2 or not all(type(n) is int and 128 <= n <= 16384 for n in value):
                raise ValueError("Invalid pixel size")
        elif key == "opacity" and (type(value) not in (int, float) or not 0.1 <= value <= 1):
            raise ValueError("Invalid opacity")
    return True


def render(app, options):
    """Generate a fully anchored, literal-class native Lua window rule."""
    accepted(app, options)
    # RE2 treats '-' and '.' specially, so use explicit single-character sets.
    exact = "^" + app.replace(".", "[.]").replace("-", "[-]") + "$"
    fields = ['match = { class = "' + exact + '" }']
    for key in KEYS:
        if key not in options:
            continue
        value = options[key]
        if type(value) is bool:
            text = "true" if value else "false"
        elif key == "size":
            text = "{ " + str(value[0]) + ", " + str(value[1]) + " }"
        elif key in ("workspace", "monitor"):
            text = json.dumps(value)
        elif key == "opacity":
            text = json.dumps(str(round(value, 3)))
        else:
            raise ValueError("Invalid rule type")
        fields.append(key + " = " + text)
    return "hl.window_rule({ " + ", ".join(fields) + " })"


def read():
    """Validate both metadata and native rule text before editing anything."""
    if not CONFIG.exists():
        return {}
    if CONFIG.is_symlink():
        raise ValueError("Rule configuration may not be a symlink")
    contents = CONFIG.read_text()
    if not contents.startswith(HEADER):
        raise ValueError("Unmanaged window rules cannot be edited")
    records = [line for line in contents.removeprefix(HEADER).splitlines() if line.strip()]
    if len(records) % 2 or len(records) > MAX_APPS * 2:
        raise ValueError("Malformed window rules")
    rules = {}
    for index in range(0, len(records), 2):
        if not records[index].startswith("-- "):
            raise ValueError("Unrecognized native rule header")
        source = json.loads(records[index][3:])
        if not isinstance(source, dict) or set(source) != {"class", "options"}:
            raise ValueError("Unrecognized native rule metadata")
        app, options = source["class"], source["options"]
        if app in rules or render(app, options) != records[index + 1]:
            raise ValueError("Unrecognized native rule")
        rules[app] = options
    return rules


def write(rules):
    """Atomically replace only the dedicated generated configuration file."""
    if len(rules) > MAX_APPS:
        raise ValueError("Too many application rules")
    ROOT.mkdir(parents=True, exist_ok=True)
    body = []
    for app in sorted(rules):
        options = rules[app]
        body.extend(("-- " + json.dumps({"class": app, "options": options}, sort_keys=True), render(app, options)))
    descriptor, temporary = tempfile.mkstemp(prefix=".desktop-window-rules-", dir=ROOT)
    try:
        with os.fdopen(descriptor, "w") as handle:
            handle.write(HEADER + "\n".join(body) + ("\n" if body else ""))
            handle.flush()
            os.fsync(handle.fileno())
            os.fchmod(handle.fileno(), 0o600)
        os.replace(temporary, CONFIG)
    finally:
        with contextlib.suppress(FileNotFoundError):
            os.unlink(temporary)


def update(app, key, value):
    """Apply a single explicit runtime override and roll back failed reloads."""
    before = read()
    after = {name: dict(options) for name, options in before.items()}
    if key == "reset":
        if value != "default":
            raise ValueError("Invalid reset")
        after.pop(app, None)
    else:
        options = after.setdefault(app, {})
        if value == "default":
            options.pop(key, None)
        elif key in ("float", "no_screen_share"):
            if value not in ("true", "false"):
                raise ValueError("Invalid boolean")
            options[key] = value == "true"
        elif key in ("workspace", "monitor"):
            options[key] = value
        elif key == "size":
            options[key] = [int(number) for number in value.split("x")] if re.fullmatch(r"[0-9]{3,5}x[0-9]{3,5}", value) else None
        elif key == "opacity":
            options[key] = float(value)
        else:
            raise ValueError("Unsupported rule")
        if not options:
            after.pop(app, None)
    for name, options in after.items():
        accepted(name, options)
    if before == after:
        return
    previous = CONFIG.read_text() if CONFIG.exists() else None
    write(after)
    try:
        native("hyprctl", "reload", "config-only")
        errors = native("hyprctl", "configerrors")
        if errors:
            raise ValueError("Compositor rejected the window rule: " + errors[:120])
    except (OSError, ValueError, subprocess.SubprocessError):
        if previous is None:
            CONFIG.unlink(missing_ok=True)
        else:
            write(before)
        with contextlib.suppress(OSError, subprocess.SubprocessError):
            native("hyprctl", "reload", "config-only")
        raise


def main(args):
    """Inspect or explicitly update a class without changing Nix defaults."""
    LOCK.touch(mode=0o600, exist_ok=True)
    with LOCK.open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if args == ["status"]:
            pass
        elif len(args) == 4 and args[0] == "set":
            update(args[1], args[2], args[3])
        elif len(args) == 3 and args[0] == "reset" and CLASS_RE.fullmatch(args[1]) and args[2] == "all":
            update(args[1], "reset", "default")
        else:
            raise ValueError("Unknown window rule action")
        print(json.dumps({"overrides": read()}, sort_keys=True))
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main(sys.argv[1:]))
    except (ValueError, KeyError, OSError, json.JSONDecodeError, subprocess.SubprocessError) as error:
        print(str(error)[:180], file=sys.stderr)
        raise SystemExit(1) from None
