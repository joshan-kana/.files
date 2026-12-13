"""Check the Linux process command boundary without sending real signals."""

import contextlib
import importlib.util
import io
import json
import os
import signal
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

SOURCE = Path(__file__).resolve().parents[1] / "modules/desktop/hyprland/shell/scripts/resource-process.py"
spec = importlib.util.spec_from_file_location("desktop_resource_process", SOURCE)
resources = importlib.util.module_from_spec(spec)
spec.loader.exec_module(resources)


class ProcessSafetyTests(unittest.TestCase):
    """Check process-list permissions and the identity-checked action command."""

    def setUp(self):
        """Create private Linux procfs fixtures and isolate their paths."""
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.proc = Path(temporary.name)
        proc_patch = patch.object(resources, "PROC", self.proc)
        proc_patch.start()
        self.addCleanup(proc_patch.stop)
        self.pid = 54321
        self.started = 1234567

    def process(self, executable, unit="app.slice/application.scope"):
        """Represent a running owned process with a stable start time."""
        directory = self.proc / str(self.pid)
        directory.mkdir(exist_ok=True)
        (directory / "exe").unlink(missing_ok=True)
        (directory / "exe").symlink_to(executable)
        (directory / "cgroup").write_text(f"0::/user.slice/{unit}\n")
        (directory / "comm").write_text(Path(executable).name[:15] + "\n")
        fields = ["S"] + ["0"] * 19
        fields[19] = str(self.started)
        (directory / "stat").write_text(f"{self.pid} (example) " + " ".join(fields) + "\n")

    def command(self, *arguments):
        """Invoke the production command dispatch and decode its JSON result."""
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            status = resources.main(list(arguments))
        self.assertEqual(status, 0)
        return json.loads(output.getvalue())

    def test_list_exposes_action_permissions_without_hiding_processes(self):
        """Compositor helpers stay visible but only ordinary apps are interruptible."""
        cases = (
            ("/nix/store/aaa-hyprland/bin/.Hyprland-wrapped", "app.slice/other.scope", False),
            ("/nix/store/bbb-quickshell/bin/.quickshell-wrapped", "app.slice/other.scope", False),
            ("/nix/store/ccc-spectrum/bin/desktop-shell-spectrum", "app.slice/other.scope", False),
            ("/nix/store/ddd-tool/bin/utility", "session.slice/wayland-wm@hyprland.desktop.service", False),
            ("/nix/store/eee-tool/bin/utility", "app.slice/desktop-shell.service", False),
            ("/nix/store/fff-tool/bin/utility", "app.slice/desktop-shell-spectrum.service", False),
            ("/usr/bin/pipewire", "app.slice/other.scope", False),
            ("/nix/store/ggg-example/bin/example", "app.slice/app-example.scope", True),
        )
        for binary, unit, interruptible in cases:
            with self.subTest(binary=binary, unit=unit):
                self.process(binary, unit)
                report = SimpleNamespace(stdout=f"PID %CPU %MEM COMMAND\n{self.pid} 2.0 1.0 example\n")
                with patch.object(resources.subprocess, "run", return_value=report):
                    rows = self.command("list", "cpu")
                self.assertEqual(len(rows), 1)
                self.assertEqual(rows[0]["pid"], self.pid)
                self.assertTrue(rows[0]["owned"])
                self.assertIs(rows[0]["interruptible"], interruptible)

    def test_foreign_process_is_visible_but_cannot_be_managed(self):
        """Do not authorize another user's process from either command path."""
        self.process("/usr/bin/example", "app.slice/app-example.scope")
        report = SimpleNamespace(stdout=f"PID %CPU %MEM COMMAND\n{self.pid} 2.0 1.0 example\n")
        with (
            patch.object(os, "getuid", return_value=os.getuid() + 1),
            patch.object(resources.subprocess, "run", return_value=report),
            patch.object(os, "pidfd_open", return_value=6),
            patch.object(os, "close"),
            patch.object(signal, "pidfd_send_signal") as send,
        ):
            rows = self.command("list", "cpu")
            self.assertEqual(len(rows), 1)
            self.assertFalse(rows[0]["owned"])
            self.assertFalse(rows[0]["interruptible"])
            with self.assertRaisesRegex(PermissionError, "Only processes owned"):
                resources.main(["action", "terminate", str(self.pid), str(self.started)])
            send.assert_not_called()

    def test_missing_executable_is_not_interruptible(self):
        """An unreadable executable cannot make an owned process actionable."""
        self.process("/usr/bin/example", "app.slice/app-example.scope")
        (self.proc / str(self.pid) / "exe").unlink()
        report = SimpleNamespace(stdout=f"PID %CPU %MEM COMMAND\n{self.pid} 2.0 1.0 example\n")
        with (
            patch.object(resources.subprocess, "run", return_value=report),
            patch.object(os, "pidfd_open", return_value=6),
            patch.object(os, "close"),
            patch.object(signal, "pidfd_send_signal") as send,
        ):
            rows = self.command("list", "cpu")
            self.assertEqual(len(rows), 1)
            self.assertTrue(rows[0]["owned"])
            self.assertFalse(rows[0]["interruptible"])
            with self.assertRaises(OSError):
                resources.main(["action", "terminate", str(self.pid), str(self.started)])
            send.assert_not_called()

    def test_all_signals_refuse_protected_services(self):
        """Wrapped compositor and auxiliary service processes cannot be interrupted."""
        for executable in (
            "/nix/store/aaa-hyprland/bin/.Hyprland-wrapped",
            "/nix/store/bbb-quickshell/bin/.quickshell-wrapped",
            "/nix/store/ccc-spectrum/bin/desktop-shell-spectrum",
        ):
            with self.subTest(binary=executable):
                self.process(executable)
                with (
                    patch.object(os, "pidfd_open", return_value=6),
                    patch.object(os, "close"),
                    patch.object(signal, "pidfd_send_signal") as send,
                ):
                    for action in ("pause", "resume", "terminate"):
                        with self.subTest(action=action), self.assertRaisesRegex(ValueError, "critical desktop service"):
                            resources.main(["action", action, str(self.pid), str(self.started)])
                    send.assert_not_called()

    def test_process_identity_prevents_stale_actions(self):
        """A reused PID never receives a signal, even for an ordinary application."""
        self.process("/nix/store/abc-example/bin/example")
        with (
            patch.object(os, "pidfd_open", return_value=6),
            patch.object(os, "close"),
            patch.object(signal, "pidfd_send_signal") as send,
        ):
            with self.assertRaisesRegex(ValueError, "identity changed"):
                resources.main(["action", "terminate", str(self.pid), str(self.started - 1)])
            send.assert_not_called()

    def test_ordinary_user_actions_and_protected_priority_still_work(self):
        """Normal signals and non-interrupting priority adjustments remain usable."""
        self.process("/nix/store/abc-example/bin/example")
        with (
            patch.object(os, "pidfd_open", return_value=6),
            patch.object(os, "close"),
            patch.object(signal, "pidfd_send_signal") as send,
        ):
            result = self.command("action", "terminate", str(self.pid), str(self.started))
            self.assertEqual(result["signal"], "terminate")
            send.assert_called_once_with(6, signal.SIGTERM)

        self.process("/nix/store/aaa-hyprland/bin/.Hyprland-wrapped")
        with (
            patch.object(os, "pidfd_open", return_value=6),
            patch.object(os, "close"),
            patch.object(os, "setpriority") as set_priority,
            patch.object(os, "getpriority", return_value=5),
        ):
            result = self.command("action", "priority", str(self.pid), str(self.started), "5")
            self.assertEqual(result["nice"], 5)
            set_priority.assert_called_once_with(os.PRIO_PROCESS, self.pid, 5)


if __name__ == "__main__":
    if sys.platform != "linux":
        raise SystemExit("Linux procfs and pidfd APIs are required")
    unittest.main()
