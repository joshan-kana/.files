#!/usr/bin/env python3
"""Local filename and bookmark index for the native desktop palette."""

import contextlib
import json
import mimetypes
import os
import re
import signal
import sqlite3
import subprocess
import sys
import threading
import time
import unicodedata
from datetime import datetime
from pathlib import Path
from urllib.parse import urlsplit

BASE = Path(os.environ.get("XDG_CACHE_HOME", str(Path.home() / ".cache"))) / "desktop-shell"
DB = BASE / "search.sqlite3"
UNICODE_DB = BASE / "unicode.sqlite3"
UNICODE_LOCK = threading.Lock()
MAX_ITEMS = 80000
EXCLUDED = {
    ".git",
    ".hg",
    ".svn",
    ".direnv",
    ".cache",
    ".local",
    ".config",
    ".ssh",
    ".gnupg",
    ".secrets",
    ".venv",
    "node_modules",
    "target",
    "result",
    "__pycache__",
    ".next",
    "dist",
    "build",
}


def declared_roots():
    """Resolve user-selected roots from the generated Nix runtime config."""
    home = Path.home()
    config = Path(
        os.environ.get(
            "DESKTOP_SHELL_RUNTIME", str(Path(os.environ.get("XDG_CONFIG_HOME", str(home / ".config"))) / "desktop-shell/runtime.json")
        )
    )
    try:
        roots = json.loads(config.read_text())["palette"]["fileRoots"]
        if not isinstance(roots, list):
            return []
        defaults = [
            Path(os.path.expanduser(root)) if root.startswith(("/", "~")) else home / root
            for root in roots
            if isinstance(root, str) and root
        ]
    except (OSError, ValueError, KeyError, TypeError):
        return []
    return defaults


def root_candidates():
    """Resolve configured roots, including ones that do not yet exist."""
    home = Path.home().resolve()
    store = Path("/nix/store")
    result = []
    for candidate in declared_roots():
        if not candidate.is_absolute() or ".." in candidate.parts or candidate.is_symlink():
            continue
        try:
            root = candidate.resolve(strict=False)
        except (OSError, RuntimeError):
            continue
        if any(part.startswith(".") for part in root.parts) or root in (home, store) or root in store.parents or store in root.parents:
            continue
        result.append(root)
    return list(dict.fromkeys(result))


def search_roots():
    """Return existing canonical roots without private directories or traversal."""
    return [root for root in root_candidates() if root.is_dir()]


def files():
    """Yield indexable paths until the configured item limit is reached."""
    count = 0
    for root in search_roots():
        for directory, folders, names in os.walk(root, followlinks=False):
            folders[:] = sorted(
                n for n in folders if not n.startswith(".") and n not in EXCLUDED and not (Path(directory) / n).is_symlink()
            )
            for name in folders + sorted(names):
                if name.startswith(".") or name in EXCLUDED:
                    continue
                path = Path(directory) / name
                if path.is_symlink():
                    continue
                yield (str(path), name, 1 if name in folders else 0, "")
                count += 1
                if count >= MAX_ITEMS:
                    return


def browser_profile_roots():
    """Find Chromium/Gecko profile stores by layout, never by browser brand."""
    home = Path.home()
    config_home = Path(os.environ.get("XDG_CONFIG_HOME", str(home / ".config")))
    data_home = Path(os.environ.get("XDG_DATA_HOME", str(home / ".local/share")))
    bases = [config_home, data_home, home, home / ".var/app"]
    flatpak_apps = home / ".var/app"
    if flatpak_apps.is_dir() and not flatpak_apps.is_symlink():
        for app in sorted(flatpak_apps.iterdir())[:128]:
            if app.is_dir() and not app.is_symlink():
                bases.extend((app / "config", app / "data"))

    seen = set()

    def matching(root):
        if root in seen or root.name in EXCLUDED or not root.is_dir() or root.is_symlink():
            return False
        seen.add(root)
        try:
            return (
                (root / "profiles.ini").is_file()
                or (root / "Default/Bookmarks").is_file()
                or any(root.glob("Profile */Bookmarks"))
                or any(root.glob("*.default*/places.sqlite"))
            )
        except OSError:
            # Another application's private profile is not searchable.
            return False

    for base in bases:
        if not base.is_dir() or base.is_symlink():
            continue
        if matching(base):
            yield base
        try:
            children = sorted(base.iterdir())[:512]
        except OSError:
            continue
        for root in children:
            if not root.is_dir() or root.is_symlink():
                continue
            if matching(root):
                yield root
            # Recognize nested standard profile layouts, without recursively
            # scanning arbitrary home data.
            try:
                nested = sorted(root.iterdir())[:128]
            except OSError:
                continue
            for folder in nested:
                if matching(folder):
                    yield folder


