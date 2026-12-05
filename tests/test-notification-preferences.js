import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import test from "node:test";
import vm from "node:vm";

const dir = path.join(
  import.meta.dirname,
  "../modules/desktop/hyprland/shell/qml",
);
test("application policy overrides accept sparse dynamic application keys with strict fields", () => {
  const policy = vm.runInNewContext(
    fs.readFileSync(path.join(dir, "NotificationPolicy.js"), "utf8") +
      "\n({ validApplicationOverrides })",
  );
  const valid = policy.validApplicationOverrides;
  assert.equal(valid({}), true);
  assert.equal(
    valid({
      "name:fixture-player": { popups: true, history: false },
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
});
