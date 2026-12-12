#!/usr/bin/env python3
"""Bitwarden CLI operations for the desktop Command Palette."""

import asyncio
import json
import os
import re
import signal
import subprocess
import sys
import threading
import time
from contextlib import nullcontext
from pathlib import Path
from urllib.parse import urlsplit, urlunsplit

import pexpect
from dbus_next import BusType, Message, MessageType
from dbus_next.aio import MessageBus

VALID_ID = re.compile(r"^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$", re.IGNORECASE)
MAX_OUTPUT = 8 * 1024 * 1024
TIMEOUTS = {0, 300, 900, 3600, 14400}

GENERATOR_DEFAULTS = {
    "kind": "password",
    "length": 24,
    "uppercase": True,
    "lowercase": True,
    "number": True,
    "special": True,
    "minNumber": 1,
    "minSpecial": 1,
    "ambiguous": True,
    "words": 5,
    "separator": "-",
    "capitalize": False,
    "includeNumber": False,
}
GENERATOR_SEPARATORS = {"-", "_", ".", "space", "empty"}


def generator_options(value):
    """Validate the entire generator configuration against the supported CLI."""
    if not isinstance(value, dict) or set(value) != set(GENERATOR_DEFAULTS):
        return None
    for key, default in GENERATOR_DEFAULTS.items():
        if type(value[key]) is not type(default):
            return None
    if value["kind"] not in ("password", "passphrase"):
        return None
    if not 5 <= value["length"] <= 128 or not 3 <= value["words"] <= 20:
        return None
    if value["separator"] not in GENERATOR_SEPARATORS:
        return None
    if not 0 <= value["minNumber"] <= value["length"] or not 0 <= value["minSpecial"] <= value["length"]:
        return None
    if value["minNumber"] + value["minSpecial"] > value["length"]:
        return None
    if not (value["uppercase"] or value["lowercase"] or value["number"] or value["special"]):
        return None
    if (not value["number"] and value["minNumber"]) or (not value["special"] and value["minSpecial"]):
        return None
    return value.copy()


def generator_args(options):
    """Build a fixed-allowlist invocation of Bitwarden's official generator."""
    if options["kind"] == "passphrase":
        result = ["generate", "--passphrase", "--words", str(options["words"]), "--separator", options["separator"]]
        if options["capitalize"]:
            result.append("--capitalize")
        if options["includeNumber"]:
            result.append("--includeNumber")
        return result
    result = ["generate", "--length", str(options["length"])]
    for flag, key in (
        ("--uppercase", "uppercase"),
        ("--lowercase", "lowercase"),
        ("--number", "number"),
        ("--special", "special"),
        ("--ambiguous", "ambiguous"),
    ):
        if options[key]:
            result.append(flag)
    if options["number"]:
        result.extend(("--minNumber", str(options["minNumber"])))
    if options["special"]:
        result.extend(("--minSpecial", str(options["minSpecial"])))
    return result


class AuthenticationCancelledError(Exception):
    """The credential dialog was dismissed."""


class UnsupportedAuthenticationError(Exception):
    """The CLI requested an authentication method this dialog cannot handle."""


_active_cli = None


def stop_authentication(_signal, _frame):
    """Stop interactive CLI children when the shell exits."""
    if _active_cli is not None and _active_cli.isalive():
        _active_cli.close(force=True)
    raise SystemExit(0)


def environment(session=None):
    """Give the palette its own restricted CLI state directory."""
    env = os.environ.copy()
    home = Path(env.get("XDG_STATE_HOME") or Path.home() / ".local/state")
    directory = home / "desktop-shell" / "bitwarden-cli"
    if directory.is_symlink():
        raise ValueError("Invalid Bitwarden storage location")
    directory.mkdir(parents=True, exist_ok=True, mode=0o700)
    directory.chmod(0o700)
    env["BITWARDENCLI_APPDATA_DIR"] = str(directory)
    env["LC_ALL"] = "C.UTF-8"
    env.pop("BW_SESSION", None)
    if session:
        env["BW_SESSION"] = session
    return env


def bw(*args, session=None, timeout=20):
    """Run the official CLI without passing its output to QML or logs."""
    result = subprocess.run(
        ["bw", *args],
        env=environment(session),
        stdin=subprocess.DEVNULL,
        capture_output=True,
        timeout=timeout,
    )
    if result.returncode or len(result.stdout) > MAX_OUTPUT:
        raise RuntimeError("Bitwarden operation failed")
    return result.stdout.decode("utf-8")


def safe_uri(value, include_path=False):
    """Accept ordinary website URIs but never expose credentials or URL tokens."""
    if not isinstance(value, str) or len(value) > 2048:
        return ""
    if any(ord(char) < 32 or ord(char) == 127 for char in value):
        return ""
    try:
        uri = urlsplit(value)
        if uri.scheme not in ("https", "http") or not uri.hostname or uri.username or uri.password:
            return ""
        return urlunsplit(
            (
                uri.scheme,
                uri.netloc,
                uri.path if include_path else "",
                uri.query if include_path else "",
                uri.fragment if include_path else "",
            )
        )
    except ValueError:
        return ""


# Copy actions describe field paths, never the fields' decrypted values.
ITEM_TYPES = {1: "Login", 2: "Secure Note", 3: "Card", 4: "Identity", 5: "SSH Key"}
ITEM_FIELDS = {
    3: (
        ("card.number", "Card Number"),
        ("card.cardholderName", "Cardholder"),
        ("card.brand", "Card Brand"),
        ("card.expMonth", "Expiry Month"),
        ("card.expYear", "Expiry Year"),
        ("card.code", "Security Code"),
    ),
    4: tuple(
        ("identity." + name, label)
        for name, label in (
            ("title", "Title"),
            ("firstName", "First Name"),
            ("middleName", "Middle Name"),
            ("lastName", "Last Name"),
            ("username", "Username"),
            ("company", "Company"),
            ("ssn", "Social Security Number"),
            ("passportNumber", "Passport Number"),
            ("licenseNumber", "Licence Number"),
            ("email", "Email"),
            ("phone", "Phone"),
            ("address1", "Address Line 1"),
            ("address2", "Address Line 2"),
            ("address3", "Address Line 3"),
            ("city", "City"),
            ("state", "State"),
            ("postalCode", "Postal Code"),
            ("country", "Country"),
        )
    ),
    5: (("sshKey.publicKey", "Public Key"), ("sshKey.keyFingerprint", "Fingerprint"), ("sshKey.privateKey", "Private Key")),
}


