import "../../services/ai/PromptDefaults.js" as PromptDefaults
pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common.functions
import qs.services

// Typed view of the user's config.json, shared on disk by Settings and the panel. Wait for ready
// before acting on saved options.
Singleton {
    id: root
    readonly property bool isSettingsApp: Quickshell.appId === "org.velora.Settings"
    property string filePath: Directories.shellConfigPath
    property alias options: configOptionsJsonAdapter
    property bool ready: false
    property int readWriteDelay: 50 // milliseconds
    // FileView feeds the saved bytes back into its JsonAdapter. Finish a debounced
    // write in the same event turn so its snapshot cannot overwrite the next edit.
    property bool blockWrites: true
    signal diskSynced()

    function savedAppearance() {
        return JSON.parse(configFileView.text()).appearance ?? {};
    }

    // A fresh or example config can have an empty path. The bundled picture is available before
    // setup starts or a palette is generated. Migrate retired bundled assets while preserving
    // personal pictures, including personal files with the same filename.
    function ensureWallpaperDefault() {
        const path = root.options.background.wallpaperPath;
        const retiredBundledImage = /\/quickshell\/ii\/(?:defaults\/presets\/\.\.\/\.\.\/)?assets\/images\/default_wallpaper\.png$/.test(path ?? "");
        if (!path || retiredBundledImage)
            root.options.background.wallpaperPath = Directories.defaultWallpaper;
    }

    // A write that fails (the settings folder became a dangling link after the checkout was moved) would go
    // unnoticed: the settings app shows the new value, but neither the file nor the shell ever get it
    property real saveFailureNoticeTime: 0
    function reportSaveFailure() {
        if (Date.now() - root.saveFailureNoticeTime < 60000) return;
        root.saveFailureNoticeTime = Date.now();
        Quickshell.execDetached(["notify-send", "-a", "Shell", "-u", "critical", "-i", "dialog-error",
            Translation.tr("Settings weren't saved"),
            Translation.tr("Couldn't write %1. If the Velora folder was moved or renamed, run velora relink from its new place.").arg(root.filePath)]);
    }

    function setNestedValue(nestedKey, value) {
        let keys = nestedKey.split(".");
        let obj = root.options;
        let parents = [obj];

        // Traverse and collect parent objects
        for (let i = 0; i < keys.length - 1; ++i) {
            if (!obj[keys[i]] || typeof obj[keys[i]] !== "object") {
                obj[keys[i]] = {};
            }
            obj = obj[keys[i]];
            parents.push(obj);
        }

        // Convert value to correct type using JSON.parse when safe
        let convertedValue = value;
        if (typeof value === "string") {
            let trimmed = value.trim();
            if (trimmed === "true" || trimmed === "false" || !isNaN(Number(trimmed))) {
                try {
                    convertedValue = JSON.parse(trimmed);
                } catch (e) {
                    convertedValue = value;
                }
            }
        }

        obj[keys[keys.length - 1]] = convertedValue;
    }

    function getNestedValue(nestedKey, fallback) {
        let obj = root.options;
        for (const key of nestedKey.split(".")) {
            if (obj === null || obj === undefined || typeof obj !== "object") return fallback;
            obj = obj[key];
        }
        return obj === undefined ? fallback : obj;
    }

    // Writes a partial options tree as is (no string conversion, unlike setNestedValue).
    // Nested JsonObjects are merged key by key; `var` properties and lists are replaced whole.
    function applyPatch(patch, target = root.options) {
        for (const key of Object.keys(patch)) {
            if (!(key in target)) {
                console.warn(`[Config] Unknown option ignored: ${key}`);
                continue;
            }
            const value = patch[key];
            const current = target[key];
            const isJsonObject = current !== null && typeof current === "object" && "objectName" in current;
            if (isJsonObject && value !== null && typeof value === "object" && !Array.isArray(value))
                applyPatch(value, current);
            else
                target[key] = value;
        }
    }

    Timer {
        id: fileReloadTimer
        interval: root.readWriteDelay
        repeat: false
        onTriggered: {
            configFileView.reload()
        }
    }

    Timer {
        id: fileWriteTimer
        interval: root.readWriteDelay
        repeat: false
        onTriggered: {
            configFileView.writeAdapter()
        }
    }

    FileView {
        id: configFileView
        path: root.filePath
        watchChanges: true
        blockWrites: root.blockWrites
        onFileChanged: fileReloadTimer.restart()
        onAdapterUpdated: fileWriteTimer.restart()
        onLoaded: {
            if (root.options.panelFamily === "ii") root.options.panelFamily = "velora";
            root.ensureWallpaperDefault();
            root.ready = true;
            root.diskSynced();
        }
        onSaved: root.diskSynced()
        onSaveFailed: error => root.reportSaveFailure()
        onLoadFailed: error => {
            if (error == FileViewError.FileNotFound) {
                root.ensureWallpaperDefault();
                writeAdapter();
                root.ready = true;
            }
        }

        JsonAdapter {
            id: configOptionsJsonAdapter

            property string panelFamily: "velora"

            property JsonObject settings: JsonObject { property bool prewarm: false }

            property JsonObject policies: JsonObject {
                property int ai: 2 // 0: No | 1: Explicit cloud access | 2: Local (default)
                property int weeb: 1 // 0: No | 1: Open | 2: Closet
            }

            property JsonObject assistant: JsonObject {
                property bool enabled: false
                property bool allowFileAccess: true
                property bool autoLocalSearch: true
                property bool preloadOnLogin: true
                property bool allowCommands: true
                property string provider: "ollama"
                property string endpoint: "http://127.0.0.1:11434"
                property string model: "" // Filled from installed Ollama models after discovery
                property string strongModel: ""
                property string keyId: "veloraAssistant"
                property bool gpu: false
                property bool vision: false
                property var downloadAttempts: ({})
                property list<string> trustedReadFolders: []
                property int contextTokens: 0 // Automatic, based on available system RAM
                property double rollbackBudgetBytes: 2147483648
            }

            property JsonObject ai: JsonObject {
                property double credentialsRevision: 0
                property string systemPrompt: PromptDefaults.text
                property string tool: "functions" // search, functions, or none
                property string localTool: "none" // Tool for local (Ollama) models: functions or none
                property int modelIdleSeconds: -1 // -1 follows the power source, 0 unloads after each response
                property bool localGpu: true // GPU offload for ordinary chat on external power
                property list<var> extraModels: [
                    {
                        "api_format": "openai", // Most of the time you want "openai". Use "gemini" for Google's models
                        "description": "This is a custom model. Edit the config to add more! | Anyway, this is DeepSeek R1 Distill LLaMA 70B",
                        "endpoint": "https://openrouter.ai/api/v1/chat/completions",
                        "homepage": "https://openrouter.ai/deepseek/deepseek-r1-distill-llama-70b:free", // Not mandatory
                        "icon": "spark-symbolic", // Not mandatory
                        "key_get_link": "https://openrouter.ai/settings/keys", // Not mandatory
                        "key_id": "openrouter",
                        "model": "deepseek/deepseek-r1-distill-llama-70b:free",
                        "name": "Custom: DS R1 Dstl. LLaMA 70B",
                        "requires_key": true
                    }
                ]
            }

            property JsonObject appearance: JsonObject {
                property real animationSpeed: 1 // Shell motion: 1 normal, 2 twice as fast, 0 none
                property bool extraBackgroundTint: true
                property int fakeScreenRounding: 2 // 0: None | 1: Always | 2: When not fullscreen
                property JsonObject fonts: JsonObject {
                    property string main: "Google Sans Flex"
                    property string numbers: "Google Sans Flex"
                    property string title: "Google Sans Flex"
                    property string iconNerd: "JetBrains Mono NF"
                    property string monospace: "JetBrains Mono NF"
                    property string reading: "Readex Pro"
                    property string expressive: "Space Grotesk"
                }
                property JsonObject transparency: JsonObject {
                    property bool enable: false
                    property bool automatic: true
                    property real backgroundTransparency: 0.11
                    property real contentTransparency: 0.57
                }
                property JsonObject wallpaperTheming: JsonObject {
                    property bool enableAppsAndShell: true
                    property bool enableQtApps: true
                    property bool enableTerminal: true
                    property JsonObject terminalGenerationProps: JsonObject {
                        property real harmony: 0.6
                        property real harmonizeThreshold: 100
                        property real termFgBoost: 0.35
                        property bool forceDarkMode: false
                    }
                }
                property JsonObject palette: JsonObject {
                    property string type: "auto" // Allowed: auto, scheme-content, scheme-expressive, scheme-fidelity, scheme-fruit-salad, scheme-monochrome, scheme-neutral, scheme-rainbow, scheme-tonal-spot
                    property string accentColor: ""
                    property var roleOverrides: ({})
                }
            }

            property JsonObject audio: JsonObject {
                property bool monitorInSettings: true
                // Values in %
                property JsonObject protection: JsonObject {
                    // Prevent sudden bangs
                    property bool enable: false
                    property real maxAllowedIncrease: 10
                    property real maxAllowed: 99
                }
                // A "Clean microphone" made from the chosen one: noise suppression, no rumble, steady level (Audio.qml)
                property JsonObject noiseReduction: JsonObject {
                    property bool enable: false
                    property string mic: "" // node.name of the microphone it cleans; another one is used while it's unplugged
                }
            }

            property JsonObject apps: JsonObject {
                property string bluetooth: "kcmshell6 kcm_bluetooth"
                property string changePassword: "kitty -1 --hold=yes fish -i -c 'passwd'"
                property string network: "kcmshell6 kcm_networkmanagement"
                property string manageUser: "kcmshell6 kcm_users"
                property string networkEthernet: "kcmshell6 kcm_networkmanagement"
                property string taskManager: "plasma-systemmonitor --page-name Processes"
                property string terminal: "kitty -1" // This is only for shell actions
                property string update: "kitty -1 --hold=yes fish -i -c 'pkexec pacman -Syu'"
                property string volumeMixer: `~/.config/hypr/hyprland/scripts/launch_first_available.sh "pavucontrol-qt" "pavucontrol"`
            }

            property JsonObject background: JsonObject {
                property JsonObject liveWallpaper: JsonObject { // Video wallpapers, played by mpvpaper
                    property string decoder: "gpu" // "gpu" (hardware decoding) or "cpu"
                    property string pauseWhen: "anyWindow" // "anyWindow", "fullscreen" (or maximized) or "never"; also for shaderWallpaper
                }
                property JsonObject shaderWallpaper: JsonObject { // Animated wallpapers drawn by the shell (services/ShaderWallpaper.qml)
                    property string name: "" // "aurora", "liquid", "grid", "dunes"; empty: a picture or a video
                    property real speed: 1
                    property int fps: 30
                    property list<string> colors: [] // Three accents and the background; empty: the theme's
                }
                property JsonObject daily: JsonObject { // A new wallpaper every day
                    property bool enable: false
                    property string source: "bing" // bing | nasa | wikimedia
                    property int keepDays: 14 // Older pictures in ~/Pictures/Wallpapers/Daily are deleted
                }
                property JsonObject online: JsonObject { // Wallpapers from the web (wallpaper selector → Online)
                    property string provider: "wallhaven"
                    property bool fitScreen: true // Only wallpapers that fit the screen's size and shape, where the source can filter
                    property string subreddits: "wallpaper+wallpapers+EarthPorn"
                    property string downloadDir: "" // Empty: ~/Pictures/Wallpapers/Online
                    property list<string> disabledProviders: []
                }
                property JsonObject widgets: JsonObject {
                    // Keep the shared desktop and the independently arranged monitors separately.
                    property bool sharedLayout: true
                    property var sharedInstances: null
                    property var instances: null
                    property JsonObject clock: JsonObject {
                        property bool enable: true
                        property bool showOnlyWhenLocked: false
                        property string placementStrategy: "leastBusy" // "free", "leastBusy", "mostBusy"
                        property real x: 100
                        property real y: 100
                        property string style: "cookie"        // Options: "cookie", "digital"
                        property string styleLocked: "cookie"  // Options: "cookie", "digital"
                        property JsonObject cookie: JsonObject {
                            property bool aiStyling: false
                            property int sides: 14
                            property string dialNumberStyle: "full"   // Options: "dots" , "numbers", "full" , "none"
                            property string hourHandStyle: "fill"     // Options: "classic", "fill", "hollow", "hide"
                            property string minuteHandStyle: "medium" // Options "classic", "thin", "medium", "bold", "hide"
                            property string secondHandStyle: "dot"    // Options: "dot", "line", "classic", "hide"
                            property string dateStyle: "bubble"       // Options: "border", "rect", "bubble" , "hide"
                            property bool timeIndicators: true
                            property bool hourMarks: false
                            property bool dateInClock: true
                            property bool constantlyRotate: false
                            property bool useSineCookie: false
                        }
                        property JsonObject digital: JsonObject {
                            property bool adaptiveAlignment: true
                            property bool showDate: true
                            property bool animateChange: true
                            property bool vertical: false
                            property JsonObject font: JsonObject {
                                property string family: "Google Sans Flex"
                                property real weight: 350
                                property real width: 100
                                property real size: 90
                                property real roundness: 0
                            }
                        }
                        property JsonObject quote: JsonObject {
                            property bool enable: false
                            property string text: ""
                        }
                    }
                    property JsonObject weather: JsonObject {
                        property bool enable: false
                        property string style: "pill" // "pill": temperature on a shape, "card": with the next hours
                        property string placementStrategy: "free" // "free", "leastBusy", "mostBusy"
                        property real x: 400
                        property real y: 100
                    }
                    property string cardStyle: "tonal" // Card background of the widgets below: "tonal", "surface", "transparent"
                    property JsonObject systemMonitor: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 80
                        property real y: 520
                        property bool showCpu: true
                        property bool showMemory: true
                        property bool showSwap: false
                        property bool showTemperature: true
                        property bool showDisk: true
                        property bool showNetwork: true
                        property bool showGraphs: true
                    }
                    property JsonObject media: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 80
                        property real y: 340
                        property bool hideWhenIdle: true
                    }
                    property JsonObject calendar: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 640
                        property real y: 120
                        property bool highlightWeekends: true
                    }
                    property JsonObject countdown: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 640
                        property real y: 480
                        property string title: ""
                        property string date: "" // yyyy-MM-dd
                        property int hour: 0
                        property int minute: 0
                        property bool showHours: true
                    }
                    property JsonObject note: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 960
                        property real y: 120
                        property string title: ""
                        property string text: ""
                    }
                    property JsonObject pomodoro: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 960
                        property real y: 480
                    }
                }
                property string wallpaperPath: Directories.defaultWallpaper
                property string thumbnailPath: ""
                property bool syncGreeterPalette: false
                property bool syncGreeterWallpaper: true
                property bool animateGreeterWallpaper: false
                property bool hideWhenFullscreen: true
                property JsonObject parallax: JsonObject {
                    property bool vertical: false
                    property bool autoVertical: false
                    property bool enableWorkspace: false
                    property real workspaceZoom: 1.07 // Relative to wallpaper size
                    property bool enableSidebar: false
                    property real widgetsFactor: 1.2
                }
            }

            property JsonObject bar: JsonObject {
                property JsonObject autoHide: JsonObject {
                    property bool enable: false
                    property int hoverRegionWidth: 2
                    property bool pushWindows: false
                    property JsonObject showWhenPressingSuper: JsonObject {
                        property bool enable: true
                        property int delay: 140
                    }
                }
                property bool bottom: false // Instead of top
                property int cornerStyle: 0 // 0: Hug | 1: Float | 2: Plain rectangle
                property bool floatStyleShadow: true // Show shadow behind bar when cornerStyle == 1 (Float)
                property var layout: null // Widget layout of the horizontal bar (format: BarLayoutDefaults); null = built-in
                property var verticalLayout: null // Same for the vertical bar
                property JsonObject style: JsonObject {
                    property int thickness: -1 // Height of the bar (width when vertical) in pixels; -1 = default
                    property real backgroundOpacity: -1 // 0-1, for the bar only; -1 = follow the theme's transparency
                    property bool islands: false // No bar background: each group of widgets floats as its own card
                    property string pillStyle: "filled" // Groups of widgets: filled | outlined | none
                    property int edgePadding: -1 // From the screen edge to the first widget; -1 = default
                    property int floatMargin: -1 // Distance from the screen edges for Float and islands; -1 = window gaps
                    property int radius: -1 // Corners of the Float bar and of islands; -1 = window rounding
                    property bool textShadow: false // Shadow under text and icons, for see-through bars
                    property bool glass: false // Blur what's behind a see-through bar
                }
                property bool borderless: false // true for no grouping of items
                property string topLeftIcon: "spark" // Options: "distro" or any icon name in ~/.config/quickshell/ii/assets/icons
                property bool showBackground: true
                property bool verbose: true
                property bool vertical: false
                property JsonObject resources: JsonObject {
                    property bool alwaysShowSwap: true
                    property bool alwaysShowCpu: true
                    property int memoryWarningThreshold: 95
                    property int swapWarningThreshold: 85
                    property int cpuWarningThreshold: 90
                }
                property list<string> screenList: [] // List of names, like "eDP-1", find out with 'hyprctl monitors' command
                property JsonObject utilButtons: JsonObject {
                    property bool showScreenSnip: true
                    property bool showColorPicker: false
                    property bool showMicToggle: false
                    property bool showKeyboardToggle: true
                    property bool showDarkModeToggle: true
                    property bool showSupergfxctlToggle: true
                    property bool showPerformanceProfileToggle: false
                    property bool showScreenRecord: false
                    property bool showIdleInhibitor: false
                    property bool showNightLight: false
                    property bool showDoNotDisturb: false
                    property bool showPowerSavingToggle: false
                }
                property JsonObject workspaces: JsonObject {
                    property bool monochromeIcons: true
                    property int shown: 10
                    property bool showAppIcons: true
                    property bool alwaysShowNumbers: false
                    property bool showPreviews: true
                    property bool hidePreviewOnLeave: false // Close when leaving the whole panel, without a grace period
                    property bool hidePreviewOnFlick: true // Close the workspace preview at once when the pointer is flicked away from the bar
                    property int flickSpeed: 370 // Pixels per second away from the bar that counts as a flick
                    property int showNumberDelay: 300 // milliseconds
                    property list<string> numberMap: ["1", "2"] // Characters to show instead of numbers on workspace indicator
                    property bool useNerdFont: false
                }
                property JsonObject weather: JsonObject {
                    property bool enable: false
                    property bool enableGPS: true // Automatic place: GPS, then the last GPS place, the city, the IP address
                    property string city: "" // The place when 'enableGPS' is false
                    property bool useUSCS: false // Instead of metric (SI) units
                    property int fetchInterval: 10 // minutes
                }
                property JsonObject indicators: JsonObject {
                    property JsonObject notifications: JsonObject {
                        property bool showUnreadCount: false
                    }
                    property bool privacy: true // Microphone, camera and screen sharing in use
                    property bool bluetoothBattery: true
                }
                property JsonObject island: JsonObject { // The media slot temporarily shows ongoing activities
                    property bool showRecording: true
                    property bool showPomodoro: true
                    property bool showStopwatch: true
                    property bool showTimer: true
                    property bool trackToast: true // Briefly show cover and title when the track changes
                }
                property bool microAnimations: true // Rolling numbers, popup transitions, press feedback, marquee
                property JsonObject tooltips: JsonObject {
                    property bool clickToShow: false
                }
            }

            property JsonObject hotCorners: JsonObject {
                property int version: 0 // 1 once the old sidebar.cornerOpen settings were taken over, 2 once size became a radius
                property JsonObject topLeft: JsonObject {
                    property string action: "sidebarLeft" // See HotCorners.actions
                    property string command: "" // For "command"
                }
                property JsonObject topRight: JsonObject {
                    property string action: "sidebarRight"
                    property string command: ""
                }
                property JsonObject bottomLeft: JsonObject {
                    property string action: "none"
                    property string command: ""
                }
                property JsonObject bottomRight: JsonObject {
                    property string action: "none"
                    property string command: ""
                }
                property string trigger: "hover" // "hover" (touch the very corner) or "click"
                property bool hint: true // A small glow shows where the active corners are
                property bool inFullscreen: false // Also work over fullscreen apps and games
                property bool scroll: true // Scrolling on a left corner changes brightness, on a right one volume
                property int size: 12 // Radius of the trigger area around the corner, px
            }

            property JsonObject powerSaving: JsonObject {
                property string mode: "off" // "off", "battery" (on by itself while unplugged) or "on"
                property string override: "" // "on"/"off" from the quick toggle; cleared when the charger is plugged or unplugged
                // What energy saving turns off
                property bool animations: true // Shell and window animations
                property bool blur: true // Blur and shadows
                property bool liveWallpaper: true // Pauses a video wallpaper on its current frame
                property bool visualizer: true // The music visualizer
                property bool livePreviews: true // Live window pictures in the dock and workspace previews
                property bool polling: true // Checks system stats three times less often, no seconds on clocks
                property bool cpuProfile: true // Power saver CPU profile (power-profiles-daemon)
                property bool brightness: true // Screen brightness down to brightnessLimit
                property int brightnessLimit: 50 // Percent
                property bool keyboardLight: true // Keyboard backlight off
                property bool bluetooth: true // Bluetooth off when nothing is connected
            }

            property JsonObject battery: JsonObject {
                property bool advancedAnalytics: false
                property int low: 20
                property int critical: 5
                property int full: 101
                property bool automaticSuspend: true
                property int suspend: 3
            }

            property JsonObject calendar: JsonObject {
                property string locale: "en-GB"
            }

            property JsonObject cheatsheet: JsonObject {
                // Use a nerdfont to see the icons
                // 0: 󰖳  | 1: 󰌽 | 2: ⌘ | 3:  | 4: 󰨡
                // 5:  | 7: 󰣇 | 8:  | 9: 
                // 10:  | 11:  | 12:  | 13:  | 14: 󱄛
                property string superKey: ""
                property bool useModifierSymbols: false
                property bool splitButtons: false
                property bool useMouseSymbol: false
                property bool useFnSymbol: false
                property JsonObject fontSize: JsonObject {
                    property int key: Appearance.font.pixelSize.smaller
                    property int comment: Appearance.font.pixelSize.smaller
                }
            }

            property JsonObject conflictKiller: JsonObject {
                property bool autoKillNotificationDaemons: false
                property bool autoKillTrays: false
            }

            property JsonObject crosshair: JsonObject {
                // Valorant crosshair format. Use https://www.vcrdb.net/builder
                property string code: "0;P;d;1;0l;10;0o;2;1b;0"
            }

            property JsonObject dock: JsonObject {
                property bool enable: false
                property bool monochromeIcons: true
                property real height: 60
                property real hoverRegionHeight: 2
                property bool pinnedOnStartup: false
                property bool hoverToReveal: true // When false, only reveals on empty workspace
                property bool magnification: true // Icons grow under the cursor
                property real magnificationScale: 1.6 // Size of the icon right under the cursor
                property list<string> pinnedApps: [ // IDs of pinned entries
                    "org.kde.dolphin", "kitty",]
                property var pinnedAppCommands: ({}) // appId -> command line, for pinned apps without a desktop entry
                property list<string> ignoredAppRegexes: []
            }

            property JsonObject interactions: JsonObject {
                property JsonObject scrolling: JsonObject {
                    property bool fasterTouchpadScroll: false // Enable faster scrolling with touchpad
                    property int mouseScrollDeltaThreshold: 120 // delta >= this then it gets detected as mouse scroll rather than touchpad
                    property int mouseScrollFactor: 120
                    property int touchpadScrollFactor: 450
                    property real touchpadSpeed: 10 // Touchpad steps × this in shell windows; about the speed of browsers
                }
                property JsonObject deadPixelWorkaround: JsonObject { // Hyprland leaves out 1 pixel on the right for interactions
                    property bool enable: false
                }
            }

            property JsonObject language: JsonObject {
                property string ui: "auto" // UI language. "auto" for system locale, or specific language code like "zh_CN", "en_US"
                property JsonObject translator: JsonObject {
                    property string mode: "auto" // "offline" (English <-> Russian on this machine), "online" (trans), or "auto": offline once installed
                    property string llmModel: "" // Empty uses the preferred installed Ollama model.
                    property string engine: "auto" // Online only. Run `trans -list-engines` for available engines. auto should use google
                    property string targetLanguage: "auto" // Online only. Run `trans -list-all` for available languages
                    property string sourceLanguage: "auto"
                }
            }

            property JsonObject launcher: JsonObject {
                property list<string> pinnedApps: [ "org.kde.dolphin", "kitty", "cmake-gui"]
            }

            property JsonObject light: JsonObject {
                property JsonObject night: JsonObject {
                    property bool automatic: true
                    property string from: "19:00" // Format: "HH:mm", 24-hour time
                    property string to: "06:30"   // Format: "HH:mm", 24-hour time
                    property int colorTemperature: 5000
                }
                property JsonObject antiFlashbang: JsonObject {
                    property bool enable: false
                }
            }

            property JsonObject lock: JsonObject {
                property bool useHyprlock: false
                property string backgroundPath: "" // Empty follows the desktop.
                property string greeterSource: "desktop" // desktop, lock or file
                property string greeterPath: ""
                property bool launchOnStartup: false
                property JsonObject blur: JsonObject {
                    property bool enable: true
                    property real radius: 100
                    property real extraZoom: 1.1
                }
                property bool centerClock: true
                property bool showLockedText: true
                property JsonObject security: JsonObject {
                    property bool unlockKeyring: true
                    property bool requirePasswordToPower: false
                }
                property bool materialShapeChars: true
                property real dim: 0.3 // How much the wallpaper darkens, 0..0.8
                property string passwordPosition: "bottom" // "bottom" or "center"
                property string message: "" // Shown above the password field, e.g. who to call if found
                property int clearPasswordAfter: 10 // Seconds without typing before a half-typed password is cleared
                property bool showUser: true
                property bool showKeyboardLayout: true
                property bool showBattery: true
                property bool showPowerButtons: true // Sleep, power off, restart
                property bool showMedia: false // Before lock.layout: the media widget from the desktop
                property bool showWeather: false // Before lock.layout: the weather widget from the desktop
                property var layout: null // Where each part is (format: services/LockLayout.qml); null = built-in
                property string animations: "full" // "full": parts fly in one by one and out on unlock, "calm": fades, "none"
                property bool animatedWallpaper: true // A video or animated wallpaper keeps moving behind the lock
            }

            property JsonObject media: JsonObject {
                // Attempt to remove dupes (the aggregator playerctl one and browsers' native ones when there's plasma browser integration)
                property bool filterDuplicatePlayers: true
            }

            property JsonObject connectivity: JsonObject {
                property bool agents: true // Answer password, PIN and file requests from NetworkManager and BlueZ
                property string bluetoothOnLogin: "remember" // "remember", "on" or "off"
                property string bluetoothReceivePolicy: "ask" // "ask", "trusted" or "always"
                property string bluetoothReceiveFolder: "" // Empty for ~/Downloads
            }

            property JsonObject networking: JsonObject {
                property string userAgent: "Mozilla/5.0 (X11; Linux x86_64; rv:128.0) Gecko/20100101 Firefox/128.0"
            }

            property JsonObject notifications: JsonObject {
                property int timeout: 7000
                property string popupPosition: "auto"
                property JsonObject quietHours: JsonObject {
                    property bool enabled: false
                    property string from: "22:00"
                    property string to: "07:00"
                }
                // Per app, keyed by desktop entry (or app name when there is none):
                // { "mode": "banners" | "silent" (only in the list) | "off", "bypassDnd": bool }
                property var apps: ({})
            }

            property JsonObject osd: JsonObject {
                property int timeout: 1000
            }

            property JsonObject osk: JsonObject {
                property string layout: "qwerty_full"
                property bool pinnedOnStartup: false
            }

            property JsonObject overlay: JsonObject {
                property bool openingZoomAnimation: true
                property bool darkenScreen: true
                property real clickthroughOpacity: 0.8
                property JsonObject floatingImage: JsonObject {
                    property string imageSource: "https://media.tenor.com/H5U5bJzj3oAAAAAi/kukuru.gif"
                    property real scale: 0.5
                }
            }

            property JsonObject overview: JsonObject {
                property bool enable: true
                property real scale: 0.18 // Relative to screen size
                property real rows: 2
                property real columns: 5
                property bool orderRightLeft: false
                property bool orderBottomUp: false
                property bool centerIcons: true
            }

            property JsonObject regionSelector: JsonObject {
                property JsonObject targetRegions: JsonObject {
                    property bool windows: true
                    property bool layers: false
                    property bool content: true
                    property bool showLabel: false
                    property real opacity: 0.3
                    property real contentRegionOpacity: 0.8
                    property int selectionPadding: 5
                }
                property JsonObject rect: JsonObject {
                    property bool showAimLines: true
                }
                property JsonObject circle: JsonObject {
                    property int strokeWidth: 6
                    property int padding: 10
                }
                property JsonObject annotation: JsonObject {
                    property bool useSatty: false
                }
            }

            property JsonObject resources: JsonObject {
                property int updateInterval: 3000
                property bool debugShowKeys: false
                property int historyLength: 60
                property bool keepWindowPreviews: true
            }

            property JsonObject tray: JsonObject {
                property bool monochromeIcons: true
                property bool showItemId: false
                property bool invertPinnedItems: true // Makes the below a whitelist for the tray and blacklist for the pinned area
                property list<var> pinnedItems: [ "Fcitx" ]
                property bool filterPassive: true
            }

            property JsonObject musicRecognition: JsonObject {
                property int timeout: 16
                property int interval: 4
            }

            property JsonObject search: JsonObject {
                property JsonObject ai: JsonObject {
                    property bool enabled: false
                }
                property JsonObject lens: JsonObject {
                    property bool enabled: false
                }
                property int nonAppResultDelay: 30 // This prevents lagging when typing
                property string engineBaseUrl: "https://www.google.com/search?q="
                property list<string> excludedSites: ["quora.com", "facebook.com"]
                property bool sloppy: false // Uses levenshtein distance based scoring instead of fuzzy sort. Very weird.
                property JsonObject prefix: JsonObject {
                    property bool showDefaultActionsWithoutPrefix: true
                    property string action: "/"
                    property string app: ">"
                    property string clipboard: ";"
                    property string emojis: ":"
                    property string math: "="
                    property string shellCommand: "$"
                    property string webSearch: "?"
                }
                property JsonObject imageSearch: JsonObject {
                    property string imageSearchEngineBaseUrl: "https://lens.google.com/uploadbyurl?url="
                    property string proxyUrl: ""
                    property bool useCircleSelection: false
                }
            }

            property JsonObject sidebar: JsonObject {
                property bool keepRightSidebarLoaded: true
                property int width: 460 // Of the right sidebar, and of the left one unless it's widened
                property JsonObject right: JsonObject {
                    // Parts top to bottom (format: SidebarLayoutDefaults); null = made from sections, header and widgets
                    // below, which older versions used and which are only read while this is null
                    property var parts: null
                    property list<var> sections: [
                        { "type": "header" }, { "type": "sliders" }, { "type": "toggles" }, { "type": "notifications" }, { "type": "widgets" }
                    ]
                    property JsonObject header: JsonObject {
                        property bool showUptime: true
                        property list<string> buttons: ["edit", "reload", "settings", "session"]
                    }
                    property JsonObject widgets: JsonObject {
                        property list<string> tabs: ["calendar", "todo", "timer"]
                        property real height: 0.3 // Of the sidebar, when the notifications take the rest
                    }
                }
                property JsonObject left: JsonObject {
                    // Parts top to bottom, like right.parts; null = made from order, startTab, translator.enable and the policies
                    property var parts: null
                    property list<string> order: ["ai", "translator", "anime"]
                    property string startTab: "last" // "last" (where you left it) or a tab: "ai", "translator", "anime"
                    property bool extendedByDefault: false
                }
                property JsonObject translator: JsonObject {
                    property bool enable: false
                    property int delay: 300 // Delay before sending request. Reduces (potential) rate limits and lag.
                }
                property JsonObject ai: JsonObject {
                    property bool textFadeIn: false
                    property bool showThoughts: false
                }
                property JsonObject booru: JsonObject {
                    property bool allowNsfw: false
                    property string defaultProvider: "wallhaven"
                    property int limit: 20
                    property JsonObject zerochan: JsonObject {
                        property string username: "[unset]"
                    }
                }
                property JsonObject cornerOpen: JsonObject { // Replaced by hotCorners (taken over once, see services/HotCorners.qml)
                    property bool enable: true
                    property bool bottom: false
                    property bool valueScroll: true
                    property bool clickless: false
                    property int cornerRegionWidth: 250
                    property int cornerRegionHeight: 5
                    property bool visualize: false
                    property bool clicklessCornerEnd: true
                    property int clicklessCornerVerticalOffset: 1
                }

                property JsonObject quickToggles: JsonObject {
                    property string style: "android" // Options: classic, android
                    property JsonObject classic: JsonObject {
                        property var sizes: ({})
                        property list<string> toggles: ["network", "bluetooth", "nightLight", "gameMode", "idleInhibitor", "powerSaving", "easyEffects", "cloudflareWarp"]
                    }
                    property JsonObject android: JsonObject {
                        property int columns: 5
                        property list<var> toggles: [
                            { "size": 2, "type": "network" },
                            { "size": 2, "type": "bluetooth"  },
                            { "size": 1, "type": "idleInhibitor" },
                            { "size": 1, "type": "mic" },
                            { "size": 2, "type": "audio" },
                            { "size": 2, "type": "nightLight" }
                        ]
                    }
                }

                property JsonObject quickSliders: JsonObject {
                    property bool enable: false
                    property bool showMic: false
                    property bool showVolume: true
                    property bool showBrightness: true
                }
            }

            property JsonObject screenRecord: JsonObject {
                // Empty means XDG Videos, falling back to ~/Videos when XDG is disabled.
                property string savePath: ""
                property string mode: "region"
                property string audio: "system"
                property string systemSource: ""
                property string microphoneSource: ""
                property int fps: 30
                property string quality: "balanced"
                property string format: "mp4"
                property int delay: 0
            }

            property JsonObject screenSnip: JsonObject {
                property string savePath: "" // only copy to clipboard when empty
                property bool showCursor: false
            }

            property JsonObject sounds: JsonObject {
                property bool battery: false
                property bool pomodoro: false
                property string theme: "freedesktop"
            }

            property JsonObject toolbox: JsonObject { // The toolbox window (toolbox.qml)
                property string downloadDir: "" // Where the downloader saves; empty = ~/Videos/Downloads
                property string proxy: "" // For yt-dlp, e.g. socks5://127.0.0.1:1080
            }

            property JsonObject time: JsonObject {
                // https://doc.qt.io/qt-6/qtime.html#toString
                property string format: "hh:mm"
                property string shortDateFormat: "dd/MM"
                property string dateWithYearFormat: "dd/MM/yyyy"
                property string dateFormat: "ddd, dd/MM"
                property JsonObject pomodoro: JsonObject {
                    property int breakTime: 300
                    property int cyclesBeforeLongBreak: 4
                    property int focus: 1500
                    property int longBreak: 900
                }
                property bool secondPrecision: false
            }

            property JsonObject updates: JsonObject {
                property var componentAttempts: ({})
                property bool enableCheck: true
                property int checkInterval: 120 // minutes
                property int adviseUpdateThreshold: 75 // packages
                property int stronglyAdviseUpdateThreshold: 200 // packages
            }
            
            property JsonObject wallpaperSelector: JsonObject {
                property bool useSystemFileDialog: false
            }
            
            property JsonObject windows: JsonObject {
                property bool showTitlebar: true // Client-side decoration for shell apps
                property bool centerTitle: true
            }

            property JsonObject hacks: JsonObject {
                property int arbitraryRaceConditionDelay: 20 // milliseconds
            }

            property JsonObject workSafety: JsonObject {
                property JsonObject enable: JsonObject {
                    property bool wallpaper: false
                    property bool clipboard: false
                }
                property JsonObject triggerCondition: JsonObject {
                    property list<string> networkNameKeywords: ["airport", "cafe", "college", "company", "eduroam", "free", "guest", "public", "school", "university"]
                    property list<string> fileKeywords: ["anime", "booru", "ecchi", "hentai", "yande.re", "konachan", "breast", "nipples", "pussy", "nsfw", "spoiler", "girl"]
                    property list<string> linkKeywords: ["hentai", "porn", "sukebei", "hitomi.la", "rule34", "gelbooru", "fanbox", "dlsite"]
                }
            }

            property JsonObject waffles: JsonObject {
                // Some spots are kinda janky/awkward. Setting the following to
                // false will make (some) stuff also be like that for accuracy. 
                // Example: the right-click menu of the Start button
                property JsonObject tweaks: JsonObject {
                    property bool switchHandlePositionFix: true
                    property bool smootherMenuAnimations: true
                    property bool smootherSearchBar: true
                }
                property JsonObject bar: JsonObject {
                    property bool bottom: true
                    property bool leftAlignApps: false
                }
                property JsonObject actionCenter: JsonObject {
                    property list<string> toggles: [ "network", "bluetooth", "easyEffects", "powerProfile", "powerSaving", "idleInhibitor", "nightLight", "darkMode", "antiFlashbang", "cloudflareWarp", "mic", "musicRecognition", "notifications", "onScreenKeyboard", "gameMode", "screenSnip", "colorPicker" ]
                }
                property JsonObject calendar: JsonObject {
                    property bool force2CharDayOfWeek: true
                }
            }
        }
    }
}
