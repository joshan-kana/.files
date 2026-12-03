pragma ComponentBehavior: Bound
import QtQuick
import "DesktopIcons.js" as DesktopIcons

ShellSurface {
    id: card
    required property RuntimeConfig runtime
    required property string title
    property string description: ""
    required property string readback
    required property real from
    required property real to
    required property real value
    property bool adjustable: true
    property bool temperatureTrack: false
    property bool exactWholeNumber: false
    property bool exactEditorOpen: false
    property bool resetAvailable: true
    property string adjustShortcut: ""
    property string resetShortcut: ""
    property bool selectedParameter: false
    signal selectedRequested
    signal valueRequested(real next)
    signal exactValueRequested(real next)
    signal resetRequested
    function triggerReset(): void {
        resetAction.trigger();
    }
    function beginKeyboardAdjustment(): void {
        parameterSlider.beginKeyboardAdjustment();
    }
    function cancelExactEntry(): bool {
        if (exactValue.editing)
            return exactValue.cancel();
        if (!exactEditorOpen)
            return false;
        exactEditorOpen = false;
        return true;
    }

    implicitHeight: parameterContent.implicitHeight + theme.spacing3 * 2
    surfaceLayer: ShellSurface.Control
    cornerRadius: theme.radiusMedium
    outlined: selectedParameter
    borderWidth: outlined ? theme.borderFocus : 0
    borderColor: outlined ? theme.focusColor : "transparent"
    fillColor: theme.expressiveSurfaceStrong

    HoverHandler {
        id: cardHover
    }
    StateLayer {
        theme: card.theme
        motion: card.motion
        selected: card.selectedParameter
        manualHover: cardHover.hovered
        effectScaleX: 1
        effectScaleY: 1
        cornerRadius: card.cornerRadius
        Accessible.role: Accessible.Button
        Accessible.name: "Select " + card.title
        Accessible.onPressAction: card.selectedRequested()
        onActivated: card.selectedRequested()
    }

    Column {
        id: parameterContent
        width: parent.width - card.theme.spacing3 * 2
        anchors.centerIn: parent
        spacing: card.theme.spacing2

        Row {
            id: parameterHeading
            width: parent.width
            height: Math.max(parameterCopy.implicitHeight, valueReadback.implicitHeight, parameterHint.implicitHeight, resetSlot.height)
            spacing: card.theme.spacing2

            Item {
                id: parameterCopy
                width: Math.max(1, parent.width - valueReadback.implicitWidth - parameterHint.implicitWidth - editExact.width - resetSlot.width - parameterHeading.spacing * 4)
                implicitHeight: copy.implicitHeight
                height: parent.height
                Column {
                    id: copy
                    width: parent.width
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: card.theme.spacing1
                    ShellText {
                        width: parent.width
                        runtime: card.runtime
                        theme: card.theme
                        text: card.title
                        textRole: ShellText.Action
                        wrapMode: Text.WordWrap
                    }
                    ShellText {
                        visible: card.description.length > 0
                        width: parent.width
                        runtime: card.runtime
                        theme: card.theme
                        text: card.description
                        textRole: ShellText.Supporting
                        wrapMode: Text.WordWrap
                    }
                }
            }
            KeyHint {
                id: parameterHint
                opacity: card.selectedParameter ? 1 : 0
                anchors.verticalCenter: parent.verticalCenter
                runtime: card.runtime
                theme: card.theme
                shortcut: card.adjustShortcut
                compact: true
            }
            ShellText {
                id: valueReadback
                anchors.verticalCenter: parent.verticalCenter
                runtime: card.runtime
                theme: card.theme
                text: card.readback
                textRole: ShellText.Readback
                color: card.theme.readableColor(card.theme.valueColor, card.fillColor)
            }
            ShellAction {
                id: editExact
                width: implicitWidth
                height: implicitHeight
                anchors.verticalCenter: parent.verticalCenter
                runtime: card.runtime
                theme: card.theme
                motion: card.motion
                compact: true
                quietAction: true
                iconOnly: true
                icon: DesktopIcons.actionGlyph("edit")
                title: "Enter exact " + card.title.toLowerCase()
                active: card.exactEditorOpen
                enabled: card.adjustable
                onActivated: {
                    card.exactEditorOpen = !card.exactEditorOpen;
                    if (card.exactEditorOpen)
                        Qt.callLater(() => exactValue.beginEdit());
                }
            }
            Item {
                id: resetSlot
                width: card.resetShortcut.length > 0 ? resetAction.implicitWidth : 0
                height: card.resetShortcut.length > 0 ? resetAction.implicitHeight : 0
                anchors.verticalCenter: parent.verticalCenter
                ShellAction {
                    id: resetAction
                    visible: card.selectedParameter && card.resetAvailable && card.resetShortcut.length > 0
                    enabled: visible
                    width: implicitWidth
                    height: implicitHeight
                    runtime: card.runtime
                    theme: card.theme
                    motion: card.motion
                    compact: true
                    iconOnly: true
                    inlineIconHint: true
                    quietAction: true
                    icon: DesktopIcons.actionGlyph("reset")
                    title: "Restore " + card.title.toLowerCase()
                    shortcut: card.resetShortcut
                    onActivated: card.resetRequested()
                }
            }
        }

        ShellNumericInput {
            id: exactValue
            visible: card.exactEditorOpen
            width: parent.width
            height: visible ? implicitHeight : 0
            runtime: card.runtime
            theme: card.theme
            motion: card.motion
            title: card.title === "Quiet hours start" || card.title === "Quiet hours end" || card.title === "Schedule start" || card.title === "Schedule end" ? "Exact local minute (00:00 = 0)" : "Exact value"
            value: card.value
            minimum: card.from
            maximum: card.to
            wholeNumber: card.exactWholeNumber
            enabled: card.adjustable
            onValueCommitted: next => card.exactValueRequested(next)
            onEditEnded: {
                card.exactEditorOpen = false;
                card.selectedRequested();
            }
        }
        ShellSlider {
            id: parameterSlider
            width: parent.width
            height: Math.max(32, implicitHeight)
            theme: card.theme
            motion: card.motion
            from: card.from
            to: card.to
            value: card.value
            enabled: card.adjustable
            temperatureTrack: card.temperatureTrack
            density: card.temperatureTrack ? ShellSlider.Prominent : ShellSlider.Standard
            Accessible.role: Accessible.Slider
            Accessible.name: card.title + ": " + card.readback
            Accessible.description: card.description
            onInteractionStarted: card.selectedRequested()
            onValueRequested: next => card.valueRequested(next)
        }
    }
}
