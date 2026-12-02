const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const root = path.join(__dirname, "../modules/desktop/hyprland/shell/qml");
const read = (file) => fs.readFileSync(path.join(root, file), "utf8");
const f = vm.runInNewContext(
  read("SceneProfiles.js") +
    "\n({ appearanceKeys, validProfile, validLibrary, cleanProfiles, appearanceValues })",
);

function profile(name = "Focus") {
  return {
    name,
    appearance: Object.fromEntries(
      f.appearanceKeys.map((key) => [
        key,
        key === "atmosphereMode"
          ? "aurora"
          : key === "screenEffectsEnabled"
            ? Object.fromEntries(
                ["vhs", "crt", "glitch", "monochrome"].map((k) => [k, false]),
              )
            : false,
      ]),
    ),
    animations: false,
    silent: true,
    presentation: false,
  };
}

test("scene snapshots preserve false values and reject invalid or duplicate definitions", () => {
  const valid = profile();
  assert.equal(f.validProfile(valid), true);
  assert.equal(f.validProfile({ ...valid, animations: null }), false);
  assert.equal(f.validProfile({ ...valid, name: " " }), false);
  assert.equal(
    f.cleanProfiles([valid, profile(), profile("Ambient")]).length,
    2,
  );
  const values = f.appearanceValues({
    ...valid,
    appearance: {
      ...valid.appearance,
      barVisible: false,
      powerProfile: "performance",
    },
  });
  assert.equal(values.wallpaperSpectrumEnabled, false);
  assert.equal("powerProfile" in values, false);
  assert.equal("barVisible" in values, false);
});

test("old scenes do not override visualisers they never captured", () => {
  const old = profile();
  for (const name of [
    "atmosphereEnabled",
    "atmosphereAudioEnabled",
    "atmosphereBackdrop",
    "atmosphereMode",
    "screenEffectsEnabled",
    "islandVisualizerEnabled",
    "controlsVisualizerEnabled",
    "mediaVisualizerEnabled",
    "wallpaperLyricsEnabled",
  ])
    delete old.appearance[name];
  assert.ok(f.validProfile(old));
  assert.equal("mediaVisualizerEnabled" in f.appearanceValues(old), false);
  assert.equal("atmosphereEnabled" in f.appearanceValues(old), false);
  assert.equal("atmosphereMode" in f.appearanceValues(old), false);
  assert.equal("screenEffectsEnabled" in f.appearanceValues(old), false);
  const next = profile();
  assert.equal(f.appearanceValues(next).mediaVisualizerEnabled, false);
  assert.equal(f.appearanceValues(next).wallpaperLyricsEnabled, false);
  assert.equal(f.appearanceValues(next).atmosphereMode, "aurora");
  assert.equal(f.appearanceValues(next).screenEffectsEnabled.crt, false);
  next.appearance.mediaVisualizerEnabled = "off";
  assert.equal(f.validProfile(next), false);
});

test("historic scene effects are pruned without losing the scene", () => {
  const old = profile("Legacy");
  old.appearance.screenEffectsEnabled.hologram = true;
  old.appearance.screenEffectsEnabled.film = true;
  assert.equal(f.validProfile(old), true);
  const migrated = f.cleanProfiles([old])[0];
  assert.equal(migrated.name, "Legacy");
  assert.deepEqual(
    Object.keys(migrated.appearance.screenEffectsEnabled).sort(),
    ["crt", "glitch", "monochrome", "vhs"],
  );
  assert.equal("film" in f.appearanceValues(old).screenEffectsEnabled, false);
});

test("scene capture accepts a complete effect state merged from sparse preference overrides", () => {
  const saved = profile("From overrides");
  const defaults = {
    vhs: false,
    crt: false,
    glitch: false,
    monochrome: false,
  };
  const sparseOverride = { vhs: true };
  saved.appearance.screenEffectsEnabled = { ...defaults, ...sparseOverride };
  assert.equal(f.validProfile(saved), true);
  assert.equal(f.appearanceValues(saved).screenEffectsEnabled.vhs, true);
  saved.appearance.screenEffectsEnabled = sparseOverride;
  assert.equal(f.validProfile(saved), false);
});

test("scene library validates and persists profile arrays without weakening unrelated preferences", () => {
  const item = profile("Visual focus");
  assert.equal(f.validLibrary({ items: [item] }), true);
  assert.equal(f.validLibrary({ items: [] }), true);
  assert.equal(f.validLibrary({ items: [item, item] }), false);
  assert.equal(
    f.validLibrary({ items: [item, { ...item, animations: "yes" }] }),
    false,
  );
  assert.equal(f.validLibrary({ items: Array(13).fill(item) }), false);
  assert.equal(f.validLibrary({ items: "not an array" }), false);
  assert.equal(f.validLibrary(null), false);
});
