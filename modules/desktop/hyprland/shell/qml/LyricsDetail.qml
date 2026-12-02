pragma ComponentBehavior: Bound
import QtQuick
import "DesktopIcons.js" as DesktopIcons

Column {
    id: detail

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
        height: recordingInfo.implicitHeight + detail.theme.spacing4 * 2
        theme: detail.theme
        motion: detail.motion
        surfaceLayer: ShellSurface.Group

        Column {
            id: recordingInfo
            x: detail.theme.spacing4
            y: detail.theme.spacing4
            width: Math.max(1, parent.width - detail.theme.spacing4 * 2)
            spacing: detail.theme.spacing1

            ShellText {
                width: parent.width
                runtime: detail.runtime
                theme: detail.theme
                text: "Now playing"
                textRole: ShellText.Section
            }

            ShellText {
                width: parent.width
                runtime: detail.runtime
                theme: detail.theme
                text: detail.lyrics.media.available ? detail.lyrics.media.title + " · " + detail.lyrics.media.artist : "No active media player"
                textRole: ShellText.Action
                wrapMode: Text.WordWrap
            }

            ShellText {
                width: parent.width
                runtime: detail.runtime
                theme: detail.theme
                text: detail.lyrics.status === "loading" ? "Finding lyrics" : detail.lyrics.status === "error" ? "Lyrics unavailable" : detail.lyrics.status === "unavailable" ? "No matching lyrics" : detail.lyrics.status === "ready" ? detail.lyrics.source + " · " + ({
                        word: "Word-synced",
                        line: "Line-synced",
                        plain: "Untimed"
                    })[detail.lyrics.quality] : "Waiting for music"
                textRole: ShellText.Supporting
                wrapMode: Text.WordWrap
            }
        }
    }

    ShellSurface {
        width: parent.width
        height: Math.max(onlineRow.implicitHeight + detail.theme.spacing3 * 2, detail.theme.minActionTarget + detail.theme.spacing3)
        theme: detail.theme
        motion: detail.motion
        surfaceLayer: ShellSurface.Group

        Row {
            id: onlineRow
            x: detail.theme.spacing4
            y: (parent.height - height) / 2
            width: Math.max(1, parent.width - detail.theme.spacing4 * 2)
            spacing: detail.theme.spacing2

            Column {
                width: Math.max(1, parent.width - onlineToggle.width - onlineResetSlot.width - parent.spacing * 2)
                anchors.verticalCenter: parent.verticalCenter
                spacing: detail.theme.spacing1

                ShellText {
                    width: parent.width
                    runtime: detail.runtime
                    theme: detail.theme
                    text: "Online lyrics"
                    textRole: ShellText.Action
                }

                ShellText {
                    width: parent.width
                    runtime: detail.runtime
                    theme: detail.theme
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
                runtime: detail.runtime
                theme: detail.theme
                motion: detail.motion
                title: detail.appearance.lyricsOnlineEnabled ? "Disable online lyrics" : "Enable online lyrics"
                shortcut: detail.runtime.shellHint("LyricsDetail.online")
                active: detail.appearance.lyricsOnlineEnabled
                switchControl: true
                iconOnly: true
                compact: true
                onActivated: detail.appearance.toggleLyricsOnline()
            }

            Item {
                id: onlineResetSlot
                anchors.verticalCenter: parent.verticalCenter
                width: onlineReset.visible ? onlineReset.implicitWidth : 0
                height: onlineToggle.height

                ShellUtilityAction {
                    id: onlineReset
                    anchors.centerIn: parent
                    visible: detail.appearance.hasOverride("lyricsOnlineEnabled")
                    runtime: detail.runtime
                    theme: detail.theme
                    motion: detail.motion
                    icon: DesktopIcons.actionGlyph("reset")
                    title: "Reset online lyrics"
                    shortcut: detail.runtime.shellHint("LyricsDetail.onlineReset")
                    onActivated: detail.appearance.clearOverride("lyricsOnlineEnabled")
                }
            }
        }
    }

    ShellSection {
        width: parent.width
        runtime: detail.runtime
        theme: detail.theme
        title: "Timing"

        Row {
            width: parent.width
            spacing: detail.theme.spacing2

            ShellStepper {
                id: timing
                width: Math.max(1, parent.width - offsetResetSlot.width - parent.spacing)
                runtime: detail.runtime
                theme: detail.theme
                motion: detail.motion
                title: "Recording offset"
                readback: (detail.lyrics.trackOffsetMs > 0 ? "+" : "") + detail.lyrics.trackOffsetMs + " ms"
                decreaseShortcut: detail.runtime.shellHint("LyricsDetail.offsetDecrease")
                increaseShortcut: detail.runtime.shellHint("LyricsDetail.offsetIncrease")
                fillAvailableWidth: true
                canDecrease: detail.lyrics.media.available && detail.lyrics.trackOffsetMs > detail.runtime.constraints.appearance.lyricsTimingOffsetMs.min
                canIncrease: detail.lyrics.media.available && detail.lyrics.trackOffsetMs < detail.runtime.constraints.appearance.lyricsTimingOffsetMs.max
                onDecreased: detail.lyrics.adjustTimingOffset(-1)
                onIncreased: detail.lyrics.adjustTimingOffset(1)
            }

            Item {
                id: offsetResetSlot
                anchors.verticalCenter: parent.verticalCenter
                width: offsetReset.visible ? offsetReset.implicitWidth : 0
                height: timing.height

                ShellUtilityAction {
                    id: offsetReset
                    anchors.centerIn: parent
                    visible: detail.lyrics.hasTimingOverride
                    runtime: detail.runtime
                    theme: detail.theme
                    motion: detail.motion
                    icon: DesktopIcons.actionGlyph("reset")
                    title: "Reset recording offset"
                    shortcut: detail.runtime.shellHint("LyricsDetail.offsetReset")
                    onActivated: detail.lyrics.resetTimingOffset()
                }
            }
        }

        ShellText {
            width: parent.width
            runtime: detail.runtime
            theme: detail.theme
            text: "Applies only to this recording"
            textRole: ShellText.Supporting
        }
    }

    ShellAction {
        id: refreshAction
        width: parent.width
        height: implicitHeight
        runtime: detail.runtime
        theme: detail.theme
        motion: detail.motion
        title: "Refresh lyrics"
        icon: DesktopIcons.actionGlyph("refresh")
        shortcut: detail.runtime.shellHint("LyricsDetail.refresh")
        horizontalCompact: true
        compact: true
        enabled: detail.lyrics.media.available && detail.lyrics.status !== "loading"
        onActivated: detail.lyrics.retry()
    }
}
