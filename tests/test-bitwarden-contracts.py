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


class ObservedLock:
    """Expose contention at the clipboard publication boundary."""

    def __init__(self):
        """Create a real lock with a contention signal."""
        self.lock = threading.Lock()
        self.held = False
        self.waiting = threading.Event()

    def __enter__(self):
        """Expose attempts to enter while a publication holds the lock."""
        if self.held:
            self.waiting.set()
        self.lock.acquire()
        self.held = True

    def __exit__(self, *_):
        """Release the lock after the observed critical section."""
        self.held = False
        self.lock.release()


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
        worker.credential_lock = threading.Lock()
        worker.clipboard_lock = threading.Lock()
        worker.generator_epoch = 0
        worker.generated = ""
        worker.generator_settings = self.adapter.GENERATOR_DEFAULTS.copy()
        worker.authenticating = False
        worker.keyring_saved = True
        worker.items = [entry] if entry else []
        worker.urls = {}
        worker.search_terms = {}
        worker.cache_lock = threading.Lock()
        worker.refresh_generation = 0
        worker.refresh_busy = False
        worker.refresh_busy_generation = 0
        worker.last_refresh = 0.0
        worker.send = lambda message: None
        worker.cached_status = "unlocked"
        worker.last_status_checked = 0
        worker.timeout_seconds = 0
        worker.touch = lambda: None
        worker.status = lambda: "unlocked"
        return worker

    def test_generator_options_reject_invalid_input(self):
        """A caller cannot bypass CLI feature constraints or inject arguments."""
        defaults = self.adapter.GENERATOR_DEFAULTS.copy()
        self.assertEqual(self.adapter.generator_options(defaults), defaults)
        for changes in (
            {"length": 4},
            {"length": 129},
            {"words": 2},
            {"words": 21},
            {"special": False},
            {"uppercase": False, "lowercase": False, "number": False, "special": False},
            {"minNumber": -1},
            {"minNumber": 25},
            {"minNumber": 20, "minSpecial": 20},
            {"separator": "--nointeraction"},
            {"separator": "line\nbreak"},
            {"length": True},
            {"kind": "username"},
        ):
            with self.subTest(changes=changes):
                self.assertIsNone(self.adapter.generator_options({**defaults, **changes}))
        self.assertIsNone(self.adapter.generator_options({**defaults, "unexpected": 1}))

    def test_generator_uses_cli_controls_without_vault_session(self):
        """Generation calls only the native CLI and never persists generated values."""
        worker = self.new_worker()
        worker.session = None
        settings = {
            **self.adapter.GENERATOR_DEFAULTS,
            "kind": "password",
            "length": 32,
            "uppercase": False,
            "minNumber": 2,
            "minSpecial": 3,
        }
        worker.store_generator_settings = lambda options: True
        with patch.object(self.adapter, "bw", return_value=SECRET) as cli:
            self.assertEqual(worker.generate(settings), SECRET)
        self.assertEqual(worker.generated, SECRET)
        cli.assert_called_once_with(
            "generate",
            "--length",
            "32",
            "--lowercase",
            "--number",
            "--special",
            "--ambiguous",
            "--minNumber",
            "2",
            "--minSpecial",
            "3",
        )
        with patch.object(worker, "private_copy", return_value=True) as copied:
            self.assertTrue(worker.copy_generated())
            copied.assert_called_once_with(SECRET)
        worker.clear_generated()
        self.assertFalse(worker.copy_generated())

    def test_passphrase_generation_supports_independent_settings(self):
        """Passphrase-specific flags are not mixed with password flags."""
        worker = self.new_worker()
        worker.session = None
        worker.store_generator_settings = lambda options: True
        settings = {
            **self.adapter.GENERATOR_DEFAULTS,
            "kind": "passphrase",
            "words": 7,
            "separator": "space",
            "capitalize": True,
            "includeNumber": True,
        }
        with patch.object(self.adapter, "bw", return_value=SECRET) as cli:
            self.assertEqual(worker.generate(settings), SECRET)
        cli.assert_called_once_with("generate", "--passphrase", "--words", "7", "--separator", "space", "--capitalize", "--includeNumber")

    def test_login_field_order_and_all_websites(self):
        """Expose actionable URIs without leaking credentials into the index."""
        entry = self.adapter.metadata(
            {
                "id": IDENT,
                "name": "Example",
                "type": 1,
                "login": {
                    "username": "alice",
                    "password": SECRET,
                    "totp": "secret",
                    "uris": [{"uri": "https://example.com/sign-in"}, {"uri": "https://second.example.org"}, {"uri": "javascript:alert(1)"}],
                },
            }
        )
        keys = [field["key"] for field in entry["fields"]]
        self.assertEqual(keys[:5], ["uri:0", "uri:1", "username", "password", "totp"])
        self.assertNotIn(SECRET, json.dumps(entry))
        self.assertNotIn("sign-in", json.dumps(entry))
        self.assertNotIn("uri:2", keys)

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

    def test_website_details_mask_paths_but_copy_full_url(self):
        """URI query strings stay out of QML and remain available only on demand."""
        uri = "https://example.test/login?access_token=synthetic-secret"
        record = {
            "id": IDENT,
            "name": "Example login",
            "type": 1,
            "login": {"username": "alice", "uris": [{"uri": uri}]},
        }
        entry = self.adapter.metadata(record)
        worker = self.new_worker(entry)
        worker.status = lambda: "unlocked"
        with patch.object(self.adapter, "bw", return_value=json.dumps(record)):
            details = worker.details(IDENT)
            website = next(field for field in details["fields"] if field["key"] == "uri:0")
            self.assertEqual(website["value"], "https://example.test")
            self.assertNotIn("access_token", json.dumps(details))
            with patch.object(worker, "private_copy", return_value=True) as copied:
                self.assertTrue(worker.copy(IDENT, "uri:0"))
                copied.assert_called_once_with(uri)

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

    def test_login_copy_preserves_whitespace(self):
        """The exact structured login field is copied, including whitespace."""
        item = {
            "id": IDENT,
            "name": "Login",
            "type": 1,
            "login": {"username": "  example\t", "password": "  synthetic password\n\t "},
        }
        worker = self.new_worker(self.adapter.metadata(item))
        with (
            patch.object(self.adapter, "bw", return_value=json.dumps(item)),
            patch.object(worker, "private_copy", return_value=True) as copied,
        ):
            for field, value in item["login"].items():
                self.assertTrue(worker.copy(IDENT, field))
                copied.assert_called_with(value)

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
        request_threads = []
        worker = self.new_worker(self.adapter.metadata({"id": IDENT, "name": "Cached", "type": 2}))
        worker.last_status_checked = time.monotonic()
        replies = []
        worker.send = replies.append

        def cli(*args, **_kwargs):
            if args[:2] == ("list", "items"):
                request_threads.append(threading.current_thread())
                entered.set()
                if not release.wait(15):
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
            locked = threading.Event()

            def lock_while_refreshing():
                worker.dispatch({"id": 2, "op": "lock"})
                locked.set()

            lock_thread = threading.Thread(target=lock_while_refreshing, daemon=True)
            lock_thread.start()
            try:
                self.assertTrue(locked.wait(5))
                self.assertIsNone(worker.session)
            finally:
                release.set()
                lock_thread.join(2)
            self.assertFalse(lock_thread.is_alive())
            request_threads[0].join(5)
            self.assertFalse(request_threads[0].is_alive())
            self.assertFalse(worker.refresh_busy)
            self.assertEqual(worker.items, [])
            self.assertFalse(any(reply.get("id") == 1 for reply in replies))

    def test_lock_waits_for_active_clipboard_publication(self):
        """No secret from an in-flight copy may appear after Lock completes."""
        entry = self.adapter.metadata(
            {
                "id": IDENT,
                "name": "Synthetic",
                "type": 1,
                "login": {"password": SECRET},
            }
        )
        worker = self.new_worker(entry)
        entered = threading.Event()
        release = threading.Event()
        locked = threading.Event()
        events = []

        worker.clipboard_lock = ObservedLock()

        def publish(value):
            entered.set()
            if not release.wait(3):
                raise RuntimeError("Synthetic clipboard never completed")
            events.append(("publish", value))
            return True

        worker.private_copy = publish
        with (
            patch.object(
                self.adapter,
                "bw",
                side_effect=lambda *args, **kwargs: json.dumps({"login": {"password": SECRET}}) if args[:2] == ("get", "item") else "",
            ),
            patch.object(self.adapter, "secret_storage", return_value=True),
        ):
            copy_thread = threading.Thread(target=worker.copy, args=(IDENT, "password"))
            copy_thread.start()
            self.assertTrue(entered.wait(1))

            def finish_lock():
                worker.lock()
                events.append(("locked", None))
                locked.set()

            lock_thread = threading.Thread(target=finish_lock)
            lock_thread.start()
            self.assertTrue(worker.clipboard_lock.waiting.wait(1))
            self.assertFalse(locked.is_set())
            release.set()
            copy_thread.join(2)
            lock_thread.join(2)
        self.assertFalse(copy_thread.is_alive())
        self.assertFalse(lock_thread.is_alive())
        self.assertEqual(events, [("publish", SECRET), ("locked", None)])
        self.assertIsNone(worker.session)

    def test_external_lock_detection_waits_for_sensitive_copy(self):
        """An observed external lock cannot finish before a pending secret write."""
        entry = self.adapter.metadata(
            {
                "id": IDENT,
                "name": "Synthetic",
                "type": 1,
                "login": {"password": SECRET},
            }
        )
        worker = self.new_worker(entry)
        worker.status = self.adapter.Worker.status.__get__(worker)
        worker.clipboard_lock = ObservedLock()
        entered = threading.Event()
        release = threading.Event()
        observed = threading.Event()
        events = []

        def publish(value):
            entered.set()
            if not release.wait(3):
                raise RuntimeError("Synthetic clipboard never completed")
            events.append(("published", value))
            return True

        def cli(*args, **_kwargs):
            if args[:2] == ("get", "item"):
                return json.dumps({"login": {"password": SECRET}})
            if args[0] == "status":
                state = "locked" if threading.current_thread().name == "external-status" else "unlocked"
                return json.dumps({"status": state})
            return ""

        worker.private_copy = publish
        with patch.object(self.adapter, "bw", side_effect=cli), patch.object(self.adapter, "secret_storage", return_value=True):
            copy_thread = threading.Thread(target=worker.copy, args=(IDENT, "password"))
            copy_thread.start()
            self.assertTrue(entered.wait(1))

            def observe_lock():
                events.append(("observed", worker.status()))
                observed.set()

            status_thread = threading.Thread(target=observe_lock, name="external-status")
            status_thread.start()
            try:
                self.assertTrue(worker.clipboard_lock.waiting.wait(1))
                self.assertFalse(observed.is_set())
            finally:
                release.set()
                copy_thread.join(2)
                status_thread.join(2)
        self.assertFalse(copy_thread.is_alive())
        self.assertFalse(status_thread.is_alive())
        self.assertEqual(events, [("published", SECRET), ("observed", "locked")])
        self.assertIsNone(worker.session)

    def test_lock_cancels_copy_waiting_for_cli(self):
        """A pending fetch must not enter the clipboard critical section after Lock."""
        entry = self.adapter.metadata(
            {
                "id": IDENT,
                "name": "Synthetic",
                "type": 1,
                "login": {"password": SECRET},
            }
        )
        worker = self.new_worker(entry)
        fetching = threading.Event()
        release = threading.Event()
        copied = []

        def lookup(*args, **kwargs):
            if args[:2] == ("get", "item"):
                fetching.set()
                if not release.wait(3):
                    raise RuntimeError("Synthetic fetch never completed")
                return json.dumps({"login": {"password": SECRET}})
            return ""

        worker.private_copy = lambda value: copied.append(value) or True
        with patch.object(self.adapter, "bw", side_effect=lookup), patch.object(self.adapter, "secret_storage", return_value=True):
            worker_thread = threading.Thread(target=worker.copy, args=(IDENT, "password"))
            worker_thread.start()
            self.assertTrue(fetching.wait(1))
            worker.lock()
            release.set()
            worker_thread.join(2)
        self.assertFalse(worker_thread.is_alive())
        self.assertEqual(copied, [])
        self.assertIsNone(worker.session)

    def test_lock_revokes_before_external_cleanup(self):
        """Slow Secret Service cleanup must not keep the local vault usable."""
        entry = self.adapter.metadata({"id": IDENT, "name": "Synthetic", "type": 2})
        worker = self.new_worker(entry)
        worker.auth_generation = 3
        worker.refresh_generation = 7
        storage_entered = threading.Event()
        finish_cleanup = threading.Event()
        events = []
        worker.send = events.append

        def remove(_action):
            storage_entered.set()
            if not finish_cleanup.wait(3):
                raise RuntimeError("Synthetic cleanup timed out")
            return True

        with patch.object(self.adapter, "secret_storage", side_effect=remove), patch.object(self.adapter, "bw", return_value=""):
            lock_thread = threading.Thread(target=worker.lock)
            lock_thread.start()
            self.assertTrue(storage_entered.wait(1))
            self.assertIsNone(worker.session)
            self.assertEqual(worker.cached_status, "locked")
            self.assertEqual(worker.items, [])
            self.assertEqual(worker.auth_generation, 4)
            self.assertEqual(worker.refresh_generation, 8)
            self.assertEqual(events[0]["state"], "locked")
            finish_cleanup.set()
            lock_thread.join(2)
            self.assertFalse(lock_thread.is_alive())

    def test_search_keystrokes_never_wait_for_status_cli(self):
        """Search the retained index while periodic status checks run separately."""
        entry = self.adapter.metadata({"id": IDENT, "name": "Cached", "type": 2})
        worker = self.new_worker(entry)
        worker.last_status_checked = 0
        replies = []
        worker.send = replies.append

        def unavailable_status():
            raise AssertionError("Search must not initiate a synchronous CLI status check")

        worker.status = unavailable_status
        worker.dispatch({"id": 1, "op": "search", "query": "cached"})
        self.assertEqual(replies[0]["items"][0]["id"], IDENT)
        self.assertEqual(replies[0]["state"], "unlocked")

    def test_slow_details_cannot_delay_lock_or_reply_after_lock(self):
        """A blocked record retrieval cannot hold up Lock or publish details."""
        entry = self.adapter.metadata({"id": IDENT, "name": "Note", "type": 2, "notes": SECRET})
        worker = self.new_worker(entry)
        entered = threading.Event()
        finish_lookup = threading.Event()
        request_threads = []
        replies = []
        worker.send = replies.append

        def cli(*args, **_kwargs):
            if args[:2] == ("get", "item"):
                request_threads.append(threading.current_thread())
                entered.set()
                if not finish_lookup.wait(15):
                    raise RuntimeError("Synthetic lookup timed out")
                return json.dumps({"notes": SECRET})
            if args[0] == "lock":
                return ""
            return "{}"

        with patch.object(self.adapter, "bw", side_effect=cli), patch.object(self.adapter, "secret_storage", return_value=True):
            worker.dispatch({"id": 1, "op": "details", "item": IDENT})
            self.assertTrue(entered.wait(1))
            locked = threading.Event()

            def lock_while_loading_details():
                worker.dispatch({"id": 2, "op": "lock"})
                locked.set()

            lock_thread = threading.Thread(target=lock_while_loading_details, daemon=True)
            lock_thread.start()
            try:
                self.assertTrue(locked.wait(5))
                self.assertIsNone(worker.session)
            finally:
                finish_lookup.set()
                lock_thread.join(2)
            self.assertFalse(lock_thread.is_alive())
            request_threads[0].join(5)
            self.assertFalse(request_threads[0].is_alive())
            self.assertFalse(any(reply.get("id") == 1 for reply in replies))
            self.assertTrue(any(reply.get("id") == 2 for reply in replies))

    def test_signin_leaves_locked_vault_ready_for_unlock(self):
        """A normal completed sign-in must not be mistaken for cancellation."""
        worker = self.new_worker()
        worker.authenticating = True
        worker.status = self.adapter.Worker.status.__get__(worker, self.adapter.Worker)
        events = []
        worker.send = events.append

        with (
            patch.object(self.adapter, "authenticate_account", return_value=("signed_in", "synthetic-new-session")),
            patch.object(self.adapter, "bw", return_value=json.dumps({"status": "locked"})),
            patch.object(self.adapter, "secret_storage", return_value=True),
        ):
            worker.authenticate_gui(worker.auth_generation)
        self.assertEqual(events[-1]["event"], "authentication")
        self.assertEqual(events[-1]["result"], "signed_in")
        self.assertEqual(events[-1]["state"], "locked")
        self.assertIsNone(worker.session)

    def test_cancelled_login_cannot_reinstall_session_after_lock(self):
        """A delayed authentication result cannot restore a revoked session."""
        worker = self.new_worker()
        worker.authenticating = True
        entered = threading.Event()
        release = threading.Event()
        events = []
        worker.send = events.append

        def authenticate(_state, _ask):
            entered.set()
            if not release.wait(3):
                raise RuntimeError("Synthetic login timed out")
            return ("unlocked", "synthetic-new-session")

        with (
            patch.object(self.adapter, "authenticate_account", side_effect=authenticate),
            patch.object(self.adapter, "secret_storage", return_value=True) as storage,
            patch.object(self.adapter, "bw", return_value=""),
        ):
            thread = threading.Thread(target=worker.authenticate_gui, args=(worker.auth_generation,))
            thread.start()
            self.assertTrue(entered.wait(1))
            worker.lock()
            release.set()
            thread.join(2)
            self.assertFalse(thread.is_alive())
        self.assertIsNone(worker.session)
        self.assertEqual(worker.cached_status, "locked")
        self.assertFalse(any(call.args[0] == "write" for call in storage.call_args_list))

    def test_lock_removes_credential_after_inflight_unlock_write(self):
        """A delayed Secret Service write must never restore an unlock after Lock."""
        worker = self.new_worker()
        worker.authenticating = True
        worker.last_status_checked = time.monotonic()
        writing = threading.Event()
        allow_write = threading.Event()
        events = []
        revoked = threading.Event()

        def observe(event):
            events.append(event)
            if isinstance(event, dict) and event.get("event") == "vault_state" and event.get("state") == "locked":
                revoked.set()

        worker.send = observe

        def storage(op, value=None):
            events.append(op)
            if op == "write":
                writing.set()
                if not allow_write.wait(15):
                    raise RuntimeError("Synthetic credential write timed out")
            return True

        with (
            patch.object(self.adapter, "authenticate_account", return_value=("unlocked", "synthetic-new-session")),
            patch.object(self.adapter, "secret_storage", side_effect=storage),
            patch.object(self.adapter, "bw", return_value=""),
        ):
            thread = threading.Thread(target=worker.authenticate_gui, args=(worker.auth_generation,))
            thread.start()
            self.assertTrue(writing.wait(1))
            lock_thread = threading.Thread(target=worker.lock)
            lock_thread.start()
            try:
                self.assertTrue(revoked.wait(5))
                self.assertIsNone(worker.session)
            finally:
                allow_write.set()
                thread.join(2)
                lock_thread.join(2)
            self.assertFalse(thread.is_alive())
            self.assertFalse(lock_thread.is_alive())
        self.assertEqual([event for event in events if isinstance(event, str)], ["write", "remove"])
        self.assertFalse(worker.keyring_saved)
        self.assertIsNone(worker.session)

    def test_stale_status_cannot_reunlock_after_explicit_lock(self):
        """External status observations are scoped to their original session."""
        worker = self.new_worker()
        worker.status = self.adapter.Worker.status.__get__(worker, self.adapter.Worker)
        entered = threading.Event()
        finish_status = threading.Event()

        def cli(*args, **_kwargs):
            if args[0] == "status":
                entered.set()
                if not finish_status.wait(3):
                    raise RuntimeError("Synthetic status timed out")
                return json.dumps({"status": "unlocked"})
            return ""

        with patch.object(self.adapter, "bw", side_effect=cli), patch.object(self.adapter, "secret_storage", return_value=True):
            checking = threading.Thread(target=worker.status)
            checking.start()
            self.assertTrue(entered.wait(1))
            worker.lock()
            finish_status.set()
            checking.join(2)
        self.assertIsNone(worker.session)
        self.assertEqual(worker.cached_status, "locked")
        self.assertEqual(worker.items, [])

    def test_generator_keeps_copy_explicit_and_uses_cli(self):
        """The official generator supplies values; clipboard writes require Copy."""
        worker = self.new_worker()
        worker.session = None
        worker.store_generator_settings = lambda options: True
        settings = {**self.adapter.GENERATOR_DEFAULTS, "kind": "passphrase"}
        with (
            patch.object(self.adapter, "bw", return_value=SECRET + "\n") as cli,
            patch.object(worker, "private_copy", return_value=True) as copied,
        ):
            self.assertEqual(worker.generate(settings), SECRET)
            self.assertIn("--passphrase", cli.call_args.args)
            copied.assert_not_called()
            self.assertTrue(worker.copy_generated())
            copied.assert_called_once_with(SECRET)
            self.assertIsNone(worker.generate({"kind": "invalid"}))


if __name__ == "__main__":
    unittest.main()
