pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: help

    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion

    property bool open: false
    property string title: "Controls"
    property var bindings: []
    property real backdropRadius: theme.radiusLarge
    property Item contentArea: null
    property bool keyboardScroll: false
    // An open help surface is a modal keyboard owner. Existing custom
    // key scopes may opt out and retain their own handlers.
    property bool ownsKeyboard: true
    property Item returnFocusItem: null

    function scrollHints(rows: int): void {
        if (!open)
            return;
        // Scroll between actual row boundaries: a wrapped shortcut or caption
        // must not turn one key press into a fractional row.
        const positions = [];
        const first = hintRepeater.itemAt(0);
        if (!first)
            return;
        for (let index = 0; index < hintRepeater.count; index++) {
            const item = hintRepeater.itemAt(index);
            if (item)
                positions.push(item.y - first.y);
        }
        let current = 0;
        for (let index = 1; index < positions.length; index++) {
            if (positions[index] > hintsViewport.contentY + 1)
                break;
            current = index;
        }
        const next = Math.max(0, Math.min(positions.length - 1, current + rows));
        const limit = Math.max(0, hintsViewport.contentHeight - hintsViewport.height);
        hintsViewport.contentY = Math.max(0, Math.min(limit, positions[next]));
    }

    onOpenChanged: {
        if (open) {
            hintsViewport.contentY = 0;
            if (ownsKeyboard) {
                returnFocusItem = help.Window.window?.activeFocusItem || null;
                helpKeySink.forceActiveFocus();
            }
        } else if (ownsKeyboard) {
            const previous = returnFocusItem;
            returnFocusItem = null;
            helpKeySink.focus = false;
            Qt.callLater(() => {
                if (!help.open && previous && previous !== helpKeySink && previous.visible && previous.enabled && previous.Window.window === help.Window.window)
                    previous.forceActiveFocus();
            });
        }
    }

    signal dismissed
    signal closeAllRequested

    z: 200
    visible: open || opacity > 0.01
    opacity: open ? 1 : 0

    FocusScope {
        id: helpKeySink
        anchors.fill: parent
        enabled: help.open && help.ownsKeyboard

        Keys.onShortcutOverride: event => {
            if (help.open)
                event.accepted = true;
        }

        Keys.onPressed: event => {
            if (!help.open)
                return;
            const matches = action => help.runtime.shellMatchesHint(action, event.key, event.modifiers);
            if (matches("ShellExpansionHost.closeAll")) {
                if (!event.isAutoRepeat)
                    help.closeAllRequested();
            } else if (matches("HubTabs.help") || matches("ShellExpansionHost.back") || event.key === help.runtime.shellKeyCode("controls", "Backspace")) {
                if (!event.isAutoRepeat)
                    help.dismissed();
            } else if (help.keyboardScroll) {
                if (help.runtime.shellNavigates("controls", "up", event.key, "all", event.modifiers) || matches("ShellExpansionHost.helpArrowUp"))
                    help.scrollHints(-1);
                else if (help.runtime.shellNavigates("controls", "down", event.key, "all", event.modifiers) || matches("ShellExpansionHost.helpArrowDown"))
                    help.scrollHints(1);
                else if (matches("ShellExpansionHost.helpPageUp") || matches("ShellExpansionHost.helpPgUp"))
                    help.scrollHints(-4);
                else if (matches("ShellExpansionHost.helpPageDown") || matches("ShellExpansionHost.helpPgDown"))
                    help.scrollHints(4);
            }
            event.accepted = true;
        }
    }

    Behavior on opacity {
        NumberAnimation {
            duration: help.motion.fast
            easing.type: help.open ? help.motion.enterType : help.motion.exitType
            easing.bezierCurve: help.open ? help.motion.enterCurve : help.motion.exitCurve
        }
    }

    // Use one consistent wash across the hub, so the blurred viewport's
    // card and clipping edges cannot leave separate rectangular bands.
    SquircleSurface {
        anchors.fill: parent
        exponent: help.theme.squircleExponent
        cornerRadius: help.backdropRadius
        fillColor: Qt.rgba(help.theme.background.r, help.theme.background.g, help.theme.background.b, help.theme.shellGlassEnabled ? 0.36 : 0.70)
        borderColor: "transparent"
        borderWidth: 0
    }

    MouseArea {
        anchors.fill: parent
        enabled: help.open
        onClicked: help.dismissed()
    }

    ShellSurface {
        id: helpCard

        width: Math.min((help.contentArea ? help.contentArea.width : parent.width) - theme.spacing5 * 2, 480)
        height: Math.min((help.contentArea ? help.contentArea.height : parent.height) - theme.spacing5 * 2, Math.max(180, content.implicitHeight + theme.spacing5 * 2))
        x: help.contentArea ? help.contentArea.mapToItem(help, 0, 0).x + (help.contentArea.width - width) / 2 : (parent.width - width) / 2
        y: help.contentArea ? help.contentArea.mapToItem(help, 0, 0).y + (help.contentArea.height - height) / 2 : (parent.height - height) / 2
        theme: help.theme
        motion: help.motion
        surfaceLayer: ShellSurface.Group
        cornerRadius: theme.radiusLarge
        elevated: true

        MouseArea {
            anchors.fill: parent
            onClicked: mouse => mouse.accepted = true
        }

        Flickable {
            id: hintsViewport
            anchors {
                fill: parent
                margins: help.theme.spacing5
            }
            contentWidth: width
            contentHeight: content.implicitHeight
            flickableDirection: Flickable.VerticalFlick
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            Column {
                id: content
                width: hintsViewport.width
                spacing: help.theme.spacing3

                Text {
                    width: parent.width
                    text: help.title
                    color: help.theme.textStrong
                    font.family: help.runtime.fontSans
                    font.pixelSize: help.theme.fontSize(19)
                    font.weight: Font.DemiBold
                }

                Rectangle {
                    width: parent.width
                    height: 1
                    color: help.theme.subtleBorder
                }

                Repeater {
                    id: hintRepeater
                    model: help.bindings

                    delegate: Item {
                        id: helpBinding
                        required property var modelData

                        width: content.width
                        readonly property bool stacked: shortcutHint.implicitWidth > width * 0.48
                        height: stacked ? shortcutHint.implicitHeight + help.theme.spacing1 + description.implicitHeight : Math.max(help.theme.fontSize(34), description.implicitHeight, shortcutHint.implicitHeight)

                        KeyHint {
                            id: shortcutHint
                            x: 0
                            y: helpBinding.stacked ? 0 : (helpBinding.height - height) / 2
                            runtime: help.runtime
                            theme: help.theme
                            shortcut: helpBinding.modelData.key
                        }

                        Column {
                            id: description
                            x: helpBinding.stacked ? 0 : Math.min(helpBinding.width * 0.48, Math.max(help.theme.fontSize(100), shortcutHint.implicitWidth)) + help.theme.spacing3
                            y: helpBinding.stacked ? shortcutHint.implicitHeight + help.theme.spacing1 : (helpBinding.height - height) / 2
                            width: Math.max(1, parent.width - x)
                            spacing: help.theme.spacing1
                            Text {
                                width: parent.width
                                text: helpBinding.modelData.action
                                color: help.theme.text
                                font.family: help.runtime.fontSans
                                font.pixelSize: help.theme.fontAction
                                wrapMode: Text.WordWrap
                            }
                            Text {
                                visible: !!helpBinding.modelData.state || helpBinding.modelData.available === false
                                width: parent.width
                                text: (helpBinding.modelData.state || "") + (helpBinding.modelData.available === false ? " · Unavailable" : "")
                                color: helpBinding.modelData.available === false ? help.theme.warning : help.theme.textMuted
                                font.family: help.runtime.fontSans
                                font.pixelSize: help.theme.fontSupporting
                                wrapMode: Text.WordWrap
                            }
                            Text {
                                visible: !!helpBinding.modelData.description
                                width: parent.width
                                text: helpBinding.modelData.description || ""
                                color: help.theme.textMuted
                                font.family: help.runtime.fontSans
                                font.pixelSize: help.theme.fontSupporting
                                wrapMode: Text.WordWrap
                            }
                        }
                    }
                }

                Text {
                    width: parent.width
                    text: help.keyboardScroll ? help.runtime.shellHint("ShellExpansionHost.helpScroll") + " scroll · " + help.runtime.shellHint("ShellExpansionHost.helpPage") + " page · " + help.runtime.shellHint("HubTabs.help") + "/" + help.runtime.shellHint("ShellExpansionHost.back") + " return" : help.runtime.shellHint("HubTabs.help") + " or " + help.runtime.shellHint("ShellExpansionHost.back") + " to return"
                    horizontalAlignment: Text.AlignRight
                    color: help.theme.textMuted
                    font.family: help.runtime.fontSans
                    font.pixelSize: help.theme.fontSize(10)
                }
            }
        }
    }
}