def browser_watch_containers():
    """Watch the shared profile locations without subscribing to every app."""
    home = Path.home()
    config = Path(os.environ.get("XDG_CONFIG_HOME", str(home / ".config")))
    data = Path(os.environ.get("XDG_DATA_HOME", str(home / ".local/share")))
    # Watch XDG/Flatpak roots recursively to discover profiles inside apps
    # installed before startup. Only the home root remains shallow.
    for root in (home, config, data, home / ".var/app"):
        if root.is_dir() and not root.is_symlink():
            yield root


def bookmark_sources():
    """Return supported bookmark files and their discovered profile labels."""
    import configparser

    seen = set()
    for root in browser_profile_roots():
        label = root.name.strip(".") or "Browser"
        for source in sorted(root.glob("*/Bookmarks"))[:24]:
            if source.is_file() and not source.is_symlink() and source not in seen:
                seen.add(source)
                yield source, "chromium", label

        profiles = root / "profiles.ini"
        candidates = list(root.glob("*/places.sqlite"))[:24]
        if profiles.is_file() and not profiles.is_symlink():
            parser = configparser.ConfigParser(interpolation=None)
            try:
                parser.read(profiles, encoding="utf-8")
                for section in parser.sections():
                    if not section.startswith("Profile"):
                        continue
                    path = parser.get(section, "Path", fallback="")
                    if not path or ".." in Path(path).parts:
                        continue
                    directory = root / path if parser.getboolean(section, "IsRelative", fallback=True) else Path(path)
                    candidates.append(directory / "places.sqlite")
            except (configparser.Error, OSError, ValueError):
                pass
        for source in candidates:
            if source.is_file() and not source.is_symlink() and source not in seen:
                seen.add(source)
                yield source, "gecko", label


def bookmarks():
    """Index HTTP(S) bookmarks from discovered local browser profile formats."""
    for source, kind, label in bookmark_sources():
        if kind == "chromium":
            try:
                data = json.loads(source.read_text(encoding="utf-8"))
            except (OSError, ValueError, RecursionError):
                continue

            roots = data.get("roots") if isinstance(data, dict) else None
            pending = list(reversed(list(roots.values()))) if isinstance(roots, dict) else []
            while pending:
                node = pending.pop()
                if not isinstance(node, dict):
                    continue
                if node.get("type") == "url" and isinstance(node.get("url"), str):
                    url = node["url"]
                    if url.startswith(("http://", "https://")):
                        yield url, str(node.get("name", url))[:200], 2, label
                children = node.get("children")
                if isinstance(children, list):
                    pending.extend(reversed(children))
        else:
            try:
                # Read-only access to a live WAL database; never copy or mutate
                # the browser's profile. URI encoding handles special paths.
                db = sqlite3.connect(source.as_uri() + "?mode=ro", uri=True, timeout=0.5)
                try:
                    rows = db.execute(
                        "SELECT p.url, b.title FROM moz_bookmarks b JOIN moz_places p ON p.id=b.fk WHERE b.type=1 AND p.url LIKE 'http%' LIMIT 10000"
                    )
                    for url, title in rows:
                        if isinstance(url, str) and url.startswith(("http://", "https://")):
                            yield url, (title or url)[:200], 2, label
                finally:
                    db.close()
            except (OSError, sqlite3.Error):
                continue


