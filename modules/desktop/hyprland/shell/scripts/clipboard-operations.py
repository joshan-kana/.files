#!/usr/bin/env python3
"""Bounded, explicitly retained clipboard pins and cliphist operations."""

import hashlib
import json
import os
import re
import secrets
import select
import subprocess
import sys
import tempfile
import time
from pathlib import Path

LIMIT_BYTES = 8 * 1024 * 1024
LIMIT_ITEMS = 24
PIN_ID = re.compile(r"^pin:([a-f0-9]{64})$")
HISTORY_ID = re.compile(r"^[0-9]{1,20}$")
KINDS = {"TEXT", "IMAGE", "BINARY"}


def store():
    """Return the directory reserved for explicitly saved items."""
    base = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state")
    return base / "desktop-shell" / "clipboard-pins"


def location():
    """Create the pin directory with restricted permissions."""
    folder = store()
    if folder.is_symlink():
        raise ValueError("Clipboard pin location cannot be a symlink")
    folder.mkdir(parents=True, mode=0o700, exist_ok=True)
    folder.chmod(0o700)
    return folder


def valid_pin(value):
    """Reject identities that could escape the private directory."""
    match = PIN_ID.fullmatch(value)
    if not match:
        raise ValueError("Invalid pin identity")
    return match.group(1)


def valid_history(value):
    """Accept only decimal cliphist row identifiers."""
    if not HISTORY_ID.fullmatch(value):
        raise ValueError("Invalid clipboard history identity")
    return value


def safe_preview(raw):
    """Generate a bounded single-line label from copied text."""
    return " ".join(raw.decode("utf-8", "replace").split())[:180] or "[empty text]"


def path_for(folder, key, ext):
    """Resolve the pinned file belonging to a validated digest."""
    return folder / (key + ext)


def read_pin(value):
    """Load and verify the payload and metadata."""
    key = valid_pin(value)
    folder = store()
    metadata = json.loads(path_for(folder, key, ".json").read_text())
    path = path_for(folder, key, ".bin")
    if path.stat().st_size > LIMIT_BYTES:
        raise ValueError("Pinned item exceeds the size limit")
    data = path.read_bytes()
    if not isinstance(metadata, dict) or metadata.get("kind") not in KINDS:
        raise ValueError("Invalid pinned item")
    if hashlib.sha256(data).hexdigest() != key or len(data) > LIMIT_BYTES:
        raise ValueError("Pinned item is corrupt")
    return metadata, data


def atomic_write(folder, name, data):
    """Publish a private file without exposing partial contents."""
    fd, tmp = tempfile.mkstemp(prefix=".writing-", dir=folder)
    try:
        with os.fdopen(fd, "wb") as out:
            out.write(data)
        os.replace(tmp, folder / name)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)


def pins():
    """Enumerate valid pinned records in newest-first order."""
    folder = store()
    if not folder.is_dir() or folder.is_symlink():
        return []
    found = []
    for item in folder.glob("*.json"):
        if not re.fullmatch(r"[a-f0-9]{64}\.json", item.name):
            continue
        try:
            metadata = json.loads(item.read_text())
            payload = path_for(folder, item.stem, ".bin")
            if (
                not isinstance(metadata, dict)
                or metadata.get("kind") not in KINDS
                or not payload.is_file()
                or payload.stat().st_size > LIMIT_BYTES
            ):
                continue
            found.append((item.stat().st_mtime_ns, item.stem, metadata))
        except (ValueError, OSError, json.JSONDecodeError):
            continue
    return sorted(found, reverse=True)[:LIMIT_ITEMS]


def list_items():
    """List retained items ahead of current cliphist history."""
    for _, key, metadata in pins():
        kind = metadata["kind"]
        preview = str(metadata.get("preview", "")).replace("\t", " ").replace("\n", " ")
        print(f"pin:{key}\t{kind}\t{preview}")
    try:
        history = subprocess.run(["cliphist", "list"], check=True, capture_output=True)
    except subprocess.CalledProcessError:
        # cliphist has no database until the first clipboard entry is stored.
        database = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "cliphist" / "db"
        if database.exists():
            raise
        return
    sys.stdout.write(history.stdout.decode("utf-8", "replace"))


