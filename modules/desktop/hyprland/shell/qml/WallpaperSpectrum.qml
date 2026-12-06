pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland

// One bottom-layer surface keeps the spectrum above the atmosphere regardless
// of which effect was enabled first. With atmosphere off, allocate only the
// measured linear or radial spectrum bounds rather than the whole screen.
Variants {
    id: visuals

    required property RuntimeConfig runtime
    required property SpectrumState spectrum
    required property Theme theme
    required property AppearancePreferences appearance
    required property MusicReactiveState reactive
    required property LyricsState lyrics
    required property bool locked
    property bool enabled: false
    required property Motion motion

    // ScreenRouter refreshes fullscreen IPC state on compositor events.
    readonly property bool lyricsVisible: appearance.wallpaperLyricsEnabled && lyrics.hasLyrics
    readonly property bool effectWanted: appearance.atmosphereEnabled || enabled || lyricsVisible
    // The compositor surface survives until the actual rendered exit reaches
    // transparency. No guessed timeout competes with Motion's duration.
    property real canvasOpacity: effectWanted ? 1 : 0
    Behavior on canvasOpacity {
        Anim {
            motion: visuals.motion
            type: Anim.DefaultEffects
        }
    }
    readonly property var eligibleScreens: !locked ? Quickshell.screens.filter(screen => (effectWanted || canvasOpacity > 0.01) && !(Hyprland.monitorFor(screen)?.activeWorkspace?.toplevels.values.some(t => t.lastIpcObject.fullscreen > 1) ?? false)) : []
    // Keep the shared analysis alive only until the outgoing bars have faded.
    // Otherwise SpectrumRenderer loses hasEnergy and blanks its geometry in
    // the first frame, even while the layer's opacity is still animating.
    property real captureOpacity: enabled ? 1 : 0
    Behavior on captureOpacity {
        Anim {
            motion: visuals.motion
            type: Anim.DefaultEffects
        }
    }
    // The silent wallpaper still needs audio to discover the first beat, but
    // never behind a locked or exclusively fullscreen output.
    readonly property bool demandEligible: (enabled || captureOpacity > 0.01) && eligibleScreens.length > 0
    readonly property bool lyricsEligible: lyricsVisible && eligibleScreens.length > 0
    model: eligibleScreens

    delegate: Scope {
        id: output
        required property var modelData

        readonly property bool fullWanted: visuals.appearance.atmosphereEnabled || visuals.lyricsVisible
        readonly property bool radialWanted: !fullWanted && visuals.enabled && visuals.spectrum.hasEnergy && visuals.appearance.spectrumPresentation("wallpaperVisualizerMode") === "radial"
        readonly property bool linearWanted: !fullWanted && visuals.enabled && visuals.spectrum.hasEnergy && !radialWanted
        property bool fullExiting: false
        property bool radialExiting: false
        property bool linearExiting: false
        property bool fullSeen: false
        property bool radialSeen: false
        property bool linearSeen: false
        Component.onCompleted: {
            fullSeen = fullWanted;
            radialSeen = radialWanted;
            linearSeen = linearWanted;
        }

        onFullWantedChanged: {
            if (fullWanted) {
                fullSeen = true;
                fullExiting = false;
            } else if (fullSeen && visuals.motion.enabled) {
                fullExiting = true;
            }
        }
        onRadialWantedChanged: {
            if (radialWanted) {
                radialSeen = true;
                radialExiting = false;
            } else if (radialSeen && visuals.motion.enabled) {
                radialExiting = true;
            }
        }
        onLinearWantedChanged: {
            if (linearWanted) {
                linearSeen = true;
                linearExiting = false;
            } else if (linearSeen && visuals.motion.enabled) {
                linearExiting = true;
            }
        }

        // Each Wayland surface has fixed geometry. A change in presentation
        // maps the incoming variant and fades the outgoing one independently.
        LazyLoader {
            active: output.fullWanted || output.fullExiting
            component: EffectWindow {
                screen: output.modelData
                fullCanvas: true
                atmosphereActive: visuals.appearance.atmosphereEnabled
                requested: output.fullWanted
                onExitFinished: output.fullExiting = false
            }
        }
        LazyLoader {
            active: output.linearWanted || output.linearExiting
            component: EffectWindow {
                screen: output.modelData
                atmosphereActive: false
                radialSurface: false
                requested: output.linearWanted
                onExitFinished: output.linearExiting = false
            }
        }
        LazyLoader {
            active: output.radialWanted || output.radialExiting
            component: EffectWindow {
                screen: output.modelData
                atmosphereActive: false
                radialSurface: true
                requested: output.radialWanted
                onExitFinished: output.radialExiting = false
            }
        }
    }

    component EffectWindow: PanelWindow {
        id: wallpaperLayer

        required property bool atmosphereActive
        required property bool requested
        property bool fullCanvas: false
        property bool radialSurface: false
        signal exitFinished
        readonly property bool spectrumActive: visuals.enabled && visuals.spectrum.hasEnergy
        property real surfaceOpacity: requested ? 1 : 0
        property real atmosphereOpacity: atmosphereActive ? 1 : 0
        property real spectrumOpacity: spectrumActive ? 1 : 0
        property real lyricsOpacity: visuals.lyricsVisible ? 1 : 0
        Behavior on surfaceOpacity {
            Anim {
                motion: visuals.motion
                type: Anim.DefaultEffects
            }
        }
        Behavior on atmosphereOpacity {
            Anim {
                motion: visuals.motion
                type: Anim.DefaultEffects
            }
        }
        Behavior on spectrumOpacity {
            Anim {
                motion: visuals.motion
                type: Anim.DefaultEffects
            }
        }
        Behavior on lyricsOpacity {
            Anim {
                motion: visuals.motion
                type: Anim.DefaultEffects
            }
        }
        onSurfaceOpacityChanged: if (!requested && surfaceOpacity <= 0.01)
            exitFinished()
        readonly property bool radialMode: radialSurface
        readonly property int spectrumWidth: Math.max(1, screen ? radialMode ? Math.min(screen.width * 0.92, screen.height * 0.92) : screen.width * 0.88 : 1)
        readonly property int spectrumHeight: Math.max(1, screen ? radialMode ? spectrumWidth : Math.min(screen.height * 0.38, 560) : 1)
        readonly property int spectrumBottom: screen ? radialMode ? Math.max(0, (screen.height - spectrumHeight) / 2) : Math.max(50, screen.height * 0.065) : 0
        visible: true
        focusable: false
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        Rectangle {
            anchors.fill: parent
            visible: wallpaperLayer.fullCanvas && visuals.appearance.atmosphereBackdrop && (wallpaperLayer.atmosphereActive || wallpaperLayer.atmosphereOpacity > 0.01)
            opacity: wallpaperLayer.atmosphereOpacity * wallpaperLayer.surfaceOpacity * visuals.canvasOpacity
            color: visuals.theme.background
        }
        implicitWidth: fullCanvas && screen ? screen.width : spectrumWidth
        implicitHeight: fullCanvas && screen ? screen.height : spectrumHeight

        anchors {
            top: wallpaperLayer.fullCanvas
            bottom: true
            left: true
            right: wallpaperLayer.fullCanvas
        }
        margins {
            bottom: wallpaperLayer.fullCanvas ? 0 : wallpaperLayer.spectrumBottom
            left: wallpaperLayer.fullCanvas || !screen ? 0 : Math.max(0, (screen.width - wallpaperLayer.spectrumWidth) / 2)
        }

        WlrLayershell.namespace: "desktop-shell-wallpaper-spectrum"
        WlrLayershell.layer: WlrLayer.Bottom
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        mask: Region {
            item: Item {
                width: 0
                height: 0
            }
        }

        Loader {
            // A spectrum-only window is intentionally much smaller than the
            // screen. It must never instantiate the fullscreen atmosphere.
            // Lyrics can also keep the full window mapped without atmosphere.
            anchors.fill: parent
            opacity: wallpaperLayer.atmosphereOpacity * wallpaperLayer.surfaceOpacity * visuals.canvasOpacity
            active: wallpaperLayer.fullCanvas && wallpaperLayer.visible && (wallpaperLayer.atmosphereActive || wallpaperLayer.atmosphereOpacity > 0.01)
            sourceComponent: AtmosphereEffect {
                runtime: visuals.runtime
                theme: visuals.theme
                motion: visuals.motion
                mode: visuals.appearance.atmosphereMode
                intensity: visuals.appearance.atmosphereOpacity
                speed: visuals.appearance.atmosphereSpeed
                reactive: visuals.reactive
                audioSync: visuals.appearance.atmosphereAudioEnabled
            }
        }

        Item {
            id: lyricPlacement
            z: 2
            readonly property real safeInset: Math.max(visuals.theme.spacing5, visuals.theme.fontSize(42))
            x: (parent.width - width) / 2
            y: visuals.appearance.lyricsPosition === "top" ? safeInset : visuals.appearance.lyricsPosition === "bottom" ? parent.height - height - safeInset : (parent.height - height) / 2
            width: Math.max(1, parent.width * visuals.appearance.lyricsWidth)
            height: Math.max(1, Math.min(parent.height * visuals.appearance.lyricsHeight, parent.height - safeInset * 2))
            visible: wallpaperLayer.fullCanvas && wallpaperLayer.visible && (visuals.lyricsVisible || wallpaperLayer.lyricsOpacity > 0.01)
            opacity: wallpaperLayer.lyricsOpacity * wallpaperLayer.surfaceOpacity * visuals.canvasOpacity
            Behavior on width {
                Anim {
                    motion: visuals.motion
                }
            }
            Behavior on height {
                Anim {
                    motion: visuals.motion
                }
            }
            Behavior on y {
                Anim {
                    motion: visuals.motion
                }
            }

            Rectangle {
                anchors.fill: parent
                radius: visuals.theme.radiusLarge
                color: visuals.theme.scrimBase
                opacity: visuals.appearance.lyricsBackdropOpacity
                visible: opacity > 0
                Behavior on opacity {
                    Anim {
                        motion: visuals.motion
                        type: Anim.DefaultEffects
                    }
                }
            }

            MediaLyrics {
                anchors.fill: parent
                active: lyricPlacement.visible
                wallpaper: true
                lyrics: visuals.lyrics
                runtime: visuals.runtime
                theme: visuals.theme
                motion: visuals.motion
            }
        }

        SpectrumVisualizer {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.verticalCenter: wallpaperLayer.radialMode ? parent.verticalCenter : undefined
            anchors.bottom: wallpaperLayer.radialMode ? undefined : parent.bottom
            anchors.bottomMargin: wallpaperLayer.fullCanvas && !wallpaperLayer.radialMode ? wallpaperLayer.spectrumBottom : 0
            width: wallpaperLayer.spectrumWidth
            height: wallpaperLayer.spectrumHeight
            visible: wallpaperLayer.spectrumActive || wallpaperLayer.spectrumOpacity > 0.01 || wallpaperLayer.surfaceOpacity > 0.01
            opacity: wallpaperLayer.spectrumOpacity * wallpaperLayer.surfaceOpacity * visuals.canvasOpacity
            spectrum: visuals.spectrum
            theme: visuals.theme
            motion: visuals.motion
            surfaceKey: "wallpaperVisualizerMode"
            drivesDemand: false
            // SpectrumRenderer uses engaged to decide whether it paints. Keep
            // that painted output alive until its fade reaches transparency;
            // drivesDemand is false, so this does not retain audio sampling.
            enabled: wallpaperLayer.visible && (wallpaperLayer.spectrumActive || wallpaperLayer.spectrumOpacity > 0.01)
        }
    }
}