def metadata(item, folders=None):
    """Expose item types and available actions, never decrypted field values."""
    if not isinstance(item, dict) or not VALID_ID.fullmatch(str(item.get("id", ""))):
        return None
    kind = ITEM_TYPES.get(item.get("type"))
    if not kind:
        return None
    login = item.get("login") if isinstance(item.get("login"), dict) else {}
    uris = login.get("uris") if isinstance(login.get("uris"), list) else []
    url = next((safe for entry in uris if isinstance(entry, dict) if (safe := safe_uri(entry.get("uri")))), "")
    fields = []
    for index, uri in enumerate(uris[:16]):
        if isinstance(uri, dict) and safe_uri(uri.get("uri")):
            fields.append({"key": f"uri:{index}", "name": "Website" if len(uris) == 1 else f"Website {index + 1}"})
    if item.get("type") == 1:
        fields.extend(
            {"key": field, "name": label}
            for field, label in (("username", "Username"), ("password", "Password"), ("totp", "Verification Code"))
            if login.get(field)
        )
    if item.get("notes"):
        fields.append({"key": "notes", "name": "Secure Note" if item.get("type") == 2 else "Notes"})
    source = item.get({3: "card", 4: "identity", 5: "sshKey"}.get(item.get("type"), ""))
    if isinstance(source, dict):
        fields.extend(
            {"key": field, "name": label} for field, label in ITEM_FIELDS.get(item.get("type"), ()) if source.get(field.split(".", 1)[1])
        )
    for index, field in enumerate(item.get("fields") or []):
        if (
            isinstance(field, dict)
            and field.get("type") in (0, 1, 2, 3)
            and field.get("name")
            and (field.get("value") is not None if field.get("type") != 3 else field.get("linkedId") in (100, 101))
            and len(fields) < 32
        ):
            fields.append({"key": "custom:" + str(index), "name": str(field["name"])[:80]})
    folder = (folders or {}).get(item.get("folderId"), "")
    detail = urlsplit(url).hostname if url else kind
    return {
        "id": str(item["id"]),
        "name": str(item.get("name") or "Unnamed item").replace("\n", " ")[:200],
        "genericName": (("★ " if item.get("favorite") is True else "") + detail + (" · " + folder if folder else ""))[:180],
        "kind": kind,
        "favorite": item.get("favorite") is True,
        "folder": folder,
        "icon": {1: "dialog-password", 2: "text-x-generic", 3: "x-office-address-book", 4: "contact-new", 5: "application-x-pem-key"}.get(
            item.get("type")
        ),
        "key": "",
        "fields": fields,
        "hasUsername": bool(login.get("username")),
        "hasPassword": bool(login.get("password")),
        "hasTotp": bool(login.get("totp")),
        "url": url,
    }


def choose_two_step_method(child, ask):
    """Show only the methods offered by the active CLI prompt."""
    frame = child.buffer
    try:
        while True:
            frame += child.read_nonblocking(size=8192, timeout=0.15)
    except pexpect.TIMEOUT:
        pass

    # Inquirer renders the actual enabled providers as terminal lines,
    # followed by a Cancel option. Do not guess unsupported providers.
    screen = re.sub(r"\x1b\[[0-?]*[ -/]*[@-~]", "", frame)
    screen = re.sub(r"\x1b\][^\x07]*(?:\x07|\x1b\\)", "", screen)
    lines = [re.sub(r"^[\s\u276f>\u2714?\u25cf]+", "", line).strip() for line in screen.replace("\r", "\n").splitlines()]
    try:
        end = max(index for index, label in enumerate(lines) if label == "Cancel")
    except ValueError as error:
        raise UnsupportedAuthenticationError("Bitwarden verification methods unavailable") from error
    start = max((index for index, label in enumerate(lines[:end]) if "Two-step login method:" in label), default=-1)
    methods = [
        label for label in lines[start + 1 : end] if label and label != "(Use arrow keys)" and not all(char in "─- " for char in label)
    ]
    if not 1 <= len(methods) <= 8 or len(set(methods)) != len(methods):
        raise UnsupportedAuthenticationError("Invalid Bitwarden verification methods")

    choices = [field for index, name in enumerate(methods) for field in (str(index), name)]
    choice = ask("--menu", "Choose a verification method", *choices)
    if not choice.isdecimal() or int(choice) >= len(methods):
        raise ValueError("Invalid Bitwarden verification method")
    for _ in range(int(choice)):
        child.send("\x1b[B")
    child.send("\r")


def select_login_method(ask):
    """Select sign-in method or account server through palette prompts."""
    method = ask(
        "--menu",
        "Sign in to Bitwarden",
        "password",
        "Email and master password",
        "sso",
        "Single sign-on (SSO)",
        "server",
        "Change sign-in server",
    )
    if method == "server":
        server = ask(
            "--menu",
            "Choose Bitwarden server",
            "bitwarden.com",
            "Bitwarden US",
            "bitwarden.eu",
            "Bitwarden EU",
            "custom",
            "Self-hosted server…",
        )
        if server == "custom":
            server = ask("--inputbox", "HTTPS URL of your Bitwarden server")
            uri = urlsplit(server)
            if (
                uri.scheme != "https"
                or not uri.hostname
                or uri.username
                or uri.password
                or uri.query
                or uri.fragment
                or uri.path not in ("", "/")
                or len(server) > 2048
                or server != server.strip()
                or any(ord(char) <= 32 or ord(char) == 127 for char in server)
            ):
                raise ValueError("Invalid Bitwarden server")
            try:
                port = uri.port
            except ValueError as error:
                raise ValueError("Invalid Bitwarden server port") from error
            if port == 0:
                raise ValueError("Invalid Bitwarden server port")
        elif server not in ("bitwarden.com", "bitwarden.eu"):
            raise ValueError("Invalid Bitwarden server")
        bw("config", "server", server)
        return "server"
    if method not in ("password", "sso"):
        raise ValueError("Unsupported Bitwarden sign-in method")
    return method