def index():
    """Rebuild the searchable SQLite index atomically."""
    BASE.mkdir(mode=0o700, parents=True, exist_ok=True)
    # An interrupted build can leave a disposable SQLite journal behind.
    for stale in BASE.glob(".search-*.sqlite3*"):
        if re.fullmatch(r"\.search-[0-9]+\.sqlite3(?:-journal|-wal|-shm)?", stale.name) and stale.stat().st_mtime < time.time() - 3600:
            stale.unlink(missing_ok=True)
    temp = BASE / f".search-{os.getpid()}.sqlite3"
    try:
        with contextlib.closing(sqlite3.connect(temp)) as connection, connection:
            connection.execute(
                "CREATE TABLE items (path TEXT PRIMARY KEY, name TEXT NOT NULL, kind INTEGER NOT NULL, browser TEXT NOT NULL)"
            )
            connection.executemany("INSERT OR IGNORE INTO items VALUES (?,?,?,?)", files())
            connection.executemany("INSERT OR IGNORE INTO items VALUES (?,?,?,?)", bookmarks())
            connection.execute("CREATE INDEX search_names ON items(name COLLATE NOCASE)")
        os.chmod(temp, 0o600)
        os.replace(temp, DB)
    finally:
        temp.unlink(missing_ok=True)


def query(text):
    """Search local indexed items and return ranked palette results."""
    if not DB.is_file() or not text.strip() or len(text) > 150:
        return []
    phrase = text.strip().lower()
    # Escape wildcard characters. This is a substring match, not user SQL.
    escaped = phrase.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
    db = None
    try:
        db = sqlite3.connect(f"file:{DB}?mode=ro", uri=True, timeout=0.25)
        rows = db.execute(
            """SELECT path, name, kind, browser
               FROM items
               WHERE name LIKE ? ESCAPE '\\' OR path LIKE ? ESCAPE '\\'
               ORDER BY CASE
                 WHEN LOWER(name) = ? THEN 0
                 WHEN LOWER(name) LIKE ? ESCAPE '\\' THEN 1
                 WHEN LOWER(name) LIKE ? ESCAPE '\\' THEN 2
                 ELSE 3 END,
                 LENGTH(name), name COLLATE NOCASE
               LIMIT 32""",
            (f"%{escaped}%", f"%{escaped}%", phrase, f"{escaped}%", f"%{escaped}%"),
        ).fetchall()
    except (OSError, sqlite3.Error):
        return []
    finally:
        if db:
            db.close()

    def rank(item):
        name = item[1].lower()
        return (0 if name == phrase else 1 if name.startswith(phrase) else 2 if phrase in name else 3, len(name), item[1])

    return [
        {
            "kind": "bookmark" if kind == 2 else "file",
            "name": name,
            "path": path if kind != 2 else "",
            "url": path if kind == 2 else "",
            "browser": browser,
            "icon": "internet-web-browser" if kind == 2 else "folder" if kind == 1 else "text-x-generic",
            "genericName": (browser + " bookmark") if kind == 2 else path,
            "key": "",
            "keywords": [],
        }
        for path, name, kind, browser in sorted(rows, key=rank)[:32]
    ]


def unicode_result(char):
    """Return a copyable printable scalar, never a control or surrogate."""
    if len(char) != 1 or not char.isprintable():
        return None
    name = unicodedata.name(char, "")
    if not name:
        return None
    return {
        "kind": "symbol",
        "name": char + "  " + name.title(),
        "genericName": "Unicode U+" + format(ord(char), "04X"),
        "glyph": char,
        "result": char,
        "searchName": name.lower(),
        "searchKeys": "",
        "icon": "",
        "key": "COPY",
    }


