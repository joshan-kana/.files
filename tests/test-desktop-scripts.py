"""Executable regression tests for the desktop's isolated service adapters."""

import datetime as dt
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
SCRIPTS = ROOT / "modules/desktop/hyprland/shell/scripts"


class DesktopScriptTests(unittest.TestCase):
    """Exercise shell interfaces with private mock system services."""

    def setUp(self):
        """Allocate isolated services with example preferences, not live defaults."""
        self.scratch = tempfile.TemporaryDirectory(prefix="desktop-scripts-")
        self.addCleanup(self.scratch.cleanup)
        self.home = Path(self.scratch.name)
        self.bin = self.home / "bin"
        self.bin.mkdir()
        self.runtime = self.home / "runtime"
        self.runtime.mkdir()
        self.state = self.home / "state"
        self.state.mkdir()
        self.env = os.environ.copy()
        self.env.update(
            {
                "HOME": str(self.home),
                "XDG_RUNTIME_DIR": str(self.runtime),
                "XDG_STATE_HOME": str(self.state),
                "XDG_CONFIG_HOME": str(self.home / "config"),
                "PATH": str(self.bin) + os.pathsep + self.env.get("PATH", ""),
                "USER": "fixture",
                "DESKTOP_NIGHT_LIGHT_DEFAULTS": json.dumps(
                    {
                        "mode": "off",
                        "temperature": 4700,
                        "startMinute": 1155,
                        "endMinute": 413,
                        "days": 63,
                        "transitionMinutes": 17,
                        "latitude": None,
                        "longitude": None,
                    }
                ),
                "DESKTOP_WALLPAPER_POLICY_DEFAULTS": json.dumps(
                    {
                        "mode": "off",
                        "target": "all",
                        "intervalMinutes": 47,
                        "favoritesOnly": False,
                        "collection": "",
                        "dayStart": 435,
                        "nightStart": 1167,
                        "dayWallpaper": "",
                        "nightWallpaper": "",
                    }
                ),
                "DESKTOP_NIGHT_LIGHT_CONSTRAINTS": json.dumps(
                    {
                        "mode": {"values": ["off", "manual", "custom", "solar"]},
                        "temperature": {"min": 2500, "max": 6500, "step": 100, "shortcutStep": 500},
                        "startMinute": {"min": 0, "max": 1439},
                        "endMinute": {"min": 0, "max": 1439},
                        "days": {"min": 0, "max": 127},
                        "transitionMinutes": {"min": 0, "max": 60},
                    }
                ),
                "DESKTOP_WALLPAPER_POLICY_CONSTRAINTS": json.dumps(
                    {
                        "mode": {"values": ["off", "interval", "dayNight"]},
                        "intervalMinutes": {"min": 1, "max": 525600, "values": [5, 15, 30, 60, 120]},
                        "dayStart": {"min": 0, "max": 1439},
                        "nightStart": {"min": 0, "max": 1439},
                    }
                ),
                "DESKTOP_CAPTURE_DEFAULTS": json.dumps(
                    {
                        "videoFormat": "mkv",
                        "codec": "libx265",
                        "frameRate": 60,
                        "videoQuality": 28,
                        "audio": "none",
                        "imageFormat": "jpg",
                        "jpegQuality": 85,
                        "cursor": True,
                    }
                ),
                "DESKTOP_CAPTURE_CONSTRAINTS": json.dumps(
                    {
                        key: {"values": values}
                        for key, values in {
                            "videoFormat": ["mp4", "mkv"],
                            "codec": ["libx264", "libx265"],
                            "frameRate": [0, 30, 60, 120],
                            "videoQuality": [18, 23, 28],
                            "audio": ["none", "system", "microphone"],
                            "imageFormat": ["png", "jpg"],
                            "jpegQuality": [75, 85, 95],
                        }.items()
                    }
                ),
                "DESKTOP_SHELL_SCREENSHOT_DIR": "",
                "DESKTOP_SHELL_RECORDING_DIR": "",
            }
        )
        self.executable("desktop-shell-capture-locations", f'exec "{sys.executable}" "{SCRIPTS / "capture-locations.py"}" "$@"')

    def executable(self, name, text):
        """Write a mock command to the test-only binary search path."""
        script = self.bin / name
        script.write_text("#!/bin/sh\n" + text)
        script.chmod(0o755)
        return script

    def run_script(self, source, *arguments):
        """Execute a standalone script without touching the real user service."""
        if source.name in ("record-region.sh", "recording-toggle.sh", "frozen-capture.sh"):
            wrapper = self.home / source.name
            wrapper.write_text((SCRIPTS / "capture-encoding.sh").read_text() + source.read_text())
            source = wrapper
        return subprocess.run(
            ["bash", str(source), *arguments],
            env=self.env,
            text=True,
            capture_output=True,
            check=False,
            timeout=8,
        )

    def test_night_light_schedule_and_state_validation(self):
        """Night Light inherits defaults, honours overnight days and temporary overrides."""
        spec = importlib.util.spec_from_file_location("night_light", SCRIPTS / "night-light.py")
        night = importlib.util.module_from_spec(spec)
        with mock.patch.dict(os.environ, self.env):
            spec.loader.exec_module(night)
        config = dict(night.DEFAULTS, mode="custom", days=2, temperature=4300, transitionMinutes=15)
        monday = dt.datetime(2026, 11, 23, 19, 15, tzinfo=dt.UTC)
        self.assertEqual(night.effective(monday, config, {})[0], 6500)
        self.assertEqual(night.effective(monday + dt.timedelta(minutes=15), config, {})[0], 4300)
        tuesday = monday + dt.timedelta(hours=10)
        self.assertEqual(night.effective(tuesday, config, {})[0], 4300)
        self.assertEqual(night.effective(tuesday + dt.timedelta(hours=2), config, {})[0], 6500)
        self.assertEqual(night.effective(monday + dt.timedelta(days=1, minutes=30), config, {})[0], 6500)
        pause = {"override": "off", "until": tuesday.timestamp() + 60}
        self.assertEqual(night.effective(tuesday, config, pause)[0], 6500)
        self.assertEqual(night.effective(tuesday + dt.timedelta(seconds=61), config, pause)[0], 4300)
        self.assertFalse(night.solar_available(config))
        self.assertTrue(night.solar_available(dict(config, latitude=-31.95, longitude=115.86)))
        state = self.state / "night-light"
        state.write_text("off 4300\n")
        with mock.patch.object(night, "STATE", state):
            self.assertEqual(night.read_overrides(), {})
            state.write_text(json.dumps({"mode": "custom", "temperature": 9999, "days": 62}))
            self.assertEqual(night.read_overrides(), {"mode": "custom", "days": 62})

    def test_night_light_service_controls(self):
        """Check real adapter transitions through an isolated mock systemd/Hyprland."""
        self.executable(
            "systemctl",
            """
case "$*" in
  *"is-active desktop-shell-night-light.service") test -f "$XDG_RUNTIME_DIR/light-running";;
  *"start desktop-shell-night-light.service") touch "$XDG_RUNTIME_DIR/light-running";;
  *"stop desktop-shell-night-light.service") rm -f "$XDG_RUNTIME_DIR/light-running";;
  *) exit 0;;
esac
""",
        )
        self.executable("hyprctl", 'printf "%s\\n" "$*" > "$XDG_RUNTIME_DIR/light-command"; echo ok')

        def run(*args):
            result = subprocess.run(
                [sys.executable, str(SCRIPTS / "night-light.py"), *args],
                env=self.env,
                text=True,
                capture_output=True,
                check=True,
                timeout=8,
            )
            return result.stdout

        run("mode", "manual")
        self.assertTrue(json.loads(run("state"))["active"])
        run("set", "4100")
        self.assertEqual(json.loads(run("state"))["effectiveTemperature"], 4100)
        self.assertEqual((self.runtime / "light-command").read_text().strip(), "hyprsunset temperature 4100")
        constraints = json.loads(self.env["DESKTOP_NIGHT_LIGHT_CONSTRAINTS"])
        constraints["temperature"]["shortcutStep"] = 200
        self.env["DESKTOP_NIGHT_LIGHT_CONSTRAINTS"] = json.dumps(constraints)
        run("warmer")
        self.assertEqual(json.loads(run("state"))["temperature"], 3900)
        run("cooler")
        self.assertEqual(json.loads(run("state"))["temperature"], 4100)
        run("pause", "30")
        self.assertFalse(json.loads(run("state"))["active"])
        run("resume")
        self.assertTrue(json.loads(run("state"))["active"])
        run("pause", "47")
        self.assertFalse(json.loads(run("state"))["active"])
        run("toggle")
        self.assertTrue(json.loads(run("state"))["active"])
        defaults = json.loads(self.env["DESKTOP_NIGHT_LIGHT_DEFAULTS"])
        defaults["temperature"] = 3900
        self.env["DESKTOP_NIGHT_LIGHT_DEFAULTS"] = json.dumps(defaults)
        self.assertEqual(json.loads(run("state"))["temperature"], 4100)
        self.assertIn("mode", json.loads(run("state"))["overrideFields"])
        self.assertIn("temperature", json.loads(run("state"))["overrideFields"])
        run("reset-field", "mode")
        state = json.loads(run("state"))
        self.assertNotIn("mode", state["overrideFields"])
        self.assertIn("temperature", state["overrideFields"])
        self.assertEqual(state["temperature"], 4100)
        run("reset-field", "temperature")
        state = json.loads(run("state"))
        self.assertNotIn("temperature", state["overrideFields"])
        self.assertEqual(state["temperature"], 3900)
        run("reset")
        self.assertFalse(json.loads(run("state"))["active"])
        self.assertEqual(json.loads(run("state"))["temperature"], 3900)

    def test_wallpaper_rotation_respects_selection_and_native_fit(self):
        """Rotate through existing favourites, and respect a manual selection."""
        spec = importlib.util.spec_from_file_location("rotation", SCRIPTS / "wallpaper-policy.py")
        rotation = importlib.util.module_from_spec(spec)
        with mock.patch.dict(os.environ, self.env):
            spec.loader.exec_module(rotation)
        root = self.home / "wallpapers"
        state = {
            "overrides": {"mode": "interval", "intervalMinutes": 5, "favoritesOnly": True, "collection": "nature"},
            "favorites": ["nature/a.png", "nature/b.png", "other/c.png"],
        }
        self.assertEqual(rotation.phase_at(60, 1200, 360), "day")
        self.assertEqual(rotation.phase_at(500, 1200, 360), "night")
        self.assertEqual(
            rotation.candidates(rotation.resolved(state), state, ["nature/a.png", "nature/b.png", "other/c.png"]),
            ["nature/a.png", "nature/b.png"],
        )
        current = str(root / "nature/a.png")

        def library(*args):
            nonlocal current
            if args[0] == "current":
                return current
            if args[0] == "current-resize":
                return "crop"
            if args[0] == "list":
                return json.dumps([str(root / name) for name in ["nature/a.png", "nature/b.png"]])
            if args[0] == "set":
                self.assertEqual(args[2], "crop")
                current = args[3]
            return ""

        with (
            mock.patch.object(rotation, "ROOT", root),
            mock.patch.object(rotation, "PROGRESS", self.state / "rotation.json"),
            mock.patch.object(rotation, "command"),
            mock.patch.object(rotation, "library", side_effect=library),
            mock.patch.object(rotation.time, "time", return_value=1000),
        ):
            progress = rotation.apply(state, {}, force=True)
            self.assertEqual(current, str(root / "nature/b.png"))
            self.assertEqual(progress["nextDue"], 1300)
            current = str(root / "nature/a.png")
            self.assertEqual(rotation.apply(state, progress)["lastPath"], current)
            self.assertEqual(rotation.apply({}, progress), {})
        with mock.patch.dict(rotation.DEFAULTS, intervalMinutes=120):
            self.assertEqual(rotation.resolved(state)["intervalMinutes"], 5)
            self.assertEqual(rotation.resolved({})["intervalMinutes"], 120)
            state["overrides"]["intervalMinutes"] = 47
            self.assertEqual(rotation.resolved(state)["intervalMinutes"], 47)
            state["overrides"]["intervalMinutes"] = 525601
            self.assertEqual(rotation.resolved(state)["intervalMinutes"], 120)

    def test_region_text_recognition_copies_without_saving_capture(self):
        """Recognition reuses a frozen region, leaving errors retryable."""
        snapshot = self.runtime / "desktop-shell-capture-test.png"
        snapshot.write_bytes(b"private-image")
        marker = self.runtime / "copied-text"
        self.env["COPIED_TEXT_MARKER"] = str(marker)
        self.executable(
            "magick",
            """if [ "$1" = identify ]; then printf '140 100\n'; else printf 'sample pixels'; fi
""",
        )
        self.executable(
            "tesseract",
            """cat >/dev/null; printf 'Recognised words\n'
""",
        )
        self.executable("wl-copy", 'cat > "$COPIED_TEXT_MARKER"\n')
        self.executable("notify-send", "exit 0\n")
        result = self.run_script(SCRIPTS / "frozen-capture.sh", "ocr", str(snapshot), "5", "5", "20", "20", "png", "85")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(marker.read_text(), "Recognised words")
        self.assertFalse(snapshot.exists())
        self.assertFalse((self.home / "Pictures").exists())
        snapshot.write_bytes(b"private-image")
        self.executable("tesseract", "exit 1\n")
        failed = self.run_script(SCRIPTS / "frozen-capture.sh", "ocr", str(snapshot), "5", "5", "20", "20", "png", "85")
        self.assertNotEqual(failed.returncode, 0)
        self.assertTrue(snapshot.exists())

    def test_capture_qr_uses_existing_capture_directory(self):
        """QR parsing handles saved screenshots and reports missing symbols."""
        destination = self.home / "captures"
        destination.mkdir()
        self.env["DESKTOP_SHELL_SCREENSHOT_DIR"] = str(destination)
        name = "Screenshot-20261205-173200-1234.png"
        (destination / name).write_bytes(b"image")
        self.executable("zbarimg", 'printf "https://example.org/check\n"\n')
        decoded = self.run_script(SCRIPTS / "recordings.sh", "qr", name)
        self.assertEqual(decoded.returncode, 0, decoded.stderr)
        self.assertEqual(json.loads(decoded.stdout)["text"], "https://example.org/check")
        self.executable("zbarimg", "exit 1\n")
        failed = self.run_script(SCRIPTS / "recordings.sh", "qr", name)
        self.assertNotEqual(failed.returncode, 0)

    def test_workspace_layouts_use_native_rules_and_restore_on_failure(self):
        """Stored layouts remain valid Lua and reject unrelated configuration."""
        spec = importlib.util.spec_from_file_location("workspace_layouts", SCRIPTS / "workspace-layouts.py")
        workspace = importlib.util.module_from_spec(spec)
        with mock.patch.dict(os.environ, self.env):
            spec.loader.exec_module(workspace)
        path = self.home / "workspace-layouts.lua"
        with (
            mock.patch.object(workspace, "CONFIG", path),
            mock.patch.object(workspace, "command", return_value="ok") as command,
            mock.patch.object(workspace, "active", return_value={"1": "master"}),
        ):
            workspace.change("1", "master")
            self.assertEqual(workspace.read(), {"1": "master"})
            self.assertIn('hl.workspace_rule({ workspace = "1", layout = "master" })', path.read_text())
            command.assert_called_with("hyprctl", "reload")
            workspace.change("1", "default")
            self.assertEqual(workspace.read(), {})
            with self.assertRaises(ValueError):
                workspace.change("99", "master")
            with self.assertRaises(ValueError):
                workspace.change("1", 'dwindle" }) os.execute("false")')
            path.write_text("os.execute('unsafe')")
            with self.assertRaises(ValueError):
                workspace.read()
            with self.assertRaises(ValueError):
                workspace.change("1", "dwindle")
            path.unlink()
            with (
                mock.patch.object(workspace, "active", return_value={"1": "dwindle"}),
                self.assertRaises(ValueError),
            ):
                workspace.change("1", "scrolling")
            self.assertFalse(path.exists())

    def test_external_ddc_brightness_requires_exact_identity_and_readback(self):
        """Never address a display by a guessed compositor or DDC index."""
        spec = importlib.util.spec_from_file_location("display_ddc", SCRIPTS / "display-ddc.py")
        ddc = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(ddc)
        output = {"name": "DP-1", "model": "Panel B", "serial": "SERIAL-B", "disabled": False}
        monitor_json = json.dumps([output])
        reported = "Display 1\n   Monitor: DEL:Panel A:SERIAL-A\nDisplay 2\n   Monitor: DEL:Panel B:SERIAL-B\n"
        readings = iter(["VCP 10 C 45 100\n", "VCP 10 C 45 100\n", "VCP 10 C 55 100\n"])
        calls = []

        def command(*args):
            calls.append(args)
            if args[:3] == ("hyprctl", "-j", "monitors"):
                return monitor_json
            if args[0:2] == ("ddcutil", "detect"):
                return reported
            if args[0] == "ddcutil" and "getvcp" in args:
                return next(readings)
            return ""

        with (
            mock.patch.object(ddc, "command", side_effect=command),
            mock.patch.object(ddc, "has_interface", return_value=True),
        ):
            self.assertEqual(ddc.operate("DP-1")["percent"], 45)
            result = ddc.operate("DP-1", 55)
            self.assertEqual(result, {"supported": True, "output": "DP-1", "percent": 55})
            selector = ("ddcutil", "--mfg", "DEL", "--model", "Panel B", "--sn", "SERIAL-B")
            self.assertIn((*selector, "setvcp", "10", "55"), calls)
            self.assertEqual(sum(args[: len(selector)] == selector for args in calls if args[0] == "ddcutil" and args[1] != "detect"), 4)
            self.assertFalse(any("--display" in args for args in calls))
            with self.assertRaises(ValueError):
                ddc.operate("DP-1", 101)

        with (
            mock.patch.object(ddc, "command", return_value=monitor_json),
            mock.patch.object(ddc, "has_interface", return_value=True),
        ):
            self.assertIsNone(ddc.output_identity("DP-2"))
            self.assertFalse(ddc.operate("DP-2")["supported"])

        with mock.patch.object(ddc, "command", return_value=json.dumps([output, {**output, "name": "DP-2"}])):
            self.assertIsNone(ddc.output_identity("DP-1"))

        with mock.patch.object(ddc, "command", return_value=reported + "Display 3\n   Monitor: ACR:Panel B:SERIAL-B\n"):
            self.assertIsNone(ddc.detected_display("Panel B", "SERIAL-B"))

        with (
            mock.patch.object(ddc, "output_identity", return_value=("Panel B", "SERIAL-B")),
            mock.patch.object(ddc, "has_interface", return_value=False),
        ):
            self.assertEqual(ddc.operate("DP-1")["reason"], "No DDC/CI hardware interface")

    def test_ddc_rejects_unknown_or_mismatched_vcp_readback(self):
        """A write without measured output must not be advertised as successful."""
        spec = importlib.util.spec_from_file_location("display_ddc_errors", SCRIPTS / "display-ddc.py")
        ddc = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(ddc)
        with mock.patch.object(ddc, "command", return_value="VCP 10 ERR"), self.assertRaises(ValueError):
            ddc.read(("DEL", "Panel B", "SERIAL-B"))
        with (
            mock.patch.object(ddc, "output_identity", return_value=("Panel B", "SERIAL-B")),
            mock.patch.object(ddc, "has_interface", return_value=True),
            mock.patch.object(ddc, "detected_display", return_value=("DEL", "Panel B", "SERIAL-B")),
            mock.patch.object(ddc, "read", side_effect=[(45, 100), (45, 100)]),
            mock.patch.object(ddc, "command"),
            self.assertRaises(ValueError),
        ):
            ddc.operate("DP-1", 60)

    def test_color_modes_are_capability_gated_and_use_verified_preview(self):
        """Native color changes retain rollback and reject unsupported HDR."""
        spec = importlib.util.spec_from_file_location("display_color", SCRIPTS / "display-settings.py")
        display = importlib.util.module_from_spec(spec)
        with mock.patch.dict(os.environ, self.env):
            spec.loader.exec_module(display)
        config = self.home / "monitors.lua"
        original = '-- Generated by nwg-displays\nhl.monitor({ output = "DP-1", mode = "1920x1080@60", position = "0x0", scale = 1.0 })\n'
        config.write_text(original)
        monitor = {
            "name": "DP-1",
            "make": "Fixture",
            "model": "Panel",
            "serial": "001",
            "width": 1920,
            "height": 1080,
            "refreshRate": 60.0,
            "scale": 1.0,
            "transform": 0,
            "x": 0,
            "y": 0,
            "mirrorOf": "none",
            "disabled": False,
            "colorManagementPreset": "srgb",
            "currentFormat": "XRGB8888",
            "hardwareDetails": {"hdr": False, "bt2020": False},
        }
        with (
            mock.patch.object(display, "CONFIG", config),
            mock.patch.object(display, "read_monitors", return_value=[monitor]),
            mock.patch.object(display, "command"),
            mock.patch.object(display, "apply_rule") as apply,
            mock.patch.object(display, "verify_target"),
        ):
            status = display.status()
            self.assertEqual(status["monitors"][0]["availableColorModes"], ["srgb"])
            for unsupported in ("hdr", "wide", "unsafe"):
                with self.assertRaises(ValueError):
                    display.preview_color("DP-1", unsupported)
            self.assertIsNone(display.pending())
            display.preview_color("DP-1", "srgb")
            self.assertIn('cm = "srgb"', apply.call_args.args[0])
            self.assertEqual(config.read_text(), original)
            display.rollback(display.pending())
            self.assertEqual(config.read_text(), original)

    def test_display_vrr_respects_capability_and_native_readback(self):
        """VRR options only apply to capable outputs through the shared preview transaction."""
        spec = importlib.util.spec_from_file_location("display_vrr", SCRIPTS / "display-settings.py")
        display = importlib.util.module_from_spec(spec)
        with mock.patch.dict(os.environ, self.env):
            spec.loader.exec_module(display)
        config = self.home / "monitors.lua"
        original = '-- Generated by nwg-displays\nhl.monitor({ output = "DP-1", mode = "1920x1080@60", position = "0x0", scale = 1.0, vrr = 0, icc = "/home/test/srgb.icc" })\n'
        config.write_text(original)
        monitor = {
            "name": "DP-1",
            "width": 1920,
            "height": 1080,
            "refreshRate": 60.0,
            "scale": 1.0,
            "transform": 0,
            "x": 0,
            "y": 0,
            "disabled": False,
            "mirrorOf": "none",
            "vrr": False,
            "hardwareDetails": {"vrrCapable": False},
        }
        with (
            mock.patch.object(display, "CONFIG", config),
            mock.patch.object(display, "read_monitors", return_value=[monitor]),
            mock.patch.object(display, "command"),
            mock.patch.object(display, "apply_rule") as apply,
            mock.patch.object(display, "verify_target"),
        ):
            state = display.status()["monitors"][0]
            self.assertEqual(state["configuredVrrMode"], 0)
            self.assertFalse(state["vrrSupported"])
            self.assertEqual(state["iccProfile"], "/home/test/srgb.icc")
            with self.assertRaises(ValueError):
                display.preview_vrr("DP-1", "1")
            self.assertIsNone(display.pending())
            monitor["hardwareDetails"]["vrrCapable"] = True
            self.assertTrue(display.status()["monitors"][0]["vrrSupported"])
            for unsupported in ("4", "-2", "1; os.execute('bad')"):
                with self.assertRaises(ValueError):
                    display.preview_vrr("DP-1", unsupported)
            display.preview_vrr("DP-1", "2")
            self.assertIn("vrr = 2", apply.call_args.args[0])
            self.assertEqual(config.read_text(), original)
            preview = display.status()["monitors"][0]
            self.assertEqual(preview["configuredVrrMode"], 0)
            self.assertEqual(preview["previewVrrMode"], 2)
            self.assertFalse(preview["vrr"], "Live VRR activity is not per-monitor policy readback")
            display.confirm(display.pending())
            self.assertIn("vrr = 2", config.read_text())
            committed = display.status()["monitors"][0]
            self.assertEqual(committed["configuredVrrMode"], 2)
            self.assertIsNone(committed["previewVrrMode"])
            # A rejected native request cannot be mistaken for a confirmed
            # change merely because the saved monitor rule remains parseable.
            previous = config.read_text()
            with (
                mock.patch.object(display, "apply_rule", side_effect=ValueError("Native request rejected")),
                self.assertRaises(ValueError),
            ):
                display.preview_vrr("DP-1", "1")
            self.assertIsNone(display.pending())
            self.assertEqual(config.read_text(), previous)

    def test_automatic_display_restore_requires_unique_trusted_hardware(self):
        """Auto restoration must never guess an output's identity or bypass preview."""
        spec = importlib.util.spec_from_file_location("display_auto", SCRIPTS / "display-settings.py")
        display = importlib.util.module_from_spec(spec)
        with mock.patch.dict(os.environ, self.env):
            spec.loader.exec_module(display)
        config = self.home / "monitors.lua"
        original = '-- Generated by nwg-displays\nhl.monitor({ output = "DP-1", mode = "1920x1080@60", position = "0x0", scale = 1.0 })\n'
        config.write_text(original)
        monitor = {
            "name": "DP-1",
            "make": "Fixture",
            "model": "Panel",
            "serial": "001",
            "width": 1920,
            "height": 1080,
            "refreshRate": 60.0,
            "scale": 1.0,
            "transform": 0,
            "x": 0,
            "y": 0,
            "mirrorOf": "none",
            "disabled": False,
        }
        profile = [{"identity": display.identity(monitor), "target": dict(display.geometry(monitor), mode="1280x720@60")}]
        rules = display.generated_rules(original)
        with mock.patch.object(display, "read_profiles", return_value=[profile]):
            self.assertEqual(display.auto_profile_for([monitor], rules), profile)
            for untrusted in ({"make": ""}, {"model": ""}, {"serial": ""}):
                self.assertIsNone(display.auto_profile_for([monitor | untrusted], rules))
        with mock.patch.object(display, "read_profiles", return_value=[profile, profile]):
            self.assertIsNone(display.auto_profile_for([monitor], rules))
        with (
            mock.patch.object(display, "CONFIG", config),
            mock.patch.object(display, "read_profiles", return_value=[profile]),
            mock.patch.object(display, "read_monitors", return_value=[monitor]),
            mock.patch.object(display, "command"),
            mock.patch.object(display, "apply_rule") as apply,
            mock.patch.object(display, "verify_target"),
        ):
            display.apply_auto_profile()
            self.assertEqual(apply.call_count, 1)
            self.assertIn('mode = "1280x720@60"', config.read_text())
            self.assertIsNone(display.pending())

    def test_display_preview_preserves_native_layout(self):
        """A display preview never persists until verified confirmation."""
        spec = importlib.util.spec_from_file_location("display", SCRIPTS / "display-settings.py")
        display = importlib.util.module_from_spec(spec)
        with mock.patch.dict(os.environ, self.env):
            spec.loader.exec_module(display)
        config = self.home / "monitors.lua"
        original = '-- Generated by nwg-displays\n\nhl.monitor({ output = "Virtual-1", mode = "1920x1080@60", position = "0x0", scale = 1.0, vrr = 0 })\n'
        config.write_text(original)
        current = {
            "name": "Virtual-1",
            "width": 1920,
            "height": 1080,
            "refreshRate": 60.0,
            "scale": 1.0,
            "transform": 0,
            "x": 0,
            "y": 0,
            "mirrorOf": "none",
            "availableModes": ["1920x1080@60Hz", "1280x720@60Hz"],
        }
        self.assertEqual(len(display.generated_rules(original)), 1)
        self.assertEqual(display.generated_rules(original + 'os.execute("unrelated")'), {})
        self.assertEqual(display.generated_rules(original.replace("scale = 1.0", "scale = 1 + 0.5")), {})
        self.assertTrue(display.same_mode("1920x1080@60Hz", "1920x1080@59.999"))
        with (
            mock.patch.object(display, "CONFIG", config),
            mock.patch.object(display, "read_monitors", return_value=[current]),
            mock.patch.object(display, "command") as commands,
            mock.patch.object(display, "apply_rule") as apply,
            mock.patch.object(display, "verify_target"),
        ):
            display.preview(["Virtual-1", "1920x1080@60", "1.25", "0", "0", "0"])
            self.assertEqual(config.read_text(), original)
            self.assertEqual(commands.call_args_list[0].args, ("systemctl", "--user", "restart", display.TIMER))
            self.assertIn("scale = 1.25", apply.call_args.args[0])
            transaction = display.pending()
            self.assertIn("changes", transaction)
            self.assertEqual(len(transaction["changes"]), 1)
            display.rollback(transaction)
            self.assertEqual(config.read_text(), original)
            self.assertIn("scale = 1.0", apply.call_args.args[0])
            self.assertIsNone(display.pending())
            display.preview(["Virtual-1", "1600x900@73.5", "1.25", "0", "0", "0"])
            self.assertIn('mode = "1600x900@73.5"', apply.call_args.args[0])
            display.rollback(display.pending())
            display.preview(["Virtual-1", "1280x720@60", "1.0", "0", "0", "0"])
            display.confirm(display.pending())
            self.assertIn('mode = "1280x720@60"', config.read_text())
            self.assertIn("vrr = 0", config.read_text())
            self.assertIsNone(display.pending())
            with self.assertRaises(ValueError):
                display.preview(["Virtual-1", "9999x9999@100", "1", "0", "0", "0"])

    def test_saved_display_layouts_share_preview_and_preserve_native_fields(self):
        """Saved multi-output layouts use the same verified transaction."""
        spec = importlib.util.spec_from_file_location("display", SCRIPTS / "display-settings.py")
        display = importlib.util.module_from_spec(spec)
        with mock.patch.dict(os.environ, self.env):
            spec.loader.exec_module(display)
        config = self.home / "monitors.lua"
        original = "-- Generated by nwg-displays\n" + "\n".join(
            f'hl.monitor({{ output = "{name}", mode = "1920x1080@60", position = "{x}x0", scale = 1.0, vrr = 0 }})'
            for name, x in (("DP-1", 0), ("DP-2", 1920))
        )
        config.write_text(original)
        monitors = [
            {
                "name": name,
                "make": "Fixture",
                "model": "Panel",
                "serial": name,
                "width": 1920,
                "height": 1080,
                "refreshRate": 60.0,
                "scale": 1.0,
                "transform": 0,
                "x": x,
                "y": 0,
                "mirrorOf": "none",
                "availableModes": ["1920x1080@60Hz"],
            }
            for name, x in (("DP-1", 0), ("DP-2", 1920))
        ]
        with (
            mock.patch.object(display, "CONFIG", config),
            mock.patch.object(display, "read_monitors", return_value=monitors),
            mock.patch.object(display, "command"),
            mock.patch.object(display, "apply_rule") as apply,
            mock.patch.object(display, "verify_target"),
        ):
            display.save_profile()
            display.save_profile()
            self.assertEqual(len(display.read_profiles()), 1)
            self.assertEqual(config.read_text(), original)
            monitors[0]["scale"] = 1.5
            display.preview_profile("0")
            self.assertEqual(len(display.pending()["changes"]), 2)
            self.assertEqual(config.read_text(), original)
            display.rollback(display.pending())
            self.assertIn("scale = 1.5", apply.call_args_list[-2].args[0])
            display.preview_profile("0")
            display.confirm(display.pending())
            self.assertEqual(config.read_text().count("vrr = 0"), 2)
            self.assertIsNone(display.pending())
            monitors[0]["serial"] = "Different display"
            with self.assertRaises(ValueError):
                display.preview_profile("0")
            self.assertIsNone(display.pending())

    def test_video_wallpaper_keeps_diagnostics_without_terminal_progress(self):
        """Both video launch paths retain diagnostics without terminal status output."""
        output = "Sample-Output"
        video = self.home / "wallpaper.mp4"
        video.write_bytes(b"fixture")
        wallpapers = self.state / "desktop-shell" / "wallpapers"
        wallpapers.mkdir(parents=True)
        self.executable("mpvpaper", 'printf "%s\\n" "$@" > "$XDG_RUNTIME_DIR/mpvpaper-args"')
        self.executable("awww", f"echo ': {output}: 100x100'")

        for target, resize in ((output, "crop"), ("all", "fit")):
            (wallpapers / f"{target}.wall").write_text(f"{resize}\n{video}\n")
            result = self.run_script(SCRIPTS / "wallpaper-video-from-state.sh", target)
            arguments = (self.runtime / "mpvpaper-args").read_text().splitlines()
            self.assertIn("-o", arguments, result.stderr)
            options = arguments[arguments.index("-o") + 1].split()
            self.assertTrue({"quiet=yes", "input-terminal=no", "no-audio", "loop-file=inf", "hwdec=auto"}.issubset(options))
            self.assertEqual("panscan=1" in options, resize == "crop")
            self.assertEqual(arguments[-2:], [output, str(video)])
            if target != "all":
                (wallpapers / f"{target}.wall").unlink()

    def test_wallpaper_default_resize_follows_runtime_configuration(self):
        """Every default path reads the same value, while saved selections win."""
        config = self.home / "config" / "desktop-shell"
        config.mkdir(parents=True)
        runtime = config / "runtime.json"
        video = self.home / "wallpaper.mp4"
        video.write_bytes(b"fixture")
        self.executable("mpvpaper", 'printf "%s\n" "$@" > "$XDG_RUNTIME_DIR/mpvpaper-args"')
        self.executable("awww", 'echo ": Virtual-1: 100x100"')
        for name in ("wallpaper-library", "wallpaper-video-from-state"):
            source = self.home / (name + ".sh")
            source.write_text(
                "set -euo pipefail\n" + (SCRIPTS / "wallpaper-common.sh").read_text() + (SCRIPTS / (name + ".sh")).read_text()
            )
        for mode in ("fit", "crop"):
            runtime.write_text(json.dumps({"appearance": {"wallpaperResizeMode": mode}, "wallpaperVideoDefault": str(video)}))
            result = self.run_script(self.home / "wallpaper-library.sh", "current-resize", "all")
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout.strip(), mode)
            self.run_script(self.home / "wallpaper-video-from-state.sh", "all")
            options = (self.runtime / "mpvpaper-args").read_text()
            self.assertEqual("panscan=1" in options, mode == "crop")
        wallpapers = self.state / "desktop-shell" / "wallpapers"
        wallpapers.mkdir(parents=True, exist_ok=True)
        (wallpapers / "all.wall").write_text(f"fit\n{video}\n")
        self.assertEqual(self.run_script(self.home / "wallpaper-library.sh", "current-resize", "Virtual-1").stdout.strip(), "fit")
        (wallpapers / "all.wall").unlink()
        runtime.write_text('{"appearance":{}}')
        self.assertNotEqual(self.run_script(self.home / "wallpaper-library.sh", "current-resize", "all").returncode, 0)

    def test_wallpaper_all_reset_clears_disconnected_output_overrides(self):
        """Restoring all displays removes stale selections for offline monitors too."""
        directory = self.state / "desktop-shell" / "wallpapers"
        directory.mkdir(parents=True)
        for output in ("all", "Virtual-1", "Disconnected-2"):
            (directory / f"{output}.wall").write_text("fit\n/private/fixture.png\n")
        (directory / "policy.json").write_text('{"favorites": ["image.png"]}')
        self.executable("systemctl", 'printf "%s\n" "$*" >> "$XDG_RUNTIME_DIR/wallpaper-commands"')
        source = self.home / "wallpaper-library.sh"
        source.write_text(
            "set -euo pipefail\n" + (SCRIPTS / "wallpaper-common.sh").read_text() + (SCRIPTS / "wallpaper-library.sh").read_text()
        )
        self.assertEqual(self.run_script(source, "has-override", "Disconnected-2").stdout.strip(), "true")
        result = self.run_script(source, "reset", "all")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(list(directory.glob("*.wall")))
        self.assertTrue((directory / "policy.json").exists())
        self.assertEqual(self.run_script(source, "has-override", "Disconnected-2").stdout.strip(), "false")
        calls = (self.runtime / "wallpaper-commands").read_text()
        self.assertIn("desktop-shell-wallpaper-video@Disconnected-2.service", calls)
        self.assertIn("desktop-shell-wallpaper-image.service", calls)

    def test_recording_start_acknowledges_service_owned_state(self):
        """Successful service admission is not merely a queued systemd job."""
        self.executable(
            "systemctl",
            """
if [ "$1" = --user ] && [ "$2" = start ]; then
  printf "video-frame" > "$XDG_RUNTIME_DIR/recording.mp4"
  printf 'recording\n42\n%s/recording.mp4\n' "$XDG_RUNTIME_DIR" > "$XDG_RUNTIME_DIR/desktop-shell-recording.state"
  touch "$XDG_RUNTIME_DIR/recording-started"
  exit 0
fi
if [ "$1" = --user ] && [ "$2" = --quiet ] && [ "$3" = is-active ]; then
  test -f "$XDG_RUNTIME_DIR/recording-started"
  exit $?
fi
exit 1
""",
        )
        result = self.run_script(SCRIPTS / "recording-toggle.sh", "start", "Virtual-1", "0,0 1200x800", "none")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.runtime / "desktop-shell-recording.state").read_text().splitlines()[0], "recording")

    def test_direct_capture_inherits_changed_encoding_and_destination(self):
        """The direct recorder uses evaluated options rather than a private baseline."""
        defaults = json.loads(self.env["DESKTOP_CAPTURE_DEFAULTS"])
        defaults.update(videoFormat="mkv", codec="libx265", frameRate=45, videoQuality=18)
        constraints = json.loads(self.env["DESKTOP_CAPTURE_CONSTRAINTS"])
        constraints["frameRate"]["values"].append(45)
        self.env["DESKTOP_CAPTURE_DEFAULTS"] = json.dumps(defaults)
        self.env["DESKTOP_CAPTURE_CONSTRAINTS"] = json.dumps(constraints)
        self.env["DESKTOP_SHELL_RECORDING_DIR"] = str(self.home / "declared")
        destination = self.home / "selected"
        destination.mkdir()
        locations = self.state / "desktop-shell/capture-locations.json"
        locations.parent.mkdir(parents=True)
        locations.write_text(json.dumps({"recordings": str(destination)}))
        self.executable("slurp", 'printf "0,0 640x480\\n"')
        self.executable("wf-recorder", 'printf "%s\\n" "$@" > "$XDG_RUNTIME_DIR/args"')
        result = self.run_script(SCRIPTS / "record-region.sh")
        self.assertEqual(result.returncode, 0, result.stderr)
        args = (self.runtime / "args").read_text().splitlines()
        self.assertIn("libx265", args)
        self.assertIn("45", args)
        self.assertIn("crf=18", args)
        self.assertEqual(Path(args[-1]).parent, destination)
        self.assertEqual(Path(args[-1]).suffix, ".mkv")

    def test_recording_start_failure_preserves_retry_contract(self):
        """A failed start returns nonzero instead of a false successful action."""
        self.executable("systemctl", "exit 1\n")
        result = self.run_script(SCRIPTS / "recording-toggle.sh", "start", "Virtual-1", "0,0 1200x800", "none")
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse((self.runtime / "desktop-shell-recording.conf").exists())

    def test_recording_start_waits_for_encoder_output(self):
        """A phase marker alone is not an initialized recording."""
        self.executable(
            "systemctl",
            """
if [ "$1" = --user ] && [ "$2" = start ]; then
  printf 'recording\\n42\\n%s/missing.mp4\\n' "$XDG_RUNTIME_DIR" > "$XDG_RUNTIME_DIR/desktop-shell-recording.state"
  touch "$XDG_RUNTIME_DIR/recording-started"
  exit 0
fi
if [ "$1" = --user ] && [ "$2" = --quiet ] && [ "$3" = is-active ]; then
  test -f "$XDG_RUNTIME_DIR/recording-started"
  exit $?
fi
exit 1
""",
        )
        result = self.run_script(SCRIPTS / "recording-toggle.sh", "start", "Virtual-1", "0,0 1200x800", "none")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("did not become active", result.stderr)

    def test_recording_output_is_private(self):
        """The service and direct recording entry point both restrict file access."""
        self.env["DESKTOP_SHELL_RECORDING_DIR"] = str(self.home / "recordings")
        configuration = self.runtime / "desktop-shell-recording.conf"
        configuration.write_text("Virtual-1\n0,0 1200x800\nnone\n")
        self.executable(
            "wf-recorder",
            'for argument do output="$argument"; done\nprintf "video-frame" > "$output"\n',
        )
        result = self.run_script(SCRIPTS / "record-region.sh")
        self.assertEqual(result.returncode, 0, result.stderr)
        extension = json.loads(self.env["DESKTOP_CAPTURE_DEFAULTS"])["videoFormat"]
        captures = list((self.home / "recordings").glob(f"Recording-*.{extension}"))
        self.assertEqual(len(captures), 1)
        self.assertEqual(captures[0].stat().st_mode & 0o777, 0o600)
        config = (ROOT / "modules/desktop/hyprland/shell/default.nix").read_text()
        recording_service = config.split("desktop-shell-recording = {", 1)[1].split("desktop-shell-lock = {", 1)[0]
        self.assertIn('UMask = "0077";', recording_service)

    def test_saved_recording_export_is_private_and_fails_closed(self):
        """Native transcodes use explicit codecs and refuse unsafe or incomplete output."""
        directory = self.home / "recordings"
        directory.mkdir()
        self.env["DESKTOP_SHELL_RECORDING_DIR"] = str(directory)
        name = "Recording-20261205-234000-1.mp4"
        source = directory / name
        source.write_bytes(b"source-capture")
        self.executable(
            "ffmpeg",
            """printf '%s\n' "$@" > "$XDG_RUNTIME_DIR/ffmpeg-args"
for argument do destination="$argument"; done
printf 'exported-frames' > "$destination"
""",
        )
        for suffix, args in (
            ("mp4", ("mp4", "libx264", "30", "0", "23", "no")),
            ("mkv", ("mkv", "libx265", "0", "1200", "28", "yes")),
            ("gif", ("gif", "libx264", "12", "0", "23", "no")),
        ):
            with self.subTest(suffix=suffix):
                result = self.run_script(SCRIPTS / "recordings.sh", "export", name, *args)
                self.assertEqual(result.returncode, 0, result.stderr)
                exported = directory / result.stdout.strip()
                self.assertTrue(exported.is_file())
                self.assertEqual(exported.suffix, "." + suffix)
                self.assertEqual(exported.read_bytes(), b"exported-frames")
                self.assertEqual(exported.stat().st_mode & 0o777, 0o600)
                arguments = (self.runtime / "ffmpeg-args").read_text()
                if suffix == "gif":
                    self.assertIn("palettegen=max_colors=256", arguments)
                    self.assertIn("paletteuse=dither=bayer[out]", arguments)
                else:
                    self.assertIn(args[1], arguments)
        self.assertEqual(source.read_bytes(), b"source-capture")
        failures = (
            ("mp4", "badcodec", "30", "1000", "23", "no"),
            ("mp4", "libx264", "999", "1000", "23", "no"),
            ("mp4", "libx264", "30", "0", "0", "no"),
            ("gif", "libx264", "60", "0", "23", "no"),
            ("gif", "libx264", "12", "0", "23", "yes"),
        )
        for invalid in failures:
            with self.subTest(invalid=invalid):
                self.assertNotEqual(self.run_script(SCRIPTS / "recordings.sh", "export", name, *invalid).returncode, 0)
        fake = directory / "Recording-20261205-234000-2.mp4"
        fake.symlink_to(source)
        self.assertNotEqual(
            self.run_script(SCRIPTS / "recordings.sh", "export", fake.name, "mp4", "libx264", "30", "0", "23", "no").returncode, 0
        )
        self.executable("ffmpeg", 'for argument do destination="$argument"; done\nprintf "partial" > "$destination"\nexit 7\n')
        before = sorted(directory.iterdir())
        failed = self.run_script(SCRIPTS / "recordings.sh", "export", name, "mp4", "libx264", "30", "0", "23", "no")
        self.assertNotEqual(failed.returncode, 0)
        self.assertEqual(sorted(directory.iterdir()), before)

    def test_external_reset_availability_uses_actual_override_state(self):
        """A global reset is available only for external state it can clear."""
        source = SCRIPTS / "reset-availability.py"

        def available():
            return json.loads(
                subprocess.run([sys.executable, str(source)], env=self.env, text=True, capture_output=True, check=True).stdout
            )["available"]

        self.assertFalse(available())
        target = self.state / "desktop-shell"
        target.mkdir()
        capture = target / "capture-locations.json"
        capture.write_text("{}")
        self.assertFalse(available())
        capture.write_text('{"screenshots": "/private/captures"}')
        self.assertTrue(available())
        capture.write_text("{}")
        wallpapers = target / "wallpapers"
        wallpapers.mkdir()
        policy = wallpapers / "policy.json"
        policy.write_text('{"overrides": {}, "favorites": ["a.png"]}')
        self.assertFalse(available())
        policy.write_text('{"overrides": {"mode": "interval"}, "favorites": []}')
        self.assertTrue(available())
        policy.write_text('{"overrides": {}}')
        selection = wallpapers / "all.wall"
        selection.write_text("crop\n/private/wallpaper.png\n")
        self.assertTrue(available())
        selection.unlink()
        self.assertFalse(available())
        policy.write_text("bad-json")
        self.assertTrue(available())

    def test_screenshot_copy_failure_does_not_report_success(self):
        """Clipboard failure leaves the frozen capture retryable."""
        snapshot = self.runtime / "desktop-shell-capture-12345678.png"
        snapshot.write_bytes(b"source-frame")
        pictures = self.home / "pictures"
        self.env["XDG_PICTURES_DIR"] = str(pictures)
        self.executable(
            "magick",
            """
if [ "$1" = identify ]; then
  printf '120 120\n'
else
  for argument do output="$argument"; done
  printf 'saved-frame' > "$output"
fi
""",
        )
        self.executable("wl-copy", "exit 47\n")
        notified = self.runtime / "notified"
        self.env["CAPTURE_NOTIFY_MARKER"] = str(notified)
        self.executable("systemd-run", 'touch "$CAPTURE_NOTIFY_MARKER"\n')

        result = self.run_script(SCRIPTS / "frozen-capture.sh", "copy", str(snapshot), "0", "0", "80", "80")
        self.assertNotEqual(result.returncode, 0, result.stderr)
        self.assertTrue(snapshot.exists())
        self.assertFalse(notified.exists())


if __name__ == "__main__":
    unittest.main()