def authenticate_account(state, ask):
    """Let the CLI handle interactive login, MFA and device verification."""
    global _active_cli
    if state not in ("locked", "unauthenticated"):
        raise RuntimeError("No Bitwarden account")
    if state == "locked":
        method = ask(
            "--menu",
            "Unlock or sign out of Bitwarden",
            "password",
            "Unlock vault",
            "logout",
            "Sign out to change account or server",
        )
        if method == "logout":
            bw("logout")
            return "signed_out", None
        if method != "password":
            raise ValueError("Invalid Bitwarden vault action")
    else:
        method = select_login_method(ask)
    if method == "server":
        return "server", None
    # Keep passwords, verification codes and email out of the process list.
    # SSO uses the CLI's own browser callback and signs in before unlocking.
    arguments = (
        ["login", "--sso", "--raw"] if method == "sso" else (["login", "--raw"] if state == "unauthenticated" else ["unlock", "--raw"])
    )

    child = pexpect.spawn(
        "bw",
        arguments,
        env=environment(),
        encoding="utf-8",
        echo=False,
        timeout=90,
        maxread=2048,
    )
    _active_cli = child
    # Inquirer redraws completed prompts as the terminal updates. Treat each
    # question as a stage, not a fresh request every time its label reappears.
    seen = {"email"} if state == "locked" else set()
    if method == "sso":
        seen.update(("email", "password"))
    prompts = (
        ("email", r"Email address:"),
        ("password", r"Master password:"),
        ("method", r"Two-step login method:"),
        ("code", r"Two-step login code:"),
        ("device", r"New device verification required[^\r\n]*:"),
    )
    try:
        for _ in range(14):
            remaining = [(name, pattern) for name, pattern in prompts if name not in seen]
            index = child.expect(
                [pattern for _, pattern in remaining] + [pexpect.EOF, pexpect.TIMEOUT],
                timeout=300 if method == "sso" else 90,
            )
            if index == len(remaining):
                child.close()
                if child.exitstatus != 0:
                    raise RuntimeError("Bitwarden login failed")
                cleaned = re.sub(r"\x1b\[[0-9;?]*[ -/]*[@-~]", "", child.before)
                matches = re.findall(r"(?m)^[A-Za-z0-9+/=]{40,4096}\r?$", cleaned)
                if matches:
                    return "unlocked", matches[-1].strip()
                if state == "unauthenticated":
                    # Some valid sign-ins leave the vault locked until a separate unlock.
                    return "signed_in", None
                raise RuntimeError("Bitwarden did not return a session")
            if index == len(remaining) + 1:
                raise TimeoutError("Bitwarden authentication timed out")
            step = remaining[index][0]
            seen.add(step)
            if step == "email":
                answer = ask("--inputbox", "Bitwarden account email")
                if len(answer) > 254 or "\n" in answer or "\r" in answer or "@" not in answer:
                    raise ValueError("Invalid Bitwarden account email")
                child.sendline(answer)
                answer = None
            elif step == "password":
                answer = ask("--password", "Bitwarden master password")
                child.sendline(answer)
                answer = None
            elif step == "method":
                choose_two_step_method(child, ask)
            elif step in ("code", "device"):
                answer = ask("--password", "Bitwarden verification code")
                if len(answer) > 128 or not answer.isascii():
                    raise ValueError("Invalid verification code")
                child.sendline(answer)
                answer = None
        raise UnsupportedAuthenticationError("Too many Bitwarden verification steps")
    except pexpect.TIMEOUT as error:
        raise TimeoutError("Bitwarden authentication timed out") from error
    except pexpect.EOF as error:
        raise UnsupportedAuthenticationError("Bitwarden authentication prompt unavailable") from error
    finally:
        _active_cli = None
        if not child.closed:
            child.close(force=True)


async def open_browser_url(url):
    """Request URL navigation over the existing desktop portal, not process argv."""
    bus = await MessageBus(bus_type=BusType.SESSION).connect()
    try:
        reply = await asyncio.wait_for(
            bus.call(
                Message(
                    destination="org.freedesktop.portal.Desktop",
                    path="/org/freedesktop/portal/desktop",
                    interface="org.freedesktop.portal.OpenURI",
                    member="OpenURI",
                    signature="ssa{sv}",
                    body=["", url, {}],
                )
            ),
            timeout=10,
        )
        return reply.message_type != MessageType.ERROR
    finally:
        bus.disconnect()


async def secret_service_ready():
    """Use only the already-unlocked default Secret Service collection."""
    bus = await MessageBus(bus_type=BusType.SESSION).connect()
    try:

        async def request(path, interface, member, signature, body):
            reply = await asyncio.wait_for(
                bus.call(
                    Message(
                        destination="org.freedesktop.secrets",
                        path=path,
                        interface=interface,
                        member=member,
                        signature=signature,
                        body=body,
                    )
                ),
                timeout=3,
            )
            if reply.message_type == MessageType.ERROR:
                return None
            return reply.body[0] if reply.body else None

        collection = await request("/org/freedesktop/secrets", "org.freedesktop.Secret.Service", "ReadAlias", "s", ["default"])
        if not isinstance(collection, str) or not collection.startswith("/org/freedesktop/secrets/collection/"):
            return False
        locked = await request(collection, "org.freedesktop.DBus.Properties", "Get", "ss", ["org.freedesktop.Secret.Collection", "Locked"])
        return locked is not None and locked.value is False
    finally:
        bus.disconnect()


