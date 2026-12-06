import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets.widgetCanvas
import "DesktopWidgetGeometry.js" as Geometry

AbstractWidget {
    id: root

    required property string configEntryName
    required property int screenWidth
    required property int screenHeight
    required property int scaledScreenWidth
    required property int scaledScreenHeight
    required property real wallpaperScale
    required property Item placementCanvas
    property bool visibleWhenLocked: false
    property bool preview: false
    property string instanceUid: ""
    property bool widgetActive: !preview
    property bool updatesPaused: false
    readonly property bool updatesActive: widgetActive && !preview && !updatesPaused
    property var instance: null
    readonly property real instanceScale: Geometry.factor(instance?.size)
    readonly property real placedWidth: width
    readonly property real placedHeight: height
    function px(value) { return Math.round(value * instanceScale); }
    property bool draggingInstance: false
    property real dragX: 0
    property real dragY: 0
    property bool representedByDragImage: false
    property bool fadeOnLoad: true
    property real presentationOpacity: 1
    property real releaseOffsetX: 0
    property real releaseOffsetY: 0
    readonly property bool placementMotionAllowed: !PowerSaving.cutAnimations && Appearance.scaledDuration(200) > 0
    readonly property bool motionAllowed: !preview && placementMotionAllowed
    property bool constructed: false
    property bool awaitingPlacement: false
    property bool repositionOnAnalysis: false
    function takePointer() {
        const px = x, py = y;
        fadeIn.stop(); placement.stop();
        presentationOpacity = 1;
        dragX = px; dragY = py;
        releaseOffsetX = 0; releaseOffsetY = 0;
        draggingInstance = true;
    }
    function landFrom(px, py, automatic = false) {
        placement.stop();
        const animate = automatic ? placementMotionAllowed : motionAllowed;
        releaseOffsetX = animate ? px - targetX : 0;
        releaseOffsetY = animate ? py - targetY : 0;
        draggingInstance = false;
        representedByDragImage = false;
        const distance = Math.hypot(releaseOffsetX, releaseOffsetY);
        if (distance > 0) {
            placement.durationMs = Appearance.scaledDuration(automatic
                ? Math.min(380, 185 + 5 * Math.sqrt(distance)) : Math.min(180, 65 + distance));
            placement.start();
        }
    }
    function reveal() {
        if (motionAllowed) fadeIn.restart();
    }
    function showInitialPlacement() {
        if (!awaitingPlacement) return;
        awaitingPlacement = false;
        if (fadeOnLoad) reveal();
    }
    property var usableArea: Geometry.workArea(scaledScreenWidth, scaledScreenHeight)
    readonly property rect usableBounds: Qt.rect(usableArea.x, usableArea.y, usableArea.width, usableArea.height)
    property var widgetSettings: Config.options.background.widgets
    property var widgetColors: Appearance.colors
    property var configEntry: widgetSettings[configEntryName]
    readonly property string design: configEntry?.appearance?.design ?? "classic"
    readonly property bool illustrated: design === "catalog" || design === "outline"
    readonly property bool outlined: design === "outline"
    readonly property color illustrationAccent: DesktopWidgetStyle.accent(configEntry?.appearance?.accent, widgetColors)
    readonly property string backgroundChoice: configEntry?.appearance?.background ?? "dock"
    readonly property bool transparentCard: illustrationBackground.a === 0
    readonly property color illustrationBackground: DesktopWidgetStyle.background(backgroundChoice, widgetColors, illustrationAccent)
    readonly property color inkSurface: transparentCard ? (analysisResult ? dominantColor : widgetColors.colLayer0) : illustrationBackground
    readonly property color illustrationInk: DesktopWidgetStyle.ink(illustrationAccent, widgetColors.colOnSurface, inkSurface)
    readonly property color illustrationPaper: transparentCard ? ColorUtils.transparentize(illustrationInk, 0.82)
        : DesktopWidgetStyle.paper(illustrationAccent, illustrationBackground)
    readonly property real illustrationRadius: px(DesktopWidgetStyle.radius(configEntry?.appearance?.corners, design))
    readonly property size widgetSize: DesktopWidgets.sizeFor(configEntryName, configEntry, instance?.size)
    implicitWidth: widgetSize.width
    implicitHeight: widgetSize.height
    property string placementStrategy: configEntry.placementStrategy
    // A fixed priority avoids feedback loops. Later widgets avoid the actual
    // bounds of earlier ones, including widgets using a different strategy.
    readonly property list<string> autoPlacementOrder: ["clock", "weather", "systemMonitor", "media", "calendar", "countdown", "note", "pomodoro"]
    // A placed instance keeps its spot. Sample the other widgets when placing this one,
    // then disconnect the peer geometry bindings until it needs an initial position again.
    readonly property bool placedInstance: !!instanceUid && Number.isFinite(autoX)
    readonly property string placementObstacles: placedInstance ? "" : collectObstacles()
    function collectObstacles() {
        if (!root.placementCanvas || root.placementStrategy === "free") return "[]";
        const order = root.placementCanvas.instanceOrder ?? root.autoPlacementOrder;
        const priority = order.indexOf(root.instanceUid || root.configEntryName);
        const rectangles = [];
        const area = root.usableArea;
        if (area.x > 0) rectangles.push([0, 0, area.x, root.scaledScreenHeight]);
        if (area.y > 0) rectangles.push([0, 0, root.scaledScreenWidth, area.y]);
        const right = area.x + area.width, bottom = area.y + area.height;
        if (right < root.scaledScreenWidth) rectangles.push([right, 0, root.scaledScreenWidth - right, root.scaledScreenHeight]);
        if (bottom < root.scaledScreenHeight) rectangles.push([0, bottom, root.scaledScreenWidth, root.scaledScreenHeight - bottom]);
        for (const loader of root.placementCanvas.children) {
            const peer = loader.item;
            if (!loader.shown || !peer || peer === root || !peer.configEntryName) continue;
            if (peer.placementStrategy !== "free" && order.indexOf(peer.instanceUid || peer.configEntryName) >= priority) continue;
            rectangles.push([peer.targetX, peer.targetY, peer.placedWidth, peer.placedHeight]);
        }
        return JSON.stringify(rectangles);
    }
    property real autoX: NaN
    property real autoY: NaN
    property real targetX: Geometry.clamp(placementStrategy !== "free" && Number.isFinite(autoX) ? autoX : (instance?.x ?? configEntry.x), usableArea.x, usableArea.width, placedWidth)
    property real targetY: Geometry.clamp(placementStrategy !== "free" && Number.isFinite(autoY) ? autoY : (instance?.y ?? configEntry.y), usableArea.y, usableArea.height, placedHeight)
    x: draggingInstance ? dragX : targetX + releaseOffsetX
    y: draggingInstance ? dragY : targetY + releaseOffsetY
    visible: opacity > 0 && !representedByDragImage && !awaitingPlacement
    opacity: (GlobalStates.screenLocked && !visibleWhenLocked) ? 0 : presentationOpacity
    animateXPos: !instanceUid && motionAllowed
    animateYPos: !instanceUid && motionAllowed
    NumberAnimation {
        id: fadeIn
        target: root; property: "presentationOpacity"; from: 0; to: 1
        duration: Appearance.scaledDuration(145); easing.type: Easing.OutQuad
    }
    ParallelAnimation {
        id: placement
        property int durationMs: 0
        NumberAnimation { target: root; property: "releaseOffsetX"; to: 0; duration: placement.durationMs; easing.type: Easing.OutCubic }
        NumberAnimation { target: root; property: "releaseOffsetY"; to: 0; duration: placement.durationMs; easing.type: Easing.OutCubic }
    }
    onPlacementMotionAllowedChanged: if (!placementMotionAllowed) {
        fadeIn.stop(); placement.stop(); presentationOpacity = 1; releaseOffsetX = 0; releaseOffsetY = 0;
    }

    draggable: !instanceUid && !preview && placementStrategy === "free"
    onReleased: {
        if (instanceUid || !draggable) return;
        root.targetX = root.x;
        root.targetY = root.y;
        configEntry.x = root.targetX;
        configEntry.y = root.targetY;
        root.refreshPlacementIfNeeded();
    }

    property bool needsColText: transparentCard
    property color dominantColor: root.widgetColors.colPrimary
    property bool dominantColorIsDark: dominantColor.hslLightness < 0.5
    property real textLightness: dominantColorIsDark ? 0.8 : 0.12
    Behavior on textLightness {
        NumberAnimation {
            duration: WallpaperTransition.remainingDuration(Appearance.scaledDuration(350))
            easing.type: Easing.InOutQuad
        }
    }
    property color colText: {
        const onNormalBackground = (GlobalStates.screenLocked && Config.options.lock.blur.enable)
        const adaptiveColor = ColorUtils.colorWithLightness(root.illustrationAccent, root.textLightness)
        return onNormalBackground ? Appearance.colors.colOnLayer0 : adaptiveColor;
    }

    property bool wallpaperIsVideo: FileUtils.isVideoPath(Config.options.background.wallpaperPath)
    property string wallpaperPath: wallpaperIsVideo ? Config.options.background.thumbnailPath : Config.options.background.wallpaperPath
    
    readonly property string wallpaperScreenName: (QsWindow.window as QsWindow)?.screen?.name ?? ""
    property int analysisGeneration: 0
    property var analysisJob: null
    property var analysisResult: null

    onWallpaperPathChanged: {
        if (!wallpaperPath) showInitialPlacement();
        refreshPlacementIfNeeded();
    }
    onTargetXChanged: if (placementStrategy === "free" && needsColText) refreshPlacementIfNeeded()
    onTargetYChanged: if (placementStrategy === "free" && needsColText) refreshPlacementIfNeeded()
    onPlacementStrategyChanged: {
        if (constructed) {
            repositionOnAnalysis = placementStrategy !== "free";
            if (!repositionOnAnalysis) { autoX = NaN; autoY = NaN; showInitialPlacement(); }
        }
        refreshPlacementIfNeeded();
    }
    onPlacementObstaclesChanged: if (!placedInstance) refreshPlacementIfNeeded()
    onUsableBoundsChanged: refreshPlacementIfNeeded()
    onWidthChanged: refreshPlacementIfNeeded()
    onHeightChanged: refreshPlacementIfNeeded()
    onInstanceScaleChanged: refreshPlacementIfNeeded()
    onNeedsColTextChanged: refreshPlacementIfNeeded()
    onScaledScreenWidthChanged: refreshPlacementIfNeeded()
    onScaledScreenHeightChanged: refreshPlacementIfNeeded()
    Component.onCompleted: {
        constructed = true;
        refreshPlacementIfNeeded();
        awaitingPlacement = !!instanceUid && placementStrategy !== "free" && !!wallpaperPath;
        if (awaitingPlacement) restorePlacement();
        else if (instanceUid && fadeOnLoad) reveal();
    }
    Connections {
        target: Config
        function onReadyChanged() { root.refreshPlacementIfNeeded() }
    }
    Connections {
        target: WallpaperTransition
        function onPresented(screenName, path) {
            if (screenName === root.wallpaperScreenName) root.commitAnalysis();
        }
        function onScreensChanged() {
            if (root.awaitingPlacement && root.analysisResult) root.commitAnalysis();
        }
    }
    function refreshPlacementIfNeeded() {
        root.analysisGeneration++;
        analysisTimer.restart();
    }
    function placementKey() {
        return JSON.stringify([wallpaperPath, placementStrategy, scaledScreenWidth, scaledScreenHeight,
            placedWidth, placedHeight, usableArea.x, usableArea.y, usableArea.width, usableArea.height]);
    }
    function restorePlacement() {
        const last = placementCanvas?.placements?.[instanceUid];
        if (!last || repositionOnAnalysis || last.key !== placementKey()) return false;
        analysisResult = {generation: analysisGeneration, path: wallpaperPath, data: last.data};
        commitAnalysis();
        return true;
    }
    function commitAnalysis() {
        const result = root.analysisResult;
        if (!result || result.generation !== root.analysisGeneration || result.path !== root.wallpaperPath) return;
        const state = WallpaperTransition.screens[root.wallpaperScreenName];
        if (!root.preview && state && state.path !== result.path) {
            // A suppressed or failed picture may never be presented. Show the
            // saved coordinates while keeping the result for a later presentation.
            if (!state.pending || state.wanted !== result.path) root.showInitialPlacement();
            return;
        }
        root.dominantColor = result.data.dominant_color;
        if (root.placementStrategy === "free") return;
        const nextX = result.data.center_x * root.wallpaperScale - root.placedWidth / 2;
        const nextY = result.data.center_y * root.wallpaperScale - root.placedHeight / 2;
        if (nextX === root.autoX && nextY === root.autoY) {
            root.repositionOnAnalysis = false;
            root.showInitialPlacement();
            return;
        }
        const previousX = root.x, previousY = root.y;
        const animate = root.repositionOnAnalysis || Number.isFinite(root.autoX);
        root.autoX = nextX; root.autoY = nextY;
        // The first result lays out the scene before the user edits it. Subsequent choices
        // pick up the presented position, including an earlier move that is still in flight.
        if (animate && !root.draggingInstance) root.landFrom(previousX, previousY, true);
        root.repositionOnAnalysis = false;
        root.showInitialPlacement();
    }
    function acceptAnalysis(generation, path, output) {
        if (generation !== root.analysisGeneration || path !== root.wallpaperPath) return;
        try {
            const data = JSON.parse(output);
            if (!/^#[0-9a-f]{6}$/i.test(data.dominant_color ?? "")
                || (root.placementStrategy !== "free" && (!Number.isFinite(data.center_x) || !Number.isFinite(data.center_y)))) {
                root.showInitialPlacement();
                return;
            }
            if (root.instanceUid && root.placementStrategy !== "free" && root.placementCanvas?.placements)
                root.placementCanvas.placements[root.instanceUid] = {key: root.placementKey(), data};
            root.analysisResult = { generation: generation, path: path, data: data };
            root.commitAnalysis();
        } catch (error) {
            root.showInitialPlacement();
            console.warn("[Background] Invalid wallpaper analysis:", error);
        }
    }
    Timer {
        id: analysisTimer
        interval: 40
        onTriggered: {
            if (root.analysisJob) {
                root.analysisJob.running = false;
                root.analysisJob.destroy();
                root.analysisJob = null;
            }
            if (!Config.ready || root.wallpaperPath.length === 0) return;
            if (root.placementStrategy === "free" && !root.needsColText) return;
            // Lock and DPMS unload their delegates. Restore the last result
            // for the same wallpaper and geometry instead of moving a peer after waking.
            if (root.restorePlacement()) return;
            const command = [Quickshell.shellPath("scripts/images/least-busy-region-venv.sh"),
                "--screen-width", Math.round(root.scaledScreenWidth),
                "--screen-height", Math.round(root.scaledScreenHeight),
                "--width", Math.max(1, Math.round(root.placedWidth || 300)),
                "--height", Math.max(1, Math.round(root.placedHeight || 300)),
                "--horizontal-padding", 100, "--vertical-padding", 100, root.wallpaperPath,
                ...(root.placementStrategy === "mostBusy" ? ["--busiest"] : []),
                "--avoid-rects", root.collectObstacles(),
                ...(root.placementStrategy === "free" ? ["--sample-x", Math.round(root.targetX), "--sample-y", Math.round(root.targetY)] : [])];
            root.analysisJob = analysisComponent.createObject(root, {
                "generation": root.analysisGeneration, "path": root.wallpaperPath, "command": command
            });
        }
    }
    Component {
        id: analysisComponent
        Process {
            id: job
            required property int generation
            required property string path
            running: true
            stdout: StdioCollector {
                onStreamFinished: root.acceptAnalysis(job.generation, job.path, text)
            }
            onExited: code => {
                if (code !== 0 && job.generation === root.analysisGeneration) root.showInitialPlacement();
                if (root.analysisJob === job) root.analysisJob = null;
                job.destroy();
            }
        }
    }
}
