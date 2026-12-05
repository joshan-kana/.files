const assert = require("node:assert/strict");
const { test } = require("node:test");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const qml = path.join(__dirname, "../modules/desktop/hyprland/shell/qml");
const lyricSource = fs.readFileSync(path.join(qml, "Lyrics.js"), "utf8");
const Lyrics = vm.runInNewContext(
  lyricSource + "\n({ validHexColor, validHighlightColor, wordLift })",
);
const preferences = fs.readFileSync(
  path.join(qml, "AppearancePreferences.qml"),
  "utf8",
);
const detail = fs.readFileSync(path.join(qml, "LyricsDetail.qml"), "utf8");

function handler(name, parameters, context, source = preferences) {
  const marker = "function " + name + "(";
  const start = source.indexOf(marker);
  assert.notEqual(start, -1);
  const opening = source.indexOf("{", start);
  let depth = 0;
  for (let i = opening; i < source.length; i++) {
    depth += Number(source[i] === "{") - Number(source[i] === "}");
    if (depth === 0)
      return vm.runInNewContext(
        "(function (" +
          parameters.join(", ") +
          ") " +
          source.slice(opening, i + 1) +
          ")",
        context,
      );
  }
  assert.fail("Unclosed QML handler " + name);
}

test("highlight colour validation accepts exactly one bounded mode and RGB colour", () => {
  const modes = ["neutral", "theme", "custom"];
  for (const mode of modes)
    assert.equal(
      Lyrics.validHighlightColor({ mode, custom: "#12aBCd" }, modes),
      true,
    );
  for (const invalid of [
    null,
    [],
    {},
    { mode: "album", custom: "#112233" },
    { mode: "custom", custom: "#fff" },
    { mode: "custom", custom: "#12345678" },
    { mode: "theme", custom: "rgba(0,0,0,1)" },
    { mode: "theme", custom: "#123456", extra: true },
  ])
    assert.equal(Lyrics.validHighlightColor(invalid, modes), false);
});

test("mode switching retains custom colour and invalid input cannot overwrite it", () => {
  const modes = ["neutral", "theme", "custom"];
  const stored = {};
  const context = {
    Lyrics,
    runtime: {
      constraints: {
        appearance: { lyricsHighlightColorMode: { values: modes } },
      },
    },
    get lyricsHighlightColor() {
      return (
        stored.lyricsHighlightColor || { mode: "neutral", custom: "#86DEC5" }
      );
    },
    storeOverride(key, value) {
      if (Lyrics.validHighlightColor(value, modes)) stored[key] = value;
    },
  };
  const setMode = handler("setLyricsHighlightColorMode", ["mode"], context);
  const setCustom = handler(
    "setLyricsHighlightCustomColor",
    ["value"],
    context,
  );

  setCustom("#aB12ef");
  assert.equal(stored.lyricsHighlightColor.mode, "custom");
  assert.equal(stored.lyricsHighlightColor.custom, "#AB12EF");

  setMode("theme");
  assert.equal(stored.lyricsHighlightColor.mode, "theme");
  assert.equal(stored.lyricsHighlightColor.custom, "#AB12EF");
  setMode("neutral");
  assert.equal(stored.lyricsHighlightColor.mode, "neutral");

  setMode("unknown");
  setCustom("#FF00");
  setCustom("#FF000000");
  assert.equal(stored.lyricsHighlightColor.mode, "neutral");
  assert.equal(stored.lyricsHighlightColor.custom, "#AB12EF");
});

test("word lift scales continuously and stays still when disabled or reduced motion", () => {
  for (const amount of [0, 0.5, 1, 2]) {
    assert.equal(Lyrics.wordLift(0, amount * 3, true), 0);
    assert.ok(
      Math.abs(Lyrics.wordLift(0.5, amount * 3, true) + amount * 3) < 1e-10,
    );
    assert.ok(Math.abs(Lyrics.wordLift(1, amount * 3, true)) < 1e-10);
    assert.equal(Lyrics.wordLift(0.5, amount * 3, false), 0);
  }
  assert.equal(Lyrics.wordLift(Number.NaN, 3, true), 0);
  assert.equal(Lyrics.wordLift(0.5, Number.POSITIVE_INFINITY, true), 0);
});

test("inline RGB editor validates Apply and restores unchanged state on Cancel", () => {
  const appearance = {
    lyricsHighlightColor: { mode: "custom", custom: "#123456" },
    setLyricsHighlightCustomColor(hex) {
      this.lyricsHighlightColor = { mode: "custom", custom: hex.toUpperCase() };
    },
  };
  const hexEntry = {
    text: "",
    focus: false,
    get activeFocus() {
      return this.focus;
    },
    forceActiveFocus() {
      this.focus = true;
    },
    selectAll() {},
  };
  const context = {
    colorEditorOpen: false,
    appearance,
    hexEntry,
    Qt: {
      callLater(callback) {
        callback();
      },
    },
    sources: { closePicker: () => false },
  };
  context.lyricsDetail = context;
  context.closeColorEditor = handler("closeColorEditor", [], context, detail);
  context.openColorEditor = handler("openColorEditor", [], context, detail);
  context.applyColorEditor = handler("applyColorEditor", [], context, detail);
  context.cancelNested = handler("cancelNested", [], context, detail);

  context.openColorEditor();
  assert.equal(context.colorEditorOpen, true);
  assert.equal(hexEntry.text, "#123456");
  assert.equal(hexEntry.activeFocus, true);

  hexEntry.text = "#BAD";
  context.applyColorEditor();
  assert.equal(context.colorEditorOpen, true);
  assert.equal(appearance.lyricsHighlightColor.custom, "#123456");

  assert.equal(context.cancelNested(), true);
  assert.equal(context.colorEditorOpen, false);
  assert.equal(hexEntry.text, "#123456");
  assert.equal(hexEntry.activeFocus, false);

  context.openColorEditor();
  hexEntry.text = "#aBcDeF";
  context.applyColorEditor();
  assert.equal(appearance.lyricsHighlightColor.custom, "#ABCDEF");
  assert.equal(context.colorEditorOpen, false);
  assert.equal(context.cancelNested(), false);
});
