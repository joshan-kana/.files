pragma ComponentBehavior: Bound
import QtQuick
import "DesktopIcons.js" as DesktopIcons

Item {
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
    // Flow-owned rows and their internal controls must use one layout clock.
    property bool animateLayout: false
    property real layoutTargetWidth: 0
    property real readbackWidth: theme.fontSize(78)
    property bool editable: false
    property string editShortcut: ""
    property real numericValue: 0
    property real minimum: 0
    property real maximum: 100
    property bool wholeNumber: true
    readonly property bool editing: editable && preciseInput.editing
    readonly property real labelReveal: motion.labelMorphInProgress ? motion.labelNamedReveal : (theme.showActionNames ? 1 : 0)
    signal decreased
    signal increased
    signal valueCommitted(real next)
    signal editEnded
    property real spacing: Math.max(2, theme.spacing1 / 2)
    readonly property real minimumButtonWidth: Math.max(theme.minActionTarget, theme.fontSize(90))
    readonly property real minimumButtonsWidth: Math.max(down.implicitWidth, fillAvailableWidth ? minimumButtonWidth : 0) + Math.max(up.implicitWidth, fillAvailableWidth ? minimumButtonWidth : 0) + spacing * 2
    TextMetrics {
        id: titleMetrics
        text: stepper.title
        font.family: stepper.runtime.fontSans
        font.pixelSize: stepper.theme.fontUtility
    }
    TextMetrics {
        id: valueMetrics
        text: stepper.readback
        font.family: stepper.runtime.fontMono
        font.pixelSize: stepper.theme.fontReadback
        font.weight: Font.DemiBold
    }
    // Never measure the live, wrapped readback surface to determine the
    // enclosing flow's destination: its width already depends on that flow.
    readonly property real naturalReadbackWidth: Math.max(readbackWidth, valueMetrics.advanceWidth + theme.spacing2 * 2, theme.showActionNames ? titleMetrics.advanceWidth + theme.spacing2 * 2 : 0)
    implicitWidth: minimumButtonsWidth + naturalReadbackWidth

    readonly property real buttonHeight: Math.max(theme.minActionTarget, down.implicitHeight, up.implicitHeight)
    function readbackHeightForWidth(proposedWidth: real, namedMode: var): real {
        const available = Math.max(1, proposedWidth - theme.spacing2 * 2);
        const titleLines = (namedMode === undefined ? theme.showActionNames : namedMode) ? Math.max(1, Math.ceil(titleMetrics.advanceWidth / available)) : 0;
        const valueLines = Math.max(1, Math.ceil(valueMetrics.advanceWidth / available));
        return Math.max(theme.minActionTarget, buttonHeight, titleLines * theme.fontUtility * 1.3 + valueLines * theme.fontReadback * 1.3 + theme.spacing2 * 2);
    }
    function layoutHeightForWidth(proposedWidth: real, namedMode: var): real {
        const willStack = proposedWidth + 1 < implicitWidth;
        const readbackArea = willStack ? proposedWidth : Math.max(1, proposedWidth - minimumButtonsWidth);
        const naturalHeight = readbackHeightForWidth(readbackArea, namedMode);
        return willStack ? naturalHeight + spacing + buttonHeight : naturalHeight;
    }
    readonly property bool stacked: (layoutTargetWidth > 0 ? layoutTargetWidth : width) + 1 < implicitWidth
    implicitHeight: layoutHeightForWidth(layoutTargetWidth > 0 ? layoutTargetWidth : width)
    readonly property real preferredLayoutHeight: layoutHeightForWidth(implicitWidth)
    height: implicitHeight
    Behavior on x {
        enabled: stepper.animateLayout
        Anim {
            motion: stepper.motion
            type: Anim.DefaultSpatial
        }
    }
    Behavior on y {
        enabled: stepper.animateLayout
        Anim {
            motion: stepper.motion
            type: Anim.DefaultSpatial
        }
    }
    Behavior on width {
        enabled: stepper.animateLayout
        Anim {
            motion: stepper.motion
            type: Anim.DefaultSpatial
        }
    }
    Behavior on height {
        enabled: stepper.animateLayout
        Anim {
            motion: stepper.motion
            type: Anim.DefaultSpatial
        }
    }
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
        width: stepper.stacked ? Math.max(stepper.theme.minActionTarget, Math.min(implicitWidth, (stepper.width - stepper.spacing) / 2)) : Math.max(implicitWidth, stepper.fillAvailableWidth ? stepper.minimumButtonWidth : 0)
        height: stepper.stacked ? stepper.buttonHeight : readbackSurface.height
        x: stepper.stacked ? (stepper.width - down.width - up.width - stepper.spacing) / 2 : 0
        y: stepper.stacked ? readbackSurface.height + stepper.spacing : 0
        animateLayout: stepper.animateLayout
        runtime: stepper.runtime
        theme: stepper.theme
        motion: stepper.motion
        iconOnly: true
        inlineIconHint: false
        compact: true
        activeColor: stepper.theme.valueColor
        connectedGroup: true
        restingRadius: stepper.theme.radiusMedium
        neighborPressed: up.visualPressed
        icon: DesktopIcons.actionGlyph("decrease")
        Accessible.name: "Decrease " + stepper.title.toLowerCase()
        shortcut: stepper.decreaseShortcut
        enabled: stepper.canDecrease
        onActivated: stepper.decreased()
    }
    ShellSurface {
        id: readbackSurface
        implicitWidth: stepper.naturalReadbackWidth
        width: Math.max(1, Math.min(stepper.width, stepper.stacked ? stepper.width : Math.max(implicitWidth, stepper.fillAvailableWidth ? stepper.width - down.width - up.width - stepper.spacing * 2 : 0)))
        // Match the enclosing row's painted height, not the instantly
        // switched label destination. The −/+ buttons must share its clock.
        height: stepper.stacked ? Math.max(1, stepper.height - stepper.buttonHeight - stepper.spacing) : stepper.height
        x: stepper.stacked ? (stepper.width - width) / 2 : down.width + stepper.spacing
        y: 0
        Behavior on x {
            enabled: stepper.animateLayout
            Anim {
                motion: stepper.motion
                type: Anim.DefaultSpatial
            }
        }
        theme: stepper.theme
        motion: stepper.motion
        surfaceLayer: ShellSurface.Control
        fillColor: stepper.theme.expressiveSurfaceStrong
        cornerRadius: stepper.theme.radiusMedium
        Accessible.role: stepper.editable ? Accessible.Button : Accessible.StaticText
        Accessible.name: stepper.title + ", " + stepper.readback
        Column {
            id: labels
            anchors.centerIn: parent
            width: Math.max(1, readbackSurface.width - stepper.theme.spacing2 * 2)
            spacing: 0
            ShellText {
                id: titleText
                visible: stepper.theme.showActionNames || opacity > 0
                opacity: stepper.labelReveal
                height: stepper.labelReveal * implicitHeight
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                runtime: stepper.runtime
                theme: stepper.theme
                text: stepper.title
                wrapMode: Text.WordWrap
                textRole: ShellText.Utility
            }
            ShellText {
                id: valueText
                visible: !stepper.editable
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                runtime: stepper.runtime
                theme: stepper.theme
                text: stepper.readback
                wrapMode: Text.WordWrap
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
        width: stepper.stacked ? Math.max(stepper.theme.minActionTarget, Math.min(implicitWidth, (stepper.width - stepper.spacing) / 2)) : Math.max(implicitWidth, stepper.fillAvailableWidth ? stepper.minimumButtonWidth : 0)
        height: stepper.stacked ? stepper.buttonHeight : readbackSurface.height
        x: stepper.stacked ? down.x + down.width + stepper.spacing : readbackSurface.x + readbackSurface.width + stepper.spacing
        y: stepper.stacked ? readbackSurface.height + stepper.spacing : 0
        animateLayout: stepper.animateLayout
        runtime: stepper.runtime
        theme: stepper.theme
        motion: stepper.motion
        iconOnly: true
        inlineIconHint: false
        compact: true
        activeColor: stepper.theme.valueColor
        connectedGroup: true
        restingRadius: stepper.theme.radiusMedium
        neighborPressed: down.visualPressed
        icon: DesktopIcons.actionGlyph("increase")
        Accessible.name: "Increase " + stepper.title.toLowerCase()
        shortcut: stepper.increaseShortcut
        enabled: stepper.canIncrease
        onActivated: stepper.increased()
    }
}
