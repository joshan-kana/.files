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
