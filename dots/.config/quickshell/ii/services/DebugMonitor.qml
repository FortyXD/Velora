pragma Singleton
pragma ComponentBehavior: Bound
import QtCore
import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common.functions
import qs.modules.common.panels

// The main panel runs one resource sampler. Settings reads the panel's samples over a per-
// compositor socket while its debug page is open.
Singleton {
    id: root
    // The same saved Hyprland option enables its native per-output FPS/frame-time display.
    readonly property bool enabled: HyprlandSettings.overrides["debug:overlay"] === true
    property bool mainShell: false
    property bool pageOpen: false
    readonly property bool collecting: enabled && mainShell && !GlobalStates.screenLocked && Quickshell.screens.length > 0
    readonly property bool reading: enabled && pageOpen && !mainShell
    readonly property string socketPath: FileUtils.trimFileProtocol(StandardPaths.writableLocation(StandardPaths.RuntimeLocation))
        + "/velora-debug-" + Qt.md5(Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") || Quickshell.env("WAYLAND_DISPLAY") || "local").slice(0, 12) + ".sock"
    property var sample: null
    readonly property DebugHudFeed hud: DebugHudFeed { collecting: root.collecting }
    property var remoteFrames: ({})
    property bool remoteFrameUnavailable: false
    readonly property var frames: mainShell ? hud.frames : remoteFrames
    readonly property bool frameUnavailable: mainShell ? hud.unavailable : remoteFrameUnavailable
    readonly property string statusText: {
        if (!enabled) return "";
        if (!sample) return Translation.tr("Waiting for the shell’s readings…");
        if (sample.unavailable === "helper") return Translation.tr("Update velora-helper to enable resource monitoring.");
        return sample.unavailable ? Translation.tr("Resource sampler unavailable. Retrying…") : "";
    }

    function accept(line, fromShell) {
        try {
            const data = JSON.parse(line);
            if (fromShell && data?.frames) {
                remoteFrames = data.frames;
                remoteFrameUnavailable = data.unavailable === true;
                return;
            }
            sample = Array.isArray(data?.processes) && Array.isArray(data.gpus) ? data : null;
        } catch (_) {
            sample = null;
        }
    }
    function clearReader() {
        sample = null;
        remoteFrames = ({});
        remoteFrameUnavailable = false;
    }

    onCollectingChanged: {
        retry.stop();
        sampler.running = collecting;
        if (!collecting) sample = null;
    }
    Process {
        id: sampler
        command: [Quickshell.shellPath("scripts/helper"), "debug-monitor"]
        stdout: SplitParser { onRead: line => { if (root.collecting) root.accept(line, false); } }
        stderr: StdioCollector { id: diagnostic }
        onExited: (code, status) => {
            if (!root.collecting) return;
            // A linked shell can pick up a new command before the installed binary does.
            const reason = code === 127 || diagnostic.text.includes("unknown command: debug-monitor") ? "helper" : "temporary";
            if (root.sample?.unavailable !== reason)
                root.sample = {unavailable: reason, processes: [], gpus: []};
            retry.restart();
        }
    }
    Timer {
        id: retry
        interval: root.sample?.unavailable === "helper" ? 10000 : 2000
        onTriggered: if (root.collecting) sampler.running = true
    }

    // A settings window can open/close at any time. It subscribes to the shell's readings.
    SocketServer {
        active: root.mainShell && root.enabled
        path: root.socketPath
        handler: Socket {
            id: peer
            function sendSample() {
                if (!connected) return;
                write(JSON.stringify(root.sample) + "\n");
                flush();
            }
            function sendFrames() {
                if (!connected) return;
                write(JSON.stringify({frames: root.frames, unavailable: root.frameUnavailable}) + "\n");
                flush();
            }
            onConnectionStateChanged: { sendSample(); sendFrames(); }
            property Connections updates: Connections {
                target: root
                function onSampleChanged() { peer.sendSample(); }
                function onFramesChanged() { peer.sendFrames(); }
                function onFrameUnavailableChanged() { peer.sendFrames(); }
            }
        }
    }
    Socket {
        id: reader
        path: root.socketPath
        parser: SplitParser { onRead: line => { if (root.reading) root.accept(line, true); } }
        onConnectionStateChanged: if (!connected && !root.mainShell) root.clearReader()
    }
    Timer {
        property int attempts: 0
        running: root.reading && !reader.connected
        triggeredOnStart: true
        repeat: true
        interval: Math.min(2000, 50 * Math.pow(2, attempts))
        onRunningChanged: if (!running) attempts = 0
        onTriggered: {
            attempts = Math.min(6, attempts + 1);
            reader.connected = true;
        }
    }
    onReadingChanged: if (!reading && !mainShell) {
        reader.connected = false;
        clearReader();
    }
}
