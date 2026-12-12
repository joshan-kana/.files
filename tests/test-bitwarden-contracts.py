"""Verify Bitwarden vault actions without reading a real account or keyring."""

import importlib.util
import json
import threading
import time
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
        worker.cache_lock = threading.Lock()
        worker.refresh_generation = 0
        worker.refresh_busy = False
        worker.last_refresh = 0.0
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
        linked = self.adapter.metadata(
            {
                "id": IDENT,
                "name": "Item",
                "type": 1,
                "login": {"username": "example", "password": SECRET},
                "fields": [{"name": "Linked password", "type": 3, "linkedId": 101}],
            }
        )
        self.assertIn("custom:0", [field["key"] for field in linked["fields"]])
        self.assertNotIn(SECRET, json.dumps(linked))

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

    def test_on_demand_details_are_masked_and_excluded_from_search(self):
        """Reading a record retrieves values only after explicit selection."""
        entry = self.adapter.metadata({"id": IDENT, "name": "Recovery", "type": 2, "notes": SECRET})
        worker = self.new_worker(entry)
        item = {"id": IDENT, "name": "Recovery", "type": 2, "notes": SECRET}
        with patch.object(self.adapter, "bw", return_value=json.dumps(item)) as cli:
            detail = worker.details(IDENT)
            self.assertEqual(detail["fields"][0]["value"], SECRET)
            self.assertNotIn(SECRET, json.dumps(entry))
            cli.assert_called_once_with("get", "item", IDENT, session="synthetic-not-a-session")
        card = self.adapter.metadata({"id": IDENT, "name": "Card", "type": 3, "card": {"number": SECRET, "code": "999"}})
        worker.items = [card]
        with patch.object(self.adapter, "bw", return_value=json.dumps({"card": {"number": SECRET, "code": "999"}})):
            detail = worker.details(IDENT)
        self.assertTrue(all(field["concealed"] for field in detail["fields"]))

    def test_refresh_failure_keeps_last_working_index(self):
        """A temporary CLI failure is not an instruction to discard the index."""
        entry = self.adapter.metadata({"id": IDENT, "name": "Saved", "type": 2})
        worker = self.new_worker(entry)
        worker.last_status_checked = time.monotonic()
        with patch.object(self.adapter, "bw", side_effect=RuntimeError("Synthetic offline")):
            self.assertFalse(worker.refresh(worker.refresh_generation))
        self.assertEqual(worker.search("saved"), [entry])

    def test_linked_password_field_uses_original_login_value(self):
        """A linked custom field resolves to the native login without copying an ID."""
        item = {
            "id": IDENT,
            "name": "Login",
            "type": 1,
            "login": {"username": "example", "password": SECRET},
            "fields": [{"name": "Linked password", "type": 3, "linkedId": 101}],
        }
        worker = self.new_worker(self.adapter.metadata(item))
        with (
            patch.object(self.adapter, "bw", return_value=json.dumps(item)),
            patch.object(worker, "private_copy", return_value=True) as copied,
        ):
            self.assertTrue(worker.copy(IDENT, "custom:0"))
            copied.assert_called_once_with(SECRET)
            detail = worker.details(IDENT)
            linked = next(field for field in detail["fields"] if field["key"] == "custom:0")
            self.assertEqual(linked["value"], SECRET)
            self.assertTrue(linked["concealed"])

    def test_refresh_does_not_delay_lock_or_republish_stale_records(self):
        """A blocked CLI index rebuild cannot delay explicit Lock."""
        entered = threading.Event()
        release = threading.Event()
        worker = self.new_worker(self.adapter.metadata({"id": IDENT, "name": "Cached", "type": 2}))
        worker.last_status_checked = time.monotonic()
        replies = []
        worker.send = replies.append

        def cli(*args, **_kwargs):
            if args[:2] == ("list", "items"):
                entered.set()
                if not release.wait(3):
                    raise RuntimeError("Synthetic refresh stuck")
                return json.dumps([{"id": IDENT, "name": "New", "type": 2}])
            if args[0] == "lock":
                return ""
            return "[]"

        with (
            patch.object(self.adapter, "bw", side_effect=cli),
            patch.object(self.adapter, "secret_storage", return_value=True),
        ):
            worker.dispatch({"id": 1, "op": "refresh", "query": ""})
            self.assertTrue(entered.wait(1))
            self.assertEqual(worker.search("cached")[0]["name"], "Cached")
            start = time.monotonic()
            worker.dispatch({"id": 2, "op": "lock"})
            self.assertLess(time.monotonic() - start, 0.5)
            self.assertIsNone(worker.session)
            release.set()
            for _ in range(100):
                if not worker.refresh_busy:
                    break
                time.sleep(0.01)
            self.assertFalse(worker.refresh_busy)
            self.assertEqual(worker.items, [])
            self.assertFalse(any(reply.get("id") == 1 and reply.get("ok") for reply in replies))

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
