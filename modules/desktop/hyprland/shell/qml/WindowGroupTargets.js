// The compositor owns grouping; this only decides whether a directional
// group action is offered and which native group must be confirmed afterward.
function geometry(window) {
  const info = window?.lastIpcObject || {};
  if (
    !Array.isArray(info.at) ||
    !Array.isArray(info.size) ||
    info.at.length !== 2 ||
    info.size.length !== 2
  )
    return null;
  const [x, y] = info.at.map(Number);
  const [width, height] = info.size.map(Number);
  if (
    ![x, y, width, height].every(Number.isFinite) ||
    width <= 0 ||
    height <= 0
  )
    return null;
  return { x: x + width / 2, y, bottom: y + height };
}

function nearestGroup(windows, selected, direction) {
  if (
    !selected ||
    !["l", "r"].includes(direction) ||
    (selected.lastIpcObject || {}).floating ||
    ((selected.lastIpcObject || {}).grouped || []).length > 0
  )
    return null;
  const origin = geometry(selected);
  if (!origin) return null;
  const address = String((selected.lastIpcObject || {}).address || "");
  const workspace = selected.workspace?.id;
  const candidates = windows
    .map((window) => {
      const info = window.lastIpcObject || {};
      const rect = geometry(window);
      if (
        !rect ||
        info.floating ||
        window.workspace?.id !== workspace ||
        String(info.address || "") === address ||
        Math.min(rect.bottom, origin.bottom) <= Math.max(rect.y, origin.y)
      )
        return null;
      const distance = (rect.x - origin.x) * (direction === "r" ? 1 : -1);
      return distance > 0
        ? {
            distance,
            address: String(info.address || ""),
            grouped: info.grouped || [],
          }
        : null;
    })
    .filter(Boolean)
    .sort((a, b) => a.distance - b.distance);
  if (!candidates.length || !candidates[0].grouped.length) return null;
  // If independent groups are equally close, the direction is ambiguous.
  if (
    candidates.some(
      (candidate) =>
        candidate.distance === candidates[0].distance &&
        candidate.address !== candidates[0].address &&
        !candidates[0].grouped.includes(candidate.address),
    )
  )
    return null;
  return { address: candidates[0].address };
}

function joinedGroup(info, expectedAddress) {
  return (
    !!expectedAddress &&
    (info?.grouped || []).some(
      (address) =>
        String(address).toLowerCase() === expectedAddress.toLowerCase(),
    )
  );
}
