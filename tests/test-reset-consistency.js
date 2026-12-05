const assert = require("node:assert/strict");
const { test } = require("node:test");
const fs = require("node:fs");
const path = require("node:path");
const qml = (name) =>
  fs.readFileSync(
    path.join(
      __dirname,
      "../modules/desktop/hyprland/shell/qml",
      name + ".qml",
    ),
    "utf8",
  );

test("shared parameter resets remain visible at the declared value, but disabled", () => {
  const source = qml("ParameterCard");
  assert.match(
    source,
    /visible: card\.selectedParameter && card\.resetShortcut\.length > 0/,
  );
  assert.match(source, /enabled: card\.resetAvailable/);
  assert.doesNotMatch(
    source,
    /visible: card\.selectedParameter && card\.resetAvailable/,
  );
});

test("detail-level reset visibility depends on supported scope, not override state", () => {
  const detail = qml("SettingsDetail");
  assert.match(
    detail,
    /readonly property bool hasReset: .*\["alerts", "nightLight", "spacing", "textScale"/,
  );
  assert.match(detail, /readonly property bool canReset:/);
  assert.match(
    detail,
    /id: appearanceReset[\s\S]{0,150}visible: panel\.hasReset\s+enabled: panel\.canReset/,
  );
  assert.match(
    detail,
    /id: resetMasterAction[\s\S]{0,160}enabled: panel\.masterOverridden/,
  );
});

test("global reset observes persistent owners and backend-state, without hiding its tile", () => {
  const actions = qml("Actions");
  const dashboard = qml("SystemContent");
  const store = qml("PreferenceStore");
  assert.match(store, /readonly property bool hasOverrides:/);
  assert.match(
    actions,
    /readonly property bool resetAvailable: localResetAvailable \|\| externalResetAvailable/,
  );
  assert.match(
    actions,
    /availabilityProbe\.exec\(\[runtime\.resetAvailability\]\)/,
  );
  assert.match(
    dashboard,
    /actionId: "SystemContent\.reset"[\s\S]{0,190}enabled: !root\.resetRunning && root\.shellActions\.resetAvailable/,
  );
});

test("feature resets derive available state from the relevant owner", () => {
  for (const [name, expression] of [
    ["VhsPanel", "panel.appearance.settings.hasAnyOverrides"],
    ["ResourceDashboard", "panel.resourceState.preferences.hasOverrides"],
    ["WeatherContent", "panel.weather.preferences.hasOverrides"],
    ["SessionPanel", "panel.system.sessionPreferences.hasOverrides"],
    ["WallpaperPanel", "panel.wallpaperOverridden"],
    [
      "WallpaperAtmosphere",
      "panel.appearance.atmosphereReactiveParameterOverridden",
    ],
    ["OverviewPanel", "overview.workspaceLayouts.overrides"],
    ["NotificationAppSettings", "panel.notificationState.applicationCanReset"],
    ["ScreenshotPicker", "qmlCapturePreferences.hasOverrides"],
    ["LyricsDetail", "lyricsDetail.lyrics.hasTimingOverride"],
  ]) {
    assert.ok(
      qml(name).includes(expression),
      name + " lost its native reset availability",
    );
  }
});

test("atmosphere reset removes an override instead of persisting the baseline", () => {
  const appearance = qml("AppearancePreferences");
  const panel = qml("WallpaperAtmosphere");
  assert.match(appearance, /function resetAtmosphereReactiveParameter\(/);
  assert.match(appearance, /delete updated\[name\]/);
  assert.match(
    panel,
    /onResetRequested: panel\.appearance\.resetAtmosphereReactiveParameter\(modelData\.key\)/,
  );
  assert.doesNotMatch(
    panel,
    /onResetRequested: panel\.appearance\.setAtmosphereReactiveParameter/,
  );
});

test("shared action layers mute disabled controls without removing them", () => {
  assert.match(qml("ShellAction"), /opacity: enabled \? 1 : 0\.42/);
  assert.match(qml("ShellAction"), /disabled: !root\.enabled/);
  assert.match(qml("QuickSettingChip"), /opacity: enabled \? 1 : 0\.42/);
  assert.match(
    qml("QuickSettingChip"),
    /id: primaryAffordance[\s\S]{0,170}opacity: chip\.primaryAvailable \? 1 : 0\.42/,
  );
  assert.match(qml("TileQuickAction"), /disabled: !action\.available/);
  assert.match(qml("ShellSlider"), /opacity: enabled \? 1 : 0\.42/);
});

test("supported unavailable actions keep their layout position", () => {
  const display = qml("DisplaySettings");
  assert.match(
    display,
    /enabled: panel\.externalBrightness\.supported && !panel\.externalBrightnessBusy/,
  );
  assert.doesNotMatch(display, /visible: panel\.externalBrightness\.supported/);
  assert.match(
    qml("MediaContent"),
    /id: raiseAction\s+enabled: content\.media\.canRaise/,
  );
  assert.match(
    qml("ScenePanel"),
    /id: stopAction[\s\S]{0,450}enabled: panel\.scenes\.active/,
  );
  assert.match(
    qml("StatusContent"),
    /enabled: content\.canRevoke && content\.selectedGrant !== null/,
  );
  assert.match(
    qml("NotificationCard"),
    /enabled: card\.notificationState\.applicationSnoozeRemaining\(card\.notification\) === 0/,
  );
});

test("unavailable native display editor never disables the safe Displays detail", () => {
  const source = qml("SystemContent");
  assert.match(
    source,
    /title: "Displays"[\s\S]{0,800}onDetailsRequested: root\.openSetting\("displays"\)/,
  );
  assert.doesNotMatch(
    source,
    /enabled: root\.runtime\.displaySettings\.length > 0/,
  );
});

test("Input Devices uses the Now Playing stepper and scoped compact native controls", () => {
  const source = qml("InputSettings");
  const parameter = qml("InputParameterControl");
  assert.match(source, /id: zoomStepper[\s\S]*?title: "Zoom"/);
  assert.match(
    source,
    /editShortcut: panel\.runtime\.shellHint\("InputSettings\.zoomEdit"\)/,
  );
  assert.match(
    source,
    /onValueCommitted: next => panel\.run\("zoom", \[String\(next\)\]\)/,
  );
  assert.match(
    source,
    /id: zoomResetAction[\s\S]{0,450}enabled: !panel\.busy && panel\.zoomAvailable && panel\.zoom > 1/,
  );
  assert.match(
    source,
    /id: restoreAction[\s\S]{0,450}enabled: !panel\.busy && Object\.keys\(panel\.overrides\)\.length > 0/,
  );
  assert.match(source, /function resetField\(key: string\)/);
  assert.match(source, /title: "Pointer"/);
  assert.match(source, /title: "Keyboard"/);
  assert.match(source, /title: "Touchpad & gestures"/);
  assert.match(parameter, /enabled: control\.resetAvailable && !control\.busy/);
  assert.match(parameter, /enabled: control\.valueAvailable && !control\.busy/);
  assert.match(parameter, /onInteractionFinished: next =>/);
  assert.match(
    parameter,
    /onValueCommitted: next => control\.valueCommitted\(control\.step === 1 \? Math\.round\(next\) : Number\(next\.toFixed\(2\)\)\)/,
  );
  assert.match(source, /zoom \+ delta\)\)\.toFixed\(2\)/);
  assert.doesNotMatch(
    parameter,
    /onValueRequested: next => control\.valueCommitted/,
  );
});
