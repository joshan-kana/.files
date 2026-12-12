pragma ComponentBehavior: Bound
import QtQuick

// A single premultiplied, texture-free procedural pass. Soft compositions
// do not need a full-resolution offscreen texture; crisp patterns do.
ShaderEffect {
    id: effect
    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion
    required property string mode
    required property real intensity
    required property real speed
    required property MusicReactiveState reactive
    property bool audioSync: false
    readonly property vector4d audio: audioSync && animating ? Qt.vector4d(reactive.sustain, reactive.beatPulse, reactive.treble, 0) : Qt.vector4d(0, 0, 0, 0)
    // Feed the shader the complete chromatic Base16 ramp (base08-base0F).
    readonly property color toneA: theme.critical
    readonly property color toneB: runtime.accentWarm
    readonly property color toneC: runtime.accentEnergy
    readonly property color toneD: theme.positive
    readonly property color toneE: theme.accentTertiary
    readonly property color toneF: theme.accent
    readonly property color toneG: runtime.accentSecondary
    readonly property color toneH: runtime.accentUtility
    readonly property color highlight: runtime.textBright
    readonly property real aspect: width / Math.max(1, height)
    // Shader IDs are stable even when the presentation order changes.
    readonly property int style: ({
            aurora: 0,
            liquid: 1,
            nebula: 2,
            ripples: 3,
            geometry: 4,
            flow: 5,
            prism: 6
        })[mode] ?? -1
    readonly property bool soft: style === 0 || style === 1 || style === 2
    property real phase: 0.65
    property real phaseOrigin: 0.65
    property real phaseRate: 0
    property double phaseStartedAt: 0
    readonly property bool animating: enabled && visible && motion.enabled && width > 0 && height > 0

    // Scene-graph animator values are not reflected into QML while running.
    // Reconstruct the phase only when pausing or changing the animation speed.
    function settlePhase(): void {
        if (phaseStartedAt > 0) {
            phaseOrigin = (phaseOrigin + (Date.now() - phaseStartedAt) / 1000 * phaseRate * 0.105) % (Math.PI * 2);
            phaseStartedAt = 0;
        }
        phase = phaseOrigin;
    }

    property bool demandRegistered: false
    function syncDemand(): void {
        const needed = animating && audioSync;
        if (!reactive || needed === demandRegistered)
            return;
        reactive.effectSubscribers += needed ? 1 : -1;
        demandRegistered = needed;
    }
    function restartPhase(): void {
        if (animating)
            phaseAnimator.restart();
    }
    onAnimatingChanged: {
        syncDemand();
        if (animating)
            phaseStartedAt = Date.now();
        else
            settlePhase();
    }
    onSpeedChanged: {
        settlePhase();
        phaseRate = speed;
        if (animating) {
            phaseStartedAt = Date.now();
            // Let the updated duration binding reach the render-thread job.
            Qt.callLater(restartPhase);
        }
    }
    onAudioSyncChanged: syncDemand()
    Component.onCompleted: {
        syncDemand();
        if (phaseRate === 0)
            phaseRate = speed;
        if (animating && phaseStartedAt === 0)
            phaseStartedAt = Date.now();
    }
    Component.onDestruction: {
        if (demandRegistered && reactive)
            reactive.effectSubscribers--;
    }

    fragmentShader: "file://" + runtime.atmosphereShader
    blending: true

    // The soft glow pass uses fewer expensive fragment evaluations. The
    // final composite remains display-sized and bilinear-filtered.
    layer.enabled: soft && width > 900
    layer.smooth: true
    layer.textureSize: Qt.size(Math.max(1, Math.ceil(width * 0.75)), Math.max(1, Math.ceil(height * 0.75)))

    UniformAnimator on phase {
        id: phaseAnimator
        from: effect.phaseOrigin
        to: effect.phaseOrigin + Math.PI * 2
        duration: Math.round(Math.PI * 2 / (effect.speed * 0.105) * 1000)
        loops: Animation.Infinite
        running: effect.animating
    }
}
