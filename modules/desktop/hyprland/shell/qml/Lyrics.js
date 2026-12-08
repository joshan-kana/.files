// Locate the active line without scanning every lyric on each animation frame.
function currentIndex(lines, seconds) {
  if (!Array.isArray(lines) || lines.length === 0 || !Number.isFinite(seconds))
    return -1;
  let lo = 0;
  let hi = lines.length;
  while (lo < hi) {
    const middle = (lo + hi) >> 1;
    if (lines[middle].at <= seconds) lo = middle + 1;
    else hi = middle;
  }
  return lo - 1;
}

// Blank timed cues mark vocal pauses, not visible lyric rows. Keep their
// timestamps in the source while the displayed verse holds until the next one.
function vocalLines(lines) {
  return Array.isArray(lines) ? lines.filter((line) => !!line.text) : [];
}

// Follow the player's MPRIS clock without exposing its subsecond corrections
// as backwards jumps in word highlighting. Frames advance the same lyric
// position; the source remains authoritative for actual seeks and large drift.
function followPosition(previous, source, frameSeconds, rate) {
  if (!Number.isFinite(source)) return previous;
  if (!Number.isFinite(previous)) return source;
  if (!Number.isFinite(frameSeconds) || frameSeconds <= 0) return previous;
  const advance = frameSeconds * (Number.isFinite(rate) && rate > 0 ? rate : 1);
  const projected = previous + advance;
  const difference = source - projected;
  if (Math.abs(difference) > 1.5) return source;
  const correction = advance * 0.15;
  return projected + Math.max(-correction, Math.min(correction, difference));
}

function progress(from, to, seconds) {
  if (
    !Number.isFinite(from) ||
    !Number.isFinite(to) ||
    !Number.isFinite(seconds)
  )
    return 0;
  return to <= from
    ? Number(seconds >= to)
    : Math.max(0, Math.min(1, (seconds - from) / (to - from)));
}

// Match a recording across different MPRIS players without tying its
// calibration to any one application's identifiers.
function recordingKey(title, artist, album, duration) {
  const name = String(title || "")
    .normalize("NFKC")
    .trim()
    .toLowerCase();
  const performer = String(artist || "")
    .normalize("NFKC")
    .trim()
    .toLowerCase();
  if (!name || !performer) return "";
  const release = String(album || "")
    .normalize("NFKC")
    .trim()
    .toLowerCase();
  const seconds =
    Number.isFinite(duration) && duration > 0 ? Math.round(duration) : 0;
  return JSON.stringify([name, performer, release, seconds]);
}

function trackOffset(offsets, recording) {
  if (!recording || !offsets || !Object.keys(offsets).includes(recording))
    return 0;
  const value = offsets[recording];
  return Number.isInteger(value) ? value : 0;
}

// QML exposes nested lists as array-like sequences, not JavaScript arrays.
function hasEntries(items) {
  return items != null && typeof items.length === "number" && items.length > 0;
}

// Resolve presentation from actual per-line timing. An unavailable word array
// must never be animated as though it were word-synchronised.
function highlightMode(quality, preferred, hasWords) {
  if (preferred === "off" || quality === "plain") return "off";
  if (preferred === "word" && quality === "word" && hasWords) return "word";
  return "line";
}

function validHexColor(value) {
  return typeof value === "string" && /^#[0-9A-Fa-f]{6}$/.test(value);
}

function validHighlightColor(value, modes) {
  return (
    value !== null &&
    typeof value === "object" &&
    !Array.isArray(value) &&
    Object.keys(value).length === 2 &&
    modes.includes(value.mode) &&
    validHexColor(value.custom)
  );
}

// A verse remains current through its final word's trailing silence, until
// the next line begins. Explicit silent rows remain non-vocal.
function isCurrentLine(index, current, text) {
  return index === current && !!text;
}

function lyricOpacity(index, current, context, plain) {
  if (plain) return 0.85;
  if (current < 0)
    return index <= context ? Math.max(0.3, 0.85 - index * 0.18) : 0;
  if (index === current) return 1;
  const distance = Math.abs(index - current);
  return distance <= context ? Math.max(0.25, 0.66 - (distance - 1) * 0.16) : 0;
}

// The global motion preference and the word movement setting both gate lift.
function wordLift(fill, amplitude, enabled) {
  return enabled &&
    fill > 0 &&
    fill < 1 &&
    Number.isFinite(fill) &&
    Number.isFinite(amplitude) &&
    amplitude > 0
    ? -Math.sin(fill * Math.PI) * amplitude
    : 0;
}

function lyricFill(mode, from, to, seconds, current) {
  return mode === "word"
    ? progress(from, to, seconds)
    : mode === "line" && current
      ? 1
      : 0;
}

// The key is metadata-derived, not a player-specific or machine-specific ID.
function selectedRecord(records, recording) {
  if (!recording || !records || !Object.keys(records).includes(recording))
    return 0;
  const value = records[recording];
  return Number.isInteger(value) && value > 0 ? value : 0;
}
