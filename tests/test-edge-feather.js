const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const test = require("node:test");
const vm = require("node:vm");

const source = fs.readFileSync(
  path.join(__dirname, "../modules/desktop/hyprland/shell/qml/EdgeFeather.js"),
  "utf8",
);
const { gradientStops } = vm.runInNewContext(source + "\n({ gradientStops })");

test("feather fades smoothly on both edges across narrow and wide viewports", () => {
  for (const extent of [24, 80, 128, 720, 1600]) {
    const stops = gradientStops(extent, 40);
    assert.deepEqual(Array.from(stops[0]), [0, 0]);
    assert.deepEqual(Array.from(stops.at(-1)), [1, 0]);
    assert.ok(
      stops.every(
        ([x, alpha], index) =>
          x >= 0 &&
          x <= 1 &&
          alpha >= 0 &&
          alpha <= 1 &&
          (!index || x > stops[index - 1][0]),
      ),
    );
    const fraction = Math.min(0.5, 40 / extent);
    assert.ok(
      stops.some(
        ([x, alpha]) => Math.abs(x - fraction / 2) < 1e-9 && alpha === 0.5,
      ),
    );
    assert.ok(
      stops.some(([x, alpha]) => Math.abs(x - fraction) < 1e-9 && alpha === 1),
    );
    assert.ok(
      stops.some(
        ([x, alpha]) => Math.abs(x - (1 - fraction)) < 1e-9 && alpha === 1,
      ),
    );
    assert.ok(
      stops.some(
        ([x, alpha]) =>
          Math.abs(x - (1 - fraction / 2)) < 1e-9 && alpha === 0.5,
      ),
    );
  }
});
