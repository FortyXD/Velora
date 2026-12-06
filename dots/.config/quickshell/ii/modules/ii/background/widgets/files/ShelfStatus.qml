pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// All visible shelves share the same metadata watcher. Its lifetime follows the set of paths.
Singleton {
    id: root
    property int nextTicket: 0
    property var requests: ({})
    property var status: ({})
    readonly property string wanted: JSON.stringify([...new Set([].concat(...Object.values(requests)))].sort())

    function subscribe(ticket, urls) {
        const updated = Object.assign({}, requests);
        if (urls.length) updated[ticket] = urls;
        else delete updated[ticket];
        requests = updated;
    }

    Instantiator {
        model: root.wanted === "[]" ? [] : [root.wanted]
        delegate: Process {
            id: watcher
            required property string modelData
            command: [Quickshell.shellPath("scripts/helper"), "shelf-status", ...JSON.parse(modelData)]
            running: true
            stdout: SplitParser {
                onRead: line => {
                    if (watcher.modelData === root.wanted) {
                        try { root.status = JSON.parse(line); } catch (error) {}
                    }
                }
            }
        }
    }
}
