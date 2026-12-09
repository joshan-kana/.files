pragma ComponentBehavior: Bound
import QtQuick

CenteredActionFlow {
    id: bar
    required property RuntimeConfig runtime
    required property Theme theme
    required property var entries
    signal actionRequested(string action)

    ListModel {
        id: actionModel
    }

    function syncEntries(): void {
        for (let index = 0; index < entries.length; index++) {
            const entry = entries[index];
            let existing = -1;
            for (let previous = index; previous < actionModel.count; previous++) {
                if (actionModel.get(previous).action === entry.action) {
                    existing = previous;
                    break;
                }
            }
            if (existing < 0)
                actionModel.insert(index, {
                    action: entry.action,
                    entry
                });
            else {
                if (existing !== index)
                    actionModel.move(existing, index, 1);
                actionModel.setProperty(index, "entry", entry);
            }
        }
        while (actionModel.count > entries.length)
            actionModel.remove(actionModel.count - 1);
    }

    onEntriesChanged: syncEntries()
    Component.onCompleted: syncEntries()

    function triggerAction(action: string): void {
        for (let index = 0; index < actionModel.count; index++) {
            if (actionModel.get(index).action === action) {
                (buttons.itemAt(index) as ShellAction)?.trigger();
                return;
            }
        }
    }

    spacing: theme.spacing2
    fillWidth: true
    Repeater {
        id: buttons
        model: actionModel
        delegate: ShellAction {
            id: button
            required property var entry
            width: bar.actionWidth(button)
            height: Math.max(bar.theme.minActionTarget, bar.rowHeight(button))
            runtime: bar.runtime
            theme: bar.theme
            motion: bar.motion
            compact: true
            horizontalCompact: true
            title: entry.title
            icon: entry.glyph || ""
            iconOnly: true
            readback: entry.readback || ""
            animateLayout: true
            inlineIconHint: false
            active: !!entry.active
            activeColor: active ? bar.theme.toggleColor : bar.theme.commandColor
            enabled: entry.enabled !== false
            shortcut: bar.runtime.shellHint(entry.action)
            onActivated: bar.actionRequested(entry.action)
        }
    }
}
