const assert = require("node:assert/strict");
const { test } = require("node:test");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const dir = path.join(__dirname, "../modules/desktop/hyprland/shell");
const qmlDir = path.join(dir, "qml");
const { execFileSync } = require("node:child_process");
const registry = JSON.parse(
  execFileSync(
    "nix",
    [
      "eval",
      "--impure",
      "--json",
      "--expr",
      "import ./modules/desktop/hyprland/shell/keybindings.nix",
    ],
    { cwd: path.join(__dirname, ".."), encoding: "utf8" },
  ),
);
const { base, navigation, hints, actions: actionAssignments } = registry;
const Qt = {};
for (const [
  i,
  name,
] of "Escape Return Enter Tab Backtab Backspace Space Delete Up Down Left Right PageUp PageDown Shift Alt Control Meta AltGr Slash Question Minus Underscore Plus Equal BracketLeft BracketRight Comma Period"
  .split(" ")
  .entries())
  Qt[`Key_${name}`] = 0x110000 + i;
Object.assign(Qt, {
  ShiftModifier: 1,
  AltModifier: 2,
  ControlModifier: 4,
  MetaModifier: 8,
});
const f = vm.runInNewContext(
  fs.readFileSync(path.join(qmlDir, "ShellKeybindings.js"), "utf8") +
    "\n({assigned,keyCode,navigates,navigationHint,modifier,hint,sequence,matchesHint,matchesChord,numberIndex,numberHint,widgetChoiceIndex,widgetChoiceHint})",
);
const files = fs.readdirSync(qmlDir).filter((name) => name.endsWith(".qml"));

test("one declarative registry owns every local shortcut and its visible hint", () => {
  assert.ok(Object.keys(base).length > 0);
  assert.ok(Object.keys(hints).length > 0);
  for (const name of files) {
    const s = fs.readFileSync(path.join(qmlDir, name), "utf8");
    assert.doesNotMatch(
      s,
      /\b(?:shortcut|toggleShortcut|cancelShortcut|keyHint): "[^"\n]+"/,
      `${name}: literal keycap`,
    );
    assert.doesNotMatch(
      s,
      /\bsequence: "[^"\n]+"/,
      `${name}: literal sequence`,
    );
    for (const m of s.matchAll(
      /\.shell(?:Hint|Sequence|MatchesHint)\("([^"\n]+)"/g,
    ))
      assert.ok(
        hints[m[1]] ||
          actionAssignments[m[1]] ||
          (name === "SessionPanel.qml" && m[1] === "SessionPanel."),
        `${name}: missing action ${m[1]}`,
      );
    for (const m of s.matchAll(/\.shellKeyCode\("([^"\n]+)", "([^"\n]+)"\)/g))
      assert.ok(base[m[2]], `${name}: missing slot ${m[1]}.${m[2]}`);
    for (const m of s.matchAll(/\.shellModifier\("([^"\n]+)", "([^"\n]+)"/g))
      assert.ok(base[m[2]], `${name}: missing modifier ${m[1]}.${m[2]}`);
  }
});

test("model-driven QML actions reference registered shortcuts", () => {
  for (const name of files) {
    const source = fs.readFileSync(path.join(qmlDir, name), "utf8");
    for (const match of source.matchAll(
      /\b(?:action|actionId|detailActionId|binding)\s*:\s*"([A-Z][A-Za-z0-9]+\.[A-Za-z0-9_]+)"/g,
    ))
      assert.ok(
        hints[match[1]] || actionAssignments[match[1]],
        `${name}: undefined model action ${match[1]}`,
      );
  }
});

test("remapping an assigned key updates only that scope's dispatch and hint", () => {
  const original = f.hint(registry, "SystemContent.themes");
  const originalSlot = registry.hints["SystemContent.themes"].template;
  const replacement = original === "Z" ? "X" : "Z";
  const changed = {
    ...registry,
    overrides: { controls: { [originalSlot]: replacement } },
  };
  assert.notEqual(original, f.hint(changed, "SystemContent.themes"));
  assert.equal(f.hint(changed, "SystemContent.themes"), replacement);
  assert.equal(
    f.matchesHint(
      changed,
      "SystemContent.themes",
      replacement.charCodeAt(0),
      0,
      Qt,
    ),
    true,
  );
  assert.equal(
    f.matchesHint(
      changed,
      "SystemContent.themes",
      original.charCodeAt(0),
      0,
      Qt,
    ),
    false,
  );
  assert.equal(
    f.hint(changed, "CalendarContent.today"),
    f.hint(registry, "CalendarContent.today"),
  );
});

