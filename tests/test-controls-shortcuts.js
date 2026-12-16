const assert = require("node:assert/strict");
const { execFileSync } = require("node:child_process");
const fs = require("node:fs");
const path = require("node:path");
const test = require("node:test");
const vm = require("node:vm");

const shell = path.join(__dirname, "../modules/desktop/hyprland/shell");
const registry = JSON.parse(
  execFileSync(
    "nix",
    ["eval", "--json", "--file", path.join(shell, "keybindings.nix")],
    {
      encoding: "utf8",
    },
  ),
);
const context = vm.createContext({});
vm.runInContext(
  fs.readFileSync(path.join(shell, "qml/ShellKeybindings.js"), "utf8"),
  context,
);
const { chord, matchesHint, resolvedActionChord } = vm.runInContext(
  "({ chord, matchesHint, resolvedActionChord })",
  context,
);
const qt = {
  ShiftModifier: 0x02000000,
  ControlModifier: 0x04000000,
  AltModifier: 0x08000000,
  MetaModifier: 0x10000000,
  Key_Minus: 45,
  Key_Equal: 61,
  Key_BracketLeft: 91,
  Key_BracketRight: 93,
};

test("Controls dashboard actions do not shadow tray navigation or presentation", () => {
  const dashboard = Object.keys(registry.actions).filter((name) =>
    name.startsWith("SystemContent."),
  );
  for (const action of ["SystemContent.trayPrevious", "SystemContent.trayNext"])
    assert.ok(
      dashboard.includes(action),
      `Missing canonical tray action ${action}`,
    );

  // Labels are handled ahead of dashboard actions in the same Controls key sink.
  const actions = [...dashboard, "ShellExpansionHost.labels"];
  const seen = new Map();
  for (const action of actions) {
    const binding = resolvedActionChord(registry, action);
    const physical = chord(binding, qt);
    assert.ok(
      physical && Number.isInteger(physical.key),
      `Invalid chord for ${action}: ${binding}`,
    );
    assert.ok(
      matchesHint(registry, action, physical.key, physical.modifiers, qt),
      `Unreachable shortcut for ${action}: ${binding}`,
    );
    const id = `${physical.key}/${physical.modifiers}`;
    assert.ok(!seen.has(id), `${action} shadows ${seen.get(id)} on ${binding}`);
    seen.set(id, action);
  }
});