def unicode_search(phrase):
    """Search official Unicode names through a bounded local FTS index."""
    if not isinstance(phrase, str) or len(phrase) > 100:
        return []
    query_text = phrase.strip()
    codepoint = re.fullmatch(r"(?:U\+|0x)([0-9a-f]{1,6})", query_text, re.IGNORECASE)
    if codepoint:
        number = int(codepoint[1], 16)
        return [entry] if number <= 0x10FFFF and (entry := unicode_result(chr(number))) else []
    terms = re.findall(r"[a-z0-9]+", query_text.lower())
    if not 2 <= len(query_text) <= 100 or not terms or len(terms) > 8:
        return []
    if not ensure_unicode_index():
        return []
    search_phrase = " ".join('"' + word + '"*' for word in terms)
    try:
        with contextlib.closing(sqlite3.connect(f"file:{UNICODE_DB}?mode=ro", uri=True, timeout=0.3)) as db:
            rows = db.execute(
                "SELECT codepoint FROM symbols WHERE symbols MATCH ? ORDER BY rank LIMIT 48",
                (search_phrase,),
            ).fetchall()
        return [entry for (codepoint,) in rows if (entry := unicode_result(chr(codepoint)))]
    except (OSError, sqlite3.Error):
        return []


def ensure_unicode_index():
    """Keep the generated Unicode index outside Git, keyed to Python's UCD."""
    with UNICODE_LOCK:
        if UNICODE_DB.is_file():
            try:
                with contextlib.closing(sqlite3.connect(f"file:{UNICODE_DB}?mode=ro", uri=True, timeout=0.3)) as db:
                    if db.execute("SELECT version FROM metadata").fetchone()[0] == unicodedata.unidata_version:
                        return True
            except (OSError, sqlite3.Error, IndexError, TypeError):
                pass
        BASE.mkdir(mode=0o700, parents=True, exist_ok=True)
        temp = BASE / f".unicode-{os.getpid()}-{threading.get_ident()}.sqlite3"
        try:
            with contextlib.closing(sqlite3.connect(temp)) as db, db:
                db.execute("CREATE TABLE metadata (version TEXT NOT NULL)")
                db.execute("INSERT INTO metadata VALUES (?)", (unicodedata.unidata_version,))
                db.execute("CREATE VIRTUAL TABLE symbols USING fts5(name, codepoint UNINDEXED)")
                db.executemany(
                    "INSERT INTO symbols (name, codepoint) VALUES (?, ?)",
                    (
                        (unicodedata.name(chr(index)), index)
                        for index in range(0x110000)
                        if chr(index).isprintable() and unicodedata.name(chr(index), "")
                    ),
                )
                db.commit()
            os.chmod(temp, 0o600)
            os.replace(temp, UNICODE_DB)
            return True
        except (OSError, sqlite3.Error):
            return False
        finally:
            temp.unlink(missing_ok=True)


def update_changed_files(paths, roots, directories=()):
    """Update changed file subtrees, preserving the global file-index limit."""
    if not DB.is_file():
        index()
        return

    selected = sorted(
        (path for path in paths if any(is_indexable(path, root) for root in roots)),
        key=lambda path: (len(path.parts), str(path)),
    )
    directories = set(directories)
    with contextlib.closing(sqlite3.connect(DB, timeout=2.0)) as connection, connection:
        initial_count = connection.execute("SELECT COUNT(*) FROM items WHERE kind != 2").fetchone()[0]
        for path in selected:
            connection.execute("DELETE FROM items WHERE path = ? AND kind != 2", (str(path),))
            if path in directories:
                prefix = str(path).replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_") + "/%"
                connection.execute("DELETE FROM items WHERE path LIKE ? ESCAPE '\\' AND kind != 2", (prefix,))

        remaining = max(0, MAX_ITEMS - connection.execute("SELECT COUNT(*) FROM items WHERE kind != 2").fetchone()[0])
        for path in selected:
            if remaining == 0:
                break
            if path in directories and path.is_dir() and not path.is_symlink():
                remaining -= connection.execute("INSERT OR IGNORE INTO items VALUES (?, ?, ?, ?)", (str(path), path.name, 1, "")).rowcount
                # A directory rename cannot leave old descendants searchable.
                # Revisit the affected subtree, not unrelated selected roots.
                for directory, folders, names in os.walk(path, followlinks=False):
                    folders[:] = sorted(
                        name
                        for name in folders
                        if not name.startswith(".") and name not in EXCLUDED and not (Path(directory) / name).is_symlink()
                    )
                    for name in folders + sorted(names):
                        entry = Path(directory) / name
                        if name.startswith(".") or name in EXCLUDED or entry.is_symlink():
                            continue
                        inserted = connection.execute(
                            "INSERT OR IGNORE INTO items VALUES (?, ?, ?, ?)",
                            (str(entry), name, int(name in folders), ""),
                        ).rowcount
                        remaining -= inserted
                        if remaining == 0:
                            break
                    if remaining == 0:
                        break
            elif path.is_file() and not path.is_symlink():
                remaining -= connection.execute("INSERT OR IGNORE INTO items VALUES (?, ?, ?, ?)", (str(path), path.name, 0, "")).rowcount

        # Once saturated, update ordering must be identical to a clean scan.
        # This also backfills entries after deletes in a previously full index.
        if initial_count >= MAX_ITEMS or remaining == 0:
            connection.execute("DELETE FROM items WHERE kind != 2")
            connection.executemany("INSERT OR IGNORE INTO items VALUES (?, ?, ?, ?)", files())


