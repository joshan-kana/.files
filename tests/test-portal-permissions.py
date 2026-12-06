"""XDG Permission Store grant inspection and explicit revocation checks."""

import asyncio
import importlib.util
import unittest
from pathlib import Path
from unittest import mock

MODULE = Path(__file__).resolve().parents[1] / "modules/desktop/hyprland/shell/scripts/portal-permissions.py"
spec = importlib.util.spec_from_file_location("portal_grants", MODULE)
permissions = importlib.util.module_from_spec(spec)
spec.loader.exec_module(permissions)


class FakeBus:
    """Keep tests independent of the user's portal grants."""

    def disconnect(self):
        """Record the single close operation per connection."""
        self.closed = True


class FakeStore:
    """Return synthetic grant records without using real user permissions."""

    revoked = None

    async def call_list(self, table):
        """Expose one record only for a known table."""
        return ["camera"] if table == "devices" else []

    async def call_lookup(self, table, resource):
        """Return the named app's synthetic permission."""
        if self.revoked:
            return {}, None
        return {"org.example.App": ["yes"]}, None

    async def call_delete_permission(self, table, resource, app):
        """Track the exact deleted app/resource identity."""
        self.revoked = (table, resource, app)


class PortalPermissionTests(unittest.TestCase):
    """No portal call may broaden a resource or application's identity."""

    def test_valid_keys_and_grants_are_bounded(self):
        """Accept opaque identifiers but not control characters or long strings."""
        self.assertTrue(permissions.valid_text("org.example.App"))
        self.assertFalse(permissions.valid_text("bad\x00app"))
        self.assertFalse(permissions.valid_text("x" * 300))
        self.assertIsNone(permissions.public_entry("secrets", "camera", "org.example.App", ["yes"]))
        self.assertEqual(permissions.public_entry("devices", "camera", "org.example.App", ["yes"])["app"], "org.example.App")

    def test_bounded_listing_never_returns_resource_metadata(self):
        """List only permission names, never potentially private resource data."""
        bus, store = FakeBus(), FakeStore()

        async def fake_portal():
            return bus, store, 2

        with mock.patch.object(permissions, "portal", new=fake_portal):
            result = asyncio.run(permissions.list_grants())
        self.assertTrue(bus.closed)
        self.assertEqual(result["entries"][0]["app"], "org.example.App")
        self.assertEqual(result["entries"][0]["grants"], ["yes"])
        self.assertTrue(result["canRevoke"])
        self.assertNotIn("data", result["entries"][0])

    def test_revocation_requires_exact_user_selection_and_confirms_readback(self):
        """Remove only one specified app's grant and verify it disappeared."""
        bus, store = FakeBus(), FakeStore()

        async def fake_portal():
            return bus, store, 2

        with mock.patch.object(permissions, "portal", new=fake_portal):
            result = asyncio.run(permissions.revoke("devices", "camera", "org.example.App"))
        self.assertTrue(bus.closed)
        self.assertEqual(store.revoked, ("devices", "camera", "org.example.App"))
        self.assertTrue(result["ok"])
        self.assertEqual(permissions.main(["revoke", "devices"]), 2)

    def test_rejected_resource_and_unsupported_version(self):
        """Reject invalid tables and portals lacking per-app delete support."""
        with self.assertRaises(ValueError):
            asyncio.run(permissions.revoke("secrets", "credentials", "org.example.App"))

        async def old_portal():
            return FakeBus(), FakeStore(), 1

        with mock.patch.object(permissions, "portal", new=old_portal), self.assertRaises(ValueError):
            asyncio.run(permissions.revoke("devices", "camera", "org.example.App"))


if __name__ == "__main__":
    unittest.main()
