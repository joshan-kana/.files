// Notification actions have protocol identifiers, not positional default semantics.
function explicitActions(actions) {
  return Array.from(actions || []).filter(
    (action) =>
      action &&
      action.identifier !== "default" &&
      action.identifier !== "inline-reply",
  );
}

// Toast visibility and notification lifetime are separate. A saved Activity
// entry may still invoke the sender while that sender is connected. Historical
// snapshots never contain callable actions.
function retainActionsForActivity(notification, recorded) {
  return !!(
    recorded &&
    notification &&
    !notification.transient &&
    !notification.historical &&
    (defaultAction(notification.actions) ||
      explicitActions(notification.actions).length > 0 ||
      notification.hasInlineReply)
  );
}

function defaultAction(actions) {
  return (
    Array.from(actions || []).find(
      (action) => action && action.identifier === "default",
    ) || null
  );
}

// The Quickshell 0.3.2 service exposes the freedesktop timeout in
// milliseconds, despite older API documentation referring to seconds.
// Zero means no expiry; negative uses the urgency-specific fallback.
function timeoutMs(milliseconds, urgency, critical, low) {
  if (milliseconds === 0) return 0;
  if (Number.isFinite(milliseconds) && milliseconds > 0)
    return Math.max(250, Math.round(milliseconds));
  if (urgency === critical) return 0;
  return urgency === low ? 3500 : 6000;
}

// A desktop entry identifies an application more reliably than display text.
function groupKey(notification) {
  const desktopEntry = (notification && notification.desktopEntry) || "";
  const appName = (notification && notification.appName) || "SYSTEM";
  return desktopEntry
    ? "desktop:" + desktopEntry.toLowerCase()
    : "name:" + appName.toLowerCase();
}

// Keep keyboard selection attached to its notification when another sender
// inserts a newer group at the top of Activity.
function findNotification(groups, notification) {
  if (!notification) return null;
  for (let groupIndex = 0; groupIndex < (groups || []).length; ++groupIndex) {
    const memberIndex = groups[groupIndex].notifications.indexOf(notification);
    if (memberIndex >= 0) return { groupIndex, memberIndex };
  }
  return null;
}

// Group headers and members share a single scroll model. Expansion creates
// data rows, not live visual delegates for the entire history.
function presentationRows(groups, expandedKey) {
  const rows = [];
  groups.forEach((group, groupIndex) => {
    const expanded = group.key === expandedKey;
    if (expanded && group.notifications.length > 1)
      rows.push({ group, groupIndex, memberIndex: -1, notification: null });
    const count = expanded
      ? group.notifications.length
      : Math.min(1, group.notifications.length);
    for (let memberIndex = 0; memberIndex < count; memberIndex++)
      rows.push({
        group,
        groupIndex,
        memberIndex,
        notification: group.notifications[memberIndex],
      });
  });
  return rows;
}
