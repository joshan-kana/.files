const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const qml = path.join(__dirname, "../modules/desktop/hyprland/shell/qml");
const evaluate = (file, names) =>
  vm.runInNewContext(
    fs
      .readFileSync(path.join(qml, file), "utf8")
      .replace(/^\.pragma library\s*/m, "") +
      "\n({" +
      names.join(",") +
      "})",
  );
const effects = evaluate("ScreenEffects.js", ["modes", "parameters"]);
const audio = evaluate("AudioTiming.js", [
  "spectrumBassAttackRate",
  "spectrumBassReleaseRate",
  "spectrumHighAttackRate",
  "spectrumHighReleaseRate",
  "beatAttackRate",
  "beatReleaseRate",
  "milliseconds",
  "multiplier",
]);
const limits = Object.fromEntries(
  ["intensity", "shape", "color", "texture", "lines", "artifacts", "speed"].map(
    (name) => [
      name,
      { min: name === "speed" ? 0.25 : 0, max: name === "speed" ? 2.5 : 1 },
    ],
  ),
);

test("screen-effect controls expose physical display units and valid bounds", () => {
  assert.ok(effects.modes.length > 0);
  assert.equal(new Set(effects.modes).size, effects.modes.length);
  for (const mode of effects.modes) {
    const entries = effects.parameters(mode, limits);
    const names = new Set();
    for (const entry of entries) {
      assert.ok(
        !names.has(entry.name),
        `${mode}: duplicate parameter ${entry.name}`,
      );
      names.add(entry.name);
      assert.ok(
        Number.isFinite(entry.minimum) && Number.isFinite(entry.maximum),
      );
      assert.ok(entry.minimum < entry.maximum);
      assert.ok(entry.step > 0);
      if (entry.name === "speed") {
        assert.equal(entry.suffix, "×");
        assert.equal(entry.minimum, 0.25);
        assert.equal(entry.maximum, 2.5);
      } else {
        assert.equal(entry.suffix, "%");
        assert.equal(entry.minimum, 0);
        assert.equal(entry.maximum, 100);
      }
    }
  }
});

test("audio time controls round-trip between milliseconds and smoothing factors", () => {
  for (const rate of [
    audio.spectrumBassAttackRate,
    audio.spectrumBassReleaseRate,
    audio.spectrumHighAttackRate,
    audio.spectrumHighReleaseRate,
    audio.beatAttackRate,
    audio.beatReleaseRate,
  ]) {
    assert.ok(Number.isFinite(rate) && rate > 0);
    for (const factor of [0.4, 0.75, 1, 1.5, 2.5]) {
      const duration = audio.milliseconds(rate, factor);
      assert.ok(Number.isFinite(duration) && duration > 0);
      assert.ok(Math.abs(audio.multiplier(rate, duration) - factor) < 1e-9);
    }
  }
});
