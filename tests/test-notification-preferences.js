import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import test from "node:test";
import vm from "node:vm";

const dir = path.join(
  import.meta.dirname,
  "../modules/desktop/hyprland/shell/qml",
);
const source = fs.readFileSync(path.join(dir, "NotificationState.qml"), "utf8");
const ctx = vm.createContext({});
test("notifications use sparse preference storage without secondary INI", () => {
  assert.match(source, /property PreferenceStore preferences: PreferenceStore/);
  assert.doesNotMatch(source, /previousPreferences|PreferenceMigration/);
  const delivery = source
    .split("function resetDeliveryPreferences")[1]
    .split("function scheduleSave")[0];
  assert.match(
    delivery,
    /settings.resetMany\(\["silent", "presentation", "historyEnabled", "quiet"\]\)/,
  );
  assert.match(delivery, /settings.reset\("applications"\)/);
  assert.doesNotMatch(delivery, /clearAll|journal =|archiveFile/);
});

test("application policy overrides accept sparse dynamic application keys with strict fields", () => {
  const policy = vm.runInNewContext(
    fs.readFileSync(path.join(dir, "NotificationPolicy.js"), "utf8") +
      "\n({ validApplicationOverrides })",
  );
  const valid = policy.validApplicationOverrides;
  assert.equal(valid({}), true);
  assert.equal(
    valid({
      "name:spotify_player": { popups: true, history: false },
      "desktop:org.example.Client": { name: "Client", silent: true },
    }),
    true,
  );
  for (const invalid of [
    null,
    [],
    { unscoped: { history: false } },
    { "name:": { popups: false } },
    { "name:client": { unknown: true } },
    { "name:client": { history: "false" } },
    { "name:client": { name: 12 } },
    { "name:client": [] },
  ])
    assert.equal(valid(invalid), false, JSON.stringify(invalid));
  const preferences = fs.readFileSync(
    path.join(dir, "PreferenceStore.qml"),
    "utf8",
  );
  assert.match(preferences, /property var validators:/);
  assert.match(
    preferences,
    /typeof validator === "function" \? validator\(value\)/,
  );
  assert.match(source, /applications: Policy\.validApplicationOverrides/);
  assert.match(source, /quiet: root\.runtime\.notificationQuietHours/);
  assert.match(
    source,
    /quiet: root\.runtime\.constraints\.notificationQuietHours/,
  );
});

test("quiet overrides obey current field constraints and preserve explicit false", () => {
  const get = (name) =>
    source.match(
      new RegExp(
        "    function " +
          name +
          "\\([^\\n]*\\): \\w+ \\{([\\s\\S]*?)\\n    \\}",
      ),
    )[1];
  const fixture = vm.createContext({
    runtime: {
      constraints: {
        notificationQuietHours: {
          startMinute: { min: 0, max: 1439 },
          endMinute: { min: 0, max: 1439 },
          days: { min: 0, max: 127 },
        },
      },
    },
    quietDefaults: {
      enabled: true,
      startMinute: 1200,
      endMinute: 420,
      days: 127,
    },
    quietOverrides: {
      enabled: false,
      startMinute: 1500,
      endMinute: 360,
      days: "127",
    },
  });
  vm.runInContext(
    "function validQuietPreference(key, value) {" +
      get("validQuietPreference") +
      "} function quietValue(key) {" +
      get("quietValue") +
      "}",
    fixture,
  );
  assert.equal(fixture.quietValue("enabled"), false);
  assert.equal(fixture.quietValue("startMinute"), 1200);
  assert.equal(fixture.quietValue("endMinute"), 360);
  assert.equal(fixture.quietValue("days"), 127);
  fixture.runtime.constraints.notificationQuietHours.endMinute.min = 400;
  assert.equal(fixture.quietValue("endMinute"), 420);
});

test("quiet-hour field reset preserves only explicit overrides", () => {
  assert.match(
    source,
    /quietOverrides: settings\.has\("quiet"\) \? settings\.overrides\.quiet/,
  );
  const body = source.match(
    / {4}function resetQuietField\(key: string\): void \{([\s\S]*?)\n {4}\}/,
  )[1];
  const stored = [];
  const fixture = vm.createContext({
    quietOverrides: { enabled: false, startMinute: 1155 },
    settings: {
      set: (key, value) => stored.push({ key, value }),
      reset: (key) => stored.push({ reset: key }),
    },
    clockMs: 0,
    quietPauseUntil: 1,
    Date,
  });
  vm.runInContext("function resetQuietField(key) {" + body + "}", fixture);
  fixture.resetQuietField("startMinute");
  assert.deepEqual(JSON.parse(JSON.stringify(stored[0])), {
    key: "quiet",
    value: { enabled: false },
  });
  fixture.quietOverrides = { startMinute: 1155 };
  fixture.resetQuietField("startMinute");
  assert.deepEqual(stored[1], { reset: "quiet" });
});

test("per-application field reset preserves sibling preferences and inheritance", () => {
  const body = source.match(
    / {4}function resetApplicationField\(notification, field: string\): void \{([\s\S]*?)\n {4}\}/,
  )[1];
  const calls = [];
  const preferences = {
    applications: {
      "desktop:reader": { name: "Reader", popups: false, history: true },
    },
  };
  const fixture = vm.createContext({
    Policy: {
      applicationFields: () => [{ key: "popups" }, { key: "history" }],
    },
    settings: {
      overrides: preferences,
      has: (key) => Object.hasOwn(preferences, key),
      set: (key, value) => {
        preferences[key] = value;
        calls.push({ key, value });
      },
      reset: (key) => {
        delete preferences[key];
        calls.push({ reset: key });
      },
    },
    applicationKey: (key) => key,
    applicationFieldOverridden: (key, field) =>
      Object.hasOwn(preferences.applications?.[key] || {}, field),
    hideApplicationPopups: () => {},
  });
  vm.runInContext(
    "function resetApplicationField(notification, field) {" + body + "}",
    fixture,
  );
  fixture.resetApplicationField("desktop:reader", "popups");
  assert.deepEqual(JSON.parse(JSON.stringify(calls[0])), {
    key: "applications",
    value: { "desktop:reader": { name: "Reader", history: true } },
  });
  fixture.resetApplicationField("desktop:reader", "history");
  assert.deepEqual(calls[1], { reset: "applications" });
  assert.equal(preferences.applications, undefined);
});

test("inheriting notification history policy does not delete archived records", () => {
  assert.doesNotMatch(source, /onHistoryEnabledChanged\s*:/);
  assert.match(source, /journal = Journal\.restore\(archiveFile\.text\(\)\)/);
  const history = source
    .split("function toggleHistory")[1]
    .split("function applicationPreferences")[0];
  assert.match(history, /settings.set\("historyEnabled", !historyEnabled\)/);
  assert.doesNotMatch(history, /clearAll\(\)|applyJournal\(/);
});
