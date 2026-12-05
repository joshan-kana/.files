const assert = require("node:assert/strict");
const { test } = require("node:test");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const source = fs.readFileSync(
  path.join(
    __dirname,
    "../modules/desktop/hyprland/shell/qml/calendar_layout.js",
  ),
  "utf8",
);
const calendar = vm.runInNewContext(
  source +
    "\n({ checkLeapYear, getMonthDays, getNextMonthDays, getPrevMonthDays, getDateInXMonthsTime, getCalendarLayout })",
);

test("calendar month boundaries preserve Monday-first 42-cell geometry", () => {
  assert.equal(calendar.checkLeapYear(2024), true);
  assert.equal(calendar.checkLeapYear(2100), false);
  assert.equal(calendar.getMonthDays(2, 2024), 29);
  assert.equal(calendar.getPrevMonthDays(3, 2024), 29);
  assert.equal(calendar.getNextMonthDays(1, 2024), 29);

  const cells = calendar.getCalendarLayout(new Date(2026, 11, 2), true);
  assert.equal(cells.length, 6);
  assert.ok(cells.every((week) => week.length === 7));
  assert.equal(cells[0][0].day, 30);
  assert.equal(cells[0][0].today, -1);
  assert.equal(cells[0][2].day, 2);
  assert.equal(cells[0][2].today, 1);
});

test("calendar month offsets remain numerical and preserve the current-date identity", () => {
  const today = new Date(2026, 11, 2);
  assert.equal(calendar.getDateInXMonthsTime(0, today), today);
  const earlier = calendar.getDateInXMonthsTime(-14, today);
  assert.equal(earlier.getFullYear(), 2025);
  assert.equal(earlier.getMonth(), 9);
  const future = calendar.getDateInXMonthsTime(2, today);
  assert.equal(future.getFullYear(), 2027);
  assert.equal(future.getMonth(), 1);
});

test("clock formatting handles midnight, noon, and day boundaries", () => {
  const clock = vm.runInNewContext(
    fs.readFileSync(
      path.join(
        __dirname,
        "../modules/desktop/hyprland/shell/qml/ClockFormatting.js",
      ),
      "utf8",
    ) + "\n({ minutesLabel, wallClock, displayTime })",
  );
  for (const [minute, label] of [
    [0, "12:00 AM"],
    [7 * 60, "7:00 AM"],
    [720, "12:00 PM"],
    [22 * 60, "10:00 PM"],
    [1439, "11:59 PM"],
  ]) {
    assert.equal(clock.minutesLabel(minute), label);
    assert.equal(
      clock.wallClock(
        new Date(2026, 0, 1, Math.floor(minute / 60), minute % 60),
      ),
      label,
    );
  }
  assert.equal(clock.displayTime("00:00"), "12:00 AM");
  assert.equal(clock.displayTime("23:59"), "11:59 PM");
});
