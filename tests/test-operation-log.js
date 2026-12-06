const assert = require("node:assert/strict");
const { test } = require("node:test");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const source = fs.readFileSync(
  path.join(__dirname, "../modules/desktop/hyprland/shell/qml/OperationLog.js"),
  "utf8",
);
const log = vm.runInNewContext(source + "\n({ lines })");

test("operation history preserves progress and strips terminal control sequences", () => {
  const output =
    "Building\rcompiling\u001b[0K\n\u001b[32mApplying\u001b[0m\r\nActivated\n";
  assert.deepEqual(Array.from(log.lines(output)), [
    "Building",
    "compiling",
    "Applying",
    "Activated",
  ]);
});

test("operation history bounds lines and dimensions without truncating the newest event", () => {
  const output = Array.from(
    { length: 120 },
    (_, i) => `${i} ${"x".repeat(400)}`,
  ).join("\n");
  const lines = Array.from(log.lines(output));
  assert.equal(lines.length, 96);
  assert.ok(lines.every((line) => line.length <= 320));
  assert.ok(lines.at(-1).startsWith("119 "));
  assert.deepEqual(Array.from(log.lines("\n \n")), []);
});
