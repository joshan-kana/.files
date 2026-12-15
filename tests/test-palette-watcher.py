"""Exercise the actual Linux event-driven palette watcher and searchable index."""

import json
import os
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

SOURCE = Path(__file__).resolve().parents[1] / "modules/desktop/hyprland/shell/scripts/palette-search.py"


class PaletteWatcherContracts(unittest.TestCase):
    """Use the live native observer, not invented filesystem events."""

    def test_files_bookmarks_and_private_paths_update_without_restart(self):
        """Files, browser profiles and privacy exclusions react to changes."""
        with tempfile.TemporaryDirectory() as directory:
            home = Path(directory) / "home"
            files = home / "selected"
            files.mkdir(parents=True)
            config_home = home / ".config"
            cache_home = home / ".cache"
            data_home = home / ".local/share"
            runtime_home = Path(directory) / "runtime"
            runtime_home.mkdir(mode=0o700)
            data_home.mkdir(parents=True)
            runtime = config_home / "desktop-shell/runtime.json"
            runtime.parent.mkdir(parents=True)
            missing = home / "missing-parent" / "nested" / "selected"
            runtime.write_text(json.dumps({"palette": {"fileRoots": [str(files), str(missing)]}}))
            existing_app = config_home / "preinstalled-app"
            existing_app.mkdir()
            env = {
                **os.environ,
                "HOME": str(home),
                "XDG_CONFIG_HOME": str(config_home),
                "XDG_CACHE_HOME": str(cache_home),
                "XDG_DATA_HOME": str(data_home),
                "XDG_RUNTIME_DIR": str(runtime_home),
                "DESKTOP_SHELL_RUNTIME": str(runtime),
            }

            watcher = subprocess.Popen(
                [sys.executable, str(SOURCE), "watch"],
                env=env,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.PIPE,
                text=True,
            )

            def search(term):
                result = subprocess.run(
                    [sys.executable, str(SOURCE), "search", term],
                    env=env,
                    capture_output=True,
                    text=True,
                    timeout=3,
                )
                self.assertEqual(result.returncode, 0, result.stderr)
                return json.loads(result.stdout)

            def until(condition):
                deadline = time.monotonic() + 8
                while time.monotonic() < deadline:
                    self.assertIsNone(watcher.poll(), "palette watcher exited before event delivery")
                    if condition():
                        return
                    time.sleep(0.1)
                self.fail("watcher did not apply filesystem change within the event deadline")

            try:
                until(lambda: (cache_home / "desktop-shell/search.sqlite3").is_file())

                missing.mkdir(parents=True)
                late = missing / "late-root-marker.txt"
                late.write_text("late root")
                until(lambda: [item["path"] for item in search("late-root-marker")] == [str(late)])

                first = files / "first"
                first.mkdir()
                entry = first / "watcher-visible-unique.txt"
                entry.write_text("first")
                until(lambda: [item["path"] for item in search("watcher-visible-unique")] == [str(entry)])

                renamed = files / "second"
                first.rename(renamed)
                updated = renamed / entry.name
                until(lambda: [item["path"] for item in search("watcher-visible-unique")] == [str(updated)])

                updated.unlink()
                renamed.rmdir()
                until(lambda: search("watcher-visible-unique") == [])

                browser = config_home / "example-browser" / "Default"
                browser.mkdir(parents=True)
                bookmarks = browser / "Bookmarks"
                bookmarks.write_text(
                    json.dumps(
                        {
                            "roots": {
                                "bookmark_bar": {
                                    "children": [{"type": "url", "name": "Watcher bookmark unique", "url": "https://example.org/"}]
                                }
                            }
                        }
                    )
                )
                until(lambda: len(search("Watcher bookmark unique")) == 1)
                bookmarks.write_text("null")
                until(lambda: search("Watcher bookmark unique") == [])
                bookmarks.write_text(json.dumps({"roots": {"bookmark_bar": {"children": 1}}}))
                after_invalid = files / "after-invalid-bookmarks.txt"
                after_invalid.write_text("visible")
                until(lambda: [item["path"] for item in search("after-invalid-bookmarks")] == [str(after_invalid)])

                # A profile can appear inside an application directory that
                # existed before the watcher started. No directory creation
                # event will arrive at the shallow parent in that case.
                existing_profile = existing_app / "Default"
                existing_profile.mkdir()
                (existing_profile / "Bookmarks").write_text(
                    json.dumps(
                        {
                            "roots": {
                                "bookmark_bar": {
                                    "children": [{"type": "url", "name": "Preinstalled profile unique", "url": "https://example.net/"}]
                                }
                            }
                        }
                    )
                )
                until(lambda: len(search("Preinstalled profile unique")) == 1)

                private = files / ".private"
                private.mkdir()
                (private / "watcher-secret-unique").write_text("private")
                additional = home / "additional"
                additional.mkdir()
                marker = additional / "rebuild-visible-marker.txt"
                marker.write_text("public")
                runtime.write_text(json.dumps({"palette": {"fileRoots": [str(files), str(additional)]}}))
                # The new root is only searchable after the watcher rebuilds
                # its index from the changed configuration.
                until(lambda: [item["path"] for item in search("rebuild-visible-marker")] == [str(marker)])
                self.assertEqual(search("watcher-secret-unique"), [])
            finally:
                watcher.terminate()
                try:
                    _output, errors = watcher.communicate(timeout=5)
                except subprocess.TimeoutExpired:
                    watcher.kill()
                    _output, errors = watcher.communicate(timeout=5)
                self.assertEqual(watcher.returncode, 0, errors[-1500:])


if __name__ == "__main__":
    unittest.main()
