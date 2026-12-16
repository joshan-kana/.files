pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: button

    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion

    property string icon: ""
    property bool lockGlyph: false
    property string label: ""
    property string shortcut: ""
    property bool selected: false
    property bool active: false
    property bool armed: false
    property color accentColor: theme.roleColor("resources")

    Accessible.role: Accessible.Button
    Accessible.name: button.armed ? button.label + ", pending confirmation" : button.label
    Accessible.description: button.armed ? "Use the dedicated Confirm action or Escape to cancel" : ""
    Accessible.onPressAction: {
        if (button.enabled && !button.armed)
            button.trigger();
    }

    signal activated
    signal hovered
    function trigger(): void {
        pointer.trigger();
    }

    implicitWidth: 154
    implicitHeight: 155

    // Port of end-4's large morphing session buttons. The existing squircle
    // owns the geometry; neither a second shape implementation nor a mask is needed.
    ShellSurface {
        id: surface
        anchors {
            top: parent.top
            horizontalCenter: parent.horizontalCenter
        }
        width: 115
        height: 115
        scale: button.motion.enabled && pointer.visualPressed ? button.motion.pressScaleNormal : 1
        Behavior on scale {
            enabled: button.motion.enabled
            SpringAnimation {
                spring: button.motion.pressSpring
                damping: button.motion.pressDamping
                epsilon: button.motion.pressEpsilon
            }
        }
        theme: button.theme
        motion: button.motion
        cornerRadius: button.selected || pointer.pointerHovered ? width / 2 : button.theme.radiusLarge
        exponent: button.selected || pointer.pointerHovered ? 2.2 : button.theme.squircleExponent
        fillColor: button.armed ? button.theme.focusFill : button.selected || button.active ? button.theme.choiceFill(button.active ? button.theme.toggleColor : button.theme.choiceColor) : button.theme.expressiveSurfaceStrong
        luminous: button.active
        luminousColor: button.accentColor
        outlined: button.active
        borderColor: button.armed ? button.theme.warning : button.selected ? button.theme.focusColor : button.active ? button.theme.toggleColor : "transparent"
        borderWidth: button.selected || button.armed || button.active ? button.theme.borderFocus : 0

        Behavior on cornerRadius {
            NumberAnimation {
                duration: button.motion.spatialFast
                easing.type: button.motion.spatialType
                easing.bezierCurve: button.motion.spatialCurve
            }
        }
        Behavior on exponent {
            NumberAnimation {
                duration: button.motion.spatialFast
                easing.type: button.motion.spatialType
                easing.bezierCurve: button.motion.spatialCurve
            }
        }

        // The icon represents the action, not hover or keyboard focus.
        // Reuse the same vector lock as the session lock screen.
        LockGlyph {
            visible: button.lockGlyph
            anchors.centerIn: parent
            width: 46
            height: 46
            color: button.armed ? button.theme.warning : button.accentColor
        }

        Text {
            visible: !button.lockGlyph
            anchors.centerIn: parent
            text: button.icon
            color: button.armed ? button.theme.warning : button.accentColor
            font.family: "Symbols Nerd Font"
            font.pixelSize: button.theme.fontSize(43)
            font.weight: Font.Normal
        }

        TileKeyHint {
            primary: true
            runtime: button.runtime
            theme: button.theme
            motion: button.motion
            circular: button.selected || pointer.pointerHovered
            shortcut: button.shortcut
            compact: true
            emphasized: button.selected
            emphasisColor: button.theme.focusColor
        }
    }

    StateLayer {
        id: pointer
        anchors.fill: surface
        effectScaleX: surface.scale
        effectScaleY: surface.scale
        theme: button.theme
        motion: button.motion
        selected: button.selected
        cornerRadius: surface.cornerRadius
        exponent: surface.exponent
        onEntered: button.hovered()
        onActivated: button.activated()
    }

    Text {
        anchors {
            top: surface.bottom
            topMargin: button.theme.spacing2
            horizontalCenter: parent.horizontalCenter
        }
        text: button.armed ? button.label.toUpperCase() + " PENDING" : button.label
        color: button.armed ? button.theme.warning : button.selected ? button.accentColor : button.theme.textStrong
        font.family: button.runtime.fontSans
        font.pixelSize: button.theme.fontSize(11)
        font.weight: button.selected ? Font.DemiBold : Font.Medium
    }
}
