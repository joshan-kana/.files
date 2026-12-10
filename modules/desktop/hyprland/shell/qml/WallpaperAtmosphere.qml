pragma ComponentBehavior: Bound
import QtQuick
import "AudioTiming.js" as AudioTiming
import "DesktopIcons.js" as DesktopIcons

// Wallpaper owns procedural backgrounds. Mode selection is separate from the
// enable switch: browsing never applies an effect that was switched off.
Column {
    id: panel
    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion
    required property AppearancePreferences appearance
    required property MusicReactiveState reactive
    signal revealSelection(real top, real bottom)

    property bool open: false
    property bool previewReady: false
    // First show the page, then create the shader preview on the next frame.
    // Cold shader initialization must not block the navigation morph.
    FrameAnimation {
        running: panel.open && !panel.previewReady && !panel.motion.navigationPreparing
        onTriggered: panel.previewReady = true
    }
    onOpenChanged: if (!open)
        resetMode = false
    property int selectedParameter: 0
    property int selectedAudioParameter: 0
    property bool audioDetailsOpen: false
    property bool resetMode: false
    readonly property bool animatesContentHeight: resetMode || bodyTransition.resetProgress > 0.001 || audioDetailsOpen || audioTransition.progress > 0.001
    property string pendingResetKey: ""
    onAudioDetailsOpenChanged: resetMode = false
    onModeChanged: resetMode = false
    readonly property var resetFields: {
        const fields = [];
        if (audioDetailsOpen) {
            fields.push({
                key: "atmosphereAudioEnabled",
                title: "Audio response",
                readback: appearance.atmosphereAudioEnabled ? "On" : "Off",
                modified: appearance.hasOverride("atmosphereAudioEnabled"),
                enabled: appearance.hasOverride("atmosphereAudioEnabled")
            });
            for (const parameter of audioParameters) {
                const modified = appearance.atmosphereReactiveParameterOverridden(parameter.key);
                fields.push({
                    key: "audio." + parameter.key,
                    title: parameter.title,
                    readback: parameter.timingRate ? "Restore declared timing" : "Restore declared response",
                    modified,
                    enabled: modified
                });
            }
            const modified = appearance.atmosphereReactiveParameterOverridden("emphasis");
            fields.push({
                key: "audio.emphasis",
                title: "Frequency emphasis",
                modified,
                enabled: modified
            });
        } else {
            for (const entry of [
                {
                    key: "atmosphereEnabled",
                    title: "Atmosphere effect",
                    readback: appearance.atmosphereEnabled ? "On" : "Off"
                },
                {
                    key: "atmosphereMode",
                    title: "Atmosphere style",
                    readback: mode
                },
                {
                    key: "atmosphereAudioEnabled",
                    title: "Audio response",
                    readback: appearance.atmosphereAudioEnabled ? "On" : "Off"
                },
                {
                    key: "atmosphereBackdrop",
                    title: "Wallpaper overlay",
                    readback: appearance.atmosphereBackdrop ? "On" : "Off"
                }
            ]) {
                const modified = appearance.hasOverride(entry.key);
                fields.push({
                    key: entry.key,
                    title: entry.title,
                    readback: entry.readback,
                    modified,
                    enabled: modified
                });
            }
            for (const parameter of ["opacity", "speed"]) {
                const modified = appearance.atmosphereParameterOverridden(mode, parameter);
                fields.push({
                    key: "style." + parameter,
                    title: parameter === "opacity" ? "Opacity" : "Speed",
                    readback: String(style[parameter]) + (parameter === "opacity" ? " · proportion" : "×"),
                    modified,
                    enabled: modified
                });
            }
        }
        return fields;
    }
    onResetFieldsChanged: {
        if (resetMode && pendingResetKey.length > 0 && !resetFields.some(field => field.key === pendingResetKey && field.modified)) {
            pendingResetKey = "";
            resetMode = false;
        }
    }
    function restoreField(key: string): void {
        if (!resetFields.some(field => field.key === key && field.enabled))
            return;
        pendingResetKey = key;
        if (key.startsWith("audio."))
            appearance.resetAtmosphereReactiveParameter(key.slice(6));
        else if (key.startsWith("style."))
            appearance.resetAtmosphereParameter(mode, key.slice(6));
        else
            appearance.clearOverride(key);
    }
    readonly property var helpBindings: resetMode ? [...resetList.helpBindings,
        {
            key: runtime.shellHint("ResetList.close"),
            action: "Return to atmosphere"
        }
    ] : [
        {
            key: runtime.shellHint("ResetList.open"),
            action: "Restore atmosphere parameter"
        }
    ]
    readonly property var audioParameters: [
        {
            key: "sensitivity",
            title: "Sensitivity",
            description: "Response to quiet audio",
            constraint: "musicReactiveSensitivity"
        },
        {
            key: "attack",
            title: "Attack time",
            description: "Time for beat pulses to rise",
            constraint: "musicReactiveAttack",
            timingRate: AudioTiming.beatAttackRate
        },
        {
            key: "release",
            title: "Release time",
            description: "Time for beat pulses to fade",
            constraint: "musicReactiveRelease",
            timingRate: AudioTiming.beatReleaseRate
        },
        {
            key: "smoothing",
            title: "Smoothing",
            description: "Smooth sustained response",
            constraint: "musicReactiveSmoothing"
        }
    ]
    readonly property var modes: runtime.constraints.appearance.atmosphereMode.values
    readonly property string mode: appearance.atmosphereMode
    readonly property var style: appearance.atmosphereStyle(mode)

    spacing: theme.spacing3

    function activateChoice(index: int): void {
        if (index < 0 || index >= modes.length)
            return;
        const choice = modeRepeater.itemAt(index) as ShellChoice;
        choice?.trigger();
    }
    function toggle(): void {
        masterAction.trigger();
    }
    function handleKey(key: int, modifiers: int, autoRepeat: bool): bool {
        if (resetMode)
            return resetList.handleKey(key, modifiers, autoRepeat);
        const selectedCard = (audioDetailsOpen ? audioRepeater.itemAt(selectedAudioParameter) : styleRepeater.itemAt(selectedParameter)) as ParameterCard;
        if (selectedCard?.editing)
            return false;
        if (runtime.shellMatchesHint("ResetList.open", key, modifiers)) {
            if (!autoRepeat && resetList.canRestore)
                resetMode = true;
            return true;
        }
        if (!audioDetailsOpen && runtime.shellMatchesHint("WallpaperAtmosphere.toggle", key, modifiers)) {
            if (!autoRepeat)
                toggle();
            return true;
        }
        if (runtime.shellMatchesHint("WallpaperAtmosphere.audioDetails", key, modifiers)) {
            if (!autoRepeat)
                audioDetailsOpen = !audioDetailsOpen;
            return true;
        }
        if (runtime.shellMatchesHint("WallpaperAtmosphere.audio", key, modifiers)) {
            if (!autoRepeat) {
                if (audioDetailsOpen)
                    masterAction.trigger();
                else
                    audioButton.trigger();
            }
            return true;
        }
        if (runtime.shellMatchesHint("WallpaperAtmosphere.backdrop", key, modifiers)) {
            if (!autoRepeat)
                backdropButton.trigger();
            return true;
        }
        if (runtime.shellMatchesHint("WallpaperAtmosphere.reset", key, modifiers)) {
            if (!autoRepeat)
                resetButton.trigger();
            return true;
        }
        const choiceIndex = runtime.shellChoiceIndex(key, modifiers, audioDetailsOpen ? 4 : modes.length);
        if (choiceIndex >= 0) {
            if (!autoRepeat) {
                if (audioDetailsOpen)
                    appearance.setAtmosphereReactiveParameter("emphasis", ["balanced", "bass", "mid", "treble"][choiceIndex]);
                else
                    activateChoice(choiceIndex);
            }
            return true;
        }
        if (runtime.shellNavigates("controls", "up", key, "all", modifiers) || runtime.shellNavigates("controls", "down", key, "all", modifiers)) {
            const direction = runtime.shellNavigates("controls", "up", key, "all", modifiers) ? -1 : 1;
            if (audioDetailsOpen)
                selectedAudioParameter = (selectedAudioParameter + direction + audioParameters.length) % audioParameters.length;
            else
                selectedParameter = (selectedParameter + direction + 2) % 2;
            return true;
        }
        if (runtime.shellNavigates("controls", "left", key, "all", modifiers) || runtime.shellNavigates("controls", "right", key, "all", modifiers)) {
            const direction = runtime.shellNavigates("controls", "left", key, "all", modifiers) ? -1 : 1;
            if (audioDetailsOpen) {
                const parameter = audioParameters[selectedAudioParameter];
                const limits = runtime.constraints.appearance[parameter.constraint];
                const next = appearance.atmosphereReactive[parameter.key] + direction * 0.05;
                appearance.setAtmosphereReactiveParameter(parameter.key, Math.max(limits.min, Math.min(limits.max, Math.round(next * 100) / 100)));
            } else {
                const parameter = selectedParameter === 0 ? "opacity" : "speed";
                const limits = runtime.constraints.appearance[selectedParameter === 0 ? "atmosphereOpacity" : "atmosphereSpeed"];
                const increment = selectedParameter === 0 ? 0.05 : 0.1;
                appearance.setAtmosphereParameter(mode, parameter, Math.max(limits.min, Math.min(limits.max, Math.round((style[parameter] + increment * direction) * 100) / 100)));
            }
            return true;
        }
        return false;
    }

    DetailHero {
        width: parent.width
        runtime: panel.runtime
        theme: panel.theme
        motion: panel.motion
        glyph: DesktopIcons.glyphFor("wallpaper")
        glyphFont: "Symbols Nerd Font"
        glyphColor: panel.theme.roleColor("wallpaper")
        title: panel.audioDetailsOpen ? "Audio response" : "Atmospheres"
        detail: panel.audioDetailsOpen ? "Wallpaper audio" : (panel.mode === "flow" ? "Flow field" : panel.mode.charAt(0).toUpperCase() + panel.mode.slice(1)) + " · " + (panel.style.backdrop ? "Theme background" : "Over wallpaper")
        actions: [
            ShellAction {
                id: masterAction
                width: implicitWidth
                height: implicitHeight
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                compact: true
                iconOnly: true
                switchControl: true
                active: panel.audioDetailsOpen ? panel.appearance.atmosphereAudioEnabled : panel.appearance.atmosphereEnabled
                title: panel.audioDetailsOpen ? "Audio sync" : "Atmospheres"
                Accessible.name: panel.audioDetailsOpen ? active ? "Disable audio sync" : "Enable audio sync" : active ? "Disable atmospheres" : "Enable atmospheres"
                enabled: !panel.resetMode
                shortcut: panel.resetMode ? "" : panel.runtime.shellHint(panel.audioDetailsOpen ? "WallpaperAtmosphere.audio" : "WallpaperAtmosphere.toggle")
                onActivated: {
                    if (panel.audioDetailsOpen)
                        panel.appearance.toggleAtmosphereAudio();
                    else
                        panel.appearance.toggleAtmosphere(panel.mode);
                }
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
                id: resetButton
                width: implicitWidth
                height: implicitHeight
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                icon: DesktopIcons.actionGlyph("reset")
                title: "Restore selected atmosphere defaults"
                shortcut: panel.resetMode ? "" : panel.runtime.shellHint("WallpaperAtmosphere.reset")
                enabled: !panel.resetMode && (panel.audioDetailsOpen ? panel.appearance.hasOverride("atmosphereReactive") : panel.appearance.hasOverride("atmosphereTuning") && Object.prototype.hasOwnProperty.call(panel.appearance.settings.overrides.atmosphereTuning || {}, panel.mode))
                onActivated: {
                    if (panel.audioDetailsOpen)
                        panel.appearance.clearOverride("atmosphereReactive");
                    else
                        panel.appearance.resetAtmosphere(panel.mode);
                }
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

        Item {
            id: audioTransition
            width: parent.width
            property real progress: panel.audioDetailsOpen ? 1 : 0
            Behavior on progress {
                NumberAnimation {
                    duration: panel.motion.morph
                    easing.type: panel.motion.morphType
                    easing.bezierCurve: panel.motion.morphCurve
                }
            }
            implicitHeight: height
            height: styleBody.implicitHeight * (1 - progress) + audioBody.implicitHeight * progress
            clip: true
            Column {
                id: styleBody
                width: parent.width
                spacing: panel.theme.spacing3
                height: implicitHeight
                opacity: Math.max(0, 1 - audioTransition.progress / 0.45)
                visible: opacity > 0.01
                enabled: !panel.audioDetailsOpen
                ShellText {
                    width: parent.width
                    runtime: panel.runtime
                    theme: panel.theme
                    text: "Styles"
                    textRole: ShellText.Section
                }

                BalancedTileFlow {
                    id: modeFlow
                    motion: panel.motion
                    width: parent.width
                    spacing: panel.theme.spacing2
                    textScale: panel.theme.textScale
                    itemCount: modeRepeater.count
                    Repeater {
                        id: modeRepeater
                        model: panel.modes
                        delegate: ShellChoice {
                            required property int index
                            required property string modelData
                            width: modeFlow.cellWidthAt(index)
                            height: Math.max(panel.theme.fontSize(60), implicitHeight)
                            runtime: panel.runtime
                            theme: panel.theme
                            motion: panel.motion
                            choices: modeRepeater
                            choiceIndex: index
                            joined: false
                            icon: DesktopIcons.effectGlyph(modelData)
                            title: modelData === "flow" ? "Flow field" : modelData.charAt(0).toUpperCase() + modelData.slice(1)
                            shortcut: panel.runtime.shellChoiceHint(index)
                            active: panel.mode === modelData
                            onActivated: panel.appearance.selectAtmosphere(modelData)
                        }
                    }
                }

                ShellText {
                    width: parent.width
                    runtime: panel.runtime
                    theme: panel.theme
                    text: "Preview"
                    textRole: ShellText.Section
                }

                ShellSurface {
                    width: parent.width
                    height: panel.theme.fontSize(174)
                    theme: panel.theme
                    motion: panel.motion
                    surfaceLayer: ShellSurface.Group
                    cornerRadius: panel.theme.radiusLarge
                    clipContentToShape: true
                    fillColor: panel.theme.background
                    Loader {
                        anchors.fill: parent
                        anchors.margins: panel.theme.spacing2
                        // Keep the compiled preview alive across subview changes.
                        asynchronous: true
                        active: panel.previewReady
                        sourceComponent: AtmosphereEffect {
                            runtime: panel.runtime
                            theme: panel.theme
                            motion: panel.motion
                            reactive: panel.reactive
                            mode: panel.mode
                            intensity: panel.style.opacity
                            speed: panel.style.speed
                            audioSync: panel.style.audio
                        }
                    }
                }

                Row {
                    width: parent.width
                    height: Math.max(audioLabel.implicitHeight, audioButton.implicitHeight, audioDetailsButton.implicitHeight)
                    spacing: panel.theme.spacing2

                    ShellText {
                        id: audioLabel
                        width: Math.max(1, parent.width - audioButton.width - audioDetailsButton.width - parent.spacing * 2)
                        anchors.verticalCenter: parent.verticalCenter
                        runtime: panel.runtime
                        theme: panel.theme
                        text: "Audio sync"
                        textRole: ShellText.Action
                    }
                    ShellAction {
                        id: audioButton
                        width: implicitWidth
                        height: implicitHeight
                        runtime: panel.runtime
                        theme: panel.theme
                        motion: panel.motion
                        compact: true
                        iconOnly: true
                        switchControl: true
                        title: "Audio sync"
                        Accessible.name: active ? "Disable audio sync" : "Enable audio sync"
                        active: panel.appearance.atmosphereAudioEnabled
                        shortcut: panel.runtime.shellHint("WallpaperAtmosphere.audio")
                        onActivated: panel.appearance.toggleAtmosphereAudio()
                    }
                    ShellUtilityAction {
                        id: audioDetailsButton
                        width: implicitWidth
                        height: implicitHeight
                        runtime: panel.runtime
                        theme: panel.theme
                        motion: panel.motion
                        icon: DesktopIcons.actionGlyph("settings")
                        title: panel.audioDetailsOpen ? "Back to atmospheres" : "Audio response settings"
                        shortcut: panel.runtime.shellHint("WallpaperAtmosphere.audioDetails")
                        onActivated: panel.audioDetailsOpen = !panel.audioDetailsOpen
                    }
                }

                Row {
                    width: parent.width
                    height: Math.max(backdropLabel.implicitHeight, backdropButton.implicitHeight)
                    spacing: panel.theme.spacing2

                    ShellText {
                        id: backdropLabel
                        width: Math.max(1, parent.width - backdropButton.width - parent.spacing)
                        anchors.verticalCenter: parent.verticalCenter
                        runtime: panel.runtime
                        theme: panel.theme
                        text: "Theme background"
                        textRole: ShellText.Action
                    }
                    ShellAction {
                        id: backdropButton
                        width: implicitWidth
                        height: implicitHeight
                        runtime: panel.runtime
                        theme: panel.theme
                        motion: panel.motion
                        compact: true
                        iconOnly: true
                        switchControl: true
                        title: "Wallpaper overlay"
                        Accessible.name: active ? "Use theme background" : "Use wallpaper overlay"
                        active: panel.appearance.atmosphereBackdrop
                        shortcut: panel.runtime.shellHint("WallpaperAtmosphere.backdrop")
                        onActivated: panel.appearance.toggleAtmosphereBackdrop()
                    }
                }

                Repeater {
                    id: styleRepeater
                    model: [
                        {
                            key: "opacity",
                            title: "Opacity",
                            bounds: panel.runtime.constraints.appearance.atmosphereOpacity,
                            step: 0.05
                        },
                        {
                            key: "speed",
                            title: "Speed",
                            bounds: panel.runtime.constraints.appearance.atmosphereSpeed,
                            step: 0.1
                        }
                    ]
                    delegate: ParameterCard {
                        required property int index
                        required property var modelData
                        width: panel.width
                        runtime: panel.runtime
                        theme: panel.theme
                        motion: panel.motion
                        title: modelData.title
                        description: modelData.key === "opacity" ? "Blend strength" : "Motion"
                        readback: modelData.key === "speed" ? panel.style.speed.toFixed(2) + "×" : Math.round(panel.style.opacity * 100) + "%"
                        from: modelData.bounds.min * (modelData.key === "speed" ? 1 : 100)
                        to: modelData.bounds.max * (modelData.key === "speed" ? 1 : 100)
                        value: panel.style[modelData.key] * (modelData.key === "speed" ? 1 : 100)
                        adjustShortcut: panel.runtime.shellHint("WallpaperAtmosphere.adjust")
                        selectedParameter: panel.selectedParameter === index
                        onSelectedRequested: panel.selectedParameter = index
                        onValueRequested: next => panel.appearance.setAtmosphereParameter(panel.mode, modelData.key, next / (modelData.key === "speed" ? 1 : 100))
                    }
                }
            }
            Column {
                id: audioBody
                width: parent.width
                spacing: panel.theme.spacing3
                height: implicitHeight
                opacity: Math.max(0, (audioTransition.progress - 0.55) / 0.45)
                visible: opacity > 0.01
                enabled: panel.audioDetailsOpen
                Repeater {
                    id: audioRepeater
                    model: panel.audioParameters
                    delegate: ParameterCard {
                        required property int index
                        required property var modelData
                        width: panel.width
                        runtime: panel.runtime
                        theme: panel.theme
                        motion: panel.motion
                        title: modelData.title
                        description: modelData.description
                        readback: modelData.timingRate ? Math.round(AudioTiming.milliseconds(modelData.timingRate, panel.appearance.atmosphereReactive[modelData.key])) + " ms" : modelData.key === "smoothing" ? Math.round(panel.appearance.atmosphereReactive.smoothing * 100) + "%" : panel.appearance.atmosphereReactive[modelData.key].toFixed(2) + "×"
                        from: modelData.timingRate ? AudioTiming.milliseconds(modelData.timingRate, panel.runtime.constraints.appearance[modelData.constraint].max) : panel.runtime.constraints.appearance[modelData.constraint].min * (modelData.key === "smoothing" ? 100 : 1)
                        to: modelData.timingRate ? AudioTiming.milliseconds(modelData.timingRate, panel.runtime.constraints.appearance[modelData.constraint].min) : panel.runtime.constraints.appearance[modelData.constraint].max * (modelData.key === "smoothing" ? 100 : 1)
                        value: modelData.timingRate ? AudioTiming.milliseconds(modelData.timingRate, panel.appearance.atmosphereReactive[modelData.key]) : panel.appearance.atmosphereReactive[modelData.key] * (modelData.key === "smoothing" ? 100 : 1)
                        adjustShortcut: panel.runtime.shellHint("WallpaperAtmosphere.adjust")
                        selectedParameter: panel.selectedAudioParameter === index
                        onSelectedRequested: panel.selectedAudioParameter = index
                        onValueRequested: next => panel.appearance.setAtmosphereReactiveParameter(modelData.key, modelData.timingRate ? AudioTiming.multiplier(modelData.timingRate, next) : next / (modelData.key === "smoothing" ? 100 : 1))
                    }
                }

                Flow {
                    width: parent.width
                    spacing: panel.theme.spacing2
                    Repeater {
                        model: ["balanced", "bass", "mid", "treble"]
                        delegate: ShellChoice {
                            required property int index
                            required property string modelData
                            width: (parent.width - panel.theme.spacing2 * 3) / 4
                            height: implicitHeight
                            runtime: panel.runtime
                            theme: panel.theme
                            motion: panel.motion
                            title: modelData.charAt(0).toUpperCase() + modelData.slice(1)
                            shortcut: panel.runtime.shellChoiceHint(index)
                            active: panel.appearance.atmosphereReactive.emphasis === modelData
                            onActivated: panel.appearance.setAtmosphereReactiveParameter("emphasis", modelData)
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
                    shortcut: panel.runtime.shellHint("WallpaperAtmosphere.select"),
                    label: "Select parameter"
                }
            ]
        }
    }
}
