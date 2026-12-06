pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs

Singleton {
    id: root
    property var subscriptions: ({})
    property var frames: ({})
    property int nextToken: 0
    property int nextGeneration: 0
    property bool ready: false
    readonly property bool wanted: Object.keys(subscriptions).length > 0 && !GlobalStates.screenLocked
    property bool preload: false
    readonly property size brokerLimit: Qt.size(1024, 768)
    // Cover the 340-pixel workspace popup with sampling headroom and allow
    // portrait windows the same detail. The helper accepts up to 1024 × 768.
    readonly property size thumbnailLimit: {
        const scale = Math.max(2, ...Quickshell.screens.map(screen => screen.devicePixelRatio));
        const edge = Math.ceil(360 * scale);
        return Qt.size(Math.min(brokerLimit.width, edge), Math.min(brokerLimit.height, edge));
    }
    signal captureFailed(string identifier)

    WindowPreviewPreloader {
        previews: root
        enabled: root.preload && !GlobalStates.screenLocked
    }

    function thumbnailSize(width, height) {
        const scale = Math.min(1, thumbnailLimit.width / width, thumbnailLimit.height / height);
        return Qt.size(Math.max(1, Math.round(width * scale)), Math.max(1, Math.round(height * scale)));
    }

    // A holder pins Qt's already decoded pixmap. Active capture files can then
    // be unlinked, even if the next consumer belongs to a different popup.
    property var recent: []
    property int cacheLifetime: 30000
    property int cacheGeneration: 0
    Component {
        id: holderFactory
        QtObject {
            id: holder
            required property var owner
            property string identifier
            property var frame: null
            property var grab: null
            property Image pin: Image { cache: true; asynchronous: true; fillMode: Image.PreserveAspectFit }
            property Timer expiry: Timer {
                interval: root.cacheLifetime
                onTriggered: {
                    if (Object.values(root.subscriptions).some(item => item.id === holder.identifier))
                        restart();
                    else root.forget(holder);
                }
            }
            property Connections closeConnection: Connections {
                target: holder.owner
                function onClosed() { root.forget(holder); }
            }
            onOwnerChanged: if (!owner) root.forget(holder)
        }
    }
    function forget(holder) {
        if (!recent.includes(holder)) return;
        recent = recent.filter(entry => entry !== holder);
        holder.frame = null;
        holder.pin.source = "";
        holder.grab = null;
        holder.destroy();
    }
    function cached(owner, id) {
        if (!owner || GlobalStates.screenLocked) return null;
        return recent.find(entry => entry.owner === owner && entry.identifier === id)?.frame ?? null;
    }
    function remember(owner, id, frame, grab = null) {
        if (!owner || !frame || GlobalStates.screenLocked) return;
        // A live popup may use a larger frame. The preloader supplies the bounded
        // version once it is decoded, before releasing the capture file.
        if (preload && (frame.width > thumbnailLimit.width || frame.height > thumbnailLimit.height)) return;
        let holder = recent.find(entry => entry.owner === owner);
        if (!holder) holder = holderFactory.createObject(root, {owner: owner});
        if (holder.frame !== frame) {
            holder.identifier = id;
            holder.grab = grab;
            holder.pin.sourceSize = frame.decodeSize ?? Qt.size(-1, -1);
            holder.pin.source = grab ? "" : frame.source;
            holder.frame = frame;
        }
        if (preload) {
            if (!recent.includes(holder)) recent = [...recent, holder];
            return;
        }
        holder.expiry.restart();
        if (recent[0] !== holder)
            recent = [holder, ...recent.filter(entry => entry !== holder)];
        if (recent.length > 8) forget(recent[8]);
    }

    function clearCache() {
        cacheGeneration++;
        for (const holder of recent.slice()) forget(holder);
    }
    onPreloadChanged: clearCache()

    function generationFor(id) {
        return Object.values(subscriptions).find(item => item.id === id)?.generation ?? ++nextGeneration;
    }
    // Return a subscription token to release when the view closes. Views of the same window share
    // one capture generation.
    function acquire(id, width, height, live, cursor, priority = 0, sourceWidth = 0, sourceHeight = 0) {
        const token = ++nextToken;
        const generation = generationFor(id);
        subscriptions = Object.assign({}, subscriptions, {[token]: {id, width, height, live, cursor,
            priority, sourceWidth, sourceHeight, generation, refresh: 0}});
        flushTimer.start();
        return token;
    }
    function release(token) {
        const releasedId = subscriptions[token]?.id;
        const updated = Object.assign({}, subscriptions);
        delete updated[token];
        subscriptions = updated;
        const retained = {};
        for (const item of Object.values(updated)) if (frames[item.id]) retained[item.id] = frames[item.id];
        frames = retained;
        if (!preload && releasedId && !Object.values(updated).some(item => item.id === releasedId))
            recent.find(holder => holder.identifier === releasedId)?.expiry.restart();
        flushTimer.start();
    }
    function update(token, id, width, height, live, cursor, priority = 0, sourceWidth = 0, sourceHeight = 0) {
        const previous = subscriptions[token];
        if (!previous) return;
        if (previous.id === id && previous.width === width && previous.height === height
            && previous.live === live && previous.cursor === cursor && previous.priority === priority
            && previous.sourceWidth === sourceWidth && previous.sourceHeight === sourceHeight) return;
        const generation = previous.id === id ? previous.generation : generationFor(id);
        subscriptions = Object.assign({}, subscriptions, {[token]: {id, width, height, live, cursor,
            priority, sourceWidth, sourceHeight, generation, refresh: previous.refresh}});
        if (previous.id !== id && !Object.values(subscriptions).some(item => item.id === previous.id)) {
            const retained = Object.assign({}, frames);
            delete retained[previous.id];
            frames = retained;
        }
        flushTimer.start();
    }
    function refresh(token) {
        if (!subscriptions[token]) return;
        subscriptions[token].refresh++;
        flushTimer.start();
    }
    // Merge overlapping requests before writing the broker's subscription set so multiple popups
    // can share the same frame.
    function send() {
        if (!ready) return;
        const merged = {};
        if (!GlobalStates.screenLocked) for (const item of Object.values(subscriptions)) {
            const previous = merged[item.id];
            merged[item.id] = previous ? Object.assign({}, item, {
                width: Math.max(item.width, previous.width), height: Math.max(item.height, previous.height),
                live: item.live || previous.live, cursor: item.cursor || previous.cursor,
                priority: Math.max(item.priority, previous.priority), refresh: Math.max(item.refresh, previous.refresh)
            }) : item;
        }
        worker.write(JSON.stringify({op: "set", windows: Object.values(merged).sort((a, b) => b.priority - a.priority)}) + "\n");
    }
    function handle(line) {
        try {
            const message = JSON.parse(line);
            if (message.event === "ready") { ready = true; send(); }
            else if (message.event === "error") captureFailed(message.id);
            else if (message.event === "frame" && wanted && Object.values(subscriptions).some(item =>
                item.id === message.id && item.generation === message.generation)) {
                frames = Object.assign({}, frames, {[message.id]: {
                    source: "file://" + message.path + "?revision=" + message.revision,
                    width: message.width, height: message.height
                }});
            }
        } catch (error) { console.warn("[WindowPreviews]", error); }
    }
    Connections {
        target: GlobalStates
        function onScreenLockedChanged() {
            if (GlobalStates.screenLocked) {
                root.clearCache();
                root.frames = {};
                root.send();
                worker.running = false;
            }
        }
    }
    onWantedChanged: {
        if (wanted) { stopTimer.stop(); worker.running = true; }
        else { send(); frames = {}; stopTimer.restart(); }
    }
    Timer { id: flushTimer; interval: 0; onTriggered: root.send() }
    Timer { id: stopTimer; interval: 3000; onTriggered: if (!root.wanted) worker.running = false }
    Timer { id: retryTimer; interval: 3000; onTriggered: if (root.wanted) worker.running = true }
    Process {
        id: worker
        command: [Quickshell.shellPath("scripts/helper"), "window-previews"]
        stdinEnabled: true
        stdout: SplitParser { onRead: line => root.handle(line) }
        onExited: { root.ready = false; root.frames = {}; if (root.wanted) retryTimer.restart(); }
    }
}
