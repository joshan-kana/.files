const assert = require("node:assert/strict");
const { test } = require("node:test");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const qml = path.join(__dirname, "../modules/desktop/hyprland/shell/qml");
const source = fs.readFileSync(path.join(qml, "Lyrics.js"), "utf8");
const {
  currentIndex,
  progress,
  recordingKey,
  trackOffset,
  highlightMode,
  lyricOpacity,
  lyricFill,
  selectedRecord,
} = vm.runInNewContext(
  source +
    "\n({currentIndex,progress,recordingKey,trackOffset,highlightMode,lyricOpacity,lyricFill,selectedRecord})",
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

test("missing word timestamps fall back to line highlighting, never fake syllables", () => {
  assert.equal(highlightMode("word", "word", true), "word");
  assert.equal(highlightMode("word", "word", false), "line");
  assert.equal(highlightMode("line", "word", false), "line");
  assert.equal(highlightMode("word", "line", true), "line");
  assert.equal(highlightMode("word", "off", true), "off");
  assert.equal(highlightMode("plain", "word", false), "off");
  assert.equal(lyricFill("line", 1, 5, 2, true), 1);
  assert.equal(lyricFill("off", 1, 5, 2, true), 0);
  assert.equal(lyricFill("word", 1, 5, 2, true), 0.25);
});

test("context retention is symmetric without hiding the active verse", () => {
  assert.equal(lyricOpacity(4, 4, 0, false), 1);
  assert.equal(lyricOpacity(3, 4, 0, false), 0);
  assert.equal(lyricOpacity(5, 4, 1, false), lyricOpacity(3, 4, 1, false));
  assert.equal(lyricOpacity(7, 4, 2, false), 0);
  assert.equal(lyricOpacity(2, 4, 2, false) > 0, true);
  assert.equal(lyricOpacity(8, -1, 2, true), 0.85);
});

test("LRCLIB source overrides follow recording identity only", () => {
  const a = recordingKey("Song", "Artist", "Album", 140);
  const b = recordingKey("Song", "Artist", "Album", 178);
  assert.equal(selectedRecord({ [a]: 123 }, a), 123);
  assert.equal(selectedRecord({ [a]: 123 }, b), 0);
  assert.equal(selectedRecord({ [a]: -1 }, a), 0);
  assert.equal(selectedRecord({ [a]: 1.4 }, a), 0);
  assert.equal(selectedRecord({}, a), 0);
});
