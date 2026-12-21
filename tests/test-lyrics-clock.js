const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const { test } = require("node:test");

const source = fs.readFileSync(
  path.join(__dirname, "../modules/desktop/hyprland/shell/qml/Lyrics.js"),
  "utf8",
);
const { followPosition, resetClock } = vm.runInNewContext(
  `${source}\n({ followPosition, resetClock })`,
);

const FRAME = 1 / 60;

// Replays the measured spotify-player / Quickshell sawtooth. The player
// publishes a position quantized to one second and re-emits an unchanged
// PlaybackStatus about every 1.1 s, with one extra signal ~0.1 s later every
// ~9.0 s; Quickshell answers each signal with two position reads and
// re-anchors its extrapolated position on every reply. The reported value
// drifts back about 1 s over a cycle, drops about 0.1 s at each read and jumps
// forward about 0.9 s when the cycle wraps.
const POLL_SECONDS = 1.113;
const SECOND_READ_SECONDS = 0.101;
const CYCLE_SECONDS = 9.008;
const POLLS_PER_CYCLE = 8;
const REPORTED_AT_START = 122.101;
const TRUE_AT_START = 122.141;

function buildAnchors(seconds) {
  const anchors = [];
  let position = REPORTED_AT_START;
  for (let cycle = 0; cycle * CYCLE_SECONDS < seconds; cycle++) {
    const start = cycle * CYCLE_SECONDS;
    for (let poll = 0; poll <= POLLS_PER_CYCLE; poll++) {
      const at = start + poll * POLL_SECONDS;
      anchors.push(
        { at, position },
        { at: at + SECOND_READ_SECONDS, position },
      );
      position += 1;
    }
  }
  return anchors.sort((left, right) => left.at - right.at);
}

const anchors = buildAnchors(90);
const anchorTimes = anchors.map((anchor) => anchor.at);

function reportedAt(seconds) {
  let low = 0;
  let high = anchorTimes.length;
  while (low < high) {
    const middle = (low + high) >> 1;
    if (anchorTimes[middle] <= seconds) low = middle + 1;
    else high = middle;
  }
  const anchor = anchors[Math.max(0, low - 1)];
  return anchor.position + (seconds - anchor.at);
}

// The playback position the reported value drifts behind.
function truePosition(seconds) {
  return TRUE_AT_START + seconds;
}

function simulate(start, end, reported, rate = 1) {
  let clock = resetClock(reported(start));
  const frames = [{ at: start, state: clock }];
  const count = Math.round((end - start) / FRAME);
  for (let index = 0; index < count; index++) {
    const at = start + index * FRAME;
    clock = followPosition(clock, reported(at), FRAME, rate);
    frames.push({ at: at + FRAME, state: clock });
  }
  return frames;
}

function steps(frames) {
  return frames.slice(1).map((frame, index) => ({
    at: frame.at,
    step: frame.state.position - frames[index].state.position,
  }));
}

test("the fixture reproduces the measured reported sawtooth", () => {
  const frames = simulate(4.5, 30, reportedAt);
  const reported = frames.slice(1).map((frame, index) => ({
    step: reportedAt(frame.at) - reportedAt(frames[index].at),
  }));
  assert.ok(reported.some((entry) => entry.step < 0));
  assert.ok(reported.some((entry) => entry.step > 0.5));
});

test("the lyric clock never steps backwards or jumps through the sawtooth", () => {
  const frames = simulate(4.5, 30, reportedAt);
  const moves = steps(frames);
  assert.equal(moves.filter((move) => move.step < 0).length, 0);
  const largest = Math.max(...moves.map((move) => move.step));
  assert.ok(largest <= 1.25 * FRAME + 1e-9, `largest step ${largest}`);
  const lag = Math.max(
    ...frames.map((frame) => truePosition(frame.at) - frame.state.position),
  );
  assert.ok(lag <= 0.55, `worst lag ${lag}`);
  const last = frames.at(-1);
  assert.ok(Math.abs(truePosition(last.at) - last.state.position) <= 0.1);
});

test("a reset locks onto a fresh reading inside the settling window", () => {
  const frames = simulate(8.2, 9.4, reportedAt);
  const last = frames.at(-1);
  assert.ok(Math.abs(truePosition(last.at) - last.state.position) <= 0.1);
});

test("seeks beyond the snap threshold adopt the reported position", () => {
  const settled = simulate(4.5, 12, reportedAt).at(-1).state;
  for (const offset of [-3, -1.6, 1.6, 5]) {
    const target = settled.reference + offset;
    const next = followPosition(settled, target, FRAME, 1);
    assert.ok(
      Math.abs(next.position - target) <= 1e-9,
      `offset ${offset} reached ${next.position} instead of ${target}`,
    );
  }
});