def update_bookmarks():
    """Refresh browser bookmarks without walking any indexed directories."""
    if not DB.is_file():
        index()
        return
    with contextlib.closing(sqlite3.connect(DB, timeout=2.0)) as connection, connection:
        connection.execute("DELETE FROM items WHERE kind = 2")
        connection.executemany("INSERT OR IGNORE INTO items VALUES (?, ?, ?, ?)", bookmarks())


def installed_desktop_entry(desktop_id):
    """Resolve a safe desktop entry name against installed applications."""
    if not isinstance(desktop_id, str) or not desktop_id or len(desktop_id) > 240:
        return None
    if "/" in desktop_id or "\\" in desktop_id or desktop_id.startswith("."):
        return None
    data_home = Path(os.environ.get("XDG_DATA_HOME", str(Path.home() / ".local/share")))
    entries = [data_home / "applications"]
    entries += [
        Path(root) / "applications"
        for root in os.environ.get(
            "XDG_DATA_DIRS",
            "/run/current-system/sw/share:/etc/profiles/per-user/" + os.environ.get("USER", "") + "/share",
        ).split(":")
        if root
    ]
    name = desktop_id if desktop_id.endswith(".desktop") else desktop_id + ".desktop"
    for directory in entries:
        entry = directory / name
        if entry.is_file():
            return entry
    return None


