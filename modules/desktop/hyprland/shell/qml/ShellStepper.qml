pragma ComponentBehavior: Bound
import QtQuick
import "DesktopIcons.js" as DesktopIcons

Row {
    id: stepper
    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion
    required property string title
    required property string readback
    required property string decreaseShortcut
    required property string increaseShortcut
    property bool canDecrease: true
    property bool canIncrease: true
    property bool fillAvailableWidth: false
    property real readbackWidth: theme.fontSize(78)
    property bool editable: false
    property string editShortcut: ""
    property real numericValue: 0
    property real minimum: 0
    property real maximum: 100
    property bool wholeNumber: true
    readonly property bool editing: editable && preciseInput.editing
    signal decreased
    signal increased
    signal valueCommitted(real next)
    signal editEnded
    spacing: Math.max(2, theme.spacing1 / 2)
    opacity: enabled ? 1 : 0.42
    Behavior on opacity {
        Anim {
            motion: stepper.motion
            type: Anim.FastEffects
        }
    }
    function decrease(): void {
        down.trigger();
    }
    function increase(): void {
        up.trigger();
    }
    function beginEdit(): void {
        if (editable)
            preciseInput.beginEdit();
    }
    function cancelEdit(): bool {
        return editable && preciseInput.cancel();
    }
    ShellAction {
        id: down
        width: Math.max(implicitWidth, stepper.fillAvailableWidth ? stepper.theme.fontSize(72) : 0)
        height: readbackSurface.height
        anchors.verticalCenter: parent.verticalCenter
        runtime: stepper.runtime
        theme: stepper.theme
        motion: stepper.motion
        iconOnly: true
        inlineIconHint: true
        compact: true
        activeColor: stepper.theme.valueColor
        connectedGroup: true
        restingRadius: height / 2
        neighborPressed: up.visualPressed
        icon: DesktopIcons.actionGlyph("decrease")
        title: "Decrease " + stepper.title.toLowerCase()
        shortcut: stepper.decreaseShortcut
        enabled: stepper.canDecrease
        onActivated: stepper.decreased()
    }
    ShellSurface {
        id: readbackSurface
        width: Math.max(stepper.readbackWidth, stepper.editable ? preciseInput.preferredWidth + stepper.theme.spacing2 * 2 : valueText.implicitWidth + stepper.theme.spacing2 * 2, titleText.implicitWidth + stepper.theme.spacing2 * 2, stepper.fillAvailableWidth ? stepper.width - down.width - up.width - stepper.spacing * 2 : 0)
        height: Math.max(down.implicitHeight, up.implicitHeight, labels.implicitHeight + stepper.theme.spacing2 * 2)
        anchors.verticalCenter: parent.verticalCenter
        theme: stepper.theme
        motion: stepper.motion
        surfaceLayer: ShellSurface.Control
        fillColor: stepper.theme.expressiveSurfaceStrong
        cornerRadius: stepper.theme.spacing2
        Accessible.role: stepper.editable ? Accessible.Button : Accessible.StaticText
        Accessible.name: stepper.title + ", " + stepper.readback
        Column {
            id: labels
            anchors.centerIn: parent
            width: Math.max(1, readbackSurface.width - stepper.theme.spacing2 * 2)
            spacing: 0
            ShellText {
                id: titleText
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                runtime: stepper.runtime
                theme: stepper.theme
                text: stepper.title
                textRole: ShellText.Utility
            }
            ShellText {
                id: valueText
                visible: !stepper.editable
                height: visible ? implicitHeight : 0
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                runtime: stepper.runtime
                theme: stepper.theme
                text: stepper.readback
                textRole: ShellText.Readback
                color: stepper.enabled ? stepper.theme.readableColor(stepper.theme.valueColor, readbackSurface.fillColor) : stepper.theme.textMuted
            }
            ShellNumericInput {
                id: preciseInput
                visible: stepper.editable
                width: parent.width
                runtime: stepper.runtime
                theme: stepper.theme
                motion: stepper.motion
                title: stepper.title
                value: stepper.numericValue
                minimum: stepper.minimum
                maximum: stepper.maximum
                wholeNumber: stepper.wholeNumber
                inlineReadback: true
                readbackText: stepper.readback
                editShortcut: stepper.editShortcut
                onValueCommitted: next => stepper.valueCommitted(next)
                onEditEnded: stepper.editEnded()
            }
        }
    }
    ShellAction {
        id: up
        width: Math.max(implicitWidth, stepper.fillAvailableWidth ? stepper.theme.fontSize(72) : 0)
        height: readbackSurface.height
        anchors.verticalCenter: parent.verticalCenter
        runtime: stepper.runtime
        theme: stepper.theme
        motion: stepper.motion
        iconOnly: true
        inlineIconHint: true
        compact: true
        activeColor: stepper.theme.valueColor
        connectedGroup: true
        restingRadius: height / 2
        neighborPressed: down.visualPressed
        icon: DesktopIcons.actionGlyph("increase")
        title: "Increase " + stepper.title.toLowerCase()
        shortcut: stepper.increaseShortcut
        enabled: stepper.canIncrease
        onActivated: stepper.increased()
    }
}
