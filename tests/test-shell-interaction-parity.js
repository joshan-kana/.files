const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const dir = path.join(__dirname, "../modules/desktop/hyprland/shell/qml");
const read = (file) => fs.readFileSync(path.join(dir, file), "utf8");

test("quick switches and cycle controls share real local hover and press feedback", () => {
  const source = read("TileQuickAction.qml");
  assert.match(source, /feedbackParent: action.control/);
  assert.match(source, /showHover: true/);
  assert.match(
    source,
    /cornerRadius: action.switchControl \? action.control.height \/ 2/,
  );
  for (const name of ["QuickSettingChip.qml", "ConnectivityTile.qml"]) {
    const tile = read(name);
    assert.match(tile, /TileQuickAction\s*\{/);
    assert.match(
      tile,
      /manualPress: (?:quickAction.visible && )?quickAction.visualPressed/,
    );
    assert.match(
      tile,
      /manualHover: (?:quickAction.visible && )?quickAction.pointerHovered/,
    );
  }
});

test("shared button text and keyhints follow the visual body deformation", () => {
  const button = read("ShellAction.qml");
  assert.match(button, /Item \{\s*id: visualBody/);
  assert.match(button, /xScale: root.bodyScaleX/);
  assert.match(button, /yScale: root.bodyScaleY/);
  assert.match(button, /KeyHint \{/);
  assert.match(button, /StateLayer \{[\s\S]*?onActivated: root.activated\(\)/);
});

test("sliders smooth keyboard updates without lagging behind a pointer drag", () => {
  const slider = read("ShellSlider.qml");
  assert.match(
    slider,
    /enabled: root.animateValueChanges && root.motion.enabled && !interaction.pressed/,
  );
  assert.match(slider, /SmoothedAnimation \{/);
  assert.match(
    slider,
    /readonly property bool thumbPressed: motion.enabled && \(interaction.pressed \|\| motion.keyboardSlider === root\)/,
  );
  assert.match(slider, /x: root.thumbCenterX - width \/ 2/);
});
