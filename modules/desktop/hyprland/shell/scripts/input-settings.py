#!/usr/bin/env python3
"""Edit bounded native compositor input preferences and session magnification."""

import contextlib
import fcntl
import json
import math
import os
import subprocess
import sys
import tempfile
from pathlib import Path

CONFIG = Path(os.environ.get("XDG_CONFIG_HOME", str(Path.home() / ".config"))) / "hypr/desktop-input.lua"
RUNTIME = Path(os.environ.get("DESKTOP_SHELL_RUNTIME", str(CONFIG.parent.parent / "desktop-shell/runtime.json")))
LOCK = Path(os.environ["XDG_RUNTIME_DIR"]) / "desktop-shell-input.lock"
HEADER = "-- Generated desktop input preferences.\n"
OPTIONS = {
    "sensitivity": ("input", "sensitivity", "float", -1.0, 1.0),
    "accel_profile": ("input", "accel_profile", "choice", ("flat", "adaptive")),
    "repeat_rate": ("input", "repeat_rate", "int", 20, 80),
    "repeat_delay": ("input", "repeat_delay", "int", 150, 1000),
    "natural_scroll": ("input.touchpad", "natural_scroll", "bool"),
    "tap_to_click": ("input.touchpad", "tap_to_click", "bool"),
    "scroll_factor": ("input.touchpad", "scroll_factor", "float", 0.1, 3.0),
    "workspace_swipe_distance": ("gestures", "workspace_swipe_distance", "int", 100, 1000),
}
ZOOM_MIN, ZOOM_MAX = 1.0, 10.0


def native(*args):
    """Query the running compositor, never a guessed backend or stale cache."""
    return subprocess.run(args, capture_output=True, check=True, text=True, timeout=5).stdout.strip()


def accepted(key, value):
    """Validate each limited native option before generating any executable Lua."""
    if key not in OPTIONS:
        raise ValueError("Unsupported input option")
    option = OPTIONS[key]
    kind = option[2]
    if kind == "bool":
        valid = type(value) is bool
    elif kind == "choice":
        valid = type(value) is str and value in option[3]
    elif kind == "int":
        valid = type(value) is int and option[3] <= value <= option[4]
    else:
        valid = type(value) in (float, int) and math.isfinite(value) and option[3] <= value <= option[4]
    if not valid:
        raise ValueError("Invalid input value")
    return value


def literal(value):
    """Produce literal data, without code or unescaped user strings."""
    if type(value) is bool:
        return "true" if value else "false"
    if type(value) is str:
        return json.dumps(value)
    return str(value)


def render(values):
    """Generate one native config operation with a deterministic field order."""
    if set(values) - set(OPTIONS) or len(values) > len(OPTIONS):
        raise ValueError("Unexpected input options")
    nested = {}
    for key, value in sorted(values.items()):
        accepted(key, value)
        path, field = OPTIONS[key][:2]
        nested.setdefault(path, []).append(field + " = " + literal(value))
    groups = {}
    for path, fields in sorted(nested.items()):
        if path.startswith("input."):
            groups.setdefault("input", []).append(path.split(".", 1)[1] + " = { " + ", ".join(fields) + " }")
        else:
            groups.setdefault(path, []).extend(fields)
    return "hl.config({ " + ", ".join(group + " = { " + ", ".join(fields) + " }" for group, fields in sorted(groups.items())) + " })"


def read():
    """Refuse to mutate non-owned, symlinked or hand-edited Lua input files."""
    if not CONFIG.exists() and not CONFIG.is_symlink():
        return {}
    if CONFIG.is_symlink():
        raise ValueError("Input preferences cannot be a symlink")
    lines = CONFIG.read_text().splitlines(keepends=True)
    if len(lines) != 3 or lines[0] != HEADER or not lines[1].startswith("-- "):
        raise ValueError("Unmanaged input configuration")
    state = json.loads(lines[1][3:])
    if not isinstance(state, dict) or not state or lines[2] != render(state) + "\n":
        raise ValueError("Corrupt native input configuration")
    return state


