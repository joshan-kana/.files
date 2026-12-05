"""Behavioural tests for the shared Unix-like theme chooser."""

import json
import os
import pty
import pwd
import select
import shutil
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
THEME = Path(os.environ.get("THEME_SET_SOURCE", ROOT / "modules/theme/theme-set.sh"))


class ThemeSetTests(unittest.TestCase):
    """Execute the shared chooser against isolated user-service fixtures."""

    def setUp(self):
        """Create isolated runtime, state, and mock executable directories."""
        self.scratch = tempfile.TemporaryDirectory(prefix="theme-set-")
        self.addCleanup(self.scratch.cleanup)
        self.home = Path(self.scratch.name)
        self.bin = self.home / "bin"
        self.bin.mkdir()
        self.runtime = self.home / "runtime"
        self.runtime.mkdir()
        self.state = self.home / "state"
        self.state.mkdir()
        # Each test gets a private registry, independent of installed themes.
        self.themes = [
            {
                "name": f"{self._testMethodName}-{index}",
                "label": f"Variant {index}",
                "polarity": polarity,
            }
            for index, polarity in enumerate(("dark", "light"), start=1)
        ]
        self.current_theme, self.next_theme = (theme["name"] for theme in self.themes)
        self.env = os.environ.copy()
        self.env.update(
            {
                "HOME": str(self.home),
                "XDG_RUNTIME_DIR": str(self.runtime),
                "XDG_STATE_HOME": str(self.state),
                "PATH": str(self.bin) + os.pathsep + self.env.get("PATH", ""),
            }
        )

    def executable(self, name, text):
        """Write a mock command to the test-only binary search path."""
        script = self.bin / name
        script.write_text("#!/bin/sh\n" + text)
        script.chmod(0o755)
        return script

    def run_script(self, source, *arguments):
        """Run the real theme shell script without modifying the user session."""
        return subprocess.run(["bash", str(source), *arguments], env=self.env, text=True, capture_output=True, check=False, timeout=8)

    def theme_runner(self, operation, nh_command="os"):
        """Wrap the real theme script with strict shell settings and mock inputs."""
        source = self.home / "theme.sh"
        manifest = self.home / "themes.json"
        manifest.write_text(
            json.dumps(
                {
                    "default": self.current_theme,
                    "themes": self.themes,
                }
            )
        )
        source.write_text(
            "set -euo pipefail\n"
            f"configuredTheme={self.current_theme}\nrepoPath=/tmp/theme\n"
            f"themeFlakeRef=path:/tmp/theme\nmanifest={manifest}\n"
            f"expectedUser={pwd.getpwuid(os.getuid()).pw_name}\n"
            "configurationName=fixture\nallowedHosts=()\n"
            f"os={nh_command}\noperationLabel=theme-set-apply\n"
            f"operationDir={operation}\noperationUnit=theme-set-apply.service\n" + THEME.read_text()
        )
        source.chmod(0o700)
        return source

    def test_theme_logs_preserve_bounded_recent_history(self):
        """The shared status UI can inspect more than the final build line."""
        operation = self.state / "theme-set"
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

    def test_theme_cancellation_prevents_worker_build(self):
        """Cancelled work may never re-enter the build or activation phase."""
        operation = self.state / "theme-set"
        operation.mkdir(parents=True)
        (operation / "phase").write_text("cancelled\n")
        (operation / "output.log").touch()
        marker = self.home / "nh-called"
        self.executable("nh", 'printf "%s\\n" "$*" >> "$NH_MARKER"\n')
        self.env["NH_MARKER"] = str(marker)
        source = self.theme_runner(operation)
        result = self.run_script(source, "switch", self.current_theme, "--worker")
        self.assertEqual(result.returncode, 130, result.stderr)
        self.assertFalse(marker.exists())
        self.assertEqual((operation / "phase").read_text().strip(), "cancelled")

    def test_theme_cancellation_after_build_blocks_activation(self):
        """A cancelled builder cannot cross the activation boundary."""
        operation = self.state / "theme-set"
        operation.mkdir(parents=True)
        (operation / "phase").write_text("preparing\n")
        (operation / "target").write_text(self.current_theme + "\n")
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
        self.env.update({"NH_MARKER": str(marker), "THEME_OPERATION_DIR": str(operation)})
        source = self.theme_runner(operation)
        result = self.run_script(source, "switch", self.current_theme, "--worker")
        self.assertEqual(result.returncode, 130, result.stderr)
        calls = marker.read_text()
        self.assertIn("os build", calls)
        self.assertNotIn("os switch", calls)
        self.assertEqual((operation / "phase").read_text().strip(), "cancelled")

    def test_theme_launcher_starts_independent_user_service(self):
        """The chooser returns after systemd accepts an independent worker."""
        operation = self.state / "theme-set"
        self.executable("systemctl", "exit 1\n")
        arguments = self.home / "systemd-run-arguments"
        self.env["SYSTEMD_RUN_ARGUMENTS"] = str(arguments)
        self.executable("systemd-run", 'printf "%s\\n" "$@" > "$SYSTEMD_RUN_ARGUMENTS"\n')
        source = self.theme_runner(operation)

        result = self.run_script(source, "switch", self.current_theme, "--detach")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((operation / "phase").read_text().strip(), "preparing")
        invocation = arguments.read_text().splitlines()
        self.assertIn("--user", invocation)
        self.assertIn("--service-type=exec", invocation)
        self.assertIn("--collect", invocation)
        self.assertIn("--unit=theme-set-apply", invocation)
        self.assertNotIn("--scope", invocation)
        self.assertEqual(invocation[-3:], ["switch", self.current_theme, "--worker"])

    def test_theme_pending_launch_serializes_and_expires(self):
        """An accepted launch remains exclusive until its worker starts or its startup grace expires."""
        for nh_command in ("os", "darwin"):
            with self.subTest(nh_command=nh_command):
                operation = self.state / nh_command
                source = self.theme_runner(operation, nh_command)
                marker = self.home / f"{nh_command}-launches"
                self.env["THEME_LAUNCH_LOG"] = str(marker)
                self.executable("systemctl", "exit 1\n")
                self.executable("systemd-run", 'printf "launch\n" >> "$THEME_LAUNCH_LOG"\n')
                self.executable(
                    "launchctl",
                    """case "$1" in
  list) printf 'PID\tStatus\tLabel\n' ;;
  submit) printf 'launch\n' >> "$THEME_LAUNCH_LOG" ;;
  remove) exit 0 ;;
esac
""",
                )
                first = self.run_script(source, "switch", self.current_theme, "--detach")
                self.assertEqual(first.returncode, 0, first.stderr)
                second = self.run_script(source, "switch", self.next_theme, "--detach")
                self.assertNotEqual(second.returncode, 0, second.stderr)
                self.assertEqual(marker.read_text().splitlines(), ["launch"])
                self.assertEqual((operation / "target").read_text().strip(), self.current_theme)
                state = json.loads(self.run_script(source, "status", "--json").stdout)
                self.assertTrue(state["running"])
                self.assertEqual(state["phase"], "preparing")

                # The fixture deliberately never starts a worker. Make its launch stale.
                (operation / "launched-at").write_text("1\n")
                state = json.loads(self.run_script(source, "status", "--json").stdout)
                self.assertFalse(state["running"])
                self.assertEqual(state["phase"], "failed")
                retry = self.run_script(source, "switch", self.next_theme, "--detach")
                self.assertEqual(retry.returncode, 0, retry.stderr)
                self.assertEqual(marker.read_text().splitlines(), ["launch", "launch"])

    def test_theme_pending_wait_allows_cancellation(self):
        """Synchronous switching must release the launch lock so cancellation can finish."""
        operation = self.state / "theme-operation"
        source = self.theme_runner(operation)
        self.executable("systemctl", "exit 1\n")
        self.executable("systemd-run", "exit 0\n")
        with subprocess.Popen(
            ["bash", str(source), "switch", self.current_theme],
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

    def test_theme_abandoned_launch_fails_and_can_be_retried(self):
        """A default synchronous switch reconciles an absent worker and permits retry."""
        operation = self.state / "theme-operation"
        source = self.theme_runner(operation)
        self.executable("systemctl", "exit 1\n")
        self.executable("sleep", "exit 0\n")
        marker = self.home / "launch-count"
        self.env["THEME_LAUNCH_LOG"] = str(marker)
        self.executable("systemd-run", 'printf "launch\n" >> "$THEME_LAUNCH_LOG"\n')
        failed = self.run_script(source, "switch", self.current_theme)
        self.assertEqual(failed.returncode, 1, failed.stderr)
        self.assertEqual((operation / "phase").read_text().strip(), "failed")
        retry = self.run_script(source, "switch", self.next_theme, "--detach")
        self.assertEqual(retry.returncode, 0, retry.stderr)
        self.assertEqual(marker.read_text().splitlines(), ["launch", "launch"])

    def test_theme_worker_rejects_finished_or_superseded_operation(self):
        """Late workers may never activate or overwrite terminal outcomes."""
        operation = self.state / "theme-operation"
        operation.mkdir(parents=True)
        source = self.theme_runner(operation)
        self.executable("nh", 'touch "$NH_MARKER"\n')
        marker = self.home / "unwanted-activation"
        self.env["NH_MARKER"] = str(marker)
        (operation / "target").write_text(self.current_theme + "\n")
        for phase in ("completed", "failed", "cancelled"):
            with self.subTest(phase=phase):
                (operation / "phase").write_text(phase + "\n")
                result = self.run_script(source, "switch", self.current_theme, "--worker")
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(marker.exists())
                self.assertEqual((operation / "phase").read_text().strip(), phase)

    def test_theme_cancel_publishes_state_before_stopping_service(self):
        """The worker observes cancellation before systemd stops its service."""
        operation = self.state / "theme-set"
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
        self.assertEqual((self.runtime / "stopped-unit").read_text().strip(), "--user stop theme-set-apply.service")

    def test_theme_activation_survives_transient_service_disappearance(self):
        """A service-manager reload must not overwrite a live worker's outcome."""
        self.executable("systemctl", "exit 1\n")
        self.executable("launchctl", "exit 0\n")
        self.executable(
            "nh",
            'if [ "$2" = switch ]; then\n'
            '  touch "$THEME_SWITCH_STARTED"\n'
            '  while [ ! -e "$THEME_SWITCH_RELEASE" ]; do sleep 0.02; done\n'
            "fi\n",
        )
        for platform in ("os", "darwin"):
            with self.subTest(platform=platform):
                operation = self.state / platform
                operation.mkdir()
                (operation / "phase").write_text("preparing\n")
                (operation / "target").write_text(self.next_theme + "\n")
                started = self.home / f"{platform}-started"
                release = self.home / f"{platform}-release"
                self.env.update({"THEME_SWITCH_STARTED": str(started), "THEME_SWITCH_RELEASE": str(release)})
                source = self.theme_runner(operation, platform)
                with subprocess.Popen(
                    ["bash", str(source), "switch", self.next_theme, "--worker"],
                    env=self.env,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                ) as worker:
                    try:
                        deadline = time.monotonic() + 3
                        while not started.exists() and time.monotonic() < deadline:
                            time.sleep(0.02)
                        self.assertTrue(started.exists(), "worker did not reach activation")
                        state = json.loads(self.run_script(source, "status", "--json").stdout)
                        self.assertTrue(state["running"])
                        self.assertEqual(state["phase"], "activating")
                        self.assertEqual((operation / "phase").read_text().strip(), "activating")
                    finally:
                        release.touch()
                    stdout, stderr = worker.communicate(timeout=5)
                    self.assertEqual(worker.returncode, 0, (stdout, stderr))
                state = json.loads(self.run_script(source, "status", "--json").stdout)
                self.assertFalse(state["running"])
                self.assertEqual(state["phase"], "completed")

    def test_theme_failed_build_does_not_attempt_activation(self):
        """A real build failure remains an error and never switches systems."""
        operation = self.state / "theme-set"
        operation.mkdir(parents=True)
        (operation / "phase").write_text("preparing\n")
        (operation / "target").write_text(self.current_theme + "\n")
        (operation / "output.log").touch()
        self.executable("nh", 'if [ "$2" = build ]; then exit 42; fi\ntouch "$NH_MARKER"\n')
        self.env["NH_MARKER"] = str(self.home / "activated")
        source = self.theme_runner(operation)

        result = self.run_script(source, "switch", self.current_theme, "--worker")
        self.assertEqual(result.returncode, 42)
        self.assertEqual((operation / "phase").read_text().strip(), "failed")
        self.assertFalse((self.home / "activated").exists())

    def test_theme_cli_reads_registry_and_rejects_nonterminal_picker(self):
        """The machine-readable interface must not depend on a terminal or fzf."""
        source = self.theme_runner(self.state / "theme-set")
        self.assertEqual(self.run_script(source, "--help").returncode, 0)
        result = self.run_script(source, "list")
        self.assertEqual(result.stdout.splitlines(), [self.current_theme, self.next_theme])
        data = json.loads(self.run_script(source, "list", "--json").stdout)
        self.assertEqual(data["default"], self.current_theme)
        self.assertEqual(self.run_script(source, "current").stdout.strip(), self.current_theme)
        self.assertIn(self.themes[1]["label"], self.run_script(source, "preview", self.next_theme).stdout)
        self.assertEqual(self.run_script(source).returncode, 2)
        self.assertNotEqual(self.run_script(source, "list", "--unknown").returncode, 0)
        self.assertNotEqual(self.run_script(source, "switch", "unknown-theme").returncode, 0)

    def test_theme_flake_app_reads_the_active_installed_theme(self):
        """The flake app must not mistake its source theme for the active generation."""
        source = self.theme_runner(self.state / "theme-set")
        script = source.read_text().replace(f"expectedUser={pwd.getpwuid(os.getuid()).pw_name}", "expectedUser=")
        source.write_text(script)
        self.env["THEME_INSTALLED_ACTIVE"] = self.next_theme
        self.executable("theme-set", 'test "$1" = current && printf "%s\n" "$THEME_INSTALLED_ACTIVE"\n')
        result = self.run_script(source, "current")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), self.next_theme)

    def test_read_only_commands_work_on_unsupported_host(self):
        """Host validation protects activation, not CLI discovery."""
        source = self.theme_runner(self.state / "theme-set")
        source.write_text(source.read_text().replace("allowedHosts=()", "allowedHosts=(other-host)"))
        for args in [("--help",), ("list",), ("list", "--json"), ("current",), ("status",), ("status", "--json"), ("logs",)]:
            with self.subTest(args=args):
                result = self.run_script(source, *args)
                self.assertEqual(result.returncode, 0, result.stderr)
        rejected = self.run_script(source, "switch", self.next_theme, "--detach")
        self.assertNotEqual(rejected.returncode, 0)
        self.assertIn("no theme configuration", rejected.stderr)

    def test_standalone_current_requires_an_installed_theme(self):
        """A standalone app must not claim the registry default is activated."""
        source = self.theme_runner(self.state / "theme-set")
        source.write_text(
            source.read_text()
            .replace(f"configuredTheme={self.current_theme}", "configuredTheme=")
            .replace(f"expectedUser={pwd.getpwuid(os.getuid()).pw_name}", "expectedUser=")
        )
        result = self.run_script(source, "current")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(result.stdout, "")
        self.assertIn("unavailable", result.stderr)
        self.assertEqual(self.run_script(source, "list", "--json").returncode, 0)

    def test_status_readable_default_and_machine_json(self):
        """Human output and the documented JSON payload agree."""
        operation = self.state / "theme-set"
        operation.mkdir()
        (operation / "phase").write_text("completed\n")
        (operation / "target").write_text(self.next_theme + "\n")
        source = self.theme_runner(operation)
        result = self.run_script(source, "status")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), f"completed: {self.next_theme}")
        state = self.run_script(source, "status", "--json")
        self.assertEqual(json.loads(state.stdout)["phase"], "completed")
        self.assertEqual(json.loads(state.stdout)["target"], self.next_theme)
        self.assertNotEqual(self.run_script(source, "status", "--bad").returncode, 0)

    def test_complete_logs_do_not_truncate(self):
        """--all supplies unmodified diagnostics; compact logs remain bounded."""
        operation = self.state / "theme-set"
        operation.mkdir()
        lines = [f"Step {n}: " + "x" * 400 + "\n" for n in range(110)]
        (operation / "output.log").write_text("".join(lines))
        source = self.theme_runner(operation)
        self.assertEqual(self.run_script(source, "logs", "--all").stdout, "".join(lines))
        self.assertNotEqual(self.run_script(source, "logs", "--bad").returncode, 0)

    @unittest.skipUnless(os.name == "posix", "fzf needs a pseudo-terminal")
    def test_theme_terminal_picker_uses_shared_fzf_conventions(self):
        """Visible names and polarities stay aligned and independently searchable."""
        real_fzf = shutil.which("fzf")
        self.themes[1]["label"] = "Rose"
        operation = self.state / "theme-set"
        source = self.theme_runner(operation)
        marker = self.home / "fzf-args"
        entries = self.home / "fzf-input"
        self.env.update(
            {
                "FZF_MARKER": str(marker),
                "FZF_INPUT": str(entries),
                "PICKED_THEME": self.next_theme,
                "PICKED_LABEL": self.themes[1]["label"],
            }
        )
        self.executable(
            "fzf",
            """
printf '%s\n' "$@" > "$FZF_MARKER"
cat > "$FZF_INPUT"
printf '%s\t%s\n' "$PICKED_THEME" "$PICKED_LABEL"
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
            "--with-nth=2",
            "--preview-window=right:50%:wrap,border-left",
        ):
            self.assertIn(option, args)
        self.assertIn(self.next_theme, (operation / "target").read_text())
        rows = [line.split("\t", 1) for line in entries.read_text().splitlines()]
        self.assertEqual([row[0] for row in rows], [self.current_theme, self.next_theme])
        column = max(len(theme["label"]) for theme in self.themes) + 2
        self.assertEqual(
            [row[1].index(mode) for row, mode in zip(rows, ("dark", "light"), strict=True)],
            [column] * len(rows),
        )
        if real_fzf:
            for query, matching_theme in (("rose", self.next_theme), ("dark", self.current_theme)):
                with self.subTest(query=query):
                    filtered = subprocess.run(
                        [real_fzf, f"--filter={query}", "--delimiter=\t", "--with-nth=2"],
                        input=entries.read_text(),
                        text=True,
                        capture_output=True,
                        check=False,
                    )
                    self.assertEqual(filtered.returncode, 0, filtered.stderr)
                    self.assertEqual(filtered.stdout.split("\t", 1)[0], matching_theme)

    def test_theme_darwin_worker_builds_before_activation(self):
        """Darwin uses the same themed hostname and nh lifecycle as NixOS."""
        operation = self.state / "theme-set"
        operation.mkdir(parents=True)
        (operation / "phase").write_text("preparing\n")
        (operation / "target").write_text(self.next_theme + "\n")
        source = self.theme_runner(operation, "darwin")
        calls = self.home / "nh-calls"
        self.env["NH_MARKER"] = str(calls)
        self.executable("nh", 'printf "%s\\n" "$*" >> "$NH_MARKER"\n')
        result = self.run_script(source, "switch", self.next_theme, "--worker")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            calls.read_text().splitlines(),
            [
                f"darwin build path:/tmp/theme --hostname fixture-{self.next_theme} --diff never",
                f"darwin switch path:/tmp/theme --hostname fixture-{self.next_theme} --diff never",
            ],
        )
        self.assertEqual((operation / "phase").read_text().strip(), "completed")

    def test_theme_darwin_failed_build_never_activates(self):
        """A failed Darwin build must not advance to the privileged switch."""
        operation = self.state / "theme-set"
        operation.mkdir(parents=True)
        (operation / "phase").write_text("preparing\n")
        (operation / "target").write_text(self.current_theme + "\n")
        source = self.theme_runner(operation, "darwin")
        marker = self.home / "activated"
        self.env["NH_MARKER"] = str(marker)
        self.executable("nh", 'if [ "$2" = build ]; then exit 41; fi\ntouch "$NH_MARKER"\n')
        result = self.run_script(source, "switch", self.current_theme, "--worker")
        self.assertEqual(result.returncode, 41)
        self.assertEqual((operation / "phase").read_text().strip(), "failed")
        self.assertFalse(marker.exists())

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
  list) if test -e "$LAUNCHCTL_ARGUMENTS"; then printf '123\t0\ttheme-set-apply\n'; fi ;;
  submit) printf '%s\n' "$@" > "$LAUNCHCTL_ARGUMENTS" ;;
  remove)
    test "$(cat "$THEME_OPERATION_DIR/phase")" != building || exit 5
    printf '%s\n' "$@" > "$LAUNCHCTL_ARGUMENTS"
    ;;
esac
""",
        )
        result = self.run_script(source, "switch", self.next_theme, "--detach")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((operation / "phase").read_text().strip(), "preparing")
        arguments = marker.read_text().splitlines()
        self.assertEqual(arguments[-5:], [f"PATH={self.env['PATH']}", str(source), "switch", self.next_theme, "--worker"])
        self.assertTrue(arguments[-6].endswith("/env"))
        self.assertIn("-l\ntheme-set-apply", marker.read_text())
        status = json.loads(self.run_script(source, "status", "--json").stdout)
        self.assertEqual(status["target"], self.next_theme)
        self.assertTrue(status["running"])
        result = self.run_script(source, "cancel")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((operation / "phase").read_text().strip(), "cancelled")
        self.assertEqual(marker.read_text().splitlines(), ["remove", "theme-set-apply"])

    def test_theme_switch_streams_output_before_completion(self):
        """A synchronous switch relays the full worker log while it is running."""
        operation = self.state / "theme-set"
        source = self.theme_runner(operation)
        started = self.home / "build-started"
        release = self.home / "build-release"
        self.env.update(
            {
                "THEME_BUILD_STARTED": str(started),
                "THEME_BUILD_RELEASE": str(release),
                "THEME_RUNNER": str(source),
                "THEME_TARGET": self.next_theme,
            }
        )
        self.executable("systemctl", "exit 1\n")
        self.executable("systemd-run", 'bash "$THEME_RUNNER" switch "$THEME_TARGET" --worker </dev/null >/dev/null 2>&1 &\n')
        self.executable(
            "nh",
            """
if [ "$2" = build ]; then
  printf 'nix build started\\n'
  touch "$THEME_BUILD_STARTED"
  while [ ! -e "$THEME_BUILD_RELEASE" ]; do sleep 0.02; done
  printf 'nix build finished\\n'
else
  printf 'nix switch finished\\n'
fi
""",
        )
        with subprocess.Popen(
            ["bash", str(source), "switch", self.next_theme],
            env=self.env,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        ) as running:
            try:
                deadline = time.monotonic() + 5
                while not started.exists() and time.monotonic() < deadline:
                    time.sleep(0.02)
                self.assertTrue(started.exists(), "worker never reached the build")
                ready, _, _ = select.select([running.stdout], [], [], 4)
                self.assertTrue(ready, "worker output was not streamed while building")
                first = os.read(running.stdout.fileno(), 4096)
                self.assertIn(b"Building", first)
                self.assertIsNone(running.poll(), "switch returned before its worker finished")
            finally:
                release.touch()
            remainder, errors = running.communicate(timeout=5)
            self.assertEqual(running.returncode, 0, errors.decode())
        output = (first + remainder).decode()
        self.assertEqual(output, (operation / "output.log").read_text())
        self.assertIn("nix build finished", output)
        self.assertIn("nix switch finished", output)
        self.assertIn(f"Activated {self.next_theme}.", output)

    def test_theme_failed_switch_streams_diagnostics(self):
        """Failures preserve the build error in foreground output and saved logs."""
        operation = self.state / "theme-set"
        source = self.theme_runner(operation)
        self.env.update({"THEME_RUNNER": str(source), "THEME_TARGET": self.next_theme})
        self.executable("systemctl", "exit 1\n")
        self.executable("systemd-run", 'bash "$THEME_RUNNER" switch "$THEME_TARGET" --worker </dev/null >/dev/null 2>&1 &\n')
        self.executable("nh", "printf 'builder error: details\\n'; exit 42\n")
        result = self.run_script(source, "switch", self.next_theme)
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("builder error: details", result.stdout)
        self.assertEqual(result.stdout, (operation / "output.log").read_text())
        self.assertEqual((operation / "phase").read_text().strip(), "failed")

    def test_theme_synchronous_switch_reports_terminal_result(self):
        """The default switch reports activation success or failure, not just scheduling."""
        operation = self.state / "theme-set"
        source = self.theme_runner(operation)
        self.executable("systemctl", "exit 1\n")
        self.executable(
            "systemd-run",
            f"printf 'Activated {self.current_theme}.\n' > '{operation}/output.log'\nprintf 'completed\n' > '{operation}/phase'\n",
        )
        result = self.run_script(source, "switch", self.current_theme)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, f"Activated {self.current_theme}.\n")
        self.executable(
            "systemd-run",
            f"printf 'failed\n' > '{operation}/phase'\n",
        )
        result = self.run_script(source, "switch", self.current_theme)
        self.assertEqual(result.returncode, 1)
        self.assertIn("failed", result.stderr)

    def test_theme_dead_worker_recovers_during_status_and_allows_retry(self):
        """An unlocked stale worker file does not prevent recovery on either platform."""
        self.executable("systemctl", "exit 1\n")
        self.executable("systemd-run", "exit 0\n")
        self.executable("launchctl", "exit 0\n")
        for platform in ("os", "darwin"):
            for phase in ("preparing", "building", "authorizing", "activating"):
                with self.subTest(platform=platform, phase=phase):
                    operation = self.state / f"{platform}-{phase}"
                    operation.mkdir()
                    (operation / "phase").write_text(phase + "\n")
                    (operation / "worker.lock").touch()
                    source = self.theme_runner(operation, platform)
                    state = json.loads(self.run_script(source, "status", "--json").stdout)
                    self.assertFalse(state["running"])
                    self.assertEqual(state["phase"], "failed")
                    self.assertEqual((operation / "phase").read_text().strip(), "failed")
                    retry = self.run_script(source, "switch", self.next_theme, "--detach")
                    self.assertEqual(retry.returncode, 0, retry.stderr)
                    self.assertEqual((operation / "phase").read_text().strip(), "preparing")

    def test_theme_running_worker_prevents_overlapping_switch(self):
        """An active theme worker must serialize concurrent requests."""
        self.executable("systemctl", 'test "$3" = is-active\n')
        source = self.theme_runner(self.state / "theme-set")
        self.executable("systemd-run", "exit 0\n")
        first = self.run_script(source, "switch", self.current_theme, "--detach")
        self.assertNotEqual(first.returncode, 0)
        self.assertFalse((self.state / "theme-set/target").exists())


if __name__ == "__main__":
    unittest.main()
