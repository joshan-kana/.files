const assert = require("node:assert/strict");
const { test } = require("node:test");
const fs = require("node:fs");
const path = require("node:path");

const qmlDir = path.join(__dirname, "../modules/desktop/hyprland/shell/qml");
const read = (name) => fs.readFileSync(path.join(qmlDir, name), "utf8");

test("compound tile actions have real hit targets without requiring a key hint", () => {
  const primary = read("TileQuickAction.qml");
  const chip = read("QuickSettingChip.qml");
  const network = read("ConnectivityTile.qml");

  assert.doesNotMatch(primary, /\bvisible:\s*shortcut\.length\s*>\s*0\b/);
  assert.match(chip, /\bvisible:\s*chip\.hasPrimary\s*&&\s*chip\.hasDetails\b/);
  assert.match(network, /\bvisible:\s*tile\.actionId\.length\s*>\s*0\b/);
  assert.match(chip, /if\s*\(hasDetails\s*&&\s*hasPrimary\)/);
  assert.match(
    network,
    /if\s*\(detailActionId\.length\s*>\s*0\s*&&\s*actionId\.length\s*>\s*0\)/,
  );
});

test("switch deformation follows the owning state layer rather than duplicating pointer handlers", () => {
  const component = read("ShellSwitch.qml");
  assert.match(component, /\bproperty bool pressed:\s*false\b/);
  assert.match(component, /\bcontrol\.pressed\s*&&\s*control\.motion\.enabled/);
  assert.doesNotMatch(component, /\b(?:MouseArea|TapHandler|DragHandler)\s*\{/);
  for (const [name, binding] of [
    ["ShellAction.qml", "root.visualPressed"],
    ["QuickSettingChip.qml", "quickAction.visualPressed"],
    ["ConnectivityTile.qml", "quickAction.visualPressed"],
  ]) {
    assert.ok(
      read(name).includes("pressed: " + binding),
      name + ": switch press state must come from the shared action owner",
    );
  }
});

test("passive and interactive readings remain separate", () => {
  const slider = read("ShellSlider.qml");
  const mixer = read("AudioMixerContent.qml");
  const controls = read("SystemContent.qml");
  assert.match(slider, /\bproperty var referencePositions:\s*\[\]/);
  assert.match(mixer, /\breferencePositions:\s*\[0\.5\]/);
  assert.match(controls, /\btitle:\s*"Power"\s+subtitle:/);
  assert.match(controls, /root\.system\.batteryAvailable\s*\?\s*" · "\s*\+/);
  assert.match(
    read("ControlsMediaCard.qml"),
    /\bimplicitHeight:\s*Math\.max\(178,/,
  );
});

test("spectrum surface selection is separate from changing its presentation", () => {
  const spectrum = read("SpectrumDetail.qml");
  assert.match(spectrum, /onActivated:\s*detail\.previewIndex\s*=\s*index/);
  assert.match(
    spectrum,
    /onActivated:\s*if\s*\(detail\.previewSurface\)\s*detail\.appearance\.setSpectrumPresentation/,
  );
  assert.match(
    spectrum,
    /\bsubtitle:\s*\{\s*const mode\s*=\s*detail\.appearance\.spectrumPresentation/,
  );
  assert.match(spectrum, /\bchoices:\s*presentationChoices/);
});

test("the display map selects an output without bypassing staged changes", () => {
  const display = read("DisplaySettings.qml");
  assert.match(display, /\bfunction selectOutput\(name: string\)/);
  assert.match(
    display,
    /if\s*\(!canRefresh\s*\|\|\s*monitors\.length\s*<\s*2\)/,
  );
  assert.match(
    display,
    /onActivated:\s*panel\.selectOutput\(outputShape\.modelData\.name\)/,
  );
  assert.match(
    display,
    /\bStateLayer\s*\{[\s\S]*?\bvisible:\s*panel\.monitors\.length\s*>\s*1\b/,
  );
});

test("wallpaper favourites are an exclusive filter, not an unrelated command", () => {
  const wallpaper = read("WallpaperPanel.qml");
  assert.match(
    wallpaper,
    /id:\s*favouriteFilters[\s\S]*?model:\s*\["All", "Favourites"\]/,
  );
  assert.match(wallpaper, /\bchoices:\s*favouriteFilters/);
  assert.match(
    wallpaper,
    /\bactive:\s*panel\.favoritesOnly\s*===\s*\(index\s*===\s*1\)/,
  );
  assert.match(
    wallpaper,
    /favouriteFilters\.itemAt\(favoritesOnly\s*\?\s*0\s*:\s*1\)/,
  );
});
