const assert = require("node:assert/strict");
const { test } = require("node:test");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const qml = path.join(__dirname, "../modules/desktop/hyprland/shell/qml");

// Exercise the actual QML JavaScript handlers with injected runtime state.
function functionFromQml(file, name, parameters, context) {
  const source = fs.readFileSync(path.join(qml, file), "utf8");
  const declaration = source.indexOf("function " + name + "(");
  assert.notEqual(declaration, -1, file + " must implement " + name);
  const opening = source.indexOf("{", declaration);
  let depth = 0;
  let closing = -1;
  for (let index = opening; index < source.length; index++) {
    if (source[index] === "{") depth++;
    if (source[index] === "}" && --depth === 0) {
      closing = index;
      break;
    }
  }
  assert.notEqual(closing, -1, file + "." + name + " must be complete");
  return vm.runInNewContext(
    "(function (" +
      parameters.join(", ") +
      ") " +
      source.slice(opening, closing + 1) +
      ")",
    context,
  );
}

function sourcePicker() {
  const state = {
    expanded: false,
    selectedIndex: 0,
    choices: [{ id: 0 }, { id: 21 }, { id: 36 }],
    selectedRecording: null,
    fetches: 0,
    Qt: { NoModifier: 0 },
    runtime: {
      shellMatchesHint: (action, key, modifiers) =>
        action === "LyricsDetail.sources" && key === "s" && modifiers === 0,
      shellKeyCode: (_scope, name) =>
        ({ Escape: "Escape", Return: "Enter", Enter: "Enter" })[name],
      shellNavigates: (_scope, direction, key, _mode, modifiers) =>
        modifiers === 0 &&
        key === (direction === "up" ? "ArrowUp" : "ArrowDown"),
    },
  };
  state.closePicker = () => {
    if (!state.expanded) return false;
    state.expanded = false;
    return true;
  };
  state.choose = (index) => {
    state.selectedRecording = state.choices[index].id;
    state.expanded = false;
  };
  state.sourceAction = {
    trigger() {
      state.expanded = !state.expanded;
      if (state.expanded) state.fetches++;
    },
  };
  state.handleKey = functionFromQml(
    "LyricsSources.qml",
    "handleKey",
    ["key", "modifiers", "autoRepeat"],
    state,
  );
  return state;
}

test("recording chooser owns input until it closes", () => {
  const picker = sourcePicker();
  let backingAdjustments = 0;
  const dispatch = (key, modifiers = 0, repeat = false) => {
    if (!picker.handleKey(key, modifiers, repeat)) backingAdjustments++;
  };
  dispatch("h");
  assert.equal(backingAdjustments, 1);
  dispatch("s");
  assert.equal(picker.expanded, true);
  assert.equal(picker.fetches, 1);

  for (const key of ["h", "l", "r", "Tab", "x"]) dispatch(key);
  dispatch("r", 1);
  assert.equal(backingAdjustments, 1);
  assert.equal(picker.expanded, true);

  dispatch("ArrowDown");
  assert.equal(picker.selectedIndex, 1);
  dispatch("ArrowDown");
  assert.equal(picker.selectedIndex, 2);
  dispatch("Enter");
  assert.equal(picker.selectedRecording, 36);
  assert.equal(picker.expanded, false);
  dispatch("l");
  assert.equal(backingAdjustments, 2);
});

test("recording chooser key-down activation and Escape are non-repeating", () => {
  const picker = sourcePicker();
  assert.equal(picker.handleKey("s", 0, true), true);
  assert.equal(picker.expanded, false);
  assert.equal(picker.handleKey("s", 0, false), true);
  assert.equal(picker.expanded, true);
  assert.equal(picker.handleKey("Escape", 0, false), true);
  assert.equal(picker.expanded, false);
  assert.equal(picker.handleKey("s", 0, false), true);
  assert.equal(picker.handleKey("s", 0, false), true);
  assert.equal(picker.expanded, false);
  assert.equal(picker.handleKey("Escape", 0, false), false);
});

