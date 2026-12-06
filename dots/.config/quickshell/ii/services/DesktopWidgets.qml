pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions
import "../modules/ii/background/widgets/DesktopWidgetGeometry.js" as Geometry
import "../modules/ii/background/widgets/files/FileLinks.js" as FileLinks

Singleton {
    id: root

    function definition(type, name, description, icon, component, height) {
        return {type, name, description, icon, component, width: 320, height, sizes: ["small", "medium", "large"]};
    }
    readonly property var catalog: [
        definition("clock", Translation.tr("Clock"), Translation.tr("Analog or digital desktop clock"), "schedule", "clock/ClockWidget.qml", 100),
        definition("weather", Translation.tr("Weather"), Translation.tr("Current temperature and conditions"), "partly_cloudy_day", "weather/WeatherWidget.qml", 110),
        definition("systemMonitor", Translation.tr("System monitor"), Translation.tr("CPU, memory, temperature, disk and network"), "monitor_heart", "systemMonitor/SystemMonitorWidget.qml", 96),
        definition("media", Translation.tr("Media"), Translation.tr("Cover art and playback controls"), "music_note", "media/MediaWidget.qml", 106),
        definition("audioSpectrum", Translation.tr("Audio spectrum"), Translation.tr("See bass, mids and treble move with the sound playing on your device"), "graphic_eq", "spectrum/AudioSpectrumWidget.qml", 152),
        definition("calendar", Translation.tr("Calendar"), Translation.tr("This month at a glance"), "calendar_month", "calendar/CalendarDesktopWidget.qml", 312),
        definition("countdown", Translation.tr("Countdown"), Translation.tr("Days left until a date you care about"), "hourglass_top", "countdown/CountdownWidget.qml", 174),
        definition("note", Translation.tr("Note"), Translation.tr("A sticky note you can edit on the desktop"), "sticky_note_2", "note/NoteWidget.qml", 174),
        definition("pomodoro", Translation.tr("Pomodoro"), Translation.tr("Focus timer with breaks"), "timer", "pomodoro/PomodoroDesktopWidget.qml", 110),
        definition("fileShelf", Translation.tr("File shelf"), Translation.tr("Keep links to files and folders from different places"), "bookmarks", "files/FileShelfWidget.qml", 250),
        definition("folder", Translation.tr("Folder"), Translation.tr("Browse the contents of one folder"), "folder_open", "files/FolderWidget.qml", 250),
        definition("tasks", Translation.tr("Tasks"), Translation.tr("Your shared to-do list"), "checklist", "tasks/TasksWidget.qml", 225),
        definition("favorites", Translation.tr("Favorite applications"), Translation.tr("Choose and launch your favorite apps"), "apps", "favorites/FavoritesWidget.qml", 240)
    ]
    function entry(type) { return catalog.find(def => def.type === type); }

    function savedList(value) {
        const array = Array.isArray(value) ? value : ObjectUtils.isQtArrayLike(value) ? ObjectUtils.toPlainObject(value) : null;
        return array?.filter(item => item && entry(item.type) && typeof item.uid === "string") ?? null;
    }
    function originalLayout(settings) {
        return savedList(settings.instances) ?? catalog.filter(def => settings[def.type]?.enable).map(def => {
                const opts = settings[def.type];
                return {uid: "legacy-" + def.type, type: def.type, screen: "*", x: opts.x, y: opts.y,
                    size: "medium", placementStrategy: opts.placementStrategy, options: {}};
        });
    }
    function onScreen(items, name) {
        return items.filter(item => item.screen === "*" || item.screen === name);
    }
    function initialSharedItems(settings) {
        const items = originalLayout(settings);
        // A pre-existing per-monitor desktop has no shared layout yet. Choose the first
        // saved output, independent of the order in which the compositor connects outputs.
        const source = items.find(item => item.screen !== "*")?.screen;
        return onScreen(items, source).map(item => Object.assign({}, item, {screen:"*"}));
    }
    function itemsFrom(settings, screenName) {
        if (!settings) return [];
        if (settings.sharedLayout !== false)
            return savedList(settings.sharedInstances) ?? initialSharedItems(settings);
        const items = originalLayout(settings);
        return screenName ? onScreen(items, screenName) : items;
    }
    readonly property bool sharedLayout: Config.options.background.widgets.sharedLayout
    readonly property var allItems: itemsFrom(Config.options.background.widgets, "")
    function itemsForScreen(screenName) { return itemsFrom(Config.options.background.widgets, screenName); }

    function merged(base, patch) {
        const result = Object.assign({}, base);
        for (const key of Object.keys(patch ?? {})) {
            const value = patch[key];
            result[key] = value && typeof value === "object" && !Array.isArray(value)
                ? merged(base?.[key], value) : value;
        }
        return result;
    }
    function optionsFor(item, settings = Config.options.background.widgets, preview = false) {
        if (!item) return {};
        const base = settings[item.type] ? ObjectUtils.toPlainObject(settings[item.type]) : {};
        if (item.type === "note" && item.uid !== "legacy-note") {
            base.title = "";
            base.text = "";
        }
        const appearance = DesktopWidgetStyle.resolve(item.options?.appearance ?? base.appearance, settings.cardStyle);
        const styled = appearance.design !== "classic" ? merged(base, catalogOptions(item.type)) : base;
        const options = merged(styled, item.options);
        options.appearance = appearance;
        if (item.type === "note") {
            if (preview) {
                options.title = Translation.tr("Note");
                options.text = Translation.tr("Plan the day");
            } else if (settings === Config.options.background.widgets) {
                Object.assign(options, personalFor(item.uid));
            }
        }
        return Object.assign(options, {enable: true, x: item.x, y: item.y, placementStrategy: item.placementStrategy});
    }

    // Private content lives outside config.json, so a theme can carry a layout without carrying files.
    property var personal: ({})
    property bool personalLoaded: false
    FileView {
        id: privateFile
        path: Directories.shellConfig + "/widget-content.json"
        blockLoading: true
        blockWrites: true
        watchChanges: Config.isSettingsApp
        onFileChanged: reload()
        onLoaded: {
            try {
                const data = JSON.parse(text());
                const loaded = {};
                for (const [uid, entry] of Object.entries(data ?? {})) {
                    if (entry && typeof entry === "object" && !Array.isArray(entry))
                        loaded[uid] = root.normalizePersonal(entry);
                }
                root.personal = loaded;
                root.personalLoaded = true;
            } catch (error) {
                console.warn("[Widgets] Could not read widget-content.json:", error);
            }
        }
        onLoadFailed: error => { if (error === FileViewError.FileNotFound) root.personalLoaded = true; }
        onSaveFailed: error => Config.reportSaveFailure()
    }
    function personalFor(uid) { return personal[uid] ?? {}; }

    function newUid(type) {
        return type + "-" + Date.now().toString(36) + "-" + Math.random().toString(36).slice(2, 10);
    }
    function catalogOptions(type) {
        const options = {};
        if (type === "fileShelf" || type === "folder") options.view = "grid";
        if (type === "clock") {
            options.style = "digital";
            options.digital = {showDate: false, font: {size: 48}};
        }
        if (type === "media") options.hideWhenIdle = false;
        if (type === "systemMonitor") Object.assign(options, {showMemory:false, showTemperature:false, showDisk:false, showNetwork:false});
        return options;
    }
    function catalogItem(type, uid = "", screen = "*", x = 0, y = 0) {
        return {uid, type, screen, x, y, size: "medium", placementStrategy: "free", options: {appearance: {design: "catalog"}}};
    }
    function add(type, screen, x = -1, y = -1) {
        if (!entry(type)) return "";
        const uid = newUid(type);
        submit({action: "add", uid, type, screen, x, y});
        return uid;
    }
    function duplicate(uid, screen, x = -1, y = -1) {
        const source = allItems.find(item => item.uid === uid);
        if (!source) return "";
        const copyUid = newUid(source.type);
        submit({action: "duplicate", uid, copyUid, screen, x, y});
        return copyUid;
    }
    function move(uid, screen, x, y, fromScreen = screen) {
        submit({action: "update", uid, fromScreen, patch: {screen, x, y, placementStrategy: "free"}});
    }
    function update(uid, patch) { submit({action: "update", uid, patch}); }
    function setOption(uid, key, value) { submit({action: "option", uid, key, value}); }
    function setPersonal(uid, patch) { submit({action: "personal", uid, patch}); }
    function setFavorite(appId, pinned) { submit({action: "favorite", appId, pinned}); }
    function setSharedLayout(enabled, referenceScreen) {
        return submit({action:"layout", shared:enabled, screen:referenceScreen});
    }
    function editLinks(uid, operation, urls, value = null) { submit({action: "links", uid, operation, urls, value}); }
    function normalizePersonal(content) {
        const result = Object.assign({}, content);
        if ("links" in result) result.links = FileLinks.restore(result.links);
        if ("folder" in result) result.folder = FileLinks.localUrl(result.folder);
        return result;
    }
    function remove(uid, fromScreen = "") { submit({action: "remove", uid, fromScreen}); }

    // Settings sends one operation at a time to the shell. Concurrent changes to different
    // properties merge against the latest instance, and a drop never writes on pointer motion.
    property var requests: []
    function submit(request) {
        if (!Config.isSettingsApp) return apply(request);
        requests = requests.concat([request]);
        sendNext();
    }
    function sendNext() {
        if (sender.running || !requests.length) return;
        sender.command = ["qs", "-c", "ii", "ipc", "call", "desktopWidgets", "change", JSON.stringify(requests[0])];
        sender.running = true;
    }
    Process {
        id: sender
        stdout: StdioCollector {
            onStreamFinished: if (text.trim() === "false") Config.reportSaveFailure()
        }
        onExited: code => {
            if (code !== 0) Config.reportSaveFailure();
            root.requests = root.requests.slice(1);
            Qt.callLater(root.sendNext);
        }
    }

    function compactCpu(options) {
        return ["catalog", "outline"].includes(options?.appearance?.design) && options.showCpu && options.showGraphs
            && !options.showMemory && !options.showSwap && !options.showTemperature && !options.showDisk && !options.showNetwork;
    }

    function contentHeight(def, options) {
        const type = def.type;
        const illustrated = ["catalog", "outline"].includes(options?.appearance?.design);
        if (type === "clock" && options) {
            const quoteHeight = options.quote?.enable && options.quote.text ? 38 : 0;
            if (options.style === "cookie")
                return (illustrated ? 254 : def.width) + quoteHeight;
            const fontSize = options.digital?.font?.size ?? 48;
            const vertical = options.digital?.vertical;
            const dateHeight = options.digital?.showDate ? 30 : 0;
            return Math.max(def.height, Math.ceil(fontSize * (vertical ? 2.4 : 1.4)) + (illustrated ? 24 : 0)) + dateHeight + quoteHeight;
        }
        if (type === "systemMonitor" && options && !compactCpu(options)) {
            const graphs = Number(!!options.showCpu) + Number(!!options.showMemory);
            const bars = Number(!!options.showSwap) + Number(!!options.showTemperature) + Number(!!options.showDisk);
            return 64 + graphs * (options.showGraphs ? 72 : 44) + bars * 44 + (options.showNetwork ? 32 : 0);
        }
        if (type === "weather" && options?.style === "card") return 192;
        if (type === "weather" && !illustrated) return 200;
        if (type === "media" && !illustrated) return Appearance.sizes.mediaControlsHeight;
        if (type === "pomodoro" && !illustrated) return 372;
        return def.height;
    }
    // Every card of a given size fits the same column. Reserve whole grid rows
    // for the configured content, including before files or sensor readings arrive.
    function sizeFor(type, options, size) {
        const def = entry(type);
        if (!def || (type === "clock" && options?.showOnlyWhenLocked)) return Qt.size(0, 0);
        const scale = Geometry.factor(size);
        return Qt.size(Math.round(def.width * scale), Math.ceil(contentHeight(def, options) * scale / Geometry.gridStep) * Geometry.gridStep);
    }
    function extent(item) {
        return sizeFor(item.type, optionsFor(item), item.size);
    }
    // A shell canvas may supply the actual settled bounds of its widgets.
    property var canvases: ({})
    // Settings can rebuild a monitor preview while the shell unmaps a covered
    // desktop. Keep settled placements for the lifetime of the layout in each process.
    property var placementCaches: new Map()
    function placementsFor(screen) {
        const key = JSON.stringify([sharedLayout, screen]);
        if (!placementCaches.has(key)) placementCaches.set(key, Object.create(null));
        return placementCaches.get(key);
    }
    function freePoint(item, measuredSize = null, screen = item.screen) {
        const canvas = canvases[screen];
        const display = Quickshell.screens.find(s => s.name === screen) ?? Quickshell.screens[0];
        const area = canvas?.workArea ?? {x: 16, y: 56, width: Math.max(100, (display?.width ?? 1280) - 32),
            height: Math.max(100, (display?.height ?? 720) - 112)};
        const size = measuredSize ?? extent(item);
        const measured = canvas?.rectangles?.() ?? [];
        // A second fast click may arrive before the first asynchronous Loader is ready.
        const obstacles = itemsForScreen(screen).map(peer => {
            const rect = measured.find(rect => rect.uid === peer.uid);
            if (rect) return rect;
            const size = extent(peer);
            return {x: peer.x, y: peer.y, width: size.width, height: size.height};
        });
        const right = Math.max(area.x, area.x + area.width - size.width);
        const bottom = Math.max(area.y, area.y + area.height - size.height);
        for (let y = area.y; y <= bottom; y += 16) {
            for (let x = area.x; x <= right; x += 16) {
                if (obstacles.every(r => x + size.width + 8 <= r.x || r.x + r.width + 8 <= x
                    || y + size.height + 8 <= r.y || r.y + r.height + 8 <= y)) return {x, y};
            }
        }
        return {x: right, y: bottom};
    }
    function copyContent(source, copyUid, destination) {
        const content = Object.assign({}, personalFor(source.uid));
        if (source.type === "note") {
            const note = optionsFor(source);
            content.text = note.text;
            content.title = note.title;
        }
        if (Object.keys(content).length) destination[copyUid] = JSON.parse(JSON.stringify(content));
    }
    function cloneForScreen(item, screen, content) {
        const copy = Object.assign({}, item, {screen, uid: newUid(item.type), options: merged({}, item.options)});
        copyContent(item, copy.uid, content);
        return copy;
    }
    function storeCopies(content) {
        if (!Object.keys(content).length) return;
        const next = Object.assign({}, personal, content);
        privateFile.setText(JSON.stringify(next));
        personal = next;
    }
    function materializeShared(settings) {
        if (settings.sharedInstances != null) return;
        const common = initialSharedItems(settings);
        const old = savedList(settings.instances);
        if (old?.some(item => item.screen !== "*")) {
            // Both layouts can now be edited. Give overlapping records independent
            // personal storage before the first change to the shared layout.
            const ids = new Set(common.map(item => item.uid));
            const content = {};
            const separate = old.map(item => ids.has(item.uid) ? cloneForScreen(item, item.screen, content) : item);
            storeCopies(content);
            settings.sharedInstances = common;
            settings.instances = separate;
        } else {
            settings.sharedInstances = common;
            settings.instances = null;
        }
    }
    function switchLayout(enabled, reference) {
        if (typeof enabled !== "boolean") return false;
        if (enabled === sharedLayout) return true;
        if (!personalLoaded) return false;
        const settings = Config.options.background.widgets;
        const outputs = Quickshell.screens.map(s => s.name).filter(Boolean);
        if (reference && reference !== "*" && !outputs.includes(reference)) outputs.push(reference);
        const content = {};
        if (enabled) {
            if (settings.sharedInstances == null) {
                const common = onScreen(originalLayout(settings), reference || outputs[0])
                    .map(item => cloneForScreen(item, "*", content));
                storeCopies(content);
                settings.sharedInstances = common;
            }
        } else {
            materializeShared(settings);
            const common = savedList(settings.sharedInstances);
            const sharedIds = new Set(common.map(item => item.uid));
            const separate = savedList(settings.instances) ?? common;
            const expanded = [];
            for (const item of separate) {
                if (item.screen !== "*" || !outputs.length) expanded.push(item);
                else for (const name of outputs) {
                    // A legacy wildcard in the independent layout already owns a
                    // private record. Keep it with the first output when splitting.
                    const keepUid = name === outputs[0] && !sharedIds.has(item.uid);
                    expanded.push(keepUid ? Object.assign({}, item, {screen:name}) : cloneForScreen(item, name, content));
                }
            }
            storeCopies(content);
            settings.instances = expanded;
        }
        settings.sharedLayout = enabled;
        return true;
    }
    function apply(request) {
        if (!Config.ready || !request) return false;
        if (request.action === "favorite") return LauncherApps.setPinned(request.appId, request.pinned);
        if (request.action === "layout") return switchLayout(request.shared, request.screen);
        if (typeof request.uid !== "string") return false;
        const settings = Config.options.background.widgets;
        if (sharedLayout && settings.sharedInstances == null) {
            if (!personalLoaded) return false;
            materializeShared(settings);
        }
        const items = allItems.slice();
        const index = items.findIndex(item => item.uid === request.uid);
        if (request.action === "add") {
            if (index >= 0 || !entry(request.type)) return false;
            const item = catalogItem(request.type, request.uid, sharedLayout ? "*" : request.screen || "*", request.x, request.y);
            if (!(item.x >= 0 && item.y >= 0)) Object.assign(item, freePoint(item, null, request.screen));
            items.push(item);
        } else {
            if (index < 0) return false;
            const item = items[index];
            // Materialize the other copies of an independent legacy wildcard when one
            // visible copy is moved to another output or dragged off the desktop.
            if (!sharedLayout && item.screen === "*" && request.fromScreen &&
                (request.action === "remove" || (request.action === "update" && request.patch?.screen && request.patch.screen !== "*"))) {
                const outputs = Quickshell.screens.map(s => s.name);
                if (outputs.includes(request.fromScreen)) {
                    if (!personalLoaded) return false;
                    const content = {};
                    for (const screen of outputs.filter(name => name !== request.fromScreen))
                        items.push(cloneForScreen(item, screen, content));
                    storeCopies(content);
                }
            }
            if (request.action === "duplicate") {
                if (!personalLoaded || typeof request.copyUid !== "string" || items.some(record => record.uid === request.copyUid)) return false;
                const copy = Object.assign({}, item, {uid: request.copyUid, screen: sharedLayout ? "*" : request.screen || item.screen,
                    placementStrategy: "free", options: merged({}, item.options)});
                if (request.x >= 0 && request.y >= 0) Object.assign(copy, {x: request.x, y: request.y});
                else {
                    const origin = canvases[item.screen] ?? canvases[request.screen];
                    const bounds = origin?.rectangles().find(rect => rect.uid === item.uid);
                    Object.assign(copy, freePoint(copy, bounds, request.screen));
                }
                const content = {};
                copyContent(item, copy.uid, content);
                storeCopies(content);
                items.push(copy);
            } else if (request.action === "remove") {
                items.splice(index, 1);
            } else if (request.action === "update") {
                const patch = request.patch ?? {};
                const changed = Object.assign({}, item);
                if (!sharedLayout && typeof patch.screen === "string" && patch.screen) changed.screen = patch.screen;
                for (const key of ["x", "y"]) {
                    if (Number.isFinite(patch[key])) changed[key] = Math.max(0, Math.round(patch[key]));
                }
                if (entry(item.type).sizes.includes(patch.size)) changed.size = patch.size;
                if (["free", "leastBusy", "mostBusy"].includes(patch.placementStrategy))
                    changed.placementStrategy = patch.placementStrategy;
                items[index] = changed;
            } else if (request.action === "links") {
                if (!personalLoaded || item.type !== "fileShelf") return false;
                const current = personalFor(item.uid).links ?? [];
                const changed = FileLinks.edit(current, request.operation, request.urls, request.value);
                if (current === changed) return true;
                return apply({action: "personal", uid: item.uid, patch: {links: changed}});
            } else if (request.action === "personal") {
                if (!personalLoaded || !request.patch || typeof request.patch !== "object") return false;
                const changed = Object.assign({}, personal, {[item.uid]: Object.assign({}, personalFor(item.uid), normalizePersonal(request.patch))});
                privateFile.setText(JSON.stringify(changed));
                personal = changed;
                return true;
            } else if (request.action === "option") {
                if (!request.key || !request.key.split(".").every(key => /^[A-Za-z][A-Za-z0-9]*$/.test(key) && !["constructor","prototype"].includes(key))) return false;
                if (item.type === "note" && ["title", "text"].includes(request.key))
                    return apply({action:"personal", uid:item.uid, patch:{[request.key]:request.value}});
                let path = request.key;
                let patch = request.value;
                if (path === "appearance.preset") {
                    if (!DesktopWidgetStyle.presets.includes(patch)) return false;
                    const saved = item.options?.appearance;
                    const previous = DesktopWidgetStyle.preset(saved, settings.cardStyle);
                    if (previous === patch) return true;
                    const change = {preset: patch};
                    // Seed the custom controls from the last committed look, including
                    // edits that reached the shell before this settings window refreshed.
                    if (!saved?.custom && (patch === "custom" || previous === "custom"))
                        change.custom = DesktopWidgetStyle.resolve(saved, settings.cardStyle);
                    path = "appearance";
                    patch = change;
                }
                for (const key of path.split(".").reverse()) patch = {[key]:patch};
                items[index] = Object.assign({}, item, {options: merged(item.options, patch)});
            } else return false;
        }
        if (sharedLayout) settings.sharedInstances = items;
        else settings.instances = items;
        return true;
    }
}
