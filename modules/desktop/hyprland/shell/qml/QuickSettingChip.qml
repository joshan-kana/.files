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
    readonly property bool primaryHintFits: shortcut.length > 0 && (detailShortcut.length === 0 || width >= theme.spacing2 * 4 + Math.max(theme.fontSize(42), primaryHint.implicitWidth) + detailHint.implicitWidth + theme.spacing3)
    readonly property bool detailHintFits: detailShortcut.length > 0 && (shortcut.length === 0 || width >= theme.spacing2 * 4 + Math.max(theme.fontSize(42), primaryHint.implicitWidth) + detailHint.implicitWidth + theme.spacing3)
    readonly property var overflowHints: [...(shortcut.length > 0 && !primaryHintFits ? [
                {
                    shortcut: shortcut,
                    label: primaryName,
                    available: primaryAvailable
                }
            ] : []), ...(detailShortcut.length > 0 && !detailHintFits ? [
                {
                    shortcut: detailShortcut,
                    label: detailName,
                    available: true
                }
            ] : [])]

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

    implicitWidth: Math.max(140 * theme.textScale, labelMetrics.advanceWidth + theme.spacing2 * 2, Math.max(theme.fontSize(42), primaryHint.implicitWidth) + detailHint.implicitWidth + theme.spacing4 * 2 + theme.iconLarge)
    implicitHeight: Math.max(72, tileContent.implicitHeight + (subtitle.length > 0 ? theme.spacing2 : theme.spacing3) + 3 + theme.spacing2)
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
    Accessible.role: Accessible.Grouping
    Accessible.name: title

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
            anchors {
                fill: parent
                leftMargin: chip.theme.spacing2
                rightMargin: chip.theme.spacing2
                topMargin: (chip.subtitle.length > 0 ? chip.theme.spacing2 : chip.theme.spacing3) + 3
                bottomMargin: chip.theme.spacing2
            }
            spacing: chip.subtitle.length > 0 ? chip.theme.spacing1 : chip.theme.spacing2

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
                }
            }

            ShellText {
                id: tileLabel
                width: parent.width
                runtime: chip.runtime
                theme: chip.theme
                text: chip.title
                color: chip.theme.textStrong
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                font.pixelSize: chip.theme.fontCompactAction
                font.weight: chip.active ? Font.DemiBold : Font.Medium
            }
            ShellText {
                visible: chip.subtitle.length > 0
                width: parent.width
                runtime: chip.runtime
                theme: chip.theme
                text: chip.subtitle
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
        Accessible.description: chip.subtitle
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
