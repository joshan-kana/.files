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

test("server advertises only rendered notification capabilities", () => {
  const state = qml("NotificationState.qml");
  const card = qml("NotificationCard.qml");
  const popup = qml("NotificationPopup.qml");
  assert.match(state, /imageSupported: true/);
  assert.match(state, /inlineReplySupported: true/);
  assert.match(state, /persistenceSupported: true/);
  assert.match(state, /bodyMarkupSupported: true/);
  assert.match(state, /bodyHyperlinksSupported: true/);
  assert.match(state, /actionIconsSupported: true/);
  assert.match(state, /bodyImagesSupported: false/);
  assert.match(card, /NotificationArtwork/);
  assert.match(card, /sendReply\(\)/);
  assert.match(popup, /NotificationArtwork/);
  assert.match(popup, /explicitActions/);
  assert.doesNotMatch(
    state,
    /captureKind|notification\.summary === "Screenshot saved"/,
  );
});

test("global notification action uses compositor global shortcut", () => {
  const root = qml("shell.qml");
  const keybind = fs.readFileSync(
    path.join(__dirname, "../modules/desktop/hyprland/keybindings.nix"),
    "utf8",
  );
  assert.match(root, /name: "notifications-act"/);
  assert.match(root, /qmlNotifications\.invokeLatest\(\)/);
  assert.match(keybind, /id = "notifications\.act";/);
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

test("notification direct actions own their canonical on-control keyhints", () => {
  const card = qml("NotificationCard.qml");
  const content = qml("NotificationContent.qml");
  assert.match(
    card,
    /iconHint: true\s+inlineIconHint: true\s+shortcut: card\.selected \? card\.runtime\.shellHint\("NotificationCard.mark"\) : ""/,
  );
  assert.match(
    card,
    /iconHint: true\s+inlineIconHint: true\s+shortcut: card\.selected \? card\.runtime\.shellHint\("NotificationCard.reply"\) : ""/,
  );
  assert.match(
    card,
    /iconHint: true\s+inlineIconHint: true\s+shortcut: card\.selected \? card\.runtime\.shellHint\("NotificationCard.dismiss"\) : ""/,
  );
  assert.match(
    card,
    /shortcut: card\.selected && index < 9 \? card\.runtime\.shellChoiceHint\(index\) : ""/,
  );
  assert.match(card, /onActivated: card\.replyFocusRequested\(\)/);
  assert.match(
    card,
    /model: card\.expanded \? card\.safeActions : card\.safeActions\.slice\(0, 2\)/,
  );
  assert.match(content, /Math\.min\(2, actions\.length\)/);
  assert.match(content, /onReplyFocusRequested:/);
  const footer = content.slice(
    content.indexOf("id: footer"),
    content.indexOf("id: list"),
  );
  assert.doesNotMatch(footer, /shortcut: "(?:M|R|DEL|[1-9])"/);
  assert.match(
    footer,
    /shortcut: center\.runtime\.shellHint\("NotificationContent.navigate"\)/,
  );
});

test("Escape has one shared owner and describes reply editing accurately", () => {
  const center = qml("NotificationContent.qml");
  const card = qml("NotificationCard.qml");
  const host = qml("ShellExpansionHost.qml");
  const footer = center.slice(
    center.indexOf("id: footer"),
    center.indexOf("id: list"),
  );
  assert.doesNotMatch(footer, /shortcut: "ESC"/);
  assert.match(
    host,
    /shortcut: host\.runtime\.shellHint\("ShellExpansionHost.back"\),\s+label: host\.escapeHintLabel/,
  );
  assert.match(host, /activityContent && activityContent\.replyEditing/);
  assert.match(
    host,
    /tabShortcutsEnabled:.*!\(activityContent && activityContent\.replyEditing\)/,
  );
  assert.match(
    host,
    /enabled: host\.expansionState\.hasCurrent && !host\.systemContent && !host\.mediaContent && !\(host\.activityContent && host\.activityContent\.replyEditing\)/,
  );
  assert.match(center, /onReplyFocusChanged: focused =>/);
  assert.match(
    card,
    /onActiveFocusChanged: card\.replyFocusChanged\(activeFocus\)/,
  );
  assert.match(
    card,
    /event\.key === card\.runtime\.shellKeyCode\("activity", "Escape"\)\) \{\s+if \(!event\.isAutoRepeat\)\s+card\.replyFinished\(\);/,
  );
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

test("reply draft and focus follow the notification across incoming alerts", () => {
  const center = qml("NotificationContent.qml");
  const card = qml("NotificationCard.qml");
  assert.match(center, /property var replyDrafts: new Map\(\)/);
  assert.match(center, /property var replyOwner: null/);
  assert.match(
    center,
    /replyDraft: center\.replyDraftFor\(member\.modelData\)/,
  );
  assert.match(
    center,
    /onReplyTextEdited: message => center\.storeReplyDraft\(member\.modelData, message\)/,
  );
  assert.match(
    center,
    /if \(engaged && replyOwner && NotificationSemantics\.findNotification\(groups, replyOwner\)\)/,
  );
  assert.match(card, /text: card\.replyDraft/);
  assert.match(card, /onTextEdited: card\.replyTextEdited\(text\)/);
  assert.doesNotMatch(
    center,
    /else if \(center\.selectedNotification\(\) === modelData\)\s+center\.replyEditing = false/,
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

test("expanded history keeps app policy in a separate keyboard-accessible disclosure", () => {
  const card = qml("NotificationCard.qml");
  const center = qml("NotificationContent.qml");
  assert.match(card, /visible: card.expanded && card.policyOpen/);
  assert.match(card, /shellHint\("NotificationCard.policy"\)/);
  assert.match(
    center,
    /shellMatchesHint\("NotificationCard.policy", event.key, event.modifiers\)/,
  );
  assert.match(center, /onSelectedMemberIndexChanged: \{\s*policyOpen = false/);
});

test("Activity reserves the measured empty state and toolbar size", () => {
  const content = qml("NotificationContent.qml");
  assert.match(content, /groups.length === 0 \? emptyState.implicitHeight/);
  assert.match(
    content,
    /id: emptyState\s+anchors.fill: list\s+implicitHeight: Math.max/,
  );
  assert.match(
    content,
    /height: Math.max\(center.theme.minActionTarget, implicitHeight\)/,
  );
  assert.match(content, /Flow \{\s+id: actions/);
});

test("Activity toolbar shortcuts activate their owning buttons only once per key press", () => {
  const content = qml("NotificationContent.qml");
  for (const action of [
    "history",
    "presentation",
    "markAllRead",
    "markAllUnread",
    "silent",
    "clearAll",
  ])
    assert.match(
      content,
      new RegExp(
        "if \\(!event.isAutoRepeat\\)\\s+" + action + "Action.trigger\\(\\)",
      ),
    );
});
