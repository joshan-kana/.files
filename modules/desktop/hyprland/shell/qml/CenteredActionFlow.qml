pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: flow
    default property alias actions: body.data
    property real spacing: 8
    property bool fillWidth: false
    property bool equalWidth: false
    property bool animateLayout: true
    property real minimumRowHeight: 0
    implicitHeight: layout.height
    height: implicitHeight

    // A content-measured action track can grow in Named and shrink in
    // Minimal without ever allocating phantom cells or changing action IDs.
    readonly property real naturalWidth: {
        const items = body.children.filter(item => item.visible && (item.preferredLayoutWidth !== undefined ? item.preferredLayoutWidth : item.implicitWidth) > 0);
        return items.reduce((sum, item) => sum + (item.preferredLayoutWidth !== undefined ? item.preferredLayoutWidth : item.implicitWidth), 0) + Math.max(0, items.length - 1) * spacing;
    }

    readonly property var rows: {
        const items = body.children.filter(item => item.visible && (item.preferredLayoutWidth !== undefined ? item.preferredLayoutWidth : item.implicitWidth) > 0);
        const limit = Math.max(1, flow.width);
        const preferred = item => Math.min(limit, flow.fillWidth ? (item.preferredLayoutWidth !== undefined ? item.preferredLayoutWidth : item.implicitWidth) : item.width);
        // Partition against the complete Named footprint, not the live
        // interpolating Minimal width. A label toggle must not swap rows.
        const footprint = item => Math.min(limit, item.namedLayoutWidth !== undefined ? item.namedLayoutWidth : item.preferredLayoutWidth !== undefined ? item.preferredLayoutWidth : item.implicitWidth);
        const asRow = members => ({
                    items: members.map(item => ({
                                item,
                                preferredWidth: preferred(item)
                            })),
                    width: members.reduce((sum, item) => sum + preferred(item), 0) + Math.max(0, members.length - 1) * flow.spacing,
                    footprint: members.reduce((sum, item) => sum + footprint(item), 0) + Math.max(0, members.length - 1) * flow.spacing
                });
        if (!flow.fillWidth) {
            const result = [];
            let current = [], used = 0;
            for (const item of items) {
                const size = footprint(item);
                if (current.length > 0 && used + flow.spacing + size > limit) {
                    result.push(asRow(current));
                    current = [];
                    used = 0;
                }
                used += (current.length > 0 ? flow.spacing : 0) + size;
                current.push(item);
            }
            if (current.length > 0)
                result.push(asRow(current));
            return result;
        }
        // Rank complete readable partitions without tuned pixel penalties:
        // fewest rows, no early orphan, fewest singletons, balanced population,
        // and finally the least imbalance in their natural content widths.
        const rank = rows => {
            const sizes = rows.map(row => row.items.length);
            return [rows.length, sizes.length > 1 && sizes[0] === 1 ? 1 : 0, sizes.filter(size => size === 1).length, sizes.length > 0 ? Math.max(...sizes) - Math.min(...sizes) : 0, rows.reduce((sum, row) => sum + (limit - Math.min(limit, row.footprint)) ** 2, 0)];
        };
        const better = (a, b) => {
            const x = rank(a), y = rank(b);
            for (let index = 0; index < x.length; index++) {
                if (x[index] !== y[index])
                    return x[index] < y[index];
            }
            return false;
        };
        const count = items.length;
        const best = Array(count + 1).fill(null);
        best[count] = [];
        for (let i = count - 1; i >= 0; i--) {
            let used = 0;
            for (let j = i; j < count; j++) {
                used += footprint(items[j]) + (j > i ? flow.spacing : 0);
                if (used > limit && j > i)
                    break;
                const later = best[j + 1];
                if (later === null)
                    continue;
                const candidate = [asRow(items.slice(i, j + 1)), ...later];
                if (best[i] === null || better(candidate, best[i]))
                    best[i] = candidate;
            }
        }
        return best[0] || items.map(item => asRow([item]));
    }

    readonly property var layout: {
        const positions = [];
        let y = 0;
        for (const current of flow.rows) {
            const targetHeight = entry => Math.max(flow.minimumRowHeight, flow.fillWidth && entry.item.preferredLayoutHeight !== undefined ? entry.item.preferredLayoutHeight : entry.item.height);
            const rowHeight = Math.max(...current.items.map(targetHeight));
            let x = flow.fillWidth ? 0 : Math.max(0, (flow.width - current.width) / 2);
            for (const entry of current.items) {
                const item = entry.item;
                const itemWidth = flow.actionWidth(item);
                positions.push({
                    item: item,
                    x: x,
                    width: itemWidth,
                    y: flow.fillWidth ? y : y + (rowHeight - targetHeight(entry)) / 2
                });
                x += itemWidth + flow.spacing;
            }
            y += rowHeight + flow.spacing;
        }
        return {
            positions: positions,
            height: Math.max(0, y - flow.spacing)
        };
    }

    // The row owns one shared painted height, independent of whether any
    // particular action has an additional readback or longer named label.
    function rowHeight(item: Item): real {
        const row = rows.find(row => row.items.some(entry => entry.item === item));
        return Math.max(minimumRowHeight, row ? Math.max(...row.items.map(entry => entry.item.preferredLayoutHeight !== undefined ? entry.item.preferredLayoutHeight : entry.item.implicitHeight)) : item.implicitHeight);
    }

    function actionWidth(item: Item): real {
        if (!fillWidth)
            return item.width;
        for (const row of rows) {
            const entry = row.items.find(candidate => candidate.item === item);
            if (entry) {
                if (equalWidth)
                    return Math.max(1, (width - (row.items.length - 1) * spacing) / row.items.length);
                const preferredTotal = row.width - (row.items.length - 1) * spacing;
                return entry.preferredWidth + Math.max(0, width - row.width) * entry.preferredWidth / preferredTotal;
            }
        }
        return Math.min(width, item.implicitWidth);
    }

    Item {
        id: body
        anchors.fill: parent
    }
    Repeater {
        model: flow.layout.positions
        delegate: Item {
            id: placement
            required property var modelData
            Binding {
                target: placement.modelData.item
                property: "animateLayout"
                when: flow.animateLayout && placement.modelData.item.animateLayout !== undefined
                value: flow.animateLayout
                restoreMode: Binding.RestoreNone
            }
            Binding {
                target: placement.modelData.item
                property: "layoutTargetWidth"
                when: placement.modelData.item.layoutTargetWidth !== undefined
                value: flow.actionWidth(placement.modelData.item)
                restoreMode: Binding.RestoreNone
            }
            Binding {
                target: placement.modelData.item
                property: "x"
                value: placement.modelData.x
                restoreMode: Binding.RestoreNone
            }
            Binding {
                target: placement.modelData.item
                property: "y"
                value: placement.modelData.y
                restoreMode: Binding.RestoreNone
            }
        }
    }
}
