"""Exercise the file widgets with real URLs, a watched folder, and the shell's private store."""
import json
import os
from pathlib import Path
import select
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import test_connectivity_pages as pages


@unittest.skipUnless(pages.QS and pages.CARGO and pages.DBUS, 'needs the shell runtime')
class FileWidgetTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        pages.SettingsPagesTests.setUpClass()
        cls.runner = pages.SettingsPagesTests()

    def test_right_click_targets_the_file_under_the_pointer_on_the_desktop(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'План #1 %.pdf'
            path.touch()
            (path.parent / 'Folder').mkdir()
            driver = r'''
import QtQuick
import QtTest
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.ii.background
ShellRoot {
    id: root
    property int step: 0
    TestCase { id: input; when: false }
    FloatingWindow {
        implicitWidth: 850; implicitHeight: 600; visible: true
        DesktopWidgetCanvas { id: canvas; anchors.fill: parent; screenName: "A"; wallpaper: "" }
    }
    function check(ok, label) { if (!ok) { console.log("CHECK_FAIL", label); Qt.quit(); } return ok; }
    Timer {
        interval: 120; running: Config.ready && DesktopWidgets.personalLoaded; repeat: true
        onTriggered: {
            const surface = DesktopWidgets.canvases.A;
            const uid = root.step < 3 ? "folder" : "fileShelf";
            const card = surface?.itemFor(uid);
            if (!card) return;
            const list = input.findChild(card, uid === "folder" ? "folderFiles" : "shelfFiles");
            const menu = input.findChild(card, uid === "folder" ? "folderEntryMenu" : "shelfMenu");
            if (!root.step) {
                DesktopWidgets.setPersonal("folder", {folder: DIRECTORY});
                DesktopWidgets.editLinks("fileShelf", "add", [DIRECTORY, FILEURL]);
            } else if (root.step === 1 || root.step === 3) {
                if (!list.itemAtIndex(1)) return;
                list.select(0);
                const cell = list.itemAtIndex(1);
                input.mouseClick(cell, cell.width / 2, cell.height / 2, Qt.RightButton);
            } else {
                if (!root.check(menu.opened && menu.targetUrl === FILEURL && list.selectedUrl === FILEURL && menu.available,
                        "wrong context target " + uid)) return;
                const copy = Array.from({length: menu.count}, (_, i) => menu.itemAt(i)).find(item => item?.text === "Copy path");
                input.mouseClick(copy, copy.width / 2, copy.height / 2);
                if (!root.check(Quickshell.clipboardText === FILEPATH, "file action used the wrong path")) return;
                if (root.step === 4) { console.log("DRIVER_PASS"); Qt.quit(); }
            }
            root.step++;
        }
    }
    Timer { interval: 6500; running: true; onTriggered: { console.log("CHECK_FAIL timeout", root.step); Qt.quit(); } }
}
'''.replace('FILEURL', json.dumps(path.as_uri())).replace('FILEPATH', json.dumps(str(path))).replace('DIRECTORY', json.dumps(path.parent.as_uri()))
            items = [dict(uid=kind, type=kind, screen='*', x=x, y=40, size='medium', placementStrategy='free',
                          options={'view': view}) for kind, x, view in [('folder', 20, 'grid'), ('fileShelf', 430, 'list')]]
            output = self.runner.run_driver(driver, initial_config={'background': {'widgets': {'sharedInstances': items}}})
            self.assertIn('DRIVER_PASS', output, output[-5000:])
            self.runner.assert_clean(output)

    def test_shelf_folder_and_static_samples(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'files' / 'План #1 %.pdf'
            path.parent.mkdir()
            path.write_bytes(b'original')
            app_data = Path(directory) / 'app-data'
            applications = app_data / 'applications'
            applications.mkdir(parents=True)
            launched = app_data / 'launched'
            (applications / 'velora-file-widget-fixture.desktop').write_text(
                f'[Desktop Entry]\nType=Application\nName=Widget Test Fixture\nExec=/usr/bin/touch {launched}\n')
            driver = r'''
import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.ii.background.widgets.files
import "modules/ii/background/widgets/files/FileLinks.js" as FileLinks
ShellRoot {
    id: root
    property int step: 0
    property var shelf
    property var folder
    property var taskCard
    property var favorites
    property var samples: []
    readonly property string url: FILEURL
    readonly property string missing: FILEURL + ".absent"
    TestCase { id: input; when: false }
    FileView { id: saved; path: Directories.shellConfig + "/widget-content.json"; blockLoading: true; preload: false }
    FileView { id: settingsFile; path: Config.filePath; blockLoading: true; preload: false }
    FloatingWindow { implicitWidth: 1000; implicitHeight: 700; visible: true; Item { id: canvas; anchors.fill: parent } }
    function check(ok, label) { if (!ok) { console.log("CHECK_FAIL " + label); Qt.quit(); } return ok; }
    function make(type, preview, existingUid = "") {
        const def = DesktopWidgets.entry(type);
        const uid = existingUid || (preview ? type : DesktopWidgets.add(type, "*", 10, 10));
        const comp = Qt.createComponent(Qt.resolvedUrl("modules/ii/background/widgets/" + def.component));
        if (!check(comp.status === Component.Ready, comp.errorString())) return null;
        const item = comp.createObject(canvas, {placementCanvas: canvas, instanceUid: uid, preview,
            configEntry: {placementStrategy:"free", x: 10, y: 10, view:"grid", appearance:{design:"catalog"}}, wallpaperPath: "",
            screenWidth: 1000, screenHeight: 700, scaledScreenWidth: 1000, scaledScreenHeight: 700, wallpaperScale: 1});
        check(!!item && item.implicitWidth > 80 && item.implicitHeight > 70, type + " failed to create");
        return item;
    }
    Timer {
        interval: 100; running: true; repeat: true
        onTriggered: {
            if (!Config.ready || !DesktopWidgets.personalLoaded) return;
            if (!root.step) {
                // Native sources offer only a MIME type during motion. Reading URLs must wait for drop.
                const offer = {hasUrls: true, supportedActions: Qt.CopyAction | Qt.MoveAction,
                    get urls() { throw Error("premature Wayland read"); }, accept(action) { this.action = action; }};
                if (!root.check(FileLinks.acceptDrop(offer) && offer.action === Qt.CopyAction, "copy negotiation")) return;
                offer.supportedActions = Qt.MoveAction;
                if (!root.check(!FileLinks.acceptDrop(offer) && offer.accepted === false, "move-only drop accepted")) return;
                for (const type of ["fileShelf", "folder", "tasks", "favorites"]) root.samples.push(root.make(type, true));
                if (!root.check(ShelfStatus.wanted === "[]", "samples subscribed to files")) return;
                root.shelf = root.make("fileShelf", false); root.folder = root.make("folder", false);
                root.taskCard = root.make("tasks", false); root.favorites = root.make("favorites", false);
                root.shelf.pin([Qt.resolvedUrl(root.url), root.url, root.missing, "https://example.invalid", "file://elsewhere/tmp/data"]);
                DesktopWidgets.setPersonal(root.folder.instanceUid, {folder: DIRECTORY});
                root.step++; return;
            }
            const shelfList = input.findChild(root.shelf, "shelfFiles");
            const folderList = input.findChild(root.folder, "folderFiles");
            if (root.step === 1) {
                if (folderList.count !== 1 || ShelfStatus.status[root.missing] !== "unavailable") return;
                const app = DesktopEntries.applications.values.find(entry => entry.name === "Widget Test Fixture");
                if (!app) return;
                const add = input.findChild(root.favorites, "chooseFirstFavorite");
                if (!root.check(add.visible, "empty favorites have no add action")) return;
                add.click();
                Todo.addTask("Style test");
                if (!root.check(root.shelf.links.length === 2 && shelfList.count === 2, "drop or deduplication")) return;
                shelfList.select(0); folderList.select(0);
                if (!root.check(root.shelf.illustrated && shelfList.grid && shelfList.currentItem.shelfTile
                        && folderList.grid && !folderList.currentItem.shelfTile, "catalog grid presentation")) return;
                root.shelf.configEntry = Object.assign({}, root.shelf.configEntry, {view:"list"});
                if (!root.check(!shelfList.grid && shelfList.currentItem.shelfTile, "catalog list presentation")) return;
                root.shelf.configEntry = Object.assign({}, root.shelf.configEntry, {appearance:{design:"classic"}});
                if (!root.check(!shelfList.currentItem.shelfTile, "classic shelf presentation")) return;
                if (!root.check(shelfList.selectedUrl === root.url && shelfList.currentItem.label === "План #1 %.pdf", "shelf encoded filename")) return;
                if (!root.check(folderList.selectedUrl === root.url && folderList.currentItem.label === "План #1 %.pdf", "folder URL role")) return;
                shelfList.select(1);
                if (!root.check(!shelfList.available, "missing file marked available")) return;
                root.shelf.widgetActive = false; root.folder.widgetActive = false;
                root.step++; return;
            }
            if (root.step === 2) {
                if (folderList.count || ShelfStatus.wanted !== "[]") return;
                if (!root.favorites.apps.length) {
                    const picker = input.findChild(root.favorites, "favoriteAppsPicker");
                    if (!picker.opened) return;
                    const search = input.findChild(picker.contentItem, "appPickerSearch");
                    search.text = "widget test fixt";
                    if (!root.check(search.activeFocus && picker.apps.length === 1, "search installed applications from the desktop")) return;
                    input.keyClick(Qt.Key_Return);
                    if (!root.check(picker.visible && LauncherApps.isPinned(picker.apps[0].id), "selecting a favorite did not pin it")) return;
                    input.keyClick(Qt.Key_Escape);
                    return;
                }
                const task = input.findChild(root.taskCard, "taskList").itemAtIndex(0);
                const app = input.findChild(root.favorites, "favoriteApplications").itemAtIndex(0);
                if (!task || !app) return;
                if (!root.check(task.modelData.content === "Style test" && app.modelData.name === "Widget Test Fixture",
                        "catalog controls lack live data")) return;
                task.click(); app.click();
                if (!root.check(Todo.list[0].done, "catalog checkbox did not toggle task")) return;
                const uid = root.shelf.instanceUid;
                const folderUid = root.folder.instanceUid;
                DesktopWidgets.setPersonal(uid, {title:"Project"});
                DesktopWidgets.editLinks(uid, "add", [root.url + ".extra"]);
                DesktopWidgets.editLinks(uid, "rename", [root.url], "Read this");
                DesktopWidgets.editLinks(uid, "move", [root.url], 1);
                DesktopWidgets.editLinks(uid, "remove", [root.url + ".extra"]);
                if (!root.check(DesktopWidgets.personalFor(uid).links[1].label === "Read this", "addressed link edits lost their target")) return;
                const unsafe = [{url: "https://example.invalid"}, null, {url:"file://external/mount/private"}];
                DesktopWidgets.setPersonal(uid, {links: root.shelf.links.concat(unsafe)});
                root.shelf.destroy(); root.folder.destroy();
                root.shelf = root.make("fileShelf", false, uid); root.folder = root.make("folder", false, folderUid);
                root.step++; return;
            }
            if (!folderList.count || ShelfStatus.wanted === "[]") return;
            if (!root.check(root.shelf.personal.title === "Project" && root.shelf.links.length === 2 &&
                    root.shelf.links[1].url === root.url && root.shelf.links[1].label === "Read this",
                    "recreated shelf lost data or accepted external links")) return;
            saved.reload();
            const persisted = JSON.parse(saved.text());
            if (!root.check(persisted[root.shelf.instanceUid]?.links?.[1]?.label === "Read this"
                    && persisted[root.folder.instanceUid]?.folder === DIRECTORY && !saved.text().includes("example.invalid"),
                    "private content not stored or filtered")) return;
            settingsFile.reload();
            const appId = root.favorites.apps[0].id;
            if (!root.check(JSON.parse(settingsFile.text()).launcher.pinnedApps.includes(appId), "favorite did not persist")) return;
            input.findChild(root.favorites, "chooseFavoriteApps").click();
            const picker = input.findChild(root.favorites, "favoriteAppsPicker");
            picker.choose(picker.apps.findIndex(entry => entry.id === appId));
            if (!root.check(!LauncherApps.isPinned(appId) && !root.favorites.apps.length, "uncheck a favorite")) return;
            console.log("DRIVER_PASS"); Qt.quit();
        }
    }
    Timer { interval: 10000; running: true; onTriggered: { console.log("CHECK_FAIL timeout " + root.step); Qt.quit(); } }
}
'''.replace('FILEURL', json.dumps(path.as_uri())).replace('DIRECTORY', json.dumps(path.parent.as_uri()))
            with patch.dict(os.environ, {'XDG_DATA_DIRS': str(app_data) + ':/usr/local/share:/usr/share'}):
                output = self.runner.run_driver(driver, initial_config={'launcher': {'pinnedApps': []}})
            self.assertIn('DRIVER_PASS', output, output[-6000:])
            self.assertNotIn('CHECK_FAIL', output, output[-6000:])
            self.runner.assert_clean(output)
            self.assertEqual(path.read_bytes(), b'original')
            self.assertTrue(launched.exists(), 'pinned application was not launched')

    def test_file_actions_follow_the_selected_url_and_restore_keyboard(self):
        driver = r'''
import QtQuick
import QtTest
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.background.widgets.files
ShellRoot {
    id: root
    property int step: 0
    TestCase { id: input; when: false }
    FloatingWindow {
        implicitWidth: 850; implicitHeight: 650; visible: true
        Item {
            id: canvas; anchors.fill: parent
            FileShelfWidget {
                id: shelf
                instanceUid: "test-shelf"; placementCanvas: canvas
                screenWidth: 850; scaledScreenWidth: 850; screenHeight: 650; scaledScreenHeight: 650
                wallpaperPath: ""; wallpaperScale: 1
                configEntry: ({placementStrategy:"free", x:40, y:40, view:"list"})
            }
        }
    }
    function check(ok, label) { if (!ok) { console.log("CHECK_FAIL", label); Qt.quit(); } return ok; }
    function click(item) { input.mouseClick(item, item.width/2, item.height/2); }
    Timer {
        interval: 180; repeat: true; running: Config.ready && DesktopWidgets.personalLoaded
        onTriggered: {
            const actions = input.findChild(shelf, "shelfActions"), menu = input.findChild(shelf, "shelfMenu");
            const list = input.findChild(shelf, "shelfFiles"), field = input.findChild(shelf, "shelfLabel");
            const choice = input.findChild(shelf, "shelfFolderPicker");
            function item(label) {
                for (let i=0; i<menu.count; ++i) if (menu.itemAt(i)?.text === label) return menu.itemAt(i);
                return null;
            }
            if (root.step === 0) root.click(actions);
            else if (root.step === 1) {
                if (!root.check(menu.opened && !item("Unpin").enabled && item("Pin a folder").enabled, "empty shelf menu")) return;
                root.click(item("Pin a folder"));
            } else if (root.step === 2) {
                if (!root.check(choice.visible && choice.acceptLabel === "Pin a folder", "visible action did not open folder picker")) return;
                input.keyClick(Qt.Key_Escape);
            } else if (root.step === 3) {
                if (!root.check(!choice.visible && !shelf.links.length, "cancel changed shelf")) return;
                // The offscreen platform has no compositor to reactivate the parent after a dialog.
                shelf.Window.window.requestActivate();
                shelf.pin(["file:///tmp/first", "file:///tmp/second"]);
            } else if (root.step === 4) {
                root.click(list.itemAtIndex(1)); root.click(actions);
            } else if (root.step === 5) {
                if (!root.check(menu.targetUrl.endsWith("/second"), "wrong file in menu")) return;
                DesktopWidgets.editLinks(shelf.instanceUid, "remove", ["file:///tmp/first"]);
            } else if (root.step === 6) {
                root.click(item("Rename link"));
            } else if (root.step === 7) {
                if (!root.check(field.activeFocus && field.selectedText === "second" && GlobalStates.desktopWidgetEditing,
                        "rename focus: " + JSON.stringify([field.activeFocus, field.selectedText, GlobalStates.desktopWidgetEditing,
                            shelf.renameUrl, menu.visible, menu.targetUrl, menu.index]))) return;
                input.keyClick(Qt.Key_A); input.keyClick(Qt.Key_Return);
            } else if (root.step === 8) {
                if (!root.check(!shelf.renameUrl && shelf.links[0].label === "a" && shelf.links[0].url.endsWith("/second"),
                        "rename applied to another row or required a second click")) return;
                console.log("DRIVER_PASS"); Qt.quit(); return;
            }
            root.step++;
        }
    }
    Timer { interval: 6500; running: true; onTriggered: { console.log("CHECK_FAIL timeout", root.step); Qt.quit(); } }
}
'''
        output = self.runner.run_driver(driver, initial_config={'background': {'widgets': {'instances': [
            dict(uid='test-shelf', type='fileShelf', screen='*', x=40, y=40, size='medium', options={})]}}})
        self.assertIn('DRIVER_PASS', output, output[-5000:])
        self.runner.assert_clean(output)

    def test_shelf_monitor_handles_disappearing_directory(self):
        helper = pages.TOOLS / 'target/debug/velora-helper'
        with tempfile.TemporaryDirectory() as directory:
            target = Path(directory) / 'disk' / 'Folder' / 'План #1 %.pdf'
            target.parent.mkdir(parents=True)
            target.write_bytes(b'original')
            url = target.as_uri()
            with subprocess.Popen([helper, 'shelf-status', url], stdout=subprocess.PIPE, text=True) as watcher:
                try:
                    def expect(kind):
                        self.assertTrue(select.select([watcher.stdout], [], [], 4)[0], kind)
                        self.assertEqual(json.loads(watcher.stdout.readline()), {url: kind})
                    expect('file')
                    target.unlink()
                    target.parent.rmdir()
                    target.parent.parent.rmdir()
                    expect('unavailable')
                    target.parent.mkdir(parents=True)
                    target.write_bytes(b'reconnected')
                    expect('file')
                    self.assertFalse(select.select([watcher.stdout], [], [], .25)[0])
                finally:
                    watcher.terminate()

    def test_file_preview_opens_selected_local_document(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'План #1 %.txt'
            path.write_text('The selected document.', encoding='utf-8')
            driver = r'''
import QtQuick
import Quickshell
import qs.services
ShellRoot {
    id: root
    property var viewer: null
    Component.onCompleted: {
        const comp = Qt.createComponent(Qt.resolvedUrl("quicklook.qml"));
        if (comp.status !== Component.Ready) { console.log("CHECK_FAIL " + comp.errorString()); Qt.quit(); return; }
        viewer = comp.createObject(root);
    }
    Timer {
        interval: 100; running: true; repeat: true
        onTriggered: {
            if (!root.viewer || root.viewer.busy || !root.viewer.info.name) return;
            if (root.viewer.info.text !== "The selected document." || root.viewer.title !== Translation.tr("File Preview") + " — План #1 %.txt")
                console.log("CHECK_FAIL " + root.viewer.title + " " + JSON.stringify(root.viewer.info));
            else console.log("DRIVER_PASS");
            root.viewer.close();
        }
    }
    Timer { interval: 10000; running: true; onTriggered: { console.log("CHECK_FAIL timeout"); Qt.quit(); } }
}
'''
            with patch.dict(os.environ, {'VELORA_PREVIEW_DIR': directory, 'VELORA_PREVIEW_PATHS': json.dumps([str(path)])}):
                output = self.runner.run_driver(driver)
            self.assertIn('DRIVER_PASS', output, output[-6000:])
            self.assertNotIn('CHECK_FAIL', output, output[-6000:])