test("main and keypad Enter invoke the same explicit confirmation action", () => {
  for (const action of [
    "SessionPanel.confirm",
    "SystemContent.resetConfirm",
    "NotificationContent.confirmClear",
    "BluetoothPanel.confirmForget",
    "RecordingLibrary.confirmDelete",
  ]) {
    assert.equal(
      f.matchesHint(registry, action, Qt.Key_Return, 0, Qt),
      true,
      action,
    );
    assert.equal(
      f.matchesHint(registry, action, Qt.Key_Enter, 0, Qt),
      true,
      action,
    );
    assert.equal(
      f.matchesHint(registry, action, Qt.Key_Enter, Qt.ShiftModifier, Qt),
      false,
      action,
    );
  }
});

test("modifier changes, alternatives and special keys remain consistent", () => {
  const changed = {
    ...registry,
    overrides: {
      controls: { Shift: "ALT", D: "M", X: "Z", T: "B" },
      palette: { Alt: "CTRL" },
      capture: { Slash: "Y" },
    },
  };
  assert.equal(
    f.modifier(changed, "controls", "Shift", Qt.AltModifier, Qt),
    true,
  );
  assert.equal(
    f.modifier(changed, "controls", "Shift", Qt.ShiftModifier, Qt),
    false,
  );
  assert.equal(f.hint(changed, "BluetoothPanel.scan"), "ALT+M");
  assert.equal(
    f.matchesHint(changed, "BluetoothPanel.scan", 77, Qt.AltModifier, Qt),
    true,
  );
  assert.equal(
    f.matchesHint(changed, "BluetoothPanel.scan", 77, Qt.ShiftModifier, Qt),
    false,
  );
  assert.equal(
    f.matchesHint(changed, "BluetoothPanel.scan", 68, Qt.AltModifier, Qt),
    false,
  );
  assert.equal(f.hint(changed, "ThemePanel.cancel"), "Z");
});

test("direction bindings drive both navigation and action-owned hints", () => {
  const directions = Object.keys(navigation);
  assert.equal(directions.length, 4);
  const changed = {
    ...registry,
    navigation: Object.fromEntries(
      directions.map((direction, index) => [
        direction,
        ["VWXY"[index], "1234"[index]],
      ]),
    ),
  };

  for (const direction of directions) {
    const [primary, alternative] = changed.navigation[direction];
    const primaryKey = f.keyCode(changed, "controls", primary, Qt);
    const alternateKey = f.keyCode(changed, "controls", alternative, Qt);
    assert.equal(
      f.navigates(changed, "controls", direction, primaryKey, Qt),
      true,
    );
    assert.equal(
      f.navigates(changed, "controls", direction, alternateKey, Qt),
      true,
    );
    assert.equal(
      f.navigates(changed, "controls", direction, primaryKey, Qt, "arrows"),
      false,
    );
    assert.equal(
      f.navigates(changed, "controls", direction, alternateKey, Qt, "primary"),
      false,
    );
  }

  const directionalHints = Object.entries(hints).filter(([, entry]) =>
    /NAV_(?:HORIZONTAL|VERTICAL|ALL)/.test(entry.template),
  );
  assert.ok(directionalHints.length > 0);
  for (const [action, { scope, template }] of directionalHints) {
    const original = f.hint(registry, action);
    const changedHint = f.hint(changed, action);
    assert.notEqual(changedHint, original, action);
    for (const [, token] of [
      ...template.matchAll(
        /(NAV_(?:HORIZONTAL|VERTICAL|ALL)(?:_PRIMARY)?(?:_ARROWS)?(?:_SHIFT)?)/g,
      ),
    ])
      assert.ok(
        changedHint.includes(f.navigationHint(changed, scope, token)),
        action,
      );
  }
});

