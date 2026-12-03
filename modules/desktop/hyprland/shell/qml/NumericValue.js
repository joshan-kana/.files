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
