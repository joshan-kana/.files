const test = require("node:test");
const assert = require("node:assert/strict");
const path = require("node:path");
const fs = require("node:fs");
const { execFileSync } = require("node:child_process");

const repo = path.join(__dirname, "..");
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
  const modifiers = binding.mods.flatMap((name) =>
    name === "meh"
      ? ["CTRL", "ALT", "SHIFT"]
      : name === "main"
        ? ["SUPER"]
        : [name.toUpperCase()],
  );
  return [...new Set(modifiers)]
    .sort()
    .concat(binding.key.toUpperCase())
    .join("+");
}

test("all physical chords are unique within each compositor submap", () => {
  const seen = new Set();
  for (const binding of bindings) {
    const key = `${binding.submap || "global"}:${chord(binding)}`;
    assert.ok(!seen.has(key), `Duplicate keyboard shortcut: ${key}`);
    seen.add(key);
  }
});

test("modifier order does not hide collisions", () => {
  const example = bindings.find((binding) => binding.mods.length > 1);
  assert.ok(example);
  assert.equal(
    chord(example),
    chord({ ...example, mods: [...example.mods].reverse() }),
  );
});

test("every compositor global action is registered by the shell", () => {
  const source = fs.readFileSync(
    path.join(repo, "modules/desktop/hyprland/shell/qml/shell.qml"),
    "utf8",
  );
  const registered = [
    ...source.matchAll(
      /GlobalShortcut\s*\{\s*appid:\s*"desktop-shell"\s*name:\s*"([^"]+)"/g,
    ),
  ].map((match) => `desktop-shell:${match[1]}`);
  const unique = new Set(registered);
  assert.equal(
    unique.size,
    registered.length,
    "duplicate QML GlobalShortcut name",
  );

  const globalActions = bindings
    .filter((binding) => binding.action.type === "global")
    .map((binding) => binding.action.value);
  for (const action of globalActions)
    assert.ok(unique.has(action), `Unregistered global action: ${action}`);
});
