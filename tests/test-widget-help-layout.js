const { test } = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const source = fs.readFileSync(
  path.join(__dirname, "../modules/desktop/hyprland/shell/qml/WidgetHelp.qml"),
  "utf8",
);

test("Help scrolls by measured row geometry, including variable-height entries", () => {
  const body = source
    .split("function scrollHints(rows: int): void {")[1]
    ?.split("\n    }")[0];
  assert.ok(body, "shared help scroll function exists");
  const scroll = new Function("rows", "scope", "with (scope) {" + body + "}");
  const positions = [48, 84, 151, 188, 240];
  const scope = {
    open: true,
    hintRepeater: {
      count: positions.length,
      itemAt: (index) => ({ y: positions[index] }),
    },
    hintsViewport: { contentY: 0, contentHeight: 330, height: 155 },
    Math,
  };
  scroll(1, scope);
  assert.equal(scope.hintsViewport.contentY, 36);
  scroll(1, scope);
  assert.equal(scope.hintsViewport.contentY, 103);
  scroll(-1, scope);
  assert.equal(scope.hintsViewport.contentY, 36);
  scroll(4, scope);
  assert.equal(scope.hintsViewport.contentY, 175);
  scope.open = false;
  scroll(-1, scope);
  assert.equal(scope.hintsViewport.contentY, 175);
});

test("Help stacks long shortcuts rather than drawing over descriptions", () => {
  assert.match(
    source,
    /readonly property bool stacked: shortcutHint\.implicitWidth > width \* 0\.48/,
  );
  assert.match(
    source,
    /height: stacked \? shortcutHint\.implicitHeight \+ help\.theme\.spacing1 \+ description\.implicitHeight/,
  );
  assert.match(
    source,
    /x: helpBinding\.stacked \? 0 : Math\.min\(helpBinding\.width \* 0\.48/,
  );
  assert.match(source, /wrapMode: Text\.WordWrap/);
});
