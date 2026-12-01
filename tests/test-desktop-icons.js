import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import test from "node:test";
import vm from "node:vm";

const source = fs.readFileSync(
  path.join(
    import.meta.dirname,
    "../modules/desktop/hyprland/shell/qml/DesktopIcons.js",
  ),
  "utf8",
);
const icons = vm.createContext({});
vm.runInContext(source, icons);

test("destinations have recognizable glyphs and missing destinations have no glyph", () => {
  for (const destination of [
    "theme",
    "wallpaper",
    "session",
    "scenes",
    "resources",
    "captures",
    "clipboard",
    "shortcuts",
    "audioMixer",
    "displays",
    "glass",
    "vhs",
    "bar",
    "spectrum",
    "status",
  ]) {
    assert.notEqual(icons.glyphFor(destination), "", destination);
  }
  assert.equal(icons.glyphFor("unregistered"), "");
});

test("capability glyphs distinguish on, off, and network reachability", () => {
  for (const kind of [
    "bluetooth",
    "alerts",
    "stay",
    "frame",
    "motion",
    "nightLight",
  ]) {
    assert.notEqual(
      icons.capabilityGlyph(kind, { active: true }),
      icons.capabilityGlyph(kind, { active: false }),
      kind,
    );
  }
  const network = (state) => icons.capabilityGlyph("network", state);
  const offline = network({ wifiConnected: false, networkConnected: false });
  const wired = network({ wifiConnected: false, networkConnected: true });
  const wifi = network({ wifiConnected: true, networkConnected: true });
  assert.equal(new Set([offline, wired, wifi]).size, 3);
  assert.equal(
    icons.capabilityGlyph("power", {
      batteryAvailable: true,
      batteryLevelIcon: "battery",
    }),
    "battery",
  );
  assert.equal(
    icons.capabilityGlyph("power", { batteryAvailable: false }),
    icons.glyphFor("session"),
  );
  assert.equal(
    icons.capabilityGlyph("reactive", {}),
    icons.glyphFor("audioMixer"),
  );
});

test("toggle and action icons distinguish their meanings", () => {
  assert.notEqual(icons.toggleGlyph(true), icons.toggleGlyph(false));
  const actions = [
    "reset",
    "revert",
    "refresh",
    "confirm",
    "cancel",
    "decrease",
    "increase",
    "copy",
    "edit",
    "expand",
    "collapse",
    "settings",
    "save",
    "delete",
  ];
  assert.equal(
    new Set(actions.map((action) => icons.actionGlyph(action))).size,
    actions.length,
  );
  assert.ok(actions.every((action) => icons.actionGlyph(action).length > 0));
  assert.equal(icons.actionGlyph("unknown"), "");
  assert.notEqual(
    icons.powerProfileGlyph("power-saver"),
    icons.powerProfileGlyph("performance"),
  );
  assert.notEqual(icons.spectrumGlyph("off"), icons.spectrumGlyph("curve"));
  assert.notEqual(icons.effectGlyph("aurora"), icons.effectGlyph("liquid"));
});
