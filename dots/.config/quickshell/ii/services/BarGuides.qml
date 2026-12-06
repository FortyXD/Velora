pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

Singleton {
    id: root
    property var sources: new Map()
    property var remote: ({})

    function forScreen(name, canvas = null) {
        const guides = Config.isSettingsApp ? remote[name] : sources.get(name)?.measure(!!canvas);
        if (!canvas || !guides) return guides;
        // The live widget canvas follows wallpaper parallax. Bar windows and
        // the settings map use screen coordinates.
        const rects = guides.rects.map(r => {
            const local = canvas.mapFromItem(null, r.x, r.y, r.width, r.height);
            return {x: local.x, y: local.y, width: local.width, height: local.height, item: r.item};
        });
        return {vertical: guides.vertical, rects};
    }
    function snapshot() {
        const result = {};
        for (const [name, source] of sources) result[name] = source.measure();
        return result;
    }
    // The settings map runs in a separate process. Read all outputs together
    // at the start of a gesture, including the ones a drag can cross into.
    function refresh() {
        if (Config.isSettingsApp && !reader.running) reader.running = true;
    }
    Process {
        id: reader
        command: ["qs", "-c", "ii", "ipc", "call", "desktopWidgets", "barGuides"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.remote = JSON.parse(text); }
                catch (error) { root.remote = {}; }
            }
        }
        onExited: code => { if (code !== 0) root.remote = {}; }
    }
}
