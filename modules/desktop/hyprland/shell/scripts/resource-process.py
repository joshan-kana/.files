#!/usr/bin/env python3
"""Inspect process resources and safely perform user-owned process actions."""

import asyncio
import json
import os
import re
import signal
import subprocess
import sys
from pathlib import Path

PROC = Path("/proc")
ACTIONS = {"pause": signal.SIGSTOP, "resume": signal.SIGCONT, "terminate": signal.SIGTERM}
MAX_ROWS = 6


def identity(pid):
    """Return immutable process start time plus current scheduling state."""
    if not isinstance(pid, int) or not 1 <= pid <= 4194304:
        raise ValueError("Invalid process ID")
    raw = (PROC / str(pid) / "stat").read_text()
    _, rest = raw.rsplit(")", 1)
    fields = rest.split()
    if len(fields) < 20:
        raise ValueError("Invalid proc stat")
    return {"start": int(fields[19]), "state": fields[0], "nice": int(fields[16])}


def vram_bytes(pid):
    """Read kernel-reported DRM VRAM, deduplicated by per-process DRM client."""
    seen = set()
    total = 0
    directory = PROC / str(pid) / "fdinfo"
    try:
        entries = list(directory.iterdir())[:1024]
    except OSError:
        return None
    for entry in entries:
        try:
            text = entry.read_text()
        except OSError:
            continue
        client = re.search(r"(?m)^drm-client-id:\s*(\d+)", text)
        device = re.search(r"(?m)^drm-driver:\s*(\S+)", text)
        memory = re.search(r"(?m)^drm-memory-vram:\s*(\d+)\s*([kK]?i?[bB])?", text)
        if not client or not memory:
            continue
        key = (device[1] if device else "", client[1])
        if key in seen:
            continue
        seen.add(key)
        total += int(memory[1]) * (1024 if memory[2] and memory[2].lower().startswith("k") else 1)
    return total if seen else None


def list_processes(sort):
    """List current resource-intensive processes with stable identities."""
    if sort not in ("cpu", "memory"):
        raise ValueError("Unsupported sort")
    result = subprocess.run(
        ["ps", "-eo", "pid,pcpu,pmem,comm", "--sort=" + ("-pcpu" if sort == "cpu" else "-pmem")],
        capture_output=True,
        text=True,
        check=True,
        timeout=3,
    )
    rows = []
    for line in result.stdout.splitlines()[1:]:
        if len(rows) >= MAX_ROWS:
            break
        parts = line.split(maxsplit=3)
        if len(parts) != 4:
            continue
        try:
            pid, cpu, memory = int(parts[0]), float(parts[1]), float(parts[2])
            stat = identity(pid)
            uid = (PROC / str(pid)).stat().st_uid
        except (ValueError, OSError):
            continue
        if not (0 <= cpu <= 10000 and 0 <= memory <= 100):
            continue
        owned = uid == os.getuid() and pid != os.getpid()
        try:
            interruptible = owned and not protected_process(pid)
        except OSError:
            interruptible = False
        rows.append(
            {
                "pid": pid,
                "start": stat["start"],
                "state": stat["state"],
                "nice": stat["nice"],
                "cpu": cpu,
                "memory": memory,
                "name": parts[3][:128],
                "owned": owned,
                "interruptible": interruptible,
                "vramBytes": vram_bytes(pid),
            }
        )
    return rows


def storage_rows(objects):
    """Map UDisks2 Drive.Ata reports to bounded, non-identifying SMART readback."""
    rows = []
    for interfaces in objects.values():
        drive = interfaces.get("org.freedesktop.UDisks2.Drive")
        if not drive:
            continue
        compatibility = drive.get("MediaCompatibility")
        if (drive.get("Optical") and drive["Optical"].value) or (
            compatibility and any(mode.startswith("optical_") for mode in compatibility.value)
        ):
            continue
        ata = interfaces.get("org.freedesktop.UDisks2.Drive.Ata")
        model = str(drive.get("Model").value if drive.get("Model") else "Drive")[:96]
        enabled = bool(ata and ata.get("SmartEnabled") and ata["SmartEnabled"].value)
        updated = int(ata["SmartUpdated"].value) if enabled and ata.get("SmartUpdated") else 0
        failing = bool(ata["SmartFailing"].value) if enabled and ata.get("SmartFailing") else False
        bad = int(ata["SmartNumAttributesFailing"].value) if enabled and ata.get("SmartNumAttributesFailing") else -1
        raw_temp = float(ata["SmartTemperature"].value) if enabled and ata.get("SmartTemperature") else 0
        temperature = round(raw_temp - 273.15, 1) if 200 <= raw_temp <= 450 else None
        rows.append(
            {
                "model": model,
                "supported": enabled and updated > 0,
                "failing": failing,
                "badAttributes": bad if bad >= 0 else None,
                "temperatureC": temperature,
            }
        )
        if len(rows) >= 16:
            break
    return rows


