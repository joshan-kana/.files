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
  assert.match(
    settings,
    /suffix === "%" \? 100 : key === "spectrumDensity" \? appearance\.wallpaperSpectrumBaseDensity : 1/,
  );
  assert.match(settings, /value.toFixed\(entry.suffix === "×" \? 2 : 1\)/);
});

test("audio timings correspond to real e-folding durations in milliseconds", () => {
  const timing = vm.runInNewContext(
    read("AudioTiming.js").replace(/^\.pragma library\s*/m, "") +
      "\n({ spectrumBassAttackRate, spectrumBassReleaseRate, spectrumHighAttackRate, spectrumHighReleaseRate, beatAttackRate, beatReleaseRate, milliseconds, multiplier })",
  );
  assert.equal(timing.spectrumHighAttackRate, 120);
  assert.equal(timing.spectrumHighReleaseRate, 45);
  assert.ok(Math.abs(timing.beatReleaseRate + Math.log(0.52) * 15) < 1e-9);
  assert.equal(timing.beatAttackRate, 70);
  for (const rate of [
    timing.spectrumHighAttackRate,
    timing.spectrumHighReleaseRate,
    timing.beatAttackRate,
    timing.beatReleaseRate,
  ]) {
    for (const factor of [0.4, 0.75, 1, 1.5, 2.5]) {
      const duration = timing.milliseconds(rate, factor);
      assert.ok(duration > 0);
      assert.ok(Math.abs(timing.multiplier(rate, duration) - factor) < 1e-9);
    }
  }
  const native = fs.readFileSync(
    path.join(qml, "../visuals/plugin.cpp"),
    "utf8",
  );
  const spectrum = read("SpectrumState.qml");
  for (const [band, rate] of [
    ["BassAttack", 320],
    ["BassRelease", 110],
    ["HighAttack", 120],
    ["HighRelease", 45],
  ]) {
    assert.match(native, new RegExp("delta \\* " + rate + " \\*"));
    assert.ok(spectrum.includes("AudioTiming.spectrum" + band + "Rate"));
  }
  const reactive = read("MusicReactiveState.qml");
  assert.match(reactive, /AudioTiming\.beatAttackRate \* attackMultiplier/);
  assert.match(reactive, /AudioTiming\.beatReleaseRate \* releaseMultiplier/);
  assert.match(
    reactive,
    /beatPulse \+= \(onset - beatPulse\) \* \(1 - Math\.exp/,
  );
  const settings = read("SettingsDetail.qml");
  const appearance = read("AppearancePreferences.qml");
  const atmosphere = read("WallpaperAtmosphere.qml");
  for (const field of [
    "spectrumAttack",
    "spectrumRelease",
    "musicReactiveAttack",
    "musicReactiveRelease",
  ])
    assert.ok(settings.includes('case "' + field + '":'));
  assert.match(
    settings,
    /AudioTiming\.milliseconds\(timingRate\(key\), appearance\[key\]\)/,
  );
  assert.match(settings, /AudioTiming\.multiplier\(timingRate\(key\), value\)/);
  assert.match(appearance, /suffix: rate > 0 \? " ms"/);
  assert.match(appearance, /title: "Attack time"/);
  assert.match(appearance, /key: "musicReactiveRelease"[\s\S]*?suffix: " ms"/);
  assert.match(atmosphere, /title: "Attack time"/);
  assert.match(atmosphere, /AudioTiming\.milliseconds\(modelData\.timingRate/);
  assert.match(
    atmosphere,
    /AudioTiming\.multiplier\(modelData\.timingRate, next\)/,
  );
});

test("strength, sample counts, opacity and animation speed retain their actual units", () => {
  const appearance = read("AppearancePreferences.qml");
  const atmosphere = read("WallpaperAtmosphere.qml");
  assert.match(
    appearance,
    /suffix: rate > 0 \? " ms" : density \? " bars" : opacity \? "%" : "×"/,
  );
  assert.match(
    appearance,
    /step: rate > 0 \? 1 : density \? 4 : opacity \? 5 : 0\.05/,
  );
  assert.match(
    appearance,
    /key: "musicReactiveAttack"[\s\S]*?title: "Attack time"[\s\S]*?suffix: " ms"/,
  );
  assert.match(appearance, /key: "musicReactiveSmoothing"[\s\S]*?suffix: "%"/);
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
  assert.match(
    appearance,
    /suffix: rate > 0 \? " ms" : density \? " bars" : opacity \? "%" : "×"/,
  );
  assert.match(
    settings,
    /suffix === "%" \? 100 : key === "spectrumDensity" \? appearance\.wallpaperSpectrumBaseDensity : 1/,
  );
  assert.match(
    appearance,
    /readonly property int wallpaperSpectrumBaseDensity: 64/,
  );
  assert.match(appearance, /density \? wallpaperSpectrumBaseDensity : 1/);
  assert.match(
    settings,
    /appearance\.setVisualParameter\(key, timingRate\(key\) > 0 \? AudioTiming\.multiplier\(timingRate\(key\), value\) : value \/ displayScale\(key\)\)/,
  );
  assert.match(
    read("SpectrumVisualizer.qml"),
    /spectrum\.appearance\.wallpaperSpectrumBaseDensity/,
  );
  const bounds = fs.readFileSync(path.join(qml, "../default.nix"), "utf8");
  assert.match(bounds, /spectrumDensity = \{\s*min = 0\.375;\s*max = 1\.5;/);
  assert.equal(64 * 0.375, 24);
  assert.equal(64 * 1.5, 96);
});
