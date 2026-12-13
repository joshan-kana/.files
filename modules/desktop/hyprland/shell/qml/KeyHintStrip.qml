pragma ComponentBehavior: Bound
import QtQuick

// A width-aware set of shortcut groups. Each wrapped row has its own
// optical centre, and a keycap is never detached from its action label.
Item {
    id: strip
    required property RuntimeConfig runtime
    required property Theme theme
    property var hints: []
    // The containing view owns the contextual strip; controls register through
    // their actual rendered QML identity rather than a second action list.
    property Item ownerRoot: parent && parent.parent ? parent.parent : parent
    property bool reconcileActions: true
    property bool includeDisplacedActions: false
    readonly property bool isKeyHintStrip: true
    readonly property var presentedHints: {
        // Navigation-only strips need no tree traversal. Action strips use
        // canonical IDs; the host's overflow strip additionally finds
        // displaced controls without a per-widget registration list.
        if (!reconcileActions || !ownerRoot || (!includeDisplacedActions && !hints.some(hint => hint && hint.actionId && hint.shortcut && hint.visible !== false)))
            return hints;
        const ownedActions = new Set();
        const visibleChords = new Set();
        const displaced = [];
        const displacedIds = new Set();
        function visit(item) {
            if (!item || item.isKeyHintStrip || item.visible === false || (item !== ownerRoot && item.opacity <= 0.01))
                return;
            if (item.shortcut && typeof item.shortcut === "string") {
                const id = item.actionId || "";
                if (id.length > 0)
                    ownedActions.add(id);
                if (item.hintFits === false && includeDisplacedActions) {
                    const identity = id || item.shortcut + "\u0000" + (item.title || "");
                    if (!displacedIds.has(identity)) {
                        displacedIds.add(identity);
                        displaced.push({
                            actionId: id,
                            shortcut: item.shortcut,
                            label: item.title || id,
                            available: item.enabled !== false
                        });
                    }
                } else if (item.hintFits !== false && item.label) {
                    visibleChords.add(item.shortcut + "\u0000" + item.label);
                }
            }
            if (item !== ownerRoot && item.enabled === false && item.hintFits === undefined)
                return;
            for (const child of item.children || [])
                visit(child);
        }
        visit(ownerRoot);
        const emitted = new Set();
        const output = [];
        for (const hint of hints) {
            if (!hint || hint.visible === false || !hint.shortcut)
                continue;
            const id = hint.actionId || "";
            const identity = id.length > 0 ? "id:" + id : "chord:" + hint.shortcut + "\u0000" + (hint.label || "");
            if (emitted.has(identity) || id.length > 0 && ownedActions.has(id) || visibleChords.has(hint.shortcut + "\u0000" + (hint.label || "")))
                continue;
            emitted.add(identity);
            output.push(hint);
        }
        for (const hint of displaced) {
            const identity = hint.actionId ? "id:" + hint.actionId : "chord:" + hint.shortcut + "\u0000" + hint.label;
            if (emitted.has(identity))
                continue;
            emitted.add(identity);
            output.push(hint);
        }
        return output;
    }
    property bool compact: true
    property bool trailing: false
    property int groupSpacing: theme.spacing2

    property var measuredItems: []
    readonly property real oneLineWidth: {
        let width = 0;
        let count = 0;
        for (const item of measuredItems) {
            if (!item || item.modelData.visible === false)
                continue;
            width += (count > 0 ? groupSpacing : 0) + item.implicitWidth;
            count++;
        }
        return width;
    }
    implicitHeight: hintRows.implicitHeight

    // Measure actual keycaps using the same component and font settings as
    // the visible hints. Estimating widths from string lengths drifts when
    // font scale, symbols or modifier chords change.
    Item {
        // Keep measure delegates instantiated and logically visible; make
        // only the measurement container transparent and non-interactive.
        // Hiding its parent makes Qt report every child as invisible.
        opacity: 0
        enabled: false
        width: 0
        height: 0
        Repeater {
            id: measuredHints
            model: strip.presentedHints
            onItemAdded: (index, item) => {
                const next = strip.measuredItems.slice();
                next.splice(index, 0, item);
                strip.measuredItems = next;
            }
            onItemRemoved: (index, item) => strip.measuredItems = strip.measuredItems.filter(entry => entry !== item)
            delegate: KeyHint {
                required property var modelData
                runtime: strip.runtime
                theme: strip.theme
                shortcut: modelData.shortcut
                actionId: modelData.actionId || ""
                label: modelData.label
                compact: strip.compact
                available: modelData.available !== false
                visible: modelData.visible === undefined || modelData.visible
            }
        }
    }

    readonly property var wrappedRows: {
        const rows = [];
        let entries = [];
        let occupied = 0;
        const limit = Math.max(1, strip.width);
        for (const hint of strip.measuredItems) {
            if (!hint || hint.modelData.visible === false)
                continue;
            const width = hint.implicitWidth;
            if (entries.length > 0 && occupied + strip.groupSpacing + width > limit) {
                rows.push(entries);
                entries = [];
                occupied = 0;
            }
            occupied += (entries.length > 0 ? strip.groupSpacing : 0) + width;
            entries.push(hint.modelData);
        }
        if (entries.length > 0)
            rows.push(entries);
        return rows;
    }

    Column {
        id: hintRows
        width: parent.width
        spacing: strip.theme.spacing1
        Repeater {
            model: strip.wrappedRows
            delegate: Row {
                id: hintRow
                required property var modelData
                x: strip.trailing ? Math.max(0, parent.width - implicitWidth) : (parent.width - implicitWidth) / 2
                spacing: strip.groupSpacing
                Repeater {
                    model: hintRow.modelData
                    delegate: KeyHint {
                        required property var modelData
                        runtime: strip.runtime
                        theme: strip.theme
                        shortcut: modelData.shortcut
                        actionId: modelData.actionId || ""
                        label: modelData.label
                        compact: strip.compact
                        emphasized: modelData.emphasized === true
                        available: modelData.available !== false
                    }
                }
            }
        }
    }
}
