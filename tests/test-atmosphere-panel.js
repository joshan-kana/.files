const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const source = fs.readFileSync(
  path.join(
    __dirname,
    "../modules/desktop/hyprland/shell/qml/WallpaperAtmosphere.qml",
  ),
  "utf8",
);

test("preview preloads asynchronously and stays instantiated across openings", () => {
  const preview = source.match(
    /Loader \{[\s\S]*?sourceComponent: AtmosphereEffect \{/,
  );
  assert.ok(preview);
  assert.match(preview[0], /asynchronous: true/);
  assert.match(preview[0], /active: true/);
  assert.doesNotMatch(preview[0], /active: panel\.open/);
});

test("control-local horizontal shortcut does not repeat in atmosphere footer", () => {
  assert.match(
    source,
    /adjustShortcut: panel\.runtime\.shellHint\("WallpaperAtmosphere\.adjust"\)/,
  );
  const footer = source.slice(source.lastIndexOf("    KeyHintStrip {"));
  assert.match(footer, /WallpaperAtmosphere\.select/);
  assert.doesNotMatch(footer, /WallpaperAtmosphere\.adjust/);
});

test("closing the wallpaper detail does not retain a nested audio editor", () => {
  const wallpaper = fs.readFileSync(
    path.join(
      __dirname,
      "../modules/desktop/hyprland/shell/qml/WallpaperPanel.qml",
    ),
    "utf8",
  );
  assert.match(
    wallpaper,
    /function closeView\(\): void \{\s*atmosphereLayout\.audioDetailsOpen = false;\s*open = false;/,
  );
});
