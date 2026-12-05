const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { spawnSync } = require("node:child_process");

const windowScript = path.join(
  __dirname,
  "../modules/desktop/hyprland/shell/scripts/media-player-window.sh",
);

function findWindow(options = {}) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "media-window-"));
  try {
    const bin = path.join(dir, "bin");
    fs.mkdirSync(bin);
    fs.writeFileSync(
      path.join(bin, "busctl"),
      '#!/bin/sh\nprintf "u %s\\n" "$TEST_MEDIA_PID"\n',
      { mode: 0o755 },
    );
    fs.writeFileSync(
      path.join(bin, "hyprctl"),
      `#!/bin/sh
printf '[{"pid":%s,"address":"0xabcd"}]\\n' "$TEST_WINDOW_PID"
`,
      { mode: 0o755 },
    );
    return spawnSync(
      "bash",
      [windowScript, options.playerName || "org.mpris.MediaPlayer2.example"],
      {
        env: {
          ...process.env,
          PATH: bin + ":" + process.env.PATH,
          TEST_MEDIA_PID: String(process.pid),
          TEST_WINDOW_PID: String(options.windowPid ?? process.ppid),
        },
        encoding: "utf8",
      },
    );
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
}

test(
  "resolves the window of an MPRIS process ancestor without launching anything",
  { skip: process.platform !== "linux" },
  () => {
    const result = findWindow();
    assert.equal(result.status, 0, result.stderr);
    assert.equal(result.stdout.trim(), "0xabcd");
  },
);

test(
  "returns no window when the owner has no matching compositor client",
  { skip: process.platform !== "linux" },
  () => {
    const result = findWindow({ windowPid: 1 });
    assert.equal(result.status, 1);
    assert.equal(result.stdout, "");
  },
);

test(
  "rejects invalid MPRIS service names",
  { skip: process.platform !== "linux" },
  () => {
    const result = findWindow({ playerName: "--invalid" });
    assert.equal(result.status, 2);
    assert.equal(result.stdout, "");
  },
);
