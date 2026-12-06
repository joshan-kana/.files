const assert = require("node:assert/strict");
const { test } = require("node:test");
const fs = require("node:fs");
const path = require("node:path");

const wallpaper = (name) =>
  fs.readFileSync(
    path.join(__dirname, "../modules/desktop/hyprland/shell/scripts", name),
    "utf8",
  );

test("selecting an all-display video clears stale output ownership before playback", () => {
  const { spawnSync } = require("node:child_process");
  const os = require("node:os");
  const scratch = fs.mkdtempSync(path.join(os.tmpdir(), "wallpaper-all-set-"));
  try {
    const script =
      wallpaper("wallpaper-common.sh") +
      "\nwallpaper_transition_duration=0\n" +
      wallpaper("wallpaper-library.sh");
    const scriptFile = path.join(scratch, "library.sh");
    const bin = path.join(scratch, "bin");
    const state = path.join(scratch, "state", "desktop-shell", "wallpapers");
    fs.mkdirSync(bin, { recursive: true });
    fs.mkdirSync(state, { recursive: true });
    const bash = spawnSync("bash", ["-c", "command -v bash"], {
      encoding: "utf8",
    }).stdout.trim();
    fs.writeFileSync(scriptFile, `#!${bash}\nset -euo pipefail\n${script}\n`, {
      mode: 0o755,
    });
    const oldVideo = path.join(scratch, "old.mp4");
    const newVideo = path.join(scratch, "new.mp4");
    const overrideVideo = path.join(scratch, "override.mp4");
    for (const file of [oldVideo, newVideo, overrideVideo])
      fs.writeFileSync(file, "video");
    fs.writeFileSync(path.join(state, "all.wall"), `crop\n${oldVideo}\n`);
    fs.writeFileSync(
      path.join(state, "Virtual-1.wall"),
      `crop\n${overrideVideo}\n`,
    );
    const log = path.join(scratch, "commands.log");
    for (const [name, code] of Object.entries({
      flock: "#!/bin/bash\nexit 0\n",
      systemctl: '#!/bin/bash\necho "systemctl $*" >> "$COMMAND_LOG"\n',
      awww: '#!/bin/bash\necho "awww $*" >> "$COMMAND_LOG"\n',
      ffprobe: "#!/bin/bash\necho video\n",
      ffmpeg: '#!/bin/bash\nprintf "poster" > "${@: -1}"\n',
    }))
      fs.writeFileSync(
        path.join(bin, name),
        code.replace("#!/bin/bash", `#!${bash}`),
        { mode: 0o755 },
      );
    const result = spawnSync(
      "bash",
      [scriptFile, "set", "all", "crop", newVideo],
      {
        encoding: "utf8",
        env: {
          ...process.env,
          PATH: `${bin}:${process.env.PATH}`,
          HOME: scratch,
          XDG_RUNTIME_DIR: scratch,
          XDG_STATE_HOME: path.join(scratch, "state"),
          XDG_CACHE_HOME: path.join(scratch, "cache"),
          COMMAND_LOG: log,
        },
      },
    );
    assert.equal(result.status, 0, result.stderr);
    assert.equal(
      fs.readFileSync(path.join(state, "all.wall"), "utf8"),
      `crop\n${newVideo}\n`,
    );
    assert.equal(fs.existsSync(path.join(state, "Virtual-1.wall")), false);
    const commands = fs.readFileSync(log, "utf8");
    const stopOverride = commands.indexOf(
      "systemctl --user stop desktop-shell-wallpaper-video@Virtual-1.service",
    );
    const paint = commands.lastIndexOf("awww img");
    const restartAll = commands.lastIndexOf(
      "systemctl --user restart desktop-shell-wallpaper-video@all.service",
    );
    assert.ok(
      stopOverride >= 0 && paint > stopOverride && restartAll > paint,
      commands,
    );
  } finally {
    fs.rmSync(scratch, { recursive: true, force: true });
  }
});