test("numbered actions use the assigned key for each index, not a contiguous keycode range", () => {
  assert.equal(f.numberIndex(registry, "activity", 49, 9, Qt), 0);
  assert.equal(f.numberIndex(registry, "activity", 57, 9, Qt), 8);
  const remapped = { ...registry, overrides: { activity: { 1: "9", 9: "1" } } };
  assert.equal(f.numberIndex(remapped, "activity", 49, 9, Qt), 8);
  assert.equal(f.numberIndex(remapped, "activity", 57, 9, Qt), 0);
  assert.equal(f.numberHint(remapped, "activity", 0), "9");
  assert.equal(f.numberHint(remapped, "activity", 8), "1");
});

test("semantic action bindings change their handler and hint without changing a shared slot", () => {
  assert.ok(Object.keys(actionAssignments).length >= 4);
  const custom = {
    ...registry,
    actions: { ...registry.actions, "SystemContent.frame": "ALT+Z" },
  };
  assert.equal(f.hint(custom, "SystemContent.frame"), "ALT+Z");
  assert.equal(
    f.hint(custom, "SystemContent.idleInhibited"),
    f.hint(registry, "SystemContent.idleInhibited"),
  );
  assert.equal(f.keyCode(custom, "controls", "S", Qt), 83);
  assert.equal(
    f.matchesHint(custom, "SystemContent.frame", 90, Qt.AltModifier, Qt),
    true,
  );
  assert.equal(
    f.matchesHint(custom, "SystemContent.frame", 83, Qt.ShiftModifier, Qt),
    false,
  );
  assert.equal(
    f.matchesHint(custom, "SystemContent.frame", 90, Qt.ShiftModifier, Qt),
    false,
  );
});

test("compact detail open actions follow remapped keys in labels and dispatch", () => {
  for (const action of ["AudioMixerContent.open", "ControlsMediaCard.open"]) {
    assert.ok(f.hint(registry, action), `${action} must be assigned`);
    const rebound = {
      ...registry,
      actions: { ...actionAssignments, [action]: "ALT+Y" },
    };
    assert.equal(f.hint(rebound, action), "ALT+Y");
    assert.equal(f.matchesHint(rebound, action, 89, Qt.AltModifier, Qt), true);
    assert.equal(f.matchesHint(rebound, action, 89, 0, Qt), false);
  }
});

test("named-key and directional action hints dispatch the same assigned key", () => {
  assert.equal(
    f.matchesHint(registry, "DisplaySettings.apply", Qt.Key_Return, 0, Qt),
    true,
  );
  assert.equal(
    f.matchesHint(
      registry,
      "DisplaySettings.apply",
      Qt.Key_Return,
      Qt.ShiftModifier,
      Qt,
    ),
    false,
  );
  assert.equal(
    f.matchesHint(
      registry,
      "AudioMixerContent.balanceLeft",
      72,
      Qt.ShiftModifier,
      Qt,
    ),
    true,
  );
  assert.equal(
    f.matchesHint(registry, "AudioMixerContent.balanceLeft", 72, 0, Qt),
    false,
  );
  const changed = { ...registry, overrides: { controls: { Return: "Z" } } };
  assert.equal(f.hint(changed, "DisplaySettings.apply"), "Z");
  assert.equal(
    f.matchesHint(changed, "DisplaySettings.apply", 90, 0, Qt),
    true,
  );
});

