"""Verify Bitwarden vault actions without reading a real account or keyring."""

import importlib.util
import json
import threading
import unittest
from pathlib import Path
from unittest.mock import patch

SOURCE = Path(__file__).resolve().parents[1] / "modules/desktop/hyprland/shell/integrations/bitwarden/bitwarden-adapter.py"
IDENT = "11111111-1111-1111-1111-111111111111"
SECRET = "private-synthetic-value"


def load_adapter():
    """Import the actual adapter under the repository's packaged Python deps."""
    spec = importlib.util.spec_from_file_location("desktop_bitwarden", SOURCE)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class BitwardenContracts(unittest.TestCase):
    """Check the dangerous edges with simulated CLI responses only."""

    @classmethod
    def setUpClass(cls):
        """Import the real implementation once."""
        cls.adapter = load_adapter()

    def new_worker(self, entry=None):
        """Create memory-only state, never calling the user's Secret Service."""
        worker = self.adapter.Worker.__new__(self.adapter.Worker)
        worker.session = "synthetic-not-a-session"
        worker.restore_pending = False
        worker.auth_generation = 0
        worker.prompt_lock = threading.Lock()
        worker.pending_prompt = None
        worker.cli_lock = threading.Lock()
        worker.keyring_saved = True
        worker.items = [entry] if entry else []
        worker.urls = {}
        worker.search_terms = {}
        worker.cached_status = "unlocked"
        worker.last_status_checked = 0
        worker.timeout_seconds = 0
        worker.touch = lambda: None
        worker.status = lambda: "unlocked"
        return worker

    def test_all_vault_types_expose_only_field_labels(self):
        """Metadata must never send decrypted notes, card numbers or keys to QML."""
        cases = (
            (1, {"login": {"username": "example", "password": SECRET, "totp": SECRET}}, "password"),
            (2, {"notes": SECRET}, "notes"),
            (3, {"card": {"number": SECRET, "code": "123"}}, "card.number"),
            (4, {"identity": {"email": SECRET}}, "identity.email"),
            (5, {"sshKey": {"privateKey": SECRET, "publicKey": "public-synthetic"}}, "sshKey.privateKey"),
        )
        for kind, values, expected in cases:
            with self.subTest(kind=kind):
                item = {"id": IDENT, "name": "Synthetic item", "type": kind, **values}
                metadata = self.adapter.metadata(item)
                self.assertIsNotNone(metadata)
                self.assertIn(expected, [field["key"] for field in metadata["fields"]])
                self.assertNotIn(SECRET, json.dumps(metadata))
        custom = self.adapter.metadata(
            {"id": IDENT, "name": "Item", "type": 1, "fields": [{"name": "API key", "type": 1, "value": SECRET}]}
        )
        self.assertIn("custom:0", [field["key"] for field in custom["fields"]])
        self.assertNotIn(SECRET, json.dumps(custom))

    def test_search_username_folder_favorites_without_exposing_search_keys(self):
        """Private search terms stay on the worker and favorites rank first."""
        item = self.adapter.metadata({"id": IDENT, "name": "Router", "type": 1, "favorite": True})
        other = self.adapter.metadata({"id": "22222222-2222-2222-2222-222222222222", "name": "Regular", "type": 2})
        worker = self.new_worker(item)
        worker.items = [other, item]
        worker.search_terms = {IDENT: "account@example.test networking"}
        self.assertEqual([found["id"] for found in worker.search("account@example")], [IDENT])
        self.assertEqual([found["id"] for found in worker.search("favorites")], [IDENT])
        self.assertEqual(worker.search("networking")[0]["id"], IDENT)
        self.assertNotIn("account@example", json.dumps(item))

    def test_copy_retrieves_selected_card_field_only(self):
        """Copy one secret lazily, never through the returned search model."""
        entry = self.adapter.metadata({"id": IDENT, "name": "Card", "type": 3, "card": {"number": SECRET, "code": "999"}})
        worker = self.new_worker(entry)
        with (
            patch.object(self.adapter, "bw", return_value=json.dumps({"card": {"number": SECRET, "code": "999"}})) as cli,
            patch.object(worker, "private_copy", return_value=True) as copied,
        ):
            self.assertTrue(worker.copy(IDENT, "card.number"))
            copied.assert_called_once_with(SECRET)
            cli.assert_called_once_with("get", "item", IDENT, session="synthetic-not-a-session")
            self.assertFalse(worker.copy(IDENT, "identity.email"))

    def test_explicit_lock_reports_unavailable_storage_and_cli(self):
        """A failed keyring erasure must never masquerade as a successful lock."""
        worker = self.new_worker()
        with (
            patch.object(self.adapter, "secret_storage", return_value=None),
            patch.object(self.adapter, "bw", side_effect=RuntimeError("synthetic failure")),
        ):
            self.assertFalse(worker.lock())
        self.assertIsNone(worker.session)
        self.assertEqual(worker.cached_status, "unavailable")
        self.assertEqual(worker.items, [])

    def test_generator_uses_native_cli_and_private_clipboard(self):
        """Do not implement a second random source or disclose generated text."""
        worker = self.new_worker()
        with (
            patch.object(self.adapter, "bw", return_value=SECRET + "\n") as cli,
            patch.object(worker, "private_copy", return_value=True) as copied,
        ):
            self.assertTrue(worker.generate("passphrase"))
            self.assertIn("--passphrase", cli.call_args.args)
            copied.assert_called_once_with(SECRET)
            self.assertFalse(worker.generate("unknown"))


if __name__ == "__main__":
    unittest.main()
