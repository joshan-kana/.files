const { test } = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const qmlRoot = path.join(__dirname, "../modules/desktop/hyprland/shell/qml");
const script = fs.readFileSync(
  path.join(qmlRoot, "NotificationSemantics.js"),
  "utf8",
);
const ctx = vm.createContext({ Array, Math, Number });
vm.runInContext(script, ctx);
const qml = (name) => fs.readFileSync(path.join(qmlRoot, name), "utf8");

test("the default action is identified by protocol ID, not position", () => {
  const choices = [
    { identifier: "dismiss", text: "Dismiss" },
    { identifier: "default", text: "Open" },
    { identifier: "reply", text: "Reply" },
  ];
  assert.equal(ctx.defaultAction(choices), choices[1]);
  assert.deepEqual(
    Array.from(ctx.explicitActions(choices)).map((action) => action.identifier),
    ["dismiss", "reply"],
  );
  assert.equal(ctx.defaultAction([choices[0]]), null);
  assert.deepEqual(Array.from(ctx.explicitActions(null)), []);
});

test("inline replies are not misrepresented as ordinary action buttons", () => {
  const choices = [
    { identifier: "inline-reply", text: "Reply" },
    { identifier: "archive", text: "Archive" },
  ];
  assert.deepEqual(
    Array.from(ctx.explicitActions(choices)).map((a) => a.identifier),
    ["archive"],
  );
});

test("toast timeout retains only live, recorded notifications with callable actions", () => {
  const notify = (actions, other = {}) => ({ actions, ...other });
  const open = { identifier: "default", text: "Open" };
  const copy = { identifier: "copy", text: "Copy" };
  const inline = { identifier: "inline-reply", text: "Reply" };
  assert.equal(ctx.retainActionsForActivity(notify([open]), true), true);
  assert.equal(ctx.retainActionsForActivity(notify([copy]), true), true);
  assert.equal(
    ctx.retainActionsForActivity(
      notify([inline], { hasInlineReply: true }),
      true,
    ),
    true,
  );
  assert.equal(ctx.retainActionsForActivity(notify([inline]), true), false);
  assert.equal(ctx.retainActionsForActivity(notify([]), true), false);
  assert.equal(ctx.retainActionsForActivity(notify([copy]), false), false);
  assert.equal(
    ctx.retainActionsForActivity(notify([copy], { transient: true }), true),
    false,
  );
  assert.equal(
    ctx.retainActionsForActivity(notify([copy], { historical: true }), true),
    false,
  );
  assert.equal(ctx.retainActionsForActivity(null, true), false);
});

test("timeout policy honors native millisecond intervals and urgency fallbacks", () => {
  assert.equal(ctx.timeoutMs(0, 1, 2, 0), 0);
  assert.equal(ctx.timeoutMs(8250, 2, 2, 0), 8250);
  assert.equal(ctx.timeoutMs(350, 1, 2, 0), 350);
  assert.equal(ctx.timeoutMs(10, 1, 2, 0), 250);
  assert.equal(ctx.timeoutMs(-1, 2, 2, 0), 0);
  assert.equal(ctx.timeoutMs(-1, 0, 2, 0), 3500);
  assert.equal(ctx.timeoutMs(-1, 1, 2, 0), 6000);
});

test("grouping prefers desktop identity over a mutable display name", () => {
  const a = { desktopEntry: "org.example.Client", appName: "Example" };
  const renamed = {
    desktopEntry: "org.example.Client",
    appName: "Example (Work)",
  };
  const other = { desktopEntry: "org.example.Other", appName: "Example" };
  assert.equal(ctx.groupKey(a), ctx.groupKey(renamed));
  assert.notEqual(ctx.groupKey(a), ctx.groupKey(other));
  assert.equal(ctx.groupKey({ appName: "Example" }), "name:example");
});

test("new notification groups do not move the selected action or steal reply focus", () => {
  const a = { summary: "A" };
  const b = { summary: "B" };
  const original = [{ key: "app-a", notifications: [a, b] }];
  const inserted = [{ key: "app-other", notifications: [{}] }, ...original];
  assert.deepEqual(
    { ...ctx.findNotification(original, b) },
    { groupIndex: 0, memberIndex: 1 },
  );
  assert.deepEqual(
    { ...ctx.findNotification(inserted, b) },
    { groupIndex: 1, memberIndex: 1 },
  );
  assert.equal(ctx.findNotification(inserted, {}), null);
  const center = qml("NotificationContent.qml");
  assert.match(
    center,
    /NotificationSemantics\.findNotification\(groups, selectedNotificationAnchor\)/,
  );
  assert.match(center, /engaged && !replyEditing/);
  assert.match(
    center,
    /onSelectedIndexChanged: \{[\s\S]*?rememberSelection\(\)/,
  );
});

test("expanded notification rows are flat and keep group/member identities", () => {
  const messages = Array.from({ length: 85 }, (_, i) => ({
    summary: String(i),
  }));
  const groups = [
    { key: "a", notifications: [{}] },
    { key: "b", notifications: messages },
  ];
  const collapsed = ctx.presentationRows(groups, "");
  assert.equal(collapsed.length, 2);
  const expanded = ctx.presentationRows(groups, "b");
  assert.equal(expanded.length, 87);
  assert.equal(expanded[1].memberIndex, -1);
  assert.equal(expanded[86].notification, messages[84]);
  assert.equal(expanded[86].groupIndex, 1);
  assert.equal(expanded[86].memberIndex, 84);
  assert.match(qml("NotificationContent.qml"), /model: center.rows/);
  assert.doesNotMatch(qml("NotificationContent.qml"), /id: members/);
});
