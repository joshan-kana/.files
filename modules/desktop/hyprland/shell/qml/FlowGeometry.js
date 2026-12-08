// Shared painted-geometry transitions for measured action and tile flows.
// Each flow owns row allocation; interpolation cannot feed painted sizes back
// into destination measurements.
function sameDestination(previous, next) {
  return (
    previous.positions.length === next.positions.length &&
    previous.positions.every((entry, index) => {
      const other = next.positions[index];
      return (
        entry.item === other.item &&
        ["x", "y", "width", "height"].every(
          (key) => Math.abs(entry[key] - other[key]) < 0.01,
        )
      );
    }) &&
    Math.abs(previous.height - next.height) < 0.01
  );
}

function painted(item, departure, destination, progress) {
  const goal = destination.positions.find((entry) => entry.item === item);
  if (!goal) return null;
  const start =
    departure.positions.find((entry) => entry.item === item) || goal;
  const blend = (a, b) => a + (b - a) * progress;
  return {
    x: blend(start.x, goal.x),
    y: blend(start.y, goal.y),
    width: blend(start.width, goal.width),
    height: blend(start.height, goal.height),
  };
}

function freeze(destination, current, height) {
  return {
    positions: destination.positions.map((entry) => {
      const bounds = current(entry.item);
      return {
        item: entry.item,
        x: bounds.x,
        y: bounds.y,
        width: bounds.width,
        height: bounds.height,
      };
    }),
    height,
  };
}

function rebase(next, previous, current, paintedHeight, sourceFor) {
  return {
    positions: next.positions.map((entry) => {
      const old = previous.some((candidate) => candidate.item === entry.item)
        ? current(entry.item)
        : entry;
      return {
        item: entry.item,
        x: sourceFor(old.x, entry.x),
        y: sourceFor(old.y, entry.y),
        width: sourceFor(old.width, entry.width),
        height: sourceFor(old.height, entry.height),
      };
    }),
    height: sourceFor(paintedHeight, next.height),
  };
}