test("hybrid media transport keeps space and punctuation in both scopes", () => {
  for (const [action, key, code] of [
    ["play", "SPACE", Qt.Key_Space],
    ["previous", ",", Qt.Key_Comma],
    ["next", ".", Qt.Key_Period],
  ]) {
    for (const suffix of ["", "Compact"]) {
      const name = "MediaTransport." + action + suffix;
      assert.equal(f.hint(registry, name), key);
      assert.equal(f.matchesHint(registry, name, code, 0, Qt), true);
      assert.equal(
        f.matchesHint(registry, name, code, Qt.ShiftModifier, Qt),
        false,
      );
    }
  }
  const changed = {
    ...registry,
    overrides: { controls: { Comma: "G" }, media: { Period: "T" } },
  };
  assert.equal(f.hint(changed, "MediaTransport.previousCompact"), "G");
  assert.equal(
    f.matchesHint(changed, "MediaTransport.previousCompact", 71, 0, Qt),
    true,
  );
  assert.equal(f.hint(changed, "MediaTransport.next"), "T");
  assert.equal(f.matchesHint(changed, "MediaTransport.next", 84, 0, Qt), true);
  // A legal reassignment must change both the keyhint and dispatch.
  for (const [template, code, modifiers] of [
    ["=", Qt.Key_Equal, 0],
    ["+", Qt.Key_Plus, Qt.ShiftModifier],
    ["/", Qt.Key_Slash, 0],
    ["[", Qt.Key_BracketLeft, 0],
    ["SHIFT+G", 71, Qt.ShiftModifier],
  ]) {
    const action = "MediaContent.longer";
    const reassigned = {
      ...registry,
      hints: { ...hints, [action]: { ...hints[action], template } },
    };
    assert.equal(f.hint(reassigned, action), template);
    assert.equal(f.matchesHint(reassigned, action, code, modifiers, Qt), true);
    assert.equal(
      f.matchesHint(reassigned, action, code, modifiers | Qt.AltModifier, Qt),
      false,
    );
    if (template === "+")
      assert.equal(
        f.matchesHint(reassigned, action, Qt.Key_Equal, Qt.ShiftModifier, Qt),
        true,
      );
    const explicit = {
      ...registry,
      actions: { ...actionAssignments, [action]: template },
    };
    assert.equal(f.matchesHint(explicit, action, code, modifiers, Qt), true);
  }

  assert.equal(
    f.matchesHint(registry, "MediaContent.shorter", Qt.Key_Minus, 0, Qt),
    true,
  );
});

test("Controls uses only compact transport while Now Playing retains seeking", () => {
  for (const removed of [
    "MediaTransport.backCompact",
    "MediaTransport.forwardCompact",
    "ControlsMediaCard.shuffle",
    "ControlsMediaCard.repeat",
  ]) {
    assert.equal(
      hints[removed],
      undefined,
      removed + " has no Controls action",
    );
  }
  const changed = {
    ...registry,
    overrides: { media: { H: "C" } },
  };
  assert.equal(f.matchesHint(changed, "MediaTransport.back", 67, 0, Qt), true);
  assert.equal(
    f.matchesHint(changed, "MediaTransport.backArrow", Qt.Key_Left, 0, Qt),
    true,
  );
});

test("single chord resolution handles shifted symbols and Qt Backtab without interpreting display legends", () => {
  const action = "MediaContent.longer";
  const binding = (template, overrides = {}) => ({
    ...registry,
    overrides: { media: overrides },
    hints: { ...hints, [action]: { scope: "media", template } },
  });
  const shift = Qt.ShiftModifier;
  for (const [template, key, modifiers, expected] of [
    ["SHIFT+TAB", Qt.Key_Backtab, shift, true],
    ["SHIFT+TAB", Qt.Key_Backtab, 0, true],
    ["SHIFT+TAB", Qt.Key_Tab, 0, false],
    ["?", Qt.Key_Question, shift, true],
    ["?", Qt.Key_Slash, shift, true],
    ["?", Qt.Key_Slash, 0, false],
    ["SHIFT++", Qt.Key_Plus, 0, false],
    ["SHIFT++", Qt.Key_Plus, shift, true],
    ["SHIFT++", Qt.Key_Equal, shift, true],
    ["_", Qt.Key_Minus, shift, true],
    ["=", Qt.Key_Equal, shift, false],
    ["A / B", 65, 0, false],
  ]) {
    assert.equal(
      f.matchesHint(binding(template), action, key, modifiers, Qt),
      expected,
      template,
    );
  }
  const remapped = binding("SHIFT+/", { Slash: "G", Shift: "ALT" });
  assert.equal(f.hint(remapped, action), "ALT+G");
  assert.equal(f.matchesHint(remapped, action, 71, Qt.AltModifier, Qt), true);
  assert.equal(f.matchesHint(remapped, action, Qt.Key_Slash, shift, Qt), false);
});

