import QtQuick
import qs.modules.common

// The full library accepts wheel input even over buttons and outside the grid.
MouseArea {
    id: root
    required property ListView view
    property int settleDuration: 220
    acceptedButtons: Qt.NoButton

    readonly property real position: view.width > 0 ? (view.contentX - view.originX) / view.width : 0
    readonly property int currentPage: clamp(Math.round(position))
    readonly property real travelPerPage: Math.max(1, Math.min(320, view.width))
    property int destination: 0
    property bool tracking: false
    property bool phased: false
    property int axis: 0
    property point travel: Qt.point(0, 0)
    property real startPosition: 0
    property real fingerPosition: 0
    property real wheelAngle: 0

    function clamp(page) { return Math.max(0, Math.min(view.count - 1, page)); }

    function place(page) {
        if (view.width > 0) view.contentX = view.originX + clamp(page) * view.width;
    }

    function stopTracking() {
        tracking = false;
        idle.stop();
        slide.stop();
    }

    function goTo(page, animate = true) {
        stopTracking();
        view.cancelFlick();
        destination = clamp(page);
        slide.value = clamp(position);
        const distance = Math.min(1, Math.abs(destination - slide.value));
        slide.moveTo(destination, animate ? settleDuration * Math.sqrt(distance) : 0);
        if (!slide.running) place(destination);
    }

    function flip(delta) {
        goTo((slide.running && !tracking ? destination : currentPage) + delta);
    }

    function beginTouch(hasPhases) {
        stopTracking();
        view.cancelFlick();
        tracking = true;
        phased = hasPhases;
        axis = 0;
        travel = Qt.point(0, 0);
        startPosition = fingerPosition = slide.value = clamp(position);
    }

    function dragBy(dx, dy) {
        if (!axis) {
            travel = Qt.point(travel.x + dx, travel.y + dy);
            if (Math.max(Math.abs(travel.x), Math.abs(travel.y)) < 2) return;
            axis = Math.abs(travel.x) > Math.abs(travel.y) ? 1 : 2;
            dx = travel.x;
            dy = travel.y;
        }
        const next = clamp(fingerPosition - (axis === 1 ? dx : dy) / travelPerPage);
        if (next === fingerPosition) return;
        fingerPosition = next;
        slide.follow(next, settleDuration > 0);
    }

    function endTouch() {
        if (!tracking) return;
        const displacement = fingerPosition - startPosition;
        const initialPage = Math.round(startPosition);
        let page = Math.round(fingerPosition);
        // A short deliberate stroke should also work on small touchpads.
        if (page === initialPage && Math.abs(displacement) * travelPerPage >= 32)
            page = initialPage + Math.sign(displacement);
        goTo(page);
    }

    onEnabledChanged: if (!enabled) {
        wheelAngle = 0;
        goTo(currentPage, false);
    }

    onWheel: event => {
        const angle = event.angleDelta;
        const pixel = event.pixelDelta;
        const hasPixels = pixel.x !== 0 || pixel.y !== 0;
        const wheelDelta = Math.abs(angle.x) > Math.abs(angle.y) ? angle.x : angle.y;
        // Qt Quick suppresses zero-angle updates after an accepted wheel event.
        // Keep pure pixel streams deliverable. The underlying view yields while tracking.
        event.accepted = !((event.phase === Qt.ScrollBegin || event.phase === Qt.ScrollUpdate)
            && !angle.x && !angle.y);
        const mouseWheel = event.phase === Qt.NoScrollPhase && !tracking && event.device?.type !== PointerDevice.TouchPad
            && wheelDelta !== 0 && (!hasPixels || wheelDelta % 120 === 0);
        if (mouseWheel) {
            wheelAngle += wheelDelta;
            const notches = Math.trunc(wheelAngle / 120);
            if (notches) {
                wheelAngle -= notches * 120;
                flip(-notches);
            }
            return;
        }

        if (event.phase === Qt.ScrollMomentum) { endTouch(); return; }
        if (event.phase === Qt.ScrollBegin) beginTouch(true);
        if (hasPixels || wheelDelta) {
            if (!tracking) beginTouch(false);
            dragBy(hasPixels ? pixel.x : angle.x / 8, hasPixels ? pixel.y : angle.y / 8);
            if (!phased) idle.restart();
        }
        if (event.phase === Qt.ScrollEnd) endTouch();
    }

    FrameMotion {
        id: slide
        frameWindow: root.view.Window.window
        onValueChanged: root.place(value)
    }
    Timer { id: idle; interval: 130; onTriggered: root.endTouch() }

    Connections {
        target: root.view
        function onMovementStarted() { root.stopTracking(); }
        function onMovementEnded() { root.destination = root.currentPage; }
        function onWidthChanged() { root.goTo(root.destination, false); }
        function onCountChanged() { if (root.destination >= root.view.count) root.goTo(root.view.count - 1, false); }
    }
}
