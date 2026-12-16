// Keep presentation bounded independently of the service's durable log.
function lines(output, limit = 96) {
  const terminalEscape = String.fromCharCode(27);
  const bell = String.fromCharCode(7);
  const text = String(output || "")
    .replace(
      new RegExp(
        `${terminalEscape}\\][^${bell}]*(?:${bell}|${terminalEscape}\\\\)`,
        "g",
      ),
      "",
    )
    .replace(new RegExp(`${terminalEscape}\\[[0-?]*[ -/]*[@-~]`, "g"), "")
    .replace(/\r\n?/g, "\n");
  return text
    .split("\n")
    .map((line) => line.replace(/\s+$/, "").slice(0, 320))
    .filter((line) => line.trim().length > 0)
    .slice(-Math.max(1, limit));
}
