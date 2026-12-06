import QtQuick
import Quickshell

// Advance on the presenting window's swaps. The shared Qt animation clock can run at
// 60 Hz while the panel itself is on a 144 Hz output.
QtObject {
    id: motion
    property var frameWindow: null
    property real value: 0
    readonly property alias running: fallback.running

    property real from: 0
    property real to: 0
    property real duration: 0
    property bool linear: false
    readonly property ElapsedTimer clock: ElapsedTimer {}

    function position(t) {
        const fraction = linear ? t : 1 - Math.pow(1 - t, 3);
        return from + (to - from) * fraction;
    }

    function stop() { fallback.stop(); }

    function moveTo(target, ms, followFingers = false) {
        if (ms <= 0) {
            stop();
            value = target;
            return;
        }
        from = running ? position(Math.min(1, clock.elapsedMs() / duration)) : value;
        to = target;
        duration = ms;
        linear = followFingers;
        clock.restart();
        fallback.start();
        frameWindow?.update();
    }

    function follow(target, animate) {
        const ms = frameWindow?.visible && animate ? Math.max(4, Math.min(16, clock.elapsedMs())) : 0;
        moveTo(target, ms, true);
    }

    function advance() {
        const t = clock.elapsedMs() / duration;
        if (t >= 1) {
            stop();
            value = to;
        } else {
            value = position(t);
            frameWindow?.update();
        }
    }

    readonly property Connections frames: Connections {
        target: motion.frameWindow
        enabled: motion.running
        function onFrameSwapped() { motion.advance(); }
    }
    readonly property Timer timer: Timer {
        id: fallback
        interval: 16
        repeat: true
        onTriggered: {
            // A hidden or suspended window may receive no more frame callbacks.
            if (!motion.frameWindow?.visible || motion.clock.elapsedMs() >= motion.duration) motion.advance();
        }
    }
}
