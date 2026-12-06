pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.services
import qs.modules.common
// Quickshell discovers module directories from QML imports. The dynamic catalogue loads
// components by URL, so register their sibling types (such as DigitalClock and FileWidgetView).
import qs.modules.ii.background.widgets.clock
import qs.modules.ii.background.widgets.weather
import qs.modules.ii.background.widgets.files
import "DesktopWidgetGeometry.js" as Geometry

Item {
    id: root
    property var settings: Config.options.background.widgets
    property var colors: Appearance.colors
    property string wallpaper: Config.options.background.wallpaperPath
    property string screenName: ""
    property point outputOrigin
    property bool preview: false
    property bool live: true
    property bool updatesPaused: false
    property bool safetyTriggered: false
    property var arriving: null
    property var placements: ({})
    onLiveChanged: if (!live) arriving = null
    property var workArea: Geometry.workArea(width, height)
    readonly property var entries: DesktopWidgets.itemsFrom(settings, screenName)
    readonly property var instanceOrder: entries.map(entry => entry.uid)
    onInstanceOrderChanged: Qt.callLater(prunePlacements)
    function prunePlacements() {
        if (!Config.ready) return;
        for (const uid of Object.keys(placements))
            if (!instanceOrder.includes(uid)) delete placements[uid];
    }
    readonly property bool settled: {
        for (const host of children) {
            if (!host.shown || host.status === Loader.Error) continue;
            const widget = host.item;
            if (!widget || (wallpaper && widget.placementStrategy !== "free" && widget.analysisResult?.path !== wallpaper))
                return false;
        }
        return true;
    }

    function itemFor(uid) {
        for (const host of children)
            if (host.item?.instanceUid === uid) return host.item;
        return null;
    }

    function finishArrival(uid, widget) {
        if (arriving?.uid !== uid || !widget) return;
        widget.landFrom(arriving.x, arriving.y);
        arriving = null;
    }
    // Keep the last presented drag image in place until the destination delegate is ready.
    // The delegate starts at that same pixel and travels only the remaining distance to its target.
    Image {
        visible: !!root.arriving && root.live
        x: root.arriving?.x ?? 0; y: root.arriving?.y ?? 0
        width: root.arriving?.width ?? 0; height: root.arriving?.height ?? 0
        source: root.arriving?.image?.url ?? ""
        z: 1
    }

    function rectangles() {
        const result = [];
        for (const host of children) {
            const item = host.item;
            if (item?.visible && item.placedWidth > 0 && item.placedHeight > 0)
                result.push({uid:item.instanceUid, x:item.x, y:item.y, width:item.placedWidth, height:item.placedHeight});
        }
        return result;
    }

    Repeater {
        model: ScriptModel { values: root.instanceOrder }
        delegate: Loader {
            id: host
            required property string modelData
            // Look up by stable id. Updating text or geometry keeps the live widget and its focus.
            readonly property var instance: root.entries.find(entry => entry.uid === modelData)
            readonly property var options: DesktopWidgets.optionsFor(instance, root.settings, root.preview)
            readonly property bool shown: root.live && !!instance
            active: shown
            asynchronous: true
            readonly property string componentPath: instance?.type === "weather" && options.style === "card"
                ? "weather/WeatherCardWidget.qml" : (DesktopWidgets.entry(instance?.type)?.component ?? "")
            onComponentPathChanged: {
                if (!componentPath) return;
                let props = {
                    objectName: "desktopWidget-" + instance.type,
                    instanceUid: modelData, instance: Qt.binding(() => host.instance),
                    configEntry: Qt.binding(() => host.options),
                    fadeOnLoad: root.arriving?.uid !== modelData,
                    preview: root.preview, widgetActive: Qt.binding(() => !root.preview && root.live),
                    updatesPaused: Qt.binding(() => root.updatesPaused),
                    placementCanvas: root,
                    screenWidth: Qt.binding(() => root.width), screenHeight: Qt.binding(() => root.height),
                    scaledScreenWidth: Qt.binding(() => root.width), scaledScreenHeight: Qt.binding(() => root.height),
                    usableArea: Qt.binding(() => root.workArea),
                    wallpaperScale: 1, wallpaperPath: Qt.binding(() => root.wallpaper),
                    widgetSettings: Qt.binding(() => root.settings), widgetColors: Qt.binding(() => root.colors)
                };
                if (instance.type === "clock") {
                    // Only the first live clock drives the transition to the separate lock-screen clock.
                    props.screenName = Qt.binding(() => !root.preview && root.entries.find(e => e.type === "clock")?.uid === host.modelData ? root.screenName : "");
                    props.wallpaperSafetyTriggered = Qt.binding(() => root.safetyTriggered);
                }
                setSource(Qt.resolvedUrl(componentPath), props);
            }
            onLoaded: root.finishArrival(modelData, item)
            onStatusChanged: if (status === Loader.Error && root.arriving?.uid === modelData) root.arriving = null
        }
    }
}
