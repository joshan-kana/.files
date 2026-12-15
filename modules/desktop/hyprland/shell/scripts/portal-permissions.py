#!/usr/bin/env python3
"""Inspect and revoke stored portal grants through the desktop session bus."""

import asyncio
import json
import sys

from dbus_next import BusType, Message, MessageType
from dbus_next.aio import MessageBus
from dbus_next.errors import DBusError

SERVICE = "org.freedesktop.impl.portal.PermissionStore"
PATH = "/org/freedesktop/impl/portal/PermissionStore"
INTERFACE = SERVICE
TABLES = ("devices", "screencast", "remote-desktop", "background", "location", "usb")
MAX_ENTRIES = 128
MAX_NAME = 256


def valid_text(value):
    """Reject malformed opaque keys without interpreting their meaning."""
    return isinstance(value, str) and 0 < len(value) <= MAX_NAME and not any(ord(ch) < 32 for ch in value)


def public_entry(table, resource, app, values):
    """Expose grant identities, never resource metadata or token contents."""
    if table not in TABLES or not all(valid_text(s) for s in (resource, app)):
        return None
    return {
        "table": table,
        "resource": resource,
        "app": app,
        "grants": [str(value)[:64] for value in values[:8] if isinstance(value, str)],
    }


async def portal(version_only=False):
    """Return a live native PermissionStore proxy and advertised API version."""
    bus = await MessageBus(bus_type=BusType.SESSION).connect()
    try:
        reply = await bus.call(
            Message(
                destination=SERVICE,
                path=PATH,
                interface="org.freedesktop.DBus.Properties",
                member="Get",
                signature="ss",
                body=[INTERFACE, "version"],
            )
        )
        if reply.message_type != MessageType.METHOD_RETURN or not reply.body:
            raise RuntimeError("Permission Store unavailable")
        version = int(reply.body[0].value)
        if version_only:
            return bus, None, version
        introspection = await bus.introspect(SERVICE, PATH)
        proxy = bus.get_proxy_object(SERVICE, PATH, introspection).get_interface(INTERFACE)
        return bus, proxy, version
    except BaseException:
        bus.disconnect()
        raise


async def list_grants():
    """Read only supported portal tables and bound all result sizes."""
    bus, store, version = await portal()
    entries = []
    try:
        for table in TABLES:
            try:
                resource_ids = await asyncio.wait_for(store.call_list(table), timeout=2.5)
            except Exception:
                continue
            for resource in resource_ids[:MAX_ENTRIES]:
                if not valid_text(resource):
                    continue
                try:
                    permissions, _ = await asyncio.wait_for(store.call_lookup(table, resource), timeout=2.5)
                except Exception:
                    continue
                for app, grants in permissions.items():
                    entry = public_entry(table, resource, app, grants)
                    if entry:
                        entries.append(entry)
                    if len(entries) >= MAX_ENTRIES:
                        break
                if len(entries) >= MAX_ENTRIES:
                    break
            if len(entries) >= MAX_ENTRIES:
                break
    finally:
        bus.disconnect()
    return {"supported": True, "canRevoke": version >= 2, "entries": entries}


async def revoke(table, resource, app):
    """Revoke only the explicitly named app's grant, then read back the result."""
    if table not in TABLES or not all(valid_text(key) for key in (resource, app)):
        raise ValueError("Invalid portal grant identity")
    bus, store, version = await portal()
    try:
        if version < 2:
            raise ValueError("Permission Store does not support per-app revocation")
        await asyncio.wait_for(store.call_delete_permission(table, resource, app), timeout=4)
        try:
            permissions, _ = await asyncio.wait_for(store.call_lookup(table, resource), timeout=4)
        except DBusError as error:
            if error.type != "org.freedesktop.portal.Error.NotFound":
                raise
            permissions = {}
        if app in permissions:
            raise RuntimeError("Permission revocation not confirmed")
    finally:
        bus.disconnect()
    return {"ok": True, "app": app, "table": table, "resource": resource}


def main(args):
    """Perform one explicitly requested session-scoped portal operation."""
    if args == ["list"]:
        payload = asyncio.run(asyncio.wait_for(list_grants(), timeout=30))
    elif len(args) == 4 and args[0] == "revoke":
        payload = asyncio.run(asyncio.wait_for(revoke(*args[1:]), timeout=10))
    else:
        return 2
    print(json.dumps(payload, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main(sys.argv[1:]))
    except Exception as error:
        print(str(error)[:160], file=sys.stderr)
        raise SystemExit(1) from None
