pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtCore
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.background.widgets
import "widgets/DesktopWidgetGeometry.js" as Geometry
import "widgets/files/FileLinks.js" as FileLinks

Item {
    id: root
    required property string screenName
    required property string wallpaper
    property bool safetyTriggered: false
    readonly property var monitor: HyprlandData.monitors.find(output => output.name === screenName)
    readonly property bool arranging: !!screenName && GlobalStates.desktopArrangeScreen === screenName
    readonly property bool covered: !!monitor && HyprlandData.windowList.some(w => w.monitor === monitor.id
        && w.mapped && !w.hidden && (w.fullscreen & 2) !== 0
        && (sameWorkspace(w.workspace, monitor.activeWorkspace) || sameWorkspace(w.workspace, monitor.specialWorkspace)))
    readonly property bool awake: !GlobalStates.screenLocked && (monitor?.dpmsStatus ?? true)
    // Both workspaces can be visible during a swipe. Keep their shared desktop painted as windows move over it.
    readonly property bool updatesPaused: covered && !arranging && Config.options.background.hideWhenFullscreen
    readonly property var workArea: Geometry.workArea(width, height, monitor?.reserved)
    property string selectedUid: ""
    readonly property var selected: surface.itemFor(selectedUid)
    property var pressedCard: null
    property bool gesture: false
    property bool removing: false
    property bool snapEnabled: true
    readonly property var output: Quickshell.screens.find(s => s.name === screenName)
    readonly property var otherOutputs: Quickshell.screens.filter(s => s.name !== screenName).map(s => {
        const info = HyprlandData.monitors.find(m => m.name === s.name);
        return {x: info?.x ?? s.x, y: info?.y ?? s.y, width: s.width, height: s.height};
    })
    property string dropScreen: ""
    property bool nativeDrag: false
    property bool nativeTracking: false
    property bool nativeAccepted: false
    property point dropPoint
    property var alignment: null
    property point pointerPlacement
    property point globalImagePosition
    property var ghostImage: null
    property var cursorDriver: null
    property bool cursorActive: false
    property bool cursorFailed: false
    property bool preparingImage: false
    property bool nearOutput: false
    property int grabSerial: 0
    readonly property var foreignDrag: GlobalStates.desktopDragOwner
    property point pressPoint
    property point startPoint
    property string registeredScreen: ""
    visible: awake
    focus: arranging || gesture

    function sameWorkspace(a, b) {
        if (a?.id != null && b?.id != null) return a.id === b.id;
        return !!a?.name && a.name === b?.name;
    }

    function registerOutput() {
        if (registeredScreen && DesktopWidgets.canvases[registeredScreen] === surface)
            delete DesktopWidgets.canvases[registeredScreen];
        registeredScreen = screenName;
        if (screenName) DesktopWidgets.canvases[screenName] = surface;
    }
    onScreenNameChanged: registerOutput()
    Component.onCompleted: registerOutput()
    Component.onDestruction: {
        cursorDriver?.release();
        if (DesktopWidgets.canvases[registeredScreen] === surface)
            delete DesktopWidgets.canvases[registeredScreen];
        if (GlobalStates.desktopArrangeScreen === registeredScreen) GlobalStates.desktopArrangeScreen = "";
    }
    onArrangingChanged: {
        cancelDrag();
        selectedUid = "";
        if (arranging) forceActiveFocus();
    }
    onAwakeChanged: if (!awake) cancelDrag()
    onUpdatesPausedChanged: if (updatesPaused && pressedCard) cancelDrag()
    function openSettings(section) {
        GlobalStates.desktopArrangeScreen = "";
        Quickshell.execDetached(["env", "QS_SETTINGS_PAGE=widgets", "QS_SETTINGS_SECTION=" + section,
            "qs", "-p", Quickshell.shellPath("settings.qml")]);
    }
    function showMenu(x, y, entries) {
        const point = root.mapToItem(null, x, y);
        menu.openEdge = y < height / 2 ? Edges.Bottom : Edges.Top;
        menu.openAt(root.QsWindow.window, point.x, point.y, entries);
    }
    function desktopMenu(x, y) {
        const card = cardAt(x, y);
        let entries = [];
        if (card) {
            const uid = card.instanceUid;
            entries.push({text: Translation.tr("Widget settings"), icon:"settings", action: () => openSettings(uid)},
                {text: Translation.tr("Delete widget"), icon:"delete", action: () => removeWidget(uid)});
            entries.push({type:"separator"});
        }
        entries.push({text: Translation.tr("Add widget"), icon:"add", action: () => openSettings("catalog:" + screenName)},
            {text: arranging ? Translation.tr("Done") : Translation.tr("Arrange widgets"), icon: arranging ? "check" : "grid_view",
                action: () => GlobalStates.desktopArrangeScreen = arranging ? "" : screenName});
        showMenu(x, y, entries);
    }
    function removeWidget(uid) {
        if (selectedUid === uid) selectedUid = "";
        DesktopWidgets.remove(uid, screenName);
    }
    function cardAt(x, y) {
        for (const rect of surface.rectangles().reverse()) {
            if (x >= rect.x && x <= rect.x + rect.width && y >= rect.y && y <= rect.y + rect.height)
                return surface.itemFor(rect.uid);
        }
        return null;
    }
    function clearPointer() {
        releaseCursor();
        if (GlobalStates.desktopDragOwner === root) GlobalStates.desktopDragOwner = null;
        pressedCard = null;
        gesture = false;
        removing = false;
        alignment = null;
        nativeDrag = false;
        nativeTracking = false;
        nativeAccepted = false;
        dropScreen = "";
        ghostImage = null;
        preparingImage = false;
        cursorFailed = false;
        nearOutput = false;
        grabSerial++;
    }
    function cancelDrag() {
        if (pressedCard) {
            if (nativeDrag && dropScreen !== screenName) {
                pressedCard.landFrom(pressedCard.targetX, pressedCard.targetY);
                pressedCard.reveal();
            } else {
                const point = gesture ? pointerPlacement : Qt.point(pressedCard.x, pressedCard.y);
                pressedCard.landFrom(point.x, point.y);
            }
        }
        clearPointer();
    }
    function finishDrag() {
        const card = pressedCard;
        const target = DesktopWidgets.canvases[dropScreen];
        if (!card || !gesture || !target) { cancelDrag(); return; }
        const uid = card.instanceUid;
        if (removing) {
            clearPointer();
            removeWidget(uid);
            return;
        }
        const transfer = target !== surface;
        if (transfer && target.live) {
            target.arriving = {uid, image: ghostImage, x: pointerPlacement.x, y: pointerPlacement.y,
                width: card.placedWidth, height: card.placedHeight};
        }
        DesktopWidgets.move(uid, dropScreen, dropPoint.x, dropPoint.y, screenName);
        if (transfer) {
            target.finishArrival(uid, target.itemFor(uid));
            // In a shared layout the original delegate also survives the drop.
            if (DesktopWidgets.sharedLayout) card.landFrom(card.targetX, card.targetY);
        } else card.landFrom(pointerPlacement.x, pointerPlacement.y);
        const nextEditing = arranging && transfer ? dropScreen : "";
        clearPointer();
        if (nextEditing) GlobalStates.desktopArrangeScreen = nextEditing;
    }
    function loadCursor() {
        if (cursorDriver || !output) return;
        const url = StandardPaths.locate(StandardPaths.GenericDataLocation, "velora/qt6/qml/Velora/WidgetCursor/Instance.qml");
        if (!url.toString()) return;
        const component = Qt.createComponent(url, Component.PreferSynchronous, root);
        if (component.status === Component.Ready) cursorDriver = component.createObject(root);
        component.destroy();
    }
    function releaseCursor() {
        if (cursorActive) cursorDriver.release();
        cursorActive = false;
    }
    function showCursor() {
        if (!cursorDriver || !ghostImage || !gesture || nativeDrag || cursorActive || cursorFailed) return;
        const grip = Qt.point(pressPoint.x-startPoint.x, pressPoint.y-startPoint.y);
        cursorActive = cursorDriver.begin(pressedCard, ghostImage,
            Qt.size(pressedCard.placedWidth, pressedCard.placedHeight), grip);
        cursorFailed = !cursorActive;
        if (cursorActive) pressedCard.representedByDragImage = true;
    }
    function captureCard() {
        if (ghostImage || preparingImage) return;
        const card = pressedCard, serial = grabSerial;
        const scale = Math.min(Math.ceil(output?.devicePixelRatio ?? 1),
            2048 / Math.max(1, card.placedWidth, card.placedHeight));
        preparingImage = card.grabToImage(result => {
            if (serial !== root.grabSerial || root.pressedCard !== card) return;
            root.preparingImage = false;
            root.ghostImage = result;
            if (root.nearOutput) root.startNativeDrag();
            else root.showCursor();
        }, Qt.size(Math.max(1, Math.ceil(card.placedWidth * scale)), Math.max(1, Math.ceil(card.placedHeight * scale))));
    }
    function startNativeDrag() {
        if (!ghostImage || !nearOutput || !gesture || !pressedCard || nativeDrag) return;
        // Qt's native grab keeps pointer delivery alive across wl_surfaces.
        nativeDrag = true;
        // Qt can enter a nested drag loop. Allow the drop-target windows to map first.
        Qt.callLater(() => {
            if (!root.nativeDrag || !root.pressedCard) return;
            root.releaseCursor();
            root.pressedCard.dragX = root.pointerPlacement.x;
            root.pressedCard.dragY = root.pointerPlacement.y;
            root.pressedCard.representedByDragImage = false;
            nativeSource.Drag.active = true;
        });
    }
    function followDrag(x, y) {
        gesture = true;
        positionDrag(surface, Qt.point(x, y));
        showCursor();
        if (!output || !otherOutputs.length || nativeDrag) return;
        // Keep ordinary movement in its original window, even with multiple monitors. Only
        // snapshot and acquire a cross-surface grab as the card approaches another output.
        const scene = surface.mapToItem(null, pointerPlacement.x, pointerPlacement.y);
        const left = scene.x + surface.outputOrigin.x, top = scene.y + surface.outputOrigin.y;
        const right = left + pressedCard.placedWidth, bottom = top + pressedCard.placedHeight;
        const distance = Math.min(...otherOutputs.map(s => Math.max(s.x - right, left - s.x - s.width,
            s.y - bottom, top - s.y - s.height, 0)));
        nearOutput = distance <= 64;
        if (distance <= 180) captureCard();
        startNativeDrag();
    }
    function positionDrag(target, targetPoint, fromNative = false) {
        const card = pressedCard;
        if (!card || !target) return;
        const rawX = targetPoint.x - pressPoint.x + startPoint.x, rawY = targetPoint.y - pressPoint.y + startPoint.y;
        const area = target.workArea;
        const scenePoint = target.mapToItem(null, targetPoint.x, targetPoint.y);
        const globalX = target.outputOrigin.x + scenePoint.x, globalY = target.outputOrigin.y + scenePoint.y;
        const sourceOutput = Qt.rect(surface.outputOrigin.x, surface.outputOrigin.y, output?.width ?? width, output?.height ?? height);
        removing = !Geometry.contains(sourceOutput, globalX, globalY) && !otherOutputs.some(screen => Geometry.contains(screen, globalX, globalY));
        alignment = snapEnabled && !removing ? Geometry.snapRect(rawX, rawY, card.widgetSize, area,
            target.rectangles(), card.instanceUid, 6, BarGuides.forScreen(target.screenName, target)) : null;
        dropPoint = alignment ? Qt.point(alignment.x, alignment.y)
            : Qt.point(Geometry.clamp(rawX, area.x, area.width, card.placedWidth),
                Geometry.clamp(rawY, area.y, area.height, card.placedHeight));
        if (fromNative) nativeTracking = true;
        pointerPlacement = Qt.point(rawX, rawY);
        if (nativeTracking) {
            const scene = target.mapToItem(null, rawX, rawY);
            globalImagePosition = Qt.point(target.outputOrigin.x + scene.x, target.outputOrigin.y + scene.y);
            card.representedByDragImage = true;
        }
        dropScreen = target.screenName;
        if (!nativeTracking && !cursorActive) { card.dragX = rawX; card.dragY = rawY; }
    }
    Item {
        id: nativeSource
        Drag.dragType: Drag.Automatic
        // Some compositors discard wl_surface.offset on the native drag icon. Draw our image
        // in desktop logical coordinates so the original grab point survives output crossings.
        Drag.imageSource: "data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='1' height='1'/%3E"
        Drag.supportedActions: Qt.MoveAction
        Drag.mimeData: ({"application/x-velora-desktop-widget": root.pressedCard?.instanceUid ?? ""})
        Drag.onDragFinished: {
            if (root.nativeAccepted) root.finishDrag();
            else root.cancelDrag();
        }
    }
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape) {
            if (pressedCard) cancelDrag();
            else if (arranging) GlobalStates.desktopArrangeScreen = "";
            else return;
        } else if (arranging && selected && !pressedCard) {
            const step = (event.modifiers & Qt.ShiftModifier) ? 1 : 8;
            const dx = event.key === Qt.Key_Left ? -step : event.key === Qt.Key_Right ? step : 0;
            const dy = event.key === Qt.Key_Up ? -step : event.key === Qt.Key_Down ? step : 0;
            if (!dx && !dy) return;
            DesktopWidgets.move(selectedUid, screenName,
                Geometry.clamp(selected.targetX + dx, workArea.x, workArea.width, selected.placedWidth),
                Geometry.clamp(selected.targetY + dy, workArea.y, workArea.height, selected.placedHeight));
        } else return;
        event.accepted = true;
    }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.RightButton
        onClicked: mouse => root.desktopMenu(mouse.x, mouse.y)
    }
    DropArea {
        anchors.fill: parent
        property var highlightedShelf: null
        function highlight(shelf) {
            if (highlightedShelf === shelf) return;
            if (highlightedShelf) highlightedShelf.fileDropHovered = false;
            highlightedShelf = shelf;
            if (shelf) shelf.fileDropHovered = true;
        }
        function acceptLinks(event) {
            // Native Wayland sources offer the MIME type on enter, then send URLs on drop.
            const target = root.cardAt(event.x, event.y);
            const shelf = target?.configEntryName === "fileShelf" ? target : null;
            if ((target && !shelf) || !FileLinks.acceptDrop(event)) {
                highlight(null);
                event.accepted = false;
                return false;
            }
            highlight(shelf);
            return true;
        }
        onEntered: drag => acceptLinks(drag)
        onPositionChanged: drag => acceptLinks(drag)
        onExited: highlight(null)
        onContainsDragChanged: if (!containsDrag) highlight(null)
        onDropped: drop => {
            const links = FileLinks.add([], drop.urls);
            if (!links.length) { drop.accepted = false; highlight(null); return; }
            if (!acceptLinks(drop)) return;
            const x = drop.x, y = drop.y;
            const shelf = highlightedShelf;
            highlight(null);
            if (shelf) {
                shelf.pin(links.map(entry => entry.url));
                return;
            }
            root.showMenu(x, y, [
                {text: Translation.tr("Create file shelf here"), icon:"bookmarks", action: () => {
                    const uid = DesktopWidgets.add("fileShelf", root.screenName, x, y);
                    if (uid) DesktopWidgets.setPersonal(uid, {links});
                }},
                {text: Translation.tr("Cancel"), icon:"close"}
            ]);
        }
    }
    Loader {
        anchors.fill: parent
        active: root.arranging
        sourceComponent: Canvas {
            onPaint: {
                const ctx = getContext("2d");
                ctx.clearRect(0, 0, width, height);
                ctx.fillStyle = Qt.rgba(0.55, 0.55, 0.55, 0.55);
                const area = root.workArea;
                for (let x = area.x; x < area.x + area.width; x += 16)
                    for (let y = area.y; y < area.y + area.height; y += 16) ctx.fillRect(x, y, 2, 2);
            }
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
        }
    }
    DesktopWidgetSurface {
        id: surface
        anchors.fill: parent
        screenName: root.screenName
        placements: DesktopWidgets.placementsFor(root.screenName)
        outputOrigin: Qt.point(root.monitor?.x ?? root.output?.x ?? 0, root.monitor?.y ?? root.output?.y ?? 0)
        workArea: root.workArea
        live: root.awake
        updatesPaused: root.updatesPaused
        wallpaper: root.wallpaper
        safetyTriggered: root.safetyTriggered
    }
    Rectangle {
        visible: root.arranging && !!root.selected
        x: (root.selected?.x ?? 0) - 3; y: (root.selected?.y ?? 0) - 3
        width: (root.selected?.placedWidth ?? 0) + 6; height: (root.selected?.placedHeight ?? 0) + 6
        radius: Appearance.rounding.large
        color: "transparent"; border.width: 2; border.color: Appearance.colors.colPrimary
    }
    WidgetAlignmentGuides {
        anchors.fill: parent
        alignment: root.gesture && !root.nativeTracking && root.dropScreen === root.screenName ? root.alignment : null
        area: root.workArea
    }
    MouseArea {
        id: pointer
        anchors.fill: parent
        acceptedButtons: root.arranging ? Qt.LeftButton | Qt.RightButton : Qt.LeftButton
        hoverEnabled: root.arranging || GlobalStates.superDown
        cursorShape: root.gesture ? Qt.ClosedHandCursor : hoverEnabled && root.cardAt(mouseX, mouseY) ? Qt.OpenHandCursor : Qt.ArrowCursor
        preventStealing: true
        onPressed: mouse => {
            if (root.arranging && mouse.button === Qt.RightButton) {
                root.desktopMenu(mouse.x, mouse.y);
                return;
            }
            const card = root.cardAt(mouse.x, mouse.y);
            if (!root.arranging && (!(mouse.modifiers & Qt.MetaModifier) && !GlobalStates.superDown || !card)) {
                mouse.accepted = false;
                return;
            }
            root.selectedUid = card?.instanceUid ?? "";
            if (!card) return;
            root.pressedCard = card;
            GlobalStates.desktopDragOwner = root;
            root.pressPoint = Qt.point(mouse.x, mouse.y);
            root.startPoint = Qt.point(card.x, card.y);
            card.takePointer();
            root.loadCursor();
            if (root.cursorDriver) root.captureCard();
            root.forceActiveFocus();
        }
        onPositionChanged: mouse => {
            const card = root.pressedCard;
            if (!card || root.nativeTracking || !(pressedButtons & Qt.LeftButton)) return;
            const dx = mouse.x - root.pressPoint.x, dy = mouse.y - root.pressPoint.y;
            if (!root.gesture && dx === 0 && dy === 0) return;
            root.followDrag(mouse.x, mouse.y);
        }
        onReleased: mouse => {
            if (root.nativeDrag && (nativeSource.Drag.active || root.nativeTracking)) return;
            if (root.gesture) root.positionDrag(surface, Qt.point(mouse.x, mouse.y));
            root.finishDrag();
        }
        onCanceled: if (!root.nativeDrag) root.cancelDrag()
    }
    Rectangle {
        visible: root.gesture && root.removing
        anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: root.workArea.y + 12 }
        implicitWidth: removalLabel.implicitWidth + 24
        implicitHeight: removalLabel.implicitHeight + 12
        radius: height / 2
        color: Appearance.colors.colErrorContainer
        StyledText { id: removalLabel; anchors.centerIn: parent; text: Translation.tr("Release to remove"); color: Appearance.colors.colOnErrorContainer }
    }
    Rectangle {
        visible: root.arranging
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 12 }
        width: toolbar.implicitWidth + 16; height: toolbar.implicitHeight + 12
        radius: Appearance.rounding.large
        color: Appearance.colors.colLayer1
        RowLayout {
            id: toolbar
            anchors.centerIn: parent
            RippleButtonWithIcon {
                materialIcon: "add"; mainText: Translation.tr("Add widget")
                onClicked: root.openSettings("catalog:" + root.screenName)
            }
            RippleButtonWithIcon {
                visible: !!root.selected
                materialIcon: "settings"; mainText: Translation.tr("Widget settings")
                onClicked: root.openSettings(root.selectedUid)
            }
            RippleButtonWithIcon {
                visible: !!root.selected
                materialIcon: "delete"; mainText: Translation.tr("Delete widget")
                onClicked: root.removeWidget(root.selectedUid)
            }
            RippleButtonWithIcon {
                materialIcon: root.snapEnabled ? "check_box" : "check_box_outline_blank"
                mainText: Translation.tr("Snap to grid")
                onClicked: root.snapEnabled = !root.snapEnabled
            }
            RippleButtonWithIcon {
                materialIcon: "check"; mainText: Translation.tr("Done")
                onClicked: GlobalStates.desktopArrangeScreen = ""
            }
        }
    }
    Loader {
        active: !!root.foreignDrag?.nativeDrag && !!root.output && !GlobalStates.screenLocked
        source: "DesktopWidgetDropTarget.qml"
        onLoaded: item.screen = root.output
    }
    ContextMenuPopup { id: menu; objectName: "desktopWidgetMenu" }
}
