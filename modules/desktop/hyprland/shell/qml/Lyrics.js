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
