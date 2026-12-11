const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const { test } = require("node:test");

const source = fs.readFileSync(
  path.join(
    __dirname,
    "../modules/desktop/hyprland/shell/qml/NotificationJournal.js",
  ),
  "utf8",
);
const journal = vm.runInNewContext(
  source + "\n({ snapshot, serialize, restore })",
);
const maxArchiveBytes = 2 * 1024 * 1024;
const now = Date.UTC(2026, 0, 1);

function records(body, count) {
  return Array.from({ length: count }, (_, index) =>
    journal.snapshot(
      { id: index + 1, appName: "Example", summary: "Notice", body },
      `record-${index}`,
      now - 60000,
    ),
  );
}

test("UTF-8 archive stays within its byte budget and restores retained records", () => {
  const entries = records("界".repeat(16384), 200);
  const serialized = journal.serialize(entries, now);
  const retained = JSON.parse(serialized).records;

  assert.ok(retained.length > 0 && retained.length < entries.length);
  assert.ok(Buffer.byteLength(serialized, "utf8") <= maxArchiveBytes);
  assert.equal(journal.restore(serialized, now).length, retained.length);
  assert.equal(retained.at(-1).recordId, entries.at(-1).recordId);
});

test("ASCII and supplementary Unicode characters count by encoded size", () => {
  const plain = journal.serialize(records("a".repeat(16384), 100), now);
  const emoji = journal.serialize(records("🎵".repeat(8192), 100), now);

  assert.equal(JSON.parse(plain).records.length, 100);
  assert.ok(JSON.parse(emoji).records.length < 100);
  assert.ok(Buffer.byteLength(emoji, "utf8") <= maxArchiveBytes);
});
