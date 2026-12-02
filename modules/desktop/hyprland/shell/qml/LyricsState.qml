pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import "Lyrics.js" as Lyrics

QtObject {
    id: root

    required property MediaState media
    required property RuntimeConfig runtime
    required property AppearancePreferences appearance
    property bool active: false
    property bool rendering: false

    readonly property string trackKey: media.available ? JSON.stringify([media.player.dbusName, media.title, media.artist, media.album, media.length, media.lyricsPath]) : ""
    readonly property bool onlineEnabled: appearance.lyricsOnlineEnabled
    readonly property string recordingKey: media.available ? Lyrics.recordingKey(media.title, media.artist, media.album, media.length) : ""
    readonly property int trackOffsetMs: Lyrics.trackOffset(appearance.lyricsTrackOffsets, recordingKey)
    readonly property bool hasTimingOverride: Object.prototype.hasOwnProperty.call(appearance.lyricsTrackOffsets, recordingKey)
    readonly property real position: Math.max(0, Math.min(media.length > 0 ? media.length : Infinity, clockPosition + (appearance.lyricsTimingOffsetMs + trackOffsetMs) / 1000))
    readonly property int currentIndex: quality === "plain" ? -1 : Lyrics.currentIndex(lines, position)
    readonly property bool hasLyrics: status === "ready" && lines.length > 0
    readonly property bool playing: media.playing

    property string status: "idle"
    property string source: ""
    property string quality: ""
    property var lines: []
    property real clockPosition: 0
    property bool restartPending: false
    property bool refreshPending: false
    property bool restartingForRefresh: false
    property string loadedKey: ""

    // MPRIS exposes a current, extrapolated position when read. Never
    // integrate a second clock: it would drift during buffering, seeks,
    // frame drops, and player handoffs.
    function syncPosition(): void {
        clockPosition = media.available && media.player.positionSupported ? media.player.position : 0;
    }

    function startLookup(): void {
        if (!active || trackKey.length === 0) {
            status = "idle";
            source = "";
            quality = "";
            lines = [];
            return;
        }
        if (!runtime.lyricsResolver) {
            status = "error";
            return;
        }
        status = "loading";
        source = "";
        quality = "";
        lines = [];
        loadedKey = trackKey;
        resolver.command = [runtime.lyricsResolver, "--title", media.title, "--artist", media.artist, "--album", media.album, "--duration", String(Number.isFinite(media.length) ? media.length : 0), "--local", media.lyricsPath, ...(onlineEnabled ? ["--online"] : []), ...(restartingForRefresh ? ["--refresh"] : [])];
        restartingForRefresh = false;
        resolver.running = true;
    }

    function reload(refresh = false): void {
        refreshPending = refreshPending || refresh;
        if (resolver.running) {
            restartPending = true;
            resolver.running = false;
            return;
        }
        restartingForRefresh = refreshPending;
        refreshPending = false;
        startLookup();
    }

    function retry(): void {
        reload(true);
    }
    function adjustTimingOffset(direction: int): void {
        if (!recordingKey || !direction)
            return;
        const bounds = runtime.constraints.appearance.lyricsTimingOffsetMs;
        const next = Math.max(bounds.min, Math.min(bounds.max, trackOffsetMs + Math.sign(direction) * 100));
        appearance.setLyricsTrackOffset(recordingKey, next);
    }

    function resetTimingOffset(): void {
        appearance.setLyricsTrackOffset(recordingKey, 0);
    }

    onTrackKeyChanged: {
        syncPosition();
        reload();
    }
    onActiveChanged: reload()
    onOnlineEnabledChanged: reload()
    onPlayingChanged: syncPosition()
    onRenderingChanged: if (rendering)
        syncPosition()

    property Process resolver: Process {
        stdout: StdioCollector {
            id: lookupOutput
        }
        onExited: (exitCode, exitStatus) => {
            if (root.restartPending) {
                root.restartPending = false;
                Qt.callLater(() => root.reload());
                return;
            }
            if (!root.active || root.trackKey !== root.loadedKey)
                return;
            if (exitCode !== 0) {
                root.status = "error";
                return;
            }
            try {
                const response = JSON.parse(lookupOutput.text);
                if (!["ready", "unavailable", "error"].includes(response.status) || !Array.isArray(response.lines))
                    throw new Error("Invalid lyrics result");
                root.lines = response.lines;
                root.quality = String(response.quality || "");
                root.source = String(response.source || "");
                root.status = response.status;
            } catch (_) {
                root.status = "error";
            }
        }
    }

    property Connections positionUpdates: Connections {
        target: root.media
        function onPositionChanged(): void {
            // Seeks and explicit MPRIS updates must apply even while paused.
            root.syncPosition();
        }
    }

    property FrameAnimation frames: FrameAnimation {
        running: root.rendering && root.active && root.playing && root.hasLyrics && root.media.available && root.media.player.positionSupported
        onTriggered: root.syncPosition()
    }
}
