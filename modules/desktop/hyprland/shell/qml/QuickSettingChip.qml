pragma ComponentBehavior: Bound
import QtQuick
import "DesktopIcons.js" as DesktopIcons

// Compact, live-state action for the Controls strip. The caller owns the action.
Item {
    id: chip

    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion
    property string title: ""
    property string subtitle: ""
    // A live readback is not an action name. It stays visible in both modes.
    property string readback: ""
    property bool essentialLabel: false
    readonly property bool labelsVisible: theme.showActionNames || essentialLabel
    readonly property real labelReveal: essentialLabel ? 1 : motion.labelMorphInProgress ? motion.labelNamedReveal : (labelsVisible ? 1 : 0)
    readonly property string supportingText: readback.length > 0 ? readback : subtitle
    property string icon: ""
    property string actionId: ""
    property string shortcut: actionId.length > 0 ? runtime.shellHint(actionId) : ""
    property string detailActionId: ""
    property string detailShortcut: detailActionId.length > 0 ? runtime.shellHint(detailActionId) : ""
    property string detailName: "Open " + title + " details"
    readonly property bool hasDetails: detailActionId.length > 0
    readonly property bool hasPrimary: actionId.length > 0
    signal detailsRequested
    property bool primaryAvailable: true
    property bool active: false
    property bool switchControl: false
    property bool checked: active
    property string primaryName: switchControl ? "Toggle " + title : title
    property color activeColor: theme.commandColor

    // A direct action retains its shortcut even when the keycap cannot fit.
    // The owning Controls footer renders only the omitted keycaps.
    readonly property bool pairedHintsFit: quickAction.hintsFit(width, primaryHint.implicitWidth, detailHint.implicitWidth)
    readonly property bool primaryHintFits: shortcut.length > 0 && (detailShortcut.length === 0 || pairedHintsFit)
    readonly property bool detailHintFits: detailShortcut.length > 0 && (shortcut.length === 0 || pairedHintsFit)
    readonly property var overflowHints: quickAction.hiddenHints({
        shortcut: shortcut,
        name: primaryName,
        available: primaryAvailable,
        fits: primaryHintFits
    }, {
        shortcut: detailShortcut,
        name: detailName,
        available: true,
        fits: detailHintFits
    })

    property bool foregroundBusy: false
    property color foregroundColor: theme.progressColor

    signal activated

    function trigger(): void {
        if (!enabled || !primaryAvailable)
            return;
        if (hasDetails && hasPrimary)
            quickAction.trigger();
        else
            press.trigger();
    }

    function triggerDetails(): void {
        if (!enabled)
            return;
        press.trigger();
    }

    readonly property real baseLayoutWidth: Math.max(140 * theme.textScale, supportingMetrics.advanceWidth + theme.spacing2 * 2, Math.max(theme.fontSize(42), primaryHint.implicitWidth) + detailHint.implicitWidth + theme.spacing4 * 2 + theme.iconLarge)
    // Both label modes use the same row capacity. Mode-specific height comes
    // from the flow's single destination decision, not each child remeasuring.
    readonly property real layoutMinimumWidth: Math.max(baseLayoutWidth, labelMetrics.advanceWidth + theme.spacing2 * 2)
    implicitWidth: Math.max(baseLayoutWidth, labelsVisible ? labelMetrics.advanceWidth + theme.spacing2 * 2 : 0)
    // Measure the destination height, not the currently animating label's
    // height; the parent Flow should reflow once per mode change, not per frame.
    readonly property real namedContentHeight: chip.theme.fontSize(21) + chip.theme.spacing1 + tileLabel.implicitHeight + (supportingText.length > 0 ? chip.theme.spacing1 + valueText.implicitHeight : 0)
    readonly property real minimalContentHeight: chip.theme.fontSize(21) + (supportingText.length > 0 ? chip.theme.spacing1 + valueText.implicitHeight : 0)
    implicitHeight: Math.max(72, (labelsVisible ? namedContentHeight : minimalContentHeight) + theme.spacing4 * 2)
    // Measure the destination from text metrics and target width only. Never
    // derive row geometry from text whose width is currently animating.
    function layoutHeightForWidth(proposedWidth: real, namedMode: var): real {
        const available = Math.max(1, proposedWidth - theme.spacing2 * 2);
        const labelsForLayout = namedMode === undefined ? labelsVisible : namedMode || essentialLabel;
        const labelLines = labelsForLayout ? Math.max(1, Math.ceil(labelMetrics.advanceWidth / available)) : 0;
        const supportingLines = supportingText.length > 0 ? Math.max(1, Math.ceil(supportingMetrics.advanceWidth / available)) : 0;
        return Math.max(72, theme.fontSize(21) + (labelLines > 0 ? theme.spacing1 + labelLines * theme.fontCompactAction * 1.25 : 0) + (supportingLines > 0 ? theme.spacing1 + supportingLines * theme.fontSupporting * 1.25 : 0) + theme.spacing4 * 2);
    }
    readonly property real preferredLayoutHeight: layoutHeightForWidth(implicitWidth)
    // This control may also appear outside a managed tile flow.
    property bool animateLayout: true
    Behavior on x {
        enabled: chip.animateLayout
        Anim {
            motion: chip.motion
            type: Anim.DefaultSpatial
        }
    }
    Behavior on y {
        enabled: chip.animateLayout
        Anim {
            motion: chip.motion
            type: Anim.DefaultSpatial
        }
    }
    Behavior on width {
        enabled: chip.animateLayout
        Anim {
            motion: chip.motion
            type: Anim.DefaultSpatial
        }
    }
    Behavior on height {
        enabled: chip.animateLayout
        Anim {
            motion: chip.motion
            type: Anim.DefaultSpatial
        }
    }
    opacity: enabled ? 1 : 0.42
    Behavior on opacity {
        Anim {
            motion: chip.motion
            type: Anim.FastEffects
        }
    }
    TextMetrics {
        id: labelMetrics
        text: chip.title
        font: tileLabel.font
    }
    TextMetrics {
        id: supportingMetrics
        text: chip.supportingText.length > 0 ? chip.supportingText : "0"
        font: valueText.font
    }
    Accessible.role: Accessible.Grouping
    Accessible.name: title
    Accessible.description: supportingText

    ShellSurface {
        id: chipSurface
        foregroundBusy: chip.foregroundBusy
        foregroundColor: chip.foregroundColor
        scale: press.defaultEffectScale
        anchors.fill: parent
        theme: chip.theme
        motion: chip.motion
        surfaceLayer: ShellSurface.Control
        cornerRadius: chip.active ? chip.theme.radiusLarge : chip.theme.radiusMedium
        luminous: chip.active
        luminousColor: chip.activeColor
        outlined: chip.active || press.activeFocus
        borderColor: press.activeFocus ? chip.theme.focusColor : chip.active ? chip.activeColor : "transparent"
        hovered: press.pointerHovered || press.manualHover
        fillColor: chip.active ? chip.theme.blend(chip.theme.controlBase, chip.activeColor, chip.theme.dark ? 0.12 : 0.08) : chip.theme.expressiveSurfaceStrong

        Behavior on cornerRadius {
            Anim {
                motion: chip.motion
                type: Anim.FastSpatial
            }
        }

        // Icon and title retain their own layout while shortcuts are anchored
        // independently to the tile surface.
        Column {
            id: tileContent
            anchors.centerIn: parent
            width: Math.max(1, parent.width - chip.theme.spacing2 * 2)
            spacing: chip.theme.spacing1

            Item {
                width: parent.width
                height: Math.max(chip.theme.keycapHeight - 3, chip.theme.fontSize(21))
                Text {
                    anchors {
                        horizontalCenter: parent.horizontalCenter
                        verticalCenter: parent.verticalCenter
                    }
                    text: chip.icon
                    color: chip.theme.readableColor(chip.activeColor, chipSurface.fillColor)
                    font.family: "Symbols Nerd Font"
                    font.pixelSize: chip.theme.fontSize(20)
                    scale: chip.labelsVisible ? 1 : 1.25
                    Behavior on scale {
                        Anim {
                            motion: chip.motion
                            type: Anim.DefaultSpatial
                        }
                    }
                }
            }

            ShellText {
                id: tileLabel
                width: parent.width
                runtime: chip.runtime
                theme: chip.theme
                text: chip.title
                visible: chip.labelsVisible || opacity > 0
                opacity: chip.labelReveal
                height: chip.labelReveal * implicitHeight
                Behavior on opacity {
                    enabled: !chip.motion.labelMorphInProgress
                    Anim {
                        motion: chip.motion
                        type: Anim.FastEffects
                    }
                }
                Behavior on height {
                    enabled: !chip.motion.labelMorphInProgress
                    Anim {
                        motion: chip.motion
                        type: Anim.DefaultSpatial
                    }
                }
                color: chip.theme.textStrong
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                font.pixelSize: chip.theme.fontCompactAction
                font.weight: chip.active ? Font.DemiBold : Font.Medium
            }
            ShellText {
                id: valueText
                visible: chip.supportingText.length > 0
                width: parent.width
                runtime: chip.runtime
                theme: chip.theme
                text: chip.supportingText
                textRole: ShellText.Utility
                color: chip.theme.textMuted
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
            }
        }
        // Shortcut hints identify keys, not pointer targets. The switch or
        // cycle control owns the action; the remaining tile opens details.
        Item {
            id: primaryAffordance
            visible: chip.hasPrimary && chip.hasDetails
            opacity: chip.primaryAvailable ? 1 : 0.42
            width: Math.max(Math.max(switchVisual.width, cycleVisual.width), chip.shortcut.length > 0 ? primaryHint.implicitWidth : 0)
            height: (chip.hasDetails ? Math.max(switchVisual.height, cycleVisual.height) + chip.theme.spacing1 : 0) + (chip.primaryHintFits ? primaryHint.implicitHeight : 0)
            anchors {
                top: parent.top
                left: parent.left
                topMargin: chip.theme.spacing1
                leftMargin: chip.theme.spacing2
            }

            ShellSwitch {
                id: switchVisual
                visible: chip.switchControl
                x: (parent.width - width) / 2
                width: Math.max(42, chip.theme.fontSize(42))
                height: Math.max(24, chip.theme.fontSize(24))
                runtime: chip.runtime
                theme: chip.theme
                motion: chip.motion
                checked: chip.checked
                pressed: quickAction.visualPressed
                accentColor: chip.activeColor
            }
            ShellSurface {
                id: cycleVisual
                visible: !chip.switchControl && chip.hasDetails
                x: (parent.width - width) / 2
                width: Math.max(42, chip.theme.fontSize(42))
                height: Math.max(24, chip.theme.fontSize(24))
                theme: chip.theme
                motion: chip.motion
                surfaceLayer: ShellSurface.Control
                cornerRadius: chip.theme.radiusSmall
                fillColor: chip.theme.expressiveSurfaceStrong

                Text {
                    anchors.centerIn: parent
                    text: DesktopIcons.actionGlyph("refresh")
                    font.family: "Symbols Nerd Font"
                    font.pixelSize: chip.theme.fontSize(16)
                    color: chip.theme.readableColor(chip.activeColor, cycleVisual.fillColor)
                }
            }
            KeyHint {
                id: primaryHint
                x: (parent.width - width) / 2
                y: chip.hasDetails ? Math.max(switchVisual.height, cycleVisual.height) + chip.theme.spacing1 : 0
                visible: chip.primaryHintFits
                width: implicitWidth
                height: implicitHeight
                shortcut: chip.shortcut
                compact: true
                runtime: chip.runtime
                theme: chip.theme
                available: chip.primaryAvailable
            }
        }
        // A single-action tile owns its shortcut at the top-left too.
        // Dual-action tiles already display it beneath their primary control.
        TileKeyHint {
            visible: chip.hasPrimary && !chip.hasDetails && chip.primaryHintFits
            shortcut: chip.shortcut
            compact: true
            runtime: chip.runtime
            motion: chip.motion
            theme: chip.theme
            available: chip.primaryAvailable
            emphasisColor: chip.activeColor
        }
        TileKeyHint {
            id: detailHint
            visible: chip.detailHintFits
            shortcut: chip.detailShortcut
            compact: true
            runtime: chip.runtime
            motion: chip.motion
            theme: chip.theme
            emphasisColor: chip.activeColor
        }
    }

    StateLayer {
        id: press
        keyboardFocusable: chip.hasDetails && chip.detailShortcut.length === 0
        growOnHover: true
        effectScaleX: chipSurface.scale
        effectScaleY: chipSurface.scale
        theme: chip.theme
        motion: chip.motion
        selected: chip.active
        disabled: !chip.hasDetails && !chip.primaryAvailable
        manualPress: quickAction.visible && quickAction.visualPressed
        manualHover: quickAction.visible && quickAction.pointerHovered
        Accessible.role: Accessible.Button
        Accessible.name: chip.hasDetails ? chip.detailName + " · " + chip.title : chip.title
        Accessible.description: chip.supportingText
        Accessible.onPressAction: press.trigger()
        stateColor: chip.theme.textStrong
        hoverOpacity: 0.05
        pressOpacity: 0.11
        cornerRadius: chipSurface.cornerRadius
        onActivated: chip.hasDetails ? chip.detailsRequested() : chip.activated()
    }

    TileQuickAction {
        id: quickAction
        visible: chip.hasPrimary && chip.hasDetails
        control: chip.switchControl ? switchVisual : cycleVisual
        runtime: chip.runtime
        theme: chip.theme
        motion: chip.motion
        shortcut: chip.hasDetails ? chip.shortcut : ""
        actionName: chip.primaryName
        switchControl: chip.switchControl
        selected: chip.checked
        available: chip.primaryAvailable
        emphasisColor: chip.activeColor
        onActivated: chip.activated()
    }
}
