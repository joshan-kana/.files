const assert = require("node:assert/strict");
const { test } = require("node:test");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const dir = path.join(__dirname, "../modules/desktop/hyprland/shell");
const qmlDir = path.join(dir, "qml");
const source = fs.readFileSync(path.join(dir, "keybindings.nix"), "utf8");
const globalSource = fs.readFileSync(
  path.join(dir, "../keybindings.nix"),
  "utf8",
);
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
  assert.ok(Object.keys(base).length > 40);
  assert.ok(Object.keys(hints).length > 200);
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

test("remapping an assigned key changes dispatch and every related hint together", () => {
  assert.equal(f.keyCode(registry, "controls", "Q", Qt), 81);
  assert.equal(f.keyCode(registry, "controls", "Escape", Qt), Qt.Key_Escape);
  assert.equal(
    f.keyCode(registry, "controls", "PageDown", Qt),
    Qt.Key_PageDown,
  );
  assert.equal(f.keyCode(registry, "controls", "Tab", Qt), Qt.Key_Tab);
  assert.equal(f.keyCode(registry, "controls", "Return", Qt), Qt.Key_Return);
  assert.equal(f.hint(registry, "SystemContent.themes"), "Q");
  assert.equal(f.hint(registry, "SessionPanel.lock"), "Q");
  const changed = { ...registry, overrides: { controls: { Q: "Z", H: "M" } } };
  assert.equal(f.keyCode(changed, "controls", "Q", Qt), 90);
  assert.equal(f.hint(changed, "SystemContent.themes"), "Z");
  assert.equal(f.hint(changed, "SessionPanel.lock"), "Z");
  assert.equal(
    f.hint(changed, "ThemePanel.columns"),
    f.hint(registry, "ThemePanel.columns").replace("H/", "M/"),
  );
  assert.equal(f.keyCode(changed, "calendar", "H", Qt), 72);
  assert.equal(
    f.hint(changed, "CalendarContent.days"),
    f.hint(registry, "CalendarContent.days"),
  );
  assert.equal(f.matchesHint(changed, "SessionPanel.lock", 90, 0, Qt), true);
  assert.equal(f.matchesHint(changed, "SessionPanel.lock", 81, 0, Qt), false);
});

