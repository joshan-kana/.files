pragma ComponentBehavior: Bound
import QtQuick
import "DesktopIcons.js" as DesktopIcons

Item {
    id: panel

    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion
    required property AppearancePreferences appearance

    signal keyboardRequested
    signal parameterAdjustmentRequested(int index)
    signal revealSelection(real top, real bottom)

    readonly property var helpBindings: resetMode ? [...resetList.helpBindings,
        {
            key: runtime.shellHint("ResetList.close"),
            action: "Return to VHS tuning"
        }
    ] : [
        {
            key: runtime.shellHint("VhsPanel.select"),
            action: "Select VHS parameter"
        },
        {
            key: runtime.shellHint("VhsPanel.adjust"),
            action: "Adjust selected parameter"
        },
        {
            key: runtime.shellHint("VhsPanel.toggle"),
            action: "Toggle VHS"
        },
        {
            key: runtime.shellHint("VhsPanel.defaults"),
            action: "Restore VHS defaults"
        },
        {
            key: runtime.shellHint("ResetList.open"),
            action: "Restore individual parameters"
        }
    ]

    property bool open: false
    property int selectedIndex: 0
    property bool resetMode: false
    readonly property bool animatesContentHeight: resetMode || bodyTransition.resetProgress > 0.001
    property string pendingResetKey: ""
    readonly property var resetFields: [
        {
            key: "vhsEnabled",
            title: "VHS effect",
            readback: appearance.vhsEnabled ? "On" : "Off",
            modified: appearance.screenEffectEnabledOverridden("vhs"),
            enabled: appearance.screenEffectEnabledOverridden("vhs")
        },
        ...parameters.map(parameter => ({
                    key: parameter.key,
                    title: parameter.title,
                    readback: valueText(parameter),
                    modified: appearance.hasOverride(parameter.key),
                    enabled: appearance.hasOverride(parameter.key)
                }))]
    onResetFieldsChanged: {
        if (resetMode && pendingResetKey.length > 0 && !resetFields.some(field => field.key === pendingResetKey && field.modified)) {
            pendingResetKey = "";
            resetMode = false;
        }
    }
    function restoreField(key: string): void {
        const field = resetFields.find(entry => entry.key === key);
        if (!field?.enabled)
            return;
        pendingResetKey = key;
        if (key === "vhsEnabled")
            appearance.resetScreenEffectEnabled("vhs");
        else
            appearance.resetVhsParameter(key);
    }
    visible: open
    implicitWidth: theme.controlsDetailWidth
    implicitHeight: content.implicitHeight

    readonly property var parameters: [
        {
            key: "vhsIntensity",
            title: "Intensity",
            description: "Overall signal degradation",
            minimum: runtime.constraints.appearance.vhsIntensity.min,
            maximum: runtime.constraints.appearance.vhsIntensity.max,
            step: 0.05,
            unit: "%"
        },
        {
            key: "vhsTracking",
            title: "Tracking",
            description: "Rolling tears and horizontal instability",
            minimum: runtime.constraints.appearance.vhsTracking.min,
            maximum: runtime.constraints.appearance.vhsTracking.max,
            step: 0.05,
            unit: "%"
        },
        {
            key: "vhsChroma",
            title: "Colour bleed",
            description: "Red and blue channel separation",
            minimum: runtime.constraints.appearance.vhsChroma.min,
            maximum: runtime.constraints.appearance.vhsChroma.max,
            step: 0.05,
            unit: "%"
        },
        {
            key: "vhsNoise",
            title: "Tape noise",
            description: "Moving grain and brightness flicker",
            minimum: runtime.constraints.appearance.vhsNoise.min,
            maximum: runtime.constraints.appearance.vhsNoise.max,
            step: 0.05,
            unit: "%"
        },
        {
            key: "vhsScanlines",
            title: "Scanlines",
            description: "Alternating horizontal line darkness",
            minimum: runtime.constraints.appearance.vhsScanlines.min,
            maximum: runtime.constraints.appearance.vhsScanlines.max,
            step: 0.05,
            unit: "%"
        },
        {
            key: "vhsDropouts",
            title: "Dropouts",
            description: "Irregular dark horizontal tape streaks",
            minimum: runtime.constraints.appearance.vhsDropouts.min,
            maximum: runtime.constraints.appearance.vhsDropouts.max,
            step: 0.05,
            unit: "%"
        },
        {
            key: "vhsSpeed",
            title: "Tape speed",
            description: "Rate of animated tracking and noise",
            minimum: runtime.constraints.appearance.vhsSpeed.min,
            maximum: runtime.constraints.appearance.vhsSpeed.max,
            step: 0.05,
            unit: "×"
        }
    ]

    function parameterValue(key: string): real {
        switch (key) {
        case "vhsIntensity":
            return appearance.vhsIntensity;
        case "vhsTracking":
            return appearance.vhsTracking;
        case "vhsChroma":
            return appearance.vhsChroma;
        case "vhsNoise":
            return appearance.vhsNoise;
        case "vhsDropouts":
            return appearance.vhsDropouts;
        case "vhsScanlines":
            return appearance.vhsScanlines;
        case "vhsSpeed":
            return appearance.vhsSpeed;
        }
        return 0;
    }

    function valueText(entry: var): string {
        const value = parameterValue(entry.key);
        return entry.unit === "×" ? value.toFixed(2) + "×" : Math.round(value * 100) + "%";
    }

    function setParameter(entry: var, next: real): void {
        if (entry.key === "vhsIntensity")
            appearance.setVhsIntensity(next);
        else
            appearance.setVhsParameter(entry.key, next);
    }

    function selectParameter(index: int): void {
        selectedIndex = Math.max(0, Math.min(parameters.length - 1, index));
        keyboardRequested();
        const card = parameterRepeater.itemAt(selectedIndex);
        if (card) {
            const top = card.mapToItem(panel, 0, 0).y;
            revealSelection(top, top + card.height);
        }
    }

    function adjustSelected(direction: int): void {
        const entry = parameters[selectedIndex];
        if (entry) {
            parameterAdjustmentRequested(selectedIndex);
            setParameter(entry, parameterValue(entry.key) + direction * entry.step);
        }
    }

    function handleKey(key: int, modifiers: int, autoRepeat: bool): bool {
        if (resetMode)
            return resetList.handleKey(key, modifiers, autoRepeat);
        if ((parameterRepeater.itemAt(selectedIndex) as ParameterCard)?.editing)
            return false;
        if (runtime.shellMatchesHint("ResetList.open", key, modifiers)) {
            if (!autoRepeat && resetList.canRestore)
                resetMode = true;
            return true;
        }
        const presetIndex = runtime.shellChoiceIndex(key, modifiers, vhsPresets.count);
        if (presetIndex >= 0) {
            if (!autoRepeat)
                (vhsPresets.itemAt(presetIndex) as ShellAction)?.trigger();
            return true;
        }
        if (runtime.shellMatchesHint("VhsPanel.defaults", key, modifiers)) {
            if (!autoRepeat)
                defaultsButton.trigger();
            return true;
        }
        if (key === runtime.shellKeyCode("controls", "Tab") || key === runtime.shellKeyCode("controls", "Backtab")) {
            const backward = key === runtime.shellKeyCode("controls", "Backtab") || runtime.shellModifier("controls", "Shift", modifiers);
            selectParameter((selectedIndex + parameters.length + (backward ? -1 : 1)) % parameters.length);
            return true;
        }
        if (runtime.shellNavigates("controls", "up", key, "all", modifiers)) {
            selectParameter(selectedIndex - 1);
            return true;
        }
        if (runtime.shellNavigates("controls", "down", key, "all", modifiers)) {
            selectParameter(selectedIndex + 1);
            return true;
        }
        if (runtime.shellNavigates("controls", "left", key, "all", modifiers)) {
            adjustSelected(-1);
            return true;
        }
        if (runtime.shellNavigates("controls", "right", key, "all", modifiers)) {
            adjustSelected(1);
            return true;
        }
        if (runtime.shellMatchesHint("VhsPanel.toggle", key, modifiers)) {
            if (!autoRepeat)
                toggleButton.trigger();
            return true;
        }
        return false;
    }

    function openView(): void {
        resetMode = false;
        pendingResetKey = "";
        selectedIndex = 0;
        open = true;
        keyboardRequested();
    }

    readonly property string nestedBackLabel: resetMode ? "Return to VHS tuning" : ""
    function cancelNested(): bool {
        if (!resetMode)
            return false;
        resetMode = false;
        return true;
    }

    function closeView(): void {
        resetMode = false;
        pendingResetKey = "";
        open = false;
    }

    Column {
        id: content
        width: parent.width
        spacing: panel.theme.spacing3

        DetailHero {
            width: parent.width
            runtime: panel.runtime
            theme: panel.theme
            motion: panel.motion
            glyph: DesktopIcons.glyphFor("vhs")
            glyphFont: "Symbols Nerd Font"
            glyphColor: panel.theme.roleColor("reactive")
            title: "VHS tape"
            detail: "Signal tuning · " + panel.appearance.vhsPreset
            actions: [
                ShellAction {
                    id: toggleButton
                    width: implicitWidth
                    height: implicitHeight
                    runtime: panel.runtime
                    theme: panel.theme
                    motion: panel.motion
                    compact: true
                    horizontalCompact: true
                    iconOnly: true
                    switchControl: true
                    icon: DesktopIcons.toggleGlyph(active)
                    active: panel.appearance.vhsEnabled
                    title: "VHS effect"
                    Accessible.name: active ? "Disable VHS effect" : "Enable VHS effect"
                    enabled: !panel.resetMode
                    shortcut: panel.resetMode ? "" : panel.runtime.shellHint("VhsPanel.toggle")
                    onActivated: panel.appearance.toggleVhs()
                },
                ShellUtilityAction {
                    id: restoreFieldsAction
                    width: implicitWidth
                    height: implicitHeight
                    runtime: panel.runtime
                    theme: panel.theme
                    motion: panel.motion
                    icon: DesktopIcons.actionGlyph(panel.resetMode ? "cancel" : "restoreList")
                    title: panel.resetMode ? "Back" : "Restore…"
                    Accessible.name: panel.resetMode ? "Return to settings" : "Restore individual settings"
                    shortcut: panel.runtime.shellHint(panel.resetMode ? "ResetList.close" : "ResetList.open")
                    enabled: panel.resetMode || resetList.canRestore
                    onActivated: panel.resetMode = !panel.resetMode
                },
                ShellUtilityAction {
                    id: defaultsButton
                    width: implicitWidth
                    height: implicitHeight
                    runtime: panel.runtime
                    theme: panel.theme
                    motion: panel.motion
                    icon: DesktopIcons.actionGlyph("reset")
                    title: "Restore defaults"
                    shortcut: panel.resetMode ? "" : panel.runtime.shellHint("VhsPanel.defaults")
                    enabled: !panel.resetMode && panel.appearance.settings.hasAnyOverrides(panel.parameters.map(parameter => parameter.key))
                    onActivated: panel.appearance.resetVhs()
                }
            ]
        }
        Item {
            id: bodyTransition
            width: parent.width
            property real resetProgress: panel.resetMode ? 1 : 0
            implicitHeight: height
            height: normalBody.implicitHeight * (1 - resetProgress) + resetList.implicitHeight * resetProgress
            clip: true
            Behavior on resetProgress {
                NumberAnimation {
                    duration: panel.motion.morph
                    easing.type: panel.motion.morphType
                    easing.bezierCurve: panel.motion.morphCurve
                }
            }
        }
        ResetList {
            id: resetList
            parent: bodyTransition
            width: parent.width
            opacity: Math.max(0, Math.min(1, (bodyTransition.resetProgress - 0.55) / 0.45))
            visible: panel.resetMode || opacity > 0.01
            enabled: panel.resetMode
            z: panel.resetMode ? 1 : 0
            height: implicitHeight
            runtime: panel.runtime
            theme: panel.theme
            motion: panel.motion
            active: panel.resetMode
            fields: panel.resetFields
            onRestoreRequested: key => panel.restoreField(key)
            onRevealSelection: (top, bottom) => panel.revealSelection(resetList.mapToItem(panel, 0, 0).y + top, resetList.mapToItem(panel, 0, 0).y + bottom)
            onCloseRequested: panel.resetMode = false
        }
        Column {
            id: normalBody
            parent: bodyTransition
            width: parent.width
            opacity: Math.max(0, 1 - bodyTransition.resetProgress / 0.45)
            visible: !panel.resetMode || opacity > 0.01
            enabled: !panel.resetMode
            z: panel.resetMode ? 0 : 1
            height: implicitHeight
            spacing: panel.theme.spacing3

            Row {
                width: parent.width
                height: implicitHeight
                spacing: Math.max(2, panel.theme.spacing1 / 2)
                Repeater {
                    id: vhsPresets
                    model: panel.appearance.vhsPresetNames
                    delegate: ShellChoice {
                        required property int index
                        required property string modelData
                        width: (panel.width - Math.max(2, panel.theme.spacing1 / 2) * (vhsPresets.count - 1)) / Math.max(1, vhsPresets.count)
                        height: Math.max(76, implicitHeight)
                        runtime: panel.runtime
                        theme: panel.theme
                        motion: panel.motion
                        title: modelData
                        icon: ({
                                Subtle: "󰨛",
                                Analog: "󰕧",
                                Degraded: "󰓎",
                                Default: DesktopIcons.actionGlyph("reset")
                            })[modelData] ?? ""
                        shortcut: panel.runtime.shellChoiceHint(index)
                        compact: true
                        choices: vhsPresets
                        choiceIndex: index
                        active: panel.appearance.vhsPreset === modelData
                        onActivated: panel.appearance.applyVhsPreset(modelData)
                    }
                }
            }

            Flow {
                id: parameterFlow
                width: parent.width
                readonly property int columns: width >= panel.theme.fontSize(750) ? 2 : 1
                spacing: panel.theme.spacing3
                Repeater {
                    id: parameterRepeater
                    model: panel.parameters
                    delegate: ParameterCard {
                        id: parameterRow
                        required property int index
                        required property var modelData
                        width: index === panel.parameters.length - 1 && panel.parameters.length % parameterFlow.columns === 1 ? parameterFlow.width : Math.floor((parameterFlow.width - (parameterFlow.columns - 1) * parameterFlow.spacing) / parameterFlow.columns)
                        height: implicitHeight
                        runtime: panel.runtime
                        theme: panel.theme
                        motion: panel.motion
                        title: modelData.title
                        description: modelData.description
                        readback: panel.valueText(modelData)
                        from: modelData.minimum
                        to: modelData.maximum
                        value: panel.parameterValue(modelData.key)
                        selectedParameter: panel.selectedIndex === index
                        adjustShortcut: panel.runtime.shellHint("VhsPanel.adjust")
                        onSelectedRequested: panel.selectParameter(index)
                        onValueRequested: next => panel.setParameter(modelData, next)
                        Connections {
                            target: panel
                            function onParameterAdjustmentRequested(index: int): void {
                                if (index === parameterRow.index)
                                    parameterRow.beginKeyboardAdjustment();
                            }
                        }
                    }
                }
            }

            KeyHintStrip {
                width: parent.width
                runtime: panel.runtime
                theme: panel.theme
                hints: [
                    {
                        shortcut: panel.runtime.shellHint("VhsPanel.select"),
                        label: "Select parameter"
                    }
                ]
            }
        }
    }
}
