pragma ComponentBehavior: Bound
import QtQuick
import "DesktopIcons.js" as DesktopIcons

// A custom numerical choice has the same resting button anatomy as its
// presets, then reveals the shared exact-value editor only while editing.
Item {
    id: choice
    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion

    property string title: "Custom duration"
    property string readbackText: "Custom"
    property string editShortcut: ""
    property string unit: ""
    property real value: 0
    property real minimum: 0
    property real maximum: 100
    property bool wholeNumber: true
    property bool active: false
    property real minimumHeight: theme.minActionTarget
    readonly property bool editing: exactField.editing

    signal valueCommitted(real next)
    signal editEnded

    implicitHeight: Math.max(minimumHeight, restingAction.implicitHeight, exactField.implicitHeight)
    height: implicitHeight

    function beginEdit(): void {
        exactField.beginEdit();
    }
    function cancel(): bool {
        return exactField.cancel();
    }

    ShellAction {
        id: restingAction
        anchors.fill: parent
        visible: !exactField.inlineEditing
        runtime: choice.runtime
        theme: choice.theme
        motion: choice.motion
        title: choice.readbackText
        icon: DesktopIcons.actionGlyph("edit")
        essentialLabel: true
        shortcut: choice.editShortcut
        compact: true
        horizontalCompact: true
        active: choice.active
        Accessible.name: "Edit " + choice.title + ", " + choice.readbackText
        onActivated: choice.beginEdit()
    }

    ShellNumericInput {
        id: exactField
        width: parent.width
        visible: inlineEditing
        runtime: choice.runtime
        theme: choice.theme
        motion: choice.motion
        title: choice.title
        unit: choice.unit
        value: choice.value
        minimum: choice.minimum
        maximum: choice.maximum
        wholeNumber: choice.wholeNumber
        inlineReadback: true
        inlineFilled: true
        inlineAlignment: Text.AlignHCenter
        inlineMinimumHeight: choice.minimumHeight
        readbackText: choice.readbackText
        editShortcut: choice.editShortcut
        onValueCommitted: next => choice.valueCommitted(next)
        onEditEnded: choice.editEnded()
    }
}
