const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const shell = path.join(__dirname, "../modules/desktop/hyprland/shell");
const qml = fs.readFileSync(
  path.join(shell, "qml/AtmosphereEffect.qml"),
  "utf8",
);
const shader = fs.readFileSync(
  path.join(shell, "shaders/atmosphere.frag"),
  "utf8",
);
const stylix = fs.readFileSync(
  path.join(__dirname, "../modules/theme/desktop-shell-theme.nix"),
  "utf8",
);

test("atmospheres expose each chromatic Base16 token without resampling the audio ramp", () => {
  const bindings = [
    ["toneA", "theme.critical", "base08"],
    ["toneB", "runtime.accentWarm", "base09"],
    ["toneC", "runtime.accentEnergy", "base0A"],
    ["toneD", "theme.positive", "base0B"],
    ["toneE", "theme.accentTertiary", "base0C"],
    ["toneF", "theme.accent", "base0D"],
    ["toneG", "runtime.accentSecondary", "base0E"],
    ["toneH", "runtime.accentUtility", "base0F"],
  ];

  for (const [uniform, source, base] of bindings) {
    assert.ok(qml.includes(`readonly property color ${uniform}: ${source}`));
    assert.ok(shader.includes(`vec4 ${uniform};`));
    const themeRole = source.split(".").at(-1);
    assert.match(stylix, new RegExp(`\\b${themeRole} = colors\\.${base};`));
  }
  assert.ok(
    qml.includes("readonly property color highlight: runtime.textBright"),
  );
  assert.ok(shader.includes("vec4 highlight;"));
  assert.doesNotMatch(qml, /tone[A-H]: theme\.spectrumColor\(/);
});

test("each atmosphere uses the complete continuous colour ramp", () => {
  assert.match(shader, /clamp\(t, 0\.0, 1\.0\) \* 7\.0/);
  for (const tone of "ABCDEFGH") {
    assert.ok(shader.includes(`u.tone${tone}.rgb`));
  }
  assert.match(shader, /palette\(\(k \+ uv\.x\) \/ 3\.0\)/);
  assert.match(shader, /palette\(\(k \+ clamp\(d, 0\.0, 1\.0\)\) \/ 3\.0\)/);
  assert.match(shader, /u\.highlight\.rgb/);
  assert.doesNotMatch(shader, /vec3\(1\.0\)/);
});