def secret_storage(action, session=None):
    """Store the session in Secret Service without requesting a wallet unlock."""
    try:
        if not asyncio.run(secret_service_ready()):
            return None
        attributes = ["application", "desktop-shell", "credential", "bitwarden-cli-unlock"]
        if action == "read":
            command = ["secret-tool", "lookup", *attributes]
        elif action == "write" and isinstance(session, str) and re.fullmatch(r"[A-Za-z0-9+/=]{32,4096}", session):
            command = ["secret-tool", "store", "--collection=default", "--label=Desktop Shell Bitwarden", *attributes]
        elif action == "remove":
            command = ["secret-tool", "clear", *attributes]
        else:
            return None
        env = os.environ.copy()
        env.pop("BW_SESSION", None)
        result = subprocess.run(
            command,
            input=session.encode("ascii") if action == "write" else None,
            stdin=subprocess.DEVNULL if action != "write" else None,
            capture_output=True,
            timeout=5,
            env=env,
        )
        if result.returncode:
            return None
        if action == "read":
            if len(result.stdout) > 4097:
                return None
            value = result.stdout.decode("ascii").rstrip("\n")
            return value if re.fullmatch(r"[A-Za-z0-9+/=]{32,4096}", value) else None
        return True
    except (OSError, RuntimeError, TimeoutError, ValueError, UnicodeError, subprocess.TimeoutExpired):
        return None


