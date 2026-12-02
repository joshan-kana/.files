const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const root = path.join(__dirname, "../modules/desktop/hyprland/shell/qml");
const read = (name) => fs.readFileSync(path.join(root, name), "utf8");

test("Escape first releases native Tab focus or selected slider, then follows Back/Close", () => {
  const content = read("SystemContent.qml");
  const frame = read("ShellExpansionHost.qml");
  assert.match(
    content,
    /dashboardFocusActive: !detailsVisible && \(selectedSlider.length > 0 \|\| keyboardFocus.Window.window/,
  );
  assert.match(content, /function ownsKeyboardItem\(item: Item\): bool/);
  assert.match(content, /if \(current === root\)/);
  assert.match(
    content,
    /keyboardFocus.Window.window.activeFocusItem !== keyboardFocus/,
  );
  assert.match(
    frame,
    /context: Qt.WindowShortcut[\s\S]*?dashboardFocusActive[\s\S]*?onActivated: host.systemContent.navigateBack\(\)/,
  );
  assert.match(
    content,
    /function leaveDashboardFocus\(\): bool \{[\s\S]*?selectedSlider = "";[\s\S]*?motion.endKeyboardAdjustment\(\);[\s\S]*?keyboardFocus.forceActiveFocus\(\);/,
  );
  assert.match(content, /else if \(leaveDashboardFocus\(\)\) \{\s*return;/);
  assert.match(
    content,
    /if \(event.key === root.runtime.shellKeyCode\("controls", "Escape"\)\) \{\s*if \(!event.isAutoRepeat\)\s*root.navigateBack\(\);/,
  );
  assert.match(frame, /systemContent.dashboardFocusActive \? "Exit focus"/);
});

test("Tab always retains native traversal outside slider editing", () => {
  const content = read("SystemContent.qml");
  assert.match(
    content,
    /root.sliderNavigationEnabled && root.selectedSlider.length > 0/,
  );
  assert.match(
    content,
    /root.cycleSlider\(event.key === root.runtime.shellKeyCode\("controls", "Backtab"\)/,
  );
});
