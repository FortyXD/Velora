//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_FFMPEG_DECODING_HW_DEVICE_TYPES=vaapi
//@ pragma Env QT_FFMPEG_ENCODING_HW_DEVICE_TYPES=vaapi
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

// Remove two slashes below and adjust the value to change the UI scale
////@ pragma Env QT_SCALE_FACTOR=1

import "modules/common"
import "modules/common/panels"
import "modules/ii/windowSwitcher"
import "services"
import "panelFamilies"

import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

ShellRoot {
    id: root

    // These surfaces stay available when the user switches panel families.
    ReloadPopup {}
    ThemeTransitionOverlay {}
    WindowSnapPreview {}
    PanelLoader { component: WindowSwitcher {} }
    ConnectivityPromptWindow {}
    LazyLoader {
        active: DebugMonitor.collecting
        component: DebugOverlay {}
    }

    // This is the process that answers password and pairing requests, and keeps the daemon's settings up to date
    Binding {
        target: ConnectivityBackend
        property: "agents"
        value: Config.options.connectivity?.agents ?? true
    }
    readonly property var connectivitySettings: ConnectivitySettings
    Binding { target: WindowPreviews; property: "preload"; value: Config.ready && Config.options.resources.keepWindowPreviews }
    Binding { target: Lens; property: "mainShell"; value: true }
    Binding { target: Assistant; property: "mainShell"; value: true }
    IpcHandler {
        target: "desktopWidgets"
        function barGuides(): string { return JSON.stringify(BarGuides.snapshot()); }
        function change(payload: string): bool {
            try { return DesktopWidgets.apply(JSON.parse(payload)); }
            catch (error) { console.warn("[Widgets]", error); return false; }
        }
    }
    GlobalShortcut { name: "assistantStop"; description: "Stop the desktop assistant"; onPressed: Assistant.cancel() }
    // `qs -c ii ipc call themeTransition test`: the wave alone, over an unchanged screen
    IpcHandler {
        target: "themeTransition"
        function test(): void {
            ThemeTransition.run(() => {});
        }
    }
    // Free or tiled windows; from the settings app, so the change happens under the shell's wave
    IpcHandler {
        target: "windowMode"
        function set(mode: string): void {
            HyprlandSettings.setWindowMode(mode);
        }
        function get(): string {
            return HyprlandSettings.windowMode;
        }
    }
    Connections {
        target: FreeWindows
        function onCanvasActiveChanged() {
            if (FreeWindows.canvasActive)
                Quickshell.execDetached(["notify-send", "--transient", "--expire-time=9000", "-a", "Velora",
                    Translation.tr("Infinite canvas"), FreeWindows.canvasNavigationHint]);
        }
    }

    Component.onCompleted: {
        DebugMonitor.mainShell = true
        MaterialThemeLoader.syncTerminals = true
        MaterialThemeLoader.reapplyTheme()
        Hyprsunset.load()
        FirstRunExperience.load()
        ConflictKiller.load()
        Cliphist.refresh()
        Wallpapers.load()
        Updates.load()
        Presets.load()
        OnlineWallpapers.load()
        WallpaperOfTheDay.load()
        PowerSaving.load()
        Idle.load()
        HyprlandMonitors.watch()
        PowerAnalytics.load()
        LiveWallpaper.load()
        Audio.load()
        HotCorners.load()
        TimerService.load()
        Weather.load()
        TouchpadGestures.overview // Listens for gestures from hyprland/gestures.lua
    }


    // Prewarm only after the desktop has settled. Repeated shell starts reuse the
    // resident settings host; no page is constructed until it is opened.
    Timer {
        interval: 5000
        running: Config.ready && Config.options.settings.prewarm
        onTriggered: Quickshell.execDetached([Quickshell.shellPath("scripts/settings-app"), "--prewarm"])
    }

    // Panel families
    property list<string> families: ["velora", "waffle"]
    property string activePanelFamily
    Binding {
        target: root
        property: "activePanelFamily"
        value: Config.options.panelFamily
        when: !GlobalStates.screenLocked
        restoreMode: Binding.RestoreNone
    }
    Binding {
        target: Quickshell
        property: "watchFiles"
        value: false
        when: GlobalStates.screenLocked
    }
    function cyclePanelFamily() {
        const currentIndex = families.indexOf(Config.options.panelFamily)
        const nextIndex = (currentIndex + 1) % families.length
        Config.options.panelFamily = families[nextIndex]
    }

    // Wait for the saved family before constructing any family-specific layer windows. Both
    // families share the services initialized above.
    component PanelFamilyLoader: LazyLoader {
        required property string identifier
        property bool extraCondition: true
        active: Config.ready && root.activePanelFamily === identifier && extraCondition
    }
    
    PanelFamilyLoader {
        identifier: "velora"
        component: VeloraFamily {}
    }

    PanelFamilyLoader {
        identifier: "waffle"
        component: WaffleFamily {}
    }


    // Shortcuts
    IpcHandler {
        target: "panelFamily"

        function cycle(): void {
            root.cyclePanelFamily()
        }
    }

    GlobalShortcut {
        name: "panelFamilyCycle"
        description: "Cycles panel family"

        onPressed: root.cyclePanelFamily()
    }
}