test("US printable keys and shifted glyph events use exact physical modifiers", () => {
  for (const [binding, base, shifted] of [
    ["SHIFT+1", 49, 33],
    ["SHIFT+;", 59, 58],
    ["SHIFT+'", 39, 34],
    ["SHIFT+[", Qt.Key_BracketLeft, 123],
    ["SHIFT+/", Qt.Key_Slash, Qt.Key_Question],
  ]) {
    assert.equal(
      f.matchesChord(binding, base, Qt.ShiftModifier, Qt),
      true,
      binding + " base",
    );
    assert.equal(
      f.matchesChord(binding, shifted, Qt.ShiftModifier, Qt),
      true,
      binding + " glyph",
    );
    assert.equal(
      f.matchesChord(binding, base, 0, Qt),
      false,
      binding + " unshifted",
    );
    assert.equal(
      f.matchesChord(binding, base, Qt.ShiftModifier | Qt.AltModifier, Qt),
      false,
      binding + " extra modifier",
    );
  }
  assert.equal(f.numberIndex(registry, "overview", 49, 9, Qt, 0), 0);
  assert.equal(
    f.numberIndex(registry, "overview", 49, 9, Qt, Qt.ShiftModifier),
    -1,
  );
  assert.equal(
    f.navigates(registry, "controls", "left", 72, Qt, "all", Qt.ShiftModifier),
    false,
  );
  assert.equal(
    f.navigates(
      registry,
      "controls",
      "left",
      72,
      Qt,
      "all",
      Qt.ControlModifier,
    ),
    false,
  );
  assert.equal(
    f.navigates(
      registry,
      "resize",
      "left",
      72,
      Qt,
      "all",
      Qt.ShiftModifier,
      true,
    ),
    true,
  );
});

test("action-based help follows remaps without becoming an executable shortcut", () => {
  const legend = "SystemContent.legend.fit_fill_reset";
  const action = "WallpaperPanel.fit";
  const changed = {
    ...registry,
    actions: { ...actionAssignments, [action]: "SHIFT+X" },
  };
  assert.equal(f.hint(changed, action), "SHIFT+X");
  assert.match(f.hint(changed, legend), /^SHIFT\+X \/ /);
  assert.equal(f.matchesHint(changed, legend, 88, Qt.ShiftModifier, Qt), false);
  for (const [name, entry] of Object.entries(hints)) {
    if (!entry.actions) continue;
    for (const reference of entry.actions) {
      assert.ok(
        hints[reference] || actionAssignments[reference],
        name + ": " + reference,
      );
      assert.ok(!hints[reference]?.actions, "avoid recursive legends");
    }
  }
  assert.equal(
    f.matchesHint(
      registry,
      "ResizeOverlay.reverse",
      Qt.Key_Shift,
      Qt.ShiftModifier,
      Qt,
    ),
    true,
  );
});

test("configured discrete widget shortcuts and explicit action assignments are executable", () => {
  const parser = vm.runInNewContext(
    fs.readFileSync(path.join(qmlDir, "ShellKeybindings.js"), "utf8") +
      "\n({chord})",
  );
  for (const [action, binding] of Object.entries(actionAssignments))
    assert.ok(parser.chord(binding, Qt), action + " = " + binding);
  const choices = registry.widgetChoices.map((binding) =>
    parser.chord(binding, Qt),
  );
  assert.ok(choices.every(Boolean));
  assert.equal(
    new Set(choices.map((choice) => choice.key + ":" + choice.modifiers)).size,
    choices.length,
  );
});

