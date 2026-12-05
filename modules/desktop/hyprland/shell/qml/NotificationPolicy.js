// Snooze applies only to ordinary application notifications. Urgent
// delivery retains its independent freedesktop priority semantics.
function snoozeBlocks(deadline, now, critical) {
  return !critical && Number.isFinite(deadline) && deadline > now;
}

function snoozeMinutes(deadline, now) {
  return Number.isFinite(deadline)
    ? Math.max(0, Math.ceil((deadline - now) / 60000))
    : 0;
}

// One presentation decision for live notifications, independent of their sender.
function mayShowToast(locked, presentation, fullscreen, silent, critical) {
  if (locked || presentation) return false;
  if (critical) return true;
  return !fullscreen && !silent;
}

function permittedUrl(value) {
  const url = String(value || "").trim();
  if (
    url.length > 2048 ||
    Array.from(url).some(
      (char) => char.charCodeAt(0) < 32 || char.charCodeAt(0) === 127,
    )
  )
    return "";
  return /^(https?:\/\/[^\s]+|mailto:[^\s@]+@[^\s@]+)$/i.test(url) ? url : "";
}

// Qt.StyledText receives only markup produced here, never untrusted HTML.
// Neither images nor embedded resources are accepted in notification bodies.
function safeBody(value) {
  const source = String(value || "").slice(0, 16384);
  const escaped = (text) =>
    text
      .replace(
        /&(?!(?:amp|lt|gt|quot|apos|#\d{1,6}|#x[\da-f]{1,6});)/gi,
        "&amp;",
      )
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;");
  const tokens = source.split(/(<[^>]*>)/g);
  const stack = [];
  let result = "";
  for (const token of tokens) {
    if (!token.startsWith("<")) {
      result += escaped(token);
      continue;
    }
    if (/^<br\s*\/?\s*>$/i.test(token)) {
      result += "<br>";
      continue;
    }
    const open = token.match(/^<(b|i|u)>$/i);
    const link = token.match(/^<a\s+href\s*=\s*["']([^"']+)["']\s*>$/i);
    const close = token.match(/^<\/(b|i|u|a)\s*>$/i);
    if (open || link) {
      const name = open ? open[1].toLowerCase() : "a";
      if (stack.length > 8) continue;
      const href = link ? permittedUrl(link[1].replace(/&amp;/g, "&")) : "";
      if (link && !href) continue;
      stack.push(name);
      result += link
        ? `<a href="${href.replace(/&/g, "&amp;").replace(/"/g, "&quot;")}">`
        : `<${name}>`;
    } else if (close && stack[stack.length - 1] === close[1].toLowerCase()) {
      stack.pop();
      result += `</${close[1].toLowerCase()}>`;
    }
    // Unknown tags are ignored; no Qt rich-text resource loader is involved.
  }
  while (stack.length) result += `</${stack.pop()}>`;
  return result;
}

// Freedesktop `action-icons` uses the action identifier as a theme-icon name.
// Do not interpret untrusted identifiers as file paths.
function safeActionIcon(identifier, enabled) {
  const name = String(identifier || "");
  return enabled && /^[A-Za-z0-9][A-Za-z0-9_.-]{0,127}$/.test(name) ? name : "";
}

// Application policy fields are rendered in both Activity and the persistent
// app-settings view, so a policy never loses its recovery control.
function applicationFields() {
  return [
    {
      key: "popups",
      title: "Show popups",
      action: "NotificationCard.popup",
      inverted: true,
    },
    {
      key: "history",
      title: "Save history",
      action: "NotificationCard.history",
      inverted: true,
    },
    {
      key: "silent",
      title: "Quiet app",
      action: "NotificationCard.silent",
      inverted: false,
    },
    {
      key: "criticalOnly",
      title: "Critical only",
      action: "NotificationCard.criticalOnly",
      inverted: false,
    },
    {
      key: "privatePreview",
      title: "Hide preview",
      action: "NotificationCard.privatePreview",
      inverted: false,
    },
  ];
}

// Application identifiers are dynamic; the supported policy fields are not.
function validApplicationOverrides(value) {
  if (!value || typeof value !== "object" || Array.isArray(value)) return false;
  return Object.entries(value).every(([key, fields]) => {
    if (
      key.length > 264 ||
      !(key.startsWith("desktop:") || key.startsWith("name:")) ||
      key.endsWith(":") ||
      Array.from(key).some(
        (char) => char.charCodeAt(0) < 32 || char.charCodeAt(0) === 127,
      ) ||
      !fields ||
      typeof fields !== "object" ||
      Array.isArray(fields)
    )
      return false;
    return Object.entries(fields).every(([name, fieldValue]) =>
      name === "name"
        ? typeof fieldValue === "string" && fieldValue.length <= 256
        : applicationFields().some((entry) => entry.key === name) &&
          typeof fieldValue === "boolean",
    );
  });
}
