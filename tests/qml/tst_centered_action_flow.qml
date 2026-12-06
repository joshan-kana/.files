pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import "../../modules/desktop/hyprland/shell/qml" as Desktop

Item {
    width: 800
    height: 400

    Desktop.CenteredActionFlow {
        id: flow
        width: 500
        spacing: 10
        Rectangle {
            id: first
            implicitWidth: 120
            width: implicitWidth
            height: 40
        }
        Rectangle {
            id: second
            implicitWidth: 180
            width: implicitWidth
            height: 50
        }
        Rectangle {
            id: third
            implicitWidth: 90
            width: implicitWidth
            height: 30
        }
    }

    Desktop.CenteredActionFlow {
        id: filled
        fillWidth: true
        y: 150
        width: 500
        spacing: 10
        Rectangle {
            id: fillFirst
            implicitWidth: 120
            width: filled.actionWidth(fillFirst)
            height: 40
        }
        Rectangle {
            id: fillSecond
            implicitWidth: 180
            width: filled.actionWidth(fillSecond)
            height: 50
        }
        Rectangle {
            id: fillThird
            implicitWidth: 90
            width: filled.actionWidth(fillThird)
            // A width-sensitive child exposes its target geometry before any
            // painted rectangle changes; wrapping never feeds on motion.
            function layoutHeightForWidth(proposedWidth: real): real {
                return proposedWidth < 100 ? 60 : 30;
            }
            height: filled.rowHeight(fillThird)
        }
    }

    Desktop.CenteredActionFlow {
        id: toolbar
        y: 250
        width: 530
        spacing: 10
        fillWidth: true
        property bool named: true
        Rectangle {
            id: one
            implicitWidth: toolbar.named ? 140 : 55
            width: toolbar.actionWidth(one)
            height: 40
        }
        Rectangle {
            id: two
            implicitWidth: toolbar.named ? 160 : 55
            width: toolbar.actionWidth(two)
            height: 40
        }
        Rectangle {
            id: three
            implicitWidth: toolbar.named ? 150 : 55
            width: toolbar.actionWidth(three)
            height: 40
        }
        Rectangle {
            id: four
            implicitWidth: toolbar.named ? 100 : 55
            width: toolbar.actionWidth(four)
            height: 40
        }
        Rectangle {
            id: five
            implicitWidth: toolbar.named ? 140 : 55
            width: toolbar.actionWidth(five)
            height: 40
        }
        Rectangle {
            id: six
            implicitWidth: toolbar.named ? 150 : 55
            width: toolbar.actionWidth(six)
            height: 40
        }
    }

    Desktop.CenteredActionFlow {
        id: equalized
        y: 320
        width: 360
        fillWidth: true
        equalWidth: true
        spacing: 10
        Rectangle {
            id: shortAction
            implicitWidth: 145
            implicitHeight: 40
            width: equalized.actionWidth(this)
            height: equalized.rowHeight(this)
        }
        Rectangle {
            id: tallAction
            implicitWidth: 130
            implicitHeight: 68
            width: equalized.actionWidth(this)
            height: equalized.rowHeight(this)
        }
        Rectangle {
            id: mediumAction
            implicitWidth: 155
            implicitHeight: 51
            width: equalized.actionWidth(this)
            height: equalized.rowHeight(this)
        }
    }

    Rectangle {
        id: unplaced
        implicitWidth: 77
        implicitHeight: 39
        width: flow.actionWidth(unplaced)
        height: flow.rowHeight(unplaced)
    }

    TestCase {
        name: "CenteredActionFlow"
        when: windowShown

        function test_unplacedActionStartsFromNaturalGeometry() {
            compare(flow.actionWidth(unplaced), unplaced.implicitWidth);
            compare(flow.rowHeight(unplaced), unplaced.implicitHeight);
            compare(unplaced.width, unplaced.implicitWidth);
            compare(unplaced.height, unplaced.implicitHeight);
        }

        function test_rowHeightRespectsAnIndependentMinimum() {
            const original = equalized.minimumRowHeight;
            const floor = Math.max(shortAction.implicitHeight, tallAction.implicitHeight, mediumAction.implicitHeight) + 17;
            equalized.minimumRowHeight = floor;
            try {
                tryVerify(() => equalized.rowHeight(shortAction) >= floor);
                for (const action of [shortAction, tallAction, mediumAction]) {
                    verify(action.height >= floor, "every child receives the shared row floor");
                    verify(action.y >= 0 && action.y + action.height <= equalized.implicitHeight, "row floor keeps its children inside the parent");
                }
            } finally {
                equalized.minimumRowHeight = original;
            }
        }

        function test_equalWidth() {
            for (const row of equalized.rows) {
                const actions = row.items.map(entry => entry.item);
                for (const action of actions) {
                    verify(Math.abs(action.width - actions[0].width) < 0.01, "actions in one row share a width");
                    verify(action.x >= -0.01 && action.x + action.width <= equalized.width + 0.01, "equal row stays within width");
                }
            }
            verify(equalized.implicitHeight >= Math.max(shortAction.y + shortAction.height, tallAction.y + tallAction.height, mediumAction.y + mediumAction.height));
        }

        function test_fillWidth(): void {
            tryCompare(fillFirst, "x", 0);
            tryVerify(() => Math.abs(fillThird.x + fillThird.width - filled.width) < 0.01);
            verify(fillFirst.width > fillFirst.implicitWidth);
            filled.width = 340;
            tryVerify(() => Math.abs(fillSecond.x + fillSecond.width - filled.width) < 0.01);
            tryCompare(fillThird, "x", 0);
            tryCompare(fillThird, "width", 340);
            tryCompare(fillThird, "height", 30);
            filled.width = 80;
            tryCompare(fillThird, "width", 80);
            tryCompare(fillThird, "height", 60);
            filled.width = 500;
            tryVerify(() => Math.abs(fillThird.x + fillThird.width - filled.width) < 0.01);
        }

        function test_fillWidthSharesFreeSpaceWithoutLabelBias() {
            const initialWidth = toolbar.width;
            const originalNamed = toolbar.named;
            try {
                toolbar.width = 920;
                for (const named of [true, false]) {
                    toolbar.named = named;
                    tryVerify(() => !toolbar.moving);
                    compare(toolbar.rows.length, 1);
                    const items = toolbar.rows[0].items.map(entry => entry.item);
                    const spare = (toolbar.width - items.reduce((sum, item) => sum + item.implicitWidth, 0) - toolbar.spacing * (items.length - 1)) / items.length;
                    for (const item of items) {
                        verify(Math.abs(item.width - item.implicitWidth - spare) < 0.1, "free width is shared evenly, not in proportion to the current label length");
                    }
                }
            } finally {
                toolbar.named = originalNamed;
                toolbar.width = initialWidth;
            }
        }

        function test_reflowRowsContainEveryPaintedControl(): void {
            const members = [one, two, three, four, five, six];
            try {
                for (const named of [true, false]) {
                    toolbar.named = named;
                    for (const width of [240, 300, 380, 530, 680, 920]) {
                        toolbar.width = width;
                        for (const row of toolbar.rows) {
                            const items = row.items.map(entry => entry.item);
                            const first = items[0];
                            for (const item of items) {
                                verify(Math.abs(item.y - first.y) < 0.01, "one painted top per row");
                                verify(item.y + item.height <= toolbar.implicitHeight + 0.01, "button escapes its own surface");
                                verify(item.x >= -0.01 && item.x + item.width <= width + 0.01, "button escapes measured width");
                            }
                        }
                        for (let i = 1; i < toolbar.rows.length; i++) {
                            const previous = toolbar.rows[i - 1].items.map(entry => entry.item);
                            const following = toolbar.rows[i].items.map(entry => entry.item);
                            const previousBottom = Math.max(...previous.map(item => item.y + item.height));
                            const nextTop = Math.min(...following.map(item => item.y));
                            verify(previousBottom + toolbar.spacing <= nextTop + 0.01, "adjacent rows collide");
                        }
                    }
                }
            } finally {
                toolbar.named = true;
                toolbar.width = 530;
            }
        }

        function test_labelModeUsesItsOwnNaturalFootprint(): void {
            toolbar.width = 530;
            toolbar.named = true;
            tryCompare(toolbar, "height", 90);
            compare(toolbar.rows.length, 2);
            toolbar.named = false;
            tryCompare(toolbar, "height", 40);
            compare(toolbar.rows.length, 1);
            verify(one.width > one.implicitWidth, "Minimal actions fill the complete row");
            verify(Math.abs(six.x + six.width - toolbar.width) < 0.01);
            toolbar.named = true;
            tryCompare(toolbar, "height", 90);
        }

        function test_filledRowsReflowWithoutDeadGutters(): void {
            toolbar.width = 530;
            toolbar.named = true;
            tryCompare(one, "x", 0);
            tryCompare(three, "y", 0);
            tryCompare(four, "y", 50);
            tryVerify(() => Math.abs(three.x + three.width - toolbar.width) < 0.01);
            tryVerify(() => Math.abs(six.x + six.width - toolbar.width) < 0.01);
            toolbar.width = 360;
            tryCompare(one, "x", 0);
            tryCompare(three, "y", 50);
            tryCompare(five, "y", 100);
            tryVerify(() => Math.abs(two.x + two.width - toolbar.width) < 0.01);
            tryVerify(() => Math.abs(four.x + four.width - toolbar.width) < 0.01);
            tryVerify(() => Math.abs(six.x + six.width - toolbar.width) < 0.01);
            toolbar.named = false;
            tryCompare(four, "y", 50);
            tryCompare(six, "y", 50);
            tryVerify(() => Math.abs(three.x + three.width - toolbar.width) < 0.01);
            tryVerify(() => Math.abs(six.x + six.width - toolbar.width) < 0.01);
            toolbar.named = true;
            tryCompare(three, "y", 50);
            toolbar.width = 530;
        }

        function test_rowsFillAtVariedWidthsAndVisibility(): void {
            const items = [one, two, three, four, five, six];
            for (const named of [false, true]) {
                toolbar.named = named;
                for (const hidden of [[], [two], [two, five]]) {
                    for (const item of items)
                        item.visible = !hidden.includes(item);
                    for (const width of [240, 300, 360, 415, 530, 670]) {
                        toolbar.width = width;
                        const rows = new Map();
                        for (const item of items.filter(item => item.visible)) {
                            const y = Math.round(item.y);
                            if (!rows.has(y))
                                rows.set(y, []);
                            rows.get(y).push(item);
                        }
                        for (const row of rows.values()) {
                            row.sort((a, b) => a.x - b.x);
                            verify(Math.abs(row[0].x) < 0.01, "first action should touch track edge");
                            verify(Math.abs(row[row.length - 1].x + row[row.length - 1].width - width) < 0.01, "last action should touch opposite track edge");
                            for (let i = 1; i < row.length; i++) {
                                verify(row[i].x >= row[i - 1].x + row[i - 1].width, "action hit regions must never overlap");
                            }
                        }
                    }
                }
            }
            for (const item of items)
                item.visible = true;
            toolbar.width = 530;
            toolbar.named = true;
        }

        function test_rowHeightHonorsTallestContent(): void {
            for (const width of [270, 360, 470, 600]) {
                equalized.width = width;
                // Inspect the layout's *logical* rows. Grouping by observed
                // y positions would silently hide the vertical-alignment bug.
                for (const row of equalized.rows) {
                    const members = row.items.map(entry => entry.item);
                    const expected = Math.max(...members.map(item => item.implicitHeight));
                    for (const tile of members) {
                        tryCompare(tile, "height", expected);
                        tryCompare(tile, "y", members[0].y);
                    }
                }
            }
        }

        function test_wrapping(): void {
            verify(flow.visible);
            compare(flow.layout.positions.length, 3);
            tryCompare(first, "x", 45);
            tryCompare(second, "x", 175);
            tryCompare(third, "x", 365);
            compare(first.y, 5);
            compare(flow.height, 50);
            flow.width = 340;
            tryCompare(first, "x", 15);
            tryCompare(second, "x", 145);
            tryCompare(third, "x", 125);
            compare(third.y, 60);
            compare(flow.height, 90);
            second.visible = false;
            tryCompare(first, "x", 60);
            tryCompare(third, "x", 190);
            compare(flow.height, 40);
            second.visible = true;
            flow.width = 500;
        }
    }
}
