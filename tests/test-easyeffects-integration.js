const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const root = path.join(__dirname, "../modules/desktop/hyprland/shell");
const source = (name) => fs.readFileSync(path.join(root, "qml", name), "utf8");

test("native EasyEffects preset parsing keeps pipeline ownership and confirms both sides", () => {
  const vm = require("node:vm");
  const f = vm.runInNewContext(
    source("EasyEffectsPresets.js") +
      "\n({parsePresets, parseActive, confirmed})",
  );
  assert.deepEqual(
    JSON.parse(
      JSON.stringify(f.parsePresets("No output presets.\nNo input presets.\n")),
    ),
    [],
  );
  const presets = f.parsePresets(
    "Output presets:\n1\tFixtureOutput\n2\tFixtureShared\n\nInput presets:\n1\tFixtureShared\n",
  );
  assert.equal(presets.length, 2);
  assert.equal(presets[1].input, true);
  assert.equal(presets[1].output, true);
  assert.equal(
    f.confirmed(
      presets[1],
      f.parseActive("input: FixtureShared\noutput: FixtureShared\n"),
    ),
    true,
  );
  assert.equal(
    f.confirmed(
      presets[1],
      f.parseActive("input: FixtureShared\noutput: FixtureOutput\n"),
    ),
    false,
  );
  assert.equal(f.parsePresets("unrecognized text"), null);
});
