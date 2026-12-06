pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.ii.background.widgets

PanelWindow {
    id: overlay
    readonly property var drag: GlobalStates.desktopDragOwner
    readonly property var target: DesktopWidgets.canvases[screen?.name ?? ""]
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    WlrLayershell.namespace: "quickshell:widgetDrag"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    // These input surfaces only exist during the shell's native widget drag. A window that
    // covers the target desktop can never consume its drop.
    DropArea {
        anchors.fill: parent
        keys: ["application/x-velora-desktop-widget"]
        function position(event, entered = false) {
            const target = overlay.target;
            if (!overlay.drag?.nativeDrag || !target) { event.accepted = false; return false; }
            let point = target.mapFromItem(null, event.x, event.y);
            if (entered && !overlay.drag.nativeTracking && overlay.drag.screenName === target.screenName) {
                // Mapping the layer can produce an initial enter at the centre of its output.
                // Keep the last actual pointer position until Wayland delivers native motion.
                point = Qt.point(overlay.drag.pointerPlacement.x + overlay.drag.pressPoint.x - overlay.drag.startPoint.x,
                    overlay.drag.pointerPlacement.y + overlay.drag.pressPoint.y - overlay.drag.startPoint.y);
            }
            overlay.drag.positionDrag(target, point, true);
            event.accept(Qt.MoveAction);
            return true;
        }
        onEntered: drag => position(drag, true)
        onPositionChanged: drag => position(drag)
        onDropped: drop => {
            if (position(drop)) overlay.drag.nativeAccepted = true;
        }
    }
    WidgetAlignmentGuides {
        readonly property point origin: overlay.target?.mapToItem(null, 0, 0) ?? Qt.point(0, 0)
        x: origin.x
        y: origin.y
        width: overlay.width
        height: overlay.height
        area: overlay.target?.workArea ?? Qt.rect(0, 0, width, height)
        alignment: overlay.drag?.nativeTracking && overlay.drag.dropScreen === overlay.screen?.name ? overlay.drag.alignment : null
    }
    // Both output surfaces clip the same global image rectangle. At a shared edge each
    // displays its respective pixels, including the portion on the far side of the cursor.
    Image {
        visible: !!overlay.drag?.nativeTracking
        x: (overlay.drag?.globalImagePosition.x ?? 0) - (overlay.target?.outputOrigin.x ?? 0)
        y: (overlay.drag?.globalImagePosition.y ?? 0) - (overlay.target?.outputOrigin.y ?? 0)
        width: overlay.drag?.pressedCard?.placedWidth ?? 0
        height: overlay.drag?.pressedCard?.placedHeight ?? 0
        source: overlay.drag?.ghostImage?.url ?? ""
    }
}
