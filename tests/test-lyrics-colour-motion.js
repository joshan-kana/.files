const assert = require("node:assert/strict");
const { test } = require("node:test");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const qml = path.join(__dirname, "../modules/desktop/hyprland/shell/qml");
const lyricSource = fs.readFileSync(path.join(qml, "Lyrics.js"), "utf8");
const Lyrics = vm.runInNewContext(
  lyricSource + "\n({ validHexColor, validHighlightColor, wordLift })",
);
test("highlight colour validation accepts exactly one bounded mode and RGB colour", () => {
  const modes = ["neutral", "theme", "custom"];
  for (const mode of modes)
    assert.equal(
      Lyrics.validHighlightColor({ mode, custom: "#12aBCd" }, modes),
      true,
    );
  for (const invalid of [
    null,
    [],
    {},
    { mode: "album", custom: "#112233" },
    { mode: "custom", custom: "#fff" },
    { mode: "custom", custom: "#12345678" },
    { mode: "theme", custom: "rgba(0,0,0,1)" },
    { mode: "theme", custom: "#123456", extra: true },
  ])
    assert.equal(Lyrics.validHighlightColor(invalid, modes), false);
});

test("word lift scales continuously and stays still when disabled or reduced motion", () => {
  for (const amount of [0, 0.5, 1, 2]) {
    assert.equal(Lyrics.wordLift(0, amount * 3, true), 0);
    assert.ok(
      Math.abs(Lyrics.wordLift(0.5, amount * 3, true) + amount * 3) < 1e-10,
    );
    assert.ok(Math.abs(Lyrics.wordLift(1, amount * 3, true)) < 1e-10);
    assert.equal(Lyrics.wordLift(0.5, amount * 3, false), 0);
  }
  assert.equal(Lyrics.wordLift(Number.NaN, 3, true), 0);
  assert.equal(Lyrics.wordLift(0.5, Number.POSITIVE_INFINITY, true), 0);
});