def decoded_history(ident):
    """Read one selected clipboard row with an explicit payload ceiling."""
    process = subprocess.Popen(["cliphist", "decode", valid_history(ident)], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    deadline = time.monotonic() + 6
    data = bytearray()
    try:
        while True:
            remaining = deadline - time.monotonic()
            if remaining <= 0 or not select.select([process.stdout], [], [], remaining)[0]:
                raise subprocess.TimeoutExpired(process.args, 6)
            chunk = os.read(process.stdout.fileno(), min(65536, LIMIT_BYTES + 1 - len(data)))
            if not chunk:
                break
            data.extend(chunk)
            if len(data) > LIMIT_BYTES:
                raise ValueError("Clipboard item exceeds the size limit")
        result = process.wait(timeout=max(0.01, deadline - time.monotonic()))
        if result:
            raise subprocess.CalledProcessError(result, process.args)
        return bytes(data)
    finally:
        if process.poll() is None:
            process.kill()
            process.wait()
        process.stdout.close()


def copy_history(ident):
    """Replace the clipboard only after a bounded history decode succeeds."""
    data = decoded_history(ident)
    subprocess.run(["wl-copy"], input=data, check=True, timeout=8)


def delete_history(ident):
    """Delete only the selected native history row."""
    subprocess.run(["cliphist", "delete"], input=(valid_history(ident) + "\n").encode("ascii"), check=True, timeout=6)


def clear_history(include_pins):
    """Erase native history, optionally removing explicitly retained pins."""
    subprocess.run(["cliphist", "wipe"], check=True, timeout=8)
    if include_pins:
        folder = store()
        if folder.is_dir() and not folder.is_symlink():
            for file in folder.iterdir():
                if re.fullmatch(r"[a-f0-9]{64}\.(?:json|bin)", file.name):
                    file.unlink()


def mime_for(kind, data):
    """Identify a safe MIME type for the supported clipboard media."""
    if kind == "TEXT":
        return "text/plain;charset=utf-8"
    if kind != "IMAGE":
        raise ValueError("Unsupported clipboard media")
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        return "image/png"
    if data.startswith(b"\xff\xd8\xff"):
        return "image/jpeg"
    if data.startswith(b"RIFF"):
        return "image/webp"
    if data.startswith(b"GIF8"):
        return "image/gif"
    if data.startswith(b"BM"):
        return "image/bmp"
    raise ValueError("Unrecognized image clipboard format")


def expire_history(ident, seconds):
    """Schedule conditional expiry through the existing user service manager."""
    valid_history(ident)
    if seconds not in ("60", "300", "900"):
        raise ValueError("Unsupported clipboard expiration")
    digest = hashlib.sha256(decoded_history(ident)).hexdigest()
    unit = "desktop-clipboard-expire-" + secrets.token_hex(8)
    subprocess.run(
        [
            "systemd-run",
            "--user",
            "--collect",
            "--quiet",
            "--unit=" + unit,
            "--on-active=" + seconds + "s",
            sys.executable,
            str(Path(__file__).resolve()),
            "expire-now",
            ident,
            digest,
        ],
        check=True,
        capture_output=True,
        timeout=8,
    )


def expire_if_same(ident, digest):
    """Never delete a new clipboard row if the scheduled identity was reused."""
    valid_history(ident)
    if not re.fullmatch(r"[0-9a-f]{64}", digest):
        raise ValueError("Invalid clipboard expiration identity")
    try:
        data = decoded_history(ident)
    except subprocess.CalledProcessError:
        return
    if hashlib.sha256(data).hexdigest() == digest:
        delete_history(ident)


def pin_history(ident, kind):
    """Save a bounded copy of an explicitly selected history entry."""
    valid_history(ident)
    if kind not in {"TEXT", "IMAGE"}:
        raise ValueError("Unsupported item type")
    data = decoded_history(ident)
    folder = location()
    key = hashlib.sha256(data).hexdigest()
    if not path_for(folder, key, ".json").exists() and len(pins()) >= LIMIT_ITEMS:
        raise ValueError("Clipboard pin limit reached")
    detected = kind
    if kind == "IMAGE" and not data.startswith((b"\x89PNG\r\n\x1a\n", b"\xff\xd8\xff", b"RIFF", b"GIF8", b"BM")):
        raise ValueError("Unsupported image clipboard encoding")
    metadata = {"kind": detected, "preview": safe_preview(data) if kind == "TEXT" else "Pinned " + kind.lower()}
    atomic_write(folder, key + ".bin", data)
    atomic_write(folder, key + ".json", json.dumps(metadata).encode("utf-8"))


def remove_pin(ident):
    """Remove payload and metadata belonging to an explicit pin."""
    key = valid_pin(ident)
    folder = store()
    # Pins are only deleted by explicit user action. Ignore a missing record.
    for ext in (".json", ".bin"):
        path_for(folder, key, ext).unlink(missing_ok=True)


def copy_pin(ident):
    """Restore a pinned item with its supported content type."""
    metadata, data = read_pin(ident)
    subprocess.run(["wl-copy", "--type", mime_for(metadata["kind"], data)], input=data, check=True, timeout=8)


def main(args):
    """Dispatch the clipboard operations exposed to the shell."""
    if not args:
        raise ValueError("Operation required")
    action, *params = args
    if action == "list" and not params:
        list_items()
    elif action == "pin" and len(params) == 2:
        pin_history(params[0], params[1])
    elif action == "unpin" and len(params) == 1:
        remove_pin(params[0])
    elif action == "wipe" and not params:
        clear_history(False)
    elif action == "wipe-all" and not params:
        clear_history(True)
    elif action == "delete" and len(params) == 1:
        ident = params[0]
        if PIN_ID.fullmatch(ident):
            remove_pin(ident)
        else:
            delete_history(ident)
    elif action == "expire" and len(params) == 2:
        expire_history(*params)
    elif action == "expire-now" and len(params) == 2:
        expire_if_same(*params)
    elif action == "copy" and len(params) == 1:
        if PIN_ID.fullmatch(params[0]):
            copy_pin(params[0])
        else:
            copy_history(params[0])
    elif action == "read" and len(params) == 1:
        _, data = read_pin(params[0])
        sys.stdout.buffer.write(data)
    else:
        raise ValueError("Unknown clipboard operation")


if __name__ == "__main__":
    os.umask(0o077)
    try:
        main(sys.argv[1:])
    except (ValueError, OSError, subprocess.CalledProcessError, subprocess.TimeoutExpired, json.JSONDecodeError) as exc:
        print(f"clipboard operation failed: {exc}", file=sys.stderr)
        sys.exit(1)
