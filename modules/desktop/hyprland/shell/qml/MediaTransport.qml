pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: root

    required property MediaState media
    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion
    property bool compact: false
    property real minimumRowHeight: 0
    property bool simple: false
    property int pressedIndex: -1
    // Only the responsive layout changes the delegate identities. Player
    // state updates bind to individual buttons, preserving in-flight feedback.
    readonly property var actions: [
        {
            action: "previous",
            glyph: "󰒮"
        },
        {
            action: "back",
            glyph: "󰒫"
        },
        {
            action: "play",
            glyph: "󰐊"
        },
        {
            action: "forward",
            glyph: "󰒬"
        },
        {
            action: "next",
            glyph: "󰒭"
        }
    ].filter(item => !simple || item.action === "previous" || item.action === "play" || item.action === "next")
    onSimpleChanged: pressedIndex = -1

    implicitWidth: buttons.naturalWidth
    // The enclosing page tracks the painted transport height while layout
    // measurement uses the same precomputed destination as other action rows.
    implicitHeight: buttons.height
    readonly property real layoutDestinationHeight: buttons.destination.height
    height: implicitHeight

    function canActivate(action: string): bool {
        switch (action) {
        case "previous":
            return media.canGoPrevious;
        case "next":
            return media.canGoNext;
        case "play":
            return media.canTogglePlaying;
        case "back":
        case "forward":
            return media.seekable;
        default:
            return false;
        }
    }

    function activate(action: string): void {
        if (!canActivate(action))
            return;
        switch (action) {
        case "previous":
            root.media.previous();
            break;
        case "back":
            root.media.seekStep(-1);
            break;
        case "play":
            root.media.togglePlaying();
            break;
        case "forward":
            root.media.seekStep(1);
            break;
        case "next":
            root.media.next();
            break;
        }
    }

    function triggerAction(action: string, autoRepeat: bool): void {
        if (!canActivate(action) || (autoRepeat && action !== "back" && action !== "forward"))
            return;
        const index = actions.findIndex(item => item.action === action);
        const button = transportButtons.itemAt(index) as ShellAction;
        if (button)
            button.trigger();
        else
            activate(action);
    }

    function hint(action: string): string {
        switch (action) {
        case "previous":
            return runtime.shellHint(compact ? "MediaTransport.previousCompact" : "MediaTransport.previous");
        case "next":
            return runtime.shellHint(compact ? "MediaTransport.nextCompact" : "MediaTransport.next");
        case "back":
            return runtime.shellHint("MediaTransport.back");
        case "forward":
            return runtime.shellHint("MediaTransport.forward");
        default:
            return runtime.shellHint(compact ? "MediaTransport.playCompact" : "MediaTransport.play");
        }
    }

    function label(action: string): string {
        switch (action) {
        case "previous":
            return "Previous track";
        case "next":
            return "Next track";
        case "back":
            return "Seek backward";
        case "forward":
            return "Seek forward";
        default:
            return media.playing ? "Pause playback" : "Resume playback";
        }
    }

    CenteredActionFlow {
        id: buttons
        width: root.width
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: root.theme.spacing2
        fillWidth: true
        equalWidth: true
        synchronizedLabels: true
        showActionNames: root.theme.showActionNames
        motion: root.motion
        minimumRowHeight: root.minimumRowHeight
        // A Repeater owns the actual action instances, not a second list of
        // transport state. Geometry follows their current titles and keycaps.

        Repeater {
            id: transportButtons
            model: root.actions
            delegate: ShellAction {
                id: transportButton
                required property var modelData
                required property int index
                readonly property real preferredLayoutWidth: Math.max(implicitWidth, root.compact ? 48 : 70)
                width: buttons.actionWidth(transportButton)
                height: Math.max(46, buttons.rowHeight(transportButton))
                animateLayout: true
                runtime: root.runtime
                theme: root.theme
                motion: root.motion
                compact: true
                horizontalCompact: true
                iconOnly: true
                iconHint: true
                // Rest at full size like other shell actions; neighbours still
                // compress when this transport button is pressed.
                connectedGroup: false
                neighborPressed: root.pressedIndex >= 0 && Math.abs(root.pressedIndex - index) === 1
                icon: modelData.action === "play" && root.media.playing ? "󰏤" : modelData.glyph
                title: root.label(modelData.action)
                shortcut: root.hint(modelData.action)
                prominentAction: modelData.action === "play" && !root.compact && enabled
                active: modelData.action === "play" && root.media.playing
                enabled: root.canActivate(modelData.action)
                onVisualPressedChanged: {
                    if (visualPressed)
                        root.pressedIndex = index;
                    else if (root.pressedIndex === index)
                        root.pressedIndex = -1;
                }
                onActivated: root.activate(modelData.action)
            }
        }
    }
}
