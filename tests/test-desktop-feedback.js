const { test } = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const qmlDir = path.join(__dirname, "../modules/desktop/hyprland/shell/qml");
const read = (name) => fs.readFileSync(path.join(qmlDir, name), "utf8");
const keyboard = vm.runInNewContext(
  read("KeyboardSemantics.js") + "\n({snapshot,lockState})",
);
const feedback = vm.runInNewContext(
  read("FeedbackSemantics.js") + "\n({symbol,stateLabel})",
);

test("a non-keyboard main device never replaces real keyboard state", () => {
  const data = {
    keyboards: [
      { name: "power-button", main: true, capsLock: false, numLock: false },
      {
        name: "keyboard",
        main: false,
        capsLock: true,
        numLock: false,
        active_keymap: "Layout",
      },
    ],
  };
  const state = keyboard.snapshot(data);
  assert.equal(state.deviceCount, 1);
  assert.equal(state.deviceName, "keyboard");
  assert.equal(state.capsState, "on");
  assert.equal(state.numState, "off");
  assert.equal(state.layoutName, "Layout");
});

test("multiple keyboards do not silently collapse conflicting state to off", () => {
  const state = keyboard.snapshot({
    keyboards: [
      { name: "one", capsLock: true, numLock: false, layout: "Alpha" },
      { name: "two", capsLock: false, numLock: false, layout: "Beta" },
    ],
  });
  assert.equal(state.capsState, "mixed");
  assert.equal(state.numState, "off");
  assert.equal(state.layoutName, "Mixed layouts");
  assert.equal(state.deviceCount, 2);
  assert.equal(
    keyboard.snapshot({ keyboards: [{ name: "power-button", main: true }] }),
    null,
  );
  assert.equal(keyboard.snapshot({ keyboards: null }), null);
});

test("all keyboard states and icons have distinct semantic outcomes", () => {
  assert.deepEqual(["on", "off", "mixed", "unknown"].map(feedback.stateLabel), [
    "ON",
    "OFF",
    "MIXED",
    "UNKNOWN",
  ]);
  assert.notEqual(
    feedback.symbol("keyboard", false, 0, "on"),
    feedback.symbol("keyboard", false, 0, "off"),
  );
  assert.notEqual(
    feedback.symbol("microphone", true, 50),
    feedback.symbol("microphone", false, 50),
  );
  assert.notEqual(
    feedback.symbol("volume", true, 50),
    feedback.symbol("volume", false, 50),
  );
});

test("text actions retain a tonal shape even when their parent is a control surface", () => {
  const action = read("ShellAction.qml");
  const theme = read("Theme.qml");
  assert.match(action, /quietAction \|\| \(switchControl && iconOnly\)/);
  assert.match(action, /: theme\.layer3/);
  assert.match(action, /theme\.blend\(theme\.layer3, activeColor/);
  assert.match(
    theme,
    /readonly property color layer3: blend\(surfaceRaised, outline/,
  );
  const appSettings = read("NotificationAppSettings.qml");
  assert.match(appSettings, /horizontalCompact: true\s+switchControl: true/);
});

test("inactive choices use the same control fill as ordinary buttons", () => {
  const choice = read("ShellChoice.qml");
  const action = read("ShellAction.qml");
  assert.match(
    choice,
    /actionFill: active \? theme\.choiceFill\(activeColor\) : theme\.layer3/,
  );
  assert.match(action, /: theme\.layer3/);
  assert.match(choice, /activeColor: theme\.choiceColor/);
});
