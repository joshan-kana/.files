import QtQuick

ShellSurface {
    id: nav

    required property string icon
    required property RuntimeConfig runtime
    property string shortcut: ""
    property string actionName: "Change month"

    Accessible.role: Accessible.Button
    Accessible.name: actionName
    Accessible.onPressAction: nav.activated()

    signal activated

    implicitWidth: Math.max(42, shortcutHint.implicitWidth + theme.fontSize(17) + theme.spacing2 * 2)
    implicitHeight: Math.max(theme.minActionTarget, 40)
    surfaceLayer: ShellSurface.Control
    cornerRadius: motion.enabled && press.visualPressed ? theme.radiusSmall : theme.radiusMedium
    Behavior on cornerRadius {
        enabled: nav.motion.enabled
        Anim {
            motion: nav.motion
            type: Anim.FastSpatial
        }
    }
    fillColor: theme.expressiveSurfaceStrong

    Text {
        anchors.left: parent.left
        anchors.leftMargin: nav.theme.spacing2
        anchors.verticalCenter: parent.verticalCenter
        text: nav.icon
        color: nav.theme.textStrong
        font.family: "Symbols Nerd Font"
        font.pixelSize: nav.theme.fontSize(17)
    }

    KeyHint {
        id: shortcutHint
        anchors.right: parent.right
        anchors.rightMargin: nav.theme.spacing1
        anchors.verticalCenter: parent.verticalCenter
        runtime: nav.runtime
        theme: nav.theme
        shortcut: nav.shortcut
        compact: true
    }

    StateLayer {
        id: press
        theme: nav.theme
        motion: nav.motion
        cornerRadius: nav.cornerRadius
        keyboardFocusable: true
        Accessible.role: Accessible.Button
        Accessible.name: nav.actionName
        Accessible.onPressAction: nav.activated()
        onActivated: nav.activated()
    }
}
