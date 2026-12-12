// Durable snapshots are deliberately inert: actions and sender references must
// never survive a Quickshell process or freedesktop notification service exit.
const version = 1;
const limit = 200;
const maxAgeMs = 14 * 24 * 60 * 60 * 1000;
const maxBytes = 2 * 1024 * 1024;

function snapshot(notification, recordId, when, read = false) {
  return {
    recordId,
    protocolId: Number(notification.id ?? notification.protocolId) || 0,
    appName: String(notification.appName || "SYSTEM").slice(0, 256),
    desktopEntry: String(notification.desktopEntry || "").slice(0, 256),
    // Icon names are safe to retain. Never copy sender image paths or bytes.
    appIcon: /^[A-Za-z0-9][A-Za-z0-9_.-]{0,255}$/.test(
      String(notification.appIcon || ""),
    )
      ? String(notification.appIcon)
      : "",
    summary: String(notification.summary || "").slice(0, 2048),
    body: String(notification.body || "").slice(0, 16384),
    urgency: Number(notification.urgency) || 0,
    when,
    read: Boolean(read),
    actions: [],
    hasInlineReply: false,
    image: "",
    historical: true,
  };
}

function utf8Bytes(text) {
  let size = 0;
  for (const character of text) {
    const point = character.codePointAt(0);
    size += point < 0x80 ? 1 : point < 0x800 ? 2 : point < 0x10000 ? 3 : 4;
  }
  return size;
}

function compact(records, now = Date.now()) {
  let current = Array.from(records || []).filter(
    (record) =>
      record &&
      typeof record.recordId === "string" &&
      Number.isFinite(record.when) &&
      record.when <= now + 60000 &&
      now - record.when <= maxAgeMs,
  );
  current = current.slice(-limit);
  const sizes = current.map((record) => utf8Bytes(JSON.stringify(record)));
  let bytes =
    utf8Bytes(JSON.stringify({ version, records: [] })) +
    sizes.reduce((total, size) => total + size, 0) +
    Math.max(0, sizes.length - 1);
  while (current.length > 0 && bytes > maxBytes) {
    bytes -= sizes.shift() + (current.length > 1 ? 1 : 0);
    current.shift();
  }
  return current;
}

function restore(text, now = Date.now()) {
  try {
    const decoded = JSON.parse(text);
    if (decoded.version !== version || !Array.isArray(decoded.records))
      return [];
    return compact(
      decoded.records.map((record) =>
        snapshot(record, record.recordId, record.when, record.read),
      ),
      now,
    );
  } catch (_) {
    return [];
  }
}

function serialize(records, now = Date.now()) {
  return JSON.stringify({ version, records: compact(records, now) });
}
