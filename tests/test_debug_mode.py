"""Exercise animation event traffic and the opt-in performance monitor offscreen."""
from collections import Counter
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

from test_monitor_layout import QUICKSHELL, SHELL, isolated_env, write
import test_connectivity_pages as pages


@unittest.skipUnless(QUICKSHELL, "requires Quickshell")
class GestureTrafficTests(unittest.TestCase):
    def test_motion_does_not_poll_desktop_state(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = (SHELL / "services/HyprlandData.qml").read_text()
            write(root, "services/HyprlandData.qml",
                  source.replace("import Quickshell.Hyprland", "import qs.fixtures"))
            write(root, "fixtures/Hyprland.qml", """pragma Singleton
import Quickshell
Singleton { signal rawEvent(var event) }
""")
            write(root, "shell.qml", """import QtQuick
import Quickshell
import qs.fixtures
import qs.services
ShellRoot {
    readonly property var data: HyprlandData
    Timer { interval: 250; running: true; onTriggered: motion.start() }
    Timer {
        id: motion
        property int ticks: 0
        interval: 16; repeat: true
        onTriggered: {
            Hyprland.rawEvent({name:"custom", data:"gesture:overview:update:" + ticks/60});
            Hyprland.rawEvent({name:"custom", data:"velora-snap-preview:eDP-1,1920,1080,0,0,960,1080"});
            if (++ticks === 60) { stop(); change.start(); }
        }
    }
    Timer { id: change; interval: 200; onTriggered: {
        Hyprland.rawEvent({name:"openwindow", data:""}); quit.start();
    } }
    Timer { id: quit; interval: 250; onTriggered: Qt.quit() }
}
""")
            write(root, "hyprctl", """#!/bin/sh
echo "$1" >> "$QUERY_LOG"
case "$1" in layers|activeworkspace) echo '{}';; *) echo '[]';; esac
""")
            (root / "hyprctl").chmod(0o755)
            log = root / "queries"
            env = isolated_env(root)
            env.update(PATH=f"{root}:{os.defpath}", QUERY_LOG=str(log))
            result = subprocess.run([QUICKSHELL, "-p", str(root / "shell.qml")], env=env,
                                    capture_output=True, text=True, timeout=8)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertNotIn("ReferenceError", result.stderr)
            # Five startup reads plus three for the actual window change.
            counts = Counter(log.read_text().splitlines())
            self.assertEqual(counts, dict(clients=2, monitors=1, layers=1, workspaces=2, activeworkspace=2),
                             f"{counts.total()} total queries: {dict(counts)}")


@unittest.skipUnless((pages.QS and pages.CARGO and pages.DBUS) or pages.REQUIRED, "needs desktop test tools")
class DebugPageTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        pages.SettingsPagesTests.setUpClass()

    def test_hud_timings_per_output_and_held_keys(self):
        output = pages.SettingsPagesTests().run_driver("""
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.panels
ShellRoot {
    id: root
    property int step: 0
    DebugHudFeed { id: feed; active: true; path: Quickshell.env("XDG_RUNTIME_DIR") + "/test-hud.sock" }
    Socket { id: sender; path: feed.path }
    function send(data) { sender.write(JSON.stringify(data) + "\\n"); sender.flush(); }
    Timer {
        interval: 70; running: true; repeat: true
        onTriggered: {
            if (!Config.ready) return;
            switch (root.step) {
            case 0: sender.connected = true; break;
            case 1:
                if (!sender.connected || !feed.peer) return;
                root.send({frames: {A: {fps: 30, ms: 33.3}, B: {fps: 120, ms: 8.3}}});
                root.send({keys: ["p"]});
                break;
            case 2:
                if (feed.frames.B?.fps !== 120 || feed.frames.A?.ms !== 33.3) return;
                if (feed.keys || feed.showKeys) { console.log("CHECK_FAIL keys on by default"); Qt.quit(); return; }
                Config.options.resources.debugShowKeys = true;
                root.send({keys: ["p", "Shift_R", "Control_L", "Shift_L"]});
                break;
            case 3:
                if (feed.keys !== "Ctrl + Shift + P") return;
                root.send({keys: ["Control_L"]});
                break;
            case 4:
                if (feed.keys !== "Ctrl") return;
                root.send({keys: []});
                break;
            case 5:
                if (feed.keys) return;
                root.send({keys: ["Shift_L"]});
                break;
            case 6:
                if (feed.keys !== "Shift") return;
                Config.options.resources.debugShowKeys = false;
                root.send({keys: ["p"]});
                break;
            case 7:
                if (feed.keys) { console.log("CHECK_FAIL late key"); Qt.quit(); return; }
                sender.connected = false;
                break;
            default:
                if (feed.peer || Object.keys(feed.frames).length || feed.keys) return;
                console.log("DRIVER_PASS"); Qt.quit();
            }
            root.step++;
        }
    }
    Timer { interval: 5000; running: true; onTriggered: { console.log("CHECK_FAIL timeout", root.step); Qt.quit(); } }
}
""")
        self.assertIn("DRIVER_PASS", output, output[-3500:])
        self.assertNotIn("CHECK_FAIL", output)

    def test_installed_helper_upgrade_recovers_in_the_open_page(self):
        # The shell uses the real launcher without the test suite's VELORA_HELPER override.
        owner = """import QtQuick
import Quickshell
import qs.services
ShellRoot { Component.onCompleted: DebugMonitor.mainShell = true }
"""
        driver = """import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
ShellRoot {
    id: root
    property int step: 0
    Process { id: legacy; command: ["stage-debug-helper", "old"]; running: true }
    Process { id: install; command: ["stage-debug-helper", "current"] }
    Process { id: owner; command: ["env", "-u", "VELORA_HELPER", "qs", "-p", Quickshell.shellPath("monitor-owner.qml")] }
    Timer {
        interval: 100; repeat: true; running: true
        onTriggered: {
            if (root.step === 0) {
                if (legacy.running || !HyprlandSettings.ready) return;
                DebugMonitor.pageOpen = true;
                HyprlandSettings.set("debug:overlay", true);
            } else if (root.step === 1) {
                if (HyprlandSettings.applying) return;
                owner.running = true;
            } else if (root.step === 2) {
                if (DebugMonitor.sample?.unavailable !== "helper") return;
                if (!DebugMonitor.statusText.includes("velora-helper")) { console.log("CHECK_FAIL diagnostic"); Qt.quit(); return; }
                install.running = true;
            } else {
                const sample = DebugMonitor.sample;
                if (sample?.cpu == null || !sample.memory?.total_kib || DebugMonitor.statusText !== "") return;
                if (!sample.processes.some(p => p.name === "qs · monitor-owner" && p.rss_kib > 0)) return;
                console.log("DRIVER_PASS"); owner.running = false; Qt.quit(); return;
            }
            root.step++;
        }
    }
    Timer { interval: 22000; running: true; onTriggered: { console.log("CHECK_FAIL timeout", root.step, DebugMonitor.statusText); Qt.quit(); } }
}
"""
        stage = """set -eu
mkdir -p "$HOME/.local/bin" "$XDG_CONFIG_HOME/hypr/custom"
if [ "$1" = old ]; then target=$(command -v legacy-debug-helper); else target=$VELORA_HELPER; fi
ln -s "$target" "$HOME/.local/bin/helper-next"
mv -T "$HOME/.local/bin/helper-next" "$HOME/.local/bin/velora-helper"
"""
        output = pages.SettingsPagesTests().run_driver(driver, page_sources={"monitor-owner.qml": owner},
            tool_stubs={"stage-debug-helper": stage, "legacy-debug-helper": 'echo "velora-helper $1: unknown command: $1" >&2\nexit 1'})
        self.assertIn("DRIVER_PASS", output, output[-3500:])
        self.assertNotIn("CHECK_FAIL", output)

    def test_wave_frame_callbacks_follow_presentation(self):
        output = pages.SettingsPagesTests().run_driver("""
import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
ShellRoot {
    id: root
    property int step: 0
    FloatingWindow {
        id: win
        implicitWidth: 240; implicitHeight: 60
        WavyLine { id: wave; width: 200; height: 30 }
    }
    Timer {
        interval: 100; running: true; repeat: true
        onTriggered: {
            const animation = Array.from(wave.data).find(item => item instanceof FrameAnimation);
            if (!animation || !Config.ready) return;
            const expected = [true, false, false, true, false];
            if (animation.running !== expected[root.step]) {
                console.log("CHECK_FAIL frame callbacks", root.step, animation.running); Qt.quit(); return;
            }
            switch (root.step++) {
            case 0: win.visible = false; break;
            case 1: wave.animate = false; win.visible = true; break;
            case 2: wave.animate = true; break;
            case 3: Config.options.appearance.animationSpeed = 0; break;
            default: console.log("DRIVER_PASS"); Qt.quit();
            }
        }
    }
    Timer { interval: 4000; running: true; onTriggered: { console.log("CHECK_FAIL timeout"); Qt.quit(); } }
}
""")
        self.assertIn("DRIVER_PASS", output, output[-3000:])
        self.assertNotIn("CHECK_FAIL", output)

    def test_toggle_shared_sample_lock_and_shutdown(self):
        # Two independent instances of the service use the real local socket, as in the
        # separate shell and settings processes. Only the owner's hardware reader is faked.
        owner = (SHELL / 'services/DebugMonitor.qml').read_text().replace(
            '[Quickshell.shellPath("scripts/helper"), "debug-monitor"]', '["debug-fixture"]')
        driver = """
import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import qs
import qs.services
import qs.modules.common
import qs.modules.settings
ShellRoot {
    id: root
    property int step: 0
    property var toggle
    TestCase { id: test; when: false }
    Process { id: dirs; running: true; command: ["mkdir", "-p", Quickshell.env("XDG_CONFIG_HOME") + "/hypr/custom"] }
    FloatingWindow {
        implicitWidth: 850; implicitHeight: 700
        AdvancedConfig { id: page; anchors.fill: parent; pageShown: true }
    }
    FileView { id: saved; blockLoading: true; path: Quickshell.env("XDG_CONFIG_HOME") + "/hypr/custom/shell_settings.lua" }
    FileView { id: log; blockLoading: true; path: Quickshell.env("XDG_RUNTIME_DIR") + "/debug-fixture.log" }
    function check(ok, label) {
        if (!ok) { console.log("CHECK_FAIL", step, label); Qt.quit(); }
        return ok;
    }
    Timer {
        interval: 100; repeat: true; running: true
        onTriggered: {
            if (root.step === 0) {
                if (!Config.ready || !HyprlandSettings.ready || dirs.running) return;
                DebugOwner.mainShell = true;
                if (!root.check(!DebugOwner.collecting && !DebugMonitor.reading && !DebugMonitor.sample, "default off")) return;
                test.findChild(page, "debug").clicked();
                root.toggle = test.findChild(page, "debugOverlaySwitch");
                if (!root.check(page.tab === "debug" && root.toggle && !root.toggle.checked, "debug navigation")) return;
                const keys = test.findChild(page, "debugKeysSwitch");
                if (!root.check(keys && !keys.enabled && !keys.checked, "key display defaults off")) return;
                DebugOwner.hud.frames = { [Quickshell.screens[0].name]: {fps: 119.94, ms: 8.3375} };
                root.toggle.clicked();
            } else if (root.step === 1) {
                if (HyprlandSettings.applying || DebugMonitor.sample?.cpu !== 42) return;
                saved.reload(); saved.waitForJob(); log.reload(); log.waitForJob();
                if (!saved.text().includes("overlay = true")) return;
                if (!root.check(saved.text().includes("overlay = true") && log.text().trim() === "start", "single sampler, persisted FPS " + saved.text() + " / " + log.text())) return;
                if (!root.check(DebugMonitor.reading && !DebugMonitor.collecting && DebugOwner.sample.processes[0].pid === 313, "shared data")) return;
                if (!root.check(test.findChild(page, "debugProcessList").rows[0].name === "qs · ii", "process table")) return;
                const frame = test.findChild(page, "debugFrameTiming");
                if (!root.check(frame && frame.text.includes("119.94") && frame.text.includes("8.34"), "frame snapshot on open")) return;
                const usage = test.findChild(page, "debugSystemUsage");
                if (!root.check(usage && usage.text.includes("42.0%") && usage.text.includes("1.50"), "hardware readings in settings")) return;
                const keys = test.findChild(page, "debugKeysSwitch");
                keys.clicked();
                if (!root.check(keys.enabled && Config.options.resources.debugShowKeys, "key display switch")) return;
                DebugOwner.hud.frames = { [Quickshell.screens[0].name]: {fps: 25, ms: 40, input_ms: 12.34} };
                DebugOwner.hud.keys = "Ctrl";
            } else if (root.step === 2) {
                if (DebugMonitor.frames[Quickshell.screens[0].name]?.fps !== 25) return;
                const latency = test.findChild(page, "debugHeldKeys");
                if (!root.check(test.findChild(page, "debugFrameTiming").text.includes("40.00")
                    && latency.visible && latency.text.includes("12.34") && !latency.text.includes("Ctrl")
                    && !DebugMonitor.hud.keys && DebugMonitor.sample.cpu === 42, "live frame update with hardware intact")) return;
                page.navigateBack();
            } else if (root.step === 3) {
                if (!root.check(!DebugMonitor.reading && !DebugMonitor.sample && !Object.keys(DebugMonitor.frames).length
                    && DebugOwner.collecting, "closing the page")) return;
                GlobalStates.screenLocked = true;
            } else if (root.step === 4) {
                log.reload(); log.waitForJob();
                if (!log.text().includes("stop")) return;
                if (!root.check(!DebugOwner.collecting && !DebugOwner.sample, "lock")) return;
                GlobalStates.screenLocked = false;
                page.navigateToSection("debug");
            } else if (root.step === 5) {
                if (DebugMonitor.sample?.cpu !== 42) return;
                root.toggle.clicked();
            } else {
                if (HyprlandSettings.applying) return;
                log.reload(); log.waitForJob(); saved.reload(); saved.waitForJob();
                if (!saved.text().includes("overlay = false") || !log.text().trim().endsWith("stop")) return;
                if (!root.check(!DebugOwner.collecting && !DebugMonitor.reading && !DebugMonitor.sample
                    && saved.text().includes("overlay = false") && log.text().trim().split("\\n").length === 4,
                    ["disabled", DebugOwner.collecting, DebugMonitor.reading, JSON.stringify(DebugMonitor.sample), saved.text(), log.text()].join(" / "))) return;
                console.log("DRIVER_PASS"); Qt.quit(); return;
            }
            root.step++;
        }
    }
    Timer { interval: 12000; running: true; onTriggered: { console.log("CHECK_FAIL timeout", root.step); Qt.quit(); } }
}
"""
        fixture = """printf 'start\\n' >> "$XDG_RUNTIME_DIR/debug-fixture.log"
trap 'echo stop >> "$XDG_RUNTIME_DIR/debug-fixture.log"; exit' TERM
echo '{"cpu":42,"memory":{"used_kib":1572864,"total_kib":4194304},"gpus":[],"battery_w":-4,"processes":[{"pid":313,"name":"qs · ii","cpu":1.5,"rss_kib":500}]}'
while :; do sleep 0.1; done"""
        output = pages.SettingsPagesTests().run_driver(driver, service_overrides={"DebugOwner.qml": owner},
                                                       tool_stubs={"debug-fixture": fixture})
        self.assertIn("DRIVER_PASS", output, output[-5000:])
        self.assertNotIn("CHECK_FAIL", output)
        self.assertNotRegex(output, r"(DebugMonitor|DebugOverlay|DebugReadings|DebugProcessList|AdvancedConfig)\.qml:\d+:\d+: (TypeError|ReferenceError|Cannot|Unable)")
