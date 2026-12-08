pragma ComponentBehavior: Bound
import QtQuick

// A single elapsed-time phase for geometry and presentation owners. Rendering
// may skip frames, but that cannot extend the transition or rewind its phase.
QtObject {
    id: clock
    property real duration: 0
    property bool active: false
    property bool pending: false
    property real progress: 1
    property double startedAt: 0
    signal finished

    function prepare(): void {
        pending = true;
        active = true;
        progress = 0;
    }

    function commit(): void {
        startedAt = Date.now();
        pending = false;
        if (duration <= 0)
            finish();
    }

    function advance(nowMs: real): void {
        if (!active || pending)
            return;
        progress = Math.min(1, Math.max(progress, (nowMs - startedAt) / Math.max(1, duration)));
        if (progress >= 1)
            finish();
    }

    function finish(): void {
        if (!active)
            return;
        progress = 1;
        pending = false;
        active = false;
        finished();
    }

    property FrameAnimation frames: FrameAnimation {
        running: clock.active && !clock.pending
        onTriggered: clock.advance(Date.now())
    }
}