def launch_with_application(desktop_id, filename):
    """Open a previously indexed file with an installed desktop entry."""
    entry = installed_desktop_entry(desktop_id)
    if entry is None or preview_indexed_file(filename) is None:
        return 2
    try:
        subprocess.Popen(
            ["gio", "launch", str(entry), filename],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
        return 0
    except OSError:
        return 1


def launch_url_with_application(desktop_id, url):
    """Open an HTTP(S) URL using a user-selected, installed desktop entry."""
    entry = installed_desktop_entry(desktop_id)
    if entry is None or not isinstance(url, str) or len(url) > 4096:
        return 2
    parsed = urlsplit(url)
    if parsed.scheme not in ("http", "https") or not parsed.hostname or any(ord(char) < 32 for char in url):
        return 2
    try:
        subprocess.Popen(
            ["gio", "launch", str(entry), url],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
        return 0
    except OSError:
        return 1


def preview_indexed_file(filename):
    """Only inspect currently indexed local paths, never arbitrary user input."""
    path = Path(filename)
    try:
        if not path.is_absolute() or path != path.resolve(strict=True):
            return None
        roots = [root for root in search_roots() if is_indexable(path, root)]
        if not roots:
            return None
        with contextlib.closing(sqlite3.connect(f"file:{DB}?mode=ro", uri=True, timeout=0.25)) as db:
            indexed = db.execute("SELECT kind FROM items WHERE path = ? LIMIT 1", (str(path),)).fetchone()
        if indexed is None or indexed[0] == 2:
            return None
        details = path.stat()
        if not (path.is_dir() or path.is_file()):
            return None
        mime = mimetypes.guess_type(path.name)[0] or "application/octet-stream"
        info = {
            "name": path.name,
            "path": str(path),
            "type": "Directory" if path.is_dir() else mime,
            "size": details.st_size if path.is_file() else None,
            "modified": datetime.fromtimestamp(details.st_mtime).astimezone().strftime("%Y-%m-%d %H:%M"),
            "excerpt": "",
        }
        if (
            path.is_file()
            and details.st_size <= 131072
            and (mime.startswith("text/") or path.suffix.lower() in {".md", ".json", ".yaml", ".yml", ".toml", ".nix"})
        ):
            with path.open("rb") as source:
                info["excerpt"] = source.read(768).decode("utf-8", errors="replace").replace("\r", "").replace("\n", " ↵ ").strip()[:480]
        return info
    except (OSError, sqlite3.Error, ValueError, RuntimeError):
        return None


def start_search_socket():
    """Serve index searches from the existing watcher without spawning Python per key."""
    import socket
    import socketserver
    import stat
    import threading
    import time
    from select import select

    runtime = Path(os.environ["XDG_RUNTIME_DIR"])
    endpoint = runtime / "desktop-shell-palette.sock"
    if endpoint.exists() or endpoint.is_symlink():
        info = endpoint.lstat()
        if not stat.S_ISSOCK(info.st_mode) or info.st_uid != os.getuid():
            raise RuntimeError("palette search socket path is not an owned socket")
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as probe:
            if probe.connect_ex(str(endpoint)) == 0:
                raise RuntimeError("palette search service already running")
        endpoint.unlink()

    class Server(socketserver.ThreadingUnixStreamServer):
        daemon_threads = True
        request_queue_size = 8

        def __init__(self, address, handler):
            self.clients = set()
            self.write_lock = threading.RLock()
            super().__init__(address, handler)

        @staticmethod
        def write(client, payload, timeout):
            """Bound socket writes without changing the reader's blocking mode."""
            pending = memoryview(payload)
            deadline = time.monotonic() + timeout
            while pending:
                try:
                    written = client.send(pending)
                except (BlockingIOError, InterruptedError):
                    remaining = deadline - time.monotonic()
                    if remaining <= 0:
                        return False
                    select([], [client], [], remaining)
                    continue
                except OSError:
                    return False
                if written <= 0:
                    return False
                pending = pending[written:]
            return True

        def notify(self):
            with self.write_lock:
                for client in list(self.clients):
                    # Updates are invalidation hints; a stalled reader can
                    # reconnect and obtain the complete latest index.
                    if not self.write(client, b'{"event":"updated"}\n', 0):
                        self.clients.discard(client)
                        with contextlib.suppress(OSError):
                            client.shutdown(socket.SHUT_RDWR)

    class Handler(socketserver.BaseRequestHandler):
        def setup(self):
            self.request.setblocking(False)
            with self.server.write_lock:
                self.server.clients.add(self.request)

        def handle(self):
            pending = bytearray()
            while True:
                try:
                    select([self.request], [], [])
                    data = self.request.recv(1025)
                except (OSError, ValueError):
                    return
                if not data:
                    return
                pending.extend(data)
                while b"\n" in pending:
                    line, _, rest = pending.partition(b"\n")
                    pending = bytearray(rest)
                    if len(line) + 1 > 1024:
                        return
                    try:
                        request = json.loads(line)
                        identifier = request["id"]
                        phrase = request.get("query")
                        inspection = request.get("inspect")
                        symbol_query = request.get("symbols")
                        if not isinstance(identifier, int) or not 0 <= identifier <= 2147483647:
                            return
                        if isinstance(phrase, str) and inspection is None:
                            payload = json.dumps({"id": identifier, "items": query(phrase)}, ensure_ascii=False)
                        elif isinstance(inspection, str) and len(inspection) <= 4096 and phrase is None and symbol_query is None:
                            payload = json.dumps({"id": identifier, "info": preview_indexed_file(inspection)}, ensure_ascii=False)
                        elif isinstance(symbol_query, str) and phrase is None and inspection is None:
                            payload = json.dumps({"id": identifier, "symbols": unicode_search(symbol_query)}, ensure_ascii=False)
                        else:
                            return
                    except (KeyError, TypeError, ValueError):
                        return
                    with self.server.write_lock:
                        if not self.server.write(self.request, (payload + "\n").encode(), 0.25):
                            return
                if len(pending) >= 1024:
                    return

        def finish(self):
            with self.server.write_lock:
                self.server.clients.discard(self.request)

    original_mask = os.umask(0o077)
    try:
        server = Server(str(endpoint), Handler)
        os.chmod(endpoint, 0o600)
    finally:
        os.umask(original_mask)
    thread = threading.Thread(target=server.serve_forever, kwargs={"poll_interval": 3600}, daemon=True)
    thread.start()
    return server, endpoint


def watch():
    """Rebuild on relevant Linux inotify changes, never on a recurring timer."""
    signal.signal(signal.SIGTERM, lambda _signal, _frame: sys.exit(0))

    home = Path.home()
    config = Path(
        os.environ.get(
            "DESKTOP_SHELL_RUNTIME", str(Path(os.environ.get("XDG_CONFIG_HOME", str(home / ".config"))) / "desktop-shell/runtime.json")
        )
    )
    search_server, search_endpoint = start_search_socket()
    try:
        watch_changes(search_server, home, config)
    finally:
        search_server.server_close()
        search_endpoint.unlink(missing_ok=True)


def watch_changes(search_server, home, config):
    """Apply filesystem and browser changes using event-driven watching."""
    from queue import Empty, Queue

    from watchdog.events import FileSystemEventHandler
    from watchdog.observers import Observer

    while True:
        candidates = root_candidates()
        roots = [root for root in candidates if root.is_dir()]
        notifications = Queue()
        observer = Observer()
        watch_paths = set()
        browser_layout = set(browser_watch_containers()) | set(browser_profile_roots())

        class Changes(FileSystemEventHandler):
            def on_any_event(self, event, roots=roots, candidates=candidates, notifications=notifications, browser_layout=browser_layout):
                # A child file event already describes ordinary directory
                # mutations. Rewalking its parent would defeat incremental indexing.
                if event.event_type in ("opened", "closed_no_write") or (
                    event.is_directory and event.event_type not in ("created", "deleted", "moved")
                ):
                    return
                source = Path(event.src_path)
                paths = (source, Path(event.dest_path)) if getattr(event, "dest_path", "") else (source,)
                for path in paths:
                    if path == config or any(is_indexable(path, root) for root in roots):
                        notifications.put(event)
                        return
                    # SQLite readers can close an unchanged WAL file and
                    # rewrite the shared-memory index. Neither means bookmarks
                    # changed; reacting to them would continually re-read all
                    # profiles and trigger the same events again.
                    if is_bookmark_change(path) and not (path.name == "places.sqlite-wal" and event.event_type == "closed"):
                        notifications.put(event)
                        return
                    if event.is_directory and (
                        is_watch_layout_change(path, candidates)
                        or (
                            event.event_type == "created"
                            and path.parent in browser_layout
                            and (path.parent != home or path.name.startswith("."))
                            and not path.is_symlink()
                        )
                    ):
                        notifications.put(event)
                        return

        handler = Changes()

        def add(path, recursive, observer=observer, handler=handler, watch_paths=watch_paths):
            if not path.is_dir() or path.is_symlink():
                return
            if any(
                existing_recursive and (path == existing or path.is_relative_to(existing)) for existing, existing_recursive in watch_paths
            ):
                return
            if (path, recursive) not in watch_paths:
                observer.schedule(handler, str(path), recursive=recursive)
                watch_paths.add((path, recursive))

        # Existing application directories can acquire a profile without
        # creating any new entry in their XDG parent. Recursively observe the
        # shared XDG trees; keep $HOME shallow so unrelated home data is not
        # subscribed. Reuse the ancestor watcher for nested profile stores.
        for base in browser_watch_containers():
            add(base, base != home)
        add(config.parent, False)
        for root in roots:
            add(root, True)
        # Watch the nearest existing parent of each declared root so that a
        # missing nested directory can become searchable later.
        for root in candidates:
            for parent in root.parents:
                if parent.is_dir() and not parent.is_symlink():
                    add(parent, False)
                    break
        for base in browser_profile_roots():
            if base != home:
                add(base, True)
        # Sources outside a discovered store still need direct parent watches.
        for source, _, _ in bookmark_sources():
            add(source.parent, False)

        observer.start()
        try:
            # Subscribe before rebuilding so changes during the initial scan
            # cannot fall into a blind window between indexing and watching.
            index()
            search_server.notify()
            while True:
                event = notifications.get()
                batch = [event]
                # Wait only after receiving an event to coalesce write bursts.
                deadline = time.monotonic() + 1.0
                while (remaining := deadline - time.monotonic()) > 0:
                    try:
                        batch.append(notifications.get(timeout=min(0.35, remaining)))
                    except Empty:
                        break
                changed = {Path(path) for event in batch for path in (event.src_path, getattr(event, "dest_path", "")) if path}
                if config in changed or any(
                    event.is_directory
                    and any(
                        is_watch_layout_change(path, candidates)
                        for path in (Path(event.src_path), Path(getattr(event, "dest_path", "") or event.src_path))
                    )
                    for event in batch
                ):
                    break
                # Subscribe to a newly created app container before its first
                # profile files arrive. The new watch covers later mutations
                # without adding per-app watches to pre-existing unrelated dirs.
                candidate_dirs = {
                    Path(event.src_path)
                    for event in batch
                    if event.is_directory
                    and event.event_type == "created"
                    and Path(event.src_path).parent in browser_layout
                    and (Path(event.src_path).parent != home or Path(event.src_path).name.startswith("."))
                    and not Path(event.src_path).is_symlink()
                }
                for directory in candidate_dirs:
                    add(directory, True)
                if candidate_dirs or any(is_bookmark_change(path) for path in changed):
                    update_bookmarks()
                directories = {
                    Path(path)
                    for event in batch
                    if event.is_directory and event.event_type in ("created", "deleted", "moved")
                    for path in (event.src_path, getattr(event, "dest_path", ""))
                    if path
                }
                update_changed_files(changed, roots, directories)
                search_server.notify()
        finally:
            observer.stop()
            observer.join()


def is_indexable(path, root):
    """Check that an indexed path stays inside a permitted search root."""
    try:
        relative = path.relative_to(root)
    except ValueError:
        return False
    return not any(part.startswith(".") or part in EXCLUDED for part in relative.parts)


def is_bookmark_change(path):
    """Recognize browser bookmark files that require reindexing."""
    return path.name in {"Bookmarks", "places.sqlite", "places.sqlite-wal", "profiles.ini"}


def is_watch_layout_change(path, candidates):
    """Resubscribe when a configured root or its missing ancestor appears."""
    return any(path == root or path in root.parents for root in candidates)


if __name__ == "__main__":
    if len(sys.argv) == 2 and sys.argv[1] == "index":
        index()
    elif len(sys.argv) == 2 and sys.argv[1] == "watch":
        watch()
    elif len(sys.argv) == 3 and sys.argv[1] == "search":
        print(json.dumps(query(sys.argv[2]), ensure_ascii=False))
    elif len(sys.argv) == 4 and sys.argv[1] == "launch":
        raise SystemExit(launch_with_application(sys.argv[2], sys.argv[3]))
    elif len(sys.argv) == 4 and sys.argv[1] == "launch-url":
        raise SystemExit(launch_url_with_application(sys.argv[2], sys.argv[3]))
    else:
        raise SystemExit("usage: palette-search {index|watch|search <query>|launch <desktop-id> <path>|launch-url <desktop-id> <url>}")