test("precise editor shortcuts remain distinct from sibling actions", () => {
  const contexts = {
    displays: [
      "DisplaySettings.mode",
      "DisplaySettings.refreshRate",
      "DisplaySettings.editResolution",
      "DisplaySettings.editRefresh",
      "DisplaySettings.scale",
      "DisplaySettings.previousScale",
      "DisplaySettings.editScale",
      "DisplaySettings.editPositionX",
      "DisplaySettings.editPositionY",
      "DisplaySettings.orientation",
      "DisplaySettings.moveLeft",
      "DisplaySettings.moveRight",
      "DisplaySettings.moveUp",
      "DisplaySettings.moveDown",
    ],
    resources: [
      "ResourceDashboard.refresh",
      "ResourceDashboard.interval",
      "ResourceDashboard.history",
      "ResourceDashboard.editInterval",
      "ResourceDashboard.editHistory",
      "ResourceDashboard.processes",
      "ResourceDashboard.sort",
      "ResourceDashboard.defaults",
      "ResourceDashboard.disk",
      "ResourceDashboard.pause",
      "ResourceDashboard.resume",
      "ResourceDashboard.terminate",
      "ResourceDashboard.priority",
    ],
    media: [
      "MediaContent.editSeek",
      "MediaContent.editRate",
      "MediaContent.rateDown",
      "MediaContent.rateUp",
      "MediaContent.shorter",
      "MediaContent.longer",
    ],
    wallpaperSchedule: [
      "WallpaperPolicy.target",
      "WallpaperPolicy.period",
      "WallpaperPolicy.editPeriod",
      "WallpaperPolicy.mode",
    ],
    timedSettings: [
      "SettingsDetail.toggle",
      "SettingsDetail.editDuration",
      "SettingsDetail.reset",
      "SettingsDetail.resetParameter",
    ],
  };
  for (const [context, actions] of Object.entries(contexts)) {
    const seen = new Map();
    for (const action of actions) {
      const key = f.hint(registry, action);
      assert.ok(key, context + ": missing " + action);
      assert.equal(
        seen.get(key),
        undefined,
        context +
          ": " +
          action +
          " collides with " +
          seen.get(key) +
          " at " +
          key,
      );
      seen.set(key, action);
    }
  }
});

