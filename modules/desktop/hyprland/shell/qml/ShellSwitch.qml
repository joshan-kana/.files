pragma ComponentBehavior: Bound
import QtQuick

// Visual switch shared by actions and compound tiles. Input remains with
// the owning StateLayer, so the track never becomes a competing hit target.
Item {
    id: control
    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion
    property bool checked: false
    property bool pressed: false
    property color accentColor: theme.toggleColor
    // Animate one normalized state value instead of the thumb's x binding.
    // The thumb also expands during a press; animating x and width separately
    // can leave the visual in the wrong position during repeated toggles.
    property real checkedProgress: checked ? 1 : 0
    Behavior on checkedProgress {
        Anim {
            motion: control.motion
            type: Anim.FastSpatial
        }
    }

    implicitWidth: Math.max(42, theme.fontSize(42))
    implicitHeight: Math.max(24, theme.fontSize(24))

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: control.checked ? control.theme.choiceFill(control.accentColor) : control.theme.controlBase
        border.color: control.checked ? control.theme.contrastColor(control.accentColor, color, 3) : control.theme.subtleBorder
        border.width: control.theme.borderThin
        Behavior on color {
            ColorAnimation {
                duration: control.motion.effectsFast
                easing.type: control.motion.effectsType
                easing.bezierCurve: control.motion.effectsCurve
            }
        }
        Behavior on border.color {
            ColorAnimation {
                duration: control.motion.effectsFast
                easing.type: control.motion.effectsType
                easing.bezierCurve: control.motion.effectsCurve
            }
        }

        Rectangle {
            id: thumb
            height: parent.height - control.theme.spacing1 * 2
            width: height + (control.pressed && control.motion.enabled ? control.theme.spacing1 * 1.5 : 0)
            radius: height / 2
            x: control.theme.spacing1 + Math.max(0, parent.width - width - control.theme.spacing1 * 2) * control.checkedProgress
            anchors.verticalCenter: parent.verticalCenter
            color: control.checked ? control.theme.contrastColor(control.accentColor, parent.color, 3) : control.theme.textMuted
            Behavior on color {
                ColorAnimation {
                    duration: control.motion.effectsFast
                    easing.type: control.motion.effectsType
                    easing.bezierCurve: control.motion.effectsCurve
                }
            }
            Behavior on width {
                Anim {
                    motion: control.motion
                    type: Anim.FastSpatial
                }
            }
            Text {
                anchors.centerIn: parent
                text: control.checked ? "✓" : "−"
                color: control.theme.onColor(thumb.color)
                font.family: control.runtime.fontSans
                font.pixelSize: control.theme.fontUtility
                font.weight: Font.DemiBold
            }
        }
    }
}
