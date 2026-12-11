"""Exercise process guards with isolated procfs entries and no real signals."""

import os
import signal
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

SOURCE = Path(__file__).resolve().parents[1] / "modules/desktop/hyprland/shell/scripts/resource-process.py"
namespace = {"__name__": "resource_process_test"}
exec(compile(SOURCE.read_text(), str(SOURCE), "exec"), namespace)


class ProcessSafetyTests(unittest.TestCase):
    """Protect essential desktop services without preventing normal process actions."""

    def setUp(self):
        """Prepare an isolated procfs fixture for a user-owned process."""
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.proc = Path(self.temp.name)
        self.pid = 54321
        self.entry = self.proc / str(self.pid)
        self.entry.mkdir()
        namespace["PROC"] = self.proc

    def process(self, executable, unit="app.slice/application.scope"):
        """Expose an executable and systemd cgroup for a mock process."""
        (self.entry / "exe").unlink(missing_ok=True)
        (self.entry / "exe").symlink_to(executable)
        (self.entry / "cgroup").write_text(f"0::/user.slice/{unit}\n")
        (self.entry / "comm").write_text(Path(executable).name[:15] + "\n")

    def test_nix_wrappers_and_desktop_services_are_protected(self):
        """Both package wrappers and service membership identify protected processes."""
        cases = (
            ("/nix/store/aaa-hyprland/bin/.Hyprland-wrapped", "app.slice/other.scope"),
            ("/nix/store/bbb-quickshell/bin/.quickshell-wrapped", "app.slice/other.scope"),
            ("/nix/store/ccc-spectrum/bin/desktop-shell-spectrum", "app.slice/other.scope"),
            ("/usr/bin/another-name", "session.slice/wayland-wm@hyprland.desktop.service"),
            ("/usr/bin/another-name", "app.slice/desktop-shell.service"),
            ("/usr/bin/another-name", "app.slice/desktop-shell-spectrum.service"),
            ("/usr/bin/pipewire", "app.slice/other.scope"),
        )
        for executable, unit in cases:
            with self.subTest(executable=executable, unit=unit):
                self.process(executable, unit)
                self.assertTrue(namespace["protected_process"](self.pid))

    def test_guard_blocks_signal_before_it_is_sent(self):
        """Process actions refuse a protected binary before signalling."""
        self.process("/nix/store/aaa-hyprland/bin/.Hyprland-wrapped")
        with (
            patch.object(os, "pidfd_open", return_value=5),
            patch.object(os, "close"),
            patch.object(signal, "pidfd_send_signal") as send,
            patch.dict(namespace, {"identity": lambda _: {"start": 42}}),
        ):
            with self.assertRaisesRegex(ValueError, "critical desktop service"):
                namespace["act"]("terminate", self.pid, 42)
            send.assert_not_called()

    def test_unrelated_user_process_remains_manageable(self):
        """Unrelated user processes still support identity-checked signals."""
        self.process("/nix/store/abc-example/bin/example", "app.slice/app-example.scope")
        self.assertFalse(namespace["protected_process"](self.pid))
        with (
            patch.object(os, "pidfd_open", return_value=5),
            patch.object(os, "close"),
            patch.object(signal, "pidfd_send_signal") as send,
            patch.dict(namespace, {"identity": lambda _: {"start": 42}}),
        ):
            self.assertEqual(namespace["act"]("terminate", self.pid, 42)["signal"], "terminate")
            send.assert_called_once_with(5, signal.SIGTERM)


if __name__ == "__main__":
    unittest.main()
