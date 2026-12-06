"""Real QML placement dependencies and the bar inspector's popup lifecycle."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import test_connectivity_pages as pages


@unittest.skipUnless(pages.QS and pages.CARGO and pages.DBUS, 'needs the shell runtime')
class WidgetUiTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        pages.SettingsPagesTests.setUpClass()
        cls.runner = pages.SettingsPagesTests()

    def check_output(self, output):
        self.assertIn('DRIVER_PASS', output, output[-9000:])
        self.assertNotIn('CHECK_FAIL', output, output[-9000:])
        self.runner.assert_clean(output)
        self.assertNotIn('Binding loop', output)

    def test_workspace_switch_keeps_desktop_cards_mounted(self):
        config = {'background': {'widgets': {'sharedInstances': [
            dict(uid='cpu', type='systemMonitor', screen='*', x=40, y=60, size='small',
                 placementStrategy='free', options={'showCpu': True})]}}}
        self.check_output(self.runner.run_driver(r'''
import QtQuick
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.background
ShellRoot {
    id: root
    property int step: -1
    property var original
    readonly property var visits: [
        {id: 2, polling: true},                     // maximized window
        {id: 3, polling: false},                    // fullscreen window
        {id: 3, hide: false, polling: true},
        {id: 3, arrange: true, polling: true},
        {id: 1, special: "special:other", polling: true}, // fullscreen window on another output
        {id: 1, special: "special:video", polling: false},
        {id: 1, polling: true},
        {id: 1, off: true}
    ]
    function switchTo(visit) {
        Config.options.background.hideWhenFullscreen = visit.hide ?? true;
        GlobalStates.desktopArrangeScreen = visit.arrange ? "Laptop" : "";
        HyprlandData.monitors = [{id: 0, name: "Laptop", activeWorkspace: {id: visit.id, name: String(visit.id)},
            specialWorkspace: {name: visit.special ?? ""}, dpmsStatus: !visit.off, reserved: [0, 0, 0, 0]}];
    }
    function window(monitor, workspace, fullscreen) {
        return {monitor, workspace, fullscreen, mapped: true, hidden: false};
    }
    FloatingWindow {
        visible: true; implicitWidth: 900; implicitHeight: 600
        DesktopWidgetCanvas { id: canvas; anchors.fill: parent; screenName: "Laptop"; wallpaper: "" }
    }
    Timer {
        interval: 40; repeat: true; running: Config.ready
        onTriggered: {
            const card = DesktopWidgets.canvases.Laptop?.itemFor("cpu");
            if (root.step < 0) {
                if (!card || card.opacity !== 1) return;
                root.original = card;
                HyprlandData.windowList = [root.window(0, {id: 2, name: "2"}, 1),
                    root.window(0, {id: 3, name: "3"}, 2), root.window(1, {name: "special:other"}, 2),
                    root.window(0, {name: "special:video"}, 2)];
            } else {
                const visit = root.visits[root.step];
                if (visit.off) {
                    if (canvas.visible || card) { console.log("CHECK_FAIL output off kept the canvas live"); Qt.quit(); return; }
                } else if (!card || card !== root.original || !canvas.visible || !card.visible || card.opacity !== 1
                           || card.x !== 40 || card.y !== 60 || card.resources.active !== visit.polling) {
                    console.log("CHECK_FAIL card changed across workspace switch", JSON.stringify(visit)); Qt.quit(); return;
                }
            }
            if (++root.step === root.visits.length) { console.log("DRIVER_PASS"); Qt.quit(); return; }
            root.switchTo(root.visits[root.step]);
        }
    }
    Timer { interval: 8000; running: true; onTriggered: { console.log("CHECK_FAIL timeout", root.step); Qt.quit(); } }
}''', initial_config=config, tool_stubs={'hyprctl': 'echo "[]"'}))

    def test_desktop_instance_gestures_and_visibility(self):
        self.check_output(self.runner.run_driver(r'''
import QtQuick
import QtTest
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.background
ShellRoot {
    id: root
    property int step: 0
    property var oldRect
    property string duplicateUid
    property point releasePosition
    property real releaseDistance
    property var travel: []
    function check(ok, message) { if (!ok) { console.log("CHECK_FAIL " + message); Qt.quit(); } return ok; }
    TestCase { id: input; when: false }
    FrameAnimation {
        running: root.step === 7
        onTriggered: {
            const copy = DesktopWidgets.canvases["Test display"]?.itemFor(root.duplicateUid);
            if (copy) root.travel.push(Math.hypot(copy.x-copy.targetX,copy.y-copy.targetY));
        }
    }
    FloatingWindow {
        implicitWidth: 1000; implicitHeight: 700; visible: true
        DesktopWidgetCanvas { id: canvas; anchors.fill: parent; screenName: "Test display"; wallpaper: "" }
    }
    Timer {
        interval: 100; repeat: true; running: Config.ready
        onTriggered: {
            const surface = DesktopWidgets.canvases["Test display"];
            const card = surface?.itemFor("first");
            if (root.step === 0) {
                Config.options.appearance.animationSpeed = 0;
            } else if (root.step === 1) {
                if (!card || !surface.itemFor("second") || !card.width) return;
                input.mouseDrag(canvas, 70, 80, 120, 70);
                if (!root.check(card.x === 40 && card.y === 48, "ordinary drag moved a desktop widget")) return;
                input.mousePress(canvas, 70, 80, Qt.LeftButton, Qt.MetaModifier);
                input.mouseMove(canvas, 71, 81, 5, Qt.LeftButton);
                if (!root.check(card.x === 41 && card.y === 49, "first pixel of Super movement was discarded")) return;
                input.mouseMove(canvas, 4, 8, 5, Qt.LeftButton);
                if (!root.check(card.x === -26 && card.y === -24 && canvas.dropPoint.x >= 0 && canvas.dropPoint.y >= 0,
                                "card should keep its hotspot at the screen edge and clamp only the drop")) return;
                input.mouseMove(canvas, 210, 170, 15, Qt.LeftButton);
                if (!root.check(canvas.gesture && card.x !== 40 && DesktopWidgets.allItems[0].placementStrategy === "leastBusy", "Super drag was not provisional")) return;
                input.keyClick(Qt.Key_Escape);
                input.mouseRelease(canvas, 210, 170, Qt.LeftButton, Qt.MetaModifier);
                if (!root.check(card.x === 40 && DesktopWidgets.allItems[0].placementStrategy === "leastBusy", "Escape committed a drag")) return;
                input.mousePress(canvas, 70, 80, Qt.LeftButton, Qt.MetaModifier);
                input.mouseMove(canvas, 210, 170, 15, Qt.LeftButton);
                input.mouseRelease(canvas, 210, 170, Qt.LeftButton, Qt.MetaModifier);
            } else if (root.step === 2) {
                const item = DesktopWidgets.allItems[0];
                if (!root.check(item.screen === "Test display" && item.placementStrategy === "free" && item.x > 150 && card.x === item.x, "release did not persist the new placement")) return;
                if (!root.check(surface.itemFor("second").targetX === 540, "moving one clock moved its sibling")) return;
                GlobalStates.desktopArrangeScreen = "Test display";
                root.oldRect = {x:item.x, y:item.y};
                input.mouseClick(canvas, item.x + 25, item.y + 25);
                input.keyClick(Qt.Key_Right);
            } else if (root.step === 3) {
                if (!root.check(DesktopWidgets.allItems[0].x === oldRect.x + 8, "keyboard nudge did not move the selection")) return;
                GlobalStates.screenLocked = true;
            } else if (root.step === 4) {
                if (!root.check(!canvas.awake && !surface.itemFor("first") && !GlobalStates.desktopArrangeScreen, "lock kept a live widget or editor")) return;
                GlobalStates.screenLocked = false;
            } else if (root.step === 5) {
                if (!card) return;
                if (!root.check(card.x === oldRect.x + 8, "wake lost widget position")) return;
                Config.options.appearance.animationSpeed = 0.25;
                root.duplicateUid = DesktopWidgets.duplicate(card.instanceUid, canvas.screenName);
            } else if (root.step === 6) {
                const copy = surface.itemFor(root.duplicateUid);
                if (!copy) return;
                if (!root.check(copy.presentationOpacity > 0 && copy.presentationOpacity < 1 && copy.scale === 1
                                && copy.width === DesktopWidgets.extent(copy.instance).width,
                                "duplicate should fade in at its final size")) return;
                const hit = Qt.point(copy.x + 25, copy.y + 25);
                input.mousePress(canvas,hit.x,hit.y,Qt.LeftButton,Qt.MetaModifier);
                input.mouseMove(canvas,hit.x+27,hit.y+21,10,Qt.LeftButton);
                root.releasePosition = Qt.point(copy.x,copy.y);
                if (!root.check(copy.x === hit.x+2 && copy.y === hit.y-4, "card lagged behind its pointer")) return;
                input.mouseRelease(canvas,hit.x+27,hit.y+21,Qt.LeftButton,Qt.MetaModifier);
                root.releaseDistance = Math.hypot(root.releasePosition.x-copy.targetX,root.releasePosition.y-copy.targetY);
                if (!root.check(root.releaseDistance > 0 && root.releaseDistance <= 7 && Math.abs(copy.x-root.releasePosition.x) < 1,
                                "drop jumped from the pointer to its destination")) return;
            } else if (root.step === 7) {
                if (root.travel.length < 3 || root.travel[root.travel.length-1] > 0) return;
                const initial = root.releaseDistance;
                if (!root.check(root.travel.some(d=>d>0 && d<initial)
                        && root.travel.every((d,i)=> d <= (i ? root.travel[i-1] : initial) + 0.001),
                        "settle frames reversed or skipped the remaining travel: " + JSON.stringify(root.travel))) return;
                const copy = surface.itemFor(root.duplicateUid);
                copy.landFrom(copy.targetX+4,copy.targetY);
                PowerSaving.setMode("on");
            } else if (root.step === 8) {
                const copy = surface.itemFor(root.duplicateUid);
                if (!root.check(copy.presentationOpacity === 1 && copy.x === copy.targetX && !copy.motionAllowed, "energy saving kept the placement animation")) return;
                root.duplicateUid = DesktopWidgets.duplicate(copy.instanceUid, canvas.screenName);
            } else if (root.step === 9) {
                const copy = surface.itemFor(root.duplicateUid);
                if (!copy) return;
                if (!root.check(copy.presentationOpacity === 1 && !copy.motionAllowed, "energy saving animated a new widget")) return;
                const hit = Qt.point(copy.x + 12, copy.y + 12);
                input.mousePress(canvas, hit.x, hit.y, Qt.LeftButton, Qt.MetaModifier);
                input.mouseMove(canvas, -40, hit.y, 10, Qt.LeftButton);
                if (!root.check(canvas.removing && canvas.pressedCard === copy, "desktop did not mark out-of-bounds drag for removal")) return;
                input.keyClick(Qt.Key_Escape);
                input.mouseRelease(canvas, -40, hit.y, Qt.LeftButton, Qt.MetaModifier);
                if (!root.check(surface.itemFor(root.duplicateUid) && !canvas.removing, "Escape removed an out-of-bounds card")) return;
                input.mousePress(canvas, hit.x, hit.y, Qt.LeftButton, Qt.MetaModifier);
                input.mouseMove(canvas, -40, hit.y, 10, Qt.LeftButton);
                input.mouseRelease(canvas, -40, hit.y, Qt.LeftButton, Qt.MetaModifier);
            } else if (root.step === 10) {
                if (!root.check(!DesktopWidgets.allItems.some(item => item.uid === root.duplicateUid)
                                && !!card && !!surface.itemFor("second"), "desktop drop removed the wrong widgets")) return;
                const second = surface.itemFor("second");
                input.mouseClick(canvas, second.x + 5, second.y + 5, Qt.RightButton);
                const menu = input.findChild(canvas, "desktopWidgetMenu");
                const remove = menu.entries.find(entry => entry.text === Translation.tr("Delete widget"));
                if (!root.check(remove && !menu.entries.some(entry => entry.icon === "content_copy"), "desktop context menu")) return;
                menu.close();
                remove.action();
                if (!root.check(!DesktopWidgets.allItems.some(item => item.uid === "second") && !!card, "context deletion target")) return;
                console.log("DRIVER_PASS"); Qt.quit(); return;
            }
            root.step++;
        }
    }
    Timer { interval: 10000; running: true; onTriggered: {
        const surface = DesktopWidgets.canvases["Test display"];
        console.log("CHECK_FAIL canvas timeout", root.step, surface, JSON.stringify(surface?.instanceOrder), JSON.stringify(surface?.rectangles()));
        Qt.quit();
    } }
}
''', initial_config={'background': {'widgets': {'sharedLayout': False, 'instances': [
            dict(uid='first', type='clock', screen='*', x=40, y=48, placementStrategy='leastBusy', size='medium', options={}),
            dict(uid='second', type='clock', screen='Test display', x=540, y=80, placementStrategy='free', size='small', options={}),
        ]}}}))

    def test_cards_snap_to_each_others_edges_on_the_desktop_and_the_scaled_map(self):
        config = {'appearance': {'animationSpeed': 0}, 'background': {'widgets': {'sharedInstances': [
            dict(uid='shelf', type='fileShelf', size='medium', x=173, y=41, screen='*', placementStrategy='free',
                 options={'appearance': {'design': 'catalog'}}),
            dict(uid='system', type='systemMonitor', size='medium', x=530, y=370, screen='*', placementStrategy='free',
                 options={'appearance': {'design': 'catalog'}, 'showMemory': True, 'showTemperature': True, 'showDisk': True})
        ]}}}
        self.check_output(self.runner.run_driver(r'''
import QtQuick
import QtTest
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.ii.background
import qs.modules.settings
ShellRoot {
    id: root
    Component.onCompleted: Quickshell.watchFiles = false
    property int step: 0
    property point destination
    property bool editing: false
    function check(ok, label) { if (!ok) { console.log("CHECK_FAIL", label, step); Qt.quit(); } return ok; }
    TestCase { id: input; when: false }
    FloatingWindow {
        implicitWidth: 960; implicitHeight: 760; visible: true
        Item {
            anchors.fill: parent; visible: !root.editing
            DesktopWidgetCanvas { id: canvas; anchors.fill: parent; screenName: "Test display"; wallpaper: "" }
        }
        Loader { id: editor; anchors.fill: parent; active: root.editing; sourceComponent: WidgetsConfig {} }
    }
    Timer {
        interval: 100; repeat: true; running: Config.ready
        onTriggered: {
            const surface = DesktopWidgets.canvases["Test display"];
            const shelf = surface?.itemFor("shelf"), monitor = surface?.itemFor("system");
            if (!shelf || !monitor) return;
            if (!root.step) {
                if (!root.check(shelf.width === 320 && monitor.width === shelf.width && monitor.height !== shelf.height, "medium column")) return;
                input.mousePress(canvas, monitor.x + 12, monitor.y + 12, Qt.LeftButton, Qt.MetaModifier);
                input.mouseMove(canvas, shelf.x + 12 + 3, 372, 5, Qt.LeftButton);
                if (!root.check(canvas.alignment?.guideX === shelf.x && canvas.dropPoint.x === shelf.x, "desktop left guide")) return;
                input.mouseRelease(canvas, shelf.x + 12 + 3, 372, Qt.LeftButton, Qt.MetaModifier);
            } else if (root.step === 1) {
                if (!root.check(monitor.x === shelf.x && monitor.x + monitor.width === shelf.x + shelf.width, "both edges after desktop drop")) return;
                DesktopWidgets.update("system", {size: "small"});
                root.editing = true;
            } else {
                const map = input.findChild(editor.item, "desktopWidgetMap");
                const frame = map?.frameFor("Test display"), handle = frame?.handleFor("system");
                if (!handle?.previewItem || handle.previewItem.width !== 256) return;
                if (root.step === 2) {
                    editor.item.select("system");
                } else if (root.step === 3) {
                    const grip = handle.mapToItem(map, 8, 8);
                    root.destination = frame.mapToItem(map, (shelf.x + shelf.width - monitor.width + 3) * map.ratio + 8,
                        (shelf.y + shelf.height + 2) * map.ratio + 8);
                    input.mousePress(map, grip.x, grip.y);
                    input.mouseMove(map, (grip.x + root.destination.x)/2, (grip.y + root.destination.y)/2, 5, Qt.LeftButton);
                    input.mouseMove(map, root.destination.x, root.destination.y, 5, Qt.LeftButton);
                } else if (root.step === 4) {
                    if (!root.check(map.draggingUid === "system" && map.alignment?.guideX === shelf.x + shelf.width
                            && map.alignment.guideY === shelf.y + shelf.height, "map right and bottom guides")) return;
                    input.mouseRelease(map, root.destination.x, root.destination.y);
                } else {
                    const saved = DesktopWidgets.allItems.find(item => item.uid === "system");
                    if (!root.check(saved.x + monitor.width === shelf.x + shelf.width && saved.y === shelf.y + shelf.height
                            && monitor.x === saved.x && handle.previewItem.x === saved.x, "map and desktop disagree after drop")) return;
                    console.log("DRIVER_PASS"); Qt.quit(); return;
                }
            }
            root.step++;
        }
    }
    Timer { interval: 8000; running: true; onTriggered: { console.log("CHECK_FAIL timeout", root.step); Qt.quit(); } }
}
''', initial_config=config, screen_size=(960, 760)))

    def test_bar_block_edges_and_centers_guide_the_desktop_and_map(self):
        config = {'appearance': {'animationSpeed': 0}, 'background': {'widgets': {'sharedInstances': [
            dict(uid='card', type='note', size='small', x=570, y=380, screen='*', placementStrategy='free', options={})
        ]}}}
        self.check_output(self.runner.run_driver(r'''
import QtQuick
import QtTest
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.ii.background
import qs.modules.settings
ShellRoot {
    id: root
    property int step: 0
    property bool vertical: false
    property int length: 179
    property point destination
    function check(ok, label) { if (!ok) { console.log("CHECK_FAIL", label, step); Qt.quit(); } return ok; }
    TestCase { id: input; when: false }
    FloatingWindow {
        implicitWidth: 960; implicitHeight: 760; visible: true
        DesktopWidgetCanvas { id: canvas; anchors.fill: parent; screenName: "Test display"; wallpaper: "" }
        Item {
            id: bar
            anchors.fill: parent
            Rectangle {
                id: block
                x: root.vertical ? 4 : 193; y: root.vertical ? 251 : 4
                width: root.vertical ? 38 : root.length; height: root.vertical ? root.length : 32
            }
            Item { id: hidden; width: 90; height: 40; visible: false }
            BarGuideSource { id: guideSource; bar: bar; targets: [block, hidden]; vertical: root.vertical; atEnd: false }
        }
        Loader { id: editor; anchors.fill: parent; active: root.vertical; sourceComponent: WidgetsConfig {} }
    }
    Timer {
        interval: 100; repeat: true; running: Config.ready
        onTriggered: {
            const card = DesktopWidgets.canvases["Test display"]?.itemFor("card");
            if (!card) return;
            const guides = BarGuides.snapshot()["Test display"];
            if (root.step === 0) {
                if (!root.check(guides?.rects.length === 1 && guides.rects[0].x === block.x
                        && !BarGuides.forScreen("Other"), "visible block on its own output")) return;
                const right = block.x + root.length;
                const x = right - card.width + 3 + 9;
                input.mousePress(canvas, card.x + 9, card.y + 9, Qt.LeftButton, Qt.MetaModifier);
                input.mouseMove(canvas, x, 350, 10, Qt.LeftButton);
                const mark = input.findChild(canvas, "alignedBarBlock");
                if (!root.check(canvas.alignment?.guideX === right && canvas.dropPoint.x + card.width === right
                        && mark.visible && mark.width === block.width && guideSource.marker.parent === block
                        && guideSource.marker.visible && canvas.alignment.guideY === null, "horizontal bar edge and marker")) return;
                input.mouseRelease(canvas, x, 350, Qt.LeftButton, Qt.MetaModifier);
                if (!root.check(!guideSource.marker.visible, "bar stayed highlighted after dropping the card")) return;
                root.vertical = true; root.length = 221;
            } else {
                const map = input.findChild(editor.item, "desktopWidgetMap");
                const frame = map?.frameFor("Test display"), handle = frame?.handleFor("card");
                if (!handle?.previewItem) return;
                const center = block.y + block.height / 2;
                const y = Math.round(center - card.height / 2);
                if (root.step === 1) {
                    if (!root.check(guides.vertical && guides.rects[0].height === root.length, "updated orientation and block length")) return;
                    const grip = handle.mapToItem(map, 4, 4);
                    root.destination = frame.mapToItem(map, 480 * map.ratio + 4, (y + 3) * map.ratio + 4);
                    input.mousePress(map, grip.x, grip.y);
                    input.mouseMove(map, (grip.x + root.destination.x) / 2, (grip.y + root.destination.y) / 2, 5, Qt.LeftButton);
                    input.mouseMove(map, root.destination.x, root.destination.y, 5, Qt.LeftButton);
                } else if (root.step === 2) {
                    const mark = input.findChild(frame, "alignedBarBlock");
                    if (!root.check(map.alignment?.guideY === center && map.alignment.y === y && map.alignment.guideX === null
                            && mark.visible && Math.abs(mark.height - block.height * map.ratio) < 1, "vertical bar center and map marker")) return;
                    input.mouseRelease(map, root.destination.x, root.destination.y);
                } else {
                    if (!root.check(card.y === y && handle.previewItem.y === y, "map and desktop disagree after bar snap")) return;
                    console.log("DRIVER_PASS"); Qt.quit(); return;
                }
            }
            root.step++;
        }
    }
    Timer { interval: 7000; running: true; onTriggered: { console.log("CHECK_FAIL bar timeout", root.step); Qt.quit(); } }
}
''', initial_config=config, screen_size=(960, 760)))

    def test_desktop_widget_catalog_drop_and_instance_inspector(self):
        driver = r'''
import QtQuick
import QtTest
import Quickshell
import qs.modules.settings
import qs.modules.common
import qs.services
ShellRoot {
    id: root
    property int step: 0
    Component.onCompleted: Quickshell.watchFiles = false
    property var notes: []
    property string pinnedUid: ""
    TestCase { id: input; when: false }
    function check(ok, message) { if (!ok) { console.log("CHECK_FAIL " + message); Qt.quit(); } return ok; }
    function findTitle(node,title) {
        if (node.title === title || node.label === title) return node;
        for (const child of node.children ?? []) {
            const found = findTitle(child,title);
            if (found) return found;
        }
        return null;
    }
    FloatingWindow {
        visible: true; implicitWidth: 1050; implicitHeight: 760
        WidgetsConfig { id: page; anchors.fill: parent }
    }
    Timer { interval: 190; repeat: true; running: true
        onTriggered: {
            if (!Config.ready) return;
            if (root.step === 0) {
                page.showCatalog("");
                if (!root.check(page.galleryOpen, "catalog")) return;
            } else if (root.step === 1) {
                const catalog = input.findChild(page, "desktopWidgetCatalog");
                catalog.query = "shelf";
                const tile = catalog.tileFor("fileShelf");
                if (!root.check(tile && tile.width > 30, "gallery filters")) return;
                const map = input.findChild(page,"desktopWidgetMap");
                const point = tile.mapFromItem(map,map.width / 2, map.height / 2);
                input.mousePress(tile,15,12,Qt.LeftButton);
                input.mouseMove(tile,29,25);
                input.mouseMove(tile,point.x,point.y);
            } else if (root.step === 2) {
                const catalog = input.findChild(page, "desktopWidgetCatalog");
                const tile = catalog.tileFor("fileShelf");
                const map = input.findChild(page,"desktopWidgetMap");
                const point = tile.mapFromItem(map,map.width / 2,map.height / 2);
                input.mouseRelease(tile,point.x,point.y,Qt.LeftButton);
                if (!root.check(page.selected?.type === "fileShelf" && page.selected.x > 300, "gallery drop "+page.selected?.x)) return;
                root.pinnedUid = page.selectedUid;
            } else if (root.step === 3) {
                page.add("note",200,80);
                root.notes.push(page.selectedUid);
                page.add("note",500,100);
                root.notes.push(page.selectedUid);
            } else if (root.step === 4) {
                const title = page.resolveSearchItem({searchWidgetType:"note",title:"Title"});
                if (!root.check(title?.committed && title.savedValue === "", "find note title")) return;
                title.committed("Recipes");
                if (!root.check(DesktopWidgets.optionsFor(page.selected).title === "Recipes","save note title")) return;
                const others = DesktopWidgets.allItems.filter(x=>x.type==="note" && x.uid!==page.selectedUid);
                if (!root.check(root.notes.includes(page.selectedUid) && others.length === 1 && !DesktopWidgets.optionsFor(others[0]).title,
                                "independent notes " + JSON.stringify([root.notes, page.selectedUid, others]))) return;
                DesktopWidgets.remove(page.selectedUid);
                page.select(root.pinnedUid);
            } else if (root.step === 5) {
                const handle = input.findChild(page, "desktopMapItem-" + root.pinnedUid);
                const x = page.selected.x;
                handle.forceActiveFocus();
                input.keyClick(Qt.Key_Left);
                const first = page.selected.x;
                input.keyClick(Qt.Key_Left, Qt.ShiftModifier);
                if (!root.check(first === x - 8 && page.selected.x === x - 9,
                                "coarse and fine keyboard movement " + [x, first, page.selected.x, handle.activeFocus])) return;
                const form = root.findTitle(page, "Pinned files");
                if (!root.check(form?.addLinks, "file form")) return;
                form.addLinks(["file:///tmp/one%20two","file:///tmp/one%20two"]);
                if (!root.check(DesktopWidgets.personalFor(root.pinnedUid).links?.length===1,"pin and deduplicate")) return;
            } else if (root.step <= 5+DesktopWidgets.catalog.length) {
                const type = DesktopWidgets.catalog[root.step-6].type;
                page.add(type,-1,-1);
                if (!root.check(page.selected?.type === type, "add " + type)) return;
            } else {
                page.select(DesktopWidgets.allItems.find(item => item.type === "favorites").uid);
                const edit = input.findChild(page, "editFavoriteApps"), picker = input.findChild(page, "favoriteSettingsPicker");
                if (!edit || !picker) return;
                if (!picker.visible) { edit.click(); return; }
                if (!picker.opened || !picker.apps.length) return;
                const index = picker.apps.findIndex(app => app.name === "Widget Picker Fixture");
                if (!root.check(index >= 0, "choose installed apps from widget settings")) return;
                const id = picker.apps[index].id;
                picker.choose(index);
                if (!root.check(LauncherApps.isPinned(id), "settings did not pin the application")) return;
                picker.choose(index);
                if (!root.check(!LauncherApps.isPinned(id), "settings did not unpin the application")) return;
                picker.close();
                page.navigateToSection("catalog:Test display");
                if (!root.check(page.galleryOpen, "link")) return;
                console.log("DRIVER_PASS"); Qt.quit();
            }
            root.step++;
        }
    }
    Timer { interval: 10000; running: true; onTriggered: Qt.quit() }
}'''
        with tempfile.TemporaryDirectory() as directory:
            applications = Path(directory) / 'applications'
            applications.mkdir()
            (applications / 'velora-picker-fixture.desktop').write_text(
                '[Desktop Entry]\nType=Application\nName=Widget Picker Fixture\nExec=/usr/bin/true\n')
            with patch.dict(os.environ, {'XDG_DATA_DIRS': directory + ':/usr/share'}):
                self.check_output(self.runner.run_driver(driver, screen_size=(1280, 800)))

    def test_desktop_catalog_uses_the_page_width_and_accessible_add_buttons(self):
        driver = r'''
import QtQuick
import QtTest
import Quickshell
import qs.modules.settings
import qs.modules.common
import qs.services
ShellRoot {
    id: root
    Component.onCompleted: Quickshell.watchFiles = false
    property int step: 0
    property bool compact: false
    property bool shortViewport: false
    property point mapOrigin
    TestCase { id: input; when: false }
    function check(ok, message) { if (!ok) { console.log("CHECK_FAIL " + message); Qt.quit(); } return ok; }
    FloatingWindow {
        id: window
        visible: true; implicitWidth: 1060; implicitHeight: 780
        WidgetsConfig { id: page; width: root.compact ? 770 : 1060; height: root.shortViewport ? 400 : parent.height }
    }
    Timer {
        interval: 170; running: true; repeat: true
        onTriggered: {
            if (!Config.ready) return;
            const catalog = input.findChild(page, "desktopWidgetCatalog");
            const map = input.findChild(page,"desktopWidgetMap");
            if (root.step === 0) {
                if (!root.check(catalog.visible && catalog.query === "" && !page.canNavigateBack && page.records.length === 0,
                                "empty desktop opens directly to the full catalog")) return;
            } else if (root.step === 1) {
                const shelf = catalog.tileFor("fileShelf");
                const pane = input.findChild(page, "desktopWidgetControls");
                if (!root.check(catalog.columns === 4 && Math.abs(catalog.width-map.width) < 1
                    && shelf.width >= 215 && page.scrollerOf(shelf) === pane && !page.interactive,
                    "full width four columns with one scrolling pane")) return;
                root.mapOrigin = map.mapToItem(page,0,0);
                pane.contentY = pane.contentHeight - pane.height;
            } else if (root.step === 2) {
                const pane = input.findChild(page, "desktopWidgetControls");
                const current = map.mapToItem(page,0,0);
                const button = input.findChild(catalog.tileFor("systemMonitor"), "addDesktopWidget-systemMonitor");
                if (!root.check(pane.contentY > 0 && current.y === root.mapOrigin.y && map.y + map.height < page.height,
                                "fixed map at bottom of catalog")) return;
                input.mouseClick(button, button.width/2, button.height/2);
                if (!root.check(page.selected?.type === "systemMonitor", "mouse add button")) return;
                root.compact = true;
                page.showCatalog("Tasks");
            } else if (root.step === 3) {
                const button = input.findChild(catalog.tileFor("tasks"), "addDesktopWidget-tasks");
                if (!root.check(catalog.columns === 3 && button?.text.length > 0 && button.focusPolicy === Qt.StrongFocus,
                                "three columns with labelled add button " + [page.width,catalog.columns,button?.text])) return;
                button.forceActiveFocus(Qt.TabFocusReason);
                input.keyClick(Qt.Key_Return);
                if (!root.check(page.selected?.type === "tasks", "keyboard add button")) return;
                const selector = input.findChild(page, "desktopWidgetSelector");
                if (!root.check(selector.visible && selector.height <= 40 && selector.options.length === 2
                        && selector.currentValue === page.selectedUid && !input.findChild(page, "duplicateDesktopWidget"), "compact instance selector")) return;
                selector.selected(selector.options.find(option => option.value !== page.selectedUid).value);
                if (!root.check(page.selected?.type === "systemMonitor", "switch widgets from the selector")) return;
                input.findChild(page, "backToWidgetCatalog").clicked();
                if (!root.check(catalog.visible && !page.selectedUid && catalog.query === "", "return to catalog")) return;
                root.shortViewport = true;
            } else if (root.step === 4) {
                const pane = input.findChild(page,"desktopWidgetControls");
                if (!root.check(pane.height > 120 && map.height >= 80 && pane.contentY === 0, "controls available in short viewport")) return;
                console.log("DRIVER_PASS"); Qt.quit();
            }
            root.step++;
        }
    }
    Timer { interval: 7000; running: true; onTriggered: Qt.quit() }
}'''
        self.check_output(self.runner.run_driver(driver, screen_size=(1280, 800),
                                                initial_config={'background': {'widgets': {'instances': []}}}))

    def test_settings_map_moves_and_duplicates_across_outputs(self):
        driver = r'''
import QtQuick
import QtTest
import Quickshell
import qs.modules.settings
import qs.modules.common
import qs.services
ShellRoot {
    id: root
    Component.onCompleted: Quickshell.watchFiles = false
    property int step: 0
    property string original: ""
    property string copy: ""
    property var pressedHandle: null
    property point targetPoint
    property bool intermediateFrame: false
    property bool reducedFrame: false
    Timer {
        interval: 16; repeat: true; running: root.step === 4 || root.step === 5
        onTriggered: {
            const map = input.findChild(page, "desktopWidgetMap");
            const progress = map?.frameFor("Laptop")?.handleFor(root.copy)?.progress;
            if (!(progress > 0 && progress < 1)) return;
            if (root.step === 4) root.intermediateFrame = true;
            else root.reducedFrame = true;
        }
    }
    TestCase { id: input; when: false }
    function check(ok, message) { if (!ok) { console.log("CHECK_FAIL " + message); Qt.quit(); } return ok; }
    FloatingWindow {
        visible: true; implicitWidth: 1050; implicitHeight: 760
        WidgetsConfig { id: page; anchors.fill: parent }
    }
    Timer {
        interval: 170; repeat: true; running: true
        onTriggered: {
            if (!Config.ready) return;
            const map = input.findChild(page, "desktopWidgetMap");
            const left = map.frameFor("Laptop"), right = map.frameFor("External");
            if (!root.check(left && right, "missing virtual monitors " + JSON.stringify(page.screens))) return;
            if (root.step === 0) {
                if (!root.check(right.x > left.x && right.y < left.y && Math.abs(right.width / left.width - 2560 / 1920) < 0.01 &&
                                left.x <= 9 && map.width-right.x-right.width <= 9, "logical displays fill the overview")) return;
                input.mouseClick(left, left.width * .85, left.height * .8);
                if (!root.check(page.screenName === "Laptop", "click monitor")) return;
                page.add("note", 120, 140);
                root.original = page.selectedUid;
                DesktopWidgets.setOption(root.original, "text", "blueberries");
            } else if (root.step === 1) {
                const handle = left.handleFor(root.original);
                if (!root.check(handle && !!handle.previewItem, "note preview")) return;
                root.pressedHandle = handle;
                const p = handle.mapFromItem(right, right.width * .4, right.height * .5);
                root.targetPoint = p;
                input.mousePress(handle, 5, 6);
                input.mouseMove(handle, 24, 21);
                input.mouseMove(handle, p.x, p.y);
            } else if (root.step === 2) {
                if (!root.check(map.draggingUid === root.original && map.dropFrame === right && map.grab.x >= 4
                                && map.grab.x <= 6 && map.grab.y >= 5 && map.grab.y <= 7, "grab point and destination")) return;
                input.mouseRelease(root.pressedHandle, root.targetPoint.x, root.targetPoint.y);
                if (!root.check(page.selected?.screen === "External" && !left.handleFor(root.original), "move across monitors")) return;
                const expected = right.modelData.width * .4 - 5 / map.ratio;
                if (!root.check(Math.abs(page.selected.x - expected) < 12, "output-local drop coordinate " + page.selected.x)) return;
            } else if (root.step === 3) {
                const duplicate = input.findChild(page, "duplicateWidgetTo-Laptop");
                if (!root.check(duplicate && duplicate.visible, "copy to other monitor button")) return;
                duplicate.clicked();
                root.copy = page.selectedUid;
                if (!root.check(root.original !== root.copy && page.selected.screen === "Laptop" &&
                                DesktopWidgets.optionsFor(page.selected).text === "blueberries", "copy content")) return;
                DesktopWidgets.setOption(root.copy, "text", "pears");
                const first = DesktopWidgets.allItems.find(item => item.uid === root.original);
                if (!root.check(DesktopWidgets.optionsFor(first).text === "blueberries", "independent copies")) return;
            } else if (root.step === 4) {
                const arriving = left.handleFor(root.copy);
                if (!root.intermediateFrame || !arriving || arriving.progress < 1) return;
                if (!root.check(arriving.progress === 1 && !arriving.snapOffset && !map.arrivalUid,
                                "duplicate fades at its destination and settles")) return;
                const move = input.findChild(page, "moveWidgetTo-External");
                move.clicked();
                if (!root.check(page.selected.screen === "External", "move button")) return;
                Config.options.appearance.animationSpeed = 0;
                map.remember(root.copy, "Laptop", Qt.point(10, 10));
                if (!root.check(map.motionDuration === 0 && !map.arrivalUid, "disabled animations")) return;
                Config.options.appearance.animationSpeed = 1;
                Config.options.powerSaving.override = "on";
                if (!root.check(map.motionDuration === 0, "power saver animations")) return;
                root.copy = DesktopWidgets.duplicate(root.original, "Laptop");
                map.remember(root.copy, "Laptop", Qt.point(32, 32));
            } else if (root.step === 5) {
                const placed = left.handleFor(root.copy);
                if (!root.check(placed?.progress === 1 && !root.reducedFrame && !map.arrivalUid, "immediate placement with power saving")) return;
                input.mouseClick(left, left.width * .85, left.height * .8);
                root.targetPoint = Qt.point(left.width,left.height);
                const zoom = input.findChild(page,"enlargeDesktopWidgetMap");
                input.mouseClick(zoom,zoom.width/2,zoom.height/2);
            } else if (root.step === 6) {
                const image = input.findChild(left,"mapWallpaper-Laptop");
                if (!root.check(map.enlarged && left.visible && !right.visible && left.width > root.targetPoint.x * 1.6 &&
                                image.mipmap && image.smooth && image.sourceSize.width >= left.width,
                                "enlarged output with full resolution wallpaper")) return;
                page.navigateBack();
            } else if (root.step === 7) {
                if (!root.check(left.visible && right.visible && Math.abs(left.width - root.targetPoint.x) < 1,
                                "return to the same multi-screen layout")) return;
                console.log("DRIVER_PASS"); Qt.quit();
            }
            root.step++;
        }
    }
    Timer { interval: 9000; running: true; onTriggered: { console.log("CHECK_FAIL timeout, step " + root.step); Qt.quit(); } }
}'''
        screens = [
            {'name': 'Laptop', 'x': -1920, 'y': 360, 'width': 1920, 'height': 1080, 'logicalDpi': 96},
            {'name': 'External', 'x': 0, 'y': 0, 'width': 2560, 'height': 1440, 'logicalDpi': 96},
        ]
        self.check_output(self.runner.run_driver(driver, screens=screens,
                                                initial_config={'background': {'widgets': {'sharedLayout': False}}}))

    def test_release_outside_all_monitor_frames_removes_only_the_dragged_copy(self):
        screens = [dict(name='Left', x=0, y=0, width=800, height=600, logicalDpi=96),
                   dict(name='Right', x=960, y=80, width=800, height=600, logicalDpi=96)]
        config = {'background': {'widgets': {'sharedLayout': False, 'instances': [
            dict(uid='shared-note', type='note', screen='*', x=140, y=160, size='medium', placementStrategy='free', options={})]}}}
        self.check_output(self.runner.run_driver(r'''
import QtQuick
import QtTest
import Quickshell
import qs.modules.settings
import qs.modules.common
import qs.services
ShellRoot {
    id: root
    property int step: 0
    property string sharedUid
    TestCase { id: input; when: false }
    FloatingWindow {
        implicitWidth: 1050; implicitHeight: 760; visible: true
        WidgetsConfig { id: page; anchors.fill: parent }
    }
    function check(ok, label) { if (!ok) { console.log("CHECK_FAIL", label); Qt.quit(); } return ok; }
    function dragOut(handle, map, point) {
        const to = handle.mapFromItem(map, point.x, point.y);
        input.mousePress(handle, 4, 4);
        input.mouseMove(handle, 22, 18);
        input.mouseMove(handle, to.x, to.y);
        return to;
    }
    Timer {
        interval: 120; running: Config.ready && DesktopWidgets.personalLoaded; repeat: true
        onTriggered: {
            const map = input.findChild(page, "desktopWidgetMap");
            const left = map.frameFor("Left"), right = map.frameFor("Right");
            const uid = root.sharedUid || "shared-note";
            const handle = left?.handleFor(uid);
            if (!root.step) {
                if (!handle?.previewItem || !right) return;
                Config.options.appearance.animationSpeed = 0;
                page.select(uid, "Left");
                DesktopWidgets.setOption(uid, "text", "left and right");
            } else if (root.step <= 2) {
                const gap = Qt.point((left.x + left.width + right.x) / 2, left.y + left.height / 2);
                const at = root.dragOut(handle, map, gap);
                if (!root.check(map.removing && DesktopWidgets.allItems.length === 1, "premature removal in gap")) return;
                if (root.step === 1) {
                    input.mouseMove(handle, 8, 8);
                    if (!root.check(!map.removing && map.dropFrame === left, "return inside a screen")) return;
                    input.mouseMove(handle, at.x, at.y);
                    input.keyClick(Qt.Key_Escape);
                }
                input.mouseRelease(handle, at.x, at.y);
                if (root.step === 1 && !root.check(left.handleFor(uid) && !map.draggingUid, "Escape removed an instance")) return;
            } else if (root.step === 3) {
                const items = DesktopWidgets.allItems;
                if (!root.check(!handle && !page.selectedUid && items.length === 1 && items[0].screen === "Right"
                        && DesktopWidgets.optionsFor(items[0]).text === "left and right", "removed a sibling or kept stale selection")) return;
                DesktopWidgets.setSharedLayout(true, "Left");
                page.add("tasks", 80, 90, "Left");
                root.sharedUid = page.selectedUid;
            } else if (root.step === 4) {
                if (!handle?.previewItem) return;
                const to = root.dragOut(handle, map, Qt.point(map.width / 2, map.height + 28));
                if (!root.check(map.removing, "no removal feedback past the preview")) return;
                input.mouseRelease(handle, to.x, to.y);
            } else if (root.step === 5) {
                if (!root.check(!DesktopWidgets.allItems.some(item => item.uid === uid) && !page.selectedUid,
                        "shared instance survived drop outside map")) return;
                page.add("note", 80, 90, "Left");
                root.sharedUid = page.selectedUid;
                page.showCatalog("");
            } else {
                if (!handle?.previewItem) return;
                input.mouseClick(handle, handle.width / 2, handle.height / 2, Qt.RightButton);
                const menu = input.findChild(left, "widgetMapMenu");
                if (!root.check(menu.visible && menu.targetUid === uid && !map.draggingUid, "map context target")) return;
                const remove = input.findChild(menu, "deleteMapWidget");
                remove.click();
                if (!root.check(!DesktopWidgets.allItems.some(item => item.uid === uid), "map context deletion")) return;
                console.log("DRIVER_PASS"); Qt.quit(); return;
            }
            root.step++;
        }
    }
    Timer { interval: 7000; running: true; onTriggered: { console.log("CHECK_FAIL timeout", root.step); Qt.quit(); } }
}
''', screens=screens, initial_config=config))

    def test_shared_layout_expands_in_place_and_survives_restart(self):
        screens = [dict(name='Laptop', x=-1920, y=360, width=1920, height=1080, logicalDpi=96),
                   dict(name='External', x=0, y=0, width=2560, height=1440, logicalDpi=96)]
        driver = r'''
import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.settings
ShellRoot {
    id: root
    Component.onCompleted: Quickshell.watchFiles = false
    property int step: 0
    property string original
    property real mapTop
    property real mapHeight
    property real startWidth
    property bool revealed: false
    property bool restarted: false
    property bool sendingInput: false
    TestCase { id: input; when: false }
    FileView { id: saved; path: Config.filePath; blockLoading: true }
    FloatingWindow {
        visible: true; implicitWidth: 812; implicitHeight: 760
        WidgetsConfig { id: page; anchors.fill: parent }
    }
    function check(ok, text) { if (!ok) { console.log("CHECK_FAIL " + text); Qt.quit(); } return ok; }
    Timer {
        interval: 16; repeat: true; running: true
        onTriggered: {
            if (!Config.ready || root.sendingInput) return;
            const map = input.findChild(page,"desktopWidgetMap");
            const toggle = input.findChild(page,"sharedDesktopWidgetLayout");
            if (!map || !toggle) return;
            if (root.restarted) {
                if (!root.check(!page.sharedLayout && !toggle.Accessible.checked && map.outputs.length === 2
                    && DesktopWidgets.itemsForScreen("Laptop").some(i=>i.type==="note"), "restored individual layouts")) return;
                console.log("DRIVER_PASS"); Qt.quit(); return;
            }
            if (root.step === 0) {
                if (!root.check(page.sharedLayout && toggle.Accessible.checked && map.outputs.length === 1 && map.splitProgress === 0,
                                "one common screen by default")) return;
                page.pickScreen("Laptop");
                page.add("note",160,200);
                root.original = page.selectedUid;
                root.step++; return;
            }
            const ref = map.frameFor("Laptop");
            if (root.step === 1) {
                const selector = input.findChild(page,"desktopWidgetSelector");
                if (!root.check(ref && !map.frameFor("External") && selector.currentValue === root.original
                                && !input.findChild(page,"duplicateDesktopWidget") && !input.findChild(page,"duplicateWidgetTo-External"),
                                "only relevant commands in shared mode")) return;
                root.sendingInput = true;
                if (!root.check(DesktopWidgets.itemsForScreen("External").some(item => item.uid === root.original),
                    "shared widget applies to all screens")) return;
                root.mapTop = map.mapToItem(page,0,0).y;
                root.mapHeight = map.height;
                root.startWidth = ref.width;
                input.mouseClick(toggle,toggle.width/2,toggle.height/2,Qt.LeftButton,Qt.NoModifier,0);
                root.step++; root.sendingInput = false; return;
            }
            const other = map.frameFor("External");
            if (root.step === 2) {
                if (!root.check(root.mapTop === map.mapToItem(page,0,0).y && root.mapHeight === map.height
                                && page.screenName === "Laptop", "pinned map and selected monitor preserved")) return;
                if (map.splitProgress > 0 && map.splitProgress < 1 && other && other.opacity > 0 && other.opacity < 1
                    && ref.width < root.startWidth - 1) root.revealed = true;
                if (map.splitProgress < 1) return;
                if (!root.check(!page.sharedLayout && root.revealed && other.opacity === 1 && map.outputs.length === 2,
                                "continuous two-display reveal")) return;
                Config.options.powerSaving.override = "on";
                root.sendingInput = true;
                input.mouseClick(toggle,toggle.width/2,toggle.height/2,Qt.LeftButton,Qt.NoModifier,0);
                if (!root.check(page.sharedLayout && map.splitProgress === 0 && map.outputs.length === 1 && !map.frameFor("External"),
                                "instant shared view in reduced motion")) return;
                toggle.forceActiveFocus(Qt.TabFocusReason);
                input.keyClick(Qt.Key_Return,Qt.NoModifier,0);
                if (!root.check(!page.sharedLayout && map.splitProgress === 1, "keyboard switch without motion")) return;
                root.step++; root.sendingInput = false; return;
            }
            saved.reload();
            if (!saved.text()) return;
            const settings = JSON.parse(saved.text()).background?.widgets;
            if (settings?.sharedLayout !== false || !settings?.instances?.length) return;
            console.log("SAVED_WIDGETS " + JSON.stringify(settings)); console.log("DRIVER_PASS"); Qt.quit();
        }
    }
    Timer { interval: 7500; running: true; onTriggered: { console.log("CHECK_FAIL timeout " + root.step); Qt.quit(); } }
}'''
        output = self.runner.run_driver(driver, screens=screens, initial_config={'background': {'widgets': {'instances': []}}})
        self.check_output(output)
        stored = json.loads(next(line.split('SAVED_WIDGETS ', 1)[1] for line in output.splitlines() if 'SAVED_WIDGETS ' in line))
        restarted = self.runner.run_driver(driver.replace('property bool restarted: false', 'property bool restarted: true'),
                                           screens=screens, initial_config={'background': {'widgets': stored}})
        self.check_output(restarted)

    def test_overview_aligns_fractional_and_portrait_outputs(self):
        screens = [
            dict(name='Laptop', x=0, y=0, width=1920, height=1080, logicalDpi=96),
            dict(name='Portrait', x=1920, y=-180, width=1440, height=2560, logicalDpi=96),
        ]
        monitors = [dict(name='Laptop', x=0, y=0, scale=1.5, reserved=[0, 0, 0, 0]),
                    dict(name='Portrait', x=1280, y=-180, scale=1, reserved=[0, 24, 0, 0])]
        hyprctl = 'case "$1" in monitors) echo \'' + json.dumps(monitors) + '\';; *) echo "[]";; esac'
        with patch.dict(os.environ, {'QT_SCREEN_SCALE_FACTORS': 'Laptop=1.5;Portrait=1'}):
            output = self.runner.run_driver(r'''
import QtQuick
import QtTest
import Quickshell
import qs.services
import qs.modules.settings
ShellRoot {
    TestCase { id: input; when: false }
    FloatingWindow {
        visible: true; implicitWidth: 812; implicitHeight: 760
        WidgetsConfig { id: page; anchors.fill: parent }
    }
    Timer {
        interval: 120; running: true; repeat: true
        onTriggered: {
            if (HyprlandData.monitors.length !== 2) return;
            const map = input.findChild(page,"desktopWidgetMap");
            const laptop = map.frameFor("Laptop"), portrait = map.frameFor("Portrait");
            const image = input.findChild(portrait,"mapWallpaper-Portrait");
            if (!image || image.status !== Image.Ready) return;
            const logical = laptop.modelData.width === 1280 && laptop.modelData.height === 720;
            const edges = Math.abs(laptop.x + laptop.width - portrait.x) < 0.1
                && portrait.y < laptop.y && portrait.y >= 0 && portrait.y + portrait.height <= map.height;
            const detail = portrait.clip && image.mipmap && image.smooth &&
                image.sourceSize.width >= portrait.height * 16/9 * portrait.Screen.devicePixelRatio;
            console.log(logical && edges && detail ? "DRIVER_PASS" : "CHECK_FAIL mixed-scale frame");
            Qt.quit();
        }
    }
    Timer { interval: 5000; running: true; onTriggered: Qt.quit() }
}''', screens=screens, tool_stubs={'hyprctl': hyprctl}, initial_config={'background': {'widgets': {'sharedLayout': False}}})
        self.check_output(output)

    def test_automatic_move_retargets_from_current_frame(self):
        import random
        import struct
        with tempfile.TemporaryDirectory(prefix='velora-motion-wallpaper-') as directory:
            path = Path(directory) / 'split.bmp'
            random_pixels = random.Random(26)
            pixels = b''.join(bytes([80, 90, 100]) * 500 + random_pixels.randbytes(1500) for _ in range(600))
            path.write_bytes(b'BM' + struct.pack('<IHHI', 54 + len(pixels), 0, 0, 54)
                             + struct.pack('<IiiHHIIiiII', 40, 1000, 600, 1, 24, 0, len(pixels), 0, 0, 0, 0) + pixels)
            driver = r'''
import QtQuick
import QtTest
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.background
ShellRoot {
    id: root
    property int step: 0
    property real busyX
    property real quietX
    property var samples: []
    property string movingUid
    property int peerGeneration
    property real quietY
    property int savedFrames: 0
    TestCase { id: input; when: false }
    function check(ok, message) { if (!ok) { console.log("CHECK_FAIL " + message); Qt.quit(); } return ok; }
    FloatingWindow {
        implicitWidth: 1000; implicitHeight: 600; visible: true
        DesktopWidgetCanvas { id: canvas; anchors.fill: parent; screenName: "Motion"; wallpaper: WALLPAPER }
    }
    FrameAnimation {
        running: true
        onTriggered: {
            const card = DesktopWidgets.canvases.Motion?.itemFor("motion-note");
            if (!card || !Config.ready) return;
            const analyzed = !!card.analysisResult && card.analysisResult.generation === card.analysisGeneration;
            if (root.step === 0) {
                if (!analyzed) return;
                if (!root.check(card.x === card.targetX, "initial placement flew in from a saved coordinate")) return;
                root.busyX = card.x;
                DesktopWidgets.update(card.instanceUid, {placementStrategy:"leastBusy"});
            } else if (root.step === 1) {
                root.samples.push(card.x);
                if (!analyzed || Math.abs(card.x-root.busyX) < 70) return;
                root.quietX = card.targetX;
                if (!root.check(Math.abs(root.quietX-root.busyX)>200 && Math.abs(card.x-root.quietX)>35,
                                "first selection skipped its intermediate positions")) return;
                DesktopWidgets.update(card.instanceUid, {placementStrategy:"mostBusy"});
            } else if (root.step === 2) {
                root.samples.push(card.x);
                if (!analyzed || card.x !== root.busyX) return;
                if (!root.check(root.samples.length >= 5 && root.samples.every((x,i) => !i || Math.abs(x-root.samples[i-1])<120),
                                "interrupted automatic move jumped: " + JSON.stringify(root.samples))) return;
                PowerSaving.setMode("on");
                DesktopWidgets.update(card.instanceUid, {placementStrategy:"leastBusy"});
            } else if (root.step === 3) {
                if (!analyzed) return;
                if (!root.check(card.x === root.quietX && card.x === card.targetX, "energy saving kept automatic motion")) return;
                root.quietY = card.y; root.peerGeneration = card.analysisGeneration;
                root.movingUid = DesktopWidgets.add("note", "Motion", 670, 380);
            } else if (root.step === 4) {
                const moving = DesktopWidgets.canvases.Motion.itemFor(root.movingUid);
                if (!moving) return;
                input.mousePress(canvas, moving.x+12,moving.y+12,Qt.LeftButton,Qt.MetaModifier);
                for (let n=1;n<=12;n++) {
                    input.mouseMove(canvas,670+12+(root.quietX-670)*n/12,380+12+(root.quietY-380)*n/12,3,Qt.LeftButton);
                    if (!root.check(card.x===root.quietX && card.y===root.quietY && card.analysisGeneration===root.peerGeneration,
                                    "an automatic neighbour followed the moving note")) return;
                }
                input.mouseRelease(canvas,root.quietX+12,root.quietY+12,Qt.LeftButton,Qt.MetaModifier);
            } else if (root.step === 5) {
                if (++root.savedFrames < 15) return;
                if (!root.check(card.x===root.quietX && card.y===root.quietY && card.analysisGeneration===root.peerGeneration,
                                "dropping over a neighbour triggered a second analysis")) return;
                GlobalStates.screenLocked = true;
                Qt.callLater(() => GlobalStates.screenLocked = false);
            } else if (root.step === 6) {
                if (!analyzed) return;
                if (!root.check(card.x===root.quietX && card.y===root.quietY,"wake repositioned a settled neighbour")) return;
                console.log("DRIVER_PASS"); Qt.quit(); return;
            }
            root.step++;
        }
    }
    Timer { interval: 12000; running: true; onTriggered: { console.log("CHECK_FAIL timeout",root.step); Qt.quit(); } }
}'''
            config = {'appearance': {'animationSpeed': .45}, 'background': {'widgets': {'instances': [
                dict(uid='motion-note', type='note', screen='Motion', x=12, y=12, size='medium', options={},
                     placementStrategy='mostBusy'),
            ]}}}
            self.check_output(self.runner.run_driver(driver.replace('WALLPAPER', json.dumps(str(path))), initial_config=config))

    def test_both_automatic_widgets_keep_their_spots_when_a_neighbour_moves_in_settings(self):
        with tempfile.TemporaryDirectory() as directory:
            import random
            import struct
            wallpaper = Path(directory) / 'split.bmp'
            noise = random.Random(42)
            pixels = b''.join(bytes([62, 71, 78]) * 400 + noise.randbytes(400 * 3) for _ in range(600))
            wallpaper.write_bytes(b'BM' + struct.pack('<IHHI', 54 + len(pixels), 0, 0, 54)
                                  + struct.pack('<IiiHHIIiiII', 40, 800, 600, 1, 24, 0, len(pixels), 0, 0, 0, 0) + pixels)
            config = {'background': {'wallpaperPath': str(wallpaper), 'widgets': {'sharedInstances': [
                dict(uid=uid, type=kind, screen='*', x=x, y=y, size='small', placementStrategy=mode,
                     options={'appearance': {'design': 'catalog'}})
                for uid, kind, mode, x, y in [('quiet', 'systemMonitor', 'leastBusy', 40, 90),
                                               ('busy', 'note', 'mostBusy', 580, 40),
                                               ('manual', 'clock', 'free', 24, 492)]]}}}
            output = self.runner.run_driver(r'''
import QtQuick
import QtTest
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.settings
ShellRoot {
    id: root
    Component.onCompleted: Quickshell.watchFiles = false
    property int step: 0
    property int dragFrame: 0
    property var positions
    property point pressAt
    property point dropAt
    TestCase { id: input; when: false }
    FloatingWindow {
        implicitWidth: 1050; implicitHeight: 760; visible: true
        Loader { id: editor; anchors.fill: parent; sourceComponent: WidgetsConfig {} }
    }
    function geometry(handles) {
        return JSON.stringify(handles.map(h => [h.previewItem.x, h.previewItem.y, h.x, h.y, h.width, h.height]));
    }
    function fail(message) { tick.stop(); console.log("CHECK_FAIL", message, root.step); Qt.callLater(Qt.quit); }
    Timer {
        id: tick
        interval: 60; running: Config.ready; repeat: true
        onTriggered: {
            if (root.step === 5) { editor.active = true; root.step++; return; }
            const page = editor.item, map = input.findChild(page, "desktopWidgetMap");
            const frame = map?.frameFor("Test display");
            if (!frame) return;
            const autoCards = ["quiet", "busy"].map(id => frame.handleFor(id));
            if (autoCards.some(h => !Number.isFinite(h?.previewItem?.autoX) || h.previewItem.awaitingPlacement)) return;
            const handle = frame.handleFor("manual");
            if (!handle?.previewItem) return;
            if (!root.step) {
                page.select("manual");
            } else if (root.step === 1) {
                root.positions = root.geometry(autoCards);
                root.pressAt = handle.mapToItem(map, handle.width / 2, handle.height / 2);
                const distance = p => Math.hypot(p.x - root.pressAt.x, p.y - root.pressAt.y);
                const targets = autoCards.map(h => h.mapToItem(map, h.width / 2, h.height / 2));
                root.dropAt = targets.sort((a, b) => distance(b) - distance(a))[0];
                input.mousePress(map, root.pressAt.x, root.pressAt.y);
            } else if (root.geometry(autoCards) !== root.positions) {
                root.fail("neighbour jumped " + root.positions + " -> " + root.geometry(autoCards)); return;
            } else if (root.step === 2) {
                const t = ++root.dragFrame / 8;
                input.mouseMove(map, root.pressAt.x + (root.dropAt.x - root.pressAt.x) * t,
                                    root.pressAt.y + (root.dropAt.y - root.pressAt.y) * t, 1, Qt.LeftButton);
                if (root.dragFrame < 8) return;
                if (map.draggingUid !== "manual") { root.fail("missing drag " + map.draggingUid); return; }
            } else if (root.step === 3) {
                input.mouseRelease(map, root.dropAt.x, root.dropAt.y);
            } else if (root.step === 4) {
                const moved = DesktopWidgets.allItems.find(item => item.uid === "manual");
                if (!moved || (moved.x === 24 && moved.y === 492)) { root.fail("did not perform a real drop"); return; }
                editor.active = false;
            } else {
                console.log("DRIVER_PASS"); Qt.quit(); return;
            }
            root.step++;
        }
    }
    Timer { interval: 8000; running: true; onTriggered: { console.log("CHECK_FAIL timeout", root.step); Qt.quit(); } }
}
''', screen_size=(800, 600), initial_config=config)
            self.check_output(output)

    def test_placement_controls_animate_the_handle_on_the_fixed_map(self):
        import struct
        with tempfile.TemporaryDirectory(prefix='velora-widget-screen-') as tmp:
            wallpaper = Path(tmp) / 'wallpaper.bmp'
            width, height = 900, 600
            # One quiet half and one high-contrast half give the two controls distinct targets.
            data = bytearray()
            for y in range(height):
                for x in range(width):
                    shade = 55 if x < width // 2 else (245 if (x // 10 + y // 10) % 2 else 4)
                    data.extend((shade, shade, shade))
            wallpaper.write_bytes(b'BM' + struct.pack('<IHHI', 54 + len(data), 0, 0, 54)
                                  + struct.pack('<IiiHHIIiiII', 40, width, height, 1, 24, 0, len(data), 0, 0, 0, 0) + data)
            output = self.runner.run_driver(r'''
import QtQuick
import QtTest
import Quickshell
import qs.modules.settings
import qs.modules.common
import qs.services
ShellRoot {
    id: root
    Component.onCompleted: Quickshell.watchFiles = false
    property int step: 0
    property point start
    property real initialMapY
    property bool intermediate: false
    TestCase { id: input; when: false }
    function choice(node, label) {
        if (node.buttonText === label) return node;
        for (const child of node.children ?? []) {
            const found = choice(child,label);
            if (found) return found;
        }
        return null;
    }
    function check(ok, text) { if (!ok) { console.log("CHECK_FAIL " + text); Qt.quit(); } return ok; }
    FloatingWindow {
        visible: true; implicitWidth: 850; implicitHeight: 540
        WidgetsConfig { id: page; anchors.fill: parent }
    }
    Timer {
        interval: 16; repeat: true; running: true
        onTriggered: {
            if (!Config.ready) return;
            const map = input.findChild(page,"desktopWidgetMap");
            const frame = map?.frameFor("Test display");
            const handle = frame?.handleFor("layout-note");
            if (!handle?.previewItem) return;
            if (root.step === 0) {
                page.select("layout-note");
                root.initialMapY = map.mapToItem(page,0,0).y;
                root.step++; return;
            }
            const empty = root.step < 4;
            const label = empty ? "Emptiest spot" : "Busiest spot";
            if (root.step === 1 || root.step === 4) {
                const button = root.choice(page,label);
                if (!button) return;
                const pane = page.scrollerOf(button);
                const y = button.mapToItem(pane.contentItem,0,0).y;
                pane.contentY = Math.max(0, Math.min(pane.contentHeight-pane.height,y-pane.height/2));
                root.start = Qt.point(handle.x,handle.y);
                root.intermediate = false;
                root.step++; return;
            }
            if (root.step === 2 || root.step === 5) {
                const button=root.choice(page,label);
                input.mouseClick(button,button.width/2,button.height/2);
                if (!root.check(page.selected.placementStrategy === (empty ? "leastBusy" : "mostBusy"), "actual placement click "+label)) return;
                root.step++; return;
            }
            const widget=handle.previewItem;
            const end=Qt.point(widget.targetX*map.ratio,widget.targetY*map.ratio);
            if (widget.analysisJob || widget.analysisResult?.generation !== widget.analysisGeneration) return;
            const remaining=Math.hypot(handle.x-end.x,handle.y-end.y);
            const traveled=Math.hypot(handle.x-root.start.x,handle.y-root.start.y);
            if (remaining > .2 && traveled > .2) root.intermediate = true;
            if (!root.intermediate || remaining > .2 || traveled < 4) return;
            if (!root.check(map.mapToItem(page,0,0).y === root.initialMapY, "map stayed pinned for " + label)) return;
            if (root.step === 6) {console.log("DRIVER_PASS"); Qt.quit();}
            root.step++;
        }
    }
    Timer { interval: 12000; running:true; onTriggered: { console.log("CHECK_FAIL map interpolation step "+root.step); Qt.quit(); } }
}''', screen_size=(900,600), initial_config={'background':{'wallpaperPath':str(wallpaper),'widgets':{
                'instances':[{'uid':'layout-note','type':'note','screen':'Test display','x':570,'y':380,
                              'size':'medium','placementStrategy':'free','options':{}}]}}})
            self.check_output(output)

    def test_placement_reacts_to_neighbours_then_stops(self):
        with tempfile.TemporaryDirectory(prefix='velora-widget-test-') as directory:
            # BMP is understood by both production image backends.
            import struct
            path = Path(directory) / 'wallpaper.bmp'
            pixels = bytes([40, 50, 60]) * (900 * 600)
            path.write_bytes(b'BM' + struct.pack('<IHHI', 54 + len(pixels), 0, 0, 54)
                             + struct.pack('<IiiHHIIiiII', 40, 900, 600, 1, 24, 0, len(pixels), 0, 0, 0, 0) + pixels)
            driver = r'''
import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.widgets.widgetCanvas
import qs.modules.ii.background.widgets
ShellRoot {
    id: root
    property int step: 0
    property int ticks: 0
    property var generations: []
    function check(ok, message) { if (!ok) { console.log("CHECK_FAIL " + message); Qt.quit(); } return ok; }
    function settled(item) { return item && !item.analysisJob && item.analysisResult?.generation === item.analysisGeneration; }
    function separated() {
        const a = clock.item, b = weather.item;
        return a.targetX + a.width <= b.targetX || b.targetX + b.width <= a.targetX
            || a.targetY + a.height <= b.targetY || b.targetY + b.height <= a.targetY;
    }
    FloatingWindow {
        implicitWidth: 900; implicitHeight: 600; visible: true
        WidgetCanvas {
            id: canvas; anchors.fill: parent
            FadeLoader {
                id: weather
                sourceComponent: AbstractBackgroundWidget {
                    configEntryName: "weather"; placementCanvas: canvas
                    screenWidth: 900; screenHeight: 600; scaledScreenWidth: 900; scaledScreenHeight: 600; wallpaperScale: 1
                    width: 200; height: 200
                }
            }
            FadeLoader {
                id: clock; shown: false; fade: false
                sourceComponent: AbstractBackgroundWidget {
                    configEntryName: "clock"; placementCanvas: canvas
                    screenWidth: 900; screenHeight: 600; scaledScreenWidth: 900; scaledScreenHeight: 600; wallpaperScale: 1
                    width: 230; height: 260
                }
            }
        }
    }
    Timer {
        interval: 80; running: true; repeat: true
        onTriggered: {
            if (!Config.ready) return;
            if (root.step === 0) {
                Config.options.background.wallpaperPath = WALLPAPER;
                Config.options.background.widgets.clock.placementStrategy = "leastBusy";
                Config.options.background.widgets.weather.placementStrategy = "leastBusy";
                root.step++;
            } else if (root.step === 1) {
                if (!root.settled(weather.item)) return;
                clock.shown = true; root.step++;
            } else if (root.step === 2) {
                if (!root.settled(clock.item) || !root.settled(weather.item)) return;
                if (!root.check(root.separated(), "late clock overlapped weather")) return;
                clock.item.width = 350;
                root.step++;
            } else if (root.step === 3) {
                if (!root.settled(clock.item) || !root.settled(weather.item)) return;
                if (!root.check(root.separated(), "resize overlapped weather")) return;
                Config.options.background.widgets.clock.placementStrategy = "free";
                clock.item.targetX = weather.item.targetX;
                clock.item.targetY = weather.item.targetY;
                root.step++;
            } else if (root.step === 4) {
                if (!root.settled(weather.item)) return;
                if (!root.check(root.separated(), "manual placement ignored")) return;
                clock.shown = false;
                root.step++;
            } else if (root.step === 5) {
                if (!root.settled(weather.item)) return;
                if (!root.check(weather.item.placementObstacles === "[]", "destroyed peer retained")) return;
                clock.shown = true;
                Config.options.background.widgets.clock.placementStrategy = "mostBusy";
                root.step++;
            } else if (root.step === 6) {
                if (!root.settled(clock.item) || !root.settled(weather.item)) return;
                if (!root.check(root.separated(), "mixed strategies overlapped")) return;
                root.generations = [clock.item.analysisGeneration, weather.item.analysisGeneration];
                root.step++;
            } else if (root.step === 7 && ++root.ticks > 15) {
                if (!root.check(!clock.item.analysisJob && !weather.item.analysisJob
                    && root.generations[0] === clock.item.analysisGeneration
                    && root.generations[1] === weather.item.analysisGeneration, "idle placement kept doing work")) return;
                console.log("DRIVER_PASS"); Qt.quit();
            }
        }
    }
    Timer { interval: 15000; running: true; onTriggered: { console.log("CHECK_FAIL placement timeout " + root.step); Qt.quit(); } }
}
'''.replace('WALLPAPER', json.dumps(str(path)))
            with patch.dict(os.environ, {'VELORA_HELPER': str(pages.TOOLS / 'target/debug/velora-helper')}):
                self.check_output(self.runner.run_driver(driver))

    def test_bar_inspector_popup_scroll_and_dismissal(self):
        self.check_output(self.runner.run_driver(r'''
import QtQuick
import QtQuick.Controls
import QtTest
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.settings
ShellRoot {
    id: root
    property int step: 0
    property var popup: null
    property var scrollbar: null
    property bool animated: false
    function check(ok, message) { if (!ok) { console.log("CHECK_FAIL " + message); Qt.quit(); } return ok; }
    TestCase { id: input; name: "WidgetPopup"; when: false }
    FloatingWindow {
        id: window; implicitWidth: 800; implicitHeight: 600; visible: true
        BarConfig { id: page; anchors.fill: parent }
    }
    Timer {
        interval: 16; running: root.popup?.visible ?? false; repeat: true
        onTriggered: if (root.popup.opacity > 0 && root.popup.opacity < 1 && root.popup.scale < 1) root.animated = true;
    }
    Timer {
        interval: 150; running: true; repeat: true
        onTriggered: {
            if (!Config.ready) return;
            if (root.step === 0) {
                Config.options.appearance.animationSpeed = 1;
                page.addWidget("resources", "end", -1);
                root.popup = input.findChild(page, "barWidgetPopup");
                if (!root.check(!!root.popup, "popup missing")) return;
                root.step++;
            } else if (root.step === 1) {
                if (!root.check(root.popup.visible && root.popup.modal && root.popup.height <= window.height - 48,
                                "popup did not fit the window")) return;
                if (!root.check(root.animated, "popup did not animate")) return;
                input.keyClick(Qt.Key_Escape);
                root.step++;
            } else if (root.step === 2) {
                if (!root.check(!root.popup.visible && page.selectedUid === "", "Escape did not dismiss")) return;
                window.implicitHeight = 400;
                page.addWidget("workspaces", "start", -1);
                root.step++;
            } else if (root.step === 3) {
                root.scrollbar = input.findChild(root.popup.contentItem, "widgetInspectorScrollBar");
                if (!root.check(root.popup.visible && root.scrollbar.policy === ScrollBar.AlwaysOn
                    && root.scrollbar.size < 1 && root.popup.height <= window.height - 48, "overflow had no visible scrollbar")) return;
                root.scrollbar.position = 0.5;
                root.step++;
            } else if (root.step === 4) {
                if (!root.check(root.scrollbar.position > 0, "scrollbar did not move")) return;
                input.mouseClick(window.contentItem, 4, 4);
                root.step++;
            } else if (root.step === 5) {
                if (!root.check(!root.popup.visible && page.selectedUid === "", "outside click did not dismiss")) return;
                page.addWidget("resources", "end", -1);
                root.step++;
            } else if (root.step === 6) {
                page.pageShown = false;
                root.step++;
            } else if (root.step === 7) {
                if (!root.check(!root.popup.visible, "hidden page retained its overlay")) return;
                console.log("DRIVER_PASS"); Qt.quit();
            }
        }
    }
    Timer { interval: 12000; running: true; onTriggered: { console.log("CHECK_FAIL popup timeout " + root.step); Qt.quit(); } }
}
'''))

    def test_catalog_marks_only_placed_widgets_without_duplicates(self):
        self.check_output(self.runner.run_driver(r'''
import QtQuick
import QtTest
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.settings
ShellRoot {
    id: root
    property int step: 0
    property string powerUid: ""
    property string groupUid: ""
    function check(ok, message) { if (!ok) { console.log("CHECK_FAIL " + message); Qt.quit(); } return ok; }
    TestCase { id: input; name: "Catalog"; when: false }
    FloatingWindow {
        implicitWidth: 1000; implicitHeight: 700; visible: true
        BarConfig { id: page; anchors.fill: parent }
    }
    Timer {
        interval: 220; running: true; repeat: true
        onTriggered: {
            if (!Config.ready) return;
            if (root.step === 0) {
                Config.options.bar.vertical = false;
                Config.options.appearance.animationSpeed = 0;
                root.powerUid = BarLayout.insert(page.orientation, "session", "end", -1);
                root.groupUid = BarLayout.insert(page.orientation, "utilButtons", "end", -1);
                Config.options.bar.utilButtons.showScreenSnip = true;
                root.step++;
            } else if (root.step === 1) {
                const power = input.findChild(page, "barCatalog-session");
                const snip = input.findChild(page, "barCatalog-screenSnip");
                if (!root.check(power?.present && power.pill && !power.selected && power.border.width === 0
                    && !snip?.present && !input.findChild(page, "barCatalog-network").present
                    && input.findChild(page, "barCatalog-statusIndicators").present, "catalog confused a group with separate widgets")) return;
                const types = page.catalogTypes("buttons");
                if (!root.check(types.indexOf("session") < types.indexOf("appButton"), "existing buttons should come first")) return;
                const before = JSON.stringify(page.layout);
                power.clicked();
                if (!root.check(page.selectedUid === page.placedOfType("session").item.uid && JSON.stringify(page.layout) === before,
                                "existing power button was duplicated")) return;
                page.selectedUid = "";
                if (!root.check(input.findChild(page, "barCatalog-utilButtons").present, "group itself was not highlighted")) return;
                root.step++;
            } else if (root.step === 2) {
                const snip = input.findChild(page, "barCatalog-screenSnip");
                if (!root.check(!snip.present, "group member should remain available separately")) return;
                snip.clicked();
                if (!root.check(page.selected.item.type === "screenSnip", "absent button was not added")) return;
                page.selectedUid = "";
                root.step++;
            } else if (root.step === 3) {
                if (!root.check(input.findChild(page, "barCatalog-screenSnip").present, "added button did not highlight")) return;
                const unique = page.placedOfType("leftSidebarButton").item.uid;
                page.addWidget("leftSidebarButton", "end", -1);
                const matches = [];
                for (const zone of BarLayout.zoneNames) {
                    for (const item of page.layout.zones[zone]) if (item.type === "leftSidebarButton") matches.push(item);
                }
                if (!root.check(matches.length === 1 && matches[0].uid === unique && page.selectedUid === unique,
                                "dragging a unique widget duplicated it")) return;
                page.selectedUid = "";
                Config.options.bar.vertical = true;
                root.step++;
            } else if (root.step === 4) {
                const present = !!page.placedOfType("session");
                if (!root.check(input.findChild(page, "barCatalog-session").present === present, "highlight used the other orientation")) return;
                console.log("DRIVER_PASS"); Qt.quit();
            }
        }
    }
    Timer { interval: 12000; running: true; onTriggered: { console.log("CHECK_FAIL catalog timeout " + root.step); Qt.quit(); } }
}
'''))


    def test_system_extras_are_opt_in_and_network_sampling_stops(self):
        self.check_output(self.runner.run_driver(r'''
import QtQuick
import QtTest
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.ii.sidebars.parts
ShellRoot {
    id: root
    property int step: 0
    property var partOptions: ({})
    property real compactHeight: 0
    function check(ok, message) { if (!ok) { console.log("CHECK_FAIL " + message); Qt.quit(); } return ok; }
    TestCase { id: input; name: "SystemExtras"; when: false }
    FloatingWindow {
        implicitWidth: 500; implicitHeight: 400; visible: true
        Item {
            id: systemHost
            property bool active: true
            property var options: SidebarLayout.optionsOf({type: "system", options: root.partOptions})
            Loader { id: part; width: 460; sourceComponent: SystemPart { host: systemHost } }
        }
    }
    Timer {
        interval: 160; running: true; repeat: true
        onTriggered: {
            if (!Config.ready) return;
            if (root.step === 0) {
                if (!root.check(systemHost.options.graphs && ["network", "battery", "updates", "details"].every(key => systemHost.options[key] === false)
                    && !input.findChild(part.item, "systemExtras").visible && NetworkSpeed.users === 0,
                    "extras must default to off")) return;
                root.compactHeight = part.item.implicitHeight;
                root.partOptions = {network: true, details: true};
                root.step++;
            } else if (root.step === 1) {
                if (!root.check(NetworkSpeed.users === 1 && part.item.showDetails && part.item.implicitHeight > root.compactHeight,
                                "enabled extras did not appear")) return;
                systemHost.active = false; root.step++;
            } else if (root.step === 2) {
                if (!root.check(NetworkSpeed.users === 0, "hidden sidebar still samples network")) return;
                systemHost.active = true; root.step++;
            } else if (root.step === 3) {
                if (!root.check(NetworkSpeed.users === 1, "reopening duplicated subscription")) return;
                part.active = false; root.step++;
            } else if (root.step === 4) {
                if (!root.check(NetworkSpeed.users === 0, "destroyed part retained subscription")) return;
                part.active = true; root.step++;
            } else if (root.step === 5) {
                if (!root.check(NetworkSpeed.users === 1, "creation with network enabled subscribed twice")) return;
                root.partOptions = {}; root.step++;
            } else if (root.step === 6) {
                if (!root.check(NetworkSpeed.users === 0 && part.item.implicitHeight === root.compactHeight,
                                "disabled extras left polling or empty space")) return;
                console.log("DRIVER_PASS"); Qt.quit();
            }
        }
    }
    Timer { interval: 10000; running: true; onTriggered: { console.log("CHECK_FAIL system timeout " + root.step); Qt.quit(); } }
}
'''))


if __name__ == '__main__':
    unittest.main()
