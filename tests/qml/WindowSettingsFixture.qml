import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.settings
import qs.services

ShellRoot {
    id: root
    property int step: 0
    property var windows: null
    property var overview: null
    property real masterShare: 0
    property int zoomStep: 0
    TestCase { id: input; when: false; windowShown: window.visible }
    IpcHandler {
        target: "windowMode"
        function set(mode: string): void { HyprlandSettings.setWindowMode(mode); }
    }
    Process {
        running: true
        command: ["sh", "-ec", 'mkdir -p "$XDG_CONFIG_HOME/hypr/custom"; touch "$XDG_CONFIG_HOME/hypr/hyprland.lua"; echo \'{"input:sensitivity":0.6,"dwindle:default_split_ratio":1.2}\' > "$XDG_CONFIG_HOME/hypr/custom/shell_settings.json"']
        onExited: code => {
            if (code !== 0) return;
            HyprlandSettings.syncFromFile();
            HyprlandSettings.readValues();
            loader.active = true;
        }
    }
    FloatingWindow {
        id: window
        implicitWidth: 1050
        implicitHeight: 760
        visible: true
        Loader { id: loader; anchors.fill: parent; active: false; sourceComponent: DesktopConfig {} }
    }
    FileView { id: saved; path: HyprlandSettings.jsonPath; blockLoading: true }
    FileView { id: lua; path: HyprlandSettings.luaPath; blockLoading: true }
    FileView { id: missingPlugin; path: Quickshell.env("XDG_RUNTIME_DIR") + "/without-window-plugin"; printErrors: false; blockWrites: true }
    function find(node, match) {
        if (!node) return null;
        if (match(node)) return node;
        for (const child of node.children ?? []) {
            const result = root.find(child, match);
            if (result) return result;
        }
        return null;
    }
    function option(key) {
        return find(windows, item => item.visible && item.option === key);
    }
    function showsOptions(prefix) {
        return HyprlandSettings.options.filter(key => key.startsWith(prefix)).every(key => option(key));
    }
    function tile(parent, label) {
        return find(parent, item => item.label === Translation.tr(label) && item.selected !== undefined);
    }
    function increase(key) {
        const slider = find(option(key), item => item.effectiveDraggingWidth !== undefined);
        slider.forceActiveFocus();
        input.keyClick(Qt.Key_Right);
        return HyprlandSettings.get(key);
    }
    function expect(ok, label) {
        if (!ok) { console.log("CHECK_FAIL", step, label); Qt.quit(); }
        return ok;
    }
    Timer {
        interval: 100; running: true; repeat: true
        onTriggered: {
            if (!loader.item || !HyprlandSettings.ready || HyprlandSettings.applying) return;
            const page = loader.item;
            switch (root.step) {
            case 0:
                root.windows = root.find(page, item => item.key === "windows");
                root.overview = root.find(page, item => item.key === "overview");
                root.find(root.overview, item => item.objectName === "windows").clicked();
                if (!root.expect(page.tab === "windows" && root.tile(root.windows, "Dwindle").selected, "open Dwindle settings")) return;
                if (!root.expect(root.showsOptions("dwindle:") && root.option("dwindle:default_split_ratio").value === 1.2
                        && !root.option("master:mfact"), "existing Dwindle settings")) return;
                root.tile(root.windows, "Master").clicked();
                break;
            case 1:
                if (page.windowBehavior !== "master") return;
                if (!root.expect(root.tile(root.overview, "Master").selected && root.showsOptions("master:")
                        && !root.option("dwindle:preserve_split"), "both pickers follow Master")) return;
                root.find(root.option("master:orientation"), item => item.buttonText === Translation.tr("Center")).clicked();
                if (!root.expect(root.option("master:center_master_fallback").enabled, "centered Master settings")) return;
                root.masterShare = root.increase("master:mfact");
                if (!root.expect(root.masterShare > 0.55, "increase master area size")) return;
                root.tile(root.windows, "Free windows").clicked();
                break;
            case 2:
                if (page.windowBehavior !== "floating") return;
                if (!root.expect(!root.option("master:mfact") && !root.option("dwindle:smart_split") && root.showsOptions("general:snap:"), "Free windows settings")) return;
                if (!root.expect(!root.find(root.overview, item => item.option === "general:gaps_in").visible, "overview hides tiled spacing")) return;
                root.option("shell:windows:free_remember_geometry").clicked();
                root.option("general:snap:enabled").clicked();
                if (!root.expect(!root.option("general:snap:monitor_gap").enabled, "snap distance follows the switch")) return;
                root.tile(root.windows, "Infinite canvas").clicked();
                break;
            case 3:
                if (page.windowBehavior !== "canvas" || !FreeWindows.canvasOptionsAvailable || !FreeWindows.canvasActive) return;
                if (!root.expect(root.find(root.windows, item => item.visible && item.title === Translation.tr("Move around and zoom")
                        && item.description === FreeWindows.canvasNavigationHint), "mouse and touchpad instructions")) return;
                if (!root.expect(!root.option("general:snap:enabled") && root.option("general:border_size"), "canvas and shared options")) return;
                root.option("shell:windows:canvas_show_minimap").clicked();
                root.zoomStep = root.increase("shell:windows:canvas_zoom_step");
                if (!root.expect(root.zoomStep > 16, "increase wheel zoom step")) return;
                root.tile(root.windows, "Dwindle").clicked();
                break;
            case 4:
                if (page.windowBehavior !== "dwindle") return;
                if (!root.expect(root.option("dwindle:default_split_ratio").value === 1.2 && !root.option("shell:windows:canvas_zoom_step"), "return to Dwindle")) return;
                saved.reload();
                lua.reload();
                const values = JSON.parse(saved.text());
                if (!root.expect(values["master:orientation"] === "center" && values["master:mfact"] === root.masterShare
                        && values["shell:windows:canvas_show_minimap"] === false && values["shell:windows:canvas_zoom_step"] === root.zoomStep
                        && values["shell:windows:free_remember_geometry"] === false && values["input:sensitivity"] === 0.6,
                        "mode changes preserve edited and existing settings " + JSON.stringify(values))) return;
                if (!root.expect(lua.text().includes("canvas_zoom_step = " + root.zoomStep) && lua.text().includes("free_remember_geometry = false")
                        && !lua.text().includes("shell:"), "generated compositor configuration")) return;
                page.navigateBack();
                root.tile(root.overview, "Master").clicked();
                break;
            case 5:
                if (page.windowBehavior !== "master") return;
                root.find(root.overview, item => item.objectName === "windows").clicked();
                if (!root.expect(Math.abs(root.option("master:mfact").value - root.masterShare) < 0.001
                        && root.find(root.option("master:orientation"), item => item.buttonText === Translation.tr("Center")).toggled,
                        "reopen saved Master settings from overview")) return;
                missingPlugin.setText("missing");
                root.tile(root.windows, "Infinite canvas").clicked();
                break;
            case 6:
                if (page.windowBehavior !== "canvas" || !FreeWindows.nativeChecked) return;
                if (!root.expect(!FreeWindows.canvasActive && !root.option("shell:windows:canvas_zoom_step").enabled
                        && root.find(root.windows, item => item.visible && item.title === Translation.tr("Infinite canvas is unavailable")),
                        "unavailable plugin explains the fallback")) return;
                console.log("DRIVER_PASS");
                Qt.quit();
                return;
            }
            root.step++;
        }
    }
    Timer { interval: 17000; running: true; onTriggered: { console.log("CHECK_FAIL timeout", root.step); Qt.quit(); } }
}
