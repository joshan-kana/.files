pragma ComponentBehavior: Bound
import QtQuick
import "DesktopIcons.js" as DesktopIcons

Column {
    id: lyricsDetail

    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion
    required property AppearancePreferences appearance
    required property LyricsState lyrics

    spacing: theme.spacing3
    property bool colorEditorOpen: false
    readonly property bool colorEditing: hexEntry.activeFocus

    function openColorEditor(): void {
        colorEditorOpen = !colorEditorOpen;
        if (colorEditorOpen) {
            hexEntry.text = appearance.lyricsHighlightColor.custom;
            Qt.callLater(() => {
                if (lyricsDetail.colorEditorOpen) {
                    hexEntry.forceActiveFocus();
                    hexEntry.selectAll();
                }
            });
        }
    }

    function closeColorEditor(): void {
        colorEditorOpen = false;
        hexEntry.text = appearance.lyricsHighlightColor.custom;
        hexEntry.focus = false;
    }

    function applyColorEditor(): void {
        if (/^#[0-9A-Fa-f]{6}$/.test(hexEntry.text)) {
            appearance.setLyricsHighlightCustomColor(hexEntry.text);
            closeColorEditor();
        }
    }

    function cycleOption(key: string, choices: var): void {
        const current = choices.indexOf(appearance[key]);
        appearance.setLyricsChoice(key, choices[(current + 1) % choices.length]);
    }

    function cancelNested(): bool {
        if (colorEditorOpen) {
            closeColorEditor();
            return true;
        }
        return sources.closePicker();
    }

    function handleKey(key: int, modifiers: int, autoRepeat: bool): bool {
        if (colorEditorOpen)
            return !hexEntry.activeFocus;
        if (sources.handleKey(key, modifiers, autoRepeat))
            return true;
        const actions = [["LyricsDetail.online", onlineToggle], ["LyricsDetail.onlineReset", onlineReset], ["LyricsDetail.refresh", refreshAction], ["LyricsDetail.highlightMode", highlightAction], ["LyricsDetail.colorMode", colorModeAction], ["LyricsDetail.pickColor", pickColorAction], ["LyricsDetail.resetColor", colorResetAction], ["LyricsDetail.position", positionAction], ["LyricsDetail.alignment", alignmentAction], ["LyricsDetail.translation", translationAction], ["LyricsDetail.romanization", romanizationAction], ["LyricsDetail.background", backgroundAction], ["LyricsDetail.duet", duetAction]];
        const action = actions.find(([id, button]) => runtime.shellMatchesHint(id, key, modifiers));
        if (action) {
            if (!autoRepeat)
                action[1].trigger();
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
                    title: "Online lyrics"
                    Accessible.name: lyricsDetail.appearance.lyricsOnlineEnabled ? "Disable online lyrics" : "Enable online lyrics"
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

        Row {
            width: parent.width
            spacing: lyricsDetail.theme.spacing2

            ShellAction {
                id: colorModeAction
                width: parent.width - pickColorAction.width - colorResetAction.width - parent.spacing * (pickColorAction.visible ? 2 : 1)
                height: implicitHeight
                runtime: lyricsDetail.runtime
                theme: lyricsDetail.theme
                motion: lyricsDetail.motion
                compact: true
                title: "Lyric colour · " + ({
                        neutral: "Neutral",
                        theme: "Theme",
                        custom: "Custom"
                    })[lyricsDetail.appearance.lyricsHighlightColor.mode]
                subtitle: "Neutral, theme accent or chosen colour"
                shortcut: lyricsDetail.runtime.shellHint("LyricsDetail.colorMode")
                onActivated: {
                    const modes = lyricsDetail.runtime.constraints.appearance.lyricsHighlightColorMode.values;
                    const index = modes.indexOf(lyricsDetail.appearance.lyricsHighlightColor.mode);
                    const next = modes[(index + 1) % modes.length];
                    lyricsDetail.appearance.setLyricsHighlightColorMode(next);
                    if (next === "custom" && !lyricsDetail.colorEditorOpen)
                        lyricsDetail.openColorEditor();
                    else if (next !== "custom" && lyricsDetail.colorEditorOpen)
                        lyricsDetail.closeColorEditor();
                }
            }

            ShellAction {
                id: pickColorAction
                visible: lyricsDetail.appearance.lyricsHighlightColor.mode === "custom"
                width: visible ? Math.max(lyricsDetail.theme.fontSize(135), parent.width * 0.32) : 0
                height: implicitHeight
                runtime: lyricsDetail.runtime
                theme: lyricsDetail.theme
                motion: lyricsDetail.motion
                compact: true
                title: lyricsDetail.appearance.lyricsHighlightColor.custom
                subtitle: "Choose highlight colour"
                activeColor: Qt.color(lyricsDetail.appearance.lyricsHighlightColor.custom)
                active: true
                shortcut: lyricsDetail.runtime.shellHint("LyricsDetail.pickColor")
                onActivated: lyricsDetail.openColorEditor()
            }

            ShellUtilityAction {
                id: colorResetAction
                runtime: lyricsDetail.runtime
                theme: lyricsDetail.theme
                motion: lyricsDetail.motion
                icon: DesktopIcons.actionGlyph("reset")
                title: "Restore declared lyric highlight colour"
                shortcut: lyricsDetail.runtime.shellHint("LyricsDetail.resetColor")
                enabled: lyricsDetail.appearance.hasOverride("lyricsHighlightColor")
                onActivated: {
                    lyricsDetail.appearance.clearOverride("lyricsHighlightColor");
                    lyricsDetail.closeColorEditor();
                }
            }
        }

        ShellSurface {
            visible: lyricsDetail.appearance.lyricsHighlightColor.mode === "custom" && lyricsDetail.colorEditorOpen
            width: parent.width
            height: visible ? hexRow.implicitHeight + lyricsDetail.theme.spacing3 * 2 : 0
            theme: lyricsDetail.theme
            motion: lyricsDetail.motion
            surfaceLayer: ShellSurface.Group

            Row {
                id: hexRow
                x: lyricsDetail.theme.spacing3
                y: lyricsDetail.theme.spacing3
                width: Math.max(1, parent.width - lyricsDetail.theme.spacing3 * 2)
                spacing: lyricsDetail.theme.spacing2

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: lyricsDetail.theme.minActionTarget
                    height: width
                    radius: lyricsDetail.theme.radiusMedium
                    color: /^#[0-9A-Fa-f]{6}$/.test(hexEntry.text) ? Qt.color(hexEntry.text) : lyricsDetail.theme.layer3
                }

                ShellSurface {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(1, parent.width - hexRow.spacing * 3 - lyricsDetail.theme.minActionTarget - colorApply.implicitWidth - colorCancel.implicitWidth)
                    height: lyricsDetail.theme.minActionTarget
                    theme: lyricsDetail.theme
                    motion: lyricsDetail.motion
                    surfaceLayer: ShellSurface.Control
                    selected: hexEntry.activeFocus

                    TextInput {
                        id: hexEntry
                        anchors.centerIn: parent
                        width: Math.max(1, parent.width - lyricsDetail.theme.spacing3 * 2)
                        text: lyricsDetail.appearance.lyricsHighlightColor.custom
                        color: lyricsDetail.theme.textStrong
                        font.family: lyricsDetail.runtime.fontMono
                        font.pixelSize: lyricsDetail.theme.fontSupporting
                        selectByMouse: true
                        Accessible.name: "Custom lyric highlight RGB hex colour"
                        Keys.onReturnPressed: event => {
                            lyricsDetail.applyColorEditor();
                            event.accepted = true;
                        }
                        Keys.onEscapePressed: event => {
                            lyricsDetail.closeColorEditor();
                            event.accepted = true;
                        }
                    }
                }

                ShellAction {
                    id: colorApply
                    runtime: lyricsDetail.runtime
                    theme: lyricsDetail.theme
                    motion: lyricsDetail.motion
                    compact: true
                    horizontalCompact: true
                    title: "Apply"
                    icon: DesktopIcons.actionGlyph("confirm")
                    shortcut: lyricsDetail.runtime.shellHint("LyricsDetail.applyColor")
                    enabled: /^#[0-9A-Fa-f]{6}$/.test(hexEntry.text)
                    onActivated: lyricsDetail.applyColorEditor()
                }

                ShellAction {
                    id: colorCancel
                    runtime: lyricsDetail.runtime
                    theme: lyricsDetail.theme
                    motion: lyricsDetail.motion
                    compact: true
                    horizontalCompact: true
                    title: "Cancel"
                    icon: DesktopIcons.actionGlyph("cancel")
                    shortcut: lyricsDetail.runtime.shellHint("LyricsDetail.cancelColor")
                    onActivated: lyricsDetail.closeColorEditor()
                }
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
                height: languageFlow.cellHeight(translationAction, lyricsDetail.theme.minActionTarget)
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
                height: languageFlow.cellHeight(romanizationAction, lyricsDetail.theme.minActionTarget)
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
                height: languageFlow.cellHeight(backgroundAction, lyricsDetail.theme.minActionTarget)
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
                height: languageFlow.cellHeight(duetAction, lyricsDetail.theme.minActionTarget)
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
    }
}
