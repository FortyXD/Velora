pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

Singleton {
    id: root
    property int users: 0
    readonly property bool active: users > 0 && !PowerSaving.cutVisualizer
    property var bands: []

    onActiveChanged: {
        retry.stop();
        capture.running = active;
        if (!active) capture.clearFrame();
    }

    Process {
        id: capture
        command: ["cava", "-p", Quickshell.shellPath("scripts/cava/raw_output_config.txt")]
        property string previousFrame: ""
        function clearFrame() {
            previousFrame = "";
            if (root.bands.length) root.bands = [];
        }
        stdout: SplitParser {
            onRead: line => {
                if (!root.active || line === capture.previousFrame) return;
                const fields = line.trim().split(";");
                if (fields[fields.length - 1] === "") fields.pop();
                if (fields.length !== 50) return;
                const bands = fields.map(field => field === "" ? NaN : Number(field));
                if (!bands.every(value => Number.isFinite(value) && value >= 0 && value <= 1000)) return;
                capture.previousFrame = line;
                root.bands = bands;
            }
        }
        onExited: {
            clearFrame();
            if (root.active) retry.restart();
        }
    }
    Timer {
        id: retry
        interval: 4000
        onTriggered: if (root.active) capture.running = true
    }
}
