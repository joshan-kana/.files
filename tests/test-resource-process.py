"""Native process control tests with disposable, user-owned processes."""

import importlib.util
import os
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

SOURCE = Path(__file__).resolve().parents[1] / "modules/desktop/hyprland/shell/scripts/resource-process.py"


def module():
    """Load the production process controller in isolation."""
    spec = importlib.util.spec_from_file_location("resource_process_under_test", SOURCE)
    loaded = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(loaded)
    return loaded


class ProcessControlTests(unittest.TestCase):
    """Only live process identities may receive user-authorised actions."""

    def setUp(self):
        """Load the process control module for each test."""
        self.processes = module()

    @unittest.skipUnless(sys.platform == "linux", "Linux process inventory required")
    def test_inventory_is_bounded_and_includes_real_identity(self):
        """Verify bounded process inventory and identity information."""
        entries = self.processes.list_processes("cpu")
        self.assertLessEqual(len(entries), self.processes.MAX_ROWS)
        self.assertTrue(all(isinstance(row["start"], int) and row["start"] > 0 for row in entries))
        self.assertTrue(all("vramBytes" in row and "owned" in row for row in entries))
        with self.assertRaises(ValueError):
            self.processes.list_processes("unknown")

    def test_gpu_vram_deduplicates_per_drm_client(self):
        """Count each DRM client once across multiple file descriptors."""
        with tempfile.TemporaryDirectory() as t:
            root = Path(t)
            folder = root / "314" / "fdinfo"
            folder.mkdir(parents=True)
            (folder / "1").write_text("drm-client-id:\t7\ndrm-driver:\tamdgpu\ndrm-memory-vram:\t64 KiB\n")
            (folder / "2").write_text("drm-client-id:\t7\ndrm-driver:\tamdgpu\ndrm-memory-vram:\t64 KiB\n")
            (folder / "3").write_text("drm-client-id:\t8\ndrm-driver:\tamdgpu\ndrm-memory-vram:\t12 KiB\n")
            with mock.patch.object(self.processes, "PROC", root):
                self.assertEqual(self.processes.vram_bytes(314), 76 * 1024)
                self.assertIsNone(self.processes.vram_bytes(315))

    def test_storage_health_reports_only_authoritative_smart_status(self):
        """Unreported SMART is unavailable rather than healthy; drive identifiers stay private."""

        def value(item):
            return SimpleNamespace(value=item)

        rows = self.processes.storage_rows(
            {
                "/drives/one": {
                    "org.freedesktop.UDisks2.Drive": {
                        "Model": value("Example SSD"),
                        "Optical": value(False),
                        "Serial": value("private-serial"),
                    },
                    "org.freedesktop.UDisks2.Drive.Ata": {
                        "SmartEnabled": value(True),
                        "SmartUpdated": value(100),
                        "SmartFailing": value(False),
                        "SmartNumAttributesFailing": value(0),
                        "SmartTemperature": value(304.15),
                    },
                },
                "/drives/two": {
                    "org.freedesktop.UDisks2.Drive": {"Model": value("Virtual disk"), "Optical": value(False)},
                    "org.freedesktop.UDisks2.Drive.Ata": {"SmartEnabled": value(False)},
                },
                "/drives/optical": {
                    "org.freedesktop.UDisks2.Drive": {
                        "Model": value("DVD"),
                        "Optical": value(False),
                        "MediaCompatibility": value(["optical_dvd"]),
                    }
                },
            }
        )
        self.assertEqual(len(rows), 2)
        self.assertTrue(rows[0]["supported"])
        self.assertFalse(rows[0]["failing"])
        self.assertEqual(rows[0]["temperatureC"], 31.0)
        self.assertFalse(rows[1]["supported"])
        self.assertNotIn("Serial", str(rows))

    @unittest.skipUnless(os.name == "posix" and hasattr(os, "pidfd_open") and hasattr(signal, "pidfd_send_signal"), "Linux pidfds required")
    def test_pause_resume_priority_and_terminate_disposable_child(self):
        """Exercise supported actions on an isolated disposable child."""
        child = subprocess.Popen(["sleep", "30"])
        try:
            pid = child.pid
            start = self.processes.identity(pid)["start"]
            self.assertGreater(start, 0)
            self.assertEqual(self.processes.act("priority", pid, start, 10)["nice"], 10)
            with self.assertRaises(ValueError):
                self.processes.act("terminate", pid, start + 1)
            self.assertIsNone(child.poll())
            self.processes.act("pause", pid, start)
            for _ in range(30):
                if self.processes.identity(pid)["state"] == "T":
                    break
                time.sleep(0.01)
            self.assertEqual(self.processes.identity(pid)["state"], "T")
            self.processes.act("resume", pid, start)
            self.processes.act("terminate", pid, start)
            child.wait(timeout=3)
            self.assertEqual(child.returncode, -signal.SIGTERM)
        finally:
            if child.poll() is None:
                child.kill()
                child.wait(timeout=3)

    def test_user_and_pid_identity_guards(self):
        """Reject dangerous or malformed identities and process IDs."""
        with self.assertRaises(ValueError):
            self.processes.act("terminate", os.getpid(), 1)
        with self.assertRaises(ValueError):
            self.processes.act("priority", os.getpid(), 1, 20)
        self.assertEqual(self.processes.main(["action", "terminate", "-1", "7"]), 2)
        with self.assertRaises(ValueError):
            self.processes.identity(-1)


if __name__ == "__main__":
    unittest.main()
