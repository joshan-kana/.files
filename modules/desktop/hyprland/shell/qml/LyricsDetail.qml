pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "DesktopIcons.js" as DesktopIcons

Column {
    id: lyricsDetail

    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion
    required property AppearancePreferences appearance
    required property LyricsState lyrics

    spacing: theme.spacing3
    readonly property bool editing: timing.editing
    signal keyboardRequested

    readonly property var outputChoices: ["all", ...new Set(Quickshell.screens.map(screen => screen.name))]
    readonly property string outputLabel: appearance.lyricsTargetOutput === "all" ? "All outputs" : outputChoices.includes(appearance.lyricsTargetOutput) ? appearance.lyricsTargetOutput : "Unavailable · " + appearance.lyricsTargetOutput

    function cycleOption(key: string, choices: var): void {
        const current = choices.indexOf(appearance[key]);
        appearance.setLyricsChoice(key, choices[(current + 1) % choices.length]);
    }

    function cycleOutput(): void {
        const index = outputChoices.indexOf(appearance.lyricsTargetOutput);
        appearance.setLyricsTargetOutput(outputChoices[(index + 1) % outputChoices.length]);
    }

    function cancelNested(): bool {
        return timing.cancelEdit() || sources.closePicker();
    }

    function handleKey(key: int, modifiers: int, autoRepeat: bool): bool {
        if (timing.editing)
            return false;
        if (sources.handleKey(key, modifiers, autoRepeat))
            return true;
        const actions = [["LyricsDetail.online", onlineToggle], ["LyricsDetail.onlineReset", onlineReset], ["LyricsDetail.refresh", refreshAction], ["LyricsDetail.offsetReset", offsetReset], ["LyricsDetail.highlightMode", highlightAction], ["LyricsDetail.position", positionAction], ["LyricsDetail.alignment", alignmentAction], ["LyricsDetail.translation", translationAction], ["LyricsDetail.romanization", romanizationAction], ["LyricsDetail.background", backgroundAction], ["LyricsDetail.duet", duetAction], ["LyricsDetail.output", outputAction]];
        const action = actions.find(([id, button]) => runtime.shellMatchesHint(id, key, modifiers));
        if (action) {
            if (!autoRepeat)
                action[1].trigger();
            return true;
        }
        if (runtime.shellMatchesHint("LyricsDetail.offsetEdit", key, modifiers)) {
            if (!autoRepeat)
                timing.beginEdit();
            return true;
        }
        if (runtime.shellMatchesHint("LyricsDetail.offsetDecrease", key, modifiers)) {
            timing.decrease();
            return true;
        }
        if (runtime.shellMatchesHint("LyricsDetail.offsetIncrease", key, modifiers)) {
            timing.increase();
            return true;
        }
        return false;
    }

    ShellSurface {
        width: parent.width
        height: recordingInfo.implicitHeight + lyricsDetail.theme.spacing4 * 2
        theme: lyricsDetail.theme
        motion: lyricsDetail.motion
        surfaceLayer: ShellSurface.Group

        Column {
            id: recordingInfo
            x: lyricsDetail.theme.spacing4
            y: lyricsDetail.theme.spacing4
            width: Math.max(1, parent.width - lyricsDetail.theme.spacing4 * 2)
            spacing: lyricsDetail.theme.spacing1

            ShellText {
                width: parent.width
                runtime: lyricsDetail.runtime
                theme: lyricsDetail.theme
                text: "Now playing"
                textRole: ShellText.Section
            }
            ShellText {
                width: parent.width
                runtime: lyricsDetail.runtime
                theme: lyricsDetail.theme
                text: lyricsDetail.lyrics.media.available ? lyricsDetail.lyrics.media.title + " · " + lyricsDetail.lyrics.media.artist : "No active media player"
                textRole: ShellText.Action
                wrapMode: Text.WordWrap
            }
            ShellText {
                width: parent.width
                runtime: lyricsDetail.runtime
                theme: lyricsDetail.theme
                text: lyricsDetail.lyrics.status === "loading" ? "Finding lyrics" : lyricsDetail.lyrics.status === "error" ? "Lyrics lookup failed" : lyricsDetail.lyrics.status === "instrumental" ? "Instrumental recording" : lyricsDetail.lyrics.status === "unavailable" ? "No matching lyrics" : lyricsDetail.lyrics.status === "ready" ? lyricsDetail.lyrics.source + " · " + ({
                        word: "Word-synced",
                        line: "Line-synced",
                        plain: "Untimed"
                    })[lyricsDetail.lyrics.quality] + (lyricsDetail.lyrics.hasSourceOverride ? " · Selected recording" : "") : "Waiting for music"
                textRole: ShellText.Supporting
                wrapMode: Text.WordWrap
            }
        }
    }

    ShellSection {
        width: parent.width
        runtime: lyricsDetail.runtime
        theme: lyricsDetail.theme
        title: "Source"
        actions: [
            ShellUtilityAction {
                id: refreshAction
                runtime: lyricsDetail.runtime
                theme: lyricsDetail.theme
                motion: lyricsDetail.motion
                icon: DesktopIcons.actionGlyph("refresh")
                title: "Refresh lyrics"
                shortcut: lyricsDetail.runtime.shellHint("LyricsDetail.refresh")
                enabled: lyricsDetail.lyrics.media.available && !lyricsDetail.lyrics.busy
                onActivated: lyricsDetail.lyrics.retry()
            }
        ]

        ShellSurface {
            width: parent.width
            height: Math.max(onlineRow.implicitHeight + lyricsDetail.theme.spacing3 * 2, lyricsDetail.theme.minActionTarget + lyricsDetail.theme.spacing3)
            theme: lyricsDetail.theme
            motion: lyricsDetail.motion
            surfaceLayer: ShellSurface.Group

            Row {
                id: onlineRow
                x: lyricsDetail.theme.spacing4
                y: (parent.height - height) / 2
                width: Math.max(1, parent.width - lyricsDetail.theme.spacing4 * 2)
                spacing: lyricsDetail.theme.spacing2

                Column {
                    width: Math.max(1, parent.width - onlineToggle.width - onlineResetSlot.width - parent.spacing * 2)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: lyricsDetail.theme.spacing1
                    ShellText {
                        width: parent.width
                        runtime: lyricsDetail.runtime
                        theme: lyricsDetail.theme
                        text: "Online lyrics"
                        textRole: ShellText.Action
                    }
                    ShellText {
                        width: parent.width
                        runtime: lyricsDetail.runtime
                        theme: lyricsDetail.theme
                        text: "Search using recording metadata; local files take precedence"
                        textRole: ShellText.Supporting
                        wrapMode: Text.WordWrap
                    }
                }
                ShellAction {
                    id: onlineToggle
                    anchors.verticalCenter: parent.verticalCenter
                    width: implicitWidth
                    height: implicitHeight
                    runtime: lyricsDetail.runtime
                    theme: lyricsDetail.theme
                    motion: lyricsDetail.motion
                    title: lyricsDetail.appearance.lyricsOnlineEnabled ? "Disable online lyrics" : "Enable online lyrics"
                    shortcut: lyricsDetail.runtime.shellHint("LyricsDetail.online")
                    active: lyricsDetail.appearance.lyricsOnlineEnabled
                    switchControl: true
                    iconOnly: true
                    compact: true
                    onActivated: lyricsDetail.appearance.toggleLyricsOnline()
                }
                Item {
                    id: onlineResetSlot
                    anchors.verticalCenter: parent.verticalCenter
                    width: onlineReset.implicitWidth
                    height: onlineToggle.height

                    ShellUtilityAction {
                        id: onlineReset
                        anchors.centerIn: parent
                        enabled: lyricsDetail.appearance.hasOverride("lyricsOnlineEnabled")
                        runtime: lyricsDetail.runtime
                        theme: lyricsDetail.theme
                        motion: lyricsDetail.motion
                        icon: DesktopIcons.actionGlyph("reset")
                        title: "Restore default online lyrics"
                        shortcut: lyricsDetail.runtime.shellHint("LyricsDetail.onlineReset")
                        onActivated: lyricsDetail.appearance.clearOverride("lyricsOnlineEnabled")
                    }
                }
            }
        }

        LyricsSources {
            id: sources
            width: parent.width
            runtime: lyricsDetail.runtime
            theme: lyricsDetail.theme
            motion: lyricsDetail.motion
            lyrics: lyricsDetail.lyrics
        }
    }

    ShellSection {
        width: parent.width
        runtime: lyricsDetail.runtime
        theme: lyricsDetail.theme
        title: "Presentation"

        BalancedTileFlow {
            id: modeFlow
            width: parent.width
            spacing: lyricsDetail.theme.spacing2
            textScale: lyricsDetail.appearance.textScale
            itemCount: 3

            ShellAction {
                id: highlightAction
                width: modeFlow.cellWidth(highlightAction)
                height: implicitHeight
                runtime: lyricsDetail.runtime
                theme: lyricsDetail.theme
                motion: lyricsDetail.motion
                compact: true
                title: "Highlight · " + ({
                        word: "Words",
                        line: "Lines",
                        off: "Off"
                    })[lyricsDetail.appearance.lyricsHighlightMode]
                shortcut: lyricsDetail.runtime.shellHint("LyricsDetail.highlightMode")
                onActivated: lyricsDetail.cycleOption("lyricsHighlightMode", ["word", "line", "off"])
            }

            ShellAction {
                id: positionAction
                width: modeFlow.cellWidth(positionAction)
                height: implicitHeight
                runtime: lyricsDetail.runtime
                theme: lyricsDetail.theme
                motion: lyricsDetail.motion
                compact: true
                title: "Placement · " + ({
                        top: "Top",
                        center: "Centre",
                        bottom: "Bottom"
                    })[lyricsDetail.appearance.lyricsPosition]
                shortcut: lyricsDetail.runtime.shellHint("LyricsDetail.position")
                onActivated: lyricsDetail.cycleOption("lyricsPosition", ["top", "center", "bottom"])
            }
            ShellAction {
                id: alignmentAction
                width: modeFlow.cellWidth(alignmentAction)
                height: implicitHeight
                runtime: lyricsDetail.runtime
                theme: lyricsDetail.theme
                motion: lyricsDetail.motion
                compact: true
                title: "Alignment · " + ({
                        left: "Left",
                        center: "Centre",
                        right: "Right"
                    })[lyricsDetail.appearance.lyricsAlignment]
                shortcut: lyricsDetail.runtime.shellHint("LyricsDetail.alignment")
                onActivated: lyricsDetail.cycleOption("lyricsAlignment", ["left", "center", "right"])
            }
        }

        BalancedTileFlow {
            id: languageFlow
            width: parent.width
            spacing: lyricsDetail.theme.spacing2
            textScale: lyricsDetail.appearance.textScale
            itemCount: 4

            ShellAction {
                id: translationAction
                width: languageFlow.cellWidth(translationAction)
                height: implicitHeight
                runtime: lyricsDetail.runtime
                theme: lyricsDetail.theme
                motion: lyricsDetail.motion
                compact: true
                title: "Translations"
                subtitle: "When provided"
                shortcut: lyricsDetail.runtime.shellHint("LyricsDetail.translation")
                active: lyricsDetail.appearance.lyricsShowTranslation
                switchControl: true
                onActivated: lyricsDetail.appearance.toggleLyricsOption("lyricsShowTranslation")
            }
            ShellAction {
                id: romanizationAction
                width: languageFlow.cellWidth(romanizationAction)
                height: implicitHeight
                runtime: lyricsDetail.runtime
                theme: lyricsDetail.theme
                motion: lyricsDetail.motion
                compact: true
                title: "Romanization"
                subtitle: "When provided"
                shortcut: lyricsDetail.runtime.shellHint("LyricsDetail.romanization")
                active: lyricsDetail.appearance.lyricsShowRomanization
                switchControl: true
                onActivated: lyricsDetail.appearance.toggleLyricsOption("lyricsShowRomanization")
            }
            ShellAction {
                id: backgroundAction
                width: languageFlow.cellWidth(backgroundAction)
                height: implicitHeight
                runtime: lyricsDetail.runtime
                theme: lyricsDetail.theme
                motion: lyricsDetail.motion
                compact: true
                title: "Backing vocals"
                subtitle: "Independent timing"
                shortcut: lyricsDetail.runtime.shellHint("LyricsDetail.background")
                active: lyricsDetail.appearance.lyricsShowBackgroundVocals
                switchControl: true
                onActivated: lyricsDetail.appearance.toggleLyricsOption("lyricsShowBackgroundVocals")
            }
            ShellAction {
                id: duetAction
                width: languageFlow.cellWidth(duetAction)
                height: implicitHeight
                runtime: lyricsDetail.runtime
                theme: lyricsDetail.theme
                motion: lyricsDetail.motion
                compact: true
                title: "Duet layout"
                subtitle: "When supported"
                shortcut: lyricsDetail.runtime.shellHint("LyricsDetail.duet")
                active: lyricsDetail.appearance.lyricsDuetLayout
                switchControl: true
                onActivated: lyricsDetail.appearance.toggleLyricsOption("lyricsDuetLayout")
            }
        }

        ShellAction {
            id: outputAction
            width: parent.width
            height: implicitHeight
            runtime: lyricsDetail.runtime
            theme: lyricsDetail.theme
            motion: lyricsDetail.motion
            compact: true
            horizontalCompact: true
            title: "Wallpaper output · " + lyricsDetail.outputLabel
            shortcut: lyricsDetail.runtime.shellHint("LyricsDetail.output")
            onActivated: lyricsDetail.cycleOutput()
        }
    }

    ShellSection {
        width: parent.width
        runtime: lyricsDetail.runtime
        theme: lyricsDetail.theme
        title: "Timing"

        Row {
            width: parent.width
            spacing: lyricsDetail.theme.spacing2

            ShellStepper {
                id: timing
                width: Math.max(1, parent.width - offsetResetSlot.width - parent.spacing)
                runtime: lyricsDetail.runtime
                theme: lyricsDetail.theme
                motion: lyricsDetail.motion
                title: "Recording offset"
                readback: (lyricsDetail.lyrics.trackOffsetMs > 0 ? "+" : "") + lyricsDetail.lyrics.trackOffsetMs + " ms"
                decreaseShortcut: lyricsDetail.runtime.shellHint("LyricsDetail.offsetDecrease")
                increaseShortcut: lyricsDetail.runtime.shellHint("LyricsDetail.offsetIncrease")
                fillAvailableWidth: true
                editable: true
                editShortcut: lyricsDetail.runtime.shellHint("LyricsDetail.offsetEdit")
                numericValue: lyricsDetail.lyrics.trackOffsetMs
                minimum: lyricsDetail.runtime.constraints.appearance.lyricsTimingOffsetMs.min
                maximum: lyricsDetail.runtime.constraints.appearance.lyricsTimingOffsetMs.max
                canDecrease: lyricsDetail.lyrics.media.available && lyricsDetail.lyrics.trackOffsetMs > lyricsDetail.runtime.constraints.appearance.lyricsTimingOffsetMs.min
                canIncrease: lyricsDetail.lyrics.media.available && lyricsDetail.lyrics.trackOffsetMs < lyricsDetail.runtime.constraints.appearance.lyricsTimingOffsetMs.max
                onDecreased: lyricsDetail.lyrics.adjustTimingOffset(-1)
                onIncreased: lyricsDetail.lyrics.adjustTimingOffset(1)
                onValueCommitted: milliseconds => lyricsDetail.appearance.setLyricsTrackOffset(lyricsDetail.lyrics.recordingKey, Math.round(milliseconds))
                onEditEnded: lyricsDetail.keyboardRequested()
            }

            Item {
                id: offsetResetSlot
                anchors.verticalCenter: parent.verticalCenter
                width: offsetReset.implicitWidth
                height: timing.height

                ShellUtilityAction {
                    id: offsetReset
                    anchors.centerIn: parent
                    enabled: lyricsDetail.lyrics.hasTimingOverride
                    runtime: lyricsDetail.runtime
                    theme: lyricsDetail.theme
                    motion: lyricsDetail.motion
                    icon: DesktopIcons.actionGlyph("reset")
                    title: "Reset recording offset"
                    shortcut: lyricsDetail.runtime.shellHint("LyricsDetail.offsetReset")
                    onActivated: lyricsDetail.lyrics.resetTimingOffset()
                }
            }
        }

        ShellText {
            width: parent.width
            runtime: lyricsDetail.runtime
            theme: lyricsDetail.theme
            text: "Recording correction is independent of the global timing offset"
            textRole: ShellText.Supporting
        }
    }
}
