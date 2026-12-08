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
    readonly property int selectedRecordId: Lyrics.selectedRecord(appearance.lyricsPreferredRecords, recordingKey)
    readonly property bool hasSourceOverride: selectedRecordId > 0
    readonly property bool hasTimingOverride: Object.prototype.hasOwnProperty.call(appearance.lyricsTrackOffsets, recordingKey)
    readonly property real position: Math.max(0, Math.min(media.length > 0 ? media.length : Infinity, clockPosition + (appearance.lyricsTimingOffsetMs + trackOffsetMs) / 1000))
    readonly property var displayLines: Lyrics.vocalLines(lines)
    readonly property int currentIndex: quality === "plain" ? -1 : Lyrics.currentIndex(displayLines, position)
    readonly property bool hasLyrics: lines.length > 0 && (status === "ready" || keepPrevious && (status === "loading" || status === "error"))
    readonly property bool canSync: media.available && media.player.positionSupported
    readonly property bool busy: status === "loading" || resolver.running || candidateResolver.running || restartPending
    readonly property bool playing: media.playing

    property string status: "idle"
    property string source: ""
    property string quality: ""
    property var lines: []
    property real clockPosition: 0
    property bool restartPending: false
    property bool refreshPending: false
    property bool restartingForRefresh: false
    property bool keepPrevious: false
    property string loadedKey: ""
    property string candidatesStatus: "idle"
    property var candidates: []
    property string candidateKey: ""

    // The player remains the playback authority. Follow its extrapolated
    // position on each rendered frame, gently correcting coarse MPRIS updates
    // without moving an already highlighted word backwards.
    function syncPosition(reset = false): void {
        const reported = media.available && media.player.positionSupported ? media.player.position : 0;
        clockPosition = reset || !playing ? reported : Lyrics.followPosition(clockPosition, reported, frames.frameTime, media.rate);
    }

    function startLookup(): void {
        if (!active || trackKey.length === 0) {
            status = "idle";
            source = "";
            quality = "";
            lines = [];
            keepPrevious = false;
            return;
        }
        if (!runtime.lyricsResolver) {
            status = "error";
            return;
        }
        keepPrevious = loadedKey === trackKey && lines.length > 0;
        status = "loading";
        if (!keepPrevious) {
            source = "";
            quality = "";
            lines = [];
        }
        loadedKey = trackKey;
        resolver.command = [runtime.lyricsResolver, "--title", media.title, "--artist", media.artist, "--album", media.album, "--duration", String(Number.isFinite(media.length) ? media.length : 0), "--local", media.lyricsPath, ...(onlineEnabled ? ["--online"] : []), ...(selectedRecordId ? ["--record-id", String(selectedRecordId)] : []), ...(restartingForRefresh ? ["--refresh"] : [])];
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

    function searchCandidates(): void {
        if (!active || !onlineEnabled || !media.available || !runtime.lyricsResolver || candidateResolver.running)
            return;
        candidatesStatus = "loading";
        candidates = [];
        candidateKey = trackKey;
        candidateResolver.command = [runtime.lyricsResolver, "--title", media.title, "--artist", media.artist, "--album", media.album, "--duration", String(Number.isFinite(media.length) ? media.length : 0), "--online", "--candidates"];
        candidateResolver.running = true;
    }

    function chooseCandidate(identifier: int): void {
        if (recordingKey && candidates.some(candidate => candidate.id === identifier))
            appearance.setLyricsPreferredRecord(recordingKey, identifier);
    }

    function useAutomaticSource(): void {
        appearance.setLyricsPreferredRecord(recordingKey, 0);
    }

    function resetTimingOffset(): void {
        appearance.setLyricsTrackOffset(recordingKey, 0);
    }

    onTrackKeyChanged: {
        candidates = [];
        candidatesStatus = "idle";
        syncPosition(true);
        reload();
    }
    onActiveChanged: reload()
    onOnlineEnabledChanged: {
        candidates = [];
        candidatesStatus = "idle";
        reload();
    }
    onSelectedRecordIdChanged: reload()
    onPlayingChanged: syncPosition(true)
    onRenderingChanged: if (rendering)
        syncPosition(true)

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
                if (!["ready", "unavailable", "error", "instrumental"].includes(response.status) || !Array.isArray(response.lines))
                    throw new Error("Invalid lyrics result");
                if (response.status !== "error" || !root.keepPrevious) {
                    root.lines = response.lines;
                    root.quality = String(response.quality || "");
                    root.source = String(response.source || "");
                    root.keepPrevious = false;
                }
                root.status = response.status;
            } catch (_) {
                root.status = "error";
            }
        }
    }

    property Process candidateResolver: Process {
        stdout: StdioCollector {
            id: candidateOutput
        }
        onExited: (exitCode, exitStatus) => {
            if (root.candidateKey !== root.trackKey || !root.onlineEnabled)
                return;
            if (exitCode !== 0) {
                root.candidatesStatus = "error";
                return;
            }
            try {
                const response = JSON.parse(candidateOutput.text);
                if (!["ready", "unavailable", "error"].includes(response.status) || !Array.isArray(response.candidates))
                    throw new Error("Invalid lyric candidate result");
                root.candidates = response.candidates;
                root.candidatesStatus = response.status;
            } catch (_) {
                root.candidatesStatus = "error";
            }
        }
    }

    property Connections positionUpdates: Connections {
        target: root.media
        function onPositionChanged(): void {
            // A playing source may correct its extrapolated position every
            // second. Let the next frame follow that correction continuously;
            // paused seeks still update immediately.
            if (!root.playing)
                root.syncPosition(true);
        }
    }

    property FrameAnimation frames: FrameAnimation {
        running: root.rendering && root.active && root.playing && root.hasLyrics && root.media.available && root.media.player.positionSupported
        onTriggered: root.syncPosition()
    }
}
