pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import "../ii/background/widgets/DesktopWidgetGeometry.js" as Geometry

Rectangle {
    id: root
    required property var outputs
    property var physicalOutputs: outputs
    property bool sharedLayout: false
    required property string selectedScreen
    required property string selectedUid
    required property bool pageShown
    property bool enlarged: false
    readonly property var referenceOutput: physicalOutputs.find(output => output.name === selectedScreen)
        ?? physicalOutputs[0] ?? {x: 0, y: 0, width: 1280, height: 720}
    signal screenPicked(string screenName)
    signal selected(string uid, string screenName)
    signal moved(string uid, string screenName, real logicalX, real logicalY, string fromScreen)
    signal removed(string uid, string fromScreen)
    signal added(string widgetType, string screenName, real logicalX, real logicalY)

    readonly property rect overviewBounds: {
        if (!physicalOutputs.length) return Qt.rect(0, 0, 1280, 720);
        const left = Math.min(...physicalOutputs.map(s => s.x)), top = Math.min(...physicalOutputs.map(s => s.y));
        const right = Math.max(...physicalOutputs.map(s => s.x + s.width)), bottom = Math.max(...physicalOutputs.map(s => s.y + s.height));
        return Qt.rect(left, top, Math.max(1, right - left), Math.max(1, bottom - top));
    }
    // Interpolate one camera for both frames and their targets. The reference screen never changes identity.
    property real splitProgress: 1
    property bool initialized: false
    readonly property real overviewAmount: enlarged ? 0 : splitProgress
    readonly property rect bounds: Qt.rect(
        referenceOutput.x + (overviewBounds.x - referenceOutput.x) * overviewAmount,
        referenceOutput.y + (overviewBounds.y - referenceOutput.y) * overviewAmount,
        referenceOutput.width + (overviewBounds.width - referenceOutput.width) * overviewAmount,
        referenceOutput.height + (overviewBounds.height - referenceOutput.height) * overviewAmount)
    readonly property real peakRatio: Math.max(0.001, Math.min((width-16)/referenceOutput.width, (height-16)/referenceOutput.height))
    readonly property real ratio: Math.max(0.001, Math.min((width - 16) / bounds.width, (height - 16) / bounds.height))
    readonly property real insetX: (width - bounds.width * ratio) / 2
    readonly property real insetY: (height - bounds.height * ratio) / 2
    readonly property string wallpaper: FileUtils.wallpaperPicture(Config.options.background.wallpaperPath, Config.options.background.thumbnailPath)
    readonly property int motionDuration: Appearance.scaledDuration(190)
    function updateOverview(animate) {
        const goal = sharedLayout ? 0 : 1;
        unfold.stop();
        if (animate && motionDuration && physicalOutputs.length > 1 && splitProgress !== goal) {
            unfold.from = splitProgress;
            unfold.to = goal;
            unfold.start();
        } else splitProgress = goal;
    }
    onSharedLayoutChanged: {
        if (initialized) {
            cancelDrag();
            enlarged = false;
        }
        updateOverview(initialized && pageShown && Config.ready);
    }
    Component.onCompleted: { updateOverview(false); initialized = true; if (pageShown) BarGuides.refresh(); }
    NumberAnimation {
        id: unfold
        target: root; property: "splitProgress"
        duration: Appearance.scaledDuration(270)
        easing.type: Easing.InOutCubic
    }

    property string draggingUid: ""
    property string dragFrom: ""
    property var dragItem: null
    property var dragSnapshot: null
    property bool waitingForDrop: false
    property string dragType: ""
    property point grab: Qt.point(0, 0)
    property point pointer: Qt.point(0, 0)
    property size logicalDragSize: Qt.size(0, 0)
    readonly property size dragSize: Qt.size(logicalDragSize.width * ratio, logicalDragSize.height * ratio)
    readonly property var dropFrame: draggingUid ? frameAt(pointer) : null
    readonly property var alignment: {
        if (!dropFrame) return null;
        const local = dropFrame.mapFromItem(root, pointer.x - grab.x, pointer.y - grab.y);
        return dropFrame.snapAt(local.x, local.y, logicalDragSize, draggingUid);
    }
    readonly property bool removing: !!draggingUid && !waitingForDrop && !dropFrame

    function frameFor(screenName) {
        for (let i = 0; i < frames.count; ++i) {
            const frame = frames.itemAt(i);
            if (frame?.modelData.name === screenName) return frame;
        }
        return null;
    }
    function frameAt(point) {
        if (!contains(point)) return null;
        // Mirrored outputs may share coordinates. Prefer the selected one.
        let match = null;
        for (let i = 0; i < frames.count; ++i) {
            const f = frames.itemAt(i);
            if (f?.visible && Geometry.contains(f, point.x, point.y)) {
                if (f.modelData.name === selectedScreen) return f;
                match = f;
            }
        }
        return match;
    }
    function beginDrag(handle, origin, point) {
        BarGuides.refresh();
        const pos = handle.mapToItem(root, 0, 0);
        dragFrom = handle.output.name;
        dragType = handle.record.type;
        logicalDragSize = handle.previewItem?.widgetSize ?? DesktopWidgets.extent(handle.record);
        grab = Qt.point(origin.x - pos.x, origin.y - pos.y);
        pointer = point;
        dragItem = handle.previewItem;
        draggingUid = handle.modelData;
        dragSnapshot = null;
        const uid = draggingUid;
        if (dragItem) {
            const density = Math.max(2, Screen.devicePixelRatio);
            dragItem.grabToImage(result => {
                if (draggingUid === uid) dragSnapshot = result;
            }, Qt.size(Math.max(1, Math.ceil(handle.width * density)), Math.max(1, Math.ceil(handle.height * density))));
        }
    }
    function cancelDrag() {
        dropTimeout.stop();
        waitingForDrop = false;
        draggingUid = "";
        dragItem = null;
        dragSnapshot = null;
    }
    function finishDrag(point) {
        if (!draggingUid || waitingForDrop) return;
        pointer = point;
        const dest = frameAt(point);
        const uid = draggingUid, from = dragFrom;
        if (!dest) {
            cancelDrag();
            if (frameFor(from)) removed(uid, from);
            return;
        }
        const {x, y} = alignment;
        if (motionDuration > 0) {
            waitingForDrop = true;
            remember(uid, dest.modelData.name, Qt.point(point.x - grab.x, point.y - grab.y), Qt.point(x, y));
            dropTimeout.restart();
        } else {
            cancelDrag();
        }
        moved(uid, dest.modelData.name, x, y, from);
    }

    property string arrivalUid: ""
    property string arrivalScreen: ""
    property var arrivalFrom: null
    property var expectedPoint: null
    function remember(uid, screenName, from = null, expected = null) {
        if (!motionDuration || !uid) return;
        arrivalFrom = from;
        expectedPoint = expected;
        arrivalScreen = screenName;
        arrivalUid = uid;
        Qt.callLater(tryArrival);
    }
    function tryArrival() {
        if (!arrivalUid || !motionDuration) return;
        const item = frameFor(arrivalScreen)?.handleFor(arrivalUid);
        if (!item || !item.previewItem) return;
        if (expectedPoint && (item.record?.x !== expectedPoint.x || item.record?.y !== expectedPoint.y
            || item.renderedX !== expectedPoint.x || item.renderedY !== expectedPoint.y)) return;
        const origin = item.mapToItem(root, 0, 0);
        const offset = arrivalFrom ? Qt.point(arrivalFrom.x - origin.x, arrivalFrom.y - origin.y) : null;
        arrivalUid = "";
        if (waitingForDrop) cancelDrag();
        item.arrive(offset);
    }
    Timer {
        id: dropTimeout
        // A rejected IPC request or a disconnected output must release the drag image.
        interval: 1800
        onTriggered: { root.arrivalUid = ""; root.cancelDrag(); }
    }
    onMotionDurationChanged: if (!motionDuration) { updateOverview(false); arrivalUid = ""; if (waitingForDrop) cancelDrag(); }
    onPageShownChanged: {
        if (pageShown) BarGuides.refresh();
        else { updateOverview(false); cancelDrag(); arrivalUid = ""; }
    }
    Layout.fillWidth: true
    // Keep the catalog and inspector at the same height when switching from one layout to two.
    readonly property real overviewAspect: overviewBounds.height / overviewBounds.width
    readonly property real focusAspect: referenceOutput.height / referenceOutput.width
    implicitHeight: Math.max(88, 16 + Math.max(1, width - 16) * (enlarged ? focusAspect
        : Math.max(overviewAspect, Math.min(0.38, focusAspect))))
    color: Appearance.colors.colLayer1
    radius: Appearance.rounding.normal
    clip: true

    Repeater {
        id: frames
        // Keep outgoing delegates alive until the closing camera reaches the reference screen.
        model: ScriptModel { values: root.splitProgress > 0 ? root.physicalOutputs : root.outputs; objectProp: "name" }
        delegate: WidgetMonitorFrame {
            map: root
            readonly property bool reference: modelData.name === root.referenceOutput.name
            visible: reference || !root.enlarged && root.splitProgress > 0
            opacity: reference ? 1 : Math.max(0, Math.min(1, (root.splitProgress - 0.06) / 0.86))
            enabled: !unfold.running
            x: root.insetX + (modelData.x - root.bounds.x) * root.ratio
            y: root.insetY + (modelData.y - root.bounds.y) * root.ratio
            width: modelData.width * root.ratio
            height: modelData.height * root.ratio
        }
    }

    Item {
        parent: root.Window.window?.contentItem ?? root
        readonly property point position: root.mapToItem(parent, root.pointer.x - root.grab.x, root.pointer.y - root.grab.y)
        x: position.x
        y: position.y
        width: root.dragSize.width
        height: root.dragSize.height
        visible: root.draggingUid !== ""
        enabled: false
        z: 1000
        ShaderEffectSource {
            anchors.fill: parent
            visible: !!sourceItem && !root.dragSnapshot
            sourceItem: root.dragItem
            hideSource: !!sourceItem
            live: false
        }
        Image {
            anchors.fill: parent
            source: root.dragSnapshot?.url ?? ""
            visible: !!root.dragSnapshot
            mipmap: true
            smooth: true
        }
        WidgetSample {
            anchors.fill: parent
            visible: !root.dragItem && !root.dragSnapshot
            kind: root.dragType
            symbol: DesktopWidgets.entry(kind)?.icon ?? "widgets"
        }
        Rectangle {
            anchors.fill: parent
            radius: 5
            color: root.removing ? ColorUtils.applyAlpha(Appearance.colors.colError, 0.18) : "transparent"
            border.width: 2
            border.color: root.removing ? Appearance.colors.colError : Appearance.colors.colPrimary
        }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.top
            anchors.bottomMargin: 5
            visible: root.removing
            implicitWidth: removalLabel.implicitWidth + 18
            implicitHeight: removalLabel.implicitHeight + 8
            radius: height / 2
            color: Appearance.colors.colErrorContainer
            StyledText {
                id: removalLabel
                anchors.centerIn: parent
                text: Translation.tr("Release to remove")
                color: Appearance.colors.colOnErrorContainer
                font.pixelSize: Appearance.font.pixelSize.small
            }
        }
    }
}
