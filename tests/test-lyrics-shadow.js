const assert = require("node:assert/strict");
const { test } = require("node:test");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const source = fs.readFileSync(
  path.join(
    __dirname,
    "../modules/desktop/hyprland/shell/qml/AppearancePreferences.qml",
  ),
  "utf8",
);

function preferenceMethod(name, parameters, context) {
  const declaration = source.indexOf("function " + name + "(");
  assert.notEqual(declaration, -1);
  const start = source.indexOf("{", declaration);
  let depth = 0;
  for (let end = start; end < source.length; end++) {
    depth += (source[end] === "{") - (source[end] === "}");
    if (depth === 0)
      return vm.runInNewContext(
        "(function (" +
          parameters.join(", ") +
          ") " +
          source.slice(start, end + 1) +
          ")",
        context,
      );
  }
  assert.fail("Incomplete QML method: " + name);
}

test("lyrics shadow adjustments use the shared bounded preference setter", () => {
  const stored = {};
  const bounds = {
    lyricsShadowOpacity: { min: 0, max: 1 },
    lyricsShadowBlur: { min: 0, max: 1 },
  };
  const context = {
    runtime: { constraints: { appearance: bounds } },
    storeOverride(key, value) {
      stored[key] = value;
    },
  };
  const set = preferenceMethod("setLyricsParameter", ["key", "value"], context);

  set("lyricsShadowOpacity", 0);
  assert.equal(stored.lyricsShadowOpacity, 0);
  set("lyricsShadowOpacity", 0.37);
  assert.equal(stored.lyricsShadowOpacity, 0.37);
  set("lyricsShadowBlur", 1.5);
  assert.equal(stored.lyricsShadowBlur, 1);
  set("lyricsShadowBlur", -0.4);
  assert.equal(stored.lyricsShadowBlur, 0);

  set("lyricsShadowOpacity", Number.NaN);
  assert.equal(stored.lyricsShadowOpacity, 0.37);
  set("unrelatedPreference", 0.7);
  assert.equal(Object.hasOwn(stored, "unrelatedPreference"), false);
});

test("resetting lyrics clears both shadow overrides without affecting other settings", () => {
  const expression = source.match(
    /readonly property var lyricsPreferenceKeys: (\[[^\n]+\])/,
  );
  assert.ok(expression);
  const lyricsPreferenceKeys = vm.runInNewContext(expression[1]);
  const overrides = {
    lyricsShadowOpacity: 0.25,
    lyricsShadowBlur: 0.2,
    unrelatedPreference: 17,
  };
  const context = {
    lyricsPreferenceKeys,
    saved: {
      resetMany(keys) {
        for (const key of keys) delete overrides[key];
      },
    },
  };
  preferenceMethod("resetLyricsPreferences", [], context)();
  assert.deepEqual(overrides, { unrelatedPreference: 17 });
});
