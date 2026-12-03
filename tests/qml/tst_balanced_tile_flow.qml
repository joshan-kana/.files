pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import "../../modules/desktop/hyprland/shell/qml" as Desktop

TestCase {
    id: testCase
    name: "BalancedTileFlow"
    when: windowShown
    width: 1200
    height: 1200

    Desktop.BalancedTileFlow {
        id: tiles
        width: testCase.panelWidth
        spacing: 8
        textScale: testCase.fontScale
    }

    property real panelWidth: 1120
    property real fontScale: 1

    Desktop.BalancedTileFlow {
        id: repeatedTiles
        width: testCase.panelWidth
        spacing: 8
        textScale: testCase.fontScale
        itemCount: styleRepeater.count
        Repeater {
            id: styleRepeater
            model: 7
            delegate: Rectangle {
                required property int index
                width: repeatedTiles.cellWidthAt(index)
                height: 72
            }
        }
    }

    Component {
        id: tileComponent
        Rectangle {
            width: tiles.cellWidth(this)
            height: 72
        }
    }

    function checkLayout(count: int, panel: real, scale: real): void {
        panelWidth = panel;
        fontScale = scale;
        const added = [];
        for (let index = 0; index < count; index++)
            added.push(tileComponent.createObject(tiles));
        compare(tiles.children.length, count);
        tiles.forceLayout();
        const columns = tiles.columns;
        verify(columns <= 5, "No tile row may contain more than five actions");
        const rows = tiles.rows;
        const widerRows = count % rows;
        const wideCells = widerRows === 0 ? count : widerRows * columns;
        let expectedY = 0;
        let first = 0;

        for (let row = 0; row < rows; row++) {
            const size = widerRows === 0 || row < widerRows ? columns : columns - 1;
            const cell = Math.floor((panel - (size - 1) * tiles.spacing) / size);
            for (let column = 0; column < size; column++) {
                const tile = added[first + column];
                verify(tile !== null);
                tryCompare(tile, "width", cell);
                tryCompare(tile, "x", column * (cell + tiles.spacing));
                tryCompare(tile, "y", expectedY);
            }
            const last = added[first + size - 1];
            verify(panel - (last.x + last.width) < size + 0.01);
            first += size;
            expectedY += 72 + tiles.spacing;
        }
        compare(first, count);
        tryVerify(() => tiles.height >= expectedY - tiles.spacing && tiles.height <= expectedY, 5000, "Flow height must contain every tile without extra rows");

        for (const tile of added)
            tile.destroy();
        tryVerify(() => tiles.children.length === 0);
    }

    // Seven atmosphere styles should form two balanced rows at the normal
    // Controls detail width rather than an orphan third row.
    function test_atmosphereStyles(): void {
        panelWidth = 1120;
        fontScale = 1;
        const items = [];
        for (let index = 0; index < 7; index++)
            items.push(tileComponent.createObject(tiles));
        tiles.forceLayout();
        compare(tiles.rows, 2);
        compare(tiles.columns, 4);
        for (let index = 0; index < 4; index++)
            tryCompare(items[index], "y", 0);
        for (let index = 4; index < 7; index++)
            tryCompare(items[index], "y", 80);
        verify(tiles.width - (items[6].x + items[6].width) < 4);
        for (const item of items)
            item.destroy();
        tryVerify(() => tiles.children.length === 0);
    }

    // Repeater contributes a nonvisual child to Flow; seven visible choices
    // must still fill two rows, not reserve a phantom eighth slot.
    function test_repeaterRowsFillAvailableWidth(): void {
        for (const panel of [1120, 860, 560]) {
            panelWidth = panel;
            fontScale = 1;
            repeatedTiles.forceLayout();
            const expectedRows = Math.ceil(styleRepeater.count / repeatedTiles.capacity);
            compare(repeatedTiles.rows, expectedRows);
            const firstRowCount = repeatedTiles.columns;
            const lastTile = styleRepeater.itemAt(styleRepeater.count - 1);
            verify(lastTile !== null);
            tryVerify(() => repeatedTiles.width - (lastTile.x + lastTile.width) < 5, 5000, "The final row must reach the panel's trailing edge");
            if (panel === 1120) {
                compare(firstRowCount, 4);
                compare(repeatedTiles.rows, 2);
                compare(lastTile.y, 80);
                verify(lastTile.width > styleRepeater.itemAt(0).width, "Three items on the last row must each be wider than four on the first");
            }
        }
    }

    function test_dynamicRows(): void {
        for (const count of [1, 2, 6, 7, 8, 9, 10, 13, 14, 15, 16, 20]) {
            for (const panel of [420, 560, 860, 1120]) {
                for (const scale of [1, 1.25, 1.5, 2])
                    checkLayout(count, panel, scale);
            }
        }
    }
}
