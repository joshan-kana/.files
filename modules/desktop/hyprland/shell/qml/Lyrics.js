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
  if (
    !recording ||
    !offsets ||
    !Object.hasOwn(offsets, recording)
  )
    return 0;
  const value = offsets[recording];
  return Number.isInteger(value) ? value : 0;
}