function timingControls() {
  const recordingKey = vm.runInNewContext(
    fs.readFileSync(path.join(qml, "Lyrics.js"), "utf8") + "\nrecordingKey",
  );
  const first = recordingKey("Example recording", "Artist", "Album", 193);
  const second = recordingKey("Another recording", "Artist", "Album", 214);
  const state = {
    kind: "lyrics",
    selectedIndex: 0,
    parameters: [
      { key: "lyricsTrackOffsets" },
      { key: "lyricsTimingOffsetMs" },
    ],
    currentKey: first,
    offsets: {},
    global: 0,
    globalOverridden: false,
  };
  const preferences = {
    lyricsParameters: [],
    get lyricsTimingOffsetMs() {
      return state.global;
    },
    setLyricsParameter(key, milliseconds) {
      assert.equal(key, "lyricsTimingOffsetMs");
      state.global = milliseconds;
      state.globalOverridden = true;
    },
    hasOverride(key) {
      return key === "lyricsTimingOffsetMs" && state.globalOverridden;
    },
    clearOverride(key) {
      assert.equal(key, "lyricsTimingOffsetMs");
      state.global = 0;
      state.globalOverridden = false;
    },
    setLyricsTrackOffset(recording, milliseconds) {
      if (!recording) return;
      if (milliseconds === 0) delete state.offsets[recording];
      else state.offsets[recording] = milliseconds;
    },
  };
  const media = { available: true };
  const lyrics = {
    media,
    get recordingKey() {
      return state.currentKey;
    },
    get trackOffsetMs() {
      return state.offsets[state.currentKey] || 0;
    },
    get hasTimingOverride() {
      return Object.hasOwn(state.offsets, state.currentKey);
    },
    resetTimingOffset() {
      preferences.setLyricsTrackOffset(state.currentKey, 0);
    },
  };
  const context = {
    get kind() {
      return state.kind;
    },
    get selectedIndex() {
      return state.selectedIndex;
    },
    get parameters() {
      return state.parameters;
    },
    appearance: preferences,
    lyrics,
    displayScale: () => 1,
    nightLight: {},
    screenTuning: false,
  };
  for (const [name, parameters] of [
    ["currentValue", ["key"]],
    ["setValue", ["key", "value"]],
    ["parameterOverridden", ["key"]],
    ["resetParameter", []],
  ]) {
    context[name] = functionFromQml(
      "SettingsDetail.qml",
      name,
      parameters,
      context,
    );
  }
  return { state, first, second, media, lyrics, context };
}

test("recording and global timing edits persist and reset independently", () => {
  const { state, first, second, context, media, lyrics } = timingControls();

  context.setValue("lyricsTrackOffsets", 275);
  assert.equal(state.offsets[first], 275);
  assert.equal(context.currentValue("lyricsTrackOffsets"), 275);
  assert.equal(context.parameterOverridden("lyricsTrackOffsets"), true);
  context.setValue("lyricsTimingOffsetMs", -400);
  assert.equal(state.global, -400);
  assert.equal(context.currentValue("lyricsTimingOffsetMs"), -400);

  state.currentKey = second;
  assert.equal(context.currentValue("lyricsTrackOffsets"), 0);
  context.setValue("lyricsTrackOffsets", 700);
  assert.equal(state.offsets[first], 275);
  assert.equal(state.offsets[second], 700);

  state.selectedIndex = 0;
  context.resetParameter();
  assert.equal(context.currentValue("lyricsTrackOffsets"), 0);
  assert.equal(state.offsets[first], 275);
  assert.equal(state.global, -400);

  state.selectedIndex = 1;
  context.resetParameter();
  assert.equal(state.global, 0);
  assert.equal(state.globalOverridden, false);
  assert.equal(state.offsets[first], 275);

  media.available = false;
  context.setValue("lyricsTrackOffsets", -300);
  assert.equal(context.currentValue("lyricsTrackOffsets"), 0);
  assert.equal(Object.hasOwn(state.offsets, second), false);
  state.currentKey = first;
  assert.equal(lyrics.trackOffsetMs, 275);
});