class Worker:
    """Keep vault data in memory and restore unlocks from the existing system wallet."""

    def __init__(self):
        """Start with no session or cached vault metadata."""
        self.session = secret_storage("read")
        self.restore_pending = self.session is None
        self.timeout_seconds = self.load_timeout()
        self.last_activity = time.monotonic()
        self.items = []
        self.urls = {}
        self.search_terms = {}
        self.cache_lock = threading.Lock()
        self.refresh_generation = 0
        self.refresh_busy = False
        self.refresh_busy_generation = 0
        self.last_refresh = 0.0
        self.authenticating = False
        self.auth_generation = 0
        self.prompt_lock = threading.Lock()
        self.pending_prompt = None
        self.next_prompt = 0
        self.output_lock = threading.Lock()
        self.cli_lock = threading.Lock()
        self.credential_lock = threading.Lock()
        self.clipboard_lock = threading.Lock()
        self.generated = ""
        self.generator_epoch = 0
        self.generator_settings = self.load_generator_settings()
        self.last_status_checked = 0.0
        self.cached_status = "unavailable"
        self.keyring_saved = bool(self.session)

    @staticmethod
    def timeout_file():
        """Persist preferences only, never decrypted sessions."""
        return Path(environment()["BITWARDENCLI_APPDATA_DIR"]) / "vault-timeout.json"

    def load_timeout(self):
        """Load the user-selected idle timeout; zero disables automatic locking."""
        try:
            value = json.loads(self.timeout_file().read_text()).get("seconds")
            return value if type(value) is int and value in TIMEOUTS else 0
        except (OSError, ValueError, TypeError):
            return 0

    def set_timeout(self, seconds):
        """Store the selected idle timeout without any session token."""
        if type(seconds) is not int or seconds not in TIMEOUTS:
            return False
        target = self.timeout_file()
        temp = target.with_suffix(".writing")
        try:
            temp.write_text(json.dumps({"seconds": seconds}))
            temp.chmod(0o600)
            os.replace(temp, target)
        finally:
            temp.unlink(missing_ok=True)
        self.timeout_seconds = seconds
        self.last_activity = time.monotonic()
        return True

    @staticmethod
    def generator_file():
        """Keep generator preferences separate from ephemeral generated values."""
        return Path(environment()["BITWARDENCLI_APPDATA_DIR"]) / "generator-options.json"

    def load_generator_settings(self):
        """Restore only validated generator controls."""
        try:
            loaded = json.loads(self.generator_file().read_text())
            return generator_options(loaded) or GENERATOR_DEFAULTS.copy()
        except (OSError, ValueError, TypeError):
            return GENERATOR_DEFAULTS.copy()

    def store_generator_settings(self, settings):
        """Persist preferences atomically without writing a generated value."""
        target = self.generator_file()
        temporary = target.with_suffix(".writing")
        try:
            temporary.write_text(json.dumps(settings))
            temporary.chmod(0o600)
            os.replace(temporary, target)
            return True
        except OSError:
            return False
        finally:
            temporary.unlink(missing_ok=True)

    def clear_generated(self):
        """Erase the transient generated value and invalidate pending generations."""
        with self.clipboard_lock, self.cache_lock:
            self.generator_epoch += 1
            self.generated = ""

    def revoke(self):
        """Immediately revoke this worker's session before external cleanup."""
        with self.clipboard_lock, self.cache_lock:
            session = self.session
            self.session = None
            self.restore_pending = False
            self.keyring_saved = False
            self.generator_epoch += 1
            self.generated = ""
            self.refresh_generation += 1
            self.auth_generation += 1
            self.items = []
            self.urls = {}
            self.search_terms = {}
            self.last_refresh = 0.0
            self.cached_status = "locked"
            self.last_status_checked = time.monotonic()
        with self.prompt_lock:
            if self.pending_prompt and not self.pending_prompt["event"].is_set():
                self.pending_prompt["response"] = {"cancelled": True}
                self.pending_prompt["event"].set()
        self.send({"event": "vault_state", "state": "locked"})
        return session

    def lock(self):
        """Revoke locally before erasing the saved session and locking the CLI."""
        global _active_cli
        session = self.revoke()
        with self.credential_lock:
            forgotten = secret_storage("remove") is True
        if _active_cli is not None and _active_cli.isalive():
            _active_cli.close(force=True)
        try:
            with self.cli_lock:
                bw("lock", session=session)
            cli_locked = True
        except (OSError, RuntimeError, subprocess.TimeoutExpired):
            cli_locked = False
        if not (forgotten and cli_locked):
            self.cached_status = "unavailable"
        return forgotten and cli_locked

    def logout(self):
        """Revoke local access before signing out of the CLI account."""
        self.revoke()
        with self.credential_lock:
            secret_storage("remove")
        try:
            with self.cli_lock:
                bw("logout")
            self.last_status_checked = 0
            return self.status() == "unauthenticated"
        except (OSError, RuntimeError, subprocess.TimeoutExpired):
            self.cached_status = "unavailable"
            return False

    def touch(self):
        """Mark a successful user vault operation for idle-timeout purposes."""
        self.last_activity = time.monotonic()

    def send(self, message):
        """Reply with sanitized metadata and operation status only."""
        with self.output_lock:
            sys.stdout.write(json.dumps(message, separators=(",", ":")) + "\n")
            sys.stdout.flush()

    def ask(self, option, title, *choices):
        """Request one transient palette response without persisting its value."""
        kind = {"--menu": "choice", "--inputbox": "text", "--password": "secret"}.get(option)
        if kind is None or (kind == "choice" and (len(choices) % 2 or not choices)):
            raise ValueError("Invalid credential prompt")
        with self.prompt_lock:
            if self.pending_prompt is not None:
                raise RuntimeError("Prompt already active")
            self.next_prompt += 1
            pending = {"id": self.next_prompt, "event": threading.Event(), "response": None}
            self.pending_prompt = pending
        try:
            self.send(
                {
                    "event": "prompt",
                    "prompt": {
                        "id": pending["id"],
                        "kind": kind,
                        "title": title,
                        "choices": [{"value": choices[i], "label": choices[i + 1]} for i in range(0, len(choices), 2)]
                        if kind == "choice"
                        else [],
                    },
                }
            )
            if not pending["event"].wait(300):
                raise TimeoutError("Credential prompt timed out")
            response = pending["response"]
            if not response or response.get("cancelled") or not isinstance(response.get("value"), str):
                raise AuthenticationCancelledError
            answer = response["value"]
            if not answer:
                raise AuthenticationCancelledError
            if kind == "choice" and answer not in choices[::2]:
                raise ValueError("Invalid credential choice")
            return answer
        finally:
            with self.prompt_lock:
                if self.pending_prompt is pending:
                    self.pending_prompt = None
                pending["response"] = None

    def answer_prompt(self, request):
        """Accept only the currently active prompt ID."""
        with self.prompt_lock:
            pending = self.pending_prompt
            if pending is None or pending["event"].is_set() or request.get("prompt") != pending["id"]:
                return False
            value = request.get("value")
            if not request.get("cancelled") and (not isinstance(value, str) or len(value) > 4096):
                return False
            pending["response"] = {"cancelled": bool(request.get("cancelled")), "value": value}
            pending["event"].set()
            return True

    def status(self):
        """Detect external locks, ignoring observations from revoked sessions."""
        generation = self.refresh_generation
        session = self.session
        if self.restore_pending and not session and not self.authenticating:
            restored = secret_storage("read")
            with self.cache_lock:
                if generation != self.refresh_generation:
                    return self.cached_status
                if self.restore_pending and self.session is None and restored:
                    self.session = restored
                    self.restore_pending = False
                    self.keyring_saved = True
                    session = restored
        if session and self.timeout_seconds and time.monotonic() - self.last_activity >= self.timeout_seconds:
            self.lock()
            return self.cached_status
        try:
            with self.cli_lock:
                state = json.loads(bw("status", session=session)).get("status")
            if state == "unlocked" and not session:
                state = "locked"
            if state not in ("unlocked", "locked", "unauthenticated"):
                state = "unavailable"
        except (OSError, ValueError, RuntimeError, subprocess.TimeoutExpired):
            state = "unavailable"
        # External lock detection cannot overtake a pending sensitive write.
        with self.clipboard_lock if state in ("locked", "unauthenticated") else nullcontext(), self.cache_lock:
            if generation != self.refresh_generation or self.session != session:
                return self.cached_status
            self.last_status_checked = time.monotonic()
            self.cached_status = state
            if state in ("locked", "unauthenticated"):
                self.refresh_generation += 1
                if not self.authenticating:
                    self.auth_generation += 1
                self.session = None
                self.keyring_saved = False
                self.items = []
                self.urls = {}
                self.search_terms = {}
                self.last_refresh = 0.0
        if state in ("locked", "unauthenticated") and session:
            with self.credential_lock:
                secret_storage("remove")
        return state

    def current_state(self):
        """Recheck the CLI on demand, not on every search keystroke."""
        if time.monotonic() - self.last_status_checked >= 15:
            return self.status()
        return self.cached_status

    def refresh(self, generation):
        """Build a replacement index without monopolising request handling."""
        if not self.session or self.current_state() != "unlocked":
            return False
        session = self.session
        try:
            payload = json.loads(bw("list", "items", session=session))
            if not isinstance(payload, list):
                raise ValueError("Invalid vault response")
            try:
                folder_list = json.loads(bw("list", "folders", session=session))
                folders = {
                    folder["id"]: str(folder["name"])[:80]
                    for folder in folder_list
                    if isinstance(folder, dict) and isinstance(folder.get("id"), str) and isinstance(folder.get("name"), str)
                }
            except (OSError, ValueError, RuntimeError, subprocess.TimeoutExpired):
                folders = {}
            items = [entry for item in payload if (entry := metadata(item, folders)) is not None]
            search_terms = {}
            for item in payload:
                if not isinstance(item, dict) or not VALID_ID.fullmatch(str(item.get("id", ""))):
                    continue
                login = item.get("login") if isinstance(item.get("login"), dict) else {}
                names = [str(login.get("username") or ""), folders.get(item.get("folderId"), ""), ITEM_TYPES.get(item.get("type"), "")]
                identity = item.get("identity") if isinstance(item.get("identity"), dict) else {}
                card = item.get("card") if isinstance(item.get("card"), dict) else {}
                names.extend(str(identity.get(key) or "") for key in ("firstName", "lastName", "email", "company"))
                names.append(str(card.get("cardholderName") or ""))
                names.extend(str(field.get("name") or "") for field in item.get("fields") or [] if isinstance(field, dict))
                search_terms[str(item["id"])] = " ".join(names).lower()
            urls = {}
            for item in payload:
                if not isinstance(item, dict) or not VALID_ID.fullmatch(str(item.get("id", ""))):
                    continue
                login = item.get("login") if isinstance(item.get("login"), dict) else {}
                uris = login.get("uris") if isinstance(login.get("uris"), list) else []
                urls[str(item["id"])] = [
                    safe_uri(entry.get("uri"), include_path=True) if isinstance(entry, dict) else "" for entry in uris[:16]
                ]
                names = search_terms[str(item["id"])]
                names += " " + " ".join(urlsplit(uri).hostname or "" for uri in urls[str(item["id"])] if uri)
                search_terms[str(item["id"])] = names
            with self.cache_lock:
                if self.refresh_generation != generation or self.session != session or self.cached_status != "unlocked":
                    return False
                self.items = items
                self.urls = urls
                self.search_terms = search_terms
                self.last_refresh = time.monotonic()
            self.touch()
            return True
        except (OSError, ValueError, TypeError, KeyError, RuntimeError, subprocess.TimeoutExpired):
            return False

    def refresh_async(self, request):
        """Let searches and Lock proceed while the CLI rebuilds the index."""
        generation = self.refresh_generation
        if self.refresh_busy and self.refresh_busy_generation == generation:
            self.send({"id": request.get("id"), "ok": False, "error": "Refresh already running", "state": self.cached_status})
            return
        self.refresh_busy = True
        self.refresh_busy_generation = generation

        def run():
            try:
                if request["op"] == "sync":
                    try:
                        bw("sync", session=self.session, timeout=45)
                    except (OSError, RuntimeError, subprocess.TimeoutExpired):
                        self.send({"id": request.get("id"), "ok": False, "state": self.cached_status})
                        return
                ok = self.refresh(generation)
                # A stale response must never republish results after a lock.
                if generation == self.refresh_generation:
                    self.send(
                        {
                            "id": request.get("id"),
                            "ok": ok,
                            "state": self.cached_status,
                            "items": self.search(request.get("query", "")) if ok else [],
                        }
                    )
            except (OSError, ValueError, TypeError, KeyError, RuntimeError, subprocess.TimeoutExpired):
                if generation == self.refresh_generation:
                    self.send({"id": request.get("id"), "ok": False, "state": self.cached_status})
            finally:
                if self.refresh_busy_generation == generation:
                    self.refresh_busy = False

        threading.Thread(target=run, daemon=True).start()

    def search(self, query):
        """Search names, usernames, folder names and field labels in memory."""
        words = str(query or "").lower().split()[:8]
        favorites = words and words[0] in ("favorite", "favorites", "favourite", "favourites")
        if favorites:
            words = words[1:]
        with self.cache_lock:
            return sorted(
                (
                    item
                    for item in self.items
                    if (not favorites or item["favorite"])
                    and all(
                        word in (item["name"] + " " + item["genericName"] + " " + self.search_terms.get(item["id"], "")).lower()
                        for word in words
                    )
                ),
                key=lambda item: (not item["favorite"], item["name"].lower()),
            )[:100]

    @staticmethod
    def private_copy(value):
        """Write one secret with native clipboard history suppression and expiry."""
        data = value.encode("utf-8")
        if not 0 < len(data) <= 8 * 1024 * 1024:
            return False
        subprocess.run(
            ["desktop-shell-clipboard-private", "schedule", "text/plain;charset=utf-8"],
            input=data,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=8,
            check=True,
        )
        subprocess.run(
            ["wl-copy", "--type", "text/plain;charset=utf-8", "--sensitive"],
            input=data,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=8,
            check=True,
        )
        return True

    def copy(self, ident, field):
        """Retrieve only the selected value, without exporting it into QML."""
        generation = self.refresh_generation
        entry = next((item for item in self.items if item["id"] == ident), None)
        if (
            not entry
            or field not in (action["key"] for action in entry["fields"])
            or self.status() != "unlocked"
            or generation != self.refresh_generation
        ):
            return False
        session = self.session
        try:
            with self.cli_lock:
                if field in ("username", "password", "totp"):
                    secret = bw("get", field, ident, session=session).strip()
                else:
                    item = json.loads(bw("get", "item", ident, session=session))
                    if field == "notes":
                        secret = item.get("notes")
                    elif field.startswith("uri:"):
                        index = int(field.split(":", 1)[1])
                        uris = (item.get("login") or {}).get("uris") or []
                        secret = (
                            safe_uri(uris[index].get("uri"), include_path=True)
                            if index < len(uris) and isinstance(uris[index], dict)
                            else None
                        )
                    elif field.startswith("custom:"):
                        index = int(field.split(":", 1)[1])
                        selected = (item.get("fields") or [])[index]
                        label = next(action["name"] for action in entry["fields"] if action["key"] == field)
                        secret = None
                        if isinstance(selected, dict) and str(selected.get("name"))[:80] == label:
                            if selected.get("type") in (0, 1, 2):
                                secret = selected.get("value")
                            elif selected.get("type") == 3:
                                linked = {100: "username", 101: "password"}.get(selected.get("linkedId"))
                                secret = (item.get("login") or {}).get(linked) if linked else None
                    else:
                        group, name = field.split(".", 1)
                        secret = (item.get(group) or {}).get(name)
            if (
                not isinstance(secret, (str, int, float, bool))
                or self.status() != "unlocked"
                or self.session != session
                or self.refresh_generation != generation
            ):
                return False
            with self.clipboard_lock:
                if self.refresh_generation != generation or self.session != session or self.cached_status != "unlocked":
                    return False
                copied = self.private_copy(str(secret))
            if copied:
                self.touch()
            return copied
        except (
            IndexError,
            KeyError,
            OSError,
            ValueError,
            TypeError,
            RuntimeError,
            subprocess.CalledProcessError,
            subprocess.TimeoutExpired,
        ):
            return False

    def details(self, ident):
        """Return requested record fields for a transient detail view only."""
        generation = self.refresh_generation
        entry = next((item for item in self.items if item["id"] == ident), None)
        if not entry or self.status() != "unlocked" or generation != self.refresh_generation:
            return None
        session = self.session
        try:
            item = json.loads(bw("get", "item", ident, session=session))
            if self.session != session or self.refresh_generation != generation or self.cached_status != "unlocked":
                return None
            fields = []
            total = 0
            for field in entry["fields"]:
                key = field["key"]
                if key == "totp":
                    fields.append({"key": key, "name": field["name"], "value": "Copy current code", "concealed": False, "actionOnly": True})
                    continue
                if key.startswith("uri:"):
                    index = int(key.split(":", 1)[1])
                    uris = (item.get("login") or {}).get("uris") or []
                    if index < len(uris) and isinstance(uris[index], dict):
                        uri = safe_uri(uris[index].get("uri"), include_path=True)
                        if uri:
                            fields.append({"key": key, "name": field["name"], "value": uri, "concealed": False, "openable": True})
                    continue
                if key in ("username", "password"):
                    value = (item.get("login") or {}).get(key)
                elif key == "notes":
                    value = item.get("notes")
                elif key.startswith("custom:"):
                    index = int(key.split(":", 1)[1])
                    custom = (item.get("fields") or [])[index]
                    value = custom.get("value") if isinstance(custom, dict) else None
                    if isinstance(custom, dict) and custom.get("type") == 3:
                        linked = {100: "username", 101: "password"}.get(custom.get("linkedId"))
                        value = (item.get("login") or {}).get(linked) if linked else None
                else:
                    group, name = key.split(".", 1)
                    value = (item.get(group) or {}).get(name)
                if not isinstance(value, (str, int, float, bool)):
                    continue
                value = str(value)
                total += len(value)
                if total > 1024 * 1024:
                    return None
                concealed = (
                    key in ("password", "card.number", "card.code", "sshKey.privateKey")
                    or (
                        key.startswith("custom:")
                        and (
                            (item.get("fields") or [])[int(key.split(":", 1)[1])].get("type") == 1
                            or (item.get("fields") or [])[int(key.split(":", 1)[1])].get("linkedId") == 101
                        )
                    )
                    or key in ("identity.ssn", "identity.passportNumber", "identity.licenseNumber")
                )
                fields.append({"key": key, "name": field["name"], "value": value, "concealed": concealed})
            if self.refresh_generation != generation or self.session != session:
                return None
            self.touch()
            return {
                "id": ident,
                "name": entry["name"],
                "kind": entry["kind"],
                "folder": entry["folder"],
                "favorite": entry["favorite"],
                "fields": fields,
                "attachments": [
                    {"name": str(attachment.get("fileName") or "Attachment")[:200], "id": str(attachment["id"])}
                    for attachment in (item.get("attachments") or [])
                    if isinstance(attachment, dict) and isinstance(attachment.get("id"), str)
                ][:16],
            }
        except (IndexError, KeyError, OSError, ValueError, TypeError, RuntimeError, subprocess.TimeoutExpired):
            return None

    def generate(self, requested):
        """Use Bitwarden's generator without requiring an unlocked vault."""
        settings = generator_options(requested)
        if settings is None:
            return None
        with self.cache_lock:
            self.generator_epoch += 1
            epoch = self.generator_epoch
        self.store_generator_settings(settings)
        self.generator_settings = settings
        try:
            value = bw(*generator_args(settings)).strip()
            if not 0 < len(value.encode("utf-8")) <= 4096:
                return None
            with self.clipboard_lock, self.cache_lock:
                if epoch != self.generator_epoch:
                    return None
                self.generated = value
            self.touch()
            return value
        except (OSError, ValueError, RuntimeError, subprocess.TimeoutExpired):
            return None

    def copy_generated(self):
        """Copy the last generation without round-tripping plaintext through QML."""
        try:
            with self.clipboard_lock:
                if not self.generated:
                    return False
                return self.private_copy(self.generated)
        except (OSError, RuntimeError, subprocess.CalledProcessError, subprocess.TimeoutExpired):
            return False

    def open_url(self, ident, index=0):
        """Open a selected validated login URI without exporting it to QML."""
        if type(index) is not int or index < 0 or index >= 16 or self.status() != "unlocked":
            return False
        values = self.urls.get(ident) or []
        if index >= len(values) or not (url := values[index]):
            return False
        try:
            requested = asyncio.run(open_browser_url(url))
            if requested:
                self.touch()
            return requested
        except (OSError, RuntimeError, TimeoutError):
            return False

    def authenticate(self):
        """Start at most one native palette authentication sequence."""
        if self.authenticating:
            return False
        self.authenticating = True
        threading.Thread(target=self.authenticate_gui, args=(self.auth_generation,), daemon=True).start()
        return True

    def authenticate_gui(self, generation):
        """Send completion only for the authentication generation still active."""
        result = "failed"
        try:
            outcome, session = authenticate_account(self.status(), self.ask)
            with self.cache_lock:
                if generation != self.auth_generation:
                    raise AuthenticationCancelledError
                self.session = session
                self.restore_pending = False
            self.touch()
            state = self.status()
            if outcome == "unlocked" and state == "unlocked":
                with self.credential_lock:
                    if generation != self.auth_generation or self.session != session:
                        raise AuthenticationCancelledError
                    saved = bool(secret_storage("write", session))
                    if generation != self.auth_generation or self.session != session:
                        raise AuthenticationCancelledError
                    self.keyring_saved = saved
                    result = "success"
            elif outcome == "signed_in" and state == "locked":
                result = "signed_in"
            elif outcome == "server" and state == "unauthenticated":
                result = "server_updated"
            elif outcome == "signed_out" and state == "unauthenticated":
                result = "signed_out"
        except AuthenticationCancelledError:
            result = "cancelled"
        except UnsupportedAuthenticationError:
            result = "unsupported"
        except (TimeoutError, subprocess.TimeoutExpired):
            result = "timeout"
        except (OSError, ValueError, RuntimeError):
            result = "failed"
        finally:
            if generation != self.auth_generation:
                # The revoker owns removal. A stale login must not erase
                # a newer session after its credential write finishes.
                result = "cancelled"
                state = self.cached_status
            else:
                state = self.status()
            self.authenticating = False
            self.send(
                {
                    "event": "authentication",
                    "state": state,
                    "result": result,
                    "remembered": bool(self.keyring_saved) if result == "success" else False,
                }
            )

    def dispatch(self, request):
        """Execute a supported palette request and return its result."""
        op = request.get("op")
        reply = {"id": request.get("id")}
        if op == "prompt_reply":
            reply["ok"] = self.answer_prompt(request)
        elif op == "status":
            generation = self.refresh_generation

            def check():
                state = self.status()
                if generation == self.refresh_generation:
                    self.send({"id": request.get("id"), "state": state, "remembered": state == "unlocked" and self.keyring_saved})

            threading.Thread(target=check, daemon=True).start()
            return
        elif op == "search":
            # The 5-second status poll owns external lock detection; a keystroke
            # must never block the request loop behind a CLI status check.
            state = self.cached_status
            reply["items"] = self.search(request.get("query", "")) if state == "unlocked" and self.session else []
            reply["state"] = state
            reply["indexReady"] = self.last_refresh > 0
            reply["stale"] = state == "unlocked" and (not self.last_refresh or time.monotonic() - self.last_refresh >= 300)
        elif op == "generator_settings":
            reply["options"] = self.generator_settings
        elif op == "set_generator_settings":
            settings = generator_options(request.get("options"))
            reply["ok"] = settings is not None and self.store_generator_settings(settings)
            if reply["ok"]:
                self.generator_settings = settings
        elif op == "clear_generated":
            self.clear_generated()
            reply["ok"] = True
        elif op == "set_timeout":
            reply["ok"] = self.set_timeout(request.get("seconds"))
            reply["timeout"] = self.timeout_seconds
        elif op == "lock":
            reply["ok"] = self.lock()
            reply["state"] = self.cached_status
        elif op == "logout":
            reply["ok"] = self.logout()
            reply["state"] = self.cached_status
        elif op == "refresh" or op == "sync":
            self.refresh_async(request)
            return
        elif op in ("copy", "details", "generate", "copy_generated", "open"):
            generation = self.refresh_generation

            def run():
                result = {"id": request.get("id")}
                if op == "copy":
                    result["ok"] = self.copy(str(request.get("item", "")), request.get("field"))
                elif op == "details":
                    result["details"] = self.details(str(request.get("item", "")))
                    result["ok"] = result["details"] is not None
                elif op == "generate":
                    result["value"] = self.generate(request.get("options"))
                    result["ok"] = result["value"] is not None
                elif op == "copy_generated":
                    result["ok"] = self.copy_generated()
                else:
                    result["ok"] = self.open_url(str(request.get("item", "")), request.get("uriIndex", 0))
                if op in ("generate", "copy_generated") or generation == self.refresh_generation:
                    if op not in ("generate", "copy_generated"):
                        result["state"] = self.cached_status
                    self.send(result)

            threading.Thread(target=run, daemon=True).start()
            return
        elif op == "authenticate":
            reply["started"] = self.authenticate()
        else:
            reply["error"] = "Unsupported operation"
        self.send(reply)

    def serve(self):
        """Read requests for the shell-owned CLI worker until it exits."""
        state = self.status()
        self.send(
            {
                "event": "ready",
                "state": state,
                "timeout": self.timeout_seconds,
                "remembered": state == "unlocked" and self.keyring_saved,
            }
        )
        for line in sys.stdin:
            request_id = None
            try:
                if len(line.encode("utf-8")) > 8192:
                    # Oversized input cannot be fully parsed, but the protocol
                    # puts the request ID first so its error remains actionable.
                    prefix = re.match(r'\s*\{\s*"id"\s*:\s*([0-9]{1,10})\s*,', line[:80])
                    self.send({"id": int(prefix.group(1)) if prefix else None, "error": "Request too long"})
                    continue
                request = json.loads(line)
                if isinstance(request, dict):
                    request_id = request.get("id")
                    self.dispatch(request)
            except (OSError, ValueError, TypeError, RuntimeError, subprocess.TimeoutExpired):
                if request_id is not None:
                    self.send({"id": request_id, "error": "Bitwarden unavailable"})
                else:
                    self.send({"event": "error", "message": "Bitwarden unavailable"})


def main():
    """Start a shell-owned CLI worker without persisting unlocked secrets."""
    os.umask(0o077)
    signal.signal(signal.SIGTERM, stop_authentication)
    signal.signal(signal.SIGINT, stop_authentication)
    if sys.argv[1:] != ["serve"]:
        raise ValueError("Unsupported arguments")
    Worker().serve()


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, RuntimeError, subprocess.TimeoutExpired):
        print("Bitwarden backend unavailable", file=sys.stderr)
        sys.exit(1)