test("a small back-seek converges within one cycle and never steps back", () => {
  const seekAt = 12;
  const seek = -0.4;
  const shifted = (seconds) =>
    reportedAt(seconds) + (seconds >= seekAt ? seek : 0);
  const frames = simulate(4.5, 26, shifted);
  const moves = steps(frames).filter((move) => move.at > seekAt);
  assert.equal(moves.filter((move) => move.step < 0).length, 0);
  const settled = frames.find((frame) => frame.at >= 15.5).state;
  assert.ok(Math.abs(settled.position - settled.reference) <= 0.05);
  const last = frames.at(-1);
  assert.ok(
    Math.abs(truePosition(last.at) + seek - last.state.position) <= 0.1,
  );
});

test("a reading below the re-anchor pull cannot pull the clock backwards", () => {
  const frames = simulate(
    4.5,
    20,
    (seconds) => reportedAt(seconds) - (seconds >= 12 ? 0.1 : 0),
  );
  const moves = steps(frames);
  assert.equal(moves.filter((move) => move.step < 0).length, 0);
  for (const frame of frames.filter((entry) => entry.at >= 12)) {
    const drift = frame.state.position - (truePosition(frame.at) - 0.1);
    assert.ok(Math.abs(drift) <= 0.2, `drift ${drift} at ${frame.at}`);
  }
});

test("a stalled source freezes the clock and resumes when it advances", () => {
  const stallAt = 12;
  const frozen = reportedAt(stallAt);
  const held = (seconds) => (seconds <= stallAt ? reportedAt(seconds) : frozen);
  const frames = simulate(4.5, 18, held);
  for (const frame of frames.filter((entry) => entry.at >= stallAt + 2))
    assert.equal(frame.state.position, frozen);
  let clock = frames.at(-1).state;
  for (let frame = 1; frame <= 30; frame++)
    clock = followPosition(clock, frozen + frame * FRAME, FRAME, 1);
  assert.ok(clock.position > frozen + 0.4);
});

test("pause and resume use the reported position exactly", () => {
  const paused = resetClock(42.375);
  assert.equal(paused.position, 42.375);
  let clock = paused;
  for (let frame = 0; frame < 120; frame++) clock = resetClock(42.375);
  assert.equal(clock.position, 42.375);
  const resumed = followPosition(clock, 42.375, FRAME, 1);
  assert.ok(resumed.position >= 42.375);
  assert.ok(resumed.position <= 42.375 + FRAME);
});

test("a track change resets without inheriting clock state", () => {
  let clock = resetClock(180);
  for (let frame = 0; frame < 300; frame++)
    clock = followPosition(clock, 180, FRAME, 1);
  assert.equal(clock.stalled, true);
  const next = resetClock(0.25);
  assert.equal(next.position, 0.25);
  assert.equal(next.reference, 0.25);
  assert.equal(next.idle, 0);
  assert.equal(next.stalled, false);
  const following = followPosition(next, 0.25 + FRAME, FRAME, 1);
  assert.ok(Math.abs(following.position - (0.25 + FRAME)) <= 1e-9);
});

test("the clock advances at the playback rate", () => {
  const rate = 1.5;
  const linear = (seconds) => 10 + (seconds - 4) * rate;
  const frames = simulate(4, 14, linear, rate);
  const last = frames.at(-1);
  assert.ok(Math.abs(last.state.position - linear(last.at)) <= 0.01);
  for (const move of steps(frames))
    assert.ok(move.step <= rate * FRAME * 1.2501 + 1e-9);
  for (const invalid of [0, -1, NaN, Infinity]) {
    const fallback = simulate(4, 6, (seconds) => 10 + (seconds - 4), invalid);
    const end = fallback.at(-1);
    assert.ok(
      Math.abs(end.state.position - (10 + end.at - 4)) <= 0.01,
      `rate ${invalid} fell back to ${end.state.position}`,
    );
  }
});

test("missing or invalid timestamps keep the clock stable", () => {
  const settled = simulate(4.5, 8, reportedAt).at(-1).state;
  const held = followPosition(settled, NaN, FRAME, 1);
  assert.equal(held.position, settled.position);
  const noFrame = followPosition(settled, settled.source + FRAME, NaN, 1);
  assert.ok(Number.isFinite(noFrame.position));
  assert.ok(noFrame.position >= settled.position);
  assert.equal(followPosition(null, 3, FRAME, 1).position, 3);
  assert.equal(resetClock(NaN).position, 0);
  assert.equal(resetClock(-5).position, 0);
});
