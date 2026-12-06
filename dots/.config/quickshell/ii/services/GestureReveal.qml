import qs.modules.common
import QtQuick

QtObject {
    id: surface
    required property bool open
    required property bool tracking
    property alias progress: animator.value
    property real dragTarget: 0
    property alias frameWindow: animator.frameWindow
    readonly property bool presenting: open || tracking || progress > 0
    property point hiddenDirection: Qt.point(0, 1)
    property real hiddenScale: 0.96
    readonly property real scale: 1 + (hiddenScale - 1) * (1 - progress)
    readonly property real offsetX: hiddenDirection.x * (1 - progress)
    readonly property real offsetY: hiddenDirection.y * (1 - progress)

    function take(direction, opening) {
        motion.stop();
        dragTarget = progress;
        const dx = direction === "left" ? -1 : direction === "right" ? 1 : 0;
        const dy = direction === "up" ? -1 : direction === "down" ? 1 : 0;
        // Catch the current frame. Movement toward its hidden edge closes it, away opens it.
        if (progress > 0 && progress < 1) {
            const alongPath = dx * hiddenDirection.x + dy * hiddenDirection.y;
            if (alongPath) return alongPath < 0;
            if (!dx && !dy && !hiddenDirection.x && !hiddenDirection.y)
                return (direction === "pinchin") === (hiddenScale > 1);
            return opening;
        }
        const sign = opening ? -1 : 1;
        hiddenDirection = Qt.point(sign * dx, sign * dy);
        hiddenScale = dx || dy ? 0.96 : ((direction === "pinchin") === opening ? 1.18 : 0.82);
        return opening;
    }

    // Animate from the current finger position to the committed open or closed endpoint after
    // tracking ends.
    function settle() {
        motion.stop();
        const end = open ? 1 : 0;
        const distance = Math.abs(end - progress);
        motion.moveTo(end, distance < 0.001 ? 0 : Appearance.scaledDuration(260 * Math.sqrt(distance)), false);
    }

    function drag(delta) {
        const target = Math.max(0, Math.min(1, dragTarget + delta));
        if (target === dragTarget) return;
        dragTarget = target;
        // Fill the interval between touch samples, without predicting past the fingers.
        motion.follow(target, Appearance.animationSpeed > 0);
    }

    readonly property FrameMotion motion: FrameMotion { id: animator }
}
