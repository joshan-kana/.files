const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const { execFileSync } = require("node:child_process");

const repo = path.join(__dirname, "..");
const qml = (name) =>
  fs.readFileSync(
    path.join(repo, "modules/desktop/hyprland/shell/qml", name),
    "utf8",
  );

const bindings = JSON.parse(
  execFileSync(
    "nix",
    [
      "eval",
      "--impure",
      "--json",
      "--expr",
      '(import ./modules/desktop/hyprland/keybindings.nix).bindings { terminal = "terminal"; browser = "browser"; }',
    ],
    { cwd: repo, encoding: "utf8" },
  ),
);

function chord(binding) {
  const modifier = binding.mods.flatMap((name) =>
    name === "meh"
      ? ["CTRL", "ALT", "SHIFT"]
      : name === "main"
        ? ["SUPER"]
        : [name.toUpperCase()],
  );
  return [...modifier, binding.key].join("+").toUpperCase();
}

const global = new Map(
  bindings
    .filter((binding) => binding.submap === null)
    .map((binding) => [chord(binding), binding.description]),
);

test("hub tab keys derive from the canonical workspace navigation bindings", () => {
  const previous = bindings.find(
    (binding) => binding.id === "workspace.previous",
  );
  const next = bindings.find((binding) => binding.id === "workspace.next");
  assert.equal(previous.key, "I");
  assert.equal(next.key, "O");
  const shell = fs.readFileSync(
    path.join(repo, "modules/desktop/hyprland/shell/default.nix"),
    "utf8",
  );
  assert.match(shell, /hubPrevious = navigationKey "workspace.previous"/);
  assert.match(shell, /hubNext = navigationKey "workspace.next"/);
});

test("all physical chords are unique within each compositor submap", () => {
  const seen = new Set();
  for (const binding of bindings) {
    const key = `${binding.submap || "global"}:${chord(binding)}`;
    assert.ok(!seen.has(key), `Duplicate keyboard shortcut: ${key}`);
    seen.add(key);
  }
});

test("frequent window operations and the local workspace scratchpad stay direct", () => {
  const expected = new Map([
    ["SUPER+F", "Toggle fullscreen"],
    ["SUPER+SHIFT+F", "Toggle floating"],
    ["SUPER+ALT+F", "Pin window"],
    ["SUPER+E", "Park or restore window in this workspace's scratchpad"],
    ["SUPER+SHIFT+E", "Open or leave this workspace's scratchpad"],
    ["SUPER+R", "Resize window with a visual keyboard mode"],
    ["SUPER+G", "Toggle pseudo tiling"],
    ["SUPER+X", "Toggle special workspace"],
    ["SUPER+SHIFT+X", "Send window to special workspace"],
    ["SUPER+SPACE", "App & command launcher"],
    ["SUPER+TAB", "Workspaces & window overview"],
  ]);
  for (const [key, description] of expected)
    assert.equal(global.get(key), description, key);
  assert.ok(!global.has("SUPER+CTRL+P"));
});

test("desktop destinations, capture, media, and workspace pairs have no old aliases", () => {
  const expected = new Map([
    ["SUPER+A", "Open Home tab"],
    ["SUPER+S", "Open Controls tab"],
    ["SUPER+D", "Open Activity tab"],
    ["SUPER+W", "Wallpaper gallery"],
    ["SUPER+SHIFT+W", "Toggle wallpaper spectrum"],
    ["SUPER+P", "Screenshot"],
    ["SUPER+SHIFT+P", "Screen record"],
    ["SUPER+ALT+P", "Capture history"],
    ["SUPER+M", "Application mixer"],
    ["SUPER+N", "Now playing"],
    ["SUPER+I", "Previous workspace"],
    ["SUPER+O", "Next workspace"],
    ["SUPER+SHIFT+I", "Move window to previous workspace"],
    ["SUPER+SHIFT+O", "Move window to next workspace"],
    ["SUPER+SHIFT+Z", "Inspect current system and input state"],
  ]);
  for (const [key, description] of expected)
    assert.equal(global.get(key), description, key);
  for (const old of [
    "SUPER+SHIFT+S",
    "SUPER+SHIFT+R",
    "SUPER+SHIFT+G",
    "SUPER+SHIFT+V",
  ]) {
    if (old === "SUPER+SHIFT+V") {
      assert.equal(global.get(old), "Move window to next display");
    } else {
      assert.ok(!global.has(old), `Stale alias: ${old}`);
    }
  }
  for (let number = 1; number <= 10; number++) {
    const key = String(number % 10);
    assert.equal(global.get(`SUPER+${key}`), `Workspace ${number}`);
    assert.equal(
      global.get(`SUPER+SHIFT+${key}`),
      `Move window to workspace ${number}`,
    );
  }
});

test("the right-hand MEH app grid is complete and unambiguous", () => {
  for (const [key, description] of [
    ["J", "Terminal"],
    ["K", "Browser"],
    ["L", "Visual Studio Code"],
    ["U", "Spotify"],
    ["I", "Thunderbird"],
    ["O", "Obsidian"],
    ["N", "Files"],
    ["M", "Floorp"],
    ["P", "Audio effects"],
    ["H", "Edit desktop configuration"],
  ])
    assert.equal(global.get(`CTRL+ALT+SHIFT+${key}`), description);
});
