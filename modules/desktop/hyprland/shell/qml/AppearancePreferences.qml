import QtQuick
import Quickshell
import Quickshell.Hyprland
import "AudioTiming.js" as AudioTiming
import "Lyrics.js" as Lyrics
import Quickshell.Io

// One persistent owner for user-selected visual modes. These are preferences,
// not session activity; the running view reads them rather than holding copies.
QtObject {
    id: appearance
    required property RuntimeConfig runtime

    property PreferenceStore settings: PreferenceStore {
        id: saved
        category: "Appearance"
        defaults: appearance.runtime.appearanceDefaults
        constraints: appearance.runtime.constraints.appearance
        validators: {
            return {
                lyricsTrackOffsets: values => {
                    if (!values || typeof values !== "object" || Array.isArray(values))
                        return false;
                    const bounds = appearance.runtime.constraints.appearance.lyricsTimingOffsetMs;
                    return Object.entries(values).every(([key, offset]) => key.length > 0 && Number.isInteger(offset) && offset >= bounds.min && offset <= bounds.max);
                },
                lyricsPreferredRecords: values => {
                    return values && typeof values === "object" && !Array.isArray(values) && Object.entries(values).every(([key, record]) => key.length > 0 && Number.isSafeInteger(record) && record > 0 && record <= 2147483647);
                },
                lyricsHighlightColor: value => Lyrics.validHighlightColor(value, appearance.runtime.constraints.appearance.lyricsHighlightColorMode.values)
            };
        }
        objectConstraints: {
            const bounds = appearance.runtime.constraints.appearance;
            return {
                atmosphereTuning: bounds.atmosphereMode.values.reduce((result, mode) => {
                    result[mode] = {
                        opacity: bounds.atmosphereOpacity,
                        speed: bounds.atmosphereSpeed
                    };
                    return result;
                }, {}),
                atmosphereReactive: {
                    sensitivity: bounds.musicReactiveSensitivity,
                    attack: bounds.musicReactiveAttack,
                    release: bounds.musicReactiveRelease,
                    smoothing: bounds.musicReactiveSmoothing,
                    emphasis: bounds.musicReactiveEmphasis
                },
                screenEffectTuning: Object.keys(appearance.runtime.appearanceDefaults.screenEffectTuning).reduce((result, mode) => {
                    result[mode] = bounds.screenFxTuning?.[mode] || bounds.screenEffectTuning;
                    return result;
                }, {})
            };
        }
    }

    // The header and detailed presentation controls share one durable
    // preference, inheriting its declared default when no override exists.
    readonly property bool showActionNames: effective("showActionNames")
    signal labelLayoutChanging
    signal labelLayoutChanged
    function toggleLabels(): void {
        setActionNames(!showActionNames);
    }
    function setActionNames(value: bool): void {
        if (showActionNames === value)
            return;
        labelLayoutChanging();
        storeOverride("showActionNames", value);
        labelLayoutChanged();
    }
    function resetActionNames(): void {
        if (!hasOverride("showActionNames"))
            return;
        labelLayoutChanging();
        clearOverride("showActionNames");
        labelLayoutChanged();
    }

    readonly property real textScale: effective("textScale")
    function setTextScale(value: real): void {
        const bounds = runtime.constraints.appearance.textScale;
        if (Number.isFinite(value) && value >= bounds.min && value <= bounds.max)
            storeOverride("textScale", value);
    }

    readonly property real interfaceSpacingPx: effective("interfaceSpacingPx")
    function setInterfaceSpacingPx(value: real): void {
        const bounds = runtime.constraints.appearance.interfaceSpacingPx;
        if (Number.isFinite(value) && value >= bounds.min && value <= bounds.max)
            storeOverride("interfaceSpacingPx", value);
    }

    readonly property bool atmosphereEnabled: effective("atmosphereEnabled")
    readonly property string atmosphereMode: effective("atmosphereMode")
    readonly property string atmospherePresentation: atmosphereEnabled ? atmosphereMode : "off"
    readonly property var atmosphereTuning: effective("atmosphereTuning")

    function atmosphereStyle(mode: string): var {
        const baseline = runtime.appearanceDefaults.atmosphereTuning?.[mode] || {};
        const savedStyle = hasOverride("atmosphereTuning") ? atmosphereTuning?.[mode] : null;
        return {
            opacity: typeof savedStyle?.opacity === "number" ? savedStyle.opacity : baseline.opacity,
            speed: typeof savedStyle?.speed === "number" ? savedStyle.speed : baseline.speed,
            audio: atmosphereAudioEnabled,
            backdrop: atmosphereBackdrop
        };
    }

    readonly property real atmosphereOpacity: atmosphereStyle(atmosphereMode).opacity
    readonly property real atmosphereSpeed: atmosphereStyle(atmosphereMode).speed
    readonly property var atmosphereReactive: Object.assign({}, runtime.appearanceDefaults.atmosphereReactive, effective("atmosphereReactive"))
    function setAtmosphereReactiveParameter(name: string, value: var): void {
        const constraints = {
            sensitivity: "musicReactiveSensitivity",
            attack: "musicReactiveAttack",
            release: "musicReactiveRelease",
            smoothing: "musicReactiveSmoothing",
            emphasis: "musicReactiveEmphasis"
        };
        const option = constraints[name];
        if (!option)
            return;
        const rule = runtime.constraints.appearance[option];
        if (rule.values ? !rule.values.includes(value) : !Number.isFinite(value) || value < rule.min || value > rule.max)
            return;
        storeOverride("atmosphereReactive", Object.assign({}, hasOverride("atmosphereReactive") ? saved.overrides.atmosphereReactive : {}, {
            [name]: value
        }));
    }

    function atmosphereReactiveParameterOverridden(name: string): bool {
        return hasOverride("atmosphereReactive") && Object.prototype.hasOwnProperty.call(saved.overrides.atmosphereReactive, name);
    }

    function resetAtmosphereReactiveParameter(name: string): void {
        if (!atmosphereReactiveParameterOverridden(name))
            return;
        const updated = Object.assign({}, saved.overrides.atmosphereReactive);
        delete updated[name];
        if (Object.keys(updated).length > 0)
            storeOverride("atmosphereReactive", updated);
        else
            clearOverride("atmosphereReactive");
    }

    function atmosphereParameterOverridden(mode: string, name: string): bool {
        return hasOverride("atmosphereTuning") && Object.prototype.hasOwnProperty.call(saved.overrides.atmosphereTuning?.[mode] || {}, name);
    }

    readonly property bool atmosphereAudioEnabled: effective("atmosphereAudioEnabled")
    readonly property bool atmosphereBackdrop: effective("atmosphereBackdrop")

    function setAtmosphereParameter(mode: string, parameter: string, value: var): void {
        if (!runtime.constraints.appearance.atmosphereMode.values.includes(mode))
            return;
        const limits = parameter === "opacity" ? runtime.constraints.appearance.atmosphereOpacity : parameter === "speed" ? runtime.constraints.appearance.atmosphereSpeed : null;
        if (limits && (!Number.isFinite(value) || value < limits.min || value > limits.max))
            return;
        if (!limits)
            return;
        const explicit = hasOverride("atmosphereTuning") ? atmosphereTuning : {};
        const updated = Object.assign({}, explicit, {
            [mode]: Object.assign({}, explicit[mode] || {}, {
                [parameter]: value
            })
        });
        storeOverride("atmosphereTuning", updated);
    }

    function resetAtmosphere(mode: string): void {
        if (!runtime.constraints.appearance.atmosphereMode.values.includes(mode))
            return;
        const explicit = hasOverride("atmosphereTuning") ? atmosphereTuning : {};
        const updated = Object.assign({}, explicit);
        delete updated[mode];
        if (Object.keys(updated).length > 0)
            storeOverride("atmosphereTuning", updated);
        else
            clearOverride("atmosphereTuning");
    }

    function setAtmospherePresentation(mode: string): void {
        if (mode === "off") {
            storeOverride("atmosphereEnabled", false);
            return;
        }
        if (!runtime.constraints.appearance.atmosphereMode.values.includes(mode))
            return;
        if (Object.prototype.hasOwnProperty.call(sceneValues, "atmosphereEnabled")) {
            sceneValues = Object.assign({}, sceneValues, {
                atmosphereMode: mode,
                atmosphereEnabled: true
            });
        } else {
            saved.setMany({
                atmosphereMode: mode,
                atmosphereEnabled: true
            });
        }
    }

    function selectAtmosphere(mode: string): void {
        if (!runtime.constraints.appearance.atmosphereMode.values.includes(mode))
            return;
        storeOverride("atmosphereMode", mode);
    }

    function resetAtmosphereParameter(mode: string, parameter: string): void {
        if (!runtime.constraints.appearance.atmosphereMode.values.includes(mode))
            return;
        const explicit = hasOverride("atmosphereTuning") ? atmosphereTuning : {};
        const selected = Object.assign({}, explicit[mode] || {});
        delete selected[parameter];
        const next = Object.assign({}, explicit);
        if (Object.keys(selected).length > 0)
            next[mode] = selected;
        else
            delete next[mode];
        if (Object.keys(next).length > 0)
            storeOverride("atmosphereTuning", next);
        else
            clearOverride("atmosphereTuning");
    }

    function toggleAtmosphere(mode: string): void {
        if (atmosphereEnabled && atmosphereMode === mode)
            setAtmospherePresentation("off");
        else
            setAtmospherePresentation(mode);
    }

    function toggleAtmosphereAudio(): void {
        storeOverride("atmosphereAudioEnabled", !atmosphereAudioEnabled);
    }

    function toggleAtmosphereBackdrop(): void {
        storeOverride("atmosphereBackdrop", !atmosphereBackdrop);
    }

    readonly property bool wallpaperSpectrumEnabled: effective("wallpaperSpectrumEnabled")
    readonly property string wallpaperResizeMode: effective("wallpaperResizeMode")
    readonly property string wallpaperTargetOutput: effective("wallpaperTargetOutput")
    readonly property bool musicReactiveEnabled: effective("musicReactiveEnabled")
    readonly property real musicReactiveSensitivity: effective("musicReactiveSensitivity")
    readonly property real musicReactiveAttack: effective("musicReactiveAttack")
    readonly property real musicReactiveRelease: effective("musicReactiveRelease")
    readonly property real musicReactiveSmoothing: effective("musicReactiveSmoothing")
    readonly property real musicReactiveIntensity: effective("musicReactiveIntensity")
    readonly property string musicReactiveEmphasis: effective("musicReactiveEmphasis")
    readonly property real spectrumSensitivity: effective("spectrumSensitivity")
    readonly property real spectrumAttack: effective("spectrumAttack")
    readonly property real spectrumRelease: effective("spectrumRelease")
    readonly property real spectrumDensity: effective("spectrumDensity")
    // The wallpaper is the reference surface for the shared density control.
    // Compact visualisers scale the same factor against their local base.
    readonly property int wallpaperSpectrumBaseDensity: 64
    readonly property real spectrumOpacity: effective("spectrumOpacity")
    readonly property var spectrumSurfaces: runtime.constraints.appearance.spectrumSurfaces
    readonly property var spectrumParameters: [
        {
            key: "spectrumSensitivity",
            title: "Sensitivity",
            description: "Signal amplitude",
            step: 5
        },
        {
            key: "spectrumAttack",
            title: "Attack time",
            description: "Higher-frequency rise; bass responds faster",
            step: 5
        },
        {
            key: "spectrumRelease",
            title: "Release time",
            description: "Higher-frequency fall; bass settles faster",
            step: 5
        },
        {
            key: "spectrumDensity",
            title: "Density",
            description: "Target wallpaper bars; other visualisers scale proportionally",
            step: 5
        },
        {
            key: "spectrumOpacity",
            title: "Opacity",
            description: "",
            step: 5
        }
    ].map(entry => {
        const opacity = entry.key === "spectrumOpacity";
        const density = entry.key === "spectrumDensity";
        const rate = entry.key === "spectrumAttack" ? AudioTiming.spectrumHighAttackRate : entry.key === "spectrumRelease" ? AudioTiming.spectrumHighReleaseRate : 0;
        const bounds = runtime.constraints.appearance[entry.key];
        return Object.assign({}, entry, {
            minimum: rate > 0 ? AudioTiming.milliseconds(rate, bounds.max) : bounds.min * (opacity ? 100 : density ? wallpaperSpectrumBaseDensity : 1),
            maximum: rate > 0 ? AudioTiming.milliseconds(rate, bounds.min) : bounds.max * (opacity ? 100 : density ? wallpaperSpectrumBaseDensity : 1),
            step: rate > 0 ? 1 : density ? 4 : opacity ? 5 : 0.05,
            scale: density ? wallpaperSpectrumBaseDensity : opacity ? 100 : 1,
            suffix: rate > 0 ? " ms" : density ? " bars" : opacity ? "%" : "×"
        });
    })
    function spectrumMode(key: string): string {
        return effective(key);
    }
    function spectrumEnabled(key: string): bool {
        const surface = spectrumSurfaces.find(entry => entry.key === key);
        return !!surface && !!effective(surface.enabledKey);
    }

    function spectrumPresentation(key: string): string {
        return spectrumEnabled(key) ? spectrumMode(key) : "off";
    }

    function setSpectrumPresentation(key: string, mode: string): void {
        const surface = spectrumSurfaces.find(entry => entry.key === key);
        if (!surface)
            return;
        if (mode === "off") {
            storeOverride(surface.enabledKey, false);
            return;
        }
        if (!runtime.constraints.appearance[key].values.includes(mode))
            return;
        if (Object.prototype.hasOwnProperty.call(sceneValues, surface.enabledKey)) {
            storeOverride(key, mode);
            storeOverride(surface.enabledKey, true);
        } else {
            saved.setMany({
                [key]: mode,
                [surface.enabledKey]: true
            });
        }
    }

    function spectrumPresentationOverridden(key: string): bool {
        const surface = spectrumSurfaces.find(entry => entry.key === key);
        return !!surface && (hasOverride(key) || hasOverride(surface.enabledKey));
    }

    function resetSpectrumPresentation(key: string): void {
        const surface = spectrumSurfaces.find(entry => entry.key === key);
        if (!surface)
            return;
        clearOverride(surface.key);
        clearOverride(surface.enabledKey);
    }

    function toggleSpectrumMode(key: string): void {
        if (!spectrumSurfaces.some(surface => surface.key === key))
            return;
        const values = runtime.constraints.appearance[key].values;
        const choices = ["off", ...values];
        setSpectrumPresentation(key, choices[(choices.indexOf(spectrumPresentation(key)) + 1) % choices.length]);
    }
    readonly property var reactiveParameters: [
        {
            key: "musicReactiveSensitivity",
            title: "Sensitivity",
            description: "Response to quiet audio",
            minimum: runtime.constraints.appearance.musicReactiveSensitivity.min,
            maximum: runtime.constraints.appearance.musicReactiveSensitivity.max,
            step: 0.05,
            suffix: "×"
        },
        {
            key: "musicReactiveAttack",
            title: "Attack time",
            description: "Beat-pulse rise in milliseconds",
            minimum: AudioTiming.milliseconds(AudioTiming.beatAttackRate, runtime.constraints.appearance.musicReactiveAttack.max),
            maximum: AudioTiming.milliseconds(AudioTiming.beatAttackRate, runtime.constraints.appearance.musicReactiveAttack.min),
            step: 1,
            suffix: " ms"
        },
        {
            key: "musicReactiveRelease",
            title: "Release time",
            description: "Beat-pulse decay in milliseconds",
            minimum: AudioTiming.milliseconds(AudioTiming.beatReleaseRate, runtime.constraints.appearance.musicReactiveRelease.max),
            maximum: AudioTiming.milliseconds(AudioTiming.beatReleaseRate, runtime.constraints.appearance.musicReactiveRelease.min),
            step: 5,
            suffix: " ms"
        },
        {
            key: "musicReactiveSmoothing",
            title: "Smoothing",
            description: "Smooth the sustained envelope",
            minimum: runtime.constraints.appearance.musicReactiveSmoothing.min * 100,
            maximum: runtime.constraints.appearance.musicReactiveSmoothing.max * 100,
            step: 5,
            scale: 100,
            suffix: "%"
        },
        {
            key: "musicReactiveIntensity",
            title: "Tint intensity",
            description: "Colour intensity",
            minimum: runtime.constraints.appearance.musicReactiveIntensity.min,
            maximum: runtime.constraints.appearance.musicReactiveIntensity.max,
            step: 0.05,
            suffix: "×"
        }
    ]
    readonly property var musicReactiveParameterKeys: reactiveParameters.map(parameter => parameter.key).concat(["musicReactiveEmphasis"])
    readonly property var reactivePresets: ({
            Subtle: {
                musicReactiveSensitivity: 0.75,
                musicReactiveAttack: 0.8,
                musicReactiveRelease: 1.3,
                musicReactiveSmoothing: 0.5,
                musicReactiveIntensity: 0.65,
                musicReactiveEmphasis: "balanced"
            },
            Default: null,
            Energetic: {
                musicReactiveSensitivity: 1.6,
                musicReactiveAttack: 1.6,
                musicReactiveRelease: 0.75,
                musicReactiveSmoothing: 0.2,
                musicReactiveIntensity: 1.5,
                musicReactiveEmphasis: "bass"
            }
        })
    readonly property var reactivePresetNames: presetNames(reactivePresets, musicReactiveParameterKeys)
    readonly property string musicReactivePreset: selectedPreset(reactivePresets, musicReactiveParameterKeys)
    readonly property int barIslandHeight: effective("barIslandHeight")
    readonly property int frameThickness: effective("frameThickness")
    function setGeometryPreference(key: string, value: real): void {
        const bounds = ["barIslandHeight", "frameThickness"].includes(key);
        if (bounds && Number.isFinite(value)) {
            storeOverride(key, Math.round(runtime.bounded("appearance", key, value)));
        }
    }
    readonly property bool barVisible: effective("barVisible")
    readonly property bool frameVisible: effective("frameVisible")
    readonly property bool windowTransparencyEnabled: effective("windowTransparencyEnabled")
    readonly property bool shellGlassEnabled: effective("shellGlassEnabled")
    readonly property real windowOpacity: effective("windowOpacity")
    readonly property real glassOpacity: effective("glassOpacity")
    readonly property bool blurEnabled: effective("blurEnabled")
    readonly property int blurSize: effective("blurSize")
    readonly property var vhsParameterKeys: ["vhsIntensity", "vhsTracking", "vhsChroma", "vhsNoise", "vhsScanlines", "vhsSpeed", "vhsDropouts"]
    readonly property var vhsPresets: ({
            Subtle: {
                vhsIntensity: 0.25,
                vhsTracking: 0.15,
                vhsChroma: 0.25,
                vhsNoise: 0.10,
                vhsScanlines: 0.15,
                vhsSpeed: 0.8,
                vhsDropouts: 0.0
            },
            Analog: {
                vhsIntensity: 0.55,
                vhsTracking: 0.45,
                vhsChroma: 0.55,
                vhsNoise: 0.3,
                vhsScanlines: 0.4,
                vhsSpeed: 1.0,
                vhsDropouts: 0.1
            },
            Degraded: {
                vhsIntensity: 0.85,
                vhsTracking: 0.8,
                vhsChroma: 0.8,
                vhsNoise: 0.65,
                vhsScanlines: 0.7,
                vhsSpeed: 1.3,
                vhsDropouts: 0.55
            },
            Default: null
        })
    readonly property var vhsPresetNames: presetNames(vhsPresets, vhsParameterKeys)
    readonly property string vhsPreset: selectedPreset(vhsPresets, vhsParameterKeys)
    property FileView effectSuspension: FileView {
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/desktop-shell/screen-effects-paused-" + Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
        watchChanges: true
        blockLoading: true
        printErrors: false
        onFileChanged: reload()
    }
    readonly property bool screenEffectsSuspended: effectSuspension.text().trim() === "suspended"
    readonly property var screenEffectsEnabled: Object.assign({}, runtime.appearanceDefaults.screenEffectsEnabled, effective("screenEffectsEnabled"))
    property bool spatialMotionEnabled: true
    onSpatialMotionEnabledChanged: applyScreenFx()
    readonly property var screenEffectKinds: runtime.constraints.appearance.screenEffectsEnabled.keys
    readonly property var shaderEffectKinds: screenEffectKinds.filter(mode => !isScreenFx(mode))
    function isScreenFx(mode: string): bool {
        return mode === "shake" || mode === "motionBlur";
    }
    readonly property bool vhsEnabled: screenEffectEnabled("vhs")
    function screenEffectEnabled(mode: string): bool {
        return screenEffectKinds.includes(mode) && screenEffectsEnabled[mode] === true && !screenEffectsSuspended;
    }
    function screenEffectStatus(mode: string): string {
        if (!screenEffectKinds.includes(mode) || screenEffectsEnabled[mode] !== true)
            return "Off";
        if (screenEffectsSuspended || (isScreenFx(mode) && !spatialMotionEnabled))
            return "Suspended";
        if (isScreenFx(mode) && !(mode === "motionBlur" ? motionBlurAvailable : screenFxAvailable))
            return "Unavailable";
        return "On";
    }
    readonly property var screenEffectTuning: effective("screenEffectTuning")

    function screenEffectValues(mode: string): var {
        return Object.assign({}, runtime.appearanceDefaults.screenEffectTuning?.[mode] || {}, screenEffectTuning?.[mode] || {});
    }

    function setScreenEffect(mode: string): void {
        if (!screenEffectKinds.includes(mode))
            return;
        const nextEnabled = !screenEffectsEnabled[mode];
        const enabled = Object.assign({}, hasOverride("screenEffectsEnabled") ? saved.overrides.screenEffectsEnabled : {}, {
            [mode]: nextEnabled
        });
        storeOverride("screenEffectsEnabled", enabled);
        if (isScreenFx(mode))
            screenFxApply.restart();
        else {
            vhsApply.stop();
            applyVhs(!screenEffectsSuspended || nextEnabled);
        }
    }

    function screenEffectEnabledOverridden(mode: string): bool {
        return hasOverride("screenEffectsEnabled") && Object.prototype.hasOwnProperty.call(saved.overrides.screenEffectsEnabled || {}, mode);
    }

    function screenEffectParameterOverridden(mode: string, key: string): bool {
        return hasOverride("screenEffectTuning") && Object.prototype.hasOwnProperty.call(saved.overrides.screenEffectTuning?.[mode] || {}, key);
    }

    function resetScreenEffectEnabled(mode: string): void {
        if (!screenEffectKinds.includes(mode) || !screenEffectEnabledOverridden(mode))
            return;
        const enabled = Object.assign({}, saved.overrides.screenEffectsEnabled);
        delete enabled[mode];
        if (Object.keys(enabled).length > 0)
            storeOverride("screenEffectsEnabled", enabled);
        else
            clearOverride("screenEffectsEnabled");
        if (isScreenFx(mode))
            screenFxApply.restart();
        else {
            vhsApply.stop();
            applyVhs(true);
        }
    }

    function setScreenEffectValue(mode: string, key: string, value: real): void {
        if (!screenEffectKinds.includes(mode) || mode === "vhs")
            return;
        const bounds = (runtime.constraints.appearance.screenFxTuning?.[mode] || runtime.constraints.appearance.screenEffectTuning)[key];
        if (!bounds || !Number.isFinite(value) || value < bounds.min || value > bounds.max)
            return;
        const explicit = hasOverride("screenEffectTuning") ? screenEffectTuning : {};
        const tuning = Object.assign({}, explicit, {
            [mode]: Object.assign({}, explicit[mode] || {}, {
                [key]: Math.round(value * 100) / 100
            })
        });
        storeOverride("screenEffectTuning", tuning);
        if (screenEffectEnabled(mode))
            (isScreenFx(mode) ? screenFxApply : vhsApply).restart();
    }

    function resetScreenEffectParameter(mode: string, key: string): void {
        if (!runtime.appearanceDefaults.screenEffectTuning?.[mode] || !(key in runtime.appearanceDefaults.screenEffectTuning[mode]))
            return;
        const explicit = hasOverride("screenEffectTuning") ? screenEffectTuning : {};
        const tuning = Object.assign({}, explicit);
        const selected = Object.assign({}, explicit[mode] || {});
        delete selected[key];
        if (Object.keys(selected).length > 0)
            tuning[mode] = selected;
        else
            delete tuning[mode];
        if (Object.keys(tuning).length > 0)
            storeOverride("screenEffectTuning", tuning);
        else
            clearOverride("screenEffectTuning");
        if (screenEffectEnabled(mode))
            (isScreenFx(mode) ? screenFxApply : vhsApply).restart();
    }

    function resetScreenEffect(mode: string): void {
        if (!runtime.appearanceDefaults.screenEffectTuning?.[mode])
            return;
        const explicit = hasOverride("screenEffectTuning") ? screenEffectTuning : {};
        const tuning = Object.assign({}, explicit);
        delete tuning[mode];
        if (Object.keys(tuning).length > 0)
            storeOverride("screenEffectTuning", tuning);
        else
            clearOverride("screenEffectTuning");
        if (screenEffectEnabled(mode))
            (isScreenFx(mode) ? screenFxApply : vhsApply).restart();
    }

    function screenEffectPreset(mode: string): string {
        const values = screenEffectValues(mode);
        const defaults = runtime.appearanceDefaults.screenEffectTuning?.[mode];
        if (!defaults)
            return "Custom";
        if (Object.keys(defaults).every(key => Math.abs(values[key] - defaults[key]) < 0.005))
            return "Default";
        if (Object.keys(defaults).every(key => key === "intensity" || Math.abs(values[key] - defaults[key]) < 0.005)) {
            if (Math.abs(values.intensity - 0.25) < 0.005)
                return "Subtle";
            if (Math.abs(values.intensity - 0.9) < 0.005)
                return "Intense";
        }
        return "Custom";
    }

    function applyScreenEffectPreset(mode: string, preset: string): void {
        const defaults = runtime.appearanceDefaults.screenEffectTuning?.[mode];
        if (!defaults || !["Subtle", "Default", "Intense"].includes(preset))
            return;
        if (preset === "Default") {
            resetScreenEffect(mode);
            return;
        }
        const explicit = hasOverride("screenEffectTuning") ? screenEffectTuning : {};
        const tuning = Object.assign({}, explicit, {
            [mode]: {
                intensity: preset === "Subtle" ? 0.25 : 0.9
            }
        });
        storeOverride("screenEffectTuning", tuning);
        if (screenEffectEnabled(mode))
            (isScreenFx(mode) ? screenFxApply : vhsApply).restart();
    }
    readonly property real vhsIntensity: effective("vhsIntensity")
    readonly property real vhsTracking: effective("vhsTracking")
    readonly property real vhsChroma: effective("vhsChroma")
    readonly property real vhsNoise: effective("vhsNoise")
    readonly property real vhsScanlines: effective("vhsScanlines")
    readonly property real vhsSpeed: effective("vhsSpeed")
    readonly property real vhsDropouts: effective("vhsDropouts")
    function hasOverride(key: string): bool {
        return saved.has(key);
    }
    readonly property string mediaVisualizerMode: effective("mediaVisualizerMode")
    readonly property bool wallpaperLyricsEnabled: effective("wallpaperLyricsEnabled")
    readonly property bool lyricsOnlineEnabled: effective("lyricsOnlineEnabled")
    readonly property string lyricsHighlightMode: effective("lyricsHighlightMode")
    readonly property var lyricsHighlightColor: effective("lyricsHighlightColor")
    readonly property real lyricsWordMovement: effective("lyricsWordMovement")
    readonly property real lyricsFontScale: effective("lyricsFontScale")
    readonly property real lyricsLineSpacing: effective("lyricsLineSpacing")
    readonly property int lyricsContextLines: effective("lyricsContextLines")
    readonly property real lyricsWidth: effective("lyricsWidth")
    readonly property real lyricsHeight: effective("lyricsHeight")
    readonly property string lyricsPosition: effective("lyricsPosition")
    readonly property string lyricsAlignment: effective("lyricsAlignment")
    readonly property real lyricsBackdropOpacity: effective("lyricsBackdropOpacity")
    readonly property real lyricsShadowOpacity: effective("lyricsShadowOpacity")
    readonly property real lyricsShadowBlur: effective("lyricsShadowBlur")
    readonly property bool lyricsShowTranslation: effective("lyricsShowTranslation")
    readonly property bool lyricsShowRomanization: effective("lyricsShowRomanization")
    readonly property bool lyricsShowBackgroundVocals: effective("lyricsShowBackgroundVocals")
    readonly property bool lyricsDuetLayout: effective("lyricsDuetLayout")
    readonly property var lyricsPreferredRecords: effective("lyricsPreferredRecords")
    readonly property int lyricsTimingOffsetMs: effective("lyricsTimingOffsetMs")
    readonly property var lyricsTrackOffsets: effective("lyricsTrackOffsets")
    readonly property var lyricsPreferenceKeys: ["wallpaperLyricsEnabled", "lyricsOnlineEnabled", "lyricsHighlightMode", "lyricsHighlightColor", "lyricsWordMovement", "lyricsFontScale", "lyricsLineSpacing", "lyricsContextLines", "lyricsWidth", "lyricsHeight", "lyricsPosition", "lyricsAlignment", "lyricsBackdropOpacity", "lyricsShadowOpacity", "lyricsShadowBlur", "lyricsShowTranslation", "lyricsShowRomanization", "lyricsShowBackgroundVocals", "lyricsDuetLayout", "lyricsPreferredRecords", "lyricsTimingOffsetMs", "lyricsTrackOffsets"]
    readonly property bool lyricsOverridden: lyricsPreferenceKeys.some(key => hasOverride(key))
    readonly property var lyricsParameters: [
        {
            key: "lyricsWordMovement",
            title: "Word lift",
            description: "Vertical motion",
            minimum: runtime.constraints.appearance.lyricsWordMovement.min * 100,
            maximum: runtime.constraints.appearance.lyricsWordMovement.max * 100,
            step: runtime.constraints.appearance.lyricsWordMovement.step * 100,
            scale: 100,
            suffix: "%"
        },
        {
            key: "lyricsFontScale",
            title: "Font size",
            description: "Relative to the shared theme",
            minimum: runtime.constraints.appearance.lyricsFontScale.min * 100,
            maximum: runtime.constraints.appearance.lyricsFontScale.max * 100,
            step: runtime.constraints.appearance.lyricsFontScale.step * 100,
            scale: 100,
            suffix: "%"
        },
        {
            key: "lyricsLineSpacing",
            title: "Line spacing",
            description: "Minimum distance between verses",
            minimum: runtime.constraints.appearance.lyricsLineSpacing.min,
            maximum: runtime.constraints.appearance.lyricsLineSpacing.max,
            step: runtime.constraints.appearance.lyricsLineSpacing.step,
            suffix: "×"
        },
        {
            key: "lyricsContextLines",
            title: "Visible context",
            description: "Lines before and after the active verse",
            minimum: runtime.constraints.appearance.lyricsContextLines.min,
            maximum: runtime.constraints.appearance.lyricsContextLines.max,
            step: runtime.constraints.appearance.lyricsContextLines.step,
            suffix: " lines"
        },
        {
            key: "lyricsWidth",
            title: "Wallpaper width",
            description: "Percentage of the output width",
            minimum: runtime.constraints.appearance.lyricsWidth.min * 100,
            maximum: runtime.constraints.appearance.lyricsWidth.max * 100,
            step: runtime.constraints.appearance.lyricsWidth.step * 100,
            scale: 100,
            suffix: "%"
        },
        {
            key: "lyricsHeight",
            title: "Wallpaper height",
            description: "Percentage of the output height",
            minimum: runtime.constraints.appearance.lyricsHeight.min * 100,
            maximum: runtime.constraints.appearance.lyricsHeight.max * 100,
            step: runtime.constraints.appearance.lyricsHeight.step * 100,
            scale: 100,
            suffix: "%"
        },
        {
            key: "lyricsBackdropOpacity",
            title: "Readability backdrop",
            description: "Translucent surface behind wallpaper lyrics",
            minimum: runtime.constraints.appearance.lyricsBackdropOpacity.min * 100,
            maximum: runtime.constraints.appearance.lyricsBackdropOpacity.max * 100,
            step: runtime.constraints.appearance.lyricsBackdropOpacity.step * 100,
            scale: 100,
            suffix: "%"
        },
        {
            key: "lyricsShadowOpacity",
            title: "Shadow strength",
            description: "Text shadow intensity",
            minimum: runtime.constraints.appearance.lyricsShadowOpacity.min * 100,
            maximum: runtime.constraints.appearance.lyricsShadowOpacity.max * 100,
            step: runtime.constraints.appearance.lyricsShadowOpacity.step * 100,
            scale: 100,
            suffix: "%"
        },
        {
            key: "lyricsShadowBlur",
            title: "Shadow softness",
            description: "Text shadow blur",
            minimum: runtime.constraints.appearance.lyricsShadowBlur.min * 100,
            maximum: runtime.constraints.appearance.lyricsShadowBlur.max * 100,
            step: runtime.constraints.appearance.lyricsShadowBlur.step * 100,
            scale: 100,
            suffix: "%"
        }
    ]
    readonly property bool mediaLyricsVisible: effective("mediaLyricsVisible")
    readonly property var seekIntervals: runtime.constraints.appearance.mediaSeekSeconds.values
    readonly property string mediaPreferredPlayer: effective("mediaPreferredPlayer")
    readonly property int mediaSeekSeconds: effective("mediaSeekSeconds")

    function setMediaPreferredPlayer(identity: string): void {
        storeOverride("mediaPreferredPlayer", identity);
    }

    function resetMediaPreferredPlayer(): void {
        clearOverride("mediaPreferredPlayer");
    }

    // Scene-owned visual switches shadow saved preferences only for this session.
    property var sceneValues: ({})
    function effective(key: string): var {
        return Object.prototype.hasOwnProperty.call(sceneValues, key) ? sceneValues[key] : saved.value(key);
    }

    function setSceneValues(values: var): void {
        const before = [JSON.stringify(screenEffectsEnabled), windowTransparencyEnabled, shellGlassEnabled, blurEnabled];
        const next = {};
        for (const key of Object.keys(values))
            if (saved.valid(key, values[key]))
                next[key] = values[key];
        sceneValues = next;
        if (before[0] !== JSON.stringify(screenEffectsEnabled)) {
            applyVhs();
            applyScreenFx();
        }
        if (before[1] !== windowTransparencyEnabled)
            applyWindowTransparency();
        if (before[2] !== shellGlassEnabled)
            applyShellGlass();
        if (before[3] !== blurEnabled)
            applyBlurSize();
    }

    function storeOverride(key: string, value: var): void {
        if (Object.prototype.hasOwnProperty.call(sceneValues, key))
            sceneValues = Object.assign({}, sceneValues, {
                [key]: value
            });
        else
            saved.set(key, value);
    }

    // Preloaded panels retain their Wayland layers while closed, but an
    // invisible surface must not force compositor blur of the live wallpaper.
    property bool frameGlassExposed: false
    // Connected bar islands use the frame's existing glass backdrop.
    readonly property bool barGlassExposed: barVisible && !frameGlassExposed
    property bool expansionGlassExposed: false
    property bool modalGlassExposed: false
    property bool notificationGlassExposed: false
    property bool osdGlassExposed: false
    property bool resizeGlassExposed: false

    // Connected islands borrow the frame backdrop. Detached bar islands
    // have their own blur, independently of window transparency.
    onBarGlassExposedChanged: applyGlassRule("desktop-shell-shell-glass", "^desktop-shell-bar$", barGlassExposed)
    onFrameGlassExposedChanged: applyGlassRule("desktop-shell-shell-glass-frame", "^desktop-shell-frame$", frameGlassExposed)
    onExpansionGlassExposedChanged: applyGlassRule("desktop-shell-shell-glass-expansion", "^desktop-shell-expansion$", expansionGlassExposed)
    onModalGlassExposedChanged: applyGlassRule("desktop-shell-shell-glass-modal", "^desktop-shell-modal$", modalGlassExposed)
    onNotificationGlassExposedChanged: applyGlassRule("desktop-shell-shell-glass-notification", "^desktop-shell-notification-popup$", notificationGlassExposed)
    onOsdGlassExposedChanged: applyGlassRule("desktop-shell-shell-glass-osd", "^desktop-shell-osd$", osdGlassExposed)
    onResizeGlassExposedChanged: applyGlassRule("desktop-shell-shell-glass-resize", "^desktop-shell-resize-controls$", resizeGlassExposed)

    Component.onCompleted: {
        applyVhs();
        applyScreenFx();
        applyWindowTransparency();
        applyShellGlass();
        applyBlurSize();
    }

    function resetToDeclared(apply = true): void {
        sceneValues = {};
        saved.resetAll();
        windowOpacityApply.stop();
        blurSizeApply.stop();
        vhsApply.stop();
        screenFxApply.stop();
        if (apply) {
            applyVhs();
            applyScreenFx();
            applyWindowTransparency();
            applyShellGlass();
            applyBlurSize();
        }
    }

    function resetOperations(): var {
        const steps = [];
        if (runtime.hyprlandPluginControl)
            steps.push({
                label: "Screen motion",
                command: screenFxCommand()
            });
        if (runtime.vhsControl)
            steps.push({
                label: "VHS",
                command: vhsCommand()
            });
        if (runtime.hyprctl) {
            const opacity = Number((windowTransparencyEnabled ? windowOpacity : 1).toFixed(2));
            steps.push({
                label: "Window opacity",
                command: windowTransparencyCommand(),
                expectedText: "ok"
            }, {
                label: "Compositor blur",
                command: blurCommand(),
                expectedText: "ok"
            });
            for (const rule of glassRules)
                steps.push({
                    label: "Glass " + rule.name,
                    command: glassRuleCommand(rule.name, rule.namespace, rule.exposed),
                    expectedText: "ok"
                });
            for (const option of [
                {
                    name: "decoration:active_opacity",
                    field: "float",
                    value: opacity
                },
                {
                    name: "decoration:inactive_opacity",
                    field: "float",
                    value: opacity
                },
                {
                    name: "decoration:blur:size",
                    field: "int",
                    value: blurSize
                },
                {
                    name: "decoration:blur:enabled",
                    field: "bool",
                    value: blurEnabled
                }
            ])
                steps.push({
                    label: option.name,
                    command: [runtime.hyprctl, "-j", "getoption", option.name],
                    expectedField: option.field,
                    expectedValue: option.value
                });
        }
        return steps;
    }

    function setWallpaperTargetOutput(output: string): void {
        if (output.length === 0 || wallpaperTargetOutput === output)
            return;
        storeOverride("wallpaperTargetOutput", output);
    }

    function toggleWallpaperResizeMode(): void {
        const values = runtime.constraints.appearance.wallpaperResizeMode.values;
        storeOverride("wallpaperResizeMode", values[(values.indexOf(wallpaperResizeMode) + 1) % values.length]);
    }

    function toggleWallpaperSpectrum(): void {
        storeOverride("wallpaperSpectrumEnabled", !wallpaperSpectrumEnabled);
    }

    function toggleMusicReactive(): void {
        storeOverride("musicReactiveEnabled", !musicReactiveEnabled);
    }

    function setVisualParameter(key: string, value: real): void {
        if (!reactiveParameters.some(parameter => parameter.key === key) && !spectrumParameters.some(parameter => parameter.key === key) || !isFinite(value))
            return;
        const precision = key === "spectrumDensity" ? 1000 : 100;
        const next = runtime.bounded("appearance", key, Math.round(value * precision) / precision);
        if (next === effective(key))
            return;
        storeOverride(key, next);
    }

    function setReactiveEmphasis(value: string): void {
        if (!runtime.constraints.appearance.musicReactiveEmphasis.values.includes(value) || musicReactiveEmphasis === value)
            return;
        storeOverride("musicReactiveEmphasis", value);
    }

    function resetReactiveTuning(): void {
        saved.resetMany(musicReactiveParameterKeys);
    }

    function presetNames(presets: var, keys: var): var {
        return Object.keys(presets).filter(name => presets[name] === null || keys.every(key => saved.valid(key, presets[name][key])));
    }

    function selectedPreset(presets: var, keys: var): string {
        if (keys.every(key => !hasOverride(key)))
            return "Default";
        for (const name of presetNames(presets, keys)) {
            if (presets[name] !== null && keys.every(key => {
                const value = effective(key);
                const expected = presets[name][key];
                return typeof expected === "number" ? Math.abs(value - expected) <= 0.005 : value === expected;
            }))
                return name;
        }
        return "Custom";
    }

    function applyReactivePreset(name: string): void {
        if (!reactivePresetNames.includes(name))
            return;
        if (name === "Default")
            resetReactiveTuning();
        else
            saved.setMany(reactivePresets[name]);
    }

    function resetSpectrumTuning(): void {
        const keys = spectrumParameters.map(parameter => parameter.key);
        for (const surface of spectrumSurfaces)
            keys.push(surface.key, surface.enabledKey);
        const nextScene = Object.assign({}, sceneValues);
        for (const key of keys)
            if (Object.prototype.hasOwnProperty.call(nextScene, key))
                nextScene[key] = runtime.appearanceDefaults[key];
        sceneValues = nextScene;
        saved.resetMany(keys);
    }

    function toggleFrame(): void {
        storeOverride("frameVisible", !frameVisible);
    }

    function toggleBar(): void {
        storeOverride("barVisible", !barVisible);
    }

    // The runtime's tool path arrives from a Nix-generated JSON file. On
    // startup it can become available after this component completes; replay
    // the saved preference when that path changes, without polling or sleeps.
    property Connections runtimeChanges: Connections {
        target: appearance.runtime
        function onVhsControlChanged(): void {
            appearance.applyVhs();
        }
        function onHyprlandPluginControlChanged(): void {
            appearance.applyScreenFx();
        }
        function onHyprctlChanged(): void {
            appearance.applyWindowTransparency();
            appearance.applyShellGlass();
            appearance.applyBlurSize();
            appearance.applyScreenFx();
        }
    }

    // A compositor reload replaces runtime layer rules. Reapply the saved
    // preference when Hyprland reports completion, without polling.
    property Connections compositorReload: Connections {
        target: Hyprland
        function onRawEvent(event): void {
            if (event.name === "configreloaded") {
                appearance.applyWindowTransparency();
                appearance.applyShellGlass();
                appearance.applyBlurSize();
                appearance.applyVhs();
                appearance.applyScreenFx();
            }
        }
    }

    // The compositor command is coalesced while dragging, rather than
    // launching a hyprctl process for every pointer-motion event.
    property Timer windowOpacityApply: Timer {
        interval: 65
        repeat: false
        onTriggered: appearance.applyWindowTransparency()
    }

    property Timer blurSizeApply: Timer {
        interval: 75
        repeat: false
        onTriggered: appearance.applyBlurSize()
    }

    property Timer vhsApply: Timer {
        interval: 180
        repeat: false
        onTriggered: appearance.applyVhs()
    }

    property Timer screenFxApply: Timer {
        interval: 65
        repeat: false
        onTriggered: {
            screenFxRetry.stop();
            screenFxRetryCount = 0;
            appearance.applyScreenFx();
        }
    }
    property int screenFxRetryCount: 0
    property Timer screenFxRetry: Timer {
        interval: Math.min(2000, 250 * Math.pow(2, appearance.screenFxRetryCount))
        repeat: false
        onTriggered: {
            if (!appearance.screenFxReady)
                return;
            appearance.screenFxRetryCount++;
            appearance.applyScreenFx();
        }
    }

    property FileView screenFxFailure: FileView {
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/desktop-hyprland-shake-failed-" + Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
        watchChanges: true
        blockLoading: true
        printErrors: false
        onFileChanged: reload()
    }
    property FileView screenFxReadiness: FileView {
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/desktop-hyprland-ready-" + Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
        watchChanges: true
        blockLoading: true
        printErrors: false
        onFileChanged: reload()
    }
    property FileView motionBlurFailure: FileView {
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/desktop-hyprland-blur-failed-" + Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
        watchChanges: true
        blockLoading: true
        printErrors: false
        onFileChanged: reload()
    }
    readonly property bool screenFxReady: screenFxReadiness.text().trim() === "ready"
    readonly property bool screenFxAvailable: screenFxReady && screenFxCommandAvailable && screenFxFailure.text().trim() !== "failed"
    readonly property bool motionBlurAvailable: screenFxReady && screenFxCommandAvailable && motionBlurFailure.text().trim() !== "failed"
    property bool screenFxCommandAvailable: true
    property bool screenFxQueued: false
    property StdioCollector screenFxOutput: StdioCollector {}
    property Process screenFxProcess: Process {
        stdout: appearance.screenFxOutput
        onExited: (exitCode, exitStatus) => {
            const success = exitCode === 0 && appearance.screenFxOutput.text.trim() === "ok";
            appearance.screenFxCommandAvailable = success;
            if (success) {
                appearance.screenFxRetry.stop();
                appearance.screenFxRetryCount = 0;
            } else if (appearance.screenFxReady && appearance.screenFxRetryCount < 3)
                appearance.screenFxRetry.restart();
            if (appearance.screenFxQueued) {
                appearance.screenFxQueued = false;
                appearance.screenFxApply.restart();
            }
        }
    }

    onScreenEffectsSuspendedChanged: applyScreenFx()
    onScreenFxReadyChanged: {
        screenFxRetry.stop();
        screenFxRetryCount = 0;
        if (screenFxReady) {
            screenFxCommandAvailable = true;
            screenFxApply.restart();
        } else {
            screenFxCommandAvailable = false;
        }
    }
    onScreenFxAvailableChanged: {
        if (screenFxCommandAvailable)
            applyScreenFx();
    }

    function screenFxCommand(): var {
        const shake = screenEffectValues("shake");
        const blur = screenEffectValues("motionBlur");
        const commands = [["shake", screenEffectEnabled("shake") && spatialMotionEnabled ? 1 : 0], ["blur", screenEffectEnabled("motionBlur") && spatialMotionEnabled ? 1 : 0], ["strength", shake.strength], ["sensitivity", shake.sensitivity], ["minimumBass", shake.minimumBass], ["decay", shake.decay], ["exposure", blur.exposure]].map(([name, value]) => name + " " + value);
        return [runtime.hyprlandPluginControl, commands.join(";")];
    }

    function applyScreenFx(): void {
        if (!runtime.hyprlandPluginControl.length) {
            screenFxCommandAvailable = false;
            return;
        }
        if (screenFxProcess.running) {
            screenFxQueued = true;
            return;
        }
        screenFxProcess.exec(screenFxCommand());
    }

    function vhsCommand(resume = false): var {
        const tuning = {};
        for (const mode of shaderEffectKinds)
            if (mode !== "vhs")
                tuning[mode] = screenEffectValues(mode);
        tuning.vhs = {};
        for (const key of vhsParameterKeys)
            tuning.vhs[key] = effective(key);
        return [runtime.vhsControl, "apply", JSON.stringify({
                enabled: shaderEffectKinds.reduce((result, mode) => {
                    result[mode] = screenEffectsEnabled[mode] === true;
                    return result;
                }, {}),
                tuning: tuning,
                resume: resume
            })];
    }

    function applyVhs(resume = false): void {
        if (runtime.vhsControl.length > 0)
            Quickshell.execDetached(vhsCommand(resume));
    }

    // A preset changes only VHS parameters; it does not toggle the effect
    // or modify any other appearance preference.
    function applyVhsPreset(name: string): void {
        if (!vhsPresetNames.includes(name))
            return;
        if (name === "Default") {
            saved.resetMany(vhsParameterKeys);
        } else {
            saved.setMany(vhsPresets[name]);
        }

        vhsApply.restart();
    }

    function resetVhs(): void {
        applyVhsPreset("Default");
    }

    function resetVhsParameter(key: string): void {
        if (!vhsParameterKeys.includes(key))
            return;
        clearOverride(key);
        vhsApply.restart();
    }

    function toggleVhs(): void {
        setScreenEffect("vhs");
    }

    function setVhsParameter(key: string, value: real): void {
        if (!["vhsTracking", "vhsChroma", "vhsNoise", "vhsScanlines", "vhsSpeed", "vhsDropouts"].includes(key))
            return;
        const next = Math.round(runtime.bounded("appearance", key, value) * 100) / 100;
        if (next === effective(key))
            return;
        storeOverride(key, next);

        vhsApply.restart();
    }

    function setVhsIntensity(value: real): void {
        const next = Math.round(runtime.bounded("appearance", "vhsIntensity", value) * 100) / 100;
        if (next === vhsIntensity)
            return;
        storeOverride("vhsIntensity", next);

        // Reload after the slider settles to avoid shader recompilation every pointer event.
        vhsApply.restart();
    }

    function blurCommand(): var {
        return [runtime.hyprctl, "eval", "hl.config({ decoration = { blur = { enabled = " + (blurEnabled ? "true" : "false") + ", size = " + blurSize + " } } })"];
    }

    function applyBlurSize(): void {
        if (runtime.hyprctl.length > 0)
            Quickshell.execDetached(blurCommand());
    }

    function clearOverride(key: string): void {
        if (Object.prototype.hasOwnProperty.call(sceneValues, key))
            sceneValues = Object.assign({}, sceneValues, {
                [key]: runtime.appearanceDefaults[key]
            });
        else
            saved.reset(key);
    }

    function toggleBlur(): void {
        const next = !blurEnabled;
        storeOverride("blurEnabled", next);

        applyBlurSize();
    }

    function setBlurSize(value: real): void {
        const next = Math.round(runtime.bounded("appearance", "blurSize", value));
        if (next === blurSize)
            return;
        storeOverride("blurSize", next);

        blurSizeApply.restart();
    }

    function windowTransparencyCommand(): var {
        const opacity = (windowTransparencyEnabled ? windowOpacity : 1).toFixed(2);
        return [runtime.hyprctl, "eval", "hl.config({ decoration = { active_opacity = " + opacity + ", inactive_opacity = " + opacity + " } })"];
    }

    function applyWindowTransparency(): void {
        if (runtime.hyprctl.length > 0)
            Quickshell.execDetached(windowTransparencyCommand());
    }

    function setWindowOpacity(value: real): void {
        const next = Math.round(runtime.bounded("appearance", "windowOpacity", value) * 100) / 100;
        if (next === windowOpacity && windowTransparencyEnabled)
            return;
        storeOverride("windowOpacity", next);
        storeOverride("windowTransparencyEnabled", true);

        windowOpacityApply.restart();
    }

    function setGlassOpacity(value: real): void {
        const next = Math.round(runtime.bounded("appearance", "glassOpacity", value) * 100) / 100;
        if (next === glassOpacity && shellGlassEnabled)
            return;
        const wasEnabled = shellGlassEnabled;
        storeOverride("glassOpacity", next);
        storeOverride("shellGlassEnabled", true);

        // Alpha is a live QML theme binding. Only a newly enabled glass mode
        // needs Hyprland blur rules; dragging never spawns seven processes.
        if (!wasEnabled)
            applyShellGlass();
    }

    function toggleWindowTransparency(): void {
        storeOverride("windowTransparencyEnabled", !windowTransparencyEnabled);

        applyWindowTransparency();
    }

    readonly property var glassRules: [
        {
            name: "desktop-shell-shell-glass",
            namespace: "^desktop-shell-bar$",
            exposed: barGlassExposed
        },
        {
            name: "desktop-shell-shell-glass-frame",
            namespace: "^desktop-shell-frame$",
            exposed: frameGlassExposed
        },
        {
            name: "desktop-shell-shell-glass-expansion",
            namespace: "^desktop-shell-expansion$",
            exposed: expansionGlassExposed
        },
        {
            name: "desktop-shell-shell-glass-modal",
            namespace: "^desktop-shell-modal$",
            exposed: modalGlassExposed
        },
        {
            name: "desktop-shell-shell-glass-notification",
            namespace: "^desktop-shell-notification-popup$",
            exposed: notificationGlassExposed
        },
        {
            name: "desktop-shell-shell-glass-osd",
            namespace: "^desktop-shell-osd$",
            exposed: osdGlassExposed
        },
        {
            name: "desktop-shell-shell-glass-resize",
            namespace: "^desktop-shell-resize-controls$",
            exposed: resizeGlassExposed
        },
    ]

    function glassRuleCommand(name: string, namespace: string, exposed: bool): var {
        const enabled = shellGlassEnabled && exposed ? "true" : "false";
        // Sample application windows as well as bottom/background layers.
        return [runtime.hyprctl, "eval", "hl.layer_rule({name = \"" + name + "\", match = {namespace = \"" + namespace + "\"}, blur = true, xray = false, ignore_alpha = 0.08, enabled = " + enabled + "})"];
    }

    function applyGlassRule(name: string, namespace: string, exposed: bool): void {
        if (runtime.hyprctl.length > 0)
            Quickshell.execDetached(glassRuleCommand(name, namespace, exposed));
    }

    function applyShellGlass(): void {
        // Only visible layers need backdrop blur.
        for (const rule of glassRules)
            applyGlassRule(rule.name, rule.namespace, rule.exposed);
    }

    function toggleShellGlass(): void {
        storeOverride("shellGlassEnabled", !shellGlassEnabled);

        applyShellGlass();
    }

    function setMediaSeekSeconds(seconds: int): void {
        const range = runtime.constraints.appearance.mediaSeekSeconds;
        if (Number.isSafeInteger(seconds) && seconds >= range.min && seconds <= range.max)
            storeOverride("mediaSeekSeconds", seconds);
    }

    function adjustMediaSeek(direction: int): void {
        const sorted = seekIntervals;
        const candidates = sorted.filter(value => direction < 0 ? value < mediaSeekSeconds : value > mediaSeekSeconds);
        if (candidates.length)
            setMediaSeekSeconds(direction < 0 ? candidates[candidates.length - 1] : candidates[0]);
    }

    function toggleMediaVisualizer(): void {
        toggleSpectrumMode("mediaVisualizerMode");
    }

    function toggleWallpaperLyrics(): void {
        storeOverride("wallpaperLyricsEnabled", !wallpaperLyricsEnabled);
    }

    function toggleLyricsOnline(): void {
        storeOverride("lyricsOnlineEnabled", !lyricsOnlineEnabled);
    }

    function setLyricsChoice(key: string, value: string): void {
        const allowed = ["lyricsHighlightMode", "lyricsPosition", "lyricsAlignment"];
        if (allowed.includes(key) && runtime.constraints.appearance[key].values.includes(value))
            storeOverride(key, value);
    }

    function setLyricsHighlightColorMode(mode: string): void {
        if (runtime.constraints.appearance.lyricsHighlightColorMode.values.includes(mode))
            storeOverride("lyricsHighlightColor", {
                mode,
                custom: lyricsHighlightColor.custom
            });
    }

    function setLyricsHighlightCustomColor(value: string): void {
        if (Lyrics.validHexColor(value))
            storeOverride("lyricsHighlightColor", {
                mode: "custom",
                custom: value.toUpperCase()
            });
    }

    function toggleLyricsOption(key: string): void {
        const allowed = ["lyricsShowTranslation", "lyricsShowRomanization", "lyricsShowBackgroundVocals", "lyricsDuetLayout"];
        if (allowed.includes(key))
            storeOverride(key, !effective(key));
    }

    function setLyricsParameter(key: string, value: real): void {
        const allowed = ["lyricsWordMovement", "lyricsFontScale", "lyricsLineSpacing", "lyricsContextLines", "lyricsWidth", "lyricsHeight", "lyricsBackdropOpacity", "lyricsShadowOpacity", "lyricsShadowBlur", "lyricsTimingOffsetMs"];
        if (!allowed.includes(key) || !Number.isFinite(value))
            return;
        const bounds = runtime.constraints.appearance[key];
        const next = Math.max(bounds.min, Math.min(bounds.max, value));
        storeOverride(key, key === "lyricsContextLines" || key === "lyricsTimingOffsetMs" ? Math.round(next) : Number(next.toFixed(3)));
    }

    function setLyricsPreferredRecord(recordingKey: string, identifier: int): void {
        if (!recordingKey || !Number.isSafeInteger(identifier) || identifier < 0 || identifier > 2147483647)
            return;
        const next = Object.assign({}, lyricsPreferredRecords);
        if (identifier === 0)
            delete next[recordingKey];
        else
            next[recordingKey] = identifier;
        if (Object.keys(next).length > 0)
            storeOverride("lyricsPreferredRecords", next);
        else
            clearOverride("lyricsPreferredRecords");
    }

    function resetLyricsPreferences(): void {
        saved.resetMany(lyricsPreferenceKeys);
    }

    function setLyricsTrackOffset(recordingKey: string, milliseconds: int): void {
        const bounds = runtime.constraints.appearance.lyricsTimingOffsetMs;
        if (!recordingKey || !Number.isInteger(milliseconds) || milliseconds < bounds.min || milliseconds > bounds.max)
            return;
        const next = Object.assign({}, lyricsTrackOffsets);
        if (milliseconds === 0)
            delete next[recordingKey];
        else
            next[recordingKey] = milliseconds;
        if (Object.keys(next).length > 0)
            storeOverride("lyricsTrackOffsets", next);
        else
            clearOverride("lyricsTrackOffsets");
    }

    function toggleMediaLyrics(): void {
        storeOverride("mediaLyricsVisible", !mediaLyricsVisible);
    }
}
