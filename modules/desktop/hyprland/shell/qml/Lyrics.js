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

// Quickshell extrapolates the reported MPRIS position, but re-anchors that
// extrapolation on every poll. A player that publishes a one-second position
// therefore makes the reported value step backwards as stale readings arrive
// and jump forwards when it refreshes. Advance a local clock with the rendered
// frames instead, and converge it on the freshest reference the player showed.
const maxFrameSeconds = 0.25;
const settleSeconds = 1.5;
const stallSeconds = 2;
const snapSeconds = 1.5;
const catchupRate = 0.25;
const minPlaybackRate = 0.25;
const maxPlaybackRate = 4;
// A re-anchor pulls the reported position back by up to ~0.12 s per poll, so
// only a larger backward jump within one frame time is a real back-seek.
const seekSeconds = 0.22;
const seekSecondsPerFrame = 0.2;

function finiteOr(value, fallback) {
  return Number.isFinite(value) ? value : fallback;
}

function bounded(value, low, high) {
  return Math.max(low, Math.min(high, value));
}

function playbackRate(rate) {
  return Number.isFinite(rate) && rate > 0
    ? bounded(rate, minPlaybackRate, maxPlaybackRate)
    : 1;
}

// A reset (track change, pause/resume, start of rendering) adopts the reported
// position exactly and arms a short settling window.
function resetClock(position) {
  const seconds = Number.isFinite(position) ? Math.max(0, position) : 0;
  return {
    position: seconds,
    reference: seconds,
    source: Number.isFinite(position) ? position : NaN,
    idle: 0,
    settle: settleSeconds,
    stalled: false,
  };
}

// Advance the clock by one rendered frame. `state` is the previous clock,
// `source` the position the player reports, `frameSeconds` the rendered frame
// time and `rate` the playback rate. Stale readings never pull the clock
// backwards; a fresher reference is reached by a bounded catch-up.
function followPosition(state, source, frameSeconds = 0, rate = 1) {
  const previous =
    state && Number.isFinite(state.position) ? state : resetClock(0);
  const elapsed = bounded(finiteOr(frameSeconds, 0), 0, maxFrameSeconds);
  const speed = playbackRate(rate);
  const settle = finiteOr(previous.settle, 0);
  const reference = finiteOr(previous.reference, previous.position);

  if (!Number.isFinite(source)) {
    // A missing reading holds the clock instead of extrapolating through it.
    const idle = finiteOr(previous.idle, 0) + elapsed;
    return {
      position: previous.position,
      reference,
      source: previous.source,
      idle,
      settle: Math.max(0, settle - elapsed),
      stalled: !!previous.stalled || idle > stallSeconds,
    };
  }
  if (!Number.isFinite(previous.source)) return resetClock(source);

  const moved = source - previous.source;
  const progressing = moved > 0;
  const idle = progressing ? 0 : finiteOr(previous.idle, 0) + elapsed;

  if (previous.stalled) {
    // A source that resumes after a stall restarts the clock from its value.
    if (progressing) return resetClock(source);
    return {
      position: source,
      reference: source,
      source,
      idle,
      settle,
      stalled: true,
    };
  }
  if (!progressing && idle > stallSeconds) {
    // No forward progress while playing: the player is buffering. Hold at the
    // reported position until the source advances again.
    return {
      position: source,
      reference: source,
      source,
      idle,
      settle,
      stalled: true,
    };
  }

  const ahead = source - reference;
  if (ahead > snapSeconds || ahead < -snapSeconds) {
    // A seek or a long stall moved the reference out of range; adopt it.
    const adopted = resetClock(source);
    adopted.idle = idle;
    adopted.stalled = !progressing;
    adopted.settle = progressing ? settleSeconds : 0;
    return adopted;
  }

  let target;
  if (moved < -(seekSeconds + seekSecondsPerFrame * elapsed)) {
    // A sharp backward step is a real back-seek rather than a stale reading:
    // move the reference back while the clock catches down to it.
    target = source;
  } else {
    target = Math.max(reference + elapsed * speed, source);
  }

  let position = previous.position + elapsed * speed;
  const gap = target - position;
  if (gap > 0)
    position += settle > 0 ? gap : Math.min(gap, elapsed * speed * catchupRate);
  else if (gap < 0)
    position = Math.max(
      previous.position,
      position - Math.min(-gap, elapsed * speed * catchupRate),
    );

  return {
    position,
    reference: target,
    source,
    idle,
    settle: Math.max(0, settle - elapsed),
    stalled: false,
  };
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
