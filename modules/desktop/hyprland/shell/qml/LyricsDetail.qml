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

    spacing: theme.spacing2

    ShellText {
        width: parent.width
        runtime: detail.runtime
        theme: detail.theme
        text: "Current recording"
        textRole: ShellText.Section
    }

    ShellText {
        width: parent.width
        runtime: detail.runtime
        theme: detail.theme
        text: detail.lyrics.media.available ? detail.lyrics.media.title + " · " + detail.lyrics.media.artist : "No active media player"
        textRole: ShellText.Supporting
        wrapMode: Text.WordWrap
    }

    ShellText {
        width: parent.width
        runtime: detail.runtime
        theme: detail.theme
        text: detail.lyrics.status === "loading" ? "Looking for matching lyrics" : detail.lyrics.status === "error" ? "Lyrics source unavailable" : detail.lyrics.status === "unavailable" ? "No matching lyrics found" : detail.lyrics.status === "ready" ? detail.lyrics.source + " · " + ({
                word: "Word-synchronized",
                line: "Line-synchronized",
                plain: "Untimed"
            })[detail.lyrics.quality] : "Waiting for music"
        textRole: ShellText.Supporting
        wrapMode: Text.WordWrap
    }

    Row {
        width: parent.width
        spacing: detail.theme.spacing2

        ShellAction {
            id: online
            width: Math.max(1, parent.width - onlineReset.width - parent.spacing)
            height: implicitHeight
            runtime: detail.runtime
            theme: detail.theme
            motion: detail.motion
            title: "Automatic online lyrics"
            active: detail.appearance.lyricsOnlineEnabled
            switchControl: true
            compact: true
            onActivated: detail.appearance.toggleLyricsOnline()
        }

        ShellUtilityAction {
            id: onlineReset
            anchors.verticalCenter: parent.verticalCenter
            visible: detail.appearance.hasOverride("lyricsOnlineEnabled")
            width: visible ? implicitWidth : 0
            height: visible ? implicitHeight : 0
            runtime: detail.runtime
            theme: detail.theme
            motion: detail.motion
            icon: DesktopIcons.actionGlyph("reset")
            title: "Restore declared online lyrics preference"
            onActivated: detail.appearance.clearOverride("lyricsOnlineEnabled")
        }
    }

    ShellText {
        width: parent.width
        runtime: detail.runtime
        theme: detail.theme
        text: "Online searches send the track title, artist and album, never audio. Local and cached lyrics work without a network connection."
        textRole: ShellText.Supporting
        wrapMode: Text.WordWrap
        color: detail.theme.textMuted
    }

    ShellText {
        width: parent.width
        runtime: detail.runtime
        theme: detail.theme
        text: "Synchronization"
        textRole: ShellText.Section
    }

    Row {
        width: parent.width
        spacing: detail.theme.spacing2

        ShellStepper {
            id: timing
            runtime: detail.runtime
            theme: detail.theme
            motion: detail.motion
            title: "Recording offset"
            readback: (detail.lyrics.trackOffsetMs > 0 ? "+" : "") + detail.lyrics.trackOffsetMs + " ms"
            decreaseShortcut: ""
            increaseShortcut: ""
            canDecrease: detail.lyrics.media.available && detail.lyrics.trackOffsetMs > detail.runtime.constraints.appearance.lyricsTimingOffsetMs.min
            canIncrease: detail.lyrics.media.available && detail.lyrics.trackOffsetMs < detail.runtime.constraints.appearance.lyricsTimingOffsetMs.max
            onDecreased: detail.lyrics.adjustTimingOffset(-1)
            onIncreased: detail.lyrics.adjustTimingOffset(1)
        }

        ShellUtilityAction {
            anchors.verticalCenter: parent.verticalCenter
            visible: detail.lyrics.hasTimingOverride
            width: visible ? implicitWidth : 0
            height: visible ? implicitHeight : 0
            runtime: detail.runtime
            theme: detail.theme
            motion: detail.motion
            icon: DesktopIcons.actionGlyph("reset")
            title: "Reset timing for this recording"
            onActivated: detail.lyrics.resetTimingOffset()
        }
    }

    ShellAction {
        width: implicitWidth
        height: implicitHeight
        runtime: detail.runtime
        theme: detail.theme
        motion: detail.motion
        title: "Find lyrics again"
        icon: DesktopIcons.actionGlyph("refresh")
        compact: true
        enabled: detail.lyrics.media.available && detail.lyrics.status !== "loading"
        onActivated: detail.lyrics.retry()
    }
}
