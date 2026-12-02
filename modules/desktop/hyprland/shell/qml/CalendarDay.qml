import QtQuick

// The painted day deforms; the calendar cell's hit target stays fixed.
Item {
    id: cell

    required property Theme theme
    required property Motion motion

    property int day: 1
    property string heading: ""
    property int dayState: 0
    property bool picked: false
    property bool header: false

    signal activated

    Accessible.role: header ? Accessible.StaticText : Accessible.Button
    Accessible.name: header ? heading : "Day " + day + (picked ? ", selected" : "") + (dayState === 1 ? ", today" : "")
    Accessible.onPressAction: {
        if (!cell.header && cell.enabled)
            press.trigger();
    }

    implicitWidth: 42
    implicitHeight: 42

    ShellSurface {
        id: surface
        anchors.fill: parent
        theme: cell.theme
        motion: cell.motion
        surfaceLayer: ShellSurface.Control
        cornerRadius: cell.theme.radiusMedium
        borderColor: cell.picked ? (cell.dayState === 1 ? cell.theme.onColor(fillColor) : cell.theme.focusColor) : "transparent"
        borderWidth: cell.picked ? cell.theme.borderFocus : 0
        fillColor: cell.dayState === 1 ? cell.theme.solidFill(cell.theme.roleColor("calendar")) : "transparent"
        scale: press.defaultEffectScale

        Behavior on scale {
            enabled: cell.motion.enabled
            SpringAnimation {
                spring: cell.motion.pressSpring
                damping: cell.motion.pressDamping
                epsilon: cell.motion.pressEpsilon
            }
        }

        Text {
            anchors.centerIn: parent
            text: cell.header ? cell.heading : String(cell.day)
            color: cell.dayState === 1 ? cell.theme.onColor(surface.fillColor) : (cell.picked ? cell.theme.readableRoleColor("choice") : (cell.dayState === -1 ? cell.theme.textMuted : cell.theme.textStrong))
            opacity: cell.dayState === -1 ? 0.48 : 1
            font.family: cell.theme.runtime.fontSans
            font.pixelSize: cell.theme.fontSize(cell.header ? 10 : cell.width < 36 ? 11 : 14)
            font.weight: cell.header || cell.picked || cell.dayState === 1 ? Font.DemiBold : Font.Medium
        }
    }

    StateLayer {
        id: press
        anchors.fill: parent
        theme: cell.theme
        motion: cell.motion
        disabled: cell.header
        stateColor: cell.theme.roleColor("calendar")
        cornerRadius: surface.cornerRadius
        exponent: surface.exponent
        effectScaleX: surface.scale
        effectScaleY: surface.scale
        onActivated: cell.activated()
    }
}
