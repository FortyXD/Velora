pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

/**
 * Provides access to some Hyprland data not available in Quickshell.Hyprland.
 */
Singleton {
    id: root
    property var windowList: []
    property var addresses: []
    property var windowByAddress: ({})
    property var workspaces: []
    property var workspaceIds: []
    property var workspaceById: ({})
    property var activeWorkspace: null
    property var monitors: []
    property var layers: ({})

    // Convenient stuff

    function toplevelsForWorkspace(workspace) {
        return ToplevelManager.toplevels.values.filter(toplevel => {
            const address = `0x${toplevel.HyprlandToplevel?.address}`;
            var win = HyprlandData.windowByAddress[address];
            return win?.workspace?.id === workspace;
        })
    }

    function hyprlandClientsForWorkspace(workspace) {
        return root.windowList.filter(win => win.workspace.id === workspace);
    }

    function clientForToplevel(toplevel) {
        if (!toplevel || !toplevel.HyprlandToplevel) {
            return null;
        }
        const address = `0x${toplevel?.HyprlandToplevel?.address}`;
        return root.windowByAddress[address];
    }

    // Internals

    function updateWindowList() {
        getClients.running = true;
    }

    function updateLayers() {
        getLayers.running = true;
    }

    function updateMonitors() {
        getMonitors.running = true;
    }

    function updateWorkspaces() {
        getWorkspaces.running = true;
        getActiveWorkspace.running = true;
    }

    function updateAll() {
        updateWindowList();
        updateMonitors();
        updateLayers();
        updateWorkspaces();
    }

    function biggestWindowForWorkspace(workspaceId) {
        const windowsInThisWorkspace = HyprlandData.windowList.filter(w => w.workspace.id == workspaceId);
        return windowsInThisWorkspace.reduce((maxWin, win) => {
            const maxArea = (maxWin?.size?.[0] ?? 0) * (maxWin?.size?.[1] ?? 0);
            const winArea = (win?.size?.[0] ?? 0) * (win?.size?.[1] ?? 0);
            return winArea > maxArea ? win : maxWin;
        }, null);
    }

    Component.onCompleted: {
        updateAll();
    }

    // Hyprland sends a lot of events (a terminal or browser changes its title all the time).
    // Running every hyprctl query for each one wakes the CPU for nothing, so titles are patched
    // in place and other events only mark what they affect; a short timer batches the queries.
    readonly property var clientEvents: ["openwindow", "closewindow", "movewindow", "movewindowv2", "changefloatingmode",
        "fullscreen", "pin", "minimized", "activewindow", "activewindowv2", "togglegroup", "moveintogroup", "moveoutofgroup"]
    readonly property var workspaceEvents: ["workspace", "workspacev2", "createworkspace", "createworkspacev2",
        "destroyworkspace", "destroyworkspacev2", "renameworkspace", "activespecial", "activespecialv2", "focusedmon", "focusedmonv2"]
    readonly property var ignoredEvents: ["openlayer", "closelayer", "screencast", "screencastv2", "windowtitle", "activelayout", "submap", "bell"]
    property var dirty: ({})

    // Coalesce compositor events into one refresh per affected data set before notifying UI
    // consumers.
    function markDirty(kinds) {
        for (const kind of kinds) root.dirty[kind] = true;
        if (!refreshTimer.running) refreshTimer.start();
    }

    function patchWindowTitle(data) { // windowtitlev2: "ADDRESS,TITLE" (address without 0x)
        const comma = data.indexOf(",");
        const win = root.windowByAddress[`0x${data.substring(0, comma)}`];
        if (!win) {
            root.markDirty(["clients"]);
            return;
        }
        win.title = data.substring(comma + 1);
        root.windowList = root.windowList.slice(); // Notify bindings
    }

    Timer {
        id: refreshTimer
        interval: 50
        onTriggered: {
            const dirty = root.dirty;
            root.dirty = {};
            if (dirty.clients) root.updateWindowList();
            if (dirty.monitors) root.updateMonitors();
            if (dirty.layers) root.updateLayers();
            if (dirty.workspaces) root.updateWorkspaces();
        }
    }

    Connections {
        target: Hyprland

        function onRawEvent(event) {
            const name = event.name;
            if (root.ignoredEvents.includes(name)) return;
            // Gesture progress and snap previews only move shell surfaces. Their consumers
            // already have the payload; querying all five compositor snapshots stalls the swipe.
            if (name === "custom" && (event.data.startsWith("gesture:") || event.data.startsWith("velora-snap-preview:"))) return;
            if (name === "windowtitlev2") root.patchWindowTitle(event.data);
            else if (root.clientEvents.includes(name)) root.markDirty(["clients", "workspaces"]); // Workspaces hold window counts
            else if (root.workspaceEvents.includes(name)) root.markDirty(["workspaces", "monitors"]);
            else if (name.startsWith("moveworkspace")) root.markDirty(["workspaces", "monitors", "clients"]);
            else root.markDirty(["clients", "monitors", "layers", "workspaces"]); // Unknown event: refresh everything
        }
    }

    Process {
        id: getClients
        command: ["hyprctl", "clients", "-j"]
        stdout: StdioCollector {
            id: clientsCollector
            onStreamFinished: {
                root.windowList = JSON.parse(clientsCollector.text)
                let tempWinByAddress = {};
                for (var i = 0; i < root.windowList.length; ++i) {
                    var win = root.windowList[i];
                    tempWinByAddress[win.address] = win;
                }
                root.windowByAddress = tempWinByAddress;
                root.addresses = root.windowList.map(win => win.address);
            }
        }
    }

    Process {
        id: getMonitors
        command: ["hyprctl", "monitors", "-j"]
        stdout: StdioCollector {
            id: monitorsCollector
            onStreamFinished: {
                root.monitors = JSON.parse(monitorsCollector.text);
            }
        }
    }

    Process {
        id: getLayers
        command: ["hyprctl", "layers", "-j"]
        stdout: StdioCollector {
            id: layersCollector
            onStreamFinished: {
                root.layers = JSON.parse(layersCollector.text);
            }
        }
    }

    Process {
        id: getWorkspaces
        command: ["hyprctl", "workspaces", "-j"]
        stdout: StdioCollector {
            id: workspacesCollector
            onStreamFinished: {
                var rawWorkspaces = JSON.parse(workspacesCollector.text);
                // Filter out invalid workspace ids (e.g. lock-screen temp workspace 2147483647 - N)
                root.workspaces = rawWorkspaces.filter(ws => ws.id >= 1 && ws.id <= 100);
                let tempWorkspaceById = {};
                for (var i = 0; i < root.workspaces.length; ++i) {
                    var ws = root.workspaces[i];
                    tempWorkspaceById[ws.id] = ws;
                }
                root.workspaceById = tempWorkspaceById;
                root.workspaceIds = root.workspaces.map(ws => ws.id);
            }
        }
    }

    Process {
        id: getActiveWorkspace
        command: ["hyprctl", "activeworkspace", "-j"]
        stdout: StdioCollector {
            id: activeWorkspaceCollector
            onStreamFinished: {
                root.activeWorkspace = JSON.parse(activeWorkspaceCollector.text);
            }
        }
    }
}
