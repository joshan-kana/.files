const assert = require("node:assert/strict");
const { test } = require("node:test");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const qml = path.join(__dirname, "../modules/desktop/hyprland/shell/qml");
const source = fs.readFileSync(path.join(qml, "Lyrics.js"), "utf8");
const { currentIndex, progress, recordingKey, trackOffset } =
  vm.runInNewContext(
    source + "\n({currentIndex,progress,recordingKey,trackOffset})",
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

test("per-recording timing corrections never affect another song or player", () => {
  const one = recordingKey("First Track", "Singer", "Album", 180.2);
  const sameOnAnotherPlayer = recordingKey(
    "FIRST TRACK",
    "singer",
    "album",
    180.2,
  );
  const live = recordingKey("First Track", "Singer", "Album", 197);
  const another = recordingKey("Second Track", "Singer", "Album", 180.2);
  assert.equal(one, sameOnAnotherPlayer);
  assert.notEqual(one, live);
  assert.notEqual(one, another);
  assert.equal(trackOffset({ [one]: -2100 }, one), -2100);
  assert.equal(trackOffset({ [one]: -2100 }, another), 0);
  assert.equal(trackOffset({ [one]: -2100 }, live), 0);
  assert.equal(trackOffset({}, one), 0);
  assert.equal(trackOffset({ [one]: "bad" }, one), 0);
});