test("root Controls actions have unique shortcuts across tiles and shared widgets", () => {
  const qml = fs.readFileSync(path.join(qmlDir, "SystemContent.qml"), "utf8");
  const explicitActions = [
    ...qml.matchAll(
      /\b(?:actionId|detailActionId):\s*"([A-Za-z]+\.[A-Za-z]+)"/g,
    ),
  ].map((match) => match[1]);
  const effectModes = [
    ...qml.matchAll(/ScreenEffectTile\s*\{\s*mode:\s*"([^"]+)"/g),
  ].map((match) => match[1]);
  // Shared media and audio shortcuts are dispatched after dashboard tiles.
  // Check them together so an earlier tile cannot silently shadow a widget.
  const directActions = [
    ...qml
      .split("const dashboardAction = root.findDashboardAction(")[1]
      .matchAll(/root\.runtime\.shellMatchesHint\("([A-Za-z]+\.[A-Za-z]+)"/g),
  ].map((match) => match[1]);
  const actions = new Set([
    ...explicitActions,
    ...effectModes.flatMap((mode) => [
      `SystemContent.${mode}Toggle`,
      `SystemContent.${mode}Details`,
    ]),
    ...directActions,
  ]);
  assert.ok(
    actions.size > 0 && effectModes.length > 0,
    "dashboard actions are discovered from their owners",
  );
  const byChord = new Map();
  for (const action of actions) {
    const shortcut = f.hint(registry, action);
    assert.ok(shortcut, `${action} has a shortcut`);
    assert.equal(
      byChord.get(shortcut),
      undefined,
      `${action} conflicts with ${byChord.get(shortcut) || "another action"} at ${shortcut}`,
    );
    byChord.set(shortcut, action);
  }
});

test("new direct controls have distinct canonical shortcut chords within each active view", () => {
  const groups = [
    [
      "OverviewPanel.all",
      "OverviewPanel.move",
      "OverviewPanel.toggleFloating",
      "OverviewPanel.togglePin",
      "OverviewPanel.toggleGroup",
      "OverviewPanel.groupPrevious",
      "OverviewPanel.groupNext",
      "OverviewPanel.joinGroupLeft",
      "OverviewPanel.joinGroupRight",
      "OverviewPanel.appRules",
      "OverviewPanel.layoutDwindle",
      "OverviewPanel.layoutMaster",
      "OverviewPanel.layoutScrolling",
      "OverviewPanel.layoutMonocle",
      "OverviewPanel.layoutDefault",
    ],
    [
      "DisplaySettings.output",
      "DisplaySettings.refresh",
      "DisplaySettings.native",
      "DisplaySettings.mode",
      "DisplaySettings.refreshRate",
      "DisplaySettings.scale",
      "DisplaySettings.editResolution",
      "DisplaySettings.editRefresh",
      "DisplaySettings.editScale",
      "DisplaySettings.previousScale",
      "DisplaySettings.orientation",
      "DisplaySettings.saveProfile",
      "DisplaySettings.nextProfile",
      "DisplaySettings.previewProfile",
      "DisplaySettings.deleteProfile",
      "DisplaySettings.colorSrgb",
      "DisplaySettings.colorWide",
      "DisplaySettings.colorHdr",
      "DisplaySettings.vrrMode",
      "DisplaySettings.externalBrightnessEdit",
      "DisplaySettings.externalBrightnessDown",
      "DisplaySettings.externalBrightnessUp",
    ],
    [
      "SettingsDetail.toggle",
      "SettingsDetail.reset",
      "SettingsDetail.resetMaster",
    ],
  ];
  for (const actions of groups) {
    const chords = actions.map((action) => {
      const chord = f.hint(registry, action);
      assert.ok(chord, action);
      return chord;
    });
    assert.equal(new Set(chords).size, chords.length, actions.join(", "));
  }
  for (const [id, key] of [
    ["OverviewPanel.groupPrevious", "H"],
    ["OverviewPanel.groupNext", "L"],
    ["OverviewPanel.joinGroupLeft", "J"],
    ["OverviewPanel.joinGroupRight", "K"],
    ["OverviewPanel.layoutDwindle", "D"],
    ["OverviewPanel.layoutMaster", "M"],
    ["OverviewPanel.layoutScrolling", "S"],
    ["OverviewPanel.layoutMonocle", "O"],
    ["OverviewPanel.layoutDefault", "R"],
    ["DisplaySettings.colorSrgb", "C"],
    ["DisplaySettings.colorWide", "W"],
    ["DisplaySettings.colorHdr", "Y"],
    ["DisplaySettings.vrrMode", "R"],
    ["DisplaySettings.externalBrightnessEdit", "B"],
    ["DisplaySettings.externalBrightnessDown", "K"],
    ["DisplaySettings.externalBrightnessUp", "L"],
  ])
    assert.equal(
      f.matchesHint(registry, id, key.charCodeAt(0), Qt.ShiftModifier, Qt),
      true,
      id,
    );
});

test("spacing tile has its own detail action and exact numeric editor, without motion ownership", () => {
  const root = fs.readFileSync(path.join(qmlDir, "SystemContent.qml"), "utf8");
  const detail = fs.readFileSync(
    path.join(qmlDir, "SettingsDetail.qml"),
    "utf8",
  );
  const preferences = fs.readFileSync(
    path.join(qmlDir, "AppearancePreferences.qml"),
    "utf8",
  );
  const source = fs.readFileSync(path.join(dir, "default.nix"), "utf8");
  assert.match(root, /detailActionId: "SystemContent\.spacingDetails"/);
  assert.match(root, /root\.openSetting\("spacing"\)/);
  assert.match(detail, /key: "interfaceSpacingPx"/);
  assert.match(
    detail,
    /onExactValueRequested: next => panel\.setValue\(modelData\.key, next\)/,
  );
  assert.match(detail, /panel\.kind === "spacing"/);
  assert.match(preferences, /setInterfaceSpacingPx\(value: real\)/);
  assert.doesNotMatch(detail, /interfaceDensity/);
  assert.match(source, /interfaceSpacingPx = lib\.mkOption/);
  assert.equal(f.hint(registry, "SystemContent.spacingDetails"), "SHIFT+O");
  assert.equal(
    f.matchesHint(
      registry,
      "SystemContent.spacingDetails",
      "O".charCodeAt(0),
      Qt.ShiftModifier,
      Qt,
    ),
    true,
  );
});
