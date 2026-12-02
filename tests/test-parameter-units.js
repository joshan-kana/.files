const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const qml = path.join(__dirname, "../modules/desktop/hyprland/shell/qml");
const read = (file) => fs.readFileSync(path.join(qml, file), "utf8");
const screen = vm.runInNewContext(
  read("ScreenEffects.js") + "\n({ modes, parameters })",
);
const limits = {
  intensity: { min: 0, max: 1 },
  shape: { min: 0, max: 1 },
  color: { min: 0, max: 1 },
  texture: { min: 0, max: 1 },
  lines: { min: 0, max: 1 },
  speed: { min: 0.25, max: 2.5 },
  artifacts: { min: 0, max: 1 },
};

test("retired effects have no controls, descriptors or compositing stages", () => {
  assert.deepEqual([...screen.modes], ["crt", "glitch", "monochrome"]);
  const controls = read("SystemContent.qml");
  assert.doesNotMatch(controls, /mode: "(?:hologram|film)"/);
  for (const mode of ["hologram", "film"])
    assert.equal(
      fs.existsSync(path.join(qml, "../shaders", mode + ".frag")),
      false,
    );
});

test("screen-effect speed is a multiplier while blend strengths are proportions", () => {
  for (const mode of screen.modes) {
    const values = screen.parameters(mode, limits);
    const speed = values.find((entry) => entry.name === "speed");
    if (mode === "monochrome") {
      assert.equal(speed, undefined);
      continue;
    }
    assert.equal(speed.minimum, 0.25);
    assert.equal(speed.maximum, 2.5);
    assert.equal(speed.step, 0.05);
    assert.equal(speed.suffix, "×");
    for (const entry of values.filter((entry) => entry.name !== "speed")) {
      assert.equal(entry.suffix, "%");
      assert.equal(entry.minimum, 0);
      assert.equal(entry.maximum, 100);
    }
  }
});

test("motion exposes real geometry morph milliseconds and stores a multiplier", () => {
  const settings = read("SettingsDetail.qml");
  assert.match(settings, /title: "Morph duration"/);
  assert.match(settings, /suffix: " ms"/);
  assert.match(settings, /Math\.round\(motion\.durationMultiplier \* 240\)/);
  assert.match(settings, /motion\.setDurationMultiplier\(value \/ 240\)/);
  assert.match(settings, /suffix === "%" \? 100 : 1/);
  assert.match(settings, /value.toFixed\(entry.suffix === "×" \? 2 : 1\)/);
});

test("audio response and procedural motion use multiplier readbacks", () => {
  const appearance = read("AppearancePreferences.qml");
  const atmosphere = read("WallpaperAtmosphere.qml");
  assert.match(appearance, /suffix: density \? " bars" : opacity \? "%" : "×"/);
  assert.match(appearance, /step: density \? 4 : opacity \? 5 : 0\.05/);
  assert.match(appearance, /musicReactiveAttack[\s\S]*?suffix: "×"/);
  assert.match(appearance, /musicReactiveSmoothing[\s\S]*?suffix: "%"/);
  assert.match(
    atmosphere,
    /modelData\.key === "speed" \? panel\.style\.speed\.toFixed\(2\) \+ "×"/,
  );
  assert.match(
    atmosphere,
    /modelData\.key === "smoothing"[\s\S]*? \+ "%" : [^\n]* \+ "×"/,
  );
});

test("frequency sample count keeps its physical unit and integer step", () => {
  const appearance = read("AppearancePreferences.qml");
  const settings = read("SettingsDetail.qml");
  assert.match(appearance, /const density = entry.key === "spectrumDensity"/);
  assert.match(appearance, /suffix: density \? " bars" : opacity \? "%" : "×"/);
  assert.match(settings, /suffix === "%" \? 100 : 1/);
});
