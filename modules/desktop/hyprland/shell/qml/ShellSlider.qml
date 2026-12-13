pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: root

    required property var theme
    required property var motion

    property real from: 0
    property real to: 1
    property real value: 0
    property bool interactive: true
    // Animate external/keyboard changes, never fight pointer dragging.
    property bool animateValueChanges: true
    property color accentColor: theme.sliderColor
    readonly property color trackColor: theme.contrastColor(accentColor, theme.layer3, 3)
    property bool temperatureTrack: false
    property var referencePositions: []
    enum Density {
        Compact,
        Standard,
        Prominent
    }
    property int density: ShellSlider.Standard
    property real trackHeight: density === ShellSlider.Compact ? theme.compactTrack : density === ShellSlider.Prominent ? theme.prominentTrack : theme.standardTrack
    property real handleSize: theme.fontSize(density === ShellSlider.Compact ? 18 : density === ShellSlider.Prominent ? 28 : 22)
    // Material Expressive uses a narrow, vertical pill that compresses on
    // press. Keep its centre fixed so the pointer's requested value cannot
    // jump when the thumb changes shape.
    property real thumbTrackGap: 5
    readonly property real thumbCenterX: handleSize / 2 + displayedValue * Math.max(1, width - handleSize)
    readonly property bool thumbPressed: motion.enabled && (interaction.pressed || motion.keyboardSlider === root)
    readonly property bool thumbHovered: interaction.containsMouse && Math.abs(interaction.mouseX - thumbCenterX) <= handleSize * 0.85
    readonly property real normalizedValue: to === from ? 0 : Math.max(0, Math.min(1, (value - from) / (to - from)))
    property real displayedValue: interaction.pressed ? fractionForX(interaction.mouseX) : normalizedValue
    Behavior on displayedValue {
        enabled: root.animateValueChanges && root.motion.enabled && !interaction.pressed
        // A Bézier restarts its ease on every key-repeat event. Keep velocity
        // continuous while the target moves, including when direction reverses.
        SmoothedAnimation {
            velocity: 1.35
            duration: root.motion.spatialFast
            maximumEasingTime: 60
            reversingMode: SmoothedAnimation.Eased
        }
    }

    // Wheel input follows the same unit and bounds as pointer/keyboard edits.
    // Set wheelStep when the owner has a physical unit; otherwise use 5%.
    property real wheelStep: 0
    property string accessibleName: "Adjust value"
    readonly property real adjustmentStep: wheelStep > 0 ? wheelStep : (to - from) * 0.05

    Accessible.role: Accessible.Slider
    Accessible.name: accessibleName
    Accessible.description: "Value " + Number(value.toFixed(2)) + ", range " + from + " to " + to + ", step " + Number(adjustmentStep.toFixed(2))
    Accessible.onIncreaseAction: requestAdjustment(1)
    Accessible.onDecreaseAction: requestAdjustment(-1)
    activeFocusOnTab: enabled && interactive
    property Item focusReturnTarget: null

    function requestAdjustment(direction: int): void {
        if (!enabled || !interactive || to <= from)
            return;
        const next = Math.max(from, Math.min(to, value + adjustmentStep * direction));
        if (next === value)
            return;
        interactionStarted(next);
        valueRequested(next);
        interactionFinished(next);
    }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape && event.modifiers === Qt.NoModifier && root.activeFocus) {
            root.focus = false;
            if (root.focusReturnTarget)
                root.focusReturnTarget.forceActiveFocus();
            else if (root.parent)
                root.parent.forceActiveFocus();
            event.accepted = true;
        } else if (event.modifiers === Qt.NoModifier && (event.key === Qt.Key_Left || event.key === Qt.Key_Right)) {
            requestAdjustment(event.key === Qt.Key_Right ? 1 : -1);
            event.accepted = true;
        }
    }

    signal valueRequested(real value)
    signal interactionStarted(real value)
    signal interactionUpdated(real value)
    signal interactionFinished(real value)
    signal interactionCanceled

    implicitHeight: Math.max(handleSize, 28)
    opacity: enabled ? 1 : 0.42

    function fractionForX(mouseX: real): real {
        const usable = Math.max(1, width - handleSize);
        return Math.max(0, Math.min(1, (mouseX - handleSize / 2) / usable));
    }

    function valueForX(mouseX: real): real {
        return from + fractionForX(mouseX) * (to - from);
    }

    // The existing key-down dispatch owns the value change. Feedback stays
    // compressed until the physical key is released, even at a range limit.
    function beginKeyboardAdjustment(): void {
        if (enabled && visible && interactive && motion.enabled)
            motion.beginKeyboardAdjustment(root);
    }

    function clearKeyboardAdjustment(): void {
        if (motion && motion.keyboardSlider === root)
            motion.endKeyboardAdjustment();
    }

    onVisibleChanged: if (!visible)
        clearKeyboardAdjustment()
    onEnabledChanged: if (!enabled)
        clearKeyboardAdjustment()
    onInteractiveChanged: if (!interactive)
        clearKeyboardAdjustment()

    // Split the active and inactive tracks around the thumb instead of
    // painting a fake gap with an opaque colour over frosted surfaces.
    Rectangle {
        visible: root.temperatureTrack
        x: root.handleSize / 2
        width: Math.max(0, root.width - root.handleSize)
        height: root.trackHeight
        radius: height / 2
        anchors.verticalCenter: parent.verticalCenter
        // Physical colour temperature: warm at 2500 K, near-neutral at 6500 K.
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop {
                position: 0
                color: "#ff9e50"
            }
            GradientStop {
                position: 0.5
                color: "#ffdbb5"
            }
            GradientStop {
                position: 1
                color: "#fff9f5"
            }
        }
    }

    Rectangle {
        id: activeTrack
        visible: !root.temperatureTrack
        anchors.verticalCenter: parent.verticalCenter
        x: root.handleSize / 2
        width: Math.max(0, root.thumbCenterX - root.thumbTrackGap - x)
        height: root.trackHeight
        radius: height / 2
        color: root.trackColor
    }

    Rectangle {
        id: inactiveTrack
        visible: !root.temperatureTrack
        anchors.verticalCenter: parent.verticalCenter
        x: root.thumbCenterX + root.thumbTrackGap
        width: Math.max(0, root.width - root.handleSize / 2 - x)
        height: root.trackHeight
        radius: height / 2
        color: root.theme.layer3
    }

    Repeater {
        model: root.referencePositions
        delegate: Rectangle {
            required property real modelData
            width: Math.max(1, root.theme.borderThin)
            height: root.trackHeight + root.theme.spacing2
            radius: width / 2
            x: root.handleSize / 2 + Math.max(0, Math.min(1, modelData)) * Math.max(1, root.width - root.handleSize) - width / 2
            anchors.verticalCenter: parent.verticalCenter
            color: root.theme.textMuted
        }
    }

    Rectangle {
        id: handle
        width: Math.max(4, root.handleSize * (root.thumbPressed ? 0.26 : root.motion.enabled && root.thumbHovered ? 0.5 : 0.42))
        height: Math.min(root.height, root.handleSize)
        radius: width / 2
        x: root.thumbCenterX - width / 2
        anchors.verticalCenter: parent.verticalCenter
        color: root.temperatureTrack ? root.theme.textStrong : root.trackColor
        border.width: root.temperatureTrack ? 1 : 0
        border.color: root.theme.background

        Behavior on width {
            Anim {
                motion: root.motion
                type: Anim.FastSpatial
            }
        }
    }

    Rectangle {
        z: 1
        anchors.fill: parent
        anchors.margins: -root.theme.borderFocus
        visible: root.activeFocus
        color: "transparent"
        radius: root.theme.radiusSmall
        border.width: root.theme.borderFocus
        border.color: root.theme.focusColor
    }

    MouseArea {
        id: interaction
        anchors.fill: parent
        enabled: root.enabled && root.interactive
        hoverEnabled: true
        cursorShape: enabled ? (pressed ? Qt.ClosedHandCursor : Qt.PointingHandCursor) : Qt.ArrowCursor

        onWheel: event => {
            const delta = event.angleDelta.y !== 0 ? event.angleDelta.y : event.pixelDelta.y;
            if (delta === 0 || root.to <= root.from) {
                event.accepted = false;
                return;
            }
            const step = root.wheelStep > 0 ? root.wheelStep : (root.to - root.from) * 0.05;
            const next = Math.max(root.from, Math.min(root.to, root.value + Math.sign(delta) * step));
            if (next !== root.value) {
                root.interactionStarted(next);
                root.valueRequested(next);
                root.interactionFinished(next);
            }
            event.accepted = true;
        }
        onPressed: event => {
            const next = root.valueForX(event.x);
            root.interactionStarted(next);
            root.valueRequested(next);
        }
        onPositionChanged: event => {
            if (!pressed)
                return;
            const next = root.valueForX(event.x);
            root.interactionUpdated(next);
            root.valueRequested(next);
        }
        onReleased: event => {
            const next = root.valueForX(event.x);
            root.interactionFinished(next);
            root.valueRequested(next);
        }
        onCanceled: root.interactionCanceled()
    }
}
