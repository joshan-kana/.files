import QtQuick
import Quickshell

Item {
    id: root

    required property var runtime
    required property var theme
    required property var motion

    property string title: ""
    property string subtitle: ""
    property string icon: ""
    property string iconName: ""
    property real iconRotation: 0
    property string actionId: ""
    property string shortcut: actionId.length > 0 ? runtime.shellHint(actionId) : ""
    property bool active: false
    property bool highlighted: false
    property color activeColor: switchControl ? theme.toggleColor : theme.commandColor
    property bool prominentAction: false
    property color actionForeground: prominentAction ? theme.onColor(actionFill) : active ? theme.readableColor(activeColor, actionFill.a > 0 ? actionFill : theme.panelBase) : theme.textStrong
    // Text-labelled switches and ordinary actions need a distinct painted
    // control layer even inside another control surface. Only icon-only
    // switches and intentionally quiet actions omit their outer shape.
    property color actionFill: prominentAction ? theme.solidFill(activeColor) : quietAction || (switchControl && effectiveIconOnly) ? "transparent" : active ? theme.blend(theme.controlBase, activeColor, theme.dark ? 0.20 : 0.12) : theme.expressiveSurfaceStrong
    property color iconColor: prominentAction || active ? actionForeground : theme.readableColor(activeColor, actionFill.a > 0 ? actionFill : theme.panelBase)
    property bool compact: false
    property bool horizontalCompact: false
    property bool headerEntry: false
    property bool iconOnly: false
    // A switch without its own icon conveys a state, not what that state
    // controls. Keep the capability name (and supporting description) in
    // both display modes unless the owner explicitly supplies a nearby name
    // and requests a bare switch with iconOnly.
    property bool essentialLabel: switchControl && !iconOnly
    property string readback: ""
    readonly property bool effectiveIconOnly: title.length === 0 ? iconOnly : !essentialLabel && !theme.showActionNames && (icon.length > 0 || iconName.length > 0 || switchControl)
    readonly property real namedReveal: motion.labelMorphInProgress && title.length > 0 && !essentialLabel ? motion.labelNamedReveal : (effectiveIconOnly ? 0 : 1)
    property bool animateLayout: false
    property bool iconHint: shortcut.length > 0
    // Resolve fit after the layout pass: a keycap must not feed its own width
    // back into the same binding graph that decides whether to paint it.
    property bool hintFits: true
    function reconcileHintFit(): void {
        // Horizontal compact actions reserve the keycap in their own row and
        // wrap the label into the remaining width. Keep the keycap on the
        // action in every label mode instead of displacing it to the strip.
        const fits = shortcut.length === 0 || horizontalCompact || width + 0.5 >= implicitWidth;
        if (hintFits !== fits)
            hintFits = fits;
    }
    onWidthChanged: Qt.callLater(reconcileHintFit)
    onImplicitWidthChanged: Qt.callLater(reconcileHintFit)
    onShortcutChanged: Qt.callLater(reconcileHintFit)
    onHorizontalCompactChanged: Qt.callLater(reconcileHintFit)
    Component.onCompleted: Qt.callLater(reconcileHintFit)
    property bool switchControl: false
    property bool quietAction: false
    readonly property bool inlineSymbol: inlineIconHint || switchControl
    // Horizontal icon actions keep one painted glyph across label modes.
    // Crossfading two separately centered glyphs makes the icon appear to
    // jump sideways even when its containing action never moves.
    readonly property bool unifiedInlinePresentation: horizontalCompact && !inlineSymbol
    readonly property real unifiedInlineGroupWidth: inlineGlyphWidth + (inlineLabelReveal.fullWidth + theme.spacing2) * namedReveal
    property bool inlineIconHint: false
    property int horizontalPadding: headerEntry ? theme.spacing4 + theme.spacing2 : compact ? theme.spacing3 : theme.spacing4

    property bool foregroundBusy: false
    property color foregroundColor: theme.progressColor

    signal activated

    TextMetrics {
        id: readbackMetrics
        text: root.readback.length > 0 ? root.readback : "0"
        font.family: root.runtime.fontMono
        font.pixelSize: root.theme.fontSupporting
    }
    readonly property real inlineGlyphWidth: switchControl ? symbolWidth : iconName.length > 0 ? theme.fontSize(17) : icon.length > 0 ? inlineIcon.implicitWidth : 0
    readonly property real inlineHintWidth: shortcut.length > 0 ? measuredHint.implicitWidth : 0
    readonly property real namedLabelWidth: Math.ceil(Math.max(actionLabelMetrics.advanceWidth, actionLabelMetrics.boundingRect.width))
    readonly property real inlineHintReserve: inlineHintWidth > 0 ? inlineHintWidth + theme.spacing2 : 0
    readonly property real cornerHintWidth: iconHint && !horizontalCompact ? inlineHintWidth + theme.spacing2 * 2 : 0
    Item {
        width: 0
        height: 0
        opacity: 0
        enabled: false
        property bool ignoreHintOwnership: true
        KeyHint {
            id: measuredHint
            runtime: root.runtime
            theme: root.theme
            shortcut: root.shortcut
            compact: true
        }
    }
    readonly property real symbolWidth: switchControl ? Math.max(46, theme.fontSize(42)) : theme.iconRegular
    readonly property real symbolHeight: switchControl ? Math.max(26, theme.fontSize(24)) : inlineSymbol ? theme.iconRegular : theme.fontSize(17)
    // Measure the destination before painting it. Computing a preferred
    // height from word-wrapped painted text creates a layout-height feedback
    // loop when an enclosing action flow interpolates the button width.
    function layoutHeightForWidth(proposedWidth: real, namedMode: var): real {
        const minHeight = theme.minActionTarget;
        const iconOnlyForLayout = namedMode === undefined ? effectiveIconOnly : title.length === 0 ? iconOnly : !essentialLabel && !namedMode && (icon.length > 0 || iconName.length > 0 || switchControl);
        if (iconOnlyForLayout)
            return Math.max(minHeight, inlineSymbol ? Math.max(symbolHeight, measuredHint.implicitHeight) + theme.spacing2 : symbolHeight + (readback.length > 0 ? theme.fontSupporting + theme.spacing1 : 0) + theme.spacing1, 40);
        const labelLine = Math.ceil((compact ? theme.fontCompactAction : theme.fontAction) * 1.35);
        if (horizontalCompact) {
            const available = Math.max(1, proposedWidth - horizontalPadding * 2 - inlineHintReserve - inlineGlyphWidth - (inlineGlyphWidth > 0 ? theme.spacing2 : 0));
            const lines = Math.max(1, Math.ceil(namedLabelWidth / available));
            return Math.max(minHeight, 40, lines * labelLine + (readback.length > 0 ? theme.fontSupporting + theme.spacing1 : 0) + theme.spacing2 * 2, measuredHint.implicitHeight + theme.spacing2 * 2);
        }
        const available = Math.max(1, proposedWidth - horizontalPadding * 2);
        const lines = Math.max(1, Math.ceil(namedLabelWidth / available));
        const supportingLines = subtitle.length > 0 ? Math.max(1, Math.ceil(subtitleMetrics.advanceWidth / available)) : 0;
        const symbol = switchControl || icon.length > 0 ? symbolHeight + theme.spacing1 : 0;
        return Math.max(minHeight, compact ? 40 : 58, symbol + lines * labelLine + supportingLines * (theme.fontSupporting + theme.spacing1) + (readback.length > 0 ? theme.fontSupporting + theme.spacing1 : 0) + theme.spacing2 * 2);
    }
    readonly property real preferredLayoutHeight: layoutHeightForWidth(implicitWidth)
    implicitWidth: Math.max(cornerHintWidth + (iconHint && !horizontalCompact ? symbolWidth + theme.spacing2 : 0), effectiveIconOnly ? Math.max(theme.minActionTarget, readback.length > 0 ? readbackMetrics.advanceWidth + theme.spacing2 * 2 : 0, inlineSymbol ? symbolWidth + inlineHintWidth + (iconHint ? theme.spacing1 : 0) + theme.spacing2 * 2 : Math.max(symbolWidth, readbackMetrics.advanceWidth) + (horizontalCompact ? inlineHintReserve : 0) + theme.spacing2 * 2) : Math.max(96, horizontalPadding * 2 + (horizontalCompact ? Math.max(namedLabelWidth + inlineGlyphWidth + (inlineGlyphWidth > 0 ? theme.spacing2 : 0), readbackMetrics.advanceWidth) + inlineHintReserve : Math.max(namedLabelWidth, subtitleMetrics.advanceWidth))))
    implicitHeight: effectiveIconOnly ? Math.max(40, inlineSymbol ? Math.max(symbolHeight, measuredHint.implicitHeight) + theme.spacing2 : symbolHeight + (readback.length > 0 ? theme.fontSupporting + theme.spacing1 : 0) + theme.spacing1) : horizontalCompact ? Math.max(40, inlineCenter.implicitHeight + theme.spacing2 * 2, measuredHint.implicitHeight + theme.spacing2 * 2) : Math.max(compact ? 40 : 58, content.implicitHeight + theme.spacing2 * 2)

    TextMetrics {
        id: actionLabelMetrics
        text: root.title
        font: inlineLabel.font
    }
    TextMetrics {
        id: subtitleMetrics
        text: root.subtitle
        font.pixelSize: root.theme.fontSupporting
        font.family: root.runtime.fontSans
    }
    Accessible.role: switchControl ? Accessible.CheckBox : Accessible.Button
    Accessible.checkable: switchControl
    Accessible.checked: switchControl && active
    Accessible.name: title
    Accessible.description: readback.length > 0 ? (subtitle.length > 0 ? subtitle + " · " + readback : readback) : subtitle
    // Assistive-technology press must use the same activation signal as
    // pointer and keyboard controls. A role/name without a press handler is
    // discoverable but cannot actually invoke sender-owned actions.
    Accessible.onPressAction: {
        if (root.enabled)
            root.trigger();
    }
    opacity: enabled ? 1 : 0.42
    Behavior on opacity {
        Anim {
            motion: root.motion
            type: Anim.FastEffects
        }
    }
    // Keep the pointer/keyboard target fixed; deform the painted body only.
    // Choice controls supply their own resting shape, while retaining the
    // fixed hit region and the common press/hover implementation.
    property int labelAlignment: Text.AlignHCenter
    property real restingRadius: active || prominentAction ? theme.radiusLarge : compact ? theme.radiusSmall : theme.radiusMedium
    property bool connectedGroup: false
    property bool neighborPressed: false
    readonly property bool visualPressed: interaction.visualPressed
    property real animatedScaleX: !motion.enabled ? 1 : visualPressed ? motion.pressScaleNormal : neighborPressed ? motion.pressGroupCompress : connectedGroup ? motion.hoverRestScale : 1
    readonly property real bodyScaleX: Math.max(0, Math.min(1, animatedScaleX))
    property real animatedScaleY: motion.enabled && visualPressed ? motion.pressScaleNormal : 1
    readonly property real bodyScaleY: Math.max(0, Math.min(1, animatedScaleY))
    function trigger(): void {
        if (enabled)
            interaction.trigger();
    }
    Behavior on x {
        enabled: root.animateLayout
        Anim {
            motion: root.motion
            type: Anim.DefaultSpatial
        }
    }
    Behavior on y {
        enabled: root.animateLayout
        Anim {
            motion: root.motion
            type: Anim.DefaultSpatial
        }
    }
    Behavior on width {
        enabled: root.animateLayout
        Anim {
            motion: root.motion
            type: Anim.DefaultSpatial
        }
    }
    Behavior on height {
        enabled: root.animateLayout
        Anim {
            motion: root.motion
            type: Anim.DefaultSpatial
        }
    }
    Behavior on animatedScaleX {
        enabled: root.motion.enabled
        SpringAnimation {
            spring: root.motion.pressSpring
            damping: root.motion.pressDamping
            epsilon: root.motion.pressEpsilon
        }
    }
    Behavior on animatedScaleY {
        enabled: root.motion.enabled
        SpringAnimation {
            spring: root.motion.pressSpring
            damping: root.motion.pressDamping
            epsilon: root.motion.pressEpsilon
        }
    }

    Item {
        id: visualBody
        anchors.fill: parent
        transform: Scale {
            origin.x: root.width / 2
            origin.y: root.height / 2
            xScale: root.bodyScaleX
            yScale: root.bodyScaleY
        }
        ShellSurface {
            id: buttonSurface
            foregroundBusy: root.foregroundBusy
            foregroundColor: root.foregroundColor
            anchors.fill: parent
            theme: root.theme
            motion: root.motion
            surfaceLayer: ShellSurface.Control
            selected: root.active
            outlined: root.highlighted
            borderWidth: root.highlighted ? root.theme.borderFocus : 0
            borderColor: root.highlighted ? root.theme.contrastColor(root.theme.focusColor, root.actionFill.a > 0 ? root.actionFill : root.theme.panelBase, 3) : "transparent"
            fillColor: root.actionFill
            cornerRadius: root.motion.enabled && interaction.visualPressed ? Math.max(root.theme.radiusSmall, root.restingRadius * 0.8) : root.restingRadius
            Behavior on cornerRadius {
                Anim {
                    motion: root.motion
                    type: Anim.FastSpatial
                }
            }
        }

        Column {
            id: content
            visible: !root.horizontalCompact && (!root.effectiveIconOnly || opacity > 0)
            opacity: root.namedReveal
            Behavior on opacity {
                enabled: !root.motion.labelMorphInProgress
                Anim {
                    motion: root.motion
                    type: Anim.FastEffects
                }
            }
            width: Math.max(1, root.width - root.horizontalPadding * 2)
            anchors.centerIn: parent
            spacing: root.theme.spacing1

            ShellSwitch {
                visible: root.switchControl
                width: root.symbolWidth
                height: visible ? root.symbolHeight : 0
                anchors.horizontalCenter: parent.horizontalCenter
                runtime: root.runtime
                theme: root.theme
                motion: root.motion
                checked: root.active
                pressed: root.visualPressed
                accentColor: root.activeColor
            }

            Text {
                visible: !root.switchControl && root.icon.length > 0
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.icon
                rotation: root.iconRotation
                color: root.iconColor
                font.family: "Symbols Nerd Font"
                font.pixelSize: root.theme.fontSize(root.compact ? 15 : 19)
            }

            ShellText {
                id: stackedLabel
                visible: true
                width: Math.max(1, root.width - root.horizontalPadding * 2)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                runtime: root.runtime
                theme: root.theme
                text: root.title
                color: root.actionForeground
                font.pixelSize: root.compact ? theme.fontCompactAction : theme.fontAction
                font.weight: Font.DemiBold
            }

            ShellText {
                id: stackedSubtitle
                visible: root.subtitle.length > 0
                width: Math.max(1, root.width - root.horizontalPadding * 2)
                horizontalAlignment: Text.AlignHCenter
                runtime: root.runtime
                theme: root.theme
                text: root.subtitle
                color: root.prominentAction ? root.theme.onColor(root.actionFill) : root.active ? root.theme.readableColor(root.theme.textMuted, root.actionFill.a > 0 ? root.actionFill : root.theme.panelBase) : theme.textMuted
                font.pixelSize: theme.fontSupporting
                wrapMode: Text.WordWrap
            }

            ShellText {
                visible: root.readback.length > 0
                width: parent.width
                runtime: root.runtime
                theme: root.theme
                text: root.readback
                textRole: ShellText.Readback
                color: root.theme.textMuted
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
            }
        }

        // The 40-pixel header tiles use one line, leaving actual room for their
        // labels, symbols and keyboard hints instead of stacking three rows.
        // The glyph and complete name are one optically centered group.
        // The independently right-anchored keycap reserves matching space on
        // both sides, so changing a shortcut never shifts the action centre.
        Item {
            id: inlineContent
            visible: root.horizontalCompact && (root.unifiedInlinePresentation || !root.effectiveIconOnly || opacity > 0)
            opacity: root.unifiedInlinePresentation ? 1 : root.namedReveal
            Behavior on opacity {
                enabled: !root.motion.labelMorphInProgress
                Anim {
                    motion: root.motion
                    type: Anim.FastEffects
                }
            }
            anchors {
                verticalCenter: parent.verticalCenter
                left: parent.left
                right: parent.right
                leftMargin: root.horizontalPadding
                rightMargin: root.horizontalPadding
            }
            height: inlineCenter.implicitHeight

            Column {
                id: inlineCenter
                anchors.centerIn: parent
                anchors.horizontalCenterOffset: -root.inlineHintReserve / 2
                width: root.unifiedInlinePresentation ? Math.max(root.unifiedInlineGroupWidth, root.readback.length > 0 ? Math.min(readbackMetrics.advanceWidth + root.theme.spacing2, inlineContent.width - root.inlineHintReserve) : 0) : implicitWidth
                spacing: root.theme.spacing1

                Row {
                    id: inlineGroup
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: root.unifiedInlinePresentation ? root.unifiedInlineGroupWidth : implicitWidth
                    spacing: root.unifiedInlinePresentation ? root.theme.spacing2 * root.namedReveal : root.theme.spacing2

                    ShellSwitch {
                        visible: root.switchControl
                        width: visible ? root.symbolWidth : 0
                        height: root.symbolHeight
                        anchors.verticalCenter: parent.verticalCenter
                        runtime: root.runtime
                        theme: root.theme
                        motion: root.motion
                        checked: root.active
                        pressed: root.visualPressed
                        accentColor: root.activeColor
                    }

                    Image {
                        id: inlineThemeIcon
                        visible: !root.switchControl && root.iconName.length > 0
                        anchors.verticalCenter: parent.verticalCenter
                        width: visible ? root.theme.fontSize(17) : 0
                        height: width
                        source: visible ? Quickshell.iconPath(root.iconName) : ""
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                    }

                    Text {
                        id: inlineIcon
                        visible: !root.switchControl && root.iconName.length === 0 && root.icon.length > 0
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.icon
                        rotation: root.iconRotation
                        color: root.iconColor
                        font.family: "Symbols Nerd Font"
                        font.pixelSize: root.theme.fontSize(15)
                        scale: root.unifiedInlinePresentation ? 1 + (1 - root.namedReveal) * 2 / 15 : 1
                    }

                    // One persistent text group expands about its centre.
                    // Measuring the Text at its final width avoids a wrap
                    // feedback loop while the group's reveal width changes.
                    Item {
                        id: inlineLabelReveal
                        anchors.verticalCenter: parent.verticalCenter
                        readonly property real fullWidth: Math.max(1, Math.min(root.namedLabelWidth, inlineContent.width - root.inlineHintReserve - root.inlineGlyphWidth - (root.inlineGlyphWidth > 0 ? root.theme.spacing2 : 0)))
                        width: root.unifiedInlinePresentation ? fullWidth * root.namedReveal : fullWidth
                        height: inlineLabel.implicitHeight
                        clip: root.unifiedInlinePresentation

                        ShellText {
                            id: inlineLabel
                            // The label stays attached to the opening edge;
                            // only its reveal viewport expands. Centering the
                            // text in that changing viewport shifts glyphs
                            // independently of the shared label morph.
                            x: 0
                            width: inlineLabelReveal.fullWidth
                            opacity: root.unifiedInlinePresentation ? root.namedReveal : 1
                            horizontalAlignment: root.labelAlignment
                            text: root.title
                            wrapMode: Text.WordWrap
                            runtime: root.runtime
                            theme: root.theme
                            color: root.actionForeground
                            font.pixelSize: root.compact ? root.theme.fontCompactAction : root.theme.fontAction
                            font.weight: Font.DemiBold
                        }
                    }
                }

                ShellText {
                    visible: root.readback.length > 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.max(1, Math.min(readbackMetrics.advanceWidth + root.theme.spacing2, inlineContent.width - root.inlineHintReserve))
                    runtime: root.runtime
                    theme: root.theme
                    text: root.readback
                    textRole: ShellText.Readback
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    color: root.theme.textMuted
                    font.pixelSize: root.theme.fontSupporting
                }
            }
        }

        // Icon-only action identity and live readback share one measured group.
        Column {
            id: compactContent
            visible: !root.unifiedInlinePresentation && !root.inlineSymbol && (root.effectiveIconOnly || opacity > 0)
            opacity: 1 - root.namedReveal
            Behavior on opacity {
                enabled: !root.motion.labelMorphInProgress
                Anim {
                    motion: root.motion
                    type: Anim.FastEffects
                }
            }
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: root.horizontalCompact ? -root.inlineHintReserve / 2 : 0
            width: root.horizontalCompact ? Math.max(1, root.width - root.inlineHintReserve - root.horizontalPadding * 2) : root.width
            spacing: root.theme.spacing1
            Item {
                width: parent.width
                height: root.symbolHeight
                Text {
                    anchors.centerIn: parent
                    visible: root.iconName.length === 0
                    text: root.icon
                    rotation: root.iconRotation
                    color: root.iconColor
                    font.family: "Symbols Nerd Font"
                    font.pixelSize: root.theme.fontSize(17)
                }
                Image {
                    anchors.centerIn: parent
                    visible: root.iconName.length > 0
                    width: root.theme.iconRegular
                    height: width
                    source: visible ? Quickshell.iconPath(root.iconName) : ""
                    asynchronous: true
                    fillMode: Image.PreserveAspectFit
                }
            }
            ShellText {
                visible: root.readback.length > 0
                width: parent.width
                runtime: root.runtime
                theme: root.theme
                text: root.readback
                textRole: ShellText.Utility
                color: root.theme.textMuted
                horizontalAlignment: Text.AlignHCenter
                font.pixelSize: root.theme.fontSupporting
            }
        }

        Row {
            visible: root.inlineSymbol && (root.effectiveIconOnly || opacity > 0)
            opacity: 1 - root.namedReveal
            Behavior on opacity {
                enabled: !root.motion.labelMorphInProgress
                Anim {
                    motion: root.motion
                    type: Anim.FastEffects
                }
            }
            anchors.centerIn: parent
            spacing: root.theme.spacing1

            Item {
                width: root.symbolWidth
                height: root.symbolHeight
                anchors.verticalCenter: parent.verticalCenter
                ShellSwitch {
                    anchors.fill: parent
                    visible: root.switchControl
                    runtime: root.runtime
                    theme: root.theme
                    motion: root.motion
                    checked: root.active
                    pressed: root.visualPressed
                    accentColor: root.activeColor
                }
                Text {
                    visible: !root.switchControl
                    anchors.centerIn: parent
                    text: root.icon
                    rotation: root.iconRotation
                    color: root.iconColor
                    font.family: "Symbols Nerd Font"
                    font.pixelSize: root.theme.iconSmall
                }
            }

            KeyHint {
                visible: root.iconHint && root.shortcut.length > 0 && root.hintFits
                anchors.verticalCenter: parent.verticalCenter
                shortcut: root.shortcut
                actionId: root.actionId
                compact: true
                runtime: root.runtime
                theme: root.theme
                emphasized: root.active
                emphasisColor: root.activeColor
            }
        }

        // A shortcut belongs to its action, not the label-mode layout.
        // Keep the same keycap and anchor when action names are hidden.
        KeyHint {
            id: inlineHint
            visible: root.horizontalCompact && (!root.inlineSymbol || !root.effectiveIconOnly) && root.shortcut.length > 0 && root.hintFits
            anchors {
                verticalCenter: parent.verticalCenter
                right: parent.right
                rightMargin: root.horizontalPadding
            }
            shortcut: root.shortcut
            actionId: root.actionId
            compact: true
            runtime: root.runtime
            theme: root.theme
            emphasized: root.active
            emphasisColor: root.activeColor
        }

        KeyHint {
            visible: !root.horizontalCompact && (!root.inlineSymbol || !root.effectiveIconOnly) && root.shortcut.length > 0 && root.iconHint && root.hintFits
            anchors {
                top: parent.top
                right: parent.right
                margins: root.theme.spacing2
            }
            shortcut: root.shortcut
            actionId: root.actionId
            compact: true
            runtime: root.runtime
            theme: root.theme
            emphasized: root.active
            emphasisColor: root.activeColor
        }
    }

    StateLayer {
        id: interaction
        theme: root.theme
        motion: root.motion
        disabled: !root.enabled
        selected: root.active
        keyboardFocusable: !root.effectiveIconOnly || root.iconHint || root.title.length > 0
        Accessible.role: root.Accessible.role
        Accessible.checkable: root.Accessible.checkable
        Accessible.checked: root.Accessible.checked
        Accessible.name: root.Accessible.name.length > 0 ? root.Accessible.name : "Activate control"
        Accessible.onPressAction: root.trigger()
        stateColor: root.active ? root.activeColor : root.theme.textStrong
        effectScaleX: root.bodyScaleX
        effectScaleY: root.bodyScaleY
        cornerRadius: buttonSurface.cornerRadius
        onActivated: root.activated()
    }
}
