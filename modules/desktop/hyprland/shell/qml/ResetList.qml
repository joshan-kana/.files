pragma ComponentBehavior: Bound
import QtQuick
import "DesktopIcons.js" as DesktopIcons

// The active detail owns the settings and their persistence; this view owns presentation only.
Column {
    id: list
    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion
    property var fields: []
    property string feedback: ""
    property bool active: false
    property int selectedIndex: 0
    readonly property bool canRestore: fields.some(field => field.enabled)
    readonly property var helpBindings: active ? fields.map((field, index) => ({
                key: shortcut(index),
                action: "Restore " + field.title,
                visible: index < 30 && field.enabled
            })).filter(entry => entry.visible) : []
    signal restoreRequested(string key)
    signal closeRequested
    signal revealSelection(real top, real bottom)
    spacing: theme.spacing2

    function shortcut(index: int): string {
        return index < 30 ? runtime.shellHint("ResetList.field" + (index + 1)) : "";
    }
    function restore(index: int): void {
        const field = fields[index];
        if (field?.enabled)
            restoreRequested(field.key);
    }
    function revealSelected(): void {
        if (!active || selectedIndex < 0)
            return;
        const row = resetRows.itemAt(selectedIndex);
        if (row)
            revealSelection(row.y, row.y + row.height);
    }
    function handleKey(key: int, modifiers: int, autoRepeat: bool): bool {
        if (!active)
            return false;
        if (key === Qt.Key_Tab || key === Qt.Key_Backtab || key === runtime.shellKeyCode("controls", "Tab") || key === runtime.shellKeyCode("controls", "Backtab"))
            return false;
        if (runtime.shellMatchesHint("ResetList.close", key, modifiers)) {
            if (!autoRepeat)
                closeRequested();
            return true;
        }
        for (let index = 0; index < Math.min(30, fields.length); index++) {
            if (runtime.shellMatchesHint("ResetList.field" + (index + 1), key, modifiers)) {
                if (!autoRepeat)
                    restore(index);
                return true;
            }
        }
        if (runtime.shellNavigates("controls", "down", key, "all", modifiers) || runtime.shellNavigates("controls", "up", key, "all", modifiers)) {
            if (!autoRepeat && fields.length > 0) {
                const direction = runtime.shellNavigates("controls", "down", key, "all", modifiers) ? 1 : -1;
                const start = selectedIndex >= 0 ? selectedIndex : direction > 0 ? fields.length - 1 : 0;
                for (let offset = 1; offset <= fields.length; offset++) {
                    const next = (start + direction * offset + fields.length * 2) % fields.length;
                    if (fields[next].enabled) {
                        selectedIndex = next;
                        break;
                    }
                }
            }
            return true;
        }
        if (key === runtime.shellKeyCode("controls", "Return") || key === runtime.shellKeyCode("controls", "Enter")) {
            if (!autoRepeat)
                restore(selectedIndex);
            return true;
        }
        // No reset-mode key can activate an ordinary setting behind the list.
        return true;
    }
    onActiveChanged: {
        if (active) {
            selectedIndex = fields.findIndex(field => field.enabled);
            Qt.callLater(revealSelected);
        }
    }
    onSelectedIndexChanged: revealSelected()
    onFieldsChanged: {
        if (active && !fields[selectedIndex]?.enabled)
            selectedIndex = fields.findIndex(field => field.enabled);
        else if (!active)
            selectedIndex = Math.max(0, Math.min(selectedIndex, fields.length - 1));
    }

    ShellText {
        width: parent.width
        runtime: list.runtime
        theme: list.theme
        text: "Restore individual settings"
        textRole: ShellText.Section
    }
    ShellText {
        width: parent.width
        runtime: list.runtime
        theme: list.theme
        text: "Choose a setting to inherit its declared value. Escape returns to the detail."
        textRole: ShellText.Supporting
        wrapMode: Text.WordWrap
    }
    ShellText {
        visible: list.feedback.length > 0
        width: parent.width
        runtime: list.runtime
        theme: list.theme
        text: list.feedback
        color: list.theme.warning
        textRole: ShellText.Supporting
        wrapMode: Text.WordWrap
    }
    Repeater {
        id: resetRows
        model: list.fields
        delegate: ShellSurface {
            id: row
            required property int index
            required property var modelData
            width: list.width
            height: Math.max(list.theme.minActionTarget, content.implicitHeight + list.theme.spacing2 * 2)
            theme: list.theme
            motion: list.motion
            surfaceLayer: ShellSurface.Control
            cornerRadius: list.theme.radiusMedium
            outlined: list.selectedIndex === index
            borderColor: outlined ? list.theme.focusColor : "transparent"
            borderWidth: outlined ? list.theme.borderFocus : 0

            Row {
                id: content
                anchors.centerIn: parent
                width: Math.max(1, row.width - list.theme.spacing3 * 2)
                spacing: list.theme.spacing2

                Column {
                    width: Math.max(1, parent.width - restoreAction.width - parent.spacing)
                    spacing: list.theme.spacing1
                    ShellText {
                        width: parent.width
                        runtime: list.runtime
                        theme: list.theme
                        text: row.modelData.title
                        textRole: ShellText.Action
                        wrapMode: Text.WordWrap
                    }
                    ShellText {
                        width: parent.width
                        runtime: list.runtime
                        theme: list.theme
                        text: (row.modelData.readback ? row.modelData.readback + " · " : "") + (row.modelData.modified ? "Custom" : "Inherited")
                        textRole: ShellText.Supporting
                        wrapMode: Text.WordWrap
                    }
                }
                ShellUtilityAction {
                    id: restoreAction
                    width: Math.max(implicitWidth, list.theme.minActionTarget)
                    height: Math.max(implicitHeight, list.theme.minActionTarget)
                    anchors.verticalCenter: parent.verticalCenter
                    runtime: list.runtime
                    theme: list.theme
                    motion: list.motion
                    icon: DesktopIcons.actionGlyph("reset")
                    title: ""
                    Accessible.name: "Restore " + row.modelData.title
                    shortcut: list.shortcut(row.index)
                    enabled: row.modelData.enabled === true
                    onActivated: list.restore(row.index)
                }
            }
        }
    }
}
