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
const { effectiveKey, matches, buildIndex, search, legend } = vm.runInContext(
  "({ effectiveKey, matches, buildIndex, search, legend })",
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
          macro: "KC_1",
        },
        taps: {
          fixed: { code: "KC_1", modifiers: { leftGui: true } },
          macro: {
            code: "KC_1",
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

test("physical bracket aliases match canonical desktop keys", () => {
  const profile = {
    keys: [{ id: "left" }, { id: "right" }],
    layers: [{ codes: { left: "KC_LBRC", right: "KC_RBRC" } }],
  };
  const bindings = [
    { code: "bracketleft", key: "SUPER + [", mods: ["super"] },
    { code: "bracketright", key: "SUPER + ]", mods: ["super"] },
  ];
  const found = matches(profile, bindings, "all", 0);
  assert.equal(found.left[0].key, "SUPER + [");
  assert.equal(found.right[0].key, "SUPER + ]");
  assert.equal(legend("RGB_VAD"), "RGB −");
  assert.equal(legend("RGB_VAI"), "RGB +");
});

test("search finds other layers and collapses inherited Base assignments", () => {
  const profile = {
    keys: [{ id: "base" }, { id: "number" }],
    layers: [
      { name: "Base", codes: { base: "KC_TAB", number: "KC_NO" } },
      { name: "Number", codes: { base: "KC_TRNS", number: "KC_7" } },
      { name: "Other", codes: { base: "KC_TRNS", number: "KC_TRNS" } },
    ],
  };
  const bindings = [
    {
      code: "Tab",
      key: "SUPER + TAB",
      description: "Overview",
      section: "Windows",
      mods: ["super"],
    },
    {
      code: "7",
      key: "SUPER + 7",
      description: "Workspace 7",
      section: "Workspaces",
      mods: ["super"],
    },
  ];
  const index = buildIndex(profile, bindings);
  const number = search(index, "workspace 7", "all");
  assert.equal(search(index, "super+7", "all").length, 1);
  assert.equal(number.length, 1);
  assert.equal(number[0].layer, 1);
  assert.equal(number[0].physicalId, "number");
  const overview = search(index, "overview", "all");
  assert.equal(overview.length, 1);
  assert.equal(overview[0].layer, 0);
  assert.deepEqual([...overview[0].availableLayers], [1, 2]);
  assert.equal(search(index, "", "all").length, 0);
});

test("firmware custom actions remain searchable without fake desktop shortcuts", () => {
  const profile = {
    keys: [{ id: "custom" }],
    layers: [
      { name: "Base", codes: { custom: "KC_TRNS" } },
      {
        name: "Utility",
        codes: { custom: "KC_TRANSPARENT" },
        labels: { custom: "Force Quit" },
        taps: {
          custom: {
            code: "KC_TRANSPARENT",
            macro: { keys: [{ code: "KC_Q" }] },
          },
        },
      },
    ],
  };
  const results = search(buildIndex(profile, []), "force quit", "all");
  assert.equal(results.length, 1);
  assert.equal(results[0].kind, "firmware");
  assert.equal(results[0].layer, 1);
  assert.equal(results[0].physicalId, "custom");
  assert.equal(matches(profile, [], "all", 1).custom, undefined);
});
