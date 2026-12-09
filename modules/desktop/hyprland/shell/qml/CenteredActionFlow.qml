pragma ComponentBehavior: Bound
import QtQuick
import "FlowGeometry.js" as FlowGeometry

// Compute complete row geometry from natural action sizes, then interpolate
// painted bounds towards that geometry. Animation never feeds back into row
// partitioning or the identity of an action.
Item {
    id: flow
    default property alias actions: body.data
    property Motion motion: null
    property real spacing: 8
    property bool fillWidth: false
    property bool equalWidth: false
    // A composite action may need more functional room than an icon button.
    // Explicit weights prevent label text from redistributing peer centers.
    property bool weightedWidth: false
    property bool synchronizedLabels: false
    property bool showActionNames: false
    readonly property bool destinationNamed: motion && motion.labelMorphInProgress ? motion.labelDestinationNamed : showActionNames
    property bool animateLayout: true
    property real minimumRowHeight: 0
    property bool ready: false
    property var destination: ({
            positions: [],
            height: 0
        })
    property var departure: ({
            positions: [],
            height: 0
        })
    property real progress: 1
    property bool sharedLabelMorph: false
    property int preparedLabelRevision: -1
    readonly property real paintedProgress: sharedLabelMorph && motion ? motion.labelMorphProgress : progress
    readonly property bool moving: ready && paintedProgress < 1
    readonly property real paintedHeight: departure.height + (destination.height - departure.height) * paintedProgress
    implicitHeight: destination.height
    height: paintedHeight

    readonly property real naturalWidth: {
        const items = body.children.filter(item => item.visible && (item.preferredLayoutWidth !== undefined ? item.preferredLayoutWidth : item.implicitWidth) > 0);
        return items.reduce((sum, item) => sum + (item.preferredLayoutWidth !== undefined ? item.preferredLayoutWidth : item.implicitWidth), 0) + Math.max(0, items.length - 1) * spacing;
    }

    readonly property var rows: {
        const items = body.children.filter(item => item.visible && (item.preferredLayoutWidth !== undefined ? item.preferredLayoutWidth : item.implicitWidth) > 0);
        const limit = Math.max(1, flow.width);
        const size = item => Math.max(1, Math.min(limit, item.preferredLayoutWidth !== undefined ? item.preferredLayoutWidth : item.implicitWidth));
        const asRow = members => ({
                    items: members.map(item => ({
                                item,
                                preferredWidth: size(item)
                            })),
                    width: members.reduce((sum, item) => sum + size(item), 0) + Math.max(0, members.length - 1) * flow.spacing
                });
        if (!flow.fillWidth) {
            const result = [];
            let members = [], used = 0;
            for (const item of items) {
                const width = size(item);
                if (members.length > 0 && used + flow.spacing + width > limit) {
                    result.push(asRow(members));
                    members = [];
                    used = 0;
                }
                used += (members.length > 0 ? flow.spacing : 0) + width;
                members.push(item);
            }
            if (members.length > 0)
                result.push(asRow(members));
            return result;
        }
        // Fill-first: prefer fewer rows, avoid orphaned first/last rows, then
        // minimize population and width imbalance using current content sizes.
        const rank = rows => {
            const counts = rows.map(row => row.items.length);
            return [rows.length, counts.length > 1 && counts[0] === 1 ? 1 : 0, counts.filter(n => n === 1).length, counts.length ? Math.max(...counts) - Math.min(...counts) : 0, rows.reduce((sum, row) => sum + (limit - Math.min(limit, row.width)) ** 2, 0)];
        };
        const better = (a, b) => {
            const x = rank(a), y = rank(b);
            for (let i = 0; i < x.length; i++) {
                if (x[i] !== y[i])
                    return x[i] < y[i];
            }
            return false;
        };
        const best = Array(items.length + 1).fill(null);
        best[items.length] = [];
        for (let i = items.length - 1; i >= 0; i--) {
            let used = 0;
            for (let j = i; j < items.length; j++) {
                used += size(items[j]) + (j > i ? flow.spacing : 0);
                if (used > limit && j > i)
                    break;
                if (!best[j + 1])
                    continue;
                const candidate = [asRow(items.slice(i, j + 1)), ...best[j + 1]];
                if (!best[i] || better(candidate, best[i]))
                    best[i] = candidate;
            }
        }
        return best[0] || items.map(item => asRow([item]));
    }

    readonly property var layout: {
        const positions = [];
        let y = 0;
        for (const row of flow.rows) {
            const remaining = Math.max(0, flow.width - row.width);
            const totalWeight = row.items.reduce((sum, entry) => sum + Math.max(0.1, entry.item.layoutWeight ?? 1), 0);
            const widths = row.items.map(entry => {
                if (flow.fillWidth && flow.weightedWidth)
                    return Math.max(1, (flow.width - (row.items.length - 1) * flow.spacing) * Math.max(0.1, entry.item.layoutWeight ?? 1) / totalWeight);
                if (!flow.fillWidth)
                    return entry.preferredWidth;
                if (flow.equalWidth)
                    return Math.max(1, (flow.width - (row.items.length - 1) * flow.spacing) / row.items.length);
                // Labels may alter intrinsic widths, but unused row space
                // belongs to the group equally rather than to longer labels.
                return entry.preferredWidth + remaining / row.items.length;
            });
            // Resolve the destination size first. Never read a child's painted
            // width to decide its own target height during a morph.
            const heights = row.items.map((entry, index) => Math.max(flow.minimumRowHeight, typeof entry.item.layoutHeightForWidth === "function" ? (flow.synchronizedLabels ? entry.item.layoutHeightForWidth(widths[index], flow.destinationNamed) : entry.item.layoutHeightForWidth(widths[index])) : entry.item.preferredLayoutHeight !== undefined ? entry.item.preferredLayoutHeight : entry.item.implicitHeight > 0 ? entry.item.implicitHeight : entry.item.height));
            const rowHeight = Math.max(...heights);
            let x = flow.fillWidth ? 0 : Math.max(0, (flow.width - row.width) / 2);
            for (let index = 0; index < row.items.length; index++) {
                const entry = row.items[index];
                const width = widths[index];
                const height = heights[index];
                positions.push({
                    item: entry.item,
                    x,
                    y: flow.fillWidth ? y : y + (rowHeight - height) / 2,
                    width,
                    height: flow.fillWidth ? rowHeight : height
                });
                x += width + flow.spacing;
            }
            y += rowHeight + flow.spacing;
        }
        return {
            positions,
            height: Math.max(0, y - flow.spacing)
        };
    }

    function current(item: Item): var {
        const painted = FlowGeometry.painted(item, departure, destination, paintedProgress);
        if (painted)
            return painted;
        // Before the first destination, only natural sizes are valid inputs.
        const width = item.preferredLayoutWidth !== undefined ? item.preferredLayoutWidth : item.implicitWidth;
        const height = typeof item.layoutHeightForWidth === "function" ? item.layoutHeightForWidth(width) : item.preferredLayoutHeight !== undefined ? item.preferredLayoutHeight : item.implicitHeight;
        return {
            x: 0,
            y: 0,
            width: Math.max(0, width),
            height: Math.max(0, height)
        };
    }

    // Every retarget starts at the *currently painted* bounds, including while
    // an earlier transition is in flight. The target is measured only when
    // content, labels, visibility or available width changes.
    function retarget(next: var): void {
        const previous = destination.positions;
        if (FlowGeometry.sameDestination(destination, next))
            return;
        if (!ready || !animateLayout || !motion || !motion.enabled || motion.navigationPreparing) {
            reshape.stop();
            sharedLabelMorph = false;
            departure = next;
            destination = next;
            progress = 1;
            return;
        }
        const useShared = motion && motion.labelMorphInProgress && motion.labelMorphProgress < 1 && preparedLabelRevision === motion.labelMorphRevision;
        const sourceFor = (painted, goal) => useShared ? motion.labelSourceFor(painted, goal) : painted;
        const from = FlowGeometry.rebase(next, previous, item => current(item), paintedHeight, sourceFor);
        reshape.stop();
        sharedLabelMorph = false;
        departure = from;
        destination = next;
        progress = useShared ? 1 : 0;
        sharedLabelMorph = useShared;
        if (!useShared)
            reshape.start();
    }

    onLayoutChanged: retarget(layout)
    onAnimateLayoutChanged: {
        if (!animateLayout) {
            reshape.stop();
            sharedLabelMorph = false;
            departure = destination;
            progress = 1;
        }
    }
    Component.onCompleted: {
        ready = true;
        retarget(layout);
    }
    Connections {
        target: flow.motion
        function onNavigationPreparingChanged(): void {
            if (!flow.motion.navigationPreparing)
                return;
            // A prewarmed page can carry an unfinished layout animation into
            // navigation. Settle all tiles before its content is exposed.
            reshape.stop();
            flow.sharedLabelMorph = false;
            flow.departure = flow.layout;
            flow.destination = flow.layout;
            flow.progress = 1;
        }
        function onLabelMorphStarting(): void {
            // Freeze what is actually painted, even when reversing an earlier
            // morph. Retargeting later cannot read a partially updated label.
            const frozen = FlowGeometry.freeze(flow.destination, item => flow.current(item), flow.paintedHeight);
            reshape.stop();
            flow.sharedLabelMorph = false;
            flow.departure = frozen;
            flow.destination = flow.departure;
            flow.progress = 1;
            flow.preparedLabelRevision = flow.motion.labelMorphRevision + 1;
        }
        function onEnabledChanged(): void {
            if (!flow.motion.enabled) {
                reshape.stop();
                flow.sharedLabelMorph = false;
                flow.departure = flow.destination;
                flow.progress = 1;
            }
        }
    }
    NumberAnimation {
        id: reshape
        target: flow
        property: "progress"
        from: 0
        to: 1
        duration: flow.motion ? flow.motion.morph : 0
        easing.type: flow.motion ? flow.motion.morphType : Easing.Linear
        easing.bezierCurve: flow.motion ? flow.motion.morphCurve : []
    }

    function actionWidth(item: Item): real {
        return current(item).width;
    }
    function rowHeight(item: Item): real {
        return current(item).height;
    }

    Item {
        id: body
        anchors.fill: parent
    }
    // The destination rectangles change during reflow, but action identity
    // does not. Numeric Repeater models keep each binding delegate alive while
    // the source and target geometry interpolate.
    Repeater {
        model: flow.destination.positions.length
        delegate: Item {
            id: placement
            required property int index
            readonly property var tile: flow.destination.positions[index]?.item || null
            Binding {
                target: placement.tile
                property: "animateLayout"
                when: !!placement.tile && placement.tile.animateLayout !== undefined
                value: false
                restoreMode: Binding.RestoreNone
            }
            Binding {
                target: placement.tile
                property: "layoutTargetWidth"
                when: !!placement.tile && placement.tile.layoutTargetWidth !== undefined
                value: flow.destination.positions[index]?.width ?? 0
                restoreMode: Binding.RestoreNone
            }
            Binding {
                target: placement.tile
                property: "x"
                when: !!placement.tile
                value: placement.tile ? flow.current(placement.tile).x : 0
                restoreMode: Binding.RestoreNone
            }
            Binding {
                target: placement.tile
                property: "y"
                when: !!placement.tile
                value: placement.tile ? flow.current(placement.tile).y : 0
                restoreMode: Binding.RestoreNone
            }
        }
    }
}
