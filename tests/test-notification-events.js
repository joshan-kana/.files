const { test } = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const os = require("node:os");
const { spawnSync } = require("node:child_process");

const root = path.join(__dirname, "../");
const script = (name) =>
  path.join(root, "modules/desktop/hyprland/shell/scripts", name);

test("OCR notification action rejects unrelated files and preserves the capture identity", () => {
  const folder = fs.mkdtempSync(
    path.join(os.tmpdir(), "desktop-capture-action-"),
  );
  const bin = path.join(folder, "bin");
  fs.mkdirSync(bin);
  const qs = path.join(bin, "quickshell");
  fs.writeFileSync(qs, "#!/bin/sh\nprintf '%s\\n' \"$@\"\n");
  fs.chmodSync(qs, 0o755);
  const locations = path.join(bin, "desktop-shell-capture-locations");
  fs.writeFileSync(
    locations,
    '#!/bin/sh\ncase "$2" in screenshots) printf "%s/Screenshots\\n" "$XDG_PICTURES_DIR";; recordings) printf "%s/Videos\\n" "$HOME";; *) exit 2;; esac\n',
    { mode: 0o755 },
  );

  const pictures = path.join(folder, "Pictures");
  const image = "Screenshot-20261121-123456-42.png";
  const images = path.join(pictures, "Screenshots");
  fs.mkdirSync(images, { recursive: true });
  fs.writeFileSync(path.join(images, image), "file");
  try {
    const env = {
      ...process.env,
      PATH: bin + ":" + process.env.PATH,
      XDG_PICTURES_DIR: pictures,
      DESKTOP_SHELL_SHELL_PATH: "/nix/store/valid-qml",
    };
    const valid = spawnSync(
      "bash",
      [script("open-capture.sh"), "text-screenshot", path.join(images, image)],
      { env, encoding: "utf8" },
    );
    assert.equal(valid.status, 0, valid.stderr);
    assert.equal(
      valid.stdout,
      "ipc\n--path\n/nix/store/valid-qml\ncall\ndesktop\nshowCaptureText\n" +
        image +
        "\n",
    );
    const invalid = spawnSync(
      "bash",
      [script("open-capture.sh"), "text-screenshot", "/tmp/" + image],
      { env, encoding: "utf8" },
    );
    assert.notEqual(invalid.status, 0);
    assert.equal(invalid.stdout, "");
  } finally {
    fs.rmSync(folder, { recursive: true, force: true });
  }
});

test("capture notifications offer a native Show in folder action", () => {
  const folder = fs.mkdtempSync(
    path.join(os.tmpdir(), "desktop-notify-reveal-"),
  );
  const bin = path.join(folder, "bin");
  fs.mkdirSync(bin);
  fs.writeFileSync(
    path.join(bin, "notify-send"),
    "#!/bin/sh\nprintf 'reveal\n'\n",
    { mode: 0o755 },
  );
  fs.writeFileSync(
    path.join(bin, "desktop-shell-recordings"),
    "#!/bin/sh\nprintf '%s\n' \"$@\"\n",
    { mode: 0o755 },
  );
  try {
    for (const [kind, file] of [
      ["screenshot", "/home/test/Screenshot-20261205-191050-8.png"],
      ["recording", "/home/test/Recording-20261205-191050-8.mkv"],
    ]) {
      const result = spawnSync(
        "bash",
        [script("capture-notify.sh"), kind, file],
        {
          env: { ...process.env, PATH: bin + ":" + process.env.PATH },
          encoding: "utf8",
        },
      );
      assert.equal(result.status, 0, result.stderr);
      assert.equal(result.stdout, "reveal\n" + path.basename(file) + "\n");
    }
  } finally {
    fs.rmSync(folder, { recursive: true, force: true });
  }
});
