pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland

Scope {
    id: root
    required property var previews
    property bool enabled: false
    readonly property var windows: enabled ? ToplevelManager.toplevels.values.map(owner => {
        const client = HyprlandData.clientForToplevel(owner);
        return {owner, id: String(client?.stableId ?? ""), size: client?.size};
    }).filter(window => window.id) : []
    property var known: []
    property var queue: []
    property var current: null
    property int token: 0
    property var loading: null
    readonly property var frame: enabled && token && current ? previews.frames[current.id] : null
    readonly property var focused: enabled ? ToplevelManager.activeToplevel : null
    property var lastFocused: null

    // Resizing a window can make a previously full-size snapshot too small.
    function sameWindow(a, b) {
        return a.owner === b.owner && a.id === b.id
            && a.size?.[0] === b.size?.[0] && a.size?.[1] === b.size?.[1];
    }

    function reconcile() {
        const present = entry => windows.some(window => sameWindow(window, entry));
        if (current && !present(current)) finish();
        queue = queue.filter(present);
        for (const window of windows) {
            if (!known.some(entry => sameWindow(entry, window))) queue.push(window);
        }
        known = windows;
        if (queue.length) next.start();
    }

    function enqueue(owner, onlyIfMissing = false) {
        const window = known.find(entry => entry.owner === owner);
        if (!window || (current && sameWindow(window, current))) return;
        if (onlyIfMissing && previews.cached(owner, window.id)) return;
        queue = [window, ...queue.filter(entry => !sameWindow(entry, window))];
        next.start();
    }
    onWindowsChanged: Qt.callLater(reconcile)
    onFocusedChanged: {
        // The frame after leaving an application is usually the one the user
        // recognizes when switching back. Idle windows need no polling.
        if (enabled) {
            enqueue(lastFocused);
            enqueue(focused, true);
        }
        lastFocused = focused;
    }
    onEnabledChanged: if (!enabled) {
        queue = [];
        known = [];
        lastFocused = null;
        if (current) finish();
    }

    Timer {
        id: next
        interval: 0
        onTriggered: {
            if (!root.enabled || root.current || !root.queue.length) return;
            const window = root.queue.shift();
            if (!root.windows.some(entry => root.sameWindow(entry, window))) { restart(); return; }
            root.current = window;
            // Leave capacity in the broker for foreground requests. It releases
            // the PNG when the last subscriber has decoded it.
            timeout.restart();
            const limit = root.previews.thumbnailLimit;
            root.token = root.previews.acquire(window.id, limit.width, limit.height, false, false, -1,
                window.size?.[0] ?? 0, window.size?.[1] ?? 0);
        }
    }
    // The broker retries transient capture failures. A window that cannot be
    // captured must also give the next window a turn.
    Timer { id: timeout; interval: 4500; onTriggered: root.finish() }

    // Release the broker subscription after decoding or timing out, then let the next window warm
    // its thumbnail.
    function finish() {
        const previous = token;
        token = 0;
        timeout.stop();
        current = null;
        loading = null;
        decoder.source = "";
        if (previous) previews.release(previous);
        if (enabled && queue.length) next.start();
    }
    Connections {
        target: root.current?.owner ?? null
        function onClosed() { root.finish(); }
    }
    Connections {
        target: root.previews
        function onThumbnailLimitChanged() {
            if (!root.enabled) return;
            if (root.current) root.finish();
            root.queue = root.windows.slice();
            next.start();
        }
        function onCaptureFailed(identifier) {
            if (root.current?.id !== identifier || root.current.retried || !root.queue.length) return;
            // Warm the other windows before letting the broker retry this one.
            root.queue.push(Object.assign({}, root.current, {retried: true}));
            root.finish();
        }
    }

    onFrameChanged: {
        if (!frame || loading) return;
        const size = previews.thumbnailSize(frame.width, frame.height);
        // A foreground request for the same window can share this capture at
        // a higher resolution. Pin it at the shared thumbnail size in that case.
        loading = size.width === frame.width && size.height === frame.height ? frame
            : {source: frame.source, width: size.width, height: size.height, decodeSize: size};
        decoder.sourceSize = loading.decodeSize ?? Qt.size(-1, -1);
        decoder.source = loading.source;
    }
    Image {
        id: decoder
        visible: false
        asynchronous: true
        cache: true
        fillMode: Image.PreserveAspectFit
        onStatusChanged: {
            if (!root.enabled || !root.current || !root.loading || source.toString() !== String(root.loading.source)) return;
            if (status === Image.Ready) {
                if (root.windows.some(entry => root.sameWindow(entry, root.current)))
                    root.previews.remember(root.current.owner, root.current.id, root.loading);
                root.finish();
            } else if (status === Image.Error) root.finish();
        }
    }
}
