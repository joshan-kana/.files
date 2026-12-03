"""Executable regression tests for the desktop's isolated service adapters."""

import datetime as dt
import importlib.util
import json
import os
import pty
import pwd
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
SCRIPTS = ROOT / "modules/desktop/hyprland/shell/scripts"
THEME = ROOT / "modules/theme/theme-set.sh"


class DesktopScriptTests(unittest.TestCase):
    """Exercise shell interfaces with private mock system services."""

    def setUp(self):
        """Allocate a private XDG state tree and mocked executable directory."""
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
                        "temperature": 4500,
                        "startMinute": 1140,
                        "endMinute": 420,
                        "days": 127,
                        "transitionMinutes": 15,
                        "latitude": None,
                        "longitude": None,
                    }
                ),
                "DESKTOP_WALLPAPER_POLICY_DEFAULTS": json.dumps(
                    {
                        "mode": "off",
                        "target": "all",
                        "intervalMinutes": 60,
                        "favoritesOnly": False,
                        "collection": "",
                        "dayStart": 420,
                        "nightStart": 1140,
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
                        "videoFormat": "mp4",
                        "codec": "libx264",
                        "frameRate": 0,
                        "videoQuality": 23,
                        "audio": "none",
                        "imageFormat": "png",
                        "jpegQuality": 95,
                        "cursor": False,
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

    def theme_runner(self, operation, platform="os"):
        """Wrap the real theme script with strict shell settings and mock inputs."""
        source = self.home / "theme.sh"
        manifest = self.home / "themes.json"
        manifest.write_text(
            json.dumps(
                {
                    "default": "carbon",
                    "themes": [
                        {"name": "carbon", "label": "Carbon", "polarity": "dark"},
                        {"name": "macos-light", "label": "macOS Light", "polarity": "light"},
                    ],
                }
            )
        )
        source.write_text(
            "set -euo pipefail\n"
            "configuredTheme=carbon\nrepoPath=/tmp/theme\n"
            f"themeFlakeRef=path:/tmp/theme\nmanifest={manifest}\n"
            f"expectedUser={pwd.getpwuid(os.getuid()).pw_name}\n"
            "configurationName=fixture\nallowedHosts=()\n"
            f"platform={platform}\noperationLabel=theme-set-apply\n"
            f"operationDir={operation}\noperationUnit=desktop-shell-theme-apply.service\n" + THEME.read_text()
        )
        source.chmod(0o700)
        return source

    def test_night_light_schedule_and_state_validation(self):
        """Night Light inherits defaults, honours overnight days and temporary overrides."""
        spec = importlib.util.spec_from_file_location("night_light", SCRIPTS / "night-light.py")
        night = importlib.util.module_from_spec(spec)
        with mock.patch.dict(os.environ, self.env):
            spec.loader.exec_module(night)
        config = dict(night.DEFAULTS, mode="custom", days=2, temperature=4300, transitionMinutes=15)
        monday = dt.datetime(2026, 11, 23, 19, 0, tzinfo=dt.UTC)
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
        picker = (ROOT / "modules/desktop/hyprland/shell/qml/ScreenshotPicker.qml").read_text()
        self.assertIn("id: recordingStart", picker)
        self.assertIn("picker.open = true;", picker)
        self.assertIn("RECORDING START FAILED", picker)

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
        captures = list((self.home / "recordings").glob("Recording-*.mp4"))
        self.assertEqual(len(captures), 1)
        self.assertEqual(captures[0].stat().st_mode & 0o777, 0o600)
        config = (ROOT / "modules/desktop/hyprland/shell/default.nix").read_text()
        recording_service = config.split("desktop-shell-recording = {", 1)[1].split("desktop-shell-lock = {", 1)[0]
        self.assertIn('UMask = "0077";', recording_service)

    def test_theme_logs_preserve_bounded_recent_history(self):
        """The shared status UI can inspect more than the final build line."""
        operation = self.state / "desktop-shell/theme-operation"
        operation.mkdir(parents=True)
        (operation / "output.log").write_text("".join(f"Step {index}: {'x' * 350}\n" for index in range(110)))
        source = self.theme_runner(operation)
        result = self.run_script(source, "logs")
        self.assertEqual(result.returncode, 0, result.stderr)
        lines = result.stdout.splitlines()
        self.assertEqual(len(lines), 96)
        self.assertTrue(lines[0].startswith("Step 14:"))
        self.assertTrue(lines[-1].startswith("Step 109:"))
        self.assertTrue(all(len(line) <= 320 for line in lines))

    @unittest.skipUnless(shutil.which("flock"), "GNU flock is required for operation-lock integration")
    def test_theme_cancellation_prevents_worker_build(self):
        """Cancelled work may never re-enter the build or activation phase."""
        operation = self.state / "desktop-shell/theme-operation"
        operation.mkdir(parents=True)
        (operation / "phase").write_text("cancelled\n")
        (operation / "output.log").touch()
        marker = self.home / "nh-called"
        self.executable("nh", 'printf "%s\\n" "$*" >> "$NH_MARKER"\n')
        self.env["NH_MARKER"] = str(marker)
        source = self.theme_runner(operation)
        self.executable("jq", "exit 0\n")
        result = self.run_script(source, "switch", "carbon", "--worker")
        self.assertEqual(result.returncode, 130, result.stderr)
        self.assertFalse(marker.exists())
        self.assertEqual((operation / "phase").read_text().strip(), "cancelled")

    @unittest.skipUnless(shutil.which("flock"), "GNU flock is required for operation-lock integration")
    def test_theme_cancellation_after_build_blocks_activation(self):
        """A cancelled builder cannot cross the activation boundary."""
        operation = self.state / "desktop-shell/theme-operation"
        operation.mkdir(parents=True)
        (operation / "phase").write_text("preparing\n")
        (operation / "target").write_text("carbon\n")
        (operation / "output.log").touch()
        marker = self.home / "nh-called"
        self.executable(
            "nh",
            """
printf '%s\\n' "$*" >> "$NH_MARKER"
if [ "$1" = os ] && [ "$2" = build ]; then
  printf 'cancelled\\n' > "$THEME_OPERATION_DIR/phase"
fi
""",
        )
        self.executable("jq", "exit 0\n")
        self.env.update({"NH_MARKER": str(marker), "THEME_OPERATION_DIR": str(operation)})
        source = self.theme_runner(operation)
        result = self.run_script(source, "switch", "carbon", "--worker")
        self.assertEqual(result.returncode, 130, result.stderr)
        calls = marker.read_text()
        self.assertIn("os build", calls)
        self.assertNotIn("os switch", calls)
        self.assertEqual((operation / "phase").read_text().strip(), "cancelled")

    @unittest.skipUnless(shutil.which("flock"), "GNU flock is required for theme launch")
    def test_theme_launcher_starts_independent_user_service(self):
        """The chooser returns after systemd accepts an independent worker."""
        operation = self.state / "desktop-shell/theme-operation"
        self.executable("jq", "exit 0\n")
        self.executable("systemctl", "exit 1\n")
        arguments = self.home / "systemd-run-arguments"
        self.env["SYSTEMD_RUN_ARGUMENTS"] = str(arguments)
        self.executable("systemd-run", 'printf "%s\\n" "$@" > "$SYSTEMD_RUN_ARGUMENTS"\n')
        source = self.theme_runner(operation)

        result = self.run_script(source, "switch", "carbon")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((operation / "phase").read_text().strip(), "preparing")
        invocation = arguments.read_text().splitlines()
        self.assertIn("--user", invocation)
        self.assertIn("--service-type=exec", invocation)
        self.assertIn("--collect", invocation)
        self.assertIn("--unit=desktop-shell-theme-apply", invocation)
        self.assertNotIn("--scope", invocation)
        self.assertEqual(invocation[-3:], ["switch", "carbon", "--worker"])

    @unittest.skipUnless(shutil.which("flock"), "GNU flock is required for theme launch")
    def test_theme_pending_launch_blocks_overlapping_requests(self):
        """The persisted request must serialize launches before its worker appears."""
        for platform in ("os", "darwin"):
            with self.subTest(platform=platform):
                operation = self.state / platform
                source = self.theme_runner(operation, platform)
                launch_log = self.home / f"{platform}-launches"
                self.env["THEME_LAUNCH_LOG"] = str(launch_log)
                self.executable("systemctl", "exit 1\n")
                self.executable("systemd-run", 'printf "launch\n" >> "$THEME_LAUNCH_LOG"\n')
                self.executable(
                    "launchctl",
                    """
case "$1" in
  list) printf 'PID\tStatus\tLabel\n' ;;
  submit) printf 'launch\n' >> "$THEME_LAUNCH_LOG" ;;
  remove) exit 0 ;;
esac
""",
                )
                first = self.run_script(source, "switch", "carbon")
                self.assertEqual(first.returncode, 0, first.stderr)
                second = self.run_script(source, "switch", "macos-light")
                self.assertEqual(second.returncode, 1, second.stderr)
                self.assertEqual(launch_log.read_text().splitlines(), ["launch"])
                self.assertEqual((operation / "target").read_text().strip(), "carbon")
                self.assertEqual((operation / "phase").read_text().strip(), "preparing")
                status = json.loads(self.run_script(source, "status").stdout)
                self.assertTrue(status["running"], "pending requests remain visible to UI")
                self.assertEqual(status["phase"], "preparing")

                cancelled = self.run_script(source, "cancel")
                self.assertEqual(cancelled.returncode, 0, cancelled.stderr)
                self.assertEqual((operation / "phase").read_text().strip(), "cancelled")
                resumed = self.run_script(source, "switch", "macos-light")
                self.assertEqual(resumed.returncode, 0, resumed.stderr)
                self.assertEqual(launch_log.read_text().splitlines(), ["launch", "launch"])
                self.assertEqual((operation / "target").read_text().strip(), "macos-light")

    @unittest.skipUnless(shutil.which("flock"), "GNU flock is required for theme launch")
    def test_theme_pending_wait_allows_cancellation(self):
        """Waiting must release the launch lock so cancellation can finish."""
        operation = self.state / "theme-operation"
        source = self.theme_runner(operation)
        self.executable("systemctl", "exit 1\n")
        self.executable("systemd-run", "exit 0\n")
        with subprocess.Popen(
            ["bash", str(source), "switch", "carbon", "--wait"],
            env=self.env,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        ) as waiting:
            deadline = time.monotonic() + 3
            while not (operation / "phase").exists() and time.monotonic() < deadline:
                time.sleep(0.02)
            self.assertTrue((operation / "phase").exists())
            cancelled = self.run_script(source, "cancel")
            self.assertEqual(cancelled.returncode, 0, cancelled.stderr)
            stdout, stderr = waiting.communicate(timeout=5)
            self.assertEqual(waiting.returncode, 130, (stdout, stderr))
        self.assertEqual((operation / "phase").read_text().strip(), "cancelled")

    @unittest.skipUnless(shutil.which("flock"), "GNU flock is required for theme launch")
    def test_theme_abandoned_launch_fails_and_can_be_retried(self):
        """--wait reconciles an absent worker rather than leaving a locked request."""
        operation = self.state / "theme-operation"
        source = self.theme_runner(operation)
        self.executable("systemctl", "exit 1\n")
        self.executable("sleep", "exit 0\n")
        marker = self.home / "launch-count"
        self.env["THEME_LAUNCH_LOG"] = str(marker)
        self.executable("systemd-run", 'printf "launch\n" >> "$THEME_LAUNCH_LOG"\n')
        failed = self.run_script(source, "switch", "carbon", "--wait")
        self.assertEqual(failed.returncode, 1, failed.stderr)
        self.assertEqual((operation / "phase").read_text().strip(), "failed")
        retry = self.run_script(source, "switch", "macos-light")
        self.assertEqual(retry.returncode, 0, retry.stderr)
        self.assertEqual(marker.read_text().splitlines(), ["launch", "launch"])

    @unittest.skipUnless(shutil.which("flock"), "GNU flock is required for theme build")
    def test_theme_worker_rejects_finished_or_superseded_operation(self):
        """Late workers may never activate or overwrite terminal outcomes."""
        operation = self.state / "theme-operation"
        operation.mkdir(parents=True)
        source = self.theme_runner(operation)
        self.executable("nh", 'touch "$NH_MARKER"\n')
        marker = self.home / "unwanted-activation"
        self.env["NH_MARKER"] = str(marker)
        (operation / "target").write_text("carbon\n")
        for phase in ("completed", "failed", "cancelled"):
            with self.subTest(phase=phase):
                (operation / "phase").write_text(phase + "\n")
                result = self.run_script(source, "switch", "carbon", "--worker")
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(marker.exists())
                self.assertEqual((operation / "phase").read_text().strip(), phase)

    @unittest.skipUnless(shutil.which("flock"), "GNU flock is required for theme cancellation")
    def test_theme_cancel_publishes_state_before_stopping_service(self):
        """The worker observes cancellation before systemd stops its service."""
        operation = self.state / "desktop-shell/theme-operation"
        operation.mkdir(parents=True)
        (operation / "phase").write_text("building\n")
        self.executable(
            "systemctl",
            'test "$(cat "$THEME_OPERATION_DIR/phase")" = cancelled || exit 5\nprintf "%s\\n" "$*" > "$XDG_RUNTIME_DIR/stopped-unit"\n',
        )
        self.env["THEME_OPERATION_DIR"] = str(operation)
        source = self.theme_runner(operation)

        result = self.run_script(source, "cancel")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((operation / "phase").read_text().strip(), "cancelled")
        self.assertEqual((self.runtime / "stopped-unit").read_text().strip(), "--user stop desktop-shell-theme-apply.service")

    @unittest.skipUnless(shutil.which("flock"), "GNU flock is required for theme build")
    def test_theme_failed_build_does_not_attempt_activation(self):
        """A real build failure remains an error and never switches systems."""
        operation = self.state / "desktop-shell/theme-operation"
        operation.mkdir(parents=True)
        (operation / "phase").write_text("preparing\n")
        (operation / "target").write_text("carbon\n")
        (operation / "output.log").touch()
        self.executable("jq", "exit 0\n")
        self.executable("nh", 'if [ "$2" = build ]; then exit 42; fi\ntouch "$NH_MARKER"\n')
        self.env["NH_MARKER"] = str(self.home / "activated")
        source = self.theme_runner(operation)

        result = self.run_script(source, "switch", "carbon", "--worker")
        self.assertEqual(result.returncode, 42)
        self.assertEqual((operation / "phase").read_text().strip(), "failed")
        self.assertFalse((self.home / "activated").exists())

    def test_theme_cli_reads_registry_and_rejects_nonterminal_picker(self):
        """The machine-readable interface must not depend on a terminal or fzf."""
        source = self.theme_runner(self.state / "theme-set")
        self.assertEqual(self.run_script(source, "--help").returncode, 0)
        result = self.run_script(source, "list")
        self.assertEqual(result.stdout.splitlines(), ["carbon", "macos-light"])
        data = json.loads(self.run_script(source, "list", "--json").stdout)
        self.assertEqual(data["default"], "carbon")
        self.assertEqual(self.run_script(source, "current").stdout.strip(), "carbon")
        self.assertIn("macOS Light", self.run_script(source, "preview", "macos-light").stdout)
        self.assertEqual(self.run_script(source).returncode, 2)
        self.assertNotEqual(self.run_script(source, "list", "--unknown").returncode, 0)
        self.assertNotEqual(self.run_script(source, "switch", "unknown-theme").returncode, 0)

    def test_theme_flake_app_reads_the_active_installed_theme(self):
        """The flake app must not mistake its source theme for the active generation."""
        source = self.theme_runner(self.state / "theme-set")
        script = source.read_text().replace(f"expectedUser={pwd.getpwuid(os.getuid()).pw_name}", "expectedUser=")
        source.write_text(script)
        self.executable("theme-set", 'test "$1" = current && printf "macos-light\n"\n')
        result = self.run_script(source, "current")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), "macos-light")

    @unittest.skipUnless(os.name == "posix", "fzf needs a pseudo-terminal")
    @unittest.skipUnless(shutil.which("flock"), "Requires flock")
    def test_theme_terminal_picker_uses_shared_fzf_conventions(self):
        """The picker delegates selection to fzf without duplicating registry state."""
        operation = self.state / "desktop-shell/theme-operation"
        source = self.theme_runner(operation)
        marker = self.home / "fzf-args"
        self.env["FZF_MARKER"] = str(marker)
        self.executable(
            "fzf",
            """
printf '%s\n' "$@" > "$FZF_MARKER"
cat >/dev/null
printf 'macos-light\tmacOS Light\tlight\n'
""",
        )
        self.executable("systemctl", "exit 1\n")
        self.executable(
            "systemd-run",
            f"printf 'completed\n' > '{operation}/phase'\n",
        )
        master, slave = pty.openpty()
        try:
            result = subprocess.run(
                ["bash", str(source)],
                env=self.env,
                stdin=slave,
                stdout=slave,
                stderr=subprocess.PIPE,
                capture_output=False,
                check=False,
                timeout=8,
            )
        finally:
            os.close(master)
            os.close(slave)
        self.assertEqual(result.returncode, 0, result.stderr.decode())
        args = marker.read_text().splitlines()
        for option in (
            "--layout=reverse",
            "--border",
            "--height=85%",
            "--with-nth=2,3",
            "--nth=2",
            "--preview-window=right:50%:wrap,border-left",
        ):
            self.assertIn(option, args)
        self.assertIn("macos-light", (operation / "target").read_text())

    @unittest.skipUnless(shutil.which("flock"), "Requires flock")
    def test_theme_darwin_worker_builds_before_activation(self):
        """Darwin uses the same themed hostname and nh lifecycle as NixOS."""
        operation = self.state / "theme-set"
        operation.mkdir(parents=True)
        (operation / "phase").write_text("preparing\n")
        (operation / "target").write_text("macos-light\n")
        source = self.theme_runner(operation, "darwin")
        calls = self.home / "nh-calls"
        self.env["NH_MARKER"] = str(calls)
        self.executable("nh", 'printf "%s\\n" "$*" >> "$NH_MARKER"\n')
        result = self.run_script(source, "switch", "macos-light", "--worker")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            calls.read_text().splitlines(),
            [
                "darwin build path:/tmp/theme --hostname fixture-macos-light --diff never",
                "darwin switch path:/tmp/theme --hostname fixture-macos-light --diff never",
            ],
        )
        self.assertEqual((operation / "phase").read_text().strip(), "completed")

    @unittest.skipUnless(shutil.which("flock"), "Requires flock")
    def test_theme_darwin_failed_build_never_activates(self):
        """A failed Darwin build must not advance to the privileged switch."""
        operation = self.state / "theme-set"
        operation.mkdir(parents=True)
        (operation / "phase").write_text("preparing\n")
        (operation / "target").write_text("carbon\n")
        source = self.theme_runner(operation, "darwin")
        marker = self.home / "activated"
        self.env["NH_MARKER"] = str(marker)
        self.executable("nh", 'if [ "$2" = build ]; then exit 41; fi\ntouch "$NH_MARKER"\n')
        result = self.run_script(source, "switch", "carbon", "--worker")
        self.assertEqual(result.returncode, 41)
        self.assertEqual((operation / "phase").read_text().strip(), "failed")
        self.assertFalse(marker.exists())

    @unittest.skipUnless(shutil.which("flock"), "Requires flock")
    def test_theme_darwin_launcher_and_cancel(self):
        """Launchctl owns the asynchronous Darwin job and its cancellation."""
        operation = self.state / "theme-set"
        source = self.theme_runner(operation, "darwin")
        marker = self.home / "launchctl-arguments"
        self.env["LAUNCHCTL_ARGUMENTS"] = str(marker)
        self.env["THEME_OPERATION_DIR"] = str(operation)
        self.executable(
            "launchctl",
            """
case "$1" in
  list) printf 'PID\tStatus\tLabel\n' ;;
  submit) printf '%s\n' "$@" > "$LAUNCHCTL_ARGUMENTS" ;;
  remove)
    test "$(cat "$THEME_OPERATION_DIR/phase")" != building || exit 5
    printf '%s\n' "$@" > "$LAUNCHCTL_ARGUMENTS"
    ;;
esac
""",
        )
        result = self.run_script(source, "switch", "macos-light")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((operation / "phase").read_text().strip(), "preparing")
        self.assertEqual(
            marker.read_text().splitlines()[-3:],
            ["switch", "macos-light", "--worker"],
        )
        self.assertIn("-l\ntheme-set-apply", marker.read_text())
        status = json.loads(self.run_script(source, "status").stdout)
        self.assertEqual(status["target"], "macos-light")
        self.assertTrue(status["running"])
        result = self.run_script(source, "cancel")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((operation / "phase").read_text().strip(), "cancelled")
        self.assertEqual(marker.read_text().splitlines(), ["remove", "theme-set-apply"])

    @unittest.skipUnless(shutil.which("flock"), "Requires flock")
    def test_theme_wait_reports_terminal_result(self):
        """Waiting is synchronous and does not confuse scheduling with success."""
        operation = self.state / "desktop-shell/theme-operation"
        source = self.theme_runner(operation)
        self.executable("systemctl", "exit 1\n")
        self.executable(
            "systemd-run",
            f"printf 'completed\n' > '{operation}/phase'\n",
        )
        result = self.run_script(source, "switch", "carbon", "--wait")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Activated carbon", result.stdout)
        self.executable(
            "systemd-run",
            f"printf 'failed\n' > '{operation}/phase'\n",
        )
        result = self.run_script(source, "switch", "carbon", "--wait")
        self.assertEqual(result.returncode, 1)
        self.assertIn("failed", result.stderr)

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

    def test_browser_default_declaration_is_not_program_specific(self):
        """Bookmark navigation delegates to the XDG URL handler."""
        palette = (ROOT / "modules/desktop/hyprland/shell/qml/CommandPalette.qml").read_text()
        self.assertIn("Quickshell.execDetached([runtime.urlOpen, entry.url]);", palette)
        self.assertNotIn('["firefox", "chromium"', palette)
        indexer = (SCRIPTS / "palette-search.py").read_text()
        self.assertNotIn('home / ".config/chromium"', indexer)
        self.assertIn("XDG_CONFIG_HOME", indexer)


if __name__ == "__main__":
    unittest.main()