async def storage_health():
    """Read live UDisks2 SMART properties without waking disks or requesting privilege."""
    from dbus_next import BusType
    from dbus_next.aio import MessageBus

    bus = await asyncio.wait_for(MessageBus(bus_type=BusType.SYSTEM).connect(), timeout=3)
    try:
        path = "/org/freedesktop/UDisks2"
        introspection = await asyncio.wait_for(bus.introspect("org.freedesktop.UDisks2", path), timeout=3)
        manager = bus.get_proxy_object("org.freedesktop.UDisks2", path, introspection).get_interface("org.freedesktop.DBus.ObjectManager")
        objects = await asyncio.wait_for(manager.call_get_managed_objects(), timeout=4)
        return {"available": True, "drives": storage_rows(objects)}
    finally:
        bus.disconnect()


def protected_process(pid):
    """Recognize critical desktop processes across Nix wrappers and service units."""
    process = PROC / str(pid)
    executable = os.readlink(process / "exe").rsplit("/", 1)[-1]
    binary = executable.removeprefix(".").removesuffix("-wrapped").casefold()
    if binary in {"hyprland", "quickshell", "desktop-shell-spectrum", "systemd", "dbus-daemon", "pipewire", "wireplumber"}:
        return True
    protected_units = {"wayland-wm@hyprland.desktop.service", "desktop-shell.service", "desktop-shell-spectrum.service"}
    return any(
        unit in protected_units for line in (process / "cgroup").read_text().splitlines() for unit in line.rsplit(":", 1)[-1].split("/")
    )


def act(action, pid, start, value=None):
    """Operate on a validated process identity without privilege escalation."""
    if action not in (*ACTIONS, "priority"):
        raise ValueError("Unsupported process action")
    if pid == os.getpid() or pid == os.getppid():
        raise ValueError("Cannot manage the resource controller")
    fd = os.pidfd_open(pid)
    try:
        if (PROC / str(pid)).stat().st_uid != os.getuid():
            raise PermissionError("Only processes owned by this user may be managed")
        if identity(pid)["start"] != start:
            raise ValueError("Process identity changed")
        if action in ACTIONS and protected_process(pid):
            raise ValueError("Cannot interrupt a critical desktop service from the shell")
        if action == "priority":
            if not isinstance(value, int) or not -20 <= value <= 19:
                raise ValueError("Priority outside kernel range")
            os.setpriority(os.PRIO_PROCESS, pid, value)
            actual = os.getpriority(os.PRIO_PROCESS, pid)
            if actual != value:
                raise RuntimeError("Priority change not confirmed")
            return {"ok": True, "pid": pid, "nice": actual}
        signal.pidfd_send_signal(fd, ACTIONS[action])
        return {"ok": True, "pid": pid, "signal": action}
    finally:
        os.close(fd)


def main(args):
    """Dispatch explicit read or identity-checked process actions."""
    if args == ["health"]:
        print(json.dumps(asyncio.run(storage_health())))
        return 0
    if len(args) == 2 and args[0] == "list":
        print(json.dumps(list_processes(args[1])))
        return 0
    if len(args) in (4, 5) and args[0] == "action":
        action = args[1]
        if not re.fullmatch(r"[0-9]{1,7}", args[2]) or not re.fullmatch(r"[0-9]{1,22}", args[3]):
            return 2
        if (action == "priority" and len(args) != 5) or (action != "priority" and len(args) != 4):
            return 2
        if len(args) == 5 and not re.fullmatch(r"-?(?:[0-9]|1[0-9]|20)", args[4]):
            return 2
        print(json.dumps(act(action, int(args[2]), int(args[3]), int(args[4]) if len(args) == 5 else None)))
        return 0
    return 2


if __name__ == "__main__":
    try:
        raise SystemExit(main(sys.argv[1:]))
    except (ValueError, OSError, RuntimeError, subprocess.SubprocessError) as error:
        print(str(error)[:180], file=sys.stderr)
        raise SystemExit(1) from None
