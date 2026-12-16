pragma ComponentBehavior: Bound
import QtQuick

// A single elapsed-time phase for geometry and presentation owners. Rendering
// may skip frames, but that cannot extend the transition or rewind its phase.
QtObject {
    id: clock
    property real duration: 0
    // Same cubic Bézier as the shell's NumberAnimation geometry morphs.
    // Empty curves retain linear timing for genuinely constant-rate motion.
    property var curve: []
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

    function easedProgress(fraction: real): real {
        const value = Math.max(0, Math.min(1, fraction));
        if (value === 0 || value === 1 || curve.length < 6)
            return value;
        // Solve x(t) before sampling y(t). Interpolating the control-point
        // values directly would not produce a CSS/Qt cubic Bézier curve.
        const sample = (t, a, b) => 3 * (1 - t) * (1 - t) * t * a + 3 * (1 - t) * t * t * b + t * t * t;
        let low = 0, high = 1;
        for (let step = 0; step < 16; step++) {
            const middle = (low + high) / 2;
            if (sample(middle, curve[0], curve[2]) < value)
                low = middle;
            else
                high = middle;
        }
        return sample((low + high) / 2, curve[1], curve[3]);
    }

    function advance(nowMs: real): void {
        if (!active || pending)
            return;
        const elapsed = Math.max(0, (nowMs - startedAt) / Math.max(1, duration));
        progress = Math.max(progress, easedProgress(elapsed));
        if (elapsed >= 1)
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
