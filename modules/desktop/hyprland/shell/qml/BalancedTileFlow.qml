import QtQuick

// Rebalance each section into full-width rows without an orphan last row.
Flow {
    height: childrenRect.height
    property real textScale: 1
    // A Repeater is itself an Item in children, but is not a visual tile.
    // Model-driven callers provide their actual delegate count instead.
    property int itemCount: children.length
    readonly property real minimumTileWidth: Math.max(140 * textScale, ...children.map(tile => tile.implicitWidth || 0))
    readonly property int capacity: Math.max(1, Math.min(5, Math.floor((width + spacing) / (minimumTileWidth + spacing))))
    readonly property int rows: Math.max(1, Math.ceil(itemCount / capacity))
    readonly property int columns: Math.max(1, Math.ceil(itemCount / rows))

    function cellWidthAt(index: int): real {
        if (index < 0 || index >= itemCount)
            return 1;
        const widerRows = itemCount % rows;
        const count = widerRows === 0 || index < widerRows * columns ? columns : columns - 1;
        return Math.max(1, Math.floor((width - spacing * (count - 1)) / count));
    }

    function cellWidth(tile: Item): real {
        return cellWidthAt(children.indexOf(tile));
    }
}