def write(values):
    """Atomically persist a private, regenerated input override file."""
    CONFIG.parent.mkdir(parents=True, exist_ok=True)
    data = HEADER + "-- " + json.dumps(values, sort_keys=True) + "\n" + render(values) + "\n" if values else ""
    fd, temporary = tempfile.mkstemp(prefix=".desktop-input-", dir=CONFIG.parent)
    try:
        with os.fdopen(fd, "w") as file:
            file.write(data)
            file.flush()
            os.fchmod(file.fileno(), 0o600)
            os.fsync(file.fileno())
        if values:
            os.replace(temporary, CONFIG)
        else:
            CONFIG.unlink(missing_ok=True)
    finally:
        with contextlib.suppress(FileNotFoundError):
            os.unlink(temporary)


def inspect(key):
    """Return the typed native value and whether Hyprland marks it as set."""
    path, field, kind = OPTIONS[key][:3]
    name = path.replace(".", ":") + ":" + field
    result = json.loads(native("hyprctl", "getoption", "-j", name))
    if not isinstance(result, dict):
        raise ValueError("Invalid native input readback")
    attr = {"choice": "str", "bool": "bool", "int": "int", "float": "float"}[kind]
    value = result.get(attr)
    if not (
        (kind == "bool" and type(value) is bool)
        or (kind == "choice" and type(value) is str)
        or (kind == "int" and type(value) is int)
        or (kind == "float" and type(value) in (float, int) and math.isfinite(value))
    ):
        raise ValueError("Compositor cannot inspect " + name)
    if type(result.get("set")) is not bool:
        raise ValueError("Compositor cannot confirm " + name)
    return value, result["set"]


def option(key):
    """Read the effective native value, independently of saved overrides."""
    return inspect(key)[0]


def confirms(key, actual, expected):
    """Compare a native result with the declared value, including its type."""
    if OPTIONS[key][2] in ("int", "float"):
        return type(actual) in (int, float) and type(expected) in (int, float) and math.isfinite(actual) and abs(actual - expected) <= 0.01
    return type(actual) is type(expected) and actual == expected


def restored(key, declared):
    """Confirm inherited Nix values or explicitly unset native options."""
    path, field = OPTIONS[key][:2]
    expected = declared
    for segment in (*path.split("."), field):
        if not isinstance(expected, dict) or segment not in expected:
            expected = None
            break
        expected = expected[segment]
    actual, assigned = inspect(key)
    if expected is None:
        return not assigned
    return confirms(key, actual, expected)


def declared_defaults():
    """Read evaluated input defaults from the existing shell configuration."""
    defaults = json.loads(RUNTIME.read_text())["inputDefaults"]
    if not isinstance(defaults, dict) or not isinstance(defaults.get("input"), dict) or not isinstance(defaults.get("gestures"), dict):
        raise ValueError("Invalid declared input defaults")
    return defaults


def zoom_value():
    """Read a finite compositor magnification value."""
    result = json.loads(native("hyprctl", "getoption", "-j", "cursor:zoom_factor"))
    if not isinstance(result, dict):
        raise ValueError("Invalid magnification readback")
    value = result.get("float")
    if type(value) not in (float, int) or not math.isfinite(value):
        raise ValueError("Invalid magnification readback")
    return value


def devices():
    """Inventory actual device classes; never infer physical touchpads from mice."""
    snapshot = json.loads(native("hyprctl", "-j", "devices"))
    if not isinstance(snapshot, dict):
        raise ValueError("Invalid native device inventory")
    inventory = {}
    for key in ("mice", "touchpads", "keyboards", "tablets", "touch"):
        rows = snapshot.get(key, [])
        if not isinstance(rows, list) or any(not isinstance(row, dict) for row in rows[:32]):
            raise ValueError("Invalid native device inventory")
        # Hyprland also lists power buttons among keyboards. Match the
        # keyboard-state view, which counts devices with actual lock state.
        if key == "keyboards":
            rows = [
                row
                for row in rows[:32]
                if row.get("name") != "power-button" and (type(row.get("capsLock")) is bool or type(row.get("numLock")) is bool)
            ]
        inventory[key] = [str(row.get("name", "Device"))[:100] for row in rows[:32]]
    return inventory


