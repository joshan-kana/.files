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

    function handleKey(key: int, modifiers: int, autoRepeat: bool): bool {
        if (runtime.shellMatchesHint("LyricsDetail.online", key, modifiers)) {
            if (!autoRepeat)
                onlineToggle.trigger();
            return true;
        }
        if (runtime.shellMatchesHint("LyricsDetail.onlineReset", key, modifiers)) {
            if (!autoRepeat && onlineReset.visible)
                onlineReset.trigger();
            return true;
        }
        if (runtime.shellMatchesHint("LyricsDetail.refresh", key, modifiers)) {
            if (!autoRepeat)
                refreshAction.trigger();
            return true;
        }
        if (runtime.shellMatchesHint("LyricsDetail.offsetReset", key, modifiers)) {
            if (!autoRepeat && offsetReset.visible)
                offsetReset.trigger();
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
                text: lyricsDetail.lyrics.status === "loading" ? "Finding lyrics" : lyricsDetail.lyrics.status === "error" ? "Lyrics unavailable" : lyricsDetail.lyrics.status === "unavailable" ? "No matching lyrics" : lyricsDetail.lyrics.status === "ready" ? lyricsDetail.lyrics.source + " · " + ({
                        word: "Word-synced",
                        line: "Line-synced",
                        plain: "Untimed"
                    })[lyricsDetail.lyrics.quality] : "Waiting for music"
                textRole: ShellText.Supporting
                wrapMode: Text.WordWrap
            }
        }
    }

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
                    text: "Finds matching lyrics automatically using song metadata"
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
                width: onlineReset.visible ? onlineReset.implicitWidth : 0
                height: onlineToggle.height

                ShellUtilityAction {
                    id: onlineReset
                    anchors.centerIn: parent
                    visible: lyricsDetail.appearance.hasOverride("lyricsOnlineEnabled")
                    runtime: lyricsDetail.runtime
                    theme: lyricsDetail.theme
                    motion: lyricsDetail.motion
                    icon: DesktopIcons.actionGlyph("reset")
                    title: "Reset online lyrics"
                    shortcut: lyricsDetail.runtime.shellHint("LyricsDetail.onlineReset")
                    onActivated: lyricsDetail.appearance.clearOverride("lyricsOnlineEnabled")
                }
            }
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
                canDecrease: lyricsDetail.lyrics.media.available && lyricsDetail.lyrics.trackOffsetMs > lyricsDetail.runtime.constraints.appearance.lyricsTimingOffsetMs.min
                canIncrease: lyricsDetail.lyrics.media.available && lyricsDetail.lyrics.trackOffsetMs < lyricsDetail.runtime.constraints.appearance.lyricsTimingOffsetMs.max
                onDecreased: lyricsDetail.lyrics.adjustTimingOffset(-1)
                onIncreased: lyricsDetail.lyrics.adjustTimingOffset(1)
            }

            Item {
                id: offsetResetSlot
                anchors.verticalCenter: parent.verticalCenter
                width: offsetReset.visible ? offsetReset.implicitWidth : 0
                height: timing.height

                ShellUtilityAction {
                    id: offsetReset
                    anchors.centerIn: parent
                    visible: lyricsDetail.lyrics.hasTimingOverride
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
            text: "Applies only to this recording"
            textRole: ShellText.Supporting
        }
    }

    ShellAction {
        id: refreshAction
        width: parent.width
        height: implicitHeight
        runtime: lyricsDetail.runtime
        theme: lyricsDetail.theme
        motion: lyricsDetail.motion
        title: "Refresh lyrics"
        icon: DesktopIcons.actionGlyph("refresh")
        shortcut: lyricsDetail.runtime.shellHint("LyricsDetail.refresh")
        horizontalCompact: true
        compact: true
        enabled: lyricsDetail.lyrics.media.available && lyricsDetail.lyrics.status !== "loading"
        onActivated: lyricsDetail.lyrics.retry()
    }
}