test("palette Enter closes and Shift+Enter preserves the open palette", () => {
  assert.equal(f.modifier(registry, "palette", "Shift", 0, Qt), false);
  assert.equal(
    f.modifier(registry, "palette", "Shift", Qt.ShiftModifier, Qt),
    true,
  );
  const palette = fs.readFileSync(
    path.join(qmlDir, "CommandPalette.qml"),
    "utf8",
  );
  const dispatches = palette.match(
    /palette\.launchCurrent\(palette\.runtime\.shellModifier\("palette", "Shift", event\.modifiers\)\)/g,
  );
  assert.equal(
    dispatches?.length,
    2,
    "search and results must both forward a boolean keepOpen",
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
  assert.equal(f.hint(changed, "SystemContent.nightLight"), "T");
  assert.equal(f.hint(changed, "ThemePanel.search"), "/");
  assert.equal(f.hint(changed, "ScreenshotPicker.cancel"), "ESC");
  assert.equal(f.sequence(changed, "CommandPalette.apps"), "Ctrl+2");
  assert.equal(f.hint(registry, "OverviewPanel.workspace"), "1–0");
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

test("shell-local and compositor-global shortcuts have distinct owners", () => {
  const nix = fs.readFileSync(path.join(dir, "default.nix"), "utf8");
  const runtime = fs.readFileSync(
    path.join(qmlDir, "RuntimeConfig.qml"),
    "utf8",
  );
  const global = fs.readFileSync(path.join(dir, "../keybindings.nix"), "utf8");
  assert.match(nix, /shellBindings = import \.\/keybindings\.nix/);
  assert.match(
    nix,
    /keybindings = \(import \.\.\/keybindings\.nix\)\.bindings/,
  );
  assert.match(
    runtime,
    /ShellKeybindings\.keyCode\(shellBindings, scope, slot, Qt\)/,
  );
  assert.match(runtime, /ShellKeybindings\.hint\(shellBindings, action\)/);
  assert.match(global, /id = "status\.inspect"/);
  assert.match(global, /navigation = \{/);
  assert.match(source, /import \.\.\/keybindings\.nix/);
  assert.match(global, /navigationKey = direction:/);
  for (const direction of Object.keys(navigation))
    assert.ok(global.includes('navigationKey "' + direction + '"'));
});

test("numbered actions use the assigned key for each index, not a contiguous keycode range", () => {
  assert.equal(f.numberIndex(registry, "activity", 49, 9, Qt), 0);
  assert.equal(f.numberIndex(registry, "activity", 57, 9, Qt), 8);
  const remapped = { ...registry, overrides: { activity: { 1: "9", 9: "1" } } };
  assert.equal(f.numberIndex(remapped, "activity", 49, 9, Qt), 8);
  assert.equal(f.numberIndex(remapped, "activity", 57, 9, Qt), 0);
  assert.equal(f.numberHint(remapped, "activity", 0), "9");
  assert.equal(f.numberHint(remapped, "activity", 8), "1");
  for (const name of ["OverviewPanel.qml"])
    assert.match(
      fs.readFileSync(path.join(qmlDir, name), "utf8"),
      /shellNumberIndex/,
    );
  assert.match(
    fs.readFileSync(path.join(qmlDir, "NotificationCard.qml"), "utf8"),
    /shellChoiceHint/,
  );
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

test("power, notifications and preset choices use positional shifted letters", () => {
  const detail = fs.readFileSync(
    path.join(qmlDir, "SettingsDetail.qml"),
    "utf8",
  );
  assert.match(detail, /shellChoiceIndex\(key, modifiers, choiceCount\)/);
  assert.match(detail, /shellChoiceHint\(index\)/);
  assert.doesNotMatch(detail, /shellNumber(?:Index|Hint)/);
  assert.equal(f.widgetChoiceHint(registry, 0), "SHIFT+Q");
  assert.equal(f.widgetChoiceIndex(registry, 81, Qt.ShiftModifier, 9, Qt), 0);
  assert.equal(f.widgetChoiceIndex(registry, 81, 0, 9, Qt), -1);
  assert.equal(
    f.widgetChoiceIndex(registry, 81, Qt.ShiftModifier | Qt.AltModifier, 9, Qt),
    -1,
  );
  assert.equal(new Set(registry.widgetChoices).size, 9);
  assert.match(
    fs.readFileSync(path.join(qmlDir, "NotificationContent.qml"), "utf8"),
    /shellChoiceIndex/,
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

test("reactive and spectrum actions have direct positional shortcuts", () => {
  assert.equal(f.hint(registry, "SystemContent.musicReactive"), "4");
  assert.equal(
    f.hint(registry, "SystemContent.musicReactiveDetails"),
    "SHIFT+4",
  );
  assert.equal(
    f.matchesHint(registry, "SystemContent.musicReactive", 52, 0, Qt),
    true,
  );
  assert.equal(
    f.matchesHint(
      registry,
      "SystemContent.musicReactive",
      54,
      Qt.ShiftModifier,
      Qt,
    ),
    false,
  );
  assert.equal(
    f.matchesHint(
      registry,
      "SystemContent.musicReactiveDetails",
      52,
      Qt.ShiftModifier,
      Qt,
    ),
    true,
  );
  assert.equal(
    f.matchesHint(
      registry,
      "SystemContent.musicReactiveDetails",
      36,
      Qt.ShiftModifier,
      Qt,
    ),
    true,
  );
  assert.equal(
    f.matchesHint(registry, "SystemContent.musicReactiveDetails", 54, 0, Qt),
    false,
  );
  assert.equal(f.hint(registry, "SystemContent.spectrumDetails"), "Y");
});

test("lyrics tile uses distinct direct primary and detail shortcuts", () => {
  assert.equal(f.hint(registry, "SystemContent.lyricsToggle"), "5");
  assert.equal(f.hint(registry, "SystemContent.lyricsDetails"), "SHIFT+5");
  assert.equal(
    f.matchesHint(registry, "SystemContent.lyricsToggle", 53, 0, Qt),
    true,
  );
  assert.equal(
    f.matchesHint(
      registry,
      "SystemContent.lyricsToggle",
      53,
      Qt.ShiftModifier,
      Qt,
    ),
    false,
  );
  assert.equal(
    f.matchesHint(
      registry,
      "SystemContent.lyricsDetails",
      53,
      Qt.ShiftModifier,
      Qt,
    ),
    true,
  );
  assert.equal(
    f.matchesHint(registry, "SystemContent.lyricsDetails", 53, 0, Qt),
    false,
  );
  for (const forbidden of ["U", "I", "O", "D"]) {
    assert.notEqual(f.hint(registry, "SystemContent.lyricsToggle"), forbidden);
    assert.notEqual(f.hint(registry, "SystemContent.lyricsDetails"), forbidden);
  }
});
test("lyrics detail controls have scoped, noncolliding shortcuts", () => {
  for (const [action, shortcut] of [
    ["online", "P"],
    ["onlineReset", "SHIFT+P"],
    ["offsetDecrease", "H"],
    ["offsetIncrease", "L"],
    ["offsetReset", "SHIFT+R"],
    ["refresh", "F"],
  ]) {
    assert.equal(f.hint(registry, "LyricsDetail." + action), shortcut);
  }
  assert.equal(f.matchesHint(registry, "LyricsDetail.online", 80, 0, Qt), true);
  assert.equal(
    f.matchesHint(
      registry,
      "LyricsDetail.onlineReset",
      80,
      Qt.ShiftModifier,
      Qt,
    ),
    true,
  );
  assert.equal(
    f.matchesHint(registry, "LyricsDetail.online", 80, Qt.ShiftModifier, Qt),
    false,
  );
});

test("dashboard keys use ordinary positions without collisions or modifier fallthrough", () => {
  const actions = [
    "bar",
    "frame",
    "nightLight",
    "shellGlass",
    "vhsTune",
    "vhsToggle",
    "networkDetails",
    "bluetoothDetails",
    "brightnessFocus",
    "alertsDetails",
    "stayDetails",
    "powerDetails",
    "windowsDetails",
    "glassDetails",
    "nightLightDetails",
    "spectrumDetails",
    "barDetails",
    "frameDetails",
    "motionDetails",
    "alerts",
    "bluetooth",
    "captures",
    "displays",
    "motion",
    "musicReactive",
    "musicReactiveDetails",
    "session",
    "scenes",
    "network",
    "powerProfile",
    "reset",
    "resources",
    "statusInspection",
    "stayAwake",
    "themes",
    "wallpaper",
    "windowTransparency",
    ...["crt", "glitch", "monochrome"].flatMap((mode) => [
      mode + "Toggle",
      mode + "Details",
    ]),
  ]
    .map((name) => "SystemContent." + name)
    .concat([
      "AudioMixerContent.open",
      "AudioDeviceControl.chooser",
      "AudioDeviceControl.mute",
      "AudioDeviceControl.muteMicrophone",
      "ControlsMediaCard.open",
      "ControlsMediaCard.repeat",
      "ControlsMediaCard.shuffle",
    ]);
  const seen = new Map(
    ["H", "J", "K", "L", "I", "O", "SHIFT+H", "SHIFT+L"].map((key) => [
      key,
      "reserved navigation",
    ]),
  );
  for (const action of actions) {
    const key = f.hint(registry, action);
    assert.match(key, /^(?:SHIFT\+)?[A-Z0-9=-]$/, action);
    assert.ok(!seen.has(key), action + " collides with " + seen.get(key));
    seen.set(key, action);
  }
  const modes = Array.from(
    vm.runInNewContext(
      fs.readFileSync(path.join(qmlDir, "ScreenEffects.js"), "utf8") +
        "\n({modes})",
    ).modes,
  );
  for (const [index, mode] of modes.entries()) {
    const digit = String(index + 1);
    const toggle = "SystemContent." + mode + "Toggle";
    const details = "SystemContent." + mode + "Details";
    const shiftedGlyph = "!@#$%"[index];
    assert.equal(f.hint(registry, toggle), digit, mode);
    assert.equal(f.hint(registry, details), "SHIFT+" + digit, mode);
    assert.equal(f.matchesHint(registry, toggle, 49 + index, 0, Qt), true);
    assert.equal(
      f.matchesHint(registry, toggle, 49 + index, Qt.ShiftModifier, Qt),
      false,
    );
    assert.equal(
      f.matchesHint(registry, details, 49 + index, Qt.ShiftModifier, Qt),
      true,
    );
    assert.equal(
      f.matchesHint(
        registry,
        details,
        shiftedGlyph.charCodeAt(0),
        Qt.ShiftModifier,
        Qt,
      ),
      true,
    );
    assert.equal(f.matchesHint(registry, details, 49 + index, 0, Qt), false);
    assert.equal(
      f.matchesHint(
        registry,
        details,
        49 + index,
        Qt.ShiftModifier | Qt.AltModifier,
        Qt,
      ),
      false,
    );
    assert.equal(
      f.matchesHint(registry, details, 49 + index, Qt.MetaModifier, Qt),
      false,
    );
  }
});

test("Controls tile actions have direct keyboard shortcuts", () => {
  const controls = fs.readFileSync(
    path.join(qmlDir, "SystemContent.qml"),
    "utf8",
  );
  const dashboard = controls
    .split("id: controlsHeading")[1]
    .split("id: mediaMatrix")[0];
  const declared = Array.from(
    dashboard.matchAll(
      /(?:actionId|detailActionId): "(SystemContent\.[A-Za-z]+)"/g,
    ),
    ([, action]) => action,
  );
  const modes = Array.from(
    vm.runInNewContext(
      fs.readFileSync(path.join(qmlDir, "ScreenEffects.js"), "utf8") +
        "\n({modes})",
    ).modes,
  );
  for (const mode of modes) {
    declared.push("SystemContent." + mode + "Toggle");
    declared.push("SystemContent." + mode + "Details");
  }
  for (const action of declared) {
    const binding = f.hint(registry, action);
    assert.ok(binding, action + " has no direct shortcut");
    const key = binding.replace(/^SHIFT\+/, "");
    assert.match(key, /^[A-Z0-9=-]$/, action);
    const modifiers = binding.startsWith("SHIFT+") ? Qt.ShiftModifier : 0;
    const qtKey =
      { "-": Qt.Key_Minus, "=": Qt.Key_Equal }[key] ?? key.charCodeAt(0);
    assert.equal(
      f.matchesHint(registry, action, qtKey, modifiers, Qt),
      true,
      action + " must dispatch through the canonical registry",
    );
  }
});

test("paired Controls actions retain their spatial key relationships", () => {
  for (const [primary, details, key] of [
    ["alerts", "alertsDetails", "A"],
    ["stayAwake", "stayDetails", "S"],
    ["powerProfile", "powerDetails", "V"],
    ["network", "networkDetails", "F"],
    ["bluetooth", "bluetoothDetails", "G"],
    ["nightLight", "nightLightDetails", "T"],
    ["lyricsToggle", "lyricsDetails", "5"],
    ["musicReactive", "musicReactiveDetails", "4"],
  ]) {
    assert.equal(f.hint(registry, "SystemContent." + primary), key, primary);
    assert.equal(
      f.hint(registry, "SystemContent." + details),
      "SHIFT+" + key,
      details,
    );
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

test("compact and full seeking use their own scoped action assignments", () => {
  const changed = {
    ...registry,
    overrides: { controls: { H: "A" }, media: { H: "C" } },
  };
  assert.equal(
    f.matchesHint(
      changed,
      "MediaTransport.backCompact",
      65,
      Qt.ShiftModifier,
      Qt,
    ),
    true,
  );
  assert.equal(f.matchesHint(changed, "MediaTransport.back", 67, 0, Qt), true);
  assert.equal(
    f.matchesHint(changed, "MediaTransport.backArrow", Qt.Key_Left, 0, Qt),
    true,
  );
  const controls = fs.readFileSync(
    path.join(qmlDir, "SystemContent.qml"),
    "utf8",
  );
  const media = fs.readFileSync(path.join(qmlDir, "MediaContent.qml"), "utf8");
  for (const action of ["back", "forward"]) {
    assert.ok(
      controls.includes(
        `shellMatchesHint("MediaTransport.${action}Compact", event.key, event.modifiers)`,
      ),
    );
    for (const suffix of ["", "Arrow"])
      assert.ok(
        media.includes(
          `shellMatchesHint("MediaTransport.${action}${suffix}", event.key, event.modifiers)`,
        ),
      );
  }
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
  assert.equal(
    f.matchesHint(
      registry,
      "SystemContent.musicReactiveDetails",
      58,
      Qt.ShiftModifier,
      Qt,
    ),
    false,
  );
});

test("action-based help follows remaps without becoming an executable shortcut", () => {
  const legend =
    "SystemContent.legend.spectrum_reactive_windows_glass_bar_frame_motion";
  const action = "SystemContent.spectrumDetails";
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

test("discrete actions follow their Nix binding across overview, capture, resize and nested controls", () => {
  const cases = [
    ["OverviewPanel.move", "OverviewPanel.qml"],
    ["OverviewPanel.toggleFloating", "OverviewPanel.qml"],
    ["OverviewPanel.togglePin", "OverviewPanel.qml"],
    ["OverviewPanel.all", "OverviewPanel.qml"],
    ["ScreenshotPicker.freeze", "ScreenshotPicker.qml"],
    ["ScreenshotPicker.edit", "ScreenshotPicker.qml"],
    ["ScreenshotPicker.full", "ScreenshotPicker.qml"],
    ["ResizeOverlay.balance", "ResizeOverlay.qml"],
    ["ResizeOverlay.inspect", "ResizeOverlay.qml"],
    ["ResizeOverlay.doneAlternate", "ResizeOverlay.qml"],
    ["StatusContent.refresh", "StatusPeek.qml"],
    ["CalendarContent.scrollUp", "CalendarContent.qml"],
    ["CalendarContent.scrollDown", "CalendarContent.qml"],
    ["RecordingLibrary.delete", "SystemContent.qml"],
    ["RecordingLibrary.edit", "SystemContent.qml"],
    ["RecordingLibrary.copy", "SystemContent.qml"],
    ["RecordingLibrary.ocrCopy", "SystemContent.qml"],
    ["RecordingLibrary.ocrSelectAll", "SystemContent.qml"],
    ["RecordingLibrary.pageUp", "SystemContent.qml"],
    ["RecordingLibrary.pageDown", "SystemContent.qml"],
    ["BluetoothPanel.scan", "SystemContent.qml"],
    ["BluetoothPanel.radio", "SystemContent.qml"],
    ["BluetoothPanel.pair", "SystemContent.qml"],
    ["BluetoothPanel.trust", "SystemContent.qml"],
    ["BluetoothPanel.forget", "SystemContent.qml"],
    ["NetworkPanel.detail", "SystemContent.qml"],
    ["NetworkPanel.saved", "SystemContent.qml"],
    ["NetworkPanel.toggleWifi", "SystemContent.qml"],
    ["NetworkPanel.advanced", "SystemContent.qml"],
  ];
  for (const [action, file] of cases) {
    const body = fs.readFileSync(path.join(qmlDir, file), "utf8");
    assert.ok(
      body.includes(`shellMatchesHint("${action}",`),
      `${file} must execute ${action} through the registry`,
    );
    assert.ok(f.hint(registry, action).length > 0, `${action} missing a hint`);
    const rebound = {
      ...registry,
      actions: { ...actionAssignments, [action]: "ALT+Y" },
    };
    assert.equal(f.hint(rebound, action), "ALT+Y", `${action} did not remap`);
    assert.equal(f.matchesHint(rebound, action, 89, Qt.AltModifier, Qt), true);
    assert.equal(f.matchesHint(rebound, action, 89, 0, Qt), false);
  }
});

test("OCR text actions and paging cannot collide with capture/delete shortcuts", () => {
  const cases = [
    ["RecordingLibrary.copy", 67, 0],
    ["RecordingLibrary.ocrCopy", 67, Qt.ControlModifier],
    ["RecordingLibrary.ocrSelectAll", 65, Qt.ControlModifier],
    ["RecordingLibrary.delete", 68, Qt.ShiftModifier],
    ["RecordingLibrary.pageDown", 68, 0],
    ["BluetoothPanel.scan", 68, Qt.ShiftModifier],
  ];
  for (const [action, key, modifiers] of cases)
    assert.equal(f.matchesHint(registry, action, key, modifiers, Qt), true);
  assert.equal(
    f.matchesHint(registry, "RecordingLibrary.delete", 68, 0, Qt),
    false,
  );
  assert.equal(
    f.matchesHint(
      registry,
      "RecordingLibrary.copy",
      67,
      Qt.ControlModifier,
      Qt,
    ),
    false,
  );
  assert.equal(
    f.matchesHint(registry, "RecordingLibrary.ocrCopy", 67, 0, Qt),
    false,
  );
  assert.equal(f.hint(registry, "RecordingLibrary.pageUp"), "U");
  assert.equal(f.hint(registry, "RecordingLibrary.pageDown"), "D");
  assert.equal(f.hint(registry, "CalendarContent.events"), "U/D · PGUP/PGDN");
});

test("nested galleries and captures have a single paging hint in the hub footer", () => {
  for (const [file, action] of [
    ["RecordingLibrary.qml", "RecordingLibrary.page"],
    ["ThemePanel.qml", "ThemePanel.page"],
    ["WallpaperPanel.qml", "WallpaperPanel.page"],
  ]) {
    const body = fs.readFileSync(path.join(qmlDir, file), "utf8");
    assert.ok(
      !body.includes('shellHint("' + action + '")'),
      file + " repeats the paging footer",
    );
    assert.equal(
      hints[action],
      undefined,
      action + " leaves a dead registry entry",
    );
  }
  const host = fs.readFileSync(
    path.join(qmlDir, "ShellExpansionHost.qml"),
    "utf8",
  );
  assert.match(host, /footerPageKeysAvailable/);
  assert.match(host, /footerScrollLettersAvailable/);
});

test("Calendar event paging has one contextual footer owner", () => {
  const calendar = fs.readFileSync(
    path.join(qmlDir, "CalendarContent.qml"),
    "utf8",
  );
  const host = fs.readFileSync(
    path.join(qmlDir, "ShellExpansionHost.qml"),
    "utf8",
  );
  const calendarHints = calendar
    .split("id: calendarHints")[1]
    .split("hints: [")[1]
    .split("]")[0];
  assert.doesNotMatch(
    calendarHints,
    /CalendarContent\.events/,
    "the calendar must not duplicate the footer's event-navigation keys",
  );
  assert.match(host, /label: host\.calendarContent \? "Events" : "Page"/);
  assert.match(host, /calendarContent\.calendarPickerOpen/);
  for (const [binding, key] of [
    ["CalendarContent.scrollUp", 85],
    ["CalendarContent.scrollDown", 68],
  ])
    assert.equal(f.matchesHint(registry, binding, key, 0, Qt), true);
});

test("simultaneously visible Controls actions have distinct chords", () => {
  const panel = fs.readFileSync(path.join(qmlDir, "SystemContent.qml"), "utf8");
  const controls = panel.slice(
    panel.indexOf("id: controlsHeading"),
    panel.indexOf("id: keyboardFocus"),
  );
  const namedActions = Array.from(
    controls.matchAll(/(?:detailActionId|actionId):\s*"([^"]+)"/g),
    (match) => match[1],
  );
  const actionBindings = namedActions.map((action) => [
    action,
    f.hint(registry, action),
  ]);
  const directActions = [
    "SystemContent.brightnessFocus",
    "AudioMixerContent.open",
    "MediaTransport.playCompact",
    "MediaTransport.previousCompact",
    "MediaTransport.nextCompact",
    "ControlsMediaCard.open",
    "AudioDeviceControl.mute",
    "ControlsMediaCard.shuffle",
    "ControlsMediaCard.repeat",
    "AudioDeviceControl.muteMicrophone",
    "AudioDeviceControl.chooser",
  ].map((action) => [action, f.hint(registry, action)]);
  const seen = new Map();
  for (const [action, chord] of [...actionBindings, ...directActions]) {
    assert.ok(chord, action + " has no binding");
    assert.ok(
      !seen.has(chord),
      action + " (" + chord + ") conflicts with " + seen.get(chord),
    );
    seen.set(chord, action);
  }
});

test("Notification presets do not collide with their reset actions", () => {
  const choices = registry.widgetChoices.slice(0, 6);
  const resetActions = [
    "SettingsDetail.resetMaster",
    "SettingsDetail.resetQuietHours",
    "SettingsDetail.resetQuietDays",
    "SettingsDetail.resetPresentation",
    "SettingsDetail.resetHistory",
    "SettingsDetail.resetParameter",
  ];
  for (const reset of resetActions) {
    const chord = f.hint(registry, reset);
    assert.ok(chord);
    assert.ok(
      !choices.includes(chord),
      reset + " (" + chord + ") masks a preset choice",
    );
  }
  assert.equal(f.hint(registry, "SettingsDetail.resetQuietHours"), "SHIFT+H");
  assert.equal(f.hint(registry, "SettingsDetail.resetQuietDays"), "SHIFT+F");
  const settings = fs.readFileSync(
    path.join(qmlDir, "SettingsDetail.qml"),
    "utf8",
  );
  assert.match(
    settings,
    /"SettingsDetail.resetQuietHours", resetQuietHoursAction/,
  );
  assert.match(
    settings,
    /"SettingsDetail.resetQuietDays", resetQuietDaysAction/,
  );
});

test("same-key capture and mixer controls are separated by active subview", () => {
  const capture = fs.readFileSync(
    path.join(qmlDir, "ScreenshotPicker.qml"),
    "utf8",
  );
  assert.equal(f.hint(registry, "ScreenshotPicker.codec"), "C");
  assert.equal(f.hint(registry, "ScreenshotPicker.cursor"), "C");
  assert.match(capture, /const fields = record \? \[/);
  assert.match(capture, /key: "codec"/);
  assert.match(capture, /key: "cursor"/);
  const mixer = fs.readFileSync(
    path.join(qmlDir, "AudioMixerContent.qml"),
    "utf8",
  );
  assert.equal(f.hint(registry, "AudioHardwareSettings.refresh"), "R");
  assert.equal(f.hint(registry, "AudioMixerContent.effectsRefresh"), "R");
  const dispatch = mixer.slice(mixer.indexOf("function handleKey("));
  const nestedHardware = dispatch.indexOf("if (hardwareOpen)");
  const effectsRefresh = dispatch.indexOf(
    'shellMatchesHint("AudioMixerContent.effectsRefresh"',
  );
  assert.ok(
    nestedHardware >= 0 && effectsRefresh > nestedHardware,
    "hardware controls must own R before the effects panel can receive it",
  );
});

test("hub paging and view actions retain their distinct registered chords", () => {
  assert.equal(f.hint(registry, "ShellExpansionHost.scroll"), "U/D");
  assert.equal(f.hint(registry, "ShellExpansionHost.page"), "PGUP/PGDN");

  // These actions can be visible while the containing hub still needs paging.
  for (const [action, assigned] of [
    ["MediaContent.rateUp", "SHIFT+D"],
    ["ResourceDashboard.defaults", "SHIFT+D"],
    ["SessionPanel.restoreWindows", "SHIFT+D"],
    ["DisplaySettings.output", "SHIFT+D"],
    ["SettingsDetail.nightPauseUntil", "SHIFT+U"],
    ["WallpaperPolicy.day", "SHIFT+D"],
  ]) {
    assert.equal(f.hint(registry, action), assigned, action);
  }
});

test("settings reset actions retain their registered Shift-letter chords", () => {
  const resets = {
    resetMaster: "SHIFT+T",
    resetBlur: "SHIFT+B",
    resetEmphasis: "SHIFT+F",
    resetQuietHours: "SHIFT+H",
    resetQuietDays: "SHIFT+F",
    resetPresentation: "SHIFT+P",
    resetHistory: "SHIFT+Y",
  };
  for (const [name, shortcut] of Object.entries(resets)) {
    const action = "SettingsDetail." + name;
    assert.equal(f.hint(registry, action), shortcut);
  }
});

test("spectrum presentation reset retains its own keyboard binding", () => {
  assert.equal(f.hint(registry, "SpectrumDetail.resetPresentation"), "SHIFT+V");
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
