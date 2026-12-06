"""Exercise the Advanced branch and its actual helper entry point in a private desktop."""
import unittest
import test_connectivity_pages as pages


@unittest.skipUnless((pages.QS and pages.CARGO and pages.DBUS) or pages.REQUIRED, "needs desktop test tools")
class WindowsPageTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        pages.SettingsPagesTests.setUpClass()

    def test_release_lists_load_on_open_retry_page_and_download(self):
        helper = '''case "$*" in
            "windows-apps releases umu 1")
                echo '{"versions":[{"tag":"UMU-local","bytes":100,"path":"/local/umu"}],"page":1,"nextPage":2}' ;;
            "windows-apps releases umu 2")
                echo '{"versions":[{"tag":"UMU-older","bytes":2120000,"path":"/local/older"}],"page":2,"nextPage":null}' ;;
            "windows-apps releases ge 1")
                if [ ! -e "$HOME/retried" ]; then touch "$HOME/retried"; echo offline >&2; exit 1; fi
                echo '{"versions":[{"tag":"GE-next","bytes":1000,"path":"/local/ge"}],"page":1,"nextPage":null}' ;;
            "windows-apps download ge GE-next") exit 0 ;;
            *) exit 2 ;;
        esac'''
        driver = """
import QtQuick
import QtTest
import Quickshell
import qs.modules.settings
ShellRoot {
    TestCase { id: test; when: false }
    FloatingWindow {
        implicitWidth: 850; implicitHeight: 700
        ProtonDownloads {
            id: catalog; anchors.fill: parent; helper: "catalog-helper"; opened: false; builds: ["/custom/UMU-local-x86_64"]
            onInstalled: builds = [...builds, "/local/ge"]
        }
    }
    Timer {
        property int step: 0
        interval: 100; repeat: true; running: true
        onTriggered: {
            const umu = test.findChild(catalog, "windowsRelease-UMU-local");
            const ge = test.findChild(catalog, "windowsRelease-GE-next");
            const source = test.findChild(catalog, "windowsReleases-ge");
            if (step === 0) {
                if (umu || ge || source.description) console.log("CHECK_FAIL hidden lookup");
                catalog.opened = true;
            } else if (step === 1) {
                if (!umu?.installed || source.description !== "offline") return;
                if (umu.enabled) console.log("CHECK_FAIL duplicate download");
                source.clicked();
                test.findChild(catalog, "windowsOlder-umu").clicked();
            } else if (step === 2) {
                if (!ge?.enabled || !test.findChild(catalog, "windowsRelease-UMU-older")?.visible) return;
                ge.clicked();
            } else {
                if (!ge?.installed || ge.enabled) return;
                console.log("DRIVER_PASS"); Qt.quit();
            }
            step++;
        }
    }
    Timer { interval: 8000; running: true; onTriggered: { console.log("CHECK_FAIL catalog timeout"); Qt.quit(); } }
}
"""
        output = pages.SettingsPagesTests().run_driver(driver, tool_stubs={"catalog-helper": helper})
        self.assertIn("DRIVER_PASS", output, output[-5000:])
        self.assertNotIn("CHECK_FAIL", output)
        self.assertNotRegex(output, r"ProtonDownloads\.qml:\d+:\d+: (TypeError|ReferenceError|Cannot|Unable)")

    def test_preloading_software_update_leaves_windows_setup_idle(self):
        command = '''#!/bin/sh
case "$1 $2" in
    "update-settings ") echo '{"channel":"release","automatic_checks":true}' ;;
    "update --check")
        mkdir -p "$XDG_STATE_HOME/velora"
        echo '{"checked_at":"fixture"}' > "$XDG_STATE_HOME/velora/update.json" ;;
    "update --gui-status") echo '{}' ;;
    "components --json") echo '[]' ;;
esac
'''
        driver = """
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.settings
ShellRoot {
    Process {
        running: true
        command: ["install", "-Dm755", Quickshell.shellPath("test-velora"), Quickshell.env("HOME") + "/.local/bin/velora"]
        onExited: code => { if (!code) loader.active = true; }
    }
    FloatingWindow {
        implicitWidth: 850; implicitHeight: 700
        Loader { id: loader; anchors.fill: parent; active: false; sourceComponent: UpdatesConfig { pageShown: false } }
    }
    Timer {
        interval: 500; repeat: true; running: loader.status === Loader.Ready
        onTriggered: {
            const page = loader.item;
            if (!page.pageShown) {
                if (page.updateSettings.channel === "release" || page.updateStatus.checked_at)
                    console.log("CHECK_FAIL hidden page checked for updates");
                page.pageShown = true;
            } else if (page.updateStatus.checked_at === "fixture") {
                console.log("DRIVER_PASS");
                Qt.quit();
            }
        }
    }
    Timer { interval: 8000; running: true; onTriggered: { console.log("CHECK_FAIL visible page did not check"); Qt.quit(); } }
}
"""
        output = pages.SettingsPagesTests().run_driver(driver, page_sources={"test-velora": command})
        self.assertIn("DRIVER_PASS", output, output[-4000:])
        self.assertNotIn("CHECK_FAIL", output)

    def test_navigation_and_stale_multilib_database(self):
        driver = """
import QtQuick
import QtTest
import Quickshell
import qs.modules.settings
ShellRoot {
    TestCase { id: test; when: false }
    FloatingWindow {
        implicitWidth: 850; implicitHeight: 700
        AdvancedConfig { id: page; anchors.fill: parent; pageShown: true }
    }
    Timer {
        interval: 100; repeat: true; running: true
        onTriggered: {
            const row = test.findChild(page, "windows-apps");
            const branch = test.findChild(page, "windowsAppsBranch");
            if (!row || !branch) return;
            if (!branch.shown) { row.clicked(); return; }
            if (!branch.loaded) return;
            const toggle = test.findChild(branch, "windowsAppsToggle");
            const releases = test.findChild(branch, "windowsReleases-umu");
            if (toggle.checked || !toggle.enabled || branch.enableAction !== "setup-system" || !branch.library.problem.includes("databases") || !releases?.visible)
                console.log("CHECK_FAIL", toggle.checked, toggle.enabled, branch.library.problem);
            else console.log("DRIVER_PASS");
            Qt.quit();
        }
    }
    Timer { interval: 8000; running: true; onTriggered: { console.log("CHECK_FAIL timeout"); Qt.quit(); } }
}
"""
        result = pages.SettingsPagesTests().run_driver(driver, tool_stubs={
            "pacman-conf": "echo multilib",
            "pacman": '''case "$1 $2" in
                "-T --") echo umu-launcher; exit 127 ;;
                "-Si multilib/umu-launcher") exit 1 ;;
            esac''',
        })
        self.assertIn("DRIVER_PASS", result, result[-4000:])
        self.assertNotIn("CHECK_FAIL", result)
        self.assertNotRegex(result, r"WindowsAppsBranch\.qml:\d+:\d+: (TypeError|ReferenceError|Cannot|Unable)")

    def test_open_with_offers_setup_for_exe_and_forwards_the_file(self):
        driver = """
import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import qs.modules.ii.openWith
ShellRoot {
    TestCase { id: test; when: false }
    FloatingWindow {
        implicitWidth: 850; implicitHeight: 700
        OpenWithContent {
            id: chooser; anchors.fill: parent
            request: ({name: "My App.EXE", extension: ".exe", uris: ["file:///tmp/My%20App.EXE"], types: [], recommended: [], others: []})
        }
    }
    Process { id: verify; command: ["verify-setup"]
        onExited: code => { if (!code) console.log("DRIVER_PASS"); else console.log("CHECK_FAIL setup"); Qt.quit(); }
    }
    Timer { interval: 500; running: true
        onTriggered: {
            const button = test.findChild(chooser, "windowsOpenWith");
            if (!button?.visible || chooser.windowsPaths[0] !== "/tmp/My App.EXE") { console.log("CHECK_FAIL EXE"); Qt.quit(); return; }
            button.clicked();
            chooser.request = {uris: ["file:///tmp/example.txt"]};
            if (button.visible) { console.log("CHECK_FAIL other type"); Qt.quit(); return; }
            verify.running = true;
        }
    }
}
"""
        result = pages.SettingsPagesTests().run_driver(driver, tool_stubs={
            "qs": """test "$QS_SETTINGS_PAGE/$QS_SETTINGS_SECTION" = "advanced/windows-apps" &&
                     test "$QS_WINDOWS_FILES" = '["/tmp/My App.EXE"]' && touch "$HOME/setup-request" """,
            "verify-setup": 'for i in 1 2 3 4 5; do test -f "$HOME/setup-request" && exit 0; sleep 0.1; done; exit 1',
        })
        self.assertIn("DRIVER_PASS", result, result[-4000:])
        self.assertNotIn("CHECK_FAIL", result)

    def test_application_discovery_and_pin_survive_disable_enable(self):
        driver = """
import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import qs.modules.settings
import qs.modules.common
import qs.services
ShellRoot {
    id: root
    property int step: 0
    property string pinned: ""
    property var branch
    TestCase { id: test; when: false }
    FloatingWindow {
        implicitWidth: 850; implicitHeight: 700
        AdvancedConfig { id: page; anchors.fill: parent; pageShown: true }
    }
    Process { id: setup; command: ["windows-test-file"]; running: true }
    Timer {
        interval: 100; repeat: true; running: true
        onTriggered: {
            if (setup.running || !Config.ready) return;
            if (!root.branch) root.branch = test.findChild(page, "windowsAppsBranch");
            const b = root.branch;
            if (!b) return;
            if (!b.shown) { page.navigateToSection("windows-apps"); return; }
            if (!b.loaded || b.action) return;
            if (b.errorMessage) { console.log("CHECK_FAIL", b.errorMessage); Qt.quit(); return; }
            const entry = AppSearch.list.find(app => app.name === "Velora Test Portable");
            if (root.step === 0) {
                test.findChild(b, "windowsAppsToggle").clicked();
            } else if (root.step === 1) {
                if (!b.library.enabled) return;
                b.run("add", Quickshell.env("HOME") + "/Velora Test Portable.exe");
            } else if (root.step === 2) {
                if (!entry || !b.library.apps.length) return;
                if (!AppSearch.fuzzyQuery("Velora Test Portable").some(app => app.id === entry.id)) return;
                const app = b.library.apps[0];
                if (DesktopEntries.heuristicLookup("steam_app_velora_" + app.id)?.id !== entry.id) {
                    console.log("CHECK_FAIL window identity"); Qt.quit(); return;
                }
                root.pinned = entry.id;
                LauncherApps.togglePin(entry.id);
                b.run("disable");
            } else if (root.step === 3) {
                if (b.library.enabled || entry) return;
                b.run("enable");
            } else if (root.step === 4) {
                if (!entry || !b.library.enabled) return;
                if (entry.id !== root.pinned || !LauncherApps.isPinned(entry.id)) { console.log("CHECK_FAIL pin"); Qt.quit(); return; }
                test.findChild(b, "windowsBuild-" + b.library.builds[0]).clicked();
            } else if (root.step === 5) {
                if (b.library.runner !== b.library.builds[0]) return;
                const row = test.findChild(b, "windowsRunner-" + b.library.apps[0].id);
                if (!row?.visible) { console.log("CHECK_FAIL application selector"); Qt.quit(); return; }
                row.selected(b.library.builds[1]);
            } else {
                if (b.library.apps[0].runner !== b.library.builds[1]) return;
                if (b.library.runner === b.library.apps[0].runner) { console.log("CHECK_FAIL overrides"); Qt.quit(); return; }
                console.log("DRIVER_PASS");
                Qt.quit();
            }
            root.step++;
        }
    }
    Timer { interval: 18000; running: true; onTriggered: { console.log("CHECK_FAIL timeout", root.step); Qt.quit(); } }
}
"""
        result = pages.SettingsPagesTests().run_driver(driver, tool_stubs={
            "pacman-conf": "echo multilib",
            "pacman": '''test -f "$HOME/proton-packages" && exit 0
                case "$1 $2" in
                    "-T --") echo umu-launcher; exit 127 ;;
                    "-Si multilib/umu-launcher") exit 1 ;;
                esac''',
            "pkexec": '''test "$1" = --disable-internal-agent && test "$2" = /usr/bin/pacman &&
                test "$3" = -Syu && test ! -t 0 && touch "$HOME/proton-packages"''',
            "kitty": "exit 1",
            "windows-test-file": '''mkdir -p "$XDG_DATA_HOME/applications"; touch "$HOME/Velora Test Portable.exe"
                for version in UMU-Proton GE-Proton; do
                    build="$XDG_DATA_HOME/velora/windows-apps/builds/$version"
                    mkdir -p "$build"; touch "$build/proton" "$build/toolmanifest.vdf"
                done''',
            "umu-run": 'mkdir -p "$WINEPREFIX/drive_c/windows"',
        })
        self.assertIn("DRIVER_PASS", result, result[-4000:])
        self.assertNotIn("CHECK_FAIL", result)
