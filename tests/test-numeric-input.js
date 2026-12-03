const assert = require("node:assert/strict");
const { test } = require("node:test");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const numeric = vm.runInNewContext(
  fs.readFileSync(
    path.join(
      __dirname,
      "../modules/desktop/hyprland/shell/qml/NumericValue.js",
    ),
    "utf8",
  ) + "\n({parse,display})",
);

test("exact numeric entry accepts arbitrary in-range durations, including former non-presets", () => {
  for (const n of [1, 17, 47, 121, 525600]) {
    const result = numeric.parse(String(n), 1, 525600, true);
    assert.equal(result.valid, true);
    assert.equal(result.value, n);
  }
  for (const invalid of [
    "",
    "Infinity",
    "NaN",
    "3.5",
    "0",
    "-1",
    "525601",
    "12m",
    "1e100",
  ]) {
    assert.equal(numeric.parse(invalid, 1, 525600, true).valid, false, invalid);
  }
});

test("display scale and refresh values preserve decimal precision and reject invalid text", () => {
  for (const n of [0.75, 1.2, 1.333, 2.75, 3]) {
    const parsed = numeric.parse(String(n), 0.75, 3, false);
    assert.equal(parsed.valid, true);
    assert.equal(parsed.value, n);
  }
  assert.equal(numeric.parse("59.94", 20, 1000, false).value, 59.94);
  assert.equal(numeric.parse(".5", 0, 1, false).value, 0.5);
  assert.equal(numeric.parse("-120", -32768, 32768, true).value, -120);
  assert.equal(numeric.parse("60Hz", 20, 1000, false).valid, false);
  assert.equal(numeric.parse("1.2345", 0, 3, false).valid, true);
  assert.equal(numeric.display(59.94, false), "59.94");
  assert.equal(numeric.display(47, true), "47");
});
