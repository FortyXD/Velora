pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as QQC
import QtQuick.Window
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.settings.preview
import qs.modules.ii.background.widgets
import "../ii/background/widgets/DesktopWidgetGeometry.js" as Geometry

Item {
    id: frame
    required property var modelData
    required property Item map
    readonly property var records: DesktopWidgets.itemsForScreen(modelData.name)
    readonly property var workArea: Geometry.workArea(modelData.width, modelData.height, modelData.reserved)
    readonly property bool chosen: map.selectedScreen === modelData.name
    readonly property bool destination: map.dropFrame === frame || zone.containsDrag
    clip: true
    z: destination ? 3 : chosen ? 2 : 1
    objectName: "desktopMapOutput-" + modelData.name

    function handleFor(uid) {
        for (let i = 0; i < handles.count; ++i) {
            const item = handles.itemAt(i);
            if (item?.modelData === uid) return item;
        }
        return null;
    }
    function snapAt(x, y, size, uid) {
        const ratio = map.ratio;
        return Geometry.snapRect(x / ratio, y / ratio, size, workArea,
            render.item?.rectangles() ?? [], uid, Math.max(6, Math.min(20, 3 / ratio)), BarGuides.forScreen(modelData.name));
    }
    Rectangle { anchors.fill: parent; color: Appearance.colors.colLayer2 }
    Image {
        objectName: "mapWallpaper-" + frame.modelData.name
        anchors.fill: parent
        source: frame.visible && frame.map.wallpaper && frame.map.pageShown ? FileUtils.fileUrl(frame.map.wallpaper) : ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        // Decode the original with headroom for fractional display scales and cropped portrait outputs.
        sourceSize.width: Math.min(4096, Math.max(64, Math.ceil(Math.max(frame.modelData.width, frame.modelData.height * 16 / 9)
            * (frame.modelData.name === frame.map.referenceOutput.name ? frame.map.peakRatio
                : Math.min((frame.map.width-16)/frame.map.overviewBounds.width, (frame.map.height-16)/frame.map.overviewBounds.height))
            * Screen.devicePixelRatio * 1.4 / 64) * 64))
        mipmap: true
        smooth: true
    }
    Loader {
        id: render
        active: frame.visible && frame.map.pageShown
        enabled: false
        width: frame.modelData.width
        height: frame.modelData.height
        scale: frame.map.ratio
        transformOrigin: Item.TopLeft
        sourceComponent: DesktopWidgetLayer {
            settings: Config.options.background.widgets
            colors: Appearance.colors
            wallpaper: frame.map.wallpaper
            screenName: frame.modelData.name
            workArea: frame.workArea
            placements: DesktopWidgets.placementsFor(frame.modelData.name)
        }
    }
    MouseArea {
        anchors.fill: parent
        onClicked: frame.map.screenPicked(frame.modelData.name)
    }
    QQC.Menu {
        id: widgetMenu
        objectName: "widgetMapMenu"
        property string targetUid: ""
        function openFor(handle, point) {
            targetUid = handle.modelData;
            popup(handle, point);
        }
        QQC.MenuItem {
            objectName: "deleteMapWidget"
            text: Translation.tr("Delete widget")
            onTriggered: frame.map.removed(widgetMenu.targetUid, frame.modelData.name)
        }
    }
    WidgetAlignmentGuides {
        anchors.fill: parent
        alignment: zone.containsDrag ? zone.alignment : frame.map.dropFrame === frame ? frame.map.alignment : null
        area: frame.workArea
        ratio: frame.map.ratio
        z: 5
    }
    DropArea {
        id: zone
        anchors.fill: parent
        keys: ["velora-widget-catalog"]
        onEntered: BarGuides.refresh()
        readonly property string type: drag.source?.widgetType ?? ""
        readonly property size footprint: type ? DesktopWidgets.extent(DesktopWidgets.catalogItem(type)) : Qt.size(0, 0)
        readonly property var alignment: type && containsDrag ? frame.snapAt(drag.x, drag.y, footprint, "") : null
        onDropped: drop => {
            const widgetType = drop.source?.widgetType;
            if (!widgetType) return;
            const size = DesktopWidgets.extent(DesktopWidgets.catalogItem(widgetType));
            const target = frame.snapAt(drop.x, drop.y, size, "");
            frame.map.added(widgetType, frame.modelData.name, target.x, target.y);
            drop.accept();
        }
    }
    Rectangle {
        anchors.fill: parent
        color: "transparent"
        border.width: frame.destination ? 3 : frame.chosen ? 2 : 1
        border.color: frame.destination ? Appearance.colors.colPrimary : frame.chosen ? Appearance.colors.colSecondary : Appearance.colors.colOutlineVariant
        Behavior on border.color { ColorAnimation { duration: frame.map.motionDuration } }
    }
    Rectangle {
        visible: frame.map.physicalOutputs.length > 1
        x: 6; y: 6
        width: caption.implicitWidth + 12
        height: caption.implicitHeight + 6
        radius: 5
        // Overlay colors intended for the settings surface become unreadable over a bright wallpaper.
        color: Appearance.colors.colLayer2Base
        border.color: frame.chosen ? Appearance.colors.colSecondary : Appearance.colors.colOutlineVariant
        border.width: 1
        Behavior on color { ColorAnimation { duration: frame.map.motionDuration } }
        StyledText {
            id: caption
            anchors.centerIn: parent
            text: frame.map.sharedLayout && frame.chosen ? Translation.tr("All screens") : frame.modelData.label
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colOnLayer2
        }
    }
    Repeater {
        id: handles
        model: ScriptModel { values: frame.records.map(entry => entry.uid) }
        delegate: Item {
            id: handle
            required property string modelData
            readonly property var output: frame.modelData
            readonly property var record: frame.records.find(entry => entry.uid === handle.modelData)
            readonly property var previewItem: render.item?.itemFor(modelData) ?? null
            readonly property size fallbackSize: record ? DesktopWidgets.extent(record) : Qt.size(0, 0)
            readonly property bool chosen: frame.chosen && frame.map.selectedUid === handle.modelData
            visible: !record || record.placementStrategy === "free" || (!!previewItem && !previewItem.awaitingPlacement)
            readonly property real renderedX: previewItem?.x ?? record?.x ?? 0
            readonly property real renderedY: previewItem?.y ?? record?.y ?? 0
            // Repeat keys can arrive faster than the shell reports the new position.
            property var requested: null
            readonly property bool acknowledged: !!requested && renderedX === requested.x && renderedY === requested.y
                && record?.x === requested.x && record?.y === requested.y
            onAcknowledgedChanged: if (acknowledged) Qt.callLater(handle.clearAcknowledged)
            function clearAcknowledged() { if (acknowledged) requested = null; }
            onActiveFocusChanged: if (!activeFocus) requested = null

            x: Math.max(0, Math.min(frame.width - width, (requested?.x ?? renderedX) * frame.map.ratio))
            y: Math.max(0, Math.min(frame.height - height, (requested?.y ?? renderedY) * frame.map.ratio))
            width: Math.min(frame.width, Math.max(8, (previewItem?.placedWidth ?? fallbackSize.width) * frame.map.ratio))
            height: Math.min(frame.height, Math.max(8, (previewItem?.placedHeight ?? fallbackSize.height) * frame.map.ratio))
            z: flight.running ? 4 : chosen ? 2 : 1
            objectName: "desktopMapItem-" + handle.modelData
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: DesktopWidgets.entry(record?.type)?.name ?? ""
            Accessible.onPressAction: frame.map.selected(handle.modelData, frame.modelData.name)
            function checkDrop() {
                if (frame.map.arrivalUid === modelData) Qt.callLater(frame.map.tryArrival);
            }
            onPreviewItemChanged: if (previewItem) checkDrop()
            onRecordChanged: checkDrop()
            onRenderedXChanged: checkDrop()
            onRenderedYChanged: checkDrop()

            function nudge(dx, dy) {
                frame.map.selected(modelData, output.name);
                const area = frame.workArea, scale = frame.map.ratio;
                const newX = Geometry.clamp(x / scale + dx, area.x, area.width, width / scale);
                const newY = Geometry.clamp(y / scale + dy, area.y, area.height, height / scale);
                requested = Qt.point(newX, newY);
                frame.map.moved(modelData, output.name, newX, newY, output.name);
            }
            Keys.onPressed: event => {
                const step = event.modifiers & Qt.ShiftModifier ? 1 : 8;
                switch (event.key) {
                case Qt.Key_Left: handle.nudge(-step, 0); break;
                case Qt.Key_Right: handle.nudge(step, 0); break;
                case Qt.Key_Up: handle.nudge(0, -step); break;
                case Qt.Key_Down: handle.nudge(0, step); break;
                case Qt.Key_Escape: frame.map.cancelDrag(); break;
                case Qt.Key_Menu: widgetMenu.openFor(handle, Qt.point(handle.width / 2, handle.height / 2)); break;
                case Qt.Key_Space:
                case Qt.Key_Return: frame.map.selected(handle.modelData, frame.modelData.name); break;
                default: return;
                }
                event.accepted = true;
            }

            property var snapOffset: null
            property real progress: 1
            function arrive(offset) {
                if (!frame.map.motionDuration) return;
                // A pointer drop translates only the distance to its snapped position.
                // A new instance appears at its destination at its final size.
                snapOffset = offset;
                if (offset && Math.hypot(offset.x, offset.y) < 0.3) return;
                flight.restart();
            }
            NumberAnimation {
                id: flight
                target: handle; property: "progress"
                from: 0; to: 1
                duration: Appearance.scaledDuration(handle.snapOffset ? 120 : 165)
                easing.type: Easing.OutCubic
            }
            Connections {
                target: frame.map
                function onMotionDurationChanged() {
                    if (!frame.map.motionDuration) { flight.stop(); handle.progress = 1; }
                }
            }
            Item {
                x: (handle.snapOffset?.x ?? 0) * (1 - handle.progress)
                y: (handle.snapOffset?.y ?? 0) * (1 - handle.progress)
                width: parent.width; height: parent.height
                ShaderEffectSource {
                    anchors.fill: parent
                    visible: !!sourceItem
                    sourceItem: flight.running && frame.map.draggingUid !== handle.modelData ? handle.previewItem : null
                    hideSource: !!sourceItem
                    opacity: handle.snapOffset ? 1 : handle.progress
                    live: false
                }
                Rectangle {
                    anchors.fill: parent
                    color: "transparent"
                    radius: 4
                    opacity: frame.map.draggingUid === handle.modelData ? 0
                        : handle.chosen || handle.activeFocus || pointer.containsMouse || flight.running ? 1 : 0
                    border.width: 2
                    border.color: Appearance.colors.colPrimary
                    Behavior on opacity { NumberAnimation { duration: frame.map.motionDuration } }
                }
            }
            MouseArea {
                id: pointer
                anchors.fill: parent
                preventStealing: true
                hoverEnabled: true
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                property point origin
                property bool dragged: false
                onPressed: event => {
                    origin = handle.mapToItem(frame.map, event.x, event.y);
                    dragged = false;
                    handle.forceActiveFocus();
                }
                onPositionChanged: event => {
                    if (!pressed || !handle.record) return;
                    const point = handle.mapToItem(frame.map, event.x, event.y);
                    if (!dragged) {
                        if (Math.hypot(point.x - origin.x, point.y - origin.y) < Qt.styleHints.startDragDistance) return;
                        dragged = true;
                        frame.map.beginDrag(handle, origin, point);
                    } else if (frame.map.draggingUid) frame.map.pointer = point;
                }
                onReleased: event => {
                    if (!dragged) frame.map.selected(handle.modelData, frame.modelData.name);
                    else if (frame.map.draggingUid) frame.map.finishDrag(handle.mapToItem(frame.map, event.x, event.y));
                }
                onCanceled: if (frame.map.draggingUid === handle.modelData) frame.map.cancelDrag()
            }
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.RightButton
                onClicked: mouse => widgetMenu.openFor(handle, Qt.point(mouse.x, mouse.y))
            }
        }
    }
}
