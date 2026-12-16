import QtQuick

// Present one visible shortcut and its action on the same optical centreline.
// The parent controls placement; this component owns all keycap geometry.
Item {
    id: hint
    required property var runtime
    required property var theme
    required property string shortcut
    property string actionId: ""
    property string label: ""
    readonly property bool hasShortcut: shortcut.trim().length > 0
    property bool showLabel: label.trim().length > 0
    property bool compact: false
    property bool emphasized: false
    property color emphasisColor: theme.focusColor
    property bool available: true

    visible: hasShortcut || showLabel
    implicitWidth: (hasShortcut ? cap.width : 0) + (showLabel ? (hasShortcut ? theme.keyHintGap : 0) + caption.implicitWidth : 0)
    implicitHeight: Math.max(hasShortcut ? cap.height : 0, showLabel ? caption.implicitHeight : 0)
    opacity: available ? 1 : 0.55

    Rectangle {
        id: cap
        visible: hint.hasShortcut
        height: hint.compact ? Math.max(20, hint.theme.keycapHeight - 5) : hint.theme.keycapHeight
        width: chord.implicitWidth + (hint.compact ? Math.max(8, hint.theme.keycapInset * 2 - 4) : hint.theme.keycapInset * 2)
        radius: Math.min(9, height / 3)
        anchors.verticalCenter: parent.verticalCenter
        // Use the same material as action controls, without bright inverted caps.
        color: hint.theme.expressiveSurfaceStrong
        border.width: hint.emphasized ? hint.theme.borderFocus : hint.theme.borderThin
        border.color: hint.emphasized ? hint.theme.contrastColor(hint.emphasisColor, cap.color, 3) : hint.theme.subtleBorder

        KeyChord {
            id: chord
            anchors.centerIn: parent
            shortcut: hint.shortcut
            fontFamily: hint.runtime.fontMono
            fontSize: hint.compact ? hint.theme.fontSize(9) : hint.theme.fontKeyHint
            modifierScale: 1
            textColor: hint.emphasized ? hint.theme.textStrong : hint.theme.text
        }
    }

    Text {
        id: caption
        x: hint.hasShortcut ? cap.width + hint.theme.keyHintGap : 0
        anchors.verticalCenter: parent.verticalCenter
        visible: hint.showLabel
        text: hint.label
        color: hint.theme.textMuted
        font.family: hint.runtime.fontSans
        font.pixelSize: hint.theme.fontKeyHint
        font.weight: Font.Medium
    }
}
