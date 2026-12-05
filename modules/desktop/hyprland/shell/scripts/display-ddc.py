#!/usr/bin/env python3
"""Read and adjust the identified external monitor with native DDC/CI."""

import json
import re
import subprocess
import sys
from pathlib import Path

DISPLAY = re.compile(r"^Display\s+(\d+)\s*$", re.MULTILINE)
IDENTITY = re.compile(r"^\s*Monitor:\s*([^:\n]+):([^:\n]+):([^\n]+)$", re.MULTILINE)
BRIGHTNESS = re.compile(r"^VCP\s+10\s+C\s+(\d+)\s+(\d+)\s*$", re.MULTILINE)


def command(*args):
    """Avoid unbounded hardware calls and never evaluate caller-provided shell."""
    return subprocess.run(args, capture_output=True, text=True, check=True, timeout=9).stdout


def output_identity(name):
    """Require a unique compositor output with an unambiguous hardware identity."""
    monitors = json.loads(command("hyprctl", "-j", "monitors", "all"))
    matching = [monitor for monitor in monitors if monitor.get("name") == name and not monitor.get("disabled")]
    if len(matching) != 1:
        return None
    monitor = matching[0]
    model = monitor.get("model", "").strip()
    serial = monitor.get("serial", "").strip()
    if not model or not serial:
        return None
    if sum(entry.get("model", "").strip() == model and entry.get("serial", "").strip() == serial for entry in monitors) != 1:
        return None
    return model, serial


def detected_display(model, serial):
    """Match DDC's EDID identity, rather than assuming compositor/display indices agree."""
    blocks = DISPLAY.split(command("ddcutil", "detect", "--brief"))
    found = []
    for index in range(1, len(blocks), 2):
        identity = IDENTITY.search(blocks[index + 1])
        if identity and identity[2].strip().casefold() == model.casefold() and identity[3].strip() == serial:
            found.append((identity[1].strip(), identity[2].strip(), identity[3].strip()))
    return found[0] if len(found) == 1 else None


def selector(identity):
    """Select by all three EDID fields, never a potentially duplicated serial."""
    manufacturer, model, serial = identity
    return ("ddcutil", "--mfg", manufacturer, "--model", model, "--sn", serial)


def read(identity):
    """Read continuous VCP brightness from the exactly identified display."""
    match = BRIGHTNESS.search(command(*selector(identity), "--terse", "getvcp", "10"))
    if not match:
        raise ValueError("Brightness VCP 0x10 is unavailable")
    current, maximum = map(int, match.groups())
    if maximum <= 0 or not 0 <= current <= maximum:
        raise ValueError("Monitor reported invalid brightness values")
    return current, maximum


def has_interface():
    """Probe only when the kernel exposes a physical DDC/CI endpoint."""
    return any(Path("/dev").glob("i2c-*")) or any(Path("/dev").glob("hiddev*"))


def operate(name, requested=None):
    """Return hardware readback only after exact identity and availability checks."""
    if requested is not None and not 0 <= requested <= 100:
        raise ValueError("Brightness must be 0-100%")
    identity = output_identity(name)
    if identity is None:
        return {"supported": False, "output": name, "reason": "No unique monitor EDID identity"}
    if not has_interface():
        return {"supported": False, "output": name, "reason": "No DDC/CI hardware interface"}
    try:
        target_identity = detected_display(*identity)
        if target_identity is None:
            return {"supported": False, "output": name, "reason": "No unique matching DDC/CI display"}
        current, maximum = read(target_identity)
        if requested is not None:
            target = round(maximum * requested / 100)
            command(*selector(target_identity), "setvcp", "10", str(target))
            current, maximum = read(target_identity)
            if abs(round(current * 100 / maximum) - requested) > max(1, round(100 / maximum)):
                raise ValueError("Monitor did not confirm the requested brightness")
        return {"supported": True, "output": name, "percent": round(current * 100 / maximum)}
    except (subprocess.SubprocessError, OSError, ValueError) as error:
        if requested is not None:
            raise
        return {"supported": False, "output": name, "reason": str(error)}


def main(args):
    """Dispatch a bounded DDC status or hardware brightness action."""
    if len(args) == 2 and args[0] == "status":
        result = operate(args[1])
    elif len(args) == 3 and args[0] == "set":
        value = int(args[2])
        result = operate(args[1], value)
    else:
        raise ValueError("Expected status OUTPUT or set OUTPUT PERCENT")
    print(json.dumps(result))


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        print(str(error), file=sys.stderr)
        sys.exit(1)
