pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Hyprland
import Quickshell.Io
import "DesktopIcons.js" as DesktopIcons

FocusScope {
    id: content

    required property MediaState media
    required property LyricsState lyrics
    required property SpectrumState spectrum
    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion
    required property AppearancePreferences appearance

    property bool engaged: false
    property bool returnToControls: false
    readonly property string backActionLabel: returnToControls ? "Back to Controls" : "Close"
    property bool helpOpen: false
    readonly property string visualizerMode: appearance.spectrumPresentation("mediaVisualizerMode")
    readonly property bool lyricsVisible: appearance.mediaLyricsVisible
    // Quiet audio is an empty state, not a layout change. Reuse the spectrum
    // canvas and display a hint only after sustained silence.
    readonly property bool waitingForAudio: engaged && media.available && media.playing && visualizerMode !== "off" && !lyricsVisible && !spectrum.hasEnergy
    property bool noAudioSignal: false
    onWaitingForAudioChanged: {
        if (!waitingForAudio)
            noAudioSignal = false;
    }
    Timer {
        interval: 1600
        running: content.waitingForAudio
        onTriggered: content.noAudioSignal = content.waitingForAudio
    }
    readonly property real actionRowHeight: theme.minActionTarget
    property bool scrubbing: false
    property real scrubFraction: 0
    readonly property var helpBindings: [
        {
            key: content.runtime.shellHint("MediaTransport.play"),
            action: media.playing ? "Pause playback" : "Play"
        },
        {
            key: [content.runtime.shellHint("MediaTransport.back"), content.runtime.shellHint("MediaTransport.forward")].join(" / ") + " · " + [content.runtime.shellHint("MediaTransport.backArrow"), content.runtime.shellHint("MediaTransport.forwardArrow")].join(" / "),
            action: "Seek " + media.seekSeconds + " seconds"
        },
        {
            key: [content.runtime.shellHint("MediaContent.shorter"), content.runtime.shellHint("MediaContent.longer")].join(" / "),
            action: "Seek interval · " + media.seekSeconds + "s"
        },
        {
            key: [content.runtime.shellHint("MediaTransport.previous"), content.runtime.shellHint("MediaTransport.next")].join(" / "),
            action: "Previous / next track"
        },
        {
            key: content.runtime.shellHint("MediaContent.visualizer"),
            action: "Switch visualizer"
        },
        {
            key: content.runtime.shellHint("MediaContent.lyrics"),
            action: "Show synchronized lyrics"
        },
        {
            key: content.runtime.shellHint("MediaContent.shuffle"),
            action: media.shuffleAvailable ? "Toggle shuffle" : "Shuffle unsupported by player"
        },
        {
            key: content.runtime.shellHint("MediaContent.repeat"),
            action: media.repeatAvailable ? "Cycle repeat Off / All / One" : "Repeat unsupported by player"
        },
        {
            key: content.runtime.shellHint("MediaContent.player"),
            action: "Cycle connected media players"
        },
        ...(media.canRaise ? [
                {
                    key: content.runtime.shellHint("MediaContent.raise"),
                    action: "Open current media player"
                }
            ] : []), ...(media.rateAvailable ? [
                {
                    key: [content.runtime.shellHint("MediaContent.rateDown"), content.runtime.shellHint("MediaContent.rateUp")].join(" / "),
                    action: "Adjust selected player's playback speed"
                }
            ] : []),
        {
            key: content.runtime.shellHint("MediaContent.close"),
            action: content.returnToControls ? "Back to Controls" : "Close now playing"
        }
    ]

    signal helpScrollRequested(int steps)
    signal closeRequested
    signal playerWindowActivated

    implicitWidth: 920
    // Keep every action reachable without paging away from its controls on
    // 768p/compact screens; larger viewports retain the immersive spectrum.
    // Responsive layout is chosen from the host's fixed space budget, not
    // this page's animated height. Reading the page's own height makes its
    // natural size change midway through the hub's opening morph.
    required property real availablePageHeight
    readonly property bool compactHeight: availablePageHeight < 760
    implicitHeight: Math.max(header.y + header.height, mediaActions.y + mediaActions.implicitHeight) + theme.spacing4
    // The outer hub cannot begin an opening morph against a partially
    // constructed page. Its geometry owner waits for every action row and
    // optional visualiser to expose a real destination.
    readonly property bool geometryReady: fullTransport.layoutDestinationHeight > 0 && mediaModes.destination.height > 0 && mediaDisplayActions.destination.height > 0 && mediaPreferenceActions.destination.height > 0 && (!spectrumSlot.desired || spectrumSlot.implicitHeight > 0)
    // Derive a destination from natural geometry only. Subtracting painted
    // heights from implicitHeight can sample different QML binding passes and
    // make the outer silhouette shrink, then grow again after opening.
    readonly property real spectrumDestinationHeight: spectrumSlot.desired ? spectrumSlot.implicitHeight + (compactHeight ? theme.spacing3 : theme.spacing5) * 2 : theme.spacing3
    readonly property real transportDestinationHeight: progressTrack.implicitHeight + timeReadback.implicitHeight + fullTransport.layoutDestinationHeight + mediaModes.destination.height + transport.spacing * 2 + transportButtons.spacing
    readonly property real actionDestinationHeight: mediaDisplayActions.destination.height + mediaPreferenceActions.destination.height + mediaActions.spacing
    readonly property real layoutDestinationHeight: header.y + header.height + spectrumDestinationHeight + transportDestinationHeight + theme.spacing2 + actionDestinationHeight + theme.spacing4
    focus: engaged

    onEngagedChanged: {
        if (engaged) {
            forceActiveFocus();
            Qt.callLater(() => {
                if (content.engaged)
                    content.forceActiveFocus();
            });
        } else {
            content.motion.endKeyboardAdjustment();
            helpOpen = false;
            scrubbing = false;
        }
    }

    Timer {
        interval: 250
        repeat: true
        running: content.engaged && content.media.playing && content.media.available
        onTriggered: content.media.refreshPosition()
    }

    function openPlayer(): void {
        if (!media.canRaise || playerWindowLookup.running)
            return;
        playerWindowLookup.command = [runtime.mediaPlayerWindow, media.player.dbusName];
        playerWindowLookup.running = true;
    }

    function activatePlayerWindow(address: string): bool {
        const window = Hyprland.toplevels.values.find(toplevel => toplevel && toplevel.lastIpcObject && toplevel.lastIpcObject.address === address);
        if (!window || !window.wayland)
            return false;
        playerWindowActivated();
        window.wayland.activate();
        return true;
    }

    StdioCollector {
        id: playerWindowOutput
    }

    Process {
        id: playerWindowLookup
        stdout: playerWindowOutput
        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0 && content.activatePlayerWindow(playerWindowOutput.text.trim()))
                return;
            content.media.raisePlayer();
        }
    }

    function toggleVisualizer(): void {
        appearance.toggleMediaVisualizer();
    }

    function navigateBack(): void {
        if (helpOpen)
            helpOpen = false;
        else
            closeRequested();
    }

    function toggleLyrics(): void {
        appearance.toggleMediaLyrics();
    }

    function displayedPosition(): real {
        if (scrubbing && media.length > 0)
            return media.length * scrubFraction;
        return media.position;
    }

    function formatTime(seconds: real): string {
        if (!isFinite(seconds) || seconds < 0)
            return "--:--";
        const whole = Math.floor(seconds);
        const minutes = Math.floor(whole / 60);
        const remainder = whole % 60;
        return minutes + ":" + String(remainder).padStart(2, "0");
    }

    Item {
        anchors.fill: parent

        ShellSurface {
            id: mediaCanvas
            anchors {
                top: parent.top
                left: parent.left
                right: parent.right
            }
            // Album information and the visualiser are one media canvas.
            // Keep its geometry behind both sections rather than stacking
            // separately coloured, rounded cards.
            height: spectrumSlot.y + spectrumSlot.height + content.theme.spacing4
            theme: content.theme
            motion: content.motion
            surfaceLayer: ShellSurface.Group
            cornerRadius: content.theme.radiusLarge
            luminous: true
            luminousColor: content.theme.roleColor("media")
            // Signal-driven light is scoped to the existing visible spectrum;
            // a disconnected player never creates a decorative polling loop.
            lightIntensity: content.media.playing && content.spectrum.active ? 1 + Math.min(0.65, content.spectrum.rms * 1.5) : 1
            // The host owns backdrop blur; its media canvas only adds a soft
            // role tint. Do not stack another opaque glass pane on top.
            fillOpacity: content.theme.shellGlassEnabled ? content.theme.glassOpacity * 0.4 : 1
            fillColor: content.theme.blend(content.theme.groupBase, content.theme.roleColor("media"), content.media.playing ? 0.07 : content.media.available ? 0.04 : 0.015)
        }

        Row {
            id: header
            anchors {
                top: parent.top
                left: parent.left
                right: parent.right
            }
            anchors {
                topMargin: content.theme.spacing4
                leftMargin: content.theme.spacing4
                rightMargin: content.theme.spacing4
            }
            spacing: content.theme.spacing4

            ShellSurface {
                width: content.compactHeight ? 120 : 168
                height: width
                theme: content.theme
                motion: content.motion
                surfaceLayer: ShellSurface.Group
                cornerRadius: theme.radiusLarge
                clipContentToShape: true

                Image {
                    anchors.fill: parent
                    anchors.margins: 0
                    source: content.media.artUrl
                    asynchronous: true
                    cache: true
                    fillMode: Image.PreserveAspectCrop
                    visible: content.media.artUrl.length > 0
                }

                Text {
                    anchors.centerIn: parent
                    visible: content.media.artUrl.length === 0
                    text: "♫"
                    color: content.theme.roleColor("media")
                    font.family: content.runtime.fontSans
                    font.pixelSize: content.theme.fontSize(48)
                }
            }

            Item {
                width: header.width - (content.compactHeight ? 120 : 168) - header.spacing
                height: Math.max(content.compactHeight ? 120 : 168, trackIdentity.implicitHeight + content.theme.spacing3 * 2, resetPreferredAction.height + content.theme.spacing3 * 2)

                Column {
                    id: trackIdentity
                    anchors {
                        left: parent.left
                        right: parent.right
                        verticalCenter: parent.verticalCenter
                    }
                    spacing: content.theme.spacing2

                    MarqueeText {
                        width: Math.max(1, parent.width - (trackIdentity.y < resetPreferredAction.height ? resetPreferredAction.width + content.theme.spacing2 : 0))
                        text: content.media.available ? content.media.title : "Nothing playing"
                        color: content.theme.textStrong
                        font.family: content.runtime.fontSans
                        font.pixelSize: content.theme.fontSize(content.compactHeight ? 26 : 34)
                        font.weight: Font.DemiBold
                    }

                    MarqueeText {
                        width: parent.width
                        visible: content.media.available
                        text: content.media.artist || content.media.identity
                        color: content.theme.textMuted
                        font.family: content.runtime.fontSans
                        font.pixelSize: content.theme.fontSize(content.compactHeight ? 15 : 17)
                    }

                    MarqueeText {
                        width: parent.width
                        visible: content.media.album.length > 0
                        text: content.media.album
                        color: content.theme.textMuted
                        opacity: 0.82
                        font.family: content.runtime.fontSans
                        font.pixelSize: content.theme.fontSize(content.compactHeight ? 12 : 14)
                    }
                }

                ShellUtilityAction {
                    id: resetPreferredAction
                    anchors.right: parent.right
                    anchors.top: parent.top
                    runtime: content.runtime
                    theme: content.theme
                    motion: content.motion
                    animateLayout: true
                    title: "Restore default player"
                    icon: DesktopIcons.actionGlyph("reset")
                    shortcut: content.runtime.shellHint("MediaContent.preferReset")
                    enabled: content.media.appearance.hasOverride("mediaPreferredPlayer")
                    onActivated: content.media.resetPreferredPlayer()
                }
            }
        }

        Column {
            id: spectrumSlot
            readonly property bool desired: content.visualizerMode !== "off" || content.lyricsVisible
            visible: desired || opacity > 0.01
            opacity: desired ? 1 : 0
            Behavior on opacity {
                Anim {
                    motion: content.motion
                    type: Anim.DefaultEffects
                }
            }
            height: visible ? implicitHeight : 0
            Behavior on height {
                enabled: !content.motion.navigationPreparing
                Anim {
                    motion: content.motion
                    type: Anim.DefaultSpatial
                }
            }
            anchors {
                top: header.bottom
                left: parent.left
                right: parent.right
                topMargin: spectrumSlot.visible ? (content.compactHeight ? content.theme.spacing3 : content.theme.spacing5) : 0
            }
            spacing: 0

            Item {
                // All spectrum modes stay within the space below track
                // metadata. Lyrics layer over that shared area.
                width: parent.width
                // Let the spectrum use the area between artwork and the
                // controls. The mode buttons now follow playback directly,
                // so unused bottom padding becomes visualiser height.
                height: Math.max(115, content.theme.fontSize(170))
                clip: true

                SpectrumVisualizer {
                    anchors {
                        top: parent.top
                        right: parent.right
                        bottom: frequencyLabels.visible ? frequencyLabels.top : parent.bottom
                        left: parent.left
                        topMargin: theme.spacing3
                        rightMargin: theme.spacing3
                        bottomMargin: theme.spacing3
                        leftMargin: theme.spacing3
                    }
                    visible: content.visualizerMode !== "off"
                    enabled: content.engaged
                    spectrum: content.spectrum
                    theme: content.theme
                    motion: content.motion
                    surfaceKey: "mediaVisualizerMode"
                    drivesDemand: content.media.playing
                }

                ShellText {
                    anchors.centerIn: parent
                    z: 1
                    runtime: content.runtime
                    theme: content.theme
                    textRole: ShellText.Supporting
                    text: !content.media.playing ? "Playback paused" : content.spectrum.connected ? "No audio signal" : "Waiting for audio"
                    visible: opacity > 0.01 || content.noAudioSignal || content.media.available && !content.media.playing && content.visualizerMode !== "off" && !content.lyricsVisible
                    opacity: !content.lyricsVisible && content.visualizerMode !== "off" && (content.noAudioSignal || content.media.available && !content.media.playing) ? 1 : 0
                    Behavior on opacity {
                        Anim {
                            motion: content.motion
                            type: Anim.DefaultEffects
                        }
                    }
                }

                MediaLyrics {
                    anchors.fill: parent
                    lyrics: content.lyrics
                    runtime: content.runtime
                    theme: content.theme
                    motion: content.motion
                    // Retain the lyric model until its exit opacity reaches zero.
                    active: content.engaged && (content.lyricsVisible || opacity > 0.01) && content.media.available
                    visible: content.lyricsVisible && content.media.available || opacity > 0.01
                    opacity: content.lyricsVisible && content.media.available ? 1 : 0
                    Behavior on opacity {
                        NumberAnimation {
                            duration: content.motion.contentFade
                            easing.type: content.motion.enterType
                            easing.bezierCurve: content.motion.enterCurve
                        }
                    }
                }

                Item {
                    id: frequencyLabels

                    height: 18
                    visible: content.visualizerMode !== "off" && content.visualizerMode !== "radial"
                    z: 1
                    anchors {
                        right: parent.right
                        bottom: parent.bottom
                        left: parent.left
                        rightMargin: content.theme.spacing3
                        bottomMargin: content.theme.spacing1
                        leftMargin: content.theme.spacing3
                    }

                    Repeater {
                        model: [
                            {
                                label: "20",
                                hz: 20
                            },
                            {
                                label: "60",
                                hz: 60
                            },
                            {
                                label: "250",
                                hz: 250
                            },
                            {
                                label: "1K",
                                hz: 1000
                            },
                            {
                                label: "4K",
                                hz: 4000
                            },
                            {
                                label: "20K",
                                hz: 20000
                            }
                        ]

                        delegate: Text {
                            required property var modelData

                            x: Math.max(0, Math.min(frequencyLabels.width - implicitWidth, content.spectrum.frequencyScale.fromFrequency(modelData.hz) * frequencyLabels.width - implicitWidth / 2))
                            text: modelData.label
                            color: content.theme.textMuted
                            opacity: 0.62
                            font.family: content.runtime.fontSans
                            font.pixelSize: content.theme.fontSize(8)
                        }
                    }
                }
            }
        }

        Column {
            id: transport
            anchors {
                top: spectrumSlot.bottom
                left: parent.left
                right: parent.right
                topMargin: spectrumSlot.visible ? (content.compactHeight ? content.theme.spacing3 : content.theme.spacing5) : content.theme.spacing3
            }
            spacing: content.compactHeight ? content.theme.spacing2 : content.theme.spacing3

            ShellSlider {
                id: progressTrack

                width: parent.width
                theme: content.theme
                motion: content.motion
                from: 0
                to: 1
                value: {
                    if (!content.media.available || content.media.length <= 0)
                        return 0;
                    return content.scrubbing ? content.scrubFraction : Math.max(0, Math.min(1, content.media.position / content.media.length));
                }
                enabled: content.media.seekable && content.media.length > 0
                density: ShellSlider.Compact
                accessibleName: "Playback position"

                onInteractionStarted: value => {
                    content.scrubbing = true;
                    content.scrubFraction = value;
                }
                onInteractionUpdated: value => content.scrubFraction = value
                onInteractionFinished: value => {
                    content.scrubFraction = value;
                    const target = content.media.length * value;
                    content.scrubbing = false;
                    content.media.seekTo(target);
                }
                onInteractionCanceled: content.scrubbing = false
            }

            Row {
                id: timeReadback
                width: parent.width

                Text {
                    text: content.formatTime(content.displayedPosition())
                    color: content.theme.textMuted
                    font.family: content.runtime.fontMono
                    font.pixelSize: content.theme.fontSize(10)
                }

                Item {
                    width: parent.width - parent.children[0].width - parent.children[2].width
                    height: 1
                }

                Text {
                    text: content.formatTime(content.media.length)
                    color: content.theme.textMuted
                    font.family: content.runtime.fontMono
                    font.pixelSize: content.theme.fontSize(10)
                }
            }

            Column {
                id: transportButtons
                width: parent.width
                spacing: content.theme.spacing2

                MediaTransport {
                    id: fullTransport
                    width: parent.width
                    runtime: content.runtime
                    theme: content.theme
                    motion: content.motion
                    media: content.media
                    minimumRowHeight: content.actionRowHeight
                }

                CenteredActionFlow {
                    id: mediaModes
                    synchronizedLabels: true
                    showActionNames: content.theme.showActionNames
                    equalWidth: true
                    motion: content.motion
                    minimumRowHeight: content.actionRowHeight
                    width: parent.width
                    spacing: content.theme.spacing2
                    fillWidth: true
                    ShellAction {
                        id: shuffleAction
                        width: mediaModes.actionWidth(shuffleAction)
                        height: mediaModes.rowHeight(shuffleAction)
                        runtime: content.runtime
                        theme: content.theme
                        motion: content.motion
                        compact: true
                        horizontalCompact: true
                        iconOnly: true
                        iconHint: true
                        icon: "󰒝"
                        title: "Shuffle"
                        readback: content.media.shuffled ? "On" : "Off"
                        shortcut: content.runtime.shellHint("MediaContent.shuffle")
                        active: content.media.shuffled
                        activeColor: theme.toggleColor
                        enabled: content.media.shuffleAvailable
                        onActivated: content.media.toggleShuffle()
                    }

                    ShellAction {
                        id: repeatAction
                        width: mediaModes.actionWidth(repeatAction)
                        height: mediaModes.rowHeight(repeatAction)
                        runtime: content.runtime
                        theme: content.theme
                        motion: content.motion
                        compact: true
                        horizontalCompact: true
                        iconOnly: true
                        iconHint: true
                        icon: content.media.repeatState === 1 ? "󰑘" : "󰑖"
                        title: "Repeat"
                        readback: content.media.repeatLabel
                        shortcut: content.runtime.shellHint("MediaContent.repeat")
                        active: content.media.repeatState !== 0
                        activeColor: theme.toggleColor
                        enabled: content.media.repeatAvailable
                        onActivated: content.media.toggleRepeat()
                    }

                    ShellAction {
                        id: playerAction
                        width: mediaModes.actionWidth(playerAction)
                        height: mediaModes.rowHeight(playerAction)
                        runtime: content.runtime
                        theme: content.theme
                        motion: content.motion
                        compact: true
                        horizontalCompact: true

                        icon: "󰎄"
                        title: "Player"
                        readback: content.media.available ? (content.media.selectedPlayerIndex + 1) + "/" + content.media.playerCount : "Unavailable"
                        shortcut: content.runtime.shellHint("MediaContent.player")
                        active: content.media.playerCount > 1
                        enabled: content.media.playerCount > 1
                        onActivated: content.media.cyclePlayer()
                    }
                }
            }
        }

        Column {
            id: mediaActions
            width: parent.width
            anchors {
                top: transport.bottom
                horizontalCenter: parent.horizontalCenter
                topMargin: content.theme.spacing2
            }
            spacing: content.theme.spacing2
            CenteredActionFlow {
                id: mediaDisplayActions
                synchronizedLabels: true
                showActionNames: content.theme.showActionNames
                weightedWidth: true
                motion: content.motion
                minimumRowHeight: content.actionRowHeight
                width: parent.width
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: content.theme.spacing2
                fillWidth: true

                ShellAction {
                    id: visualizerAction
                    width: mediaDisplayActions.actionWidth(visualizerAction)
                    height: mediaDisplayActions.rowHeight(visualizerAction)
                    runtime: content.runtime
                    theme: content.theme
                    motion: content.motion
                    compact: true
                    horizontalCompact: true

                    icon: DesktopIcons.spectrumGlyph(content.visualizerMode)
                    title: "Visualiser"
                    readback: content.visualizerMode.charAt(0).toUpperCase() + content.visualizerMode.slice(1)
                    shortcut: content.runtime.shellHint("MediaContent.visualizer")
                    active: true
                    onActivated: content.toggleVisualizer()
                }

                ShellAction {
                    id: lyricsAction
                    width: mediaDisplayActions.actionWidth(lyricsAction)
                    height: mediaDisplayActions.rowHeight(lyricsAction)
                    runtime: content.runtime
                    theme: content.theme
                    motion: content.motion
                    compact: true
                    horizontalCompact: true

                    icon: content.lyricsVisible ? "󰨖" : "󰨕"
                    title: "Lyrics"
                    shortcut: content.runtime.shellHint("MediaContent.lyrics")
                    active: content.lyricsVisible
                    activeColor: theme.toggleColor
                    onActivated: content.toggleLyrics()
                }

                ShellStepper {
                    id: seekStepper
                    // Decrease, value and increase share a wider compound tile.
                    property real layoutWeight: 1.5
                    width: mediaDisplayActions.actionWidth(seekStepper)
                    height: mediaDisplayActions.rowHeight(seekStepper)
                    fillAvailableWidth: true
                    runtime: content.runtime
                    theme: content.theme
                    motion: content.motion
                    title: "Seek interval"
                    readback: content.media.seekSeconds + "s"
                    decreaseShortcut: content.runtime.shellHint("MediaContent.shorter")
                    increaseShortcut: content.runtime.shellHint("MediaContent.longer")
                    canDecrease: content.media.canDecreaseSeekInterval
                    canIncrease: content.media.canIncreaseSeekInterval
                    onDecreased: content.media.adjustSeekStep(-1)
                    onIncreased: content.media.adjustSeekStep(1)
                    editable: true
                    editShortcut: content.runtime.shellHint("MediaContent.editSeek")
                    numericValue: content.media.seekSeconds
                    minimum: content.runtime.constraints.appearance.mediaSeekSeconds.min
                    maximum: content.runtime.constraints.appearance.mediaSeekSeconds.max
                    onValueCommitted: seconds => content.appearance.setMediaSeekSeconds(seconds)
                    onEditEnded: content.forceActiveFocus()
                }
            }
            CenteredActionFlow {
                id: mediaPreferenceActions
                synchronizedLabels: true
                showActionNames: content.theme.showActionNames
                weightedWidth: true
                motion: content.motion
                minimumRowHeight: content.actionRowHeight
                width: parent.width
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: content.theme.spacing2
                fillWidth: true
                ShellAction {
                    id: preferredAction
                    width: mediaPreferenceActions.actionWidth(preferredAction)
                    height: mediaPreferenceActions.rowHeight(preferredAction)
                    runtime: content.runtime
                    theme: content.theme
                    motion: content.motion
                    compact: true
                    horizontalCompact: true

                    title: content.media.persistentPreference !== "" ? "Use auto selection" : "Prefer current app"
                    icon: content.media.persistentPreference !== "" ? "󰐄" : "󰐃"
                    shortcut: content.runtime.shellHint("MediaContent.prefer")
                    active: content.media.persistentPreference !== ""
                    activeColor: theme.toggleColor
                    enabled: content.media.available || content.media.persistentPreference !== ""
                    onActivated: content.media.togglePreferredPlayer()
                }
                ShellAction {
                    id: raiseAction
                    enabled: content.media.canRaise && !playerWindowLookup.running
                    width: mediaPreferenceActions.actionWidth(raiseAction)
                    height: mediaPreferenceActions.rowHeight(raiseAction)
                    runtime: content.runtime
                    theme: content.theme
                    motion: content.motion
                    compact: true
                    horizontalCompact: true

                    title: "Open player"
                    icon: DesktopIcons.actionGlyph("open")
                    shortcut: content.runtime.shellHint("MediaContent.raise")
                    onActivated: content.openPlayer()
                }
                ShellStepper {
                    id: speedStepper
                    // Decrease, value and increase share a wider compound tile.
                    property real layoutWeight: 1.5
                    width: mediaPreferenceActions.actionWidth(speedStepper)
                    height: mediaPreferenceActions.rowHeight(speedStepper)
                    fillAvailableWidth: true
                    runtime: content.runtime
                    theme: content.theme
                    motion: content.motion
                    title: "Playback speed"
                    enabled: content.media.rateAvailable
                    readback: content.media.rateAvailable ? content.media.rate.toFixed(2) + "×" : "—"
                    decreaseShortcut: content.runtime.shellHint("MediaContent.rateDown")
                    increaseShortcut: content.runtime.shellHint("MediaContent.rateUp")
                    canDecrease: content.media.rateAvailable && content.media.rate > content.media.player.minRate
                    canIncrease: content.media.rateAvailable && content.media.rate < content.media.player.maxRate
                    onDecreased: content.media.adjustRate(-0.25)
                    onIncreased: content.media.adjustRate(0.25)
                    editable: content.media.rateAvailable
                    editShortcut: content.runtime.shellHint("MediaContent.editRate")
                    numericValue: content.media.rate
                    minimum: content.media.rateAvailable ? content.media.player.minRate : 0.5
                    maximum: content.media.rateAvailable ? content.media.player.maxRate : 2
                    wholeNumber: false
                    onValueCommitted: next => content.media.setRate(next)
                    onEditEnded: content.forceActiveFocus()
                }
            }
        }
    }

    onActiveFocusChanged: {
        if (!activeFocus && !seekStepper.editing && !speedStepper.editing) {
            content.motion.endKeyboardAdjustment();
            // Deactivating the outgoing Controls page can clear the QML
            // window's focus after Media has already acquired it.
            Qt.callLater(() => {
                const window = content.Window.window;
                if (window && window.active && content.engaged && !content.activeFocus && !seekStepper.editing && !speedStepper.editing)
                    content.forceActiveFocus();
            });
        }
    }

    Keys.onReleased: event => {
        if (!event.isAutoRepeat && content.motion.releaseAdjustmentKey(event.key))
            event.accepted = true;
    }

    Keys.onPressed: event => {
        if (event.isAutoRepeat && event.key === content.runtime.shellKeyCode("media", "Escape")) {
            event.accepted = true;
            return;
        }
        if (!content.engaged || seekStepper.editing || speedStepper.editing)
            return;
        content.motion.noteKeyDown(event.key);
        const helpKey = event.key === content.runtime.shellKeyCode("media", "Question") || (event.key === content.runtime.shellKeyCode("media", "Slash") && (content.runtime.shellModifier("media", "Shift", event.modifiers)));

        if (content.helpOpen) {
            if (helpKey || event.key === content.runtime.shellKeyCode("media", "Escape") || event.key === content.runtime.shellKeyCode("media", "Backspace")) {
                content.helpOpen = false;
                event.accepted = true;
            } else if (content.runtime.shellNavigates("media", "down", event.key, "all", event.modifiers)) {
                content.helpScrollRequested(1);
                event.accepted = true;
            } else if (content.runtime.shellNavigates("media", "up", event.key, "all", event.modifiers)) {
                content.helpScrollRequested(-1);
                event.accepted = true;
            } else if (event.key === content.runtime.shellKeyCode("media", "D") || event.key === content.runtime.shellKeyCode("media", "PageDown")) {
                content.helpScrollRequested(4);
                event.accepted = true;
            } else if (event.key === content.runtime.shellKeyCode("media", "U") || event.key === content.runtime.shellKeyCode("media", "PageUp")) {
                content.helpScrollRequested(-4);
                event.accepted = true;
            }
            return;
        }

        if (content.runtime.shellMatchesHint("ShellExpansionHost.labels", event.key, event.modifiers)) {
            if (!event.isAutoRepeat)
                content.appearance.toggleLabels();
            event.accepted = true;
        } else if (helpKey) {
            content.helpOpen = true;
            event.accepted = true;
        } else if (content.runtime.shellMatchesHint("MediaContent.close", event.key, event.modifiers)) {
            if (!event.isAutoRepeat)
                content.closeRequested();
            event.accepted = true;
        } else if (content.runtime.shellMatchesHint("MediaTransport.play", event.key, event.modifiers)) {
            fullTransport.triggerAction("play", event.isAutoRepeat);
            event.accepted = true;
        } else if (content.runtime.shellMatchesHint("MediaContent.visualizer", event.key, event.modifiers)) {
            if (!event.isAutoRepeat)
                visualizerAction.trigger();
            event.accepted = true;
        } else if (content.runtime.shellMatchesHint("MediaContent.lyrics", event.key, event.modifiers)) {
            if (!event.isAutoRepeat)
                lyricsAction.trigger();
            event.accepted = true;
        } else if (content.runtime.shellMatchesHint("MediaContent.shuffle", event.key, event.modifiers)) {
            if (!event.isAutoRepeat)
                shuffleAction.trigger();
            event.accepted = true;
        } else if (content.runtime.shellMatchesHint("MediaContent.repeat", event.key, event.modifiers)) {
            if (!event.isAutoRepeat)
                repeatAction.trigger();
            event.accepted = true;
        } else if (content.runtime.shellMatchesHint("MediaContent.prefer", event.key, event.modifiers)) {
            if (!event.isAutoRepeat)
                preferredAction.trigger();
            event.accepted = true;
        } else if (content.runtime.shellMatchesHint("MediaContent.preferReset", event.key, event.modifiers)) {
            if (!event.isAutoRepeat)
                resetPreferredAction.trigger();
            event.accepted = true;
        } else if (content.runtime.shellMatchesHint("MediaContent.editSeek", event.key, event.modifiers)) {
            if (!event.isAutoRepeat)
                seekStepper.beginEdit();
            event.accepted = true;
        } else if (content.runtime.shellMatchesHint("MediaContent.editRate", event.key, event.modifiers)) {
            if (!event.isAutoRepeat && content.media.rateAvailable)
                speedStepper.beginEdit();
            event.accepted = true;
        } else if (content.runtime.shellMatchesHint("MediaContent.rateDown", event.key, event.modifiers)) {
            if (!event.isAutoRepeat && content.media.rateAvailable)
                speedStepper.decrease();
            event.accepted = true;
        } else if (content.runtime.shellMatchesHint("MediaContent.rateUp", event.key, event.modifiers)) {
            if (!event.isAutoRepeat && content.media.rateAvailable)
                speedStepper.increase();
            event.accepted = true;
        } else if (content.media.canRaise && content.runtime.shellMatchesHint("MediaContent.raise", event.key, event.modifiers)) {
            if (!event.isAutoRepeat)
                raiseAction.trigger();
            event.accepted = true;
        } else if (content.runtime.shellMatchesHint("MediaContent.player", event.key, event.modifiers)) {
            if (!event.isAutoRepeat)
                playerAction.trigger();
            event.accepted = true;
        } else if (content.runtime.shellMatchesHint("MediaContent.shorter", event.key, event.modifiers)) {
            seekStepper.decrease();
            event.accepted = true;
        } else if (content.runtime.shellMatchesHint("MediaContent.longer", event.key, event.modifiers)) {
            seekStepper.increase();
            event.accepted = true;
        } else if (content.runtime.shellMatchesHint("MediaTransport.back", event.key, event.modifiers) || content.runtime.shellMatchesHint("MediaTransport.backArrow", event.key, event.modifiers)) {
            progressTrack.beginKeyboardAdjustment();
            fullTransport.triggerAction("back", event.isAutoRepeat);
            event.accepted = true;
        } else if (content.runtime.shellMatchesHint("MediaTransport.forward", event.key, event.modifiers) || content.runtime.shellMatchesHint("MediaTransport.forwardArrow", event.key, event.modifiers)) {
            progressTrack.beginKeyboardAdjustment();
            fullTransport.triggerAction("forward", event.isAutoRepeat);
            event.accepted = true;
        } else if (content.runtime.shellMatchesHint("MediaTransport.previous", event.key, event.modifiers)) {
            fullTransport.triggerAction("previous", event.isAutoRepeat);
            event.accepted = true;
        } else if (content.runtime.shellMatchesHint("MediaTransport.next", event.key, event.modifiers)) {
            fullTransport.triggerAction("next", event.isAutoRepeat);
            event.accepted = true;
        }
    }
}
