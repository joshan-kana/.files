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

test("retains only the newest 200 valid records", () => {
  const entries = records("short", 251);
  const retained = JSON.parse(journal.serialize(entries, now)).records;
  assert.equal(retained.length, 200);
  assert.equal(retained[0].recordId, "record-51");
  assert.equal(retained.at(-1).recordId, "record-250");
});

test("restored notifications cannot retain sender actions or images", () => {
  const stored = {
    version: 1,
    records: [
      {
        recordId: "original",
        protocolId: 37,
        when: now - 1000,
        read: true,
        appName: "Example",
        summary: "Kept",
        body: "Visible text",
        appIcon: "/private/image.png",
        actions: [{ text: "Run", command: "dangerous" }],
        hasInlineReply: true,
        image: "/private/image.png",
        historical: false,
      },
    ],
  };
  const retained = journal.restore(JSON.stringify(stored), now);
  assert.equal(retained.length, 1);
  assert.equal(retained[0].recordId, "original");
  assert.equal(retained[0].summary, "Kept");
  assert.equal(retained[0].read, true);
  assert.deepEqual(Array.from(retained[0].actions), []);
  assert.equal(retained[0].hasInlineReply, false);
  assert.equal(retained[0].image, "");
  assert.equal(retained[0].appIcon, "");
  assert.equal(retained[0].historical, true);
});

test("expired notifications do not survive serialization or restoration", () => {
  const age = 14 * 24 * 60 * 60 * 1000;
  const entries = [
    journal.snapshot({ summary: "Expired" }, "expired", now - age - 1),
    journal.snapshot({ summary: "Boundary" }, "boundary", now - age),
    journal.snapshot({ summary: "Recent" }, "recent", now - 1000),
  ];
  const serialized = journal.serialize(entries, now);
  assert.deepEqual(
    JSON.parse(serialized).records.map((entry) => entry.recordId),
    ["boundary", "recent"],
  );
  const stored = JSON.parse(serialized);
  stored.records = entries;
  assert.deepEqual(
    Array.from(
      journal.restore(JSON.stringify(stored), now),
      (entry) => entry.recordId,
    ),
    ["boundary", "recent"],
  );
});
