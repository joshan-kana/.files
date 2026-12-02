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

    readonly property string trackKey: media.available ? JSON.stringify([media.title, media.artist, media.album, media.length, media.lyricsPath]) : ""
    readonly property bool onlineEnabled: appearance.lyricsOnlineEnabled
    readonly property real position: Math.max(0, Math.min(media.length > 0 ? media.length : Infinity, clockPosition + appearance.lyricsTimingOffsetMs / 1000))
    readonly property int currentIndex: quality === "plain" ? -1 : Lyrics.currentIndex(lines, position)
    readonly property bool hasLyrics: status === "ready" && lines.length > 0
    readonly property bool playing: media.playing
    readonly property real playbackRate: media.rateAvailable ? media.rate : 1

    property string status: "idle"
    property string source: ""
    property string quality: ""
    property var lines: []
    property real clockPosition: 0
    property real lastReported: -1
    property int staleReports: 0
    property bool restartPending: false
    property bool refreshPending: false
    property bool restartingForRefresh: false
    property string loadedKey: ""

    function observePosition(reported: real): void {
        if (!Number.isFinite(reported) || reported < 0)
            return;
        const delta = reported - clockPosition;
        const repeated = Math.abs(reported - lastReported) < 0.01;
        lastReported = reported;
        staleReports = playing && repeated ? staleReports + 1 : 0;
        if (playing && staleReports > 1)
            return;
        if (!playing || Math.abs(delta) > 0.8)
            clockPosition = reported;
        else if (Math.abs(delta) > 0.04)
            clockPosition += Math.max(-0.08, Math.min(0.08, delta * 0.25));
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

    onTrackKeyChanged: {
        clockPosition = media.position;
        lastReported = -1;
        staleReports = 0;
        reload();
    }
    onActiveChanged: reload()
    onOnlineEnabledChanged: reload()
    onPlayingChanged: {
        observePosition(media.position);
        lastReported = -1;
        staleReports = 0;
    }
    onRenderingChanged: if (rendering) {
        lastReported = -1;
        staleReports = 0;
        media.refreshPosition();
    }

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

    property Timer positionPoll: Timer {
        interval: 250
        repeat: true
        running: root.rendering && root.active && root.playing && root.media.available && root.media.player.positionSupported
        onTriggered: root.media.refreshPosition()
    }

    property Connections positionUpdates: Connections {
        target: root.media
        function onPositionChanged(): void {
            root.observePosition(root.media.position);
        }
    }

    property FrameAnimation frames: FrameAnimation {
        running: root.rendering && root.active && root.playing && root.hasLyrics && (root.media.length <= 0 || root.clockPosition < root.media.length + 0.5)
        onTriggered: root.clockPosition += Math.max(0, Math.min(0.2, frameTime)) * root.playbackRate
    }
}
