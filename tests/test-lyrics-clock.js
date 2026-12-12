const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const { test } = require("node:test");

const source = fs.readFileSync(
  path.join(__dirname, "../modules/desktop/hyprland/shell/qml/Lyrics.js"),
  "utf8",
);
const followPosition = vm.runInNewContext(source + "\nfollowPosition");

test("forward and backward seeks immediately adopt the reported position", () => {
  for (const delta of [-1.5, -1, -0.5, 0.5, 1, 1.5]) {
    const target = 20 + delta;
    assert.equal(followPosition(20, target, 20), target);
    assert.equal(
      followPosition(target, target + 1 / 60, target),
      target + 1 / 60,
    );
  }
});

test("a stopped source cannot advance lyrics using elapsed wall time", () => {
  let current = 8;
  for (let frame = 0; frame < 180; frame++) {
    current = followPosition(current, 8, 8);
    assert.equal(current, 8);
  }
});

test("small backward jitter cannot permanently hold the lyric clock", () => {
  assert.equal(followPosition(8.1, 8.04, 8.05), 8.1);
  assert.equal(followPosition(8.1, 8.04, 8.04), 8.04);
});

test("track changes and missing timestamps do not inherit stale clock state", () => {
  assert.equal(followPosition(120, 0.2, NaN), 0.2);
  assert.equal(followPosition(NaN, 3, NaN), 3);
  assert.equal(followPosition(3, NaN, 3), 3);
});
