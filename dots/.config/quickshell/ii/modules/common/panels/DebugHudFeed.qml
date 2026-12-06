pragma ComponentBehavior: Bound
import QtCore
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions
import qs.services

// Receive compositor frame and key events from the debug HUD plugin. The panel sends its
// key-display preference back over the socket.
SocketServer {
    id: feed
    readonly property string displayName: (Quickshell.env("WAYLAND_DISPLAY") || "").split("/").pop()
    property bool collecting: false
    readonly property bool showKeys: Config.options.resources.debugShowKeys
    property var peer: null
    property var frames: ({})
    property string keys: ""
    property bool unavailable: false
    property Timer connectionTimeout: Timer {
        running: feed.active && !feed.peer
        interval: 3000
        onTriggered: feed.unavailable = true
    }
    active: collecting && displayName !== "" && !!Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
    path: FileUtils.trimFileProtocol(StandardPaths.writableLocation(StandardPaths.RuntimeLocation))
        + "/velora-hud-" + displayName + ".sock"

    function clear() { frames = ({}); keys = ""; }
    function sendPreference() {
        keys = "";
        if (peer?.connected) { peer.write(showKeys ? "1" : "0"); peer.flush(); }
    }
    onShowKeysChanged: sendPreference()
    onPeerChanged: unavailable = false
    onActiveChanged: if (!active) { clear(); unavailable = false; }

    function formatKeys(names) {
        const aliases = {Control_L: "Ctrl", Control_R: "Ctrl", Super_L: "Super", Super_R: "Super",
            Shift_L: "Shift", Shift_R: "Shift", Alt_L: "Alt", Alt_R: "Alt", ISO_Level3_Shift: "AltGr", space: "Space"};
        const labels = [...new Set(names.map(name => aliases[name] ?? KeyUtils.keyLabel(name)))];
        const mods = [...KeyUtils.modOrder, "AltGr"];
        return [...mods.filter(mod => labels.includes(mod)), ...labels.filter(key => !mods.includes(key))].join(" + ");
    }
    handler: Socket {
        id: socket
        onConnectionStateChanged: {
            if (connected) {
                feed.peer = socket;
                feed.clear();
                feed.sendPreference();
            } else if (feed.peer === socket) {
                feed.peer = null;
                feed.clear();
            }
        }
        parser: SplitParser {
            onRead: line => {
                if (!feed.active || feed.peer !== socket) return;
                try {
                    const data = JSON.parse(line);
                    if (data.frames && typeof data.frames === "object") feed.frames = data.frames;
                    if (feed.showKeys && Array.isArray(data.keys)) feed.keys = feed.formatKeys(data.keys);
                } catch (_) {}
            }
        }
    }
}
