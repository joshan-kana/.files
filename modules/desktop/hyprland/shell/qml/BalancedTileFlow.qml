pragma ComponentBehavior: Bound
import QtQuick
import "FlowGeometry.js" as FlowGeometry

// Resolve each destination row before moving any painted tile. Qt's Flow
// cannot do this while widths animate: it wraps partially resized children.
Item {
    id: flow
    default property alias tiles: body.data
    property Motion motion: null
    property real spacing: 0
    property real textScale: 1
    // Controls commits one complete destination before its shared reveal.
    // Other flows retain their ordinary intrinsic sizing.
    property bool synchronizedLabels: false
    property bool showActionNames: false
    readonly property bool destinationNamed: motion && motion.labelMorphInProgress ? motion.labelDestinationNamed : showActionNames
    readonly property var items: body.children.filter(item => item.visible && (item.layoutMinimumWidth !== undefined ? item.layoutMinimumWidth : item.implicitWidth) > 0)
    property int itemCount: items.length
    readonly property real minimumTileWidth: Math.max(140 * textScale, ...items.map(item => item.layoutMinimumWidth !== undefined ? item.layoutMinimumWidth : item.implicitWidth))
    readonly property int capacity: Math.max(1, Math.min(5, Math.floor((width + spacing) / (minimumTileWidth + spacing))))
    readonly property int rows: Math.max(1, Math.ceil(itemCount / capacity))
    readonly property int columns: Math.max(1, Math.ceil(itemCount / rows))
    readonly property var layout: {
        const positions = [];
        const count = Math.min(itemCount, items.length);
        const widerRows = count % rows;
        let offset = 0;
        let y = 0;
        for (let row = 0; row < rows; row++) {
            const number = widerRows === 0 || row < widerRows ? columns : Math.max(1, columns - 1);
            const members = items.slice(offset, offset + number);
            if (members.length === 0)
                break;
            const cellWidth = Math.max(1, (flow.width - flow.spacing * (members.length - 1)) / members.length);
            const rowHeight = Math.max(0, ...members.map(item => typeof item.layoutHeightForWidth === "function" ? (flow.synchronizedLabels ? item.layoutHeightForWidth(cellWidth, flow.destinationNamed) : item.layoutHeightForWidth(cellWidth)) : item.preferredLayoutHeight !== undefined ? item.preferredLayoutHeight : item.implicitHeight));
            for (let index = 0; index < members.length; index++)
                positions.push({
                    item: members[index],
                    x: index * (cellWidth + flow.spacing),
                    y,
                    width: cellWidth,
                    height: rowHeight
                });
            y += rowHeight + flow.spacing;
            offset += members.length;
        }
        return {
            positions,
            height: Math.max(0, y - flow.spacing)
        };
    }

    property var destination: ({
            positions: [],
            height: 0
        })
    property var departure: ({
            positions: [],
            height: 0
        })
    property bool ready: false
    property real progress: 1
    property bool sharedLabelMorph: false
    property int preparedLabelRevision: -1
    readonly property real paintedProgress: sharedLabelMorph && motion ? motion.labelMorphProgress : progress
    readonly property real paintedHeight: departure.height + (destination.height - departure.height) * paintedProgress
    implicitHeight: destination.height
    height: paintedHeight

    function current(item: Item): var {
        return FlowGeometry.painted(item, departure, destination, paintedProgress) || {
            x: 0,
            y: 0,
            width: Math.max(1, item.implicitWidth),
            height: Math.max(1, item.implicitHeight)
        };
    }

    function retarget(next: var): void {
        const previous = destination.positions;
        if (FlowGeometry.sameDestination(destination, next))
            return;
        if (!ready || !motion || !motion.enabled || motion.navigationPreparing) {
            reshape.stop();
            sharedLabelMorph = false;
            departure = next;
            destination = next;
            progress = 1;
            return;
        }
        const useShared = motion.labelMorphInProgress && motion.labelMorphProgress < 1 && preparedLabelRevision === motion.labelMorphRevision;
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

    function cellWidthAt(index: int): real {
        return index >= 0 && index < items.length ? current(items[index]).width : 1;
    }
    function cellWidth(tile: Item): real {
        return current(tile).width;
    }
    function cellHeight(tile: Item, minimumHeight: real): real {
        return Math.max(minimumHeight, current(tile).height);
    }

    Item {
        id: body
        anchors.fill: parent
    }
    // Retarget stable tile bindings. Repeating the destination array would
    // destroy/recreate every binding on each measurement update, making tiles
    // temporarily lose their position while the contour is still moving.
    Repeater {
        model: flow.items.length
        delegate: Item {
            id: placement
            required property int index
            readonly property var tile: flow.items[index] || null
            Binding {
                target: placement.tile
                property: "animateLayout"
                when: flow.motion !== null && placement.tile && placement.tile.animateLayout !== undefined
                value: false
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
