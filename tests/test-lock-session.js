const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const { spawnSync } = require("node:child_process");
const path = require("node:path");
const { test } = require("node:test");

const lockCommandPath = path.join(
  __dirname,
  "../modules/desktop/hyprland/shell/scripts/lock.sh",
);

test("failed lock launch clears only an unacquired request marker", () => {
  const sandbox = fs.mkdtempSync(path.join(os.tmpdir(), "desktop-lock-test-"));
  const bin = path.join(sandbox, "bin");
  const runtime = path.join(sandbox, "runtime");
  fs.mkdirSync(bin);
  fs.mkdirSync(runtime);
  const systemctl = path.join(bin, "systemctl");
  fs.writeFileSync(
    systemctl,
    [
      "#!/bin/sh",
      'case "$*" in',
      '  "--user start desktop-shell-lock.service") exit "$MOCK_START_EXIT" ;;',
      '  "--user is-active --quiet desktop-shell-lock.service") exit "$MOCK_ACTIVE_EXIT" ;;',
      "esac",
      "exit 99",
      "",
    ].join("\n"),
    { mode: 0o755 },
  );

  const run = (startExit, activeExit) => {
    const result = spawnSync("bash", [lockCommandPath], {
      encoding: "utf8",
      env: {
        ...process.env,
        PATH: bin + path.delimiter + process.env.PATH,
        XDG_RUNTIME_DIR: runtime,
        MOCK_START_EXIT: String(startExit),
        MOCK_ACTIVE_EXIT: String(activeExit),
      },
    });
    return {
      code: result.status,
      marker: fs
        .readFileSync(
          path.join(runtime, "desktop-shell-session-lock.state"),
          "utf8",
        )
        .trim(),
    };
  };

  try {
    assert.deepEqual(run(0, 1), { code: 0, marker: "requested" });
    assert.deepEqual(run(17, 1), { code: 1, marker: "unlocked" });
    assert.deepEqual(run(17, 0), { code: 1, marker: "requested" });
  } finally {
    fs.rmSync(sandbox, { recursive: true, force: true });
  }
});
