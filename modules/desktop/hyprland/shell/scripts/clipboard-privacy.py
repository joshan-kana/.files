#!/usr/bin/env python3
"""Bound sensitive clipboard copies to a short lifetime without storing payloads."""

import fcntl
import hashlib
import os
import re
import secrets
import select
import subprocess
import sys
import tempfile
import time
from contextlib import contextmanager
from pathlib import Path

LIMIT_BYTES = 8 * 1024 * 1024
SAFE_MIME = re.compile(r"^(?:text/plain;charset=utf-8|image/(?:png|jpeg|webp|gif|bmp))$")
DIGEST = re.compile(r"^[0-9a-f]{64}$")
TICKET = re.compile(r"^expiry-[0-9a-f]{32}$")


def expiry_directory():
    """Keep conditional-copy identifiers in the private runtime directory."""
    runtime = Path(os.environ["XDG_RUNTIME_DIR"]) / "desktop-shell" / "clipboard-private"
    runtime.mkdir(parents=True, mode=0o700, exist_ok=True)
    if runtime.is_symlink():
        raise ValueError("Invalid clipboard expiry location")
    runtime.chmod(0o700)
    return runtime


def checked_selection(mime):
    """Read a bounded selection only to verify that it is still the copied value."""
    proc = subprocess.Popen(
        ["wl-paste", "--no-newline", "--type", mime],
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
    )
    deadline = time.monotonic() + 3
    payload = bytearray()
    try:
        while True:
            remaining = deadline - time.monotonic()
            if remaining <= 0 or not select.select([proc.stdout], [], [], remaining)[0]:
                raise subprocess.TimeoutExpired(proc.args, 3)
            chunk = os.read(proc.stdout.fileno(), min(65536, LIMIT_BYTES + 1 - len(payload)))
            if not chunk:
                break
            payload.extend(chunk)
            if len(payload) > LIMIT_BYTES:
                return None
        if proc.wait(timeout=max(0.01, deadline - time.monotonic())):
            return None
        return hashlib.sha256(payload).hexdigest()
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait()
        proc.stdout.close()


@contextmanager
def expiry_lock():
    """Serialize sensitive publication and expiry across helper processes."""
    fd = os.open(expiry_directory() / "lock", os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, "r+b") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield


def schedule(mime, data):
    """Schedule a conditional clear before exposing the sensitive clipboard."""
    ticket = "expiry-" + secrets.token_hex(16)
    destination = expiry_directory() / ticket
    fd = os.open(destination, os.O_CREAT | os.O_EXCL | os.O_WRONLY | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, "w") as output:
        output.write(hashlib.sha256(data).hexdigest())
    unit = "desktop-private-clipboard-" + secrets.token_hex(8)
    env = [
        "--setenv=WAYLAND_DISPLAY=" + os.environ.get("WAYLAND_DISPLAY", "wayland-0"),
        "--setenv=XDG_RUNTIME_DIR=" + os.environ.get("XDG_RUNTIME_DIR", ""),
    ]
    try:
        subprocess.run(
            [
                "systemd-run",
                "--user",
                "--collect",
                "--quiet",
                "--unit=" + unit,
                "--on-active=30s",
                "--timer-property=AccuracySec=1s",
                *env,
                sys.executable,
                __file__,
                "clear",
                mime,
                ticket,
            ],
            check=True,
            capture_output=True,
            timeout=5,
        )
    except BaseException:
        destination.unlink(missing_ok=True)
        raise
    return ticket


def copy(mime):
    """Publish under the same lock used by the conditional expiry."""
    data = sys.stdin.buffer.read(LIMIT_BYTES + 1)
    if not 0 < len(data) <= LIMIT_BYTES:
        raise ValueError("Invalid clipboard payload size")
    with expiry_lock():
        folder = expiry_directory()
        ticket = schedule(mime, data)
        fd, temporary = tempfile.mkstemp(prefix=".current-", dir=folder)
        try:
            with os.fdopen(fd, "w") as output:
                output.write(ticket)
            subprocess.run(["wl-copy", "--type", mime, "--sensitive"], input=data, check=True, timeout=8)
            os.replace(temporary, folder / "current")
        except BaseException:
            (folder / ticket).unlink(missing_ok=True)
            raise
        finally:
            Path(temporary).unlink(missing_ok=True)


def main(args):
    """Schedule or perform an expiry without putting clipboard contents in argv."""
    if len(args) == 2 and args[0] == "copy" and SAFE_MIME.fullmatch(args[1]):
        copy(args[1])
    elif len(args) == 3 and args[0] == "clear" and SAFE_MIME.fullmatch(args[1]) and TICKET.fullmatch(args[2]):
        with expiry_lock():
            destination = expiry_directory() / args[2]
            if destination.is_symlink():
                raise ValueError("Invalid clipboard expiry ticket")
            try:
                digest = destination.read_text()
            except FileNotFoundError:
                return
            finally:
                destination.unlink(missing_ok=True)
            current = destination.parent / "current"
            if current.is_symlink():
                raise ValueError("Invalid clipboard expiry marker")
            if DIGEST.fullmatch(digest) and current.is_file() and current.read_text() == args[2] and checked_selection(args[1]) == digest:
                subprocess.run(["wl-copy", "--clear"], check=True, timeout=5)
                current.unlink(missing_ok=True)
    else:
        raise ValueError("Invalid clipboard expiry operation")


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except (OSError, ValueError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
        print("Sensitive clipboard expiry unavailable:", type(error).__name__, file=sys.stderr)
        raise SystemExit(1) from None
