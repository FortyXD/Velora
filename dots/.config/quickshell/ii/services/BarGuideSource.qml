import QtQuick
import Quickshell
import qs
import qs.modules.common

QtObject {
    id: root
    required property Item bar
    required property var targets
    property var screen: bar.QsWindow.window?.screen
    property bool vertical: false
    required property bool atEnd
    readonly property string name: screen?.name ?? ""
    property string registeredName: ""

    function unregister() {
        if (registeredName && BarGuides.sources.get(registeredName) === root) BarGuides.sources.delete(registeredName);
        registeredName = "";
    }
    function register() {
        unregister();
        if (name) {
            BarGuides.sources.set(name, root);
            registeredName = name;
        }
    }
    onNameChanged: register()
    Component.onCompleted: register()
    Component.onDestruction: unregister()

    // The wallpaper is below the bar's layer. Paint the matching outline
    // directly on the block so it stays visible even on an opaque bar.
    property Rectangle marker: Rectangle {
        readonly property var drag: GlobalStates.desktopDragOwner
        parent: drag?.gesture && drag.dropScreen === root.name ? drag.alignment?.barRect?.item ?? null : null
        anchors.fill: parent
        visible: !!parent
        enabled: false
        z: 100
        color: "transparent"
        radius: parent?.radius ?? Math.min(width, height) * 0.25
        border.width: 2
        border.color: Appearance.colors.colPrimary
    }

    function measure(includeItems = false) {
        const panel = bar.QsWindow.window;
        if (!panel || !bar.visible || !screen) return null;
        const margins = panel.margins;
        const left = vertical && atEnd ? screen.width - panel.width - (margins?.right ?? 0) : margins?.left ?? 0;
        const top = !vertical && atEnd ? screen.height - panel.height - (margins?.bottom ?? 0) : margins?.top ?? 0;
        const rects = [];
        for (const item of targets ?? []) {
            if (!item?.visible || item.width <= 0 || item.height <= 0) continue;
            const r = item.mapToItem(null, 0, 0, item.width, item.height);
            const x = Math.max(0, left + r.x), y = Math.max(0, top + r.y);
            const right = Math.min(screen.width, left + r.x + r.width), bottom = Math.min(screen.height, top + r.y + r.height);
            if (right <= x || bottom <= y) continue;
            const rect = {x, y, width: right - x, height: bottom - y};
            if (includeItems) rect.item = item;
            rects.push(rect);
        }
        return {vertical, rects};
    }
}
