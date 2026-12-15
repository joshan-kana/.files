const weekDays = [
  // Week columns start on Monday.
  { day: "Mo", today: 0 },
  { day: "Tu", today: 0 },
  { day: "We", today: 0 },
  { day: "Th", today: 0 },
  { day: "Fr", today: 0 },
  { day: "Sa", today: 0 },
  { day: "Su", today: 0 },
];

function getDateInXMonthsTime(x, currentDate) {
  // Drive today from SystemClock so an open calendar updates at midnight.
  if (x === 0) return currentDate; // If x is 0, return the current date

  var targetMonth = currentDate.getMonth() + x; // Calculate the target month
  var targetYear = currentDate.getFullYear(); // Get the current year

  // Adjust the year and month if necessary
  targetYear += Math.floor(targetMonth / 12);
  targetMonth = ((targetMonth % 12) + 12) % 12;

  // Create a new date object with the target year and month
  var targetDate = new Date(targetYear, targetMonth, 1);

  // Set the day to the last day of the month to get the desired date
  // targetDate.setDate(0);

  return targetDate;
}

function getCalendarLayout(dateObject, highlight) {
  if (!dateObject) dateObject = new Date();
  const day = dateObject.getDate();
  const month = dateObject.getMonth();
  const year = dateObject.getFullYear();
  const first = new Date(year, month, 1, 12);
  const offset = (first.getDay() + 6) % 7;
  return Array.from({ length: 6 }, (_, row) =>
    Array.from({ length: 7 }, (_, column) => {
      const date = new Date(year, month, 1 - offset + row * 7 + column, 12);
      return {
        day: date.getDate(),
        today:
          date.getMonth() !== month
            ? -1
            : highlight && date.getDate() === day
              ? 1
              : 0,
      };
    }),
  );
}
