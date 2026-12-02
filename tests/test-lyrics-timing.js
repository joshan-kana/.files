const assert = require("node:assert/strict");
const { test } = require("node:test");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const qml = path.join(__dirname, "../modules/desktop/hyprland/shell/qml");
const source = fs.readFileSync(path.join(qml, "Lyrics.js"), "utf8");
const { currentIndex, progress } = vm.runInNewContext(
  source + "\n({currentIndex,progress})",
);

test("line selection follows source timestamps, not the next lyric or estimated word spacing", () => {
  const lines = [{ at: 10 }, { at: 25 }, { at: 37 }];
  assert.equal(currentIndex(lines, 9.999), -1);
  assert.equal(currentIndex(lines, 10), 0);
  assert.equal(currentIndex(lines, 24.999), 0);
  assert.equal(currentIndex(lines, 25), 1);
  assert.equal(currentIndex(lines, 36.999), 1);
  assert.equal(currentIndex(lines, 37), 2);
  assert.equal(currentIndex(lines, 50), 2);
  assert.equal(currentIndex([], 50), -1);
});

test("word highlight respects individual onset, end, and pause boundaries", () => {
  assert.equal(progress(5, 6, 4), 0);
  assert.equal(progress(5, 6, 5.25), 0.25);
  assert.equal(progress(5, 6, 6), 1);
  assert.equal(progress(5, 6, 10), 1);
  assert.equal(progress(7, 7, 6), 0);
  assert.equal(progress(7, 7, 7), 1);
});

test("live lyric timing uses the MPRIS position instead of integrating a second clock", () => {
  const state = fs.readFileSync(path.join(qml, "LyricsState.qml"), "utf8");
  assert.match(
    state,
    /clockPosition = media\.available && media\.player\.positionSupported/,
  );
  assert.match(state, /media\.player\.position : 0/);
  assert.match(state, /onTriggered: root\.syncPosition\(\)/);
  assert.doesNotMatch(state, /clockPosition\s*\+=/);
});

test("the two lyric surfaces share a single row-level shadow", () => {
  const renderer = fs.readFileSync(path.join(qml, "MediaLyrics.qml"), "utf8");
  assert.match(renderer, /import QtQuick\.Effects/);
  assert.equal((renderer.match(/layer\.effect: MultiEffect/g) || []).length, 1);
  assert.match(renderer, /shadowEnabled: true/);
  assert.match(renderer, /layer\.enabled: root\.active && lineRow\.visible/);
  assert.doesNotMatch(
    renderer,
    /visible:.*Math\.abs\(index - root\.currentLine\)/,
  );
  assert.match(
    renderer,
    /onActiveChanged:\s*if \(active\)\s*centerCurrentLine\(\)/,
  );
});
