const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const test = require("node:test");
const vm = require("node:vm");

const context = vm.createContext({});
vm.runInContext(
  fs.readFileSync(
    path.join(
      __dirname,
      "../modules/desktop/hyprland/shell/qml/KeyboardShortcutMap.js",
    ),
    "utf8",
  ),
  context,
);
const { effectiveKey, matches } = vm.runInContext(
  "({ effectiveKey, matches })",
  context,
);

test("disabled, layer-only and macro actions never inherit or match desktop shortcuts", () => {
  const keys = ["disabled", "layerOnly", "transparent", "fixed", "macro"].map(
    (id) => ({ id }),
  );
  const profile = {
    keys,
    layers: [
      { codes: Object.fromEntries(keys.map((key) => [key.id, "KC_A"])) },
      { codes: { disabled: "KC_F5", layerOnly: "KC_F5" } },
      {
        codes: {
          disabled: "KC_NO",
          layerOnly: "KC_NO",
          transparent: "KC_TRNS",
          fixed: "KC_1",
          macro: "KC_TRANSPARENT",
        },
        taps: {
          fixed: { code: "KC_1", modifiers: { leftGui: true } },
          macro: {
            code: "KC_TRANSPARENT",
            macro: { keys: [{ code: "KC_C" }] },
          },
        },
      },
    ],
  };
  const bindings = [
    { code: "A", key: "SUPER + A", mods: ["super"] },
    { code: "F5", key: "SUPER + F5", mods: ["super"] },
    { code: "1", key: "SUPER + 1", mods: ["super"] },
    { code: "1", key: "SUPER + SHIFT + 1", mods: ["super", "shift"] },
  ];
  const found = matches(profile, bindings, "all", 2);
  assert.equal(found.disabled, undefined);
  assert.equal(found.layerOnly, undefined);
  assert.equal(found.macro, undefined);
  assert.equal(effectiveKey(profile, 2, "transparent").layer, 0);
  assert.equal(
    found.transparent.map((binding) => binding.key).join(","),
    "SUPER + A",
  );
  assert.equal(
    found.fixed.map((binding) => binding.key).join(","),
    "SUPER + 1",
  );
});
