const { test } = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const source = fs.readFileSync(
  path.join(
    __dirname,
    "../modules/desktop/hyprland/shell/qml/WindowGroupTargets.js",
  ),
  "utf8",
);
const groups = vm.runInNewContext(source + "\n({nearestGroup,joinedGroup})");

function window(
  address,
  x,
  y,
  width = 100,
  height = 100,
  grouped = [],
  workspace = 1,
  floating = false,
) {
  return {
    workspace: { id: workspace },
    lastIpcObject: {
      address,
      at: [x, y],
      size: [width, height],
      grouped,
      floating,
    },
  };
}

test("left and right actions target the adjacent native group, not any group on the workspace", () => {
  const left = window("0x1", 0, 0, 100, 100, ["0x1", "0x3"]);
  const selected = window("0x2", 120, 0);
  const right = window("0x3", 250, 0, 100, 100, ["0x3", "0x4"]);
  assert.equal(
    groups.nearestGroup([left, selected, right], selected, "l").address,
    "0x1",
  );
  assert.equal(
    groups.nearestGroup([left, selected, right], selected, "r").address,
    "0x3",
  );
  assert.equal(groups.nearestGroup([left, selected], selected, "r"), null);
  assert.equal(
    groups.nearestGroup([left, selected, right], selected, "up"),
    null,
  );
});

test("ungrouped neighbors, floating windows, unrelated workspaces and non-overlapping rows cannot enable group joins", () => {
  const selected = window("0x2", 150, 0);
  const adjacent = window("0x5", 250, 0);
  const group = window("0x3", 350, 0, 100, 100, ["0x3", "0x4"]);
  assert.equal(
    groups.nearestGroup([selected, adjacent, group], selected, "r"),
    null,
  );
  assert.equal(
    groups.nearestGroup([selected, group], selected, "r").address,
    "0x3",
  );
  assert.equal(
    groups.nearestGroup(
      [selected, window("0x9", 210, 120, 100, 100, ["0x9"])],
      selected,
      "r",
    ),
    null,
  );
  assert.equal(
    groups.nearestGroup(
      [selected, window("0x9", 210, 0, 100, 100, ["0x9"], 2)],
      selected,
      "r",
    ),
    null,
  );
  assert.equal(
    groups.nearestGroup(
      [selected, window("0x9", 210, 0, 100, 100, ["0x9"], 1, true)],
      selected,
      "r",
    ),
    null,
  );
  assert.equal(groups.nearestGroup([group, selected], group, "l"), null);
  assert.equal(
    groups.nearestGroup(
      [group, window("0x8", 150, 0, 100, 100, [], 1, true)],
      window("0x8", 150, 0, 100, 100, [], 1, true),
      "r",
    ),
    null,
  );
});

test("multi-window groups are unambiguous but overlapping independent groups are not", () => {
  const selected = window("0x2", 100, 0);
  const a = window("0x3", 230, 0, 100, 100, ["0x3", "0x4"]);
  const b = window("0x4", 230, 0, 100, 100, ["0x3", "0x4"]);
  assert.equal(
    groups.nearestGroup([selected, a, b], selected, "r").address,
    "0x3",
  );
  const other = window("0x5", 230, 0, 100, 100, ["0x5"]);
  assert.equal(groups.nearestGroup([selected, a, other], selected, "r"), null);
  assert.equal(
    groups.nearestGroup(
      [selected, window("0x0", 250, 0, -1, 100, ["0x0"])],
      selected,
      "r",
    ),
    null,
  );
});

test("confirmation only succeeds after compositor readback includes the expected group member", () => {
  assert.equal(groups.joinedGroup({ grouped: ["0x2", "0x3"] }, "0x3"), true);
  assert.equal(groups.joinedGroup({ grouped: ["0x2", "0x3"] }, "0x4"), false);
  assert.equal(
    groups.joinedGroup({ grouped: ["0XABC", "0x2"] }, "0xabc"),
    true,
  );
  assert.equal(groups.joinedGroup({ grouped: [] }, "0x3"), false);
  assert.equal(groups.joinedGroup({}, ""), false);
});
