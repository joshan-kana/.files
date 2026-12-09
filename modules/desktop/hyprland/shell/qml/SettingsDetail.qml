pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Hyprland
import Quickshell.Io
import "LogindInhibitors.js" as LogindInhibitors
import "ClockFormatting.js" as ClockFormatting
import "AudioTiming.js" as AudioTiming
import "DesktopIcons.js" as DesktopIcons
import "ScreenEffects.js" as ScreenEffects

// One capability at a time. Parameters and quick actions share their existing
// authoritative service owners, including Nix-default/user-override semantics.
Item {
    id: panel

    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion
    required property AppearancePreferences appearance
    required property SceneState scenes
    required property NightLightState nightLight
    required property NotificationState notifications
    required property PowerProfileState powerProfile
    required property SystemState system
    required property SpectrumState spectrum
    required property LyricsState lyrics
    required property MusicReactiveState reactive
    required property bool musicReactiveEnabled
    required property bool barVisible
    required property bool frameVisible
    signal musicReactiveToggleRequested
    signal barToggleRequested
    signal frameToggleRequested
    signal nativeDisplayEditorRequested
    signal keyboardRequested
    signal parameterAdjustmentRequested(int index)
    signal revealSelection(real top, real bottom)

    property string kind: ""
    property bool open: false
    property int selectedIndex: 0
    property bool resetMode: false
    property string pendingResetKey: ""
    property double clockMs: Date.now()
    readonly property bool inspectingInhibitors: open && kind === "stay"
    property var inhibitorEntries: []
    property string inhibitorStatus: ""
    readonly property var waylandInhibitors: {
        return Hyprland.toplevels.values.filter(window => window?.lastIpcObject?.inhibitingIdle === true).map(window => ({
                    name: String(window.lastIpcObject.class || window.title || "Unknown application"),
                    title: String(window.title || ""),
                    workspace: String(window.workspace?.name || window.workspace?.id || "Unknown")
                }));
    }
    function refreshInhibitors(): void {
        if (!inspectingInhibitors || inhibitorQuery.running)
            return;
        inhibitorEntries = [];
        inhibitorStatus = "Reading system inhibitors…";
        Hyprland.refreshToplevels();
        inhibitorQuery.exec([runtime.busctl, "--system", "--json=short", "--timeout=5s", "call", "org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.login1.Manager", "ListInhibitors"]);
    }
    onInspectingInhibitorsChanged: {
        if (inspectingInhibitors)
            refreshInhibitors();
        else {
            inhibitorEntries = [];
            inhibitorStatus = "";
        }
    }
    Process {
        id: inhibitorQuery
        stdout: StdioCollector {
            id: inhibitorOutput
        }
        onExited: (code, status) => {
            if (!panel.inspectingInhibitors)
                return;
            const entries = code === 0 ? LogindInhibitors.parseInhibitors(inhibitorOutput.text) : null;
            panel.inhibitorEntries = entries || [];
            panel.inhibitorStatus = entries === null ? "System inhibitors unavailable" : entries.length === 0 ? "No system inhibitor locks" : entries.length + (entries.length === 1 ? " active system lock" : " active system locks");
        }
    }
    Timer {
        interval: 1000
        running: panel.open && panel.kind === "stay" && panel.system.idleInhibited && panel.system.idleInhibitDeadline > 0
        repeat: true
        triggeredOnStart: true
        onTriggered: panel.clockMs = Date.now()
    }
    readonly property string idleStatus: !system.idleInhibited ? "Idle allowed" : system.idleInhibitDeadline <= 0 ? "Inhibited until disabled" : Math.max(0, Math.ceil((system.idleInhibitDeadline - clockMs) / 60000)) + " min remaining"
    visible: open
    implicitWidth: kind === "displays" ? theme.controlsDetailWidth : kind === "input" ? theme.richDetailWidth : reactiveTuning || spectrumTuning || screenTuning || kind === "alerts" || kind === "nightLight" || kind === "lyrics" ? theme.richDetailWidth : theme.compactDetailWidth
    implicitHeight: content.implicitHeight

    readonly property var helpBindings: resetMode ? [...resetList.helpBindings,
        {
            key: runtime.shellHint("ResetList.close"),
            action: "Return to settings"
        }
    ] : [
        {
            key: runtime.shellHint("SettingsDetail.toggle"),
            action: screenTuning ? "Enable or disable " + titleText : "Enable / disable",
            visible: !!hasMaster
        },
        {
            key: runtime.shellHint("SettingsDetail.adjust"),
            action: screenTuning ? "Adjust screen effect parameter" : "Adjust selected parameter",
            visible: (parameters.length || 0) > 0
        },
        {
            key: runtime.shellHint("SettingsDetail.select"),
            action: "Select parameter",
            visible: (parameters.length || 0) > 1
        },
        {
            key: runtime.shellHint("SettingsDetail.reset"),
            action: "Restore defaults",
            visible: !!hasReset
        },
        {
            key: runtime.shellHint("ResetList.open"),
            action: "Restore individual settings",
            visible: resetFields.length > 0
        },
        ...(kind === "input" ? inputDetails.helpBindings : []), ...(kind === "textScale" ? labelHelp : []), ...(kind === "scenes" ? [
                {
                    key: runtime.shellHint("ScenePanel.select"),
                    action: "Select saved scene"
                },
                {
                    key: runtime.shellHint("ScenePanel.apply"),
                    action: "Activate scene"
                },
                {
                    key: runtime.shellHint("ScenePanel.save"),
                    action: "Save current switches"
                },
                {
                    key: runtime.shellHint("ScenePanel.stop"),
                    action: "Restore underlying preferences"
                },
                {
                    key: runtime.shellHint("ScenePanel.remove"),
                    action: "Remove selected inactive scene"
                }
            ] : []), ...(kind === "displays" ? [
                {
                    key: runtime.shellHint("DisplaySettings.mode"),
                    action: "Choose resolution"
                },
                {
                    key: runtime.shellHint("DisplaySettings.refreshRate"),
                    action: "Choose refresh rate"
                },
                {
                    key: runtime.shellHint("DisplaySettings.saveProfile"),
                    action: "Save current display layout"
                },
                {
                    key: runtime.shellHint("DisplaySettings.nextProfile"),
                    action: "Choose saved layout"
                },
                {
                    key: runtime.shellHint("DisplaySettings.previewProfile"),
                    action: "Preview selected layout"
                },
                {
                    key: runtime.shellHint("DisplaySettings.deleteProfile"),
                    action: "Remove selected layout"
                }
            ] : []), ...(kind === "stay" ? [
                {
                    key: runtime.shellHint("SettingsDetail.inhibitorsRefresh"),
                    action: "Refresh system inhibitor locks"
                }
            ] : []), ...(kind === "power" ? powerProfile.profiles.map((profile, index) => ({
                        key: runtime.shellChoiceHint(index),
                        action: powerProfile.label(profile)
                    })) : []), ...(kind === "spectrum" ? appearance.spectrumSurfaces.map((surface, index) => ({
                        key: runtime.shellChoiceHint(index),
                        action: "Preview " + surface.title.toLowerCase()
                    })).concat(spectrumModeActions.map(mode => ({
                        key: runtime.shellHint(mode.action),
                        action: "Set visualiser to " + mode.title
                    }))) : [])].filter(entry => entry.visible !== false)
    readonly property var resetFields: {
        if (kind === "input")
            return inputDetails.resetFields;
        const fields = [];
        const add = (key, title, modified, readback) => fields.push({
                key,
                title,
                modified,
                enabled: modified && !foregroundBusy && (kind !== "nightLight" || nightLight.supported),
                readback: readback || ""
            });
        if (hasMaster && kind !== "stay")
            add("master", titleText + " state", masterOverridden, masterState ? "On" : "Off");
        if (hasBlur)
            add("blurEnabled", "Compositor blur", appearance.hasOverride("blurEnabled"), appearance.blurEnabled ? "On" : "Off");
        if (kind === "nightLight") {
            // Saved schedule overrides remain addressable while their normal
            // controls are conditional on the active night-light mode.
            for (const entry of [
                {
                    key: "temperature",
                    title: "Colour temperature",
                    stateKey: "temperature",
                    unit: " K"
                },
                {
                    key: "nightStart",
                    title: "Schedule start",
                    stateKey: "startMinute",
                    unit: ""
                },
                {
                    key: "nightEnd",
                    title: "Schedule end",
                    stateKey: "endMinute",
                    unit: ""
                },
                {
                    key: "nightTransition",
                    title: "Transition duration",
                    stateKey: "transitionMinutes",
                    unit: " min"
                },
                {
                    key: "nightDays",
                    title: "Active days",
                    stateKey: "days",
                    unit: ""
                }
            ])
                add(entry.key, entry.title, nightLight.overrideFields.includes(entry.stateKey), entry.key === "nightStart" || entry.key === "nightEnd" ? ClockFormatting.minutesLabel(nightLight[entry.stateKey]) : entry.key === "nightDays" ? ({
                        127: "Every day",
                        62: "Weekdays",
                        65: "Weekends"
                    })[nightLight.days] || "Custom days" : String(nightLight[entry.stateKey]) + entry.unit);
        } else {
            for (const parameter of parameters)
                add(parameter.key, parameter.title, parameterOverridden(parameter.key), valueLabel(parameter));
        }
        if (kind === "textScale")
            add("showActionNames", "Action labels", appearance.hasOverride("showActionNames"), appearance.effective("showActionNames") ? "Named" : "Minimal");
        if (reactiveTuning)
            add("musicReactiveEmphasis", "Frequency emphasis", appearance.hasOverride("musicReactiveEmphasis"));
        if (kind === "lyrics") {
            add("lyricsOnlineEnabled", "Online lyrics", appearance.hasOverride("lyricsOnlineEnabled"), appearance.lyricsOnlineEnabled ? "On" : "Off");
            add("lyricsHighlightColor", "Lyric highlight colour", appearance.hasOverride("lyricsHighlightColor"), appearance.lyricsHighlightColor.mode);
            for (const entry of [
                {
                    key: "lyricsHighlightMode",
                    title: "Highlight timing"
                },
                {
                    key: "lyricsPosition",
                    title: "Lyric position"
                },
                {
                    key: "lyricsAlignment",
                    title: "Lyric alignment"
                },
                {
                    key: "lyricsShowTranslation",
                    title: "Translations"
                },
                {
                    key: "lyricsShowRomanization",
                    title: "Romanization"
                },
                {
                    key: "lyricsShowBackgroundVocals",
                    title: "Background vocals"
                },
                {
                    key: "lyricsDuetLayout",
                    title: "Duet layout"
                },
                {
                    key: "lyricsPreferredRecords",
                    title: "Preferred recording sources"
                }
            ])
                add(entry.key, entry.title, appearance.hasOverride(entry.key), entry.key === "lyricsPreferredRecords" ? "Saved source choices" : String(appearance[entry.key]));
        }
        if (spectrumTuning) {
            for (const surface of appearance.spectrumSurfaces)
                add("spectrum." + surface.key, surface.title + " visualiser", appearance.spectrumPresentationOverridden(surface.key), appearance.spectrumPresentation(surface.key));
        }
        if (kind === "alerts") {
            const quiet = notifications.quietOverrides || {};
            add("quietEnabled", "Quiet hours", Object.prototype.hasOwnProperty.call(quiet, "enabled"));
            add("quietDays", "Active quiet days", Object.prototype.hasOwnProperty.call(quiet, "days"));
            add("presentation", "Presentation mode", notifications.sceneDelivery === null && notifications.preferences.has("presentation"));
            add("history", "Notification history", notifications.preferences.has("historyEnabled"));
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
        const field = resetFields.find(entry => entry.key === key);
        if (!field?.enabled)
            return;
        pendingResetKey = key;
        if (kind === "input")
            inputDetails.resetField(key);
        else if (key === "master")
            resetMaster();
        else if (key === "blurEnabled") {
            appearance.clearOverride("blurEnabled");
            appearance.applyBlurSize();
            appearance.applyWindowTransparency();
            appearance.applyShellGlass();
        } else if (key === "showActionNames")
            appearance.resetActionNames();
        else if (key === "musicReactiveEmphasis")
            appearance.clearOverride("musicReactiveEmphasis");
        else if (key === "lyricsOnlineEnabled")
            appearance.clearOverride("lyricsOnlineEnabled");
        else if (key === "lyricsHighlightColor") {
            appearance.clearOverride("lyricsHighlightColor");
            lyricsDetails.closeColorEditor();
        } else if (key.startsWith("spectrum."))
            appearance.resetSpectrumPresentation(key.slice("spectrum.".length));
        else if (kind === "lyrics" && !parameters.some(parameter => parameter.key === key) && appearance.lyricsPreferenceKeys.includes(key))
            appearance.clearOverride(key);
        else if (key === "quietEnabled")
            notifications.resetQuietField("enabled");
        else if (key === "quietDays")
            notifications.resetQuietField("days");
        else if (key === "presentation")
            notifications.resetPresentation();
        else if (key === "history")
            notifications.resetHistory();
        else
            resetParameter(key);
    }
    readonly property bool hasMaster: screenTuning || ["windows", "glass", "nightLight", "alerts", "stay", "reactive", "bar", "frame", "motion", "lyrics"].includes(kind)
    readonly property bool hasBlur: ["windows", "glass"].includes(kind)
    readonly property bool reactiveTuning: kind === "reactive"
    readonly property bool spectrumTuning: kind === "spectrum"
    readonly property bool screenTuning: kind.startsWith("screen.")
    readonly property string screenKind: screenTuning ? kind.slice("screen.".length) : ""
    readonly property bool hasReset: hasBlur || spectrumTuning || reactiveTuning || screenTuning || ["alerts", "nightLight", "spacing", "textScale", "bar", "frame", "motion", "lyrics", "input"].includes(kind)
    readonly property bool canReset: {
        if (kind === "input")
            return inputDetails.hasOverrides && !inputDetails.busy;
        if (screenTuning)
            return appearance.screenEffectEnabledOverridden(screenKind) || Object.keys(runtime.appearanceDefaults.screenEffectTuning[screenKind] || {}).some(key => appearance.screenEffectParameterOverridden(screenKind, key));
        if (kind === "windows")
            return appearance.settings.hasAnyOverrides(["windowTransparencyEnabled", "windowOpacity", "blurEnabled", "blurSize"]);
        if (kind === "glass")
            return appearance.settings.hasAnyOverrides(["shellGlassEnabled", "glassOpacity", "blurEnabled", "blurSize"]);
        if (kind === "spacing" || kind === "textScale")
            return appearance.hasOverride(kind === "spacing" ? "interfaceSpacingPx" : "textScale");
        if (kind === "nightLight")
            return nightLight.overrideFields.length > 0 || nightLight.temporaryOverride.length > 0;
        if (kind === "alerts")
            return notifications.preferences.hasAnyOverrides(["silent", "presentation", "historyEnabled", "quiet"]) || notifications.temporarySilentUntil > 0 || notifications.quietPauseUntil > 0;
        if (kind === "reactive")
            return appearance.settings.hasAnyOverrides([...appearance.musicReactiveParameterKeys, "musicReactiveEnabled"]);
        if (spectrumTuning)
            return appearance.settings.hasAnyOverrides([...appearance.spectrumParameters.map(parameter => parameter.key), ...appearance.spectrumSurfaces.reduce((keys, surface) => [...keys, surface.key, surface.enabledKey], [])]);
        if (kind === "motion")
            return motion.preferences.hasOverrides;
        if (kind === "bar")
            return appearance.settings.hasAnyOverrides(["barVisible", "barIslandHeight"]);
        if (kind === "frame")
            return appearance.settings.hasAnyOverrides(["frameVisible", "frameThickness"]);
        if (kind === "lyrics")
            return appearance.lyricsOverridden;
        return false;
    }
    readonly property bool masterOverridden: {
        if (screenTuning)
            return appearance.screenEffectEnabledOverridden(screenKind);
        switch (kind) {
        case "windows":
            return appearance.hasOverride("windowTransparencyEnabled");
        case "glass":
            return appearance.hasOverride("shellGlassEnabled");
        case "lyrics":
            return appearance.hasOverride("wallpaperLyricsEnabled");
        case "reactive":
            return appearance.hasOverride("musicReactiveEnabled");
        case "bar":
            return appearance.hasOverride("barVisible");
        case "frame":
            return appearance.hasOverride("frameVisible");
        case "motion":
            return motion.enabledOverridden;
        case "nightLight":
            return nightLight.modeOverridden;
        case "alerts":
            return notifications.manualSilentOverridden;
        default:
            return false;
        }
    }
    readonly property string titleText: screenTuning ? (ScreenEffects.descriptor(screenKind)?.title || "Screen effect") : ({
            windows: "Window transparency",
            glass: "Frosted glass",
            nightLight: "Night Light",
            alerts: "Notification controls",
            stay: "Stay awake",
            power: "Power profiles",
            spectrum: "Spectrum",
            lyrics: "Lyrics",
            reactive: "Music-reactive shell",
            bar: "Desktop bar",
            frame: "Desktop frame",
            motion: "Animations",
            spacing: "Interface spacing",
            textScale: "Text size",
            displays: "Displays",
            input: "Input devices",
            scenes: "Desktop scenes"
        })[kind] || "Settings"
    readonly property string subtitleText: screenTuning ? (ScreenEffects.descriptor(screenKind)?.description || "") : ({
            windows: "Window opacity and compositor blur",
            glass: "Shell translucency and backdrop blur",
            nightLight: "Colour temperature and warm-light schedule",
            alerts: "Delivery, quiet hours and notification history",
            stay: "Idle inhibition and timeout",
            power: "Choose a system power profile",
            spectrum: "",
            lyrics: "Synced lyrics over your wallpaper",
            reactive: "Audio-driven tint and response",
            bar: "Desktop islands and bar layout",
            frame: "Connected desktop contour and thickness",
            motion: "Transition timing and reduced motion",
            spacing: "Space between controls, independently of text and target size",
            textScale: "Readable text scale, independently of spacing and pointer target size",
            displays: "Output layout, resolution and refresh rate",
            input: "Native pointer, keyboard, cursor magnification and gestures",
            scenes: "Save and switch desktop appearance presets"
        })[kind] || "Settings"
    readonly property bool masterState: {
        if (screenTuning)
            return appearance.screenEffectEnabled(screenKind);
        switch (kind) {
        case "windows":
            return appearance.windowTransparencyEnabled;
        case "glass":
            return appearance.shellGlassEnabled;
        case "nightLight":
            return nightLight.mode !== "off";
        case "alerts":
            return !notifications.silent;
        case "stay":
            return system.idleInhibited;
        case "lyrics":
            return appearance.wallpaperLyricsEnabled;
        case "reactive":
            return musicReactiveEnabled;
        case "bar":
            return barVisible;
        case "frame":
            return frameVisible;
        case "motion":
            return motion.enabled;
        default:
            return false;
        }
    }
    readonly property string capabilityIcon: screenTuning ? ScreenEffects.descriptor(screenKind)?.glyph || "" : DesktopIcons.capabilityGlyph(kind, {
        active: masterState,
        batteryAvailable: system.batteryAvailable,
        batteryLevelIcon: system.batteryLevelIcon
    })
    readonly property string foregroundRole: screenTuning ? "reactive" : theme.capabilityRole(kind)
    readonly property bool displayOperationBusy: displayDetails.foregroundBusy
    readonly property bool inputOperationBusy: inputDetails.foregroundBusy
    readonly property bool foregroundBusy: kind === "displays" ? displayOperationBusy : kind === "input" ? inputOperationBusy : kind === "nightLight" ? nightLight.foregroundBusy : kind === "lyrics" && lyrics.busy
    readonly property bool masterAvailable: kind !== "nightLight" || nightLight.supported && !nightLight.busy
    readonly property var lyricsTimingParameters: kind === "lyrics" ? [
        {
            key: "lyricsTrackOffsets",
            title: "Recording timing",
            description: "Correction for the current recording",
            minimum: runtime.constraints.appearance.lyricsTimingOffsetMs.min,
            maximum: runtime.constraints.appearance.lyricsTimingOffsetMs.max,
            step: 100,
            suffix: " ms"
        },
        {
            key: "lyricsTimingOffsetMs",
            title: "Global timing",
            description: "Correction for all recordings",
            minimum: runtime.constraints.appearance.lyricsTimingOffsetMs.min,
            maximum: runtime.constraints.appearance.lyricsTimingOffsetMs.max,
            step: 100,
            suffix: " ms"
        }
    ] : []
    readonly property var parameters: {
        if (kind === "textScale")
            return [
                {
                    key: "textScale",
                    title: "Text size",
                    description: "Shared font scale; content reflows without shrinking hit targets",
                    minimum: runtime.constraints.appearance.textScale.min,
                    maximum: runtime.constraints.appearance.textScale.max,
                    step: runtime.constraints.appearance.textScale.step,
                    suffix: "×"
                }
            ];
        if (kind === "spacing")
            return [
                {
                    key: "interfaceSpacingPx",
                    title: "Base gap",
                    description: "Shared spacing unit in logical pixels",
                    minimum: runtime.constraints.appearance.interfaceSpacingPx.min,
                    maximum: runtime.constraints.appearance.interfaceSpacingPx.max,
                    step: runtime.constraints.appearance.interfaceSpacingPx.step,
                    suffix: " px"
                }
            ];
        if (kind === "bar")
            return [
                {
                    key: "barIslandHeight",
                    title: "Island height",
                    description: "",
                    minimum: runtime.constraints.appearance.barIslandHeight.min,
                    maximum: runtime.constraints.appearance.barIslandHeight.max,
                    step: 2,
                    suffix: " px"
                }
            ];
        if (kind === "frame")
            return [
                {
                    key: "frameThickness",
                    title: "Frame thickness",
                    description: "",
                    minimum: runtime.constraints.appearance.frameThickness.min,
                    maximum: runtime.constraints.appearance.frameThickness.max,
                    step: 2,
                    suffix: " px"
                }
            ];
        if (kind === "motion")
            return [
                {
                    key: "motionDuration",
                    title: "Morph duration",
                    description: "Geometry morph in milliseconds; other transitions scale with it",
                    minimum: 240 * runtime.constraints.motion.durationMultiplier.min,
                    maximum: 240 * runtime.constraints.motion.durationMultiplier.max,
                    step: 12,
                    suffix: " ms"
                }
            ];
        if (kind === "windows")
            return [
                {
                    key: "windowOpacity",
                    title: "Window opacity",
                    description: "Opacity of active and inactive windows",
                    minimum: runtime.constraints.appearance.windowOpacity.min * 100,
                    maximum: runtime.constraints.appearance.windowOpacity.max * 100,
                    step: 5,
                    scale: 100,
                    suffix: "%"
                },
                {
                    key: "blurSize",
                    title: "Backdrop blur",
                    description: "",
                    minimum: runtime.constraints.appearance.blurSize.min,
                    maximum: runtime.constraints.appearance.blurSize.max,
                    step: 1,
                    suffix: " px"
                }
            ];
        if (kind === "glass")
            return [
                {
                    key: "glassOpacity",
                    title: "Shell opacity",
                    description: "Translucency of shell surfaces",
                    minimum: runtime.constraints.appearance.glassOpacity.min * 100,
                    maximum: runtime.constraints.appearance.glassOpacity.max * 100,
                    step: 5,
                    scale: 100,
                    suffix: "%"
                },
                {
                    key: "blurSize",
                    title: "Backdrop blur",
                    description: "",
                    minimum: runtime.constraints.appearance.blurSize.min,
                    maximum: runtime.constraints.appearance.blurSize.max,
                    step: 1,
                    suffix: " px"
                }
            ];
        if (reactiveTuning)
            return appearance.reactiveParameters;
        if (screenTuning)
            return ScreenEffects.parameters(screenKind, runtime.constraints.appearance.screenEffectTuning);
        if (spectrumTuning)
            return appearance.spectrumParameters;
        if (kind === "lyrics")
            return [...appearance.lyricsParameters, ...lyricsTimingParameters];
        if (kind === "alerts")
            return [
                {
                    key: "quietStart",
                    title: "Quiet hours start",
                    description: "Local time",
                    minimum: runtime.constraints.notificationQuietHours.startMinute.min,
                    maximum: runtime.constraints.notificationQuietHours.startMinute.max,
                    step: runtime.constraints.notificationQuietHours.startMinute.step,
                    suffix: "time"
                },
                {
                    key: "quietEnd",
                    title: "Quiet hours end",
                    description: "Local time",
                    minimum: runtime.constraints.notificationQuietHours.endMinute.min,
                    maximum: runtime.constraints.notificationQuietHours.endMinute.max,
                    step: runtime.constraints.notificationQuietHours.endMinute.step,
                    suffix: "time"
                }
            ];
        if (kind === "nightLight") {
            const items = [
                {
                    key: "temperature",
                    title: "Colour temperature",
                    description: "Warmer at lower Kelvin values",
                    minimum: runtime.constraints.nightLight.temperature.min,
                    maximum: runtime.constraints.nightLight.temperature.max,
                    step: runtime.constraints.nightLight.temperature.step,
                    suffix: " K"
                }
            ];
            if (nightLight.mode === "custom")
                items.push({
                    key: "nightStart",
                    title: "Schedule start",
                    description: "Local time",
                    minimum: runtime.constraints.nightLight.startMinute.min,
                    maximum: runtime.constraints.nightLight.startMinute.max,
                    step: runtime.constraints.nightLight.startMinute.step,
                    suffix: "time"
                }, {
                    key: "nightEnd",
                    title: "Schedule end",
                    description: "Local time",
                    minimum: runtime.constraints.nightLight.endMinute.min,
                    maximum: runtime.constraints.nightLight.endMinute.max,
                    step: runtime.constraints.nightLight.endMinute.step,
                    suffix: "time"
                });
            if (nightLight.mode === "custom" || nightLight.mode === "solar")
                items.push({
                    key: "nightTransition",
                    title: "Transition duration",
                    description: "Gradual colour change",
                    minimum: runtime.constraints.nightLight.transitionMinutes.min,
                    maximum: runtime.constraints.nightLight.transitionMinutes.max,
                    step: 5,
                    suffix: " min"
                });
            return items;
        }
        return [];
    }

    function displayScale(key: string): real {
        return parameters.find(entry => entry.key === key)?.scale ?? 1;
    }

    function timingRate(key: string): real {
        switch (key) {
        case "spectrumAttack":
            return AudioTiming.spectrumHighAttackRate;
        case "spectrumRelease":
            return AudioTiming.spectrumHighReleaseRate;
        case "musicReactiveAttack":
            return AudioTiming.beatAttackRate;
        case "musicReactiveRelease":
            return AudioTiming.beatReleaseRate;
        default:
            return 0;
        }
    }

    function currentValue(key: string): real {
        if (kind === "lyrics" && key === "lyricsTrackOffsets")
            return lyrics.trackOffsetMs;
        if (kind === "lyrics" && (key === "lyricsTimingOffsetMs" || appearance.lyricsParameters.some(entry => entry.key === key)))
            return Number((appearance[key] * displayScale(key)).toFixed(2));
        if (key === "textScale")
            return appearance.textScale;
        if (key === "interfaceSpacingPx")
            return appearance.interfaceSpacingPx;
        if (key === "barIslandHeight" || key === "frameThickness")
            return appearance[key];
        if (key === "motionDuration")
            return Math.round(motion.durationMultiplier * 240);
        if (key.startsWith("screen."))
            return Number((appearance.screenEffectValues(screenKind)[key.split(".")[2]] * displayScale(key)).toFixed(2));
        if (key.startsWith("musicReactive") || key.startsWith("spectrum"))
            return timingRate(key) > 0 ? Number(AudioTiming.milliseconds(timingRate(key), appearance[key]).toFixed(1)) : Number((appearance[key] * displayScale(key)).toFixed(2));
        if (key === "windowOpacity")
            return Math.round(appearance.windowOpacity * displayScale(key));
        if (key === "glassOpacity")
            return Math.round(appearance.glassOpacity * displayScale(key));
        if (key === "blurSize")
            return appearance.blurSize;
        if (key === "quietStart")
            return notifications.quietStart;
        if (key === "quietEnd")
            return notifications.quietEnd;
        if (key === "nightStart")
            return nightLight.startMinute;
        if (key === "nightEnd")
            return nightLight.endMinute;
        if (key === "nightTransition")
            return nightLight.transitionMinutes;
        if (key === "temperature")
            return nightLight.temperature;
        return 0;
    }

    function setValue(key: string, value: real): void {
        if (kind === "lyrics" && key === "lyricsTrackOffsets" && lyrics.media.available)
            appearance.setLyricsTrackOffset(lyrics.recordingKey, Math.round(value));
        else if (kind === "lyrics" && (appearance.lyricsParameters.some(entry => entry.key === key) || key === "lyricsTimingOffsetMs"))
            appearance.setLyricsParameter(key, value / displayScale(key));
        else if (key === "textScale")
            appearance.setTextScale(value);
        else if (key === "interfaceSpacingPx")
            appearance.setInterfaceSpacingPx(value);
        else if (key === "barIslandHeight" || key === "frameThickness")
            appearance.setGeometryPreference(key, value);
        else if (key === "motionDuration")
            motion.setDurationMultiplier(value / 240);
        else if (key.startsWith("screen."))
            appearance.setScreenEffectValue(screenKind, key.split(".")[2], value / displayScale(key));
        else if (key.startsWith("musicReactive") || key.startsWith("spectrum"))
            appearance.setVisualParameter(key, timingRate(key) > 0 ? AudioTiming.multiplier(timingRate(key), value) : value / displayScale(key));
        else if (key === "windowOpacity")
            appearance.setWindowOpacity(value / displayScale(key));
        else if (key === "glassOpacity")
            appearance.setGlassOpacity(value / displayScale(key));
        else if (key === "blurSize")
            appearance.setBlurSize(value);
        else if (key === "quietStart" || key === "quietEnd")
            notifications.setQuietPreference(key === "quietStart" ? "startMinute" : "endMinute", Math.round(runtime.bounded("notificationQuietHours", key === "quietStart" ? "startMinute" : "endMinute", value)));
        else if (key === "nightStart" || key === "nightEnd" || key === "nightTransition")
            nightLight.setScheduleField(key === "nightStart" ? "start" : key === "nightEnd" ? "end" : "transition", value);
        else if (key === "temperature" && nightLight.supported)
            nightLight.setTemperature(value);
    }

    function snappedParameter(entry: var, value: real): real {
        if (value <= entry.minimum)
            return entry.minimum;
        if (value >= entry.maximum)
            return entry.maximum;
        return Math.max(entry.minimum, Math.min(entry.maximum, Math.round(value / entry.step) * entry.step));
    }

    function steppedParameter(entry: var, value: real, direction: int): real {
        const index = value / entry.step;
        const next = direction < 0 ? Math.ceil(index - 0.000001) - 1 : Math.floor(index + 0.000001) + 1;
        return Math.max(entry.minimum, Math.min(entry.maximum, next * entry.step));
    }

    function valueLabel(entry: var): string {
        const value = currentValue(entry.key);
        if (kind === "lyrics" && entry.suffix === " ms")
            return (value > 0 ? "+" : "") + Math.round(value) + " ms";
        if (entry.suffix === "time")
            return ClockFormatting.minutesLabel(value);
        return Number(value.toFixed(entry.key === "interfaceSpacingPx" || entry.suffix === "×" ? 2 : 1)) + entry.suffix;
    }

    function toggleMaster(): void {
        if (screenTuning) {
            appearance.setScreenEffect(screenKind);
            return;
        }
        switch (kind) {
        case "windows":
            appearance.toggleWindowTransparency();
            break;
        case "glass":
            appearance.toggleShellGlass();
            break;
        case "nightLight":
            if (nightLight.supported && !nightLight.busy)
                nightLight.toggle();
            break;
        case "alerts":
            notifications.toggleSilent();
            break;
        case "stay":
            system.toggleIdleInhibited();
            break;
        case "lyrics":
            appearance.toggleWallpaperLyrics();
            break;
        case "reactive":
            musicReactiveToggleRequested();
            break;
        case "bar":
            barToggleRequested();
            break;
        case "frame":
            frameToggleRequested();
            break;
        case "motion":
            motion.toggle();
            break;
        }
    }

    function parameterOverridden(key: string): bool {
        if (kind === "lyrics" && key === "lyricsTrackOffsets")
            return lyrics.hasTimingOverride;
        if (kind === "nightLight") {
            const field = ({
                    temperature: "temperature",
                    nightStart: "startMinute",
                    nightEnd: "endMinute",
                    nightTransition: "transitionMinutes",
                    nightDays: "days"
                })[key];
            return field !== undefined && nightLight.overrideFields.includes(field);
        }
        if (kind === "alerts")
            return Object.prototype.hasOwnProperty.call(notifications.quietOverrides || {}, key === "quietStart" ? "startMinute" : "endMinute");
        if (screenTuning)
            return appearance.screenEffectParameterOverridden(screenKind, key.split(".")[2]);
        if (key === "motionDuration")
            return motion.durationOverridden;
        return appearance.hasOverride(key);
    }

    function resetMaster(): void {
        if (!masterOverridden)
            return;
        if (screenTuning)
            appearance.resetScreenEffectEnabled(screenKind);
        else if (kind === "motion")
            motion.resetEnabled();
        else if (kind === "nightLight")
            nightLight.resetMode();
        else if (kind === "alerts")
            notifications.resetManualSilent();
        else {
            const key = ({
                    windows: "windowTransparencyEnabled",
                    glass: "shellGlassEnabled",
                    reactive: "musicReactiveEnabled",
                    lyrics: "wallpaperLyricsEnabled",
                    bar: "barVisible",
                    frame: "frameVisible"
                })[kind];
            if (key) {
                appearance.clearOverride(key);
                if (kind === "windows")
                    appearance.applyWindowTransparency();
                else if (kind === "glass")
                    appearance.applyShellGlass();
            }
        }
    }

    function resetParameter(key: string): void {
        if (!parameterOverridden(key))
            return;
        if (kind === "nightLight") {
            nightLight.change("reset-field", ({
                    temperature: "temperature",
                    nightStart: "startMinute",
                    nightEnd: "endMinute",
                    nightTransition: "transitionMinutes",
                    nightDays: "days"
                })[key]);
        } else if (kind === "alerts") {
            notifications.resetQuietField(key === "quietStart" ? "startMinute" : "endMinute");
        } else if (screenTuning) {
            appearance.resetScreenEffectParameter(screenKind, key.split(".")[2]);
        } else if (key === "motionDuration") {
            motion.resetDurationMultiplier();
        } else if (kind === "lyrics" && key === "lyricsTrackOffsets") {
            lyrics.resetTimingOffset();
        } else {
            appearance.clearOverride(key);
            if (key === "windowOpacity")
                appearance.applyWindowTransparency();
            else if (key === "glassOpacity")
                appearance.applyShellGlass();
            else if (key === "blurSize")
                appearance.applyBlurSize();
        }
    }

    function resetAppearance(): void {
        if (!canReset)
            return;
        if (kind === "input") {
            inputDetails.resetDefaults();
            return;
        }
        if (screenTuning) {
            appearance.resetScreenEffect(screenKind);
            appearance.resetScreenEffectEnabled(screenKind);
            return;
        }
        if (kind === "lyrics") {
            appearance.resetLyricsPreferences();
            return;
        }
        if (kind === "bar" || kind === "frame") {
            appearance.clearOverride(kind === "bar" ? "barIslandHeight" : "frameThickness");
            appearance.clearOverride(kind === "bar" ? "barVisible" : "frameVisible");
            return;
        }
        if (kind === "motion") {
            motion.resetToDeclared();
            return;
        }
        if (kind === "spacing" || kind === "textScale") {
            appearance.clearOverride(kind === "spacing" ? "interfaceSpacingPx" : "textScale");
            return;
        }
        if (kind === "nightLight") {
            nightLight.resetToDeclared();
            return;
        }
        if (kind === "alerts") {
            notifications.resetDeliveryPreferences();
            return;
        }
        if (reactiveTuning) {
            appearance.resetReactiveTuning();
            appearance.clearOverride("musicReactiveEnabled");
            return;
        }
        if (spectrumTuning) {
            appearance.resetSpectrumTuning();
            return;
        }
        if (kind === "windows") {
            appearance.clearOverride("windowTransparencyEnabled");
            appearance.clearOverride("windowOpacity");
        } else if (kind === "glass") {
            appearance.clearOverride("shellGlassEnabled");
            appearance.clearOverride("glassOpacity");
        }
        if (hasBlur) {
            appearance.clearOverride("blurEnabled");
            appearance.clearOverride("blurSize");
            appearance.applyWindowTransparency();
            appearance.applyShellGlass();
            appearance.applyBlurSize();
        }
    }

    readonly property var spectrumModeActions: spectrumDetails.modeActions
    readonly property var labelHelp: [
        {
            key: labelMinimal.shortcut,
            action: labelMinimal.title,
            state: !appearance.effective("showActionNames") ? "Saved default" : "Available"
        },
        {
            key: labelNamed.shortcut,
            action: labelNamed.title,
            state: appearance.effective("showActionNames") ? "Saved default" : "Available"
        }
    ]

    readonly property int choiceCount: kind === "spacing" ? 3 : screenTuning ? 3 : spectrumTuning ? spectrumDetails.choiceCount : kind === "nightLight" ? nightModes.count + nightDays.count + nightPauses.count : reactiveTuning ? reactivePresets.count + reactiveEmphases.count : kind === "alerts" ? alertPauses.count + quietDays.count : kind === "power" ? powerProfiles.count : kind === "stay" ? stayDurations.count : 0

    function activateNumber(number: int): bool {
        let repeater = null;
        let index = number - 1;
        if (screenTuning) {
            const choice = screenPresets.itemAt(index) as ShellChoice;
            if (!choice)
                return false;
            choice.trigger();
            return true;
        }
        if (kind === "spacing") {
            repeater = spacingChoices;
        } else if (kind === "nightLight") {
            if (number <= nightModes.count)
                repeater = nightModes;
            else if (number <= nightModes.count + nightDays.count && nightLight.mode === "custom") {
                repeater = nightDays;
                index -= nightModes.count;
            } else if (number > nightModes.count + nightDays.count && nightLight.mode !== "off") {
                repeater = nightPauses;
                index -= nightModes.count + nightDays.count;
            }
        } else if (kind === "alerts") {
            repeater = number <= alertPauses.count ? alertPauses : quietDays;
            if (number > alertPauses.count)
                index -= alertPauses.count;
        } else if (spectrumTuning) {
            return spectrumDetails.activateChoice(index);
        } else if (reactiveTuning) {
            repeater = number <= reactivePresets.count ? reactivePresets : reactiveEmphases;
            if (number > reactivePresets.count)
                index -= reactivePresets.count;
        } else if (kind === "power") {
            repeater = powerProfiles;
        } else if (kind === "stay") {
            repeater = stayDurations;
        }
        const button = repeater ? (repeater.itemAt(index) as ShellAction) : null;
        if (!button)
            return false;
        button.trigger();
        return true;
    }

    onParametersChanged: selectedIndex = Math.max(0, Math.min(selectedIndex, parameters.length - 1))

    function parameterCard(index: int): var {
        return index < parameterRepeater.count ? parameterRepeater.itemAt(index) : timingParameterRepeater.itemAt(index - parameterRepeater.count);
    }

    function selectParameter(index: int): void {
        if (parameters.length === 0)
            return;
        selectedIndex = (index + parameters.length) % parameters.length;
        keyboardRequested();
        const card = parameterCard(selectedIndex);
        if (card) {
            const top = card.mapToItem(panel, 0, 0).y;
            revealSelection(top, top + card.height);
        }
    }

    function cancelNested(): bool {
        if (resetMode) {
            resetMode = false;
            pendingResetKey = "";
            return true;
        }
        const card = parameterCard(selectedIndex) as ParameterCard;
        if (card?.editing)
            return card.cancelExactEntry();
        for (const field of [customSilenceMinutes, customStayMinutes, customPauseMinutes]) {
            if (field.editing)
                return field.cancel();
        }
        return kind === "displays" && displayDetails.cancelNested() || kind === "input" && inputDetails.cancelNested() || kind === "scenes" && sceneDetails.cancelNested() || kind === "lyrics" && lyricsDetails.cancelNested();
    }

    function handleKey(key: int, modifiers: int, autoRepeat: bool): bool {
        if (resetMode)
            return resetList.handleKey(key, modifiers, autoRepeat);
        const card = parameterCard(selectedIndex) as ParameterCard;
        if (card?.editing || customSilenceMinutes.editing || customStayMinutes.editing || customPauseMinutes.editing || kind === "input" && inputDetails.editing || kind === "lyrics" && lyricsDetails.colorEditing)
            return false;
        if (runtime.shellMatchesHint("ResetList.open", key, modifiers) && resetFields.length > 0) {
            if (!autoRepeat && resetList.canRestore)
                resetMode = true;
            return true;
        }
        if (kind === "textScale") {
            const labelAction = [["SettingsDetail.labelsMinimal", labelMinimal], ["SettingsDetail.labelsNamed", labelNamed]].find(([id]) => runtime.shellMatchesHint(id, key, modifiers));
            if (labelAction) {
                if (!autoRepeat)
                    labelAction[1].trigger();
                return true;
            }
        }
        if (kind === "displays")
            return displayDetails.handleKey(key, modifiers, autoRepeat);
        if (kind === "input") {
            if (inputDetails.editing)
                return false;
            if (runtime.shellMatchesHint("InputSettings.defaults", key, modifiers)) {
                if (!autoRepeat)
                    appearanceReset.trigger();
                return true;
            }
            if (runtime.shellMatchesHint("InputSettings.refresh", key, modifiers)) {
                if (!autoRepeat)
                    refreshInputAction.trigger();
                return true;
            }
            return inputDetails.handleKey(key, modifiers, autoRepeat);
        }
        if (kind === "scenes")
            return sceneDetails.handleKey(key, modifiers, autoRepeat);
        if (kind === "lyrics" && lyricsDetails.colorEditorOpen && lyricsDetails.colorEditing)
            return false;
        if (kind === "lyrics" && lyricsDetails.handleKey(key, modifiers, autoRepeat))
            return true;
        if (["alerts", "stay", "nightLight"].includes(kind) && runtime.shellMatchesHint("SettingsDetail.editDuration", key, modifiers)) {
            if (!autoRepeat) {
                const field = kind === "alerts" ? customSilenceMinutes : kind === "stay" ? customStayMinutes : customPauseMinutes;
                if (field.visible && field.enabled)
                    field.beginEdit();
            }
            return true;
        }
        if (kind === "stay" && runtime.shellMatchesHint("SettingsDetail.inhibitorsRefresh", key, modifiers)) {
            if (!autoRepeat)
                refreshInhibitorsAction.trigger();
            return true;
        }
        if (autoRepeat) {
            const repeatedAction = ["SettingsDetail.toggle", "SettingsDetail.blur", "SettingsDetail.reset", "SettingsDetail.presentation", "SettingsDetail.history", "SettingsDetail.quietHours", "SettingsDetail.nightResume", "SettingsDetail.nightPauseUntil"].some(name => runtime.shellMatchesHint(name, key, modifiers));
            const choice = runtime.shellChoiceIndex(key, modifiers, choiceCount);
            if (repeatedAction || choice >= 0)
                return true;
        }
        if (spectrumTuning) {
            const mode = spectrumModeActions.findIndex(mode => runtime.shellMatchesHint(mode.action, key, modifiers));
            if (mode >= 0) {
                if (!autoRepeat)
                    spectrumDetails.chooseMode(mode);
                return true;
            }
        }
        if (runtime.shellMatchesHint("SettingsDetail.toggle", key, modifiers) && hasMaster) {
            masterAction.trigger();
            return true;
        }
        if (runtime.shellMatchesHint("SettingsDetail.blur", key, modifiers) && hasBlur) {
            blurSwitch.trigger();
            return true;
        }
        if (runtime.shellMatchesHint("SettingsDetail.reset", key, modifiers) && hasReset) {
            appearanceReset.trigger();
            return true;
        }
        if (kind === "nightLight" && runtime.shellMatchesHint("SettingsDetail.nightResume", key, modifiers)) {
            resumeAction.trigger();
            return true;
        }
        if (kind === "nightLight" && runtime.shellMatchesHint("SettingsDetail.nightPauseUntil", key, modifiers)) {
            if (pauseUntilAction.visible)
                pauseUntilAction.trigger();
            return true;
        }
        if (kind === "alerts") {
            if (runtime.shellMatchesHint("SettingsDetail.quietHours", key, modifiers)) {
                quietHoursSwitch.trigger();
                return true;
            }
            if (runtime.shellMatchesHint("SettingsDetail.presentation", key, modifiers)) {
                presentationSwitch.trigger();
                return true;
            }
            if (runtime.shellMatchesHint("SettingsDetail.history", key, modifiers)) {
                historySwitch.trigger();
                return true;
            }
        }
        if (kind === "power" || kind === "stay" || kind === "alerts" || kind === "nightLight" || kind === "spacing" || reactiveTuning || spectrumTuning || screenTuning) {
            const numberIndex = runtime.shellChoiceIndex(key, modifiers, choiceCount);
            if (numberIndex >= 0)
                return activateNumber(numberIndex + 1);
        }
        if (parameters.length > 0) {
            if ((key === runtime.shellKeyCode("controls", "Return") || key === runtime.shellKeyCode("controls", "Enter")) && modifiers === Qt.NoModifier) {
                if (!autoRepeat)
                    card?.beginExactEdit();
                return true;
            }
            if (key === runtime.shellKeyCode("controls", "Tab") || key === runtime.shellKeyCode("controls", "Backtab")) {
                selectParameter(selectedIndex + (key === runtime.shellKeyCode("controls", "Backtab") || runtime.shellModifier("controls", "Shift", modifiers) ? -1 : 1));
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
            if (runtime.shellNavigates("controls", "left", key, "all", modifiers) || runtime.shellNavigates("controls", "right", key, "all", modifiers)) {
                const entry = parameters[selectedIndex];
                if (entry) {
                    parameterAdjustmentRequested(selectedIndex);
                    setValue(entry.key, steppedParameter(entry, currentValue(entry.key), runtime.shellNavigates("controls", "left", key, "all", modifiers) ? -1 : 1));
                }
                return true;
            }
        }
        return false;
    }

    function openView(): void {
        resetMode = false;
        pendingResetKey = "";
        selectedIndex = 0;
        if (spectrumTuning)
            spectrumDetails.previewIndex = 0;
        open = true;
        keyboardRequested();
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
            glyph: panel.capabilityIcon
            glyphFont: "Symbols Nerd Font"
            glyphColor: panel.theme.readableRoleColor(panel.foregroundRole)
            title: panel.titleText
            detail: panel.subtitleText
            actions: [
                ShellAction {
                    id: masterAction
                    visible: panel.hasMaster
                    width: visible ? implicitWidth : 0
                    height: visible ? implicitHeight : 0
                    runtime: panel.runtime
                    theme: panel.theme
                    motion: panel.motion
                    compact: true
                    horizontalCompact: true
                    iconOnly: true
                    switchControl: true
                    icon: DesktopIcons.toggleGlyph(panel.masterState)
                    title: (panel.masterState ? "Disable " : "Enable ") + panel.titleText
                    shortcut: panel.resetMode ? "" : panel.runtime.shellHint("SettingsDetail.toggle")
                    active: panel.masterState
                    enabled: !panel.resetMode && panel.masterAvailable
                    onActivated: panel.toggleMaster()
                },
                ShellUtilityAction {
                    id: restoreFieldsAction
                    visible: panel.resetFields.length > 0
                    enabled: panel.resetMode || resetList.canRestore
                    width: visible ? implicitWidth : 0
                    height: visible ? implicitHeight : 0
                    runtime: panel.runtime
                    theme: panel.theme
                    motion: panel.motion
                    icon: DesktopIcons.actionGlyph(panel.resetMode ? "cancel" : "reset")
                    title: panel.resetMode ? "Back" : "Restore…"
                    Accessible.name: panel.resetMode ? "Return to settings" : "Restore individual settings"
                    shortcut: panel.runtime.shellHint(panel.resetMode ? "ResetList.close" : "ResetList.open")
                    onActivated: panel.resetMode = !panel.resetMode
                },
                ShellUtilityAction {
                    id: appearanceReset
                    visible: panel.hasReset
                    enabled: !panel.resetMode && panel.canReset
                    width: visible ? implicitWidth : 0
                    height: visible ? implicitHeight : 0
                    runtime: panel.runtime
                    theme: panel.theme
                    motion: panel.motion
                    icon: DesktopIcons.actionGlyph("reset")
                    title: panel.kind === "input" ? "Restore input defaults" : "Restore defaults"
                    shortcut: panel.resetMode ? "" : panel.runtime.shellHint(panel.kind === "input" ? "InputSettings.defaults" : "SettingsDetail.reset")
                    onActivated: panel.resetAppearance()
                },
                ShellUtilityAction {
                    id: nativeDisplayAction
                    visible: panel.kind === "displays"
                    width: visible ? implicitWidth : 0
                    runtime: panel.runtime
                    theme: panel.theme
                    motion: panel.motion
                    icon: DesktopIcons.actionGlyph("settings")
                    title: "Advanced display editor"
                    shortcut: panel.resetMode ? "" : panel.runtime.shellHint("DisplaySettings.native")
                    enabled: !panel.resetMode && displayDetails.canOpenNative
                    onActivated: panel.nativeDisplayEditorRequested()
                },
                ShellUtilityAction {
                    id: refreshInputAction
                    visible: panel.kind === "input"
                    width: visible ? implicitWidth : 0
                    runtime: panel.runtime
                    theme: panel.theme
                    motion: panel.motion
                    icon: DesktopIcons.actionGlyph("refresh")
                    title: "Refresh input devices"
                    shortcut: panel.resetMode ? "" : panel.runtime.shellHint("InputSettings.refresh")
                    enabled: !panel.resetMode && inputDetails.canRefresh
                    onActivated: inputDetails.refresh()
                },
                ShellUtilityAction {
                    id: refreshDisplayAction
                    visible: panel.kind === "displays"
                    width: visible ? implicitWidth : 0
                    runtime: panel.runtime
                    theme: panel.theme
                    motion: panel.motion
                    icon: DesktopIcons.actionGlyph("refresh")
                    title: "Refresh display state"
                    shortcut: panel.resetMode ? "" : panel.runtime.shellHint("DisplaySettings.refresh")
                    enabled: !panel.resetMode && displayDetails.canRefresh
                    onActivated: displayDetails.refresh()
                },
                ShellUtilityAction {
                    id: refreshInhibitorsAction
                    visible: panel.kind === "stay"
                    width: visible ? implicitWidth : 0
                    runtime: panel.runtime
                    theme: panel.theme
                    motion: panel.motion
                    icon: DesktopIcons.actionGlyph("refresh")
                    title: "Refresh system inhibitor locks"
                    shortcut: panel.resetMode ? "" : panel.runtime.shellHint("SettingsDetail.inhibitorsRefresh")
                    enabled: !panel.resetMode && panel.inspectingInhibitors && !inhibitorQuery.running
                    onActivated: panel.refreshInhibitors()
                }
            ]
        }
        Item {
            id: bodyTransition
            width: parent.width
            implicitHeight: panel.resetMode ? resetList.implicitHeight : normalBody.implicitHeight
            height: implicitHeight
        }
        ResetList {
            id: resetList
            parent: bodyTransition
            width: parent.width
            opacity: panel.resetMode ? 1 : 0
            visible: panel.resetMode || opacity > 0.01
            enabled: panel.resetMode
            z: panel.resetMode ? 1 : 0
            Behavior on opacity {
                NumberAnimation {
                    duration: panel.motion.contentFade
                    easing.type: panel.resetMode ? panel.motion.enterType : panel.motion.exitType
                    easing.bezierCurve: panel.resetMode ? panel.motion.enterCurve : panel.motion.exitCurve
                }
            }
            height: implicitHeight
            runtime: panel.runtime
            theme: panel.theme
            motion: panel.motion
            active: panel.resetMode
            fields: panel.resetFields
            feedback: panel.kind === "input" && !inputDetails.busy ? inputDetails.feedback : panel.kind === "nightLight" && !panel.nightLight.foregroundBusy ? panel.nightLight.error : ""
            onRestoreRequested: key => panel.restoreField(key)
            onRevealSelection: (top, bottom) => panel.revealSelection(resetList.mapToItem(panel, 0, 0).y + top, resetList.mapToItem(panel, 0, 0).y + bottom)
            onCloseRequested: panel.resetMode = false
        }
        Column {
            id: normalBody
            parent: bodyTransition
            width: parent.width
            opacity: panel.resetMode ? 0 : 1
            visible: !panel.resetMode || opacity > 0.01
            enabled: !panel.resetMode
            z: panel.resetMode ? 0 : 1
            Behavior on opacity {
                NumberAnimation {
                    duration: panel.motion.contentFade
                    easing.type: panel.resetMode ? panel.motion.exitType : panel.motion.enterType
                    easing.bezierCurve: panel.resetMode ? panel.motion.exitCurve : panel.motion.enterCurve
                }
            }
            height: implicitHeight
            spacing: panel.theme.spacing3

            // Labels are a presentation preference, not a different keybinding
            // mode. The footer toggle changes only the current session; these
            // choices set the durable Appearance override declared in Nix.
            ShellSection {
                visible: panel.kind === "textScale"
                width: parent.width
                runtime: panel.runtime
                theme: panel.theme
                title: "Action labels"
                detail: "Presentation of names on interactive actions"
                actions: []
                Row {
                    width: parent.width
                    spacing: panel.theme.spacing2
                    ShellChoice {
                        id: labelMinimal
                        width: Math.max(1, (parent.width - parent.spacing) / 2)
                        height: Math.max(panel.theme.minActionTarget, implicitHeight)
                        runtime: panel.runtime
                        theme: panel.theme
                        motion: panel.motion
                        compact: true
                        horizontalCompact: true
                        title: "Minimal"
                        shortcut: panel.runtime.shellHint("SettingsDetail.labelsMinimal")
                        active: !panel.appearance.effective("showActionNames")
                        onActivated: panel.appearance.setActionNames(false)
                    }
                    ShellChoice {
                        id: labelNamed
                        width: Math.max(1, (parent.width - parent.spacing) / 2)
                        height: Math.max(panel.theme.minActionTarget, implicitHeight)
                        runtime: panel.runtime
                        theme: panel.theme
                        motion: panel.motion
                        compact: true
                        horizontalCompact: true
                        title: "Named"
                        shortcut: panel.runtime.shellHint("SettingsDetail.labelsNamed")
                        active: panel.appearance.effective("showActionNames")
                        onActivated: panel.appearance.setActionNames(true)
                    }
                }
                ShellText {
                    visible: panel.appearance.labelsFlipped
                    width: parent.width
                    runtime: panel.runtime
                    theme: panel.theme
                    text: "Temporary: " + (panel.appearance.showActionNames ? "Named" : "Minimal") + " · Saved: " + (panel.appearance.effective("showActionNames") ? "Named" : "Minimal")
                    textRole: ShellText.Supporting
                    wrapMode: Text.WordWrap
                    color: panel.theme.textMuted
                }
            }

            ScenePanel {
                id: sceneDetails
                visible: panel.kind === "scenes"
                width: parent.width
                engaged: panel.open && panel.kind === "input"
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                scenes: panel.scenes
                onKeyboardRequested: panel.keyboardRequested()
                onRevealSelection: (top, bottom) => panel.revealSelection(sceneDetails.y + top, sceneDetails.y + bottom)
            }

            InputSettings {
                id: inputDetails
                visible: panel.kind === "input"
                width: parent.width
                engaged: panel.open && panel.kind === "input"
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                onKeyboardRequested: panel.keyboardRequested()
                onRevealSelection: (top, bottom) => panel.revealSelection(inputDetails.y + top, inputDetails.y + bottom)
            }

            DisplaySettings {
                id: displayDetails
                visible: panel.kind === "displays"
                width: parent.width
                engaged: panel.open && visible
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                onRefreshRequested: refreshDisplayAction.trigger()
                onNativeRequested: nativeDisplayAction.trigger()
                onKeyboardRequested: panel.keyboardRequested()
            }

            Row {
                visible: panel.hasBlur
                width: parent.width
                height: visible ? Math.max(blurLabel.implicitHeight, blurSwitch.implicitHeight) : 0
                spacing: panel.theme.spacing2
                ShellText {
                    id: blurLabel
                    width: Math.max(1, parent.width - blurSwitch.width - parent.spacing * 2)
                    anchors.verticalCenter: parent.verticalCenter
                    runtime: panel.runtime
                    theme: panel.theme
                    text: "Compositor blur"
                    textRole: ShellText.Action
                    wrapMode: Text.WordWrap
                }
                ShellAction {
                    id: blurSwitch
                    width: implicitWidth
                    height: implicitHeight
                    runtime: panel.runtime
                    theme: panel.theme
                    motion: panel.motion
                    compact: true
                    iconOnly: true
                    switchControl: true
                    title: panel.appearance.blurEnabled ? "Disable compositor blur" : "Enable compositor blur"
                    active: panel.appearance.blurEnabled
                    shortcut: panel.runtime.shellHint("SettingsDetail.blur")
                    onActivated: panel.appearance.toggleBlur()
                }
            }

            ShellSection {
                visible: panel.kind === "spacing"
                width: parent.width
                runtime: panel.runtime
                theme: panel.theme
                title: "Starting points"
                detail: "Adjust the spacing parameter below for custom values"
                Flow {
                    width: parent.width
                    spacing: panel.theme.spacing2
                    Repeater {
                        id: spacingChoices
                        model: [
                            {
                                title: "Compact",
                                pixels: 3.5
                            },
                            {
                                title: "Default",
                                pixels: null
                            },
                            {
                                title: "Spacious",
                                pixels: 5
                            }
                        ]
                        delegate: ShellChoice {
                            required property int index
                            required property var modelData
                            width: Math.max(implicitWidth, (parent.width - panel.theme.spacing2 * 2) / 3)
                            height: Math.max(panel.theme.minActionTarget, implicitHeight)
                            runtime: panel.runtime
                            theme: panel.theme
                            motion: panel.motion
                            compact: true
                            horizontalCompact: true
                            choices: spacingChoices
                            choiceIndex: index
                            title: modelData.title
                            shortcut: panel.runtime.shellChoiceHint(index)
                            active: modelData.pixels === null ? !panel.appearance.hasOverride("interfaceSpacingPx") : panel.appearance.hasOverride("interfaceSpacingPx") && panel.appearance.interfaceSpacingPx === modelData.pixels
                            onActivated: {
                                if (modelData.pixels === null)
                                    panel.appearance.clearOverride("interfaceSpacingPx");
                                else
                                    panel.appearance.setInterfaceSpacingPx(modelData.pixels);
                            }
                        }
                    }
                }
            }

            Column {
                visible: panel.screenTuning
                width: parent.width
                spacing: panel.theme.spacing2
                Row {
                    width: parent.width
                    spacing: panel.theme.spacing2
                    Repeater {
                        id: screenPresets
                        model: ["Subtle", "Default", "Intense"]
                        delegate: ShellChoice {
                            required property int index
                            required property string modelData
                            width: (parent.width - panel.theme.spacing2 * 2) / 3
                            height: implicitHeight
                            runtime: panel.runtime
                            theme: panel.theme
                            motion: panel.motion
                            compact: true
                            choices: screenPresets
                            choiceIndex: index
                            title: modelData
                            shortcut: panel.runtime.shellChoiceHint(index)
                            active: panel.appearance.screenEffectPreset(panel.screenKind) === modelData
                            onActivated: panel.appearance.applyScreenEffectPreset(panel.screenKind, modelData)
                        }
                    }
                }
            }

            LyricsDetail {
                id: lyricsDetails
                width: parent.width
                visible: panel.kind === "lyrics"
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                appearance: panel.appearance
                lyrics: panel.lyrics
            }

            Column {
                visible: panel.reactiveTuning || panel.spectrumTuning
                width: parent.width
                spacing: panel.theme.spacing2

                ShellSurface {
                    width: parent.width
                    height: liveSignal.implicitHeight + panel.theme.spacing4 * 2
                    theme: panel.theme
                    motion: panel.motion
                    surfaceLayer: ShellSurface.Group
                    cornerRadius: panel.theme.radiusLarge
                    fillColor: panel.theme.reactiveColor(panel.theme.groupBase, 0.5)
                    Column {
                        id: liveSignal
                        width: parent.width - panel.theme.spacing4 * 2
                        anchors.centerIn: parent
                        spacing: panel.theme.spacing2
                        Row {
                            width: parent.width
                            ShellText {
                                runtime: panel.runtime
                                theme: panel.theme
                                text: (panel.spectrumTuning ? "Preview · " + (spectrumDetails.previewSurface?.title || "Wallpaper") + " · " : "") + (panel.spectrum.connected ? panel.spectrum.hasEnergy ? "Live audio" : "Listening · silence" : "Analyser disconnected")
                                textRole: ShellText.Section
                            }
                        }
                        Item {
                            width: parent.width
                            height: panel.theme.fontSize(76)
                            SpectrumVisualizer {
                                anchors.fill: parent
                                enabled: panel.open && (panel.spectrumTuning || panel.reactiveTuning)
                                theme: panel.theme
                                spectrum: panel.spectrum
                                motion: panel.motion
                                surfaceKey: panel.spectrumTuning ? spectrumDetails.previewKey : "wallpaperVisualizerMode"
                                previewMode: panel.reactiveTuning ? "curve" : ""
                            }
                            ShellText {
                                anchors.centerIn: parent
                                visible: !panel.spectrum.connected || !panel.spectrum.hasEnergy || (panel.spectrumTuning && panel.appearance.spectrumPresentation(spectrumDetails.previewKey) === "off")
                                runtime: panel.runtime
                                theme: panel.theme
                                text: !panel.spectrum.connected ? "Analyser disconnected" : panel.spectrumTuning && panel.appearance.spectrumPresentation(spectrumDetails.previewKey) === "off" ? "Visualiser off" : "Play audio to preview"
                                textRole: ShellText.Supporting
                            }
                        }
                        Row {
                            width: parent.width
                            spacing: panel.theme.spacing3
                            Repeater {
                                model: [
                                    {
                                        name: "Bass",
                                        amount: panel.spectrum.bass
                                    },
                                    {
                                        name: "Mid",
                                        amount: panel.spectrum.mid
                                    },
                                    {
                                        name: "Treble",
                                        amount: panel.spectrum.high
                                    }
                                ]
                                delegate: Column {
                                    id: bandMetric
                                    required property int index
                                    required property var modelData
                                    width: (liveSignal.width - panel.theme.spacing3 * 2) / 3
                                    spacing: panel.theme.spacing1
                                    ShellText {
                                        runtime: panel.runtime
                                        theme: panel.theme
                                        text: bandMetric.modelData.name
                                        textRole: ShellText.Utility
                                    }
                                    LevelTrack {
                                        width: parent.width
                                        height: panel.theme.standardTrack
                                        theme: panel.theme
                                        motion: panel.motion
                                        known: panel.spectrum.connected
                                        fraction: bandMetric.modelData.amount
                                        accentColor: panel.theme.spectrumColor(bandMetric.index / 2)
                                    }
                                }
                            }
                        }
                    }
                }

                SpectrumDetail {
                    id: spectrumDetails
                    visible: panel.spectrumTuning
                    width: parent.width
                    runtime: panel.runtime
                    theme: panel.theme
                    motion: panel.motion
                    appearance: panel.appearance
                    reactive: panel.reactive
                }
                ShellText {
                    visible: panel.reactiveTuning
                    runtime: panel.runtime
                    theme: panel.theme
                    text: "Preset · " + panel.appearance.musicReactivePreset
                    color: panel.theme.textMuted
                    font.pixelSize: panel.theme.fontSize(10)
                }

                Row {
                    visible: panel.reactiveTuning
                    width: parent.width
                    height: visible ? 44 : 0
                    spacing: Math.max(2, panel.theme.spacing1 / 2)
                    Repeater {
                        id: reactivePresets
                        model: panel.appearance.reactivePresetNames
                        delegate: ShellChoice {
                            required property int index
                            required property string modelData
                            width: (panel.width - Math.max(2, panel.theme.spacing1 / 2) * (reactivePresets.count - 1)) / Math.max(1, reactivePresets.count)
                            height: 44
                            runtime: panel.runtime
                            theme: panel.theme
                            motion: panel.motion
                            title: modelData
                            shortcut: panel.runtime.shellChoiceHint(index)
                            compact: true
                            horizontalCompact: true
                            choices: reactivePresets
                            choiceIndex: index
                            active: panel.appearance.musicReactivePreset === modelData
                            onActivated: panel.appearance.applyReactivePreset(modelData)
                        }
                    }
                }

                Row {
                    visible: panel.reactiveTuning
                    width: parent.width
                    height: visible ? Math.max(panel.theme.minActionTarget, emphasisLabel.implicitHeight) : 0
                    spacing: panel.theme.spacing2
                    ShellText {
                        id: emphasisLabel
                        width: Math.max(1, parent.width - parent.spacing)
                        anchors.verticalCenter: parent.verticalCenter
                        runtime: panel.runtime
                        theme: panel.theme
                        text: "Frequency emphasis"
                        color: panel.theme.textMuted
                        font.pixelSize: panel.theme.fontSize(10)
                    }
                }

                Row {
                    visible: panel.reactiveTuning
                    width: parent.width
                    height: visible ? 44 : 0
                    spacing: Math.max(2, panel.theme.spacing1 / 2)
                    Repeater {
                        id: reactiveEmphases
                        model: panel.runtime.constraints.appearance.musicReactiveEmphasis.values
                        delegate: ShellChoice {
                            required property int index
                            required property string modelData
                            width: (panel.width - Math.max(2, panel.theme.spacing1 / 2) * (reactiveEmphases.count - 1)) / Math.max(1, reactiveEmphases.count)
                            height: 44
                            runtime: panel.runtime
                            theme: panel.theme
                            motion: panel.motion
                            title: modelData.charAt(0).toUpperCase() + modelData.slice(1)
                            shortcut: panel.runtime.shellChoiceHint(index + reactivePresets.count)
                            compact: true
                            horizontalCompact: true
                            choices: reactiveEmphases
                            choiceIndex: index
                            active: panel.appearance.musicReactiveEmphasis === modelData
                            onActivated: panel.appearance.setReactiveEmphasis(modelData)
                        }
                    }
                }
            }

            ScheduleBand {
                visible: panel.kind === "alerts" || panel.kind === "nightLight" && panel.nightLight.mode === "custom"
                width: parent.width
                height: visible ? implicitHeight : 0
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                label: panel.kind === "alerts" ? "Quiet hours" : "Night Light schedule"
                startMinute: panel.kind === "alerts" ? panel.notifications.quietStart : panel.nightLight.startMinute
                endMinute: panel.kind === "alerts" ? panel.notifications.quietEnd : panel.nightLight.endMinute
                scheduleEnabled: panel.kind === "alerts" ? panel.notifications.quietEnabled : panel.nightLight.mode === "custom"
                phaseColor: panel.theme.roleColor(panel.kind === "alerts" ? "schedule" : "warmth")
            }

            Component {
                id: parameterCardDelegate
                ParameterCard {
                    id: parameterCard
                    required property int index
                    required property var modelData
                    readonly property int parameterIndex: panel.parameters.findIndex(entry => entry.key === modelData.key)
                    readonly property bool timingParameter: modelData.key === "lyricsTrackOffsets" || modelData.key === "lyricsTimingOffsetMs"
                    readonly property int columns: timingParameter ? timingFlow.columns : parameterFlow.columns
                    readonly property real flowWidth: timingParameter ? timingFlow.width : parameterFlow.width
                    readonly property real flowSpacing: timingParameter ? timingFlow.spacing : parameterFlow.spacing
                    readonly property int groupLength: panel.kind === "lyrics" && !timingParameter ? panel.appearance.lyricsParameters.length : panel.parameters.length
                    width: modelData.key === "temperature" || !timingParameter && parameterIndex === groupLength - 1 && groupLength % columns === 1 ? flowWidth : Math.floor((flowWidth - (columns - 1) * flowSpacing) / columns)
                    height: implicitHeight
                    runtime: panel.runtime
                    theme: panel.theme
                    motion: panel.motion
                    title: modelData.title
                    description: modelData.description
                    readback: panel.valueLabel(modelData)
                    from: modelData.minimum
                    to: modelData.maximum
                    value: panel.currentValue(modelData.key)
                    referencePositions: panel.kind === "lyrics" && modelData.suffix === " ms" ? [(0 - modelData.minimum) / (modelData.maximum - modelData.minimum)] : []
                    temperatureTrack: modelData.key === "temperature" && panel.kind === "nightLight"
                    exactTimeOfDay: modelData.suffix === "time"
                    exactWholeNumber: Number.isInteger(modelData.minimum) && Number.isInteger(modelData.maximum) && Number.isInteger(modelData.step) && modelData.step >= 1
                    selectedParameter: panel.selectedIndex === parameterIndex
                    adjustable: (panel.kind !== "nightLight" || panel.nightLight.supported) && (modelData.key !== "lyricsTrackOffsets" || panel.lyrics.media.available)
                    adjustShortcut: panel.runtime.shellHint("SettingsDetail.adjust")
                    onSelectedRequested: panel.selectParameter(parameterIndex)
                    onValueRequested: next => panel.setValue(modelData.key, panel.snappedParameter(modelData, next))
                    onExactValueRequested: next => panel.setValue(modelData.key, next)
                    onEditFinished: panel.keyboardRequested()
                    Connections {
                        target: panel
                        function onParameterAdjustmentRequested(index: int): void {
                            if (index === parameterCard.parameterIndex)
                                parameterCard.beginKeyboardAdjustment();
                        }
                    }
                }
            }

            Flow {
                id: parameterFlow
                width: parent.width
                readonly property int columns: panel.kind === "lyrics" ? Math.max(1, Math.min(3, Math.floor((width + spacing) / (panel.theme.fontSize(285) + spacing)))) : (panel.reactiveTuning || panel.spectrumTuning || panel.screenTuning || panel.kind === "alerts" || panel.kind === "nightLight") && width >= panel.theme.fontSize(750) ? 2 : 1
                spacing: panel.theme.spacing3
                Repeater {
                    id: parameterRepeater
                    model: panel.kind === "lyrics" ? panel.appearance.lyricsParameters : panel.parameters
                    delegate: parameterCardDelegate
                }
            }

            ShellSection {
                visible: panel.kind === "lyrics"
                width: parent.width
                runtime: panel.runtime
                theme: panel.theme
                title: "Timing"
                Flow {
                    id: timingFlow
                    width: parent.width
                    readonly property int columns: Math.min(2, parameterFlow.columns)
                    spacing: parameterFlow.spacing
                    Repeater {
                        id: timingParameterRepeater
                        model: panel.lyricsTimingParameters
                        delegate: parameterCardDelegate
                    }
                }
            }

            Column {
                visible: panel.kind === "nightLight"
                width: parent.width
                spacing: panel.theme.spacing2
                ShellText {
                    width: parent.width
                    runtime: panel.runtime
                    theme: panel.theme
                    text: panel.nightLight.statusLabel
                    color: panel.theme.textMuted
                    wrapMode: Text.WordWrap
                }
                Row {
                    width: parent.width
                    height: 40
                    spacing: Math.max(2, panel.theme.spacing1 / 2)
                    Repeater {
                        id: nightModes
                        model: panel.runtime.constraints.nightLight.mode.values.map(mode => ({
                                    id: mode,
                                    title: ({
                                            off: "Off",
                                            manual: "Manual",
                                            custom: "Schedule",
                                            solar: "Sunset"
                                        })[mode]
                                }))
                        delegate: ShellChoice {
                            required property int index
                            required property var modelData
                            width: (panel.width - Math.max(2, panel.theme.spacing1 / 2) * (nightModes.count - 1)) / Math.max(1, nightModes.count)
                            height: 40
                            runtime: panel.runtime
                            theme: panel.theme
                            motion: panel.motion
                            compact: true
                            horizontalCompact: true
                            title: modelData.title
                            shortcut: panel.runtime.shellChoiceHint(index)
                            choices: nightModes
                            choiceIndex: index
                            active: panel.nightLight.mode === modelData.id
                            enabled: panel.masterAvailable && (modelData.id !== "solar" || panel.nightLight.solarAvailable)
                            onActivated: panel.nightLight.setMode(modelData.id)
                        }
                    }
                }
                ShellText {
                    visible: !panel.nightLight.solarAvailable
                    width: parent.width
                    runtime: panel.runtime
                    theme: panel.theme
                    text: "Sunset mode requires explicit Night Light latitude and longitude in Nix."
                    color: panel.theme.textMuted
                    font.pixelSize: panel.theme.fontSize(10)
                    wrapMode: Text.WordWrap
                }
                Row {
                    visible: panel.nightLight.mode === "custom"
                    width: parent.width
                    height: visible ? 40 : 0
                    spacing: Math.max(2, panel.theme.spacing1 / 2)
                    Repeater {
                        id: nightDays
                        model: [
                            {
                                title: "Every day",
                                days: 127
                            },
                            {
                                title: "Weekdays",
                                days: 62
                            },
                            {
                                title: "Weekends",
                                days: 65
                            }
                        ]
                        delegate: ShellChoice {
                            required property int index
                            required property var modelData
                            width: (panel.width - Math.max(2, panel.theme.spacing1 / 2) * 2) / 3
                            height: 40
                            runtime: panel.runtime
                            theme: panel.theme
                            motion: panel.motion
                            compact: true
                            horizontalCompact: true
                            title: modelData.title
                            choices: nightDays
                            choiceIndex: index
                            active: panel.nightLight.days === modelData.days
                            shortcut: panel.runtime.shellChoiceHint(index + nightModes.count)
                            enabled: panel.masterAvailable
                            onActivated: panel.nightLight.change("days", String(modelData.days))
                        }
                    }
                }
                Flow {
                    id: nightPauseRow
                    width: parent.width
                    readonly property int columns: width >= panel.theme.fontSize(600) ? 4 : 2
                    readonly property real cellWidth: Math.max(1, (width - (columns - 1) * spacing) / columns)
                    spacing: panel.theme.spacing2
                    Repeater {
                        id: nightPauses
                        model: [30, 60]
                        delegate: ShellAction {
                            required property int index
                            required property int modelData
                            width: nightPauseRow.cellWidth
                            height: Math.max(40, customPauseMinutes.implicitHeight, implicitHeight)
                            runtime: panel.runtime
                            theme: panel.theme
                            motion: panel.motion
                            title: "Pause " + modelData + " min"
                            icon: "󰏤"
                            readback: panel.theme.showActionNames ? "" : modelData + "m"
                            shortcut: panel.runtime.shellChoiceHint(index + nightModes.count + nightDays.count)
                            compact: true
                            horizontalCompact: true
                            enabled: panel.masterAvailable && panel.nightLight.mode !== "off"
                            onActivated: panel.nightLight.change("pause", String(modelData))
                        }
                    }
                    ShellEditableAction {
                        id: customPauseMinutes
                        width: nightPauseRow.cellWidth
                        runtime: panel.runtime
                        theme: panel.theme
                        motion: panel.motion
                        title: "Custom pause duration"
                        minimumHeight: 40
                        readbackText: "Custom · " + customPauseMinutes.value + " min"
                        editShortcut: panel.runtime.shellHint("SettingsDetail.editDuration")
                        unit: "min"
                        value: 30
                        minimum: 1
                        maximum: 525600
                        enabled: panel.masterAvailable && panel.nightLight.mode !== "off"
                        onValueCommitted: minutes => panel.nightLight.change("pause", String(minutes))
                        onEditEnded: panel.keyboardRequested()
                    }
                    ShellAction {
                        id: resumeAction
                        width: nightPauseRow.cellWidth
                        height: Math.max(40, customPauseMinutes.implicitHeight, implicitHeight)
                        runtime: panel.runtime
                        theme: panel.theme
                        motion: panel.motion
                        title: "Resume"
                        icon: "󰐊"
                        shortcut: panel.runtime.shellHint("SettingsDetail.nightResume")
                        compact: true
                        horizontalCompact: true
                        enabled: panel.masterAvailable && panel.nightLight.temporaryOverride.length > 0
                        onActivated: panel.nightLight.change("resume", "")
                    }
                }
                ShellAction {
                    id: pauseUntilAction
                    visible: panel.nightLight.mode === "custom" || panel.nightLight.mode === "solar"
                    width: implicitWidth
                    height: visible ? implicitHeight : 0
                    runtime: panel.runtime
                    theme: panel.theme
                    motion: panel.motion
                    title: "Pause until next transition"
                    icon: "󰔟"
                    readback: panel.theme.showActionNames ? "" : "Next"
                    shortcut: panel.runtime.shellHint("SettingsDetail.nightPauseUntil")
                    compact: true
                    horizontalCompact: true
                    enabled: panel.masterAvailable
                    onActivated: panel.nightLight.change("pause", "0")
                }
            }

            Column {
                visible: panel.kind === "power"
                width: parent.width
                spacing: panel.theme.spacing2
                ShellSurface {
                    id: batteryCard
                    visible: panel.powerProfile.batteryAvailable
                    width: parent.width
                    height: visible ? batteryContent.implicitHeight + panel.theme.spacing3 * 2 : 0
                    theme: panel.theme
                    motion: panel.motion
                    surfaceLayer: ShellSurface.Group
                    cornerRadius: panel.theme.radiusLarge
                    readonly property real charge: panel.powerProfile.batteryAvailable ? panel.powerProfile.battery.percentage : 0
                    readonly property color chargeColor: charge <= 0.2 ? panel.theme.warning : panel.theme.positive
                    fillColor: panel.theme.blend(panel.theme.groupBase, chargeColor, 0.09)
                    Column {
                        id: batteryContent
                        width: parent.width - panel.theme.spacing3 * 2
                        anchors.centerIn: parent
                        spacing: panel.theme.spacing1
                        Row {
                            width: parent.width
                            spacing: panel.theme.spacing3
                            Item {
                                width: panel.theme.fontSize(76)
                                height: panel.theme.fontSize(34)
                                anchors.verticalCenter: parent.verticalCenter
                                Rectangle {
                                    width: parent.width - panel.theme.spacing2
                                    height: parent.height
                                    radius: panel.theme.radiusSmall
                                    color: panel.theme.layer3
                                    border.color: batteryCard.chargeColor
                                    border.width: panel.theme.borderThin
                                    Rectangle {
                                        x: panel.theme.spacing1
                                        y: panel.theme.spacing1
                                        width: Math.max(0, (parent.width - panel.theme.spacing1 * 2) * batteryCard.charge)
                                        height: parent.height - panel.theme.spacing1 * 2
                                        radius: Math.max(0, parent.radius - panel.theme.spacing1)
                                        color: batteryCard.chargeColor
                                    }
                                }
                                Rectangle {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: panel.theme.spacing1
                                    height: parent.height * 0.42
                                    radius: width / 2
                                    color: batteryCard.chargeColor
                                }
                            }
                            Column {
                                width: Math.max(1, parent.width - panel.theme.fontSize(76) - parent.spacing)
                                anchors.verticalCenter: parent.verticalCenter
                                ShellText {
                                    runtime: panel.runtime
                                    theme: panel.theme
                                    text: Math.round(batteryCard.charge * 100) + "%"
                                    textRole: ShellText.Readback
                                    color: batteryCard.chargeColor
                                }
                                ShellText {
                                    width: parent.width
                                    runtime: panel.runtime
                                    theme: panel.theme
                                    text: panel.powerProfile.batteryAvailable ? panel.powerProfile.onBattery ? "Battery power · " + panel.powerProfile.duration(panel.powerProfile.battery.timeToEmpty) + " remaining" : "External power" + (panel.powerProfile.battery.timeToFull > 0 ? " · " + panel.powerProfile.duration(panel.powerProfile.battery.timeToFull) + " to full" : "") : ""
                                    textRole: ShellText.Supporting
                                    wrapMode: Text.WordWrap
                                }
                            }
                        }
                        ShellText {
                            runtime: panel.runtime
                            theme: panel.theme
                            text: panel.powerProfile.batteryAvailable ? panel.powerProfile.battery.energy.toFixed(1) + " / " + panel.powerProfile.battery.energyCapacity.toFixed(1) + " Wh" : ""
                            textRole: ShellText.Supporting
                        }
                    }
                }
                Repeater {
                    model: panel.powerProfile.physicalBatteries
                    delegate: ShellText {
                        required property var modelData
                        width: panel.width
                        runtime: panel.runtime
                        theme: panel.theme
                        text: (modelData.model || "Battery") + " · Health " + (modelData.healthSupported ? Math.round(modelData.healthPercentage) + "%" : "unavailable")
                        color: panel.theme.textMuted
                    }
                }
                Flow {
                    id: profileFlow
                    width: parent.width
                    spacing: panel.theme.spacing2
                    readonly property int columns: width >= panel.theme.fontSize(360) ? Math.max(1, panel.powerProfile.profiles.length) : 1
                    Repeater {
                        id: powerProfiles
                        model: panel.powerProfile.profiles
                        delegate: ShellChoice {
                            required property int index
                            required property string modelData
                            width: Math.floor((profileFlow.width - (profileFlow.columns - 1) * profileFlow.spacing) / profileFlow.columns)
                            height: Math.max(panel.theme.fontSize(60), implicitHeight)
                            runtime: panel.runtime
                            theme: panel.theme
                            motion: panel.motion
                            icon: DesktopIcons.powerProfileGlyph(modelData)
                            title: panel.powerProfile.label(modelData)
                            shortcut: panel.runtime.shellChoiceHint(index)
                            choices: powerProfiles
                            choiceIndex: index
                            joined: profileFlow.columns > 1
                            active: panel.powerProfile.current === modelData
                            enabled: panel.powerProfile.available && !panel.powerProfile.applying
                            onActivated: panel.powerProfile.setProfile(modelData)
                        }
                    }
                }
                ShellText {
                    visible: panel.powerProfile.performanceDegraded
                    width: parent.width
                    runtime: panel.runtime
                    theme: panel.theme
                    text: "Performance restricted · " + panel.powerProfile.degradation
                    color: panel.theme.warning
                    wrapMode: Text.WordWrap
                }
                Repeater {
                    model: panel.powerProfile.holds
                    delegate: ShellText {
                        required property var modelData
                        width: panel.width
                        runtime: panel.runtime
                        theme: panel.theme
                        text: "Profile held by " + modelData.applicationId + " · " + modelData.reason
                        color: panel.theme.textMuted
                        wrapMode: Text.WordWrap
                    }
                }
            }

            Column {
                visible: panel.kind === "stay"
                width: parent.width
                spacing: panel.theme.spacing2
                ShellSurface {
                    width: parent.width
                    height: awakeContent.implicitHeight + panel.theme.spacing4 * 2
                    theme: panel.theme
                    motion: panel.motion
                    surfaceLayer: ShellSurface.Group
                    cornerRadius: panel.theme.radiusLarge
                    fillColor: panel.theme.blend(panel.theme.groupBase, panel.theme.roleColor("inhibition"), panel.system.idleInhibited ? 0.13 : 0.04)
                    Row {
                        id: awakeContent
                        width: parent.width - panel.theme.spacing4 * 2
                        anchors.centerIn: parent
                        spacing: panel.theme.spacing4
                        readonly property bool finite: panel.system.idleInhibited && panel.system.idleInhibitDeadline > 0 && panel.system.idleInhibitMinutes > 0
                        ResourceGauge {
                            id: countdown
                            visible: awakeContent.finite
                            width: visible ? panel.theme.fontSize(124) : 0
                            height: visible ? width : 0
                            anchors.verticalCenter: parent.verticalCenter
                            theme: panel.theme
                            motion: panel.motion
                            value: Math.max(0, (panel.system.idleInhibitDeadline - panel.clockMs) / Math.max(1, panel.system.idleInhibitMinutes * 60000))
                            readback: Math.max(0, Math.ceil((panel.system.idleInhibitDeadline - panel.clockMs) / 60000)) + "m"
                            label: "Remaining"
                        }
                        Column {
                            width: Math.max(1, awakeContent.width - countdown.width - (countdown.visible ? awakeContent.spacing : 0))
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: panel.theme.spacing2
                            ShellText {
                                width: parent.width
                                runtime: panel.runtime
                                theme: panel.theme
                                text: awakeContent.finite ? "Stay awake" : panel.idleStatus
                                textRole: ShellText.Display
                                color: panel.theme.readableRoleColor("inhibition")
                                wrapMode: Text.WordWrap
                            }
                            ShellText {
                                visible: awakeContent.finite
                                width: parent.width
                                runtime: panel.runtime
                                theme: panel.theme
                                text: "Ends at " + ClockFormatting.wallClock(new Date(panel.system.idleInhibitDeadline))
                                textRole: ShellText.Supporting
                                wrapMode: Text.WordWrap
                            }
                        }
                    }
                }
                ShellSection {
                    runtime: panel.runtime
                    theme: panel.theme
                    title: "Duration"
                    emphasized: true
                    Flow {
                        id: durationFlow
                        width: parent.width
                        readonly property int columns: width >= panel.theme.fontSize(480) ? 4 : 2
                        spacing: panel.theme.spacing2
                        Repeater {
                            id: stayDurations
                            model: [15, 30, 60, 120, 0]
                            delegate: ShellChoice {
                                required property int index
                                required property int modelData
                                width: modelData === 0 ? Math.floor((durationFlow.width - durationFlow.spacing) / 2) : Math.floor((durationFlow.width - (durationFlow.columns - 1) * durationFlow.spacing) / durationFlow.columns)
                                height: Math.max(panel.theme.fontSize(44), implicitHeight)
                                runtime: panel.runtime
                                theme: panel.theme
                                motion: panel.motion
                                compact: true
                                horizontalCompact: true
                                title: modelData === 0 ? "Until disabled" : modelData + " minutes"
                                shortcut: panel.runtime.shellChoiceHint(index)
                                joined: false
                                active: panel.system.idleInhibited && panel.system.idleInhibitMinutes === modelData
                                onActivated: panel.system.setIdleInhibitMinutes(modelData)
                            }
                        }
                        ShellEditableAction {
                            id: customStayMinutes
                            width: durationFlow.width - Math.floor((durationFlow.width - durationFlow.spacing) / 2) - durationFlow.spacing
                            runtime: panel.runtime
                            theme: panel.theme
                            motion: panel.motion
                            title: "Custom stay-awake duration"
                            minimumHeight: panel.theme.fontSize(44)
                            readbackText: "Custom · " + customStayMinutes.value + " min"
                            editShortcut: panel.runtime.shellHint("SettingsDetail.editDuration")
                            unit: "min"
                            value: panel.system.idleInhibited && panel.system.idleInhibitMinutes > 0 ? panel.system.idleInhibitMinutes : 30
                            minimum: 1
                            maximum: 100000000
                            onValueCommitted: minutes => panel.system.setIdleInhibitMinutes(minutes)
                            onEditEnded: panel.keyboardRequested()
                        }
                    }
                }
                ShellSection {
                    runtime: panel.runtime
                    theme: panel.theme
                    title: "System inhibitor locks"
                    ShellText {
                        width: parent.width
                        runtime: panel.runtime
                        theme: panel.theme
                        text: "System locks come from systemd-logind. Hyprland independently reports which window surfaces inhibit idle; other surfaces may not be attributable."
                        textRole: ShellText.Supporting
                        wrapMode: Text.WordWrap
                    }
                    ShellText {
                        width: parent.width
                        runtime: panel.runtime
                        theme: panel.theme
                        text: panel.inhibitorStatus
                        textRole: ShellText.Supporting
                    }
                    Repeater {
                        model: panel.inhibitorEntries
                        delegate: Column {
                            id: inhibitorEntry
                            required property var modelData
                            width: parent.width
                            spacing: panel.theme.spacing1
                            ShellText {
                                width: parent.width
                                runtime: panel.runtime
                                theme: panel.theme
                                textFormat: Text.PlainText
                                text: inhibitorEntry.modelData.who + " · " + inhibitorEntry.modelData.mode
                                wrapMode: Text.Wrap
                            }
                            ShellText {
                                width: parent.width
                                runtime: panel.runtime
                                theme: panel.theme
                                textFormat: Text.PlainText
                                text: inhibitorEntry.modelData.what + " · " + inhibitorEntry.modelData.why
                                textRole: ShellText.Supporting
                                wrapMode: Text.Wrap
                            }
                        }
                    }
                }
                ShellSection {
                    runtime: panel.runtime
                    theme: panel.theme
                    title: "Wayland window inhibitors"
                    ShellText {
                        width: parent.width
                        runtime: panel.runtime
                        theme: panel.theme
                        text: panel.waylandInhibitors.length > 0 ? panel.waylandInhibitors.length + " Hyprland window" + (panel.waylandInhibitors.length === 1 ? "" : "s") + " currently inhibiting idle" : "No inhibiting application window reported by Hyprland"
                        textRole: ShellText.Supporting
                        wrapMode: Text.WordWrap
                    }
                    Repeater {
                        model: panel.waylandInhibitors
                        delegate: ShellText {
                            required property var modelData
                            width: parent.width
                            runtime: panel.runtime
                            theme: panel.theme
                            textFormat: Text.PlainText
                            text: modelData.name + " · " + modelData.title + " · workspace " + modelData.workspace
                            wrapMode: Text.Wrap
                        }
                    }
                }
            }

            Column {
                visible: panel.kind === "alerts"
                width: parent.width
                spacing: panel.theme.spacing2
                ShellText {
                    runtime: panel.runtime
                    theme: panel.theme
                    text: panel.notifications.suppressionLabel
                    color: panel.theme.textMuted
                }
                ShellSection {
                    runtime: panel.runtime
                    theme: panel.theme
                    title: "Temporary silence"
                    emphasized: true
                    Row {
                        id: alertDurationRow
                        width: parent.width
                        height: Math.max(40, customSilenceMinutes.implicitHeight)
                        spacing: panel.theme.spacing2
                        Repeater {
                            id: alertPauses
                            model: [15, 30, 60]
                            delegate: ShellAction {
                                required property int index
                                required property int modelData
                                width: Math.max(1, (alertDurationRow.width - alertDurationRow.spacing * 3) / 4)
                                height: alertDurationRow.height
                                runtime: panel.runtime
                                theme: panel.theme
                                motion: panel.motion
                                title: modelData + " min"
                                icon: "󰏤"
                                readback: panel.theme.showActionNames ? "" : modelData + "m"
                                shortcut: panel.runtime.shellChoiceHint(index)
                                compact: true
                                horizontalCompact: true
                                onActivated: panel.notifications.silenceFor(modelData)
                            }
                        }
                        ShellEditableAction {
                            id: customSilenceMinutes
                            width: Math.max(1, (alertDurationRow.width - alertDurationRow.spacing * 3) / 4)
                            runtime: panel.runtime
                            theme: panel.theme
                            motion: panel.motion
                            title: "Custom silence duration"
                            minimumHeight: 40
                            readbackText: "Custom · " + customSilenceMinutes.value + " min"
                            editShortcut: panel.runtime.shellHint("SettingsDetail.editDuration")
                            unit: "min"
                            value: panel.notifications.temporarilySilent ? Math.ceil((panel.notifications.temporarySilentUntil - panel.notifications.clockMs) / 60000) : 30
                            minimum: 1
                            maximum: 100000000
                            onValueCommitted: minutes => panel.notifications.silenceFor(minutes)
                            onEditEnded: panel.keyboardRequested()
                        }
                    }
                }
                ShellSection {
                    runtime: panel.runtime
                    theme: panel.theme
                    title: "Quiet hours"
                    emphasized: true
                    Row {
                        width: parent.width
                        spacing: panel.theme.spacing2
                        ShellText {
                            width: Math.max(1, parent.width - quietHoursSwitch.width - parent.spacing * 2)
                            anchors.verticalCenter: parent.verticalCenter
                            runtime: panel.runtime
                            theme: panel.theme
                            text: "Quiet hours"
                            textRole: ShellText.Action
                            wrapMode: Text.WordWrap
                        }
                        ShellAction {
                            id: quietHoursSwitch
                            width: implicitWidth
                            height: implicitHeight
                            runtime: panel.runtime
                            theme: panel.theme
                            motion: panel.motion
                            compact: true
                            iconOnly: true
                            switchControl: true
                            title: (active ? "Disable " : "Enable ") + "quiet hours"
                            active: panel.notifications.quietEnabled
                            enabled: true
                            shortcut: panel.runtime.shellHint("SettingsDetail.quietHours")
                            onActivated: panel.notifications.setQuietPreference("enabled", !panel.notifications.quietEnabled)
                        }
                    }
                    Row {
                        visible: panel.kind === "alerts"
                        width: parent.width
                        height: visible ? panel.theme.minActionTarget : 0
                        spacing: panel.theme.spacing2
                        ShellText {
                            width: Math.max(1, parent.width - parent.spacing)
                            anchors.verticalCenter: parent.verticalCenter
                            runtime: panel.runtime
                            theme: panel.theme
                            text: Object.prototype.hasOwnProperty.call(panel.notifications.quietOverrides || {}, "days") ? "Active days · custom" : "Active days · declared"
                            textRole: ShellText.Supporting
                        }
                    }
                    Row {
                        width: parent.width
                        height: 40
                        spacing: Math.max(2, panel.theme.spacing1 / 2)
                        Repeater {
                            id: quietDays
                            model: [
                                {
                                    title: "Every day",
                                    days: 127
                                },
                                {
                                    title: "Weekdays",
                                    days: 62
                                },
                                {
                                    title: "Weekends",
                                    days: 65
                                }
                            ]
                            delegate: ShellChoice {
                                required property int index
                                required property var modelData
                                width: (panel.width - Math.max(2, panel.theme.spacing1 / 2) * 2) / 3
                                height: 40
                                runtime: panel.runtime
                                theme: panel.theme
                                motion: panel.motion
                                title: modelData.title
                                shortcut: panel.runtime.shellChoiceHint(index + alertPauses.count)
                                compact: true
                                horizontalCompact: true
                                choices: quietDays
                                choiceIndex: index
                                active: panel.notifications.quietDays === modelData.days
                                onActivated: panel.notifications.setQuietPreference("days", modelData.days)
                            }
                        }
                    }
                }
                ShellSection {
                    runtime: panel.runtime
                    theme: panel.theme
                    title: "Delivery and history"
                    emphasized: true
                    Row {
                        width: parent.width
                        spacing: panel.theme.spacing2
                        ShellText {
                            width: Math.max(1, parent.width - presentationSwitch.width - parent.spacing * 2)
                            anchors.verticalCenter: parent.verticalCenter
                            runtime: panel.runtime
                            theme: panel.theme
                            text: "Presentation mode"
                            textRole: ShellText.Action
                            wrapMode: Text.WordWrap
                        }
                        ShellAction {
                            id: presentationSwitch
                            width: implicitWidth
                            height: implicitHeight
                            runtime: panel.runtime
                            theme: panel.theme
                            motion: panel.motion
                            compact: true
                            iconOnly: true
                            switchControl: true
                            title: (active ? "Disable " : "Enable ") + "presentation mode"
                            active: panel.notifications.presentation
                            enabled: true
                            shortcut: panel.runtime.shellHint("SettingsDetail.presentation")
                            onActivated: panel.notifications.togglePresentation()
                        }
                    }
                    Row {
                        width: parent.width
                        spacing: panel.theme.spacing2
                        ShellText {
                            width: Math.max(1, parent.width - historySwitch.width - parent.spacing * 2)
                            anchors.verticalCenter: parent.verticalCenter
                            runtime: panel.runtime
                            theme: panel.theme
                            text: "Save notification history"
                            textRole: ShellText.Action
                            wrapMode: Text.WordWrap
                        }
                        ShellAction {
                            id: historySwitch
                            width: implicitWidth
                            height: implicitHeight
                            runtime: panel.runtime
                            theme: panel.theme
                            motion: panel.motion
                            compact: true
                            iconOnly: true
                            switchControl: true
                            title: (active ? "Disable " : "Enable ") + "save notification history"
                            active: panel.notifications.historyEnabled
                            enabled: true
                            shortcut: panel.runtime.shellHint("SettingsDetail.history")
                            onActivated: panel.notifications.toggleHistory()
                        }
                    }
                }
            }

            KeyHintStrip {
                visible: panel.parameters.length > 0
                width: parent.width
                runtime: panel.runtime
                theme: panel.theme
                hints: [
                    {
                        shortcut: panel.runtime.shellHint("SettingsDetail.select"),
                        label: "Select parameter"
                    }
                ]
            }
        }
    }
}
