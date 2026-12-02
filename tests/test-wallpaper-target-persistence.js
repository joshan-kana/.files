const assert = require("node:assert/strict");
const { test } = require("node:test");
const fs = require("node:fs");
const path = require("node:path");

const script = (name) =>
  fs.readFileSync(
    path.join(__dirname, "../modules/desktop/hyprland/shell/scripts", name),
    "utf8",
  );

test("video player launches only on displays not owned by another selection", () => {
  const { spawnSync } = require("node:child_process");
  const os = require("node:os");
  const player = script("wallpaper-video-from-state.sh");
  const source = player;
  const scratch = fs.mkdtempSync(path.join(os.tmpdir(), "wallpaper-owner-"));
  try {
    const bin = path.join(scratch, "bin");
    const state = path.join(scratch, "state", "desktop-shell", "wallpapers");
    fs.mkdirSync(bin, { recursive: true });
    fs.mkdirSync(state, { recursive: true });
    const allVideo = path.join(scratch, "all.mp4");
    const overrideVideo = path.join(scratch, "override.mp4");
    fs.writeFileSync(allVideo, "");
    fs.writeFileSync(overrideVideo, "");
    fs.writeFileSync(path.join(state, "all.wall"), `crop\n${allVideo}\n`);
    fs.writeFileSync(
      path.join(state, "Virtual-1.wall"),
      `crop\n${overrideVideo}\n`,
    );
    fs.writeFileSync(
      path.join(bin, "awww"),
      "#!/bin/sh\nprintf ': Virtual-1: 2560x1440\\n: DP-1: 3840x2160\\n'\n",
      { mode: 0o755 },
    );
    fs.writeFileSync(
      path.join(bin, "mpvpaper"),
      '#!/bin/sh\nprintf "%s\\n" "$*" >> "$PLAYER_LOG"\nsleep 0.1\n',
      { mode: 0o755 },
    );
    const log = path.join(scratch, "players.log");
    const run = (output) => {
      fs.writeFileSync(log, "");
      const result = spawnSync(
        "bash",
        ["-euo", "pipefail", "-c", source, "wallpaper-player", output],
        {
          env: {
            ...process.env,
            PATH: `${bin}:${process.env.PATH}`,
            XDG_STATE_HOME: path.join(scratch, "state"),
            XDG_RUNTIME_DIR: scratch,
            PLAYER_LOG: log,
          },
          encoding: "utf8",
        },
      );
      assert.equal(result.error, undefined);
      return { status: result.status, players: fs.readFileSync(log, "utf8") };
    };
    let result = run("all");
    assert.equal(result.status, 1); // A mocked player exits, triggering recovery.
    assert.match(result.players, /DP-1/);
    assert.doesNotMatch(result.players, /Virtual-1|\s\*\s/);

    result = run("Virtual-1");
    assert.equal(result.status, 0);
    assert.match(result.players, /Virtual-1/);
    assert.doesNotMatch(result.players, /DP-1/);

    fs.writeFileSync(path.join(state, "Virtual-1.wall"), `crop\n${allVideo}\n`);
    result = run("all");
    assert.match(result.players, /Virtual-1/);
    assert.match(result.players, /DP-1/);
  } finally {
    fs.rmSync(scratch, { recursive: true, force: true });
  }
});
