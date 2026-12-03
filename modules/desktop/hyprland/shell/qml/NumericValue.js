// A numeric entry is validated before reaching the owning setting or service.
// Presets and increment buttons are navigation conveniences, not legal-value lists.
function parse(text, minimum, maximum, integer) {
  const input = String(text).trim();
  if (
    !(integer
      ? /^-?\d+$/.test(input)
      : /^-?(?:\d+(?:\.\d*)?|\.\d+)$/.test(input))
  )
    return {
      valid: false,
      reason: "Enter a " + (integer ? "whole " : "") + "number",
    };
  const value = Number(input);
  if (!Number.isFinite(value) || (integer && !Number.isSafeInteger(value)))
    return { valid: false, reason: "Number is out of range" };
  if (value < minimum || value > maximum)
    return { valid: false, reason: "Allowed: " + minimum + " to " + maximum };
  return { valid: true, value };
}

function display(value, integer) {
  return integer
    ? String(Math.round(value))
    : String(Number(Number(value).toFixed(3)));
}

// Local times can be entered as either 24-hour or 12-hour clocks.
function parseClock(text) {
  const match = String(text)
    .trim()
    .match(/^(\d{1,2}):([0-5]\d)\s*(am|pm)?$/i);
  if (!match)
    return { valid: false, reason: "Enter a time such as 10:30 PM or 22:30" };
  const hours = Number(match[1]);
  const meridiem = match[3] ? match[3].toLowerCase() : "";
  if (meridiem ? hours < 1 || hours > 12 : hours > 23)
    return { valid: false, reason: "Hour is outside the valid clock range" };
  return {
    valid: true,
    value: meridiem
      ? ((hours % 12) + (meridiem === "pm" ? 12 : 0)) * 60 + Number(match[2])
      : hours * 60 + Number(match[2]),
  };
}