def status():
    """Read explicit overrides and the resulting compositor state independently."""
    actual = {}
    for key in OPTIONS:
        try:
            actual[key] = option(key)
        except (ValueError, OSError, json.JSONDecodeError, subprocess.SubprocessError):
            actual[key] = None
    try:
        zoom = zoom_value()
    except (ValueError, KeyError, OSError, json.JSONDecodeError, subprocess.SubprocessError):
        zoom = None
    bounds = {key: {"min": values[3], "max": values[4]} for key, values in OPTIONS.items() if values[2] in ("int", "float")}
    return {
        "values": actual,
        "bounds": bounds,
        "overrides": read(),
        "devices": devices(),
        "zoom": zoom,
        "zoomBounds": {"min": ZOOM_MIN, "max": ZOOM_MAX},
    }


def edit(key, value):
    """Apply and verify an override, reverting the file if native reload fails."""
    before = read()
    after = dict(before)
    if value == "default":
        if key not in OPTIONS:
            raise ValueError("Unsupported reset option")
        after.pop(key, None)
    else:
        after[key] = accepted(key, json.loads(value))
        if key not in before and option(key) == after[key]:
            # An unchanged effective value is still inherited, not an override.
            return
    if after == before:
        return
    write(after)
    try:
        response = native("hyprctl", "reload", "config-only")
        if "error" in response.lower() or native("hyprctl", "configerrors"):
            raise RuntimeError("Compositor rejected input preferences")
        for field, expected in after.items():
            actual = option(field)
            if not confirms(field, actual, expected):
                raise RuntimeError("Compositor did not confirm the input value")
        removed = before.keys() - after.keys()
        if removed:
            declared = declared_defaults()
            if any(not restored(field, declared) for field in removed):
                raise RuntimeError("Compositor did not restore inherited input values")
    except (OSError, RuntimeError, ValueError, TypeError, KeyError, subprocess.SubprocessError, json.JSONDecodeError):
        write(before)
        with contextlib.suppress(OSError, subprocess.SubprocessError):
            native("hyprctl", "reload", "config-only")
        raise


def reset():
    """Restore all native Nix-declared values, not hardcoded runtime copies."""
    if not read():
        return
    before = read()
    write({})
    try:
        response = native("hyprctl", "reload", "config-only")
        if "error" in response.lower() or native("hyprctl", "configerrors"):
            raise RuntimeError("Compositor rejected the reset")
        declared = declared_defaults()
        if any(not restored(field, declared) for field in before):
            raise RuntimeError("Compositor did not restore inherited input values")
    except (OSError, RuntimeError, ValueError, TypeError, KeyError, json.JSONDecodeError, subprocess.SubprocessError):
        write(before)
        with contextlib.suppress(OSError, subprocess.SubprocessError):
            native("hyprctl", "reload", "config-only")
        raise


def zoom(value):
    """Apply only session-scoped pointer magnification and verify its readback."""
    number = float(value)
    if not math.isfinite(number) or not ZOOM_MIN <= number <= ZOOM_MAX:
        raise ValueError("Magnification out of bounds")
    before = zoom_value()
    try:
        response = native("hyprctl", "eval", "hl.config({ cursor = { zoom_factor = " + str(number) + " } })")
        if "error" in response.lower():
            raise RuntimeError("Magnification rejected")
        after = zoom_value()
        if abs(after - number) > 0.01:
            raise RuntimeError("Magnification change not confirmed")
    except (OSError, RuntimeError, subprocess.SubprocessError, KeyError, ValueError):
        with contextlib.suppress(OSError, subprocess.SubprocessError):
            native("hyprctl", "eval", "hl.config({ cursor = { zoom_factor = " + str(before) + " } })")
        raise


def main(args):
    """Serialize one explicit read or native action per invocation."""
    LOCK.touch(mode=0o600, exist_ok=True)
    with LOCK.open("a") as file:
        fcntl.flock(file, fcntl.LOCK_EX)
        if args == ["status"]:
            pass
        elif len(args) == 3 and args[0] == "set":
            edit(args[1], args[2])
        elif args == ["reset"]:
            reset()
        elif len(args) == 2 and args[0] == "zoom":
            zoom(args[1])
        else:
            raise ValueError("Unknown input action")
        print(json.dumps(status()))
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main(sys.argv[1:]))
    except (ValueError, TypeError, KeyError, OSError, json.JSONDecodeError, subprocess.SubprocessError, RuntimeError) as error:
        print(str(error)[:160], file=sys.stderr)
        raise SystemExit(1) from None
