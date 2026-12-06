"""Desktop instance persistence, per-output layout and private widget content."""
from array import array
import json
import math
from pathlib import Path
import shutil
import tempfile
import unittest
import wave

import test_connectivity_pages as pages


@unittest.skipUnless(pages.QS and pages.CARGO and pages.DBUS, 'needs the shell runtime')
class DesktopWidgetsTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        pages.SettingsPagesTests.setUpClass()
        cls.pages = pages.SettingsPagesTests()

    @unittest.skipUnless(all(shutil.which(tool) for tool in ('pipewire', 'wireplumber', 'wpctl', 'pw-play', 'cava')),
                         'needs the PipeWire audio stack and CAVA')
    def test_spectrum_tracks_bass_and_treble_on_the_default_output(self):
        # A private PipeWire server with one virtual output. No audio devices or microphone are needed.
        session = r'''
mkdir -p "$XDG_CONFIG_HOME/pipewire/pipewire.conf.d"
cat > "$XDG_CONFIG_HOME/pipewire/pipewire.conf.d/90-spectrum.conf" <<'EOF'
context.objects = [
    { factory = adapter args = { factory.name = support.null-audio-sink node.name = spectrum-test media.class = Audio/Sink audio.position = [ FL FR ] } }
]
EOF
pipewire >&2 &
wireplumber >&2 &
for i in $(seq 1 100); do
    if wpctl inspect @DEFAULT_AUDIO_SINK@ 2>/dev/null | rg -q 'node.name = "spectrum-test"'; then
        echo ready
        wait
        exit
    fi
    sleep .05
done
echo no-output
'''
        driver = r'''
import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.ii.background.widgets
ShellRoot {
    id: root
    property bool outputReady: false
    property int step: 0
    property bool bass: false
    property bool treble: false
    property bool ended: false
    function check(ok, text) { if (!ok) { console.log("CHECK_FAIL", text); Qt.quit(); } return ok; }
    TestCase { id: input; when: false }
    Process {
        command: ["spectrum-session"]; running: true
        stdout: SplitParser { onRead: line => { if (root.check(line === "ready", line)) root.outputReady = true; } }
    }
    Process { id: tones; command: ["pw-play", TONEFILE]; onExited: code => { if (root.check(code === 0, "play test tones")) root.ended = true; } }
    FloatingWindow {
        visible: true; implicitWidth: 850; implicitHeight: 450
        DesktopWidgetSurface { id: gallery; anchors.fill: parent; screenName: "A"; preview: true; wallpaper: "" }
        DesktopWidgetSurface { id: desktop; anchors.fill: parent; screenName: "A"; live: false; wallpaper: "" }
    }
    Timer {
        interval: 35; repeat: true; running: true
        onTriggered: {
            if (!root.outputReady || !Config.ready) return;
            const sample = gallery.itemFor("plot");
            if (!sample) return;
            if (root.step === 0) {
                if (!root.check(AudioSpectrum.users === 0 && input.findChild(sample, "desktopSpectrumPlot").bands.length > 0,
                                "preview sampled the output")) return;
                desktop.live = true; root.step++; return;
            }
            if (root.step === 1) {
                if (AudioSpectrum.users !== 2 || !desktop.itemFor("plot")) return;
                tones.running = true; root.step++; return;
            }
            if (root.step === 2) {
                const bands = input.findChild(desktop.itemFor("plot"), "desktopSpectrumPlot").bands;
                const peak = Math.max(...bands);
                if (bands.length === 50 && peak > 120) {
                    const index = bands.indexOf(peak);
                    if (index < 12) root.bass = true;
                    if (root.bass && index > 32) root.treble = true;
                }
                if (!root.ended || peak > 5) return;
                if (!root.check(root.bass && root.treble, "wrong frequency bands " + [root.bass, root.treble])) return;
                DesktopWidgets.remove("copy", "A");
                root.step++; return;
            }
            if (root.step === 3) {
                if (AudioSpectrum.users !== 1) return;
                Config.options.powerSaving.override = "on";
                if (!root.check(!AudioSpectrum.active && !AudioSpectrum.bands.length, "power saving kept the visualizer running")) return;
                desktop.live = false; root.step++; return;
            }
            if (AudioSpectrum.users === 0) { console.log("DRIVER_PASS"); Qt.quit(); }
        }
    }
    Timer { interval: 18000; running: true; onTriggered: { console.log("CHECK_FAIL spectrum timeout", root.step, root.outputReady, root.bass, root.treble, root.ended, AudioSpectrum.users, desktop.instanceOrder, desktop.itemFor("plot")?.subscription.active); Qt.quit(); } }
}
'''
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'bass-treble.wav'
            rate = 48000
            with wave.open(str(path), 'wb') as sound:
                sound.setparams((1, 2, rate, 0, 'NONE', ''))
                for hz in (0, 100, 6500):
                    sound.writeframes(array('h', (round(14000 * math.sin(math.tau * hz * i / rate)) for i in range(rate))).tobytes())
            config = {'background': {'widgets': {'sharedInstances': [
                dict(uid=uid, type='audioSpectrum', screen='*', x=x, y=50, size='medium', placementStrategy='free', options={})
                for uid, x in [('plot', 20), ('copy', 400)]
            ]}}}
            output = self.pages.run_driver(driver.replace('TONEFILE', json.dumps(str(path))),
                                           initial_config=config, tool_stubs={'spectrum-session': session})
        self.assertIn('DRIVER_PASS', output, output[-4500:])
        self.pages.assert_clean(output)

    def test_instances_legacy_private_content_and_export(self):
        output = self.pages.run_driver(r'''
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services

ShellRoot {
    id: root
    Component.onCompleted: Quickshell.watchFiles = false
    property int step: 0
    property string shelf: ""
    property string other: ""
    function check(ok, message) {
        if (!ok) { console.log("CHECK_FAIL " + message); Qt.quit(); }
        return ok;
    }
    FileView { id: disk; path: Config.filePath; blockLoading: true }
    Timer {
        interval: 100; running: true; repeat: true
        onTriggered: {
            if (!Config.ready || !DesktopWidgets.personalLoaded) return;
            const service = DesktopWidgets, settings = Config.options.background.widgets;
            if (root.step === 0) {
                if (!check(service.entry("audioSpectrum") && service.itemsForScreen("A")[0].type === "clock"
                    && service.itemsForScreen("B")[0].uid === "legacy-clock", "original layout on both screens")) return;
                root.shelf = service.add("fileShelf", "A", -1, -1);
                root.other = service.add("fileShelf", "A", -1, -1);
                service.setPersonal(root.shelf, {links:[{url:"file:///private/My%20file.pdf", label:"my private file"}]});
                service.setOption("legacy-note", "text", "my private note");
                const copied = service.duplicate(root.shelf, "B");
                const noteCopy = service.duplicate("legacy-note", "A");
                service.editLinks(copied, "remove", ["file:///private/My%20file.pdf"]);
                service.setOption(noteCopy, "text", "independent copy");
                if (!check(service.itemsForScreen("B").some(item => item.uid === copied) && copied !== root.shelf
                    && service.personalFor(copied).links.length === 0 && service.personalFor(root.shelf).links.length === 1
                    && service.personalFor("legacy-note").text === "my private note"
                    && service.personalFor(noteCopy).text === "independent copy", "copy lost or shared personal content")) return;
                service.setOption("legacy-clock", "digital.font.size", 101);
                service.move(root.other, "B", 300, 240);
                service.update(root.other, {size:"large"});
                if (!check(service.optionsFor(service.allItems[0]).digital.font.size === 101
                    && settings.clock.digital.font.size !== 101, "instance-specific clock options")) return;
                const moved = service.itemsForScreen("B").find(item => item.uid === root.other);
                if (!check(moved?.x === 300 && moved.size === "large" && !service.itemsForScreen("A").includes(moved), "movement by uid")) return;
                if (!check(service.personalFor(root.shelf).links[0].label === "my private file"
                    && !service.personalFor(root.other).links && service.personalFor("legacy-note").text === "my private note", "independent content")) return;
                const imported = Presets.readPreset(JSON.stringify({dockWidgets:{config:{background:{widgets:{
                    note:{enable:true,text:"secret"}, instances:[{uid:"a",type:"fileShelf",options:{links:["secret"],title:"secret"}}]
                }}}}}));
                if (!check(!JSON.stringify(imported).includes("secret"), "portable preset contains local content")) return;
                root.step++;
            } else {
                disk.reload();
                const saved = JSON.parse(disk.text()).background?.widgets;
                if (!Array.isArray(saved?.instances) || !saved.instances.some(item => item.uid === root.other)) return;
                if (!check(!JSON.stringify(saved.instances).includes("private"), "personal paths in config")) return;
                if (!check(DesktopWidgets.itemsFrom(saved, "B").some(item => item.uid === root.other && item.size === "large"), "persisted layout")) return;
                service.remove(root.other);
                if (!check(!service.allItems.some(item => item.uid === root.other) && service.personalFor(root.shelf).links.length === 1,
                    "deleting one shelf removes another")) return;
                console.log("DRIVER_PASS"); Qt.quit();
            }
        }
    }
    Timer { interval: 9000; running: true; onTriggered: { console.log("CHECK_FAIL timeout " + root.step); Qt.quit(); } }
}
''', initial_config={'background': {'widgets': {'sharedLayout': False, 'note': {'enable': True}}}})
        self.assertIn('DRIVER_PASS', output, output[-6000:])
        self.assertNotIn('CHECK_FAIL', output)
        self.pages.assert_clean(output)

    def test_persisted_instances_and_sampling_follow_visible_consumers(self):
        items = [dict(uid=uid, type='systemMonitor', screen='A', x=x, y=40, size='medium',
                      placementStrategy='free', options={}) for uid, x in [('left', 100), ('right', 480)]]
        output = self.pages.run_driver(r'''
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.ii.background.widgets
import qs.services

ShellRoot {
    id: root
    Component.onCompleted: Quickshell.watchFiles = false
    property int step: 0
    function check(ok, message) {
        if (!ok) { console.log("CHECK_FAIL " + message); Qt.quit(); }
        return ok;
    }
    FileView { id: calls; path: Quickshell.env("XDG_RUNTIME_DIR") + "/widget-disk-calls"; blockLoading: true }
    FloatingWindow {
        visible: true; implicitWidth: 1000; implicitHeight: 700
        DesktopWidgetSurface { id: surface; anchors.fill: parent; screenName: "A"; wallpaper: "" }
    }
    Timer {
        interval: 180; repeat: true; running: true
        onTriggered: {
            if (!Config.ready) return;
            if (root.step === 0) {
                if (!surface.itemFor("right") || !surface.itemFor("left")) return;
                calls.reload();
                if (calls.text().trim() !== "call") return;
                if (!check(ResourceUsage.users === 2 && NetworkSpeed.users === 2 && DesktopSensors.diskUsers === 2
                    && DesktopSensors.temperatureUsers === 2, "visible consumers did not share the samplers")) return;
                DesktopWidgets.move("right", "B", 300, 180);
                root.step++;
            } else if (root.step === 1) {
                if (!check(!surface.itemFor("right") && ResourceUsage.users === 1 && DesktopSensors.diskUsers === 1
                    && DesktopWidgets.itemsForScreen("B")[0].uid === "right", "reload lost the uid or retained its subscription")) return;
                surface.live = false;
                root.step++;
            } else if (root.step === 2) {
                if (!check(!surface.itemFor("left") && ResourceUsage.users === 0 && NetworkSpeed.users === 0
                    && DesktopSensors.diskUsers === 0 && DesktopSensors.temperatureUsers === 0, "hidden canvas kept polling")) return;
                surface.preview = true;
                surface.live = true;
                root.step++;
            } else if (surface.itemFor("left")) {
                calls.reload();
                if (!check(calls.text().trim() === "call" && ResourceUsage.users === 0 && NetworkSpeed.users === 0
                    && DesktopSensors.diskUsers === 0, "preview started a second sampling cycle")) return;
                console.log("DRIVER_PASS"); Qt.quit();
            }
        }
    }
    Timer { interval: 9000; running: true; onTriggered: { console.log("CHECK_FAIL timeout " + root.step); Qt.quit(); } }
}
''', initial_config={'background': {'widgets': {'sharedLayout': False, 'instances': items}}},
            tool_stubs={'df': 'echo call >> "$XDG_RUNTIME_DIR/widget-disk-calls"\nprintf "used size\\n32 128\\n"'})
        self.assertIn('DRIVER_PASS', output, output[-6000:])
        self.assertNotIn('CHECK_FAIL', output)
        self.pages.assert_clean(output)

    def test_catalog_and_desktop_follow_the_appearance_palette(self):
        output = self.pages.run_driver(r'''
import QtQuick
import QtTest
import Quickshell
import qs.modules.common
import qs.modules.settings
import qs.modules.ii.background.widgets
import qs.modules.ii.dock
import qs.services
ShellRoot {
    id: root
    Component.onCompleted: Quickshell.watchFiles = false
    property int step: 0
    property string shelf: ""
    property string previousColor: ""
    property var added: ({})
    TestCase { id: input; when: false }
    FloatingWindow {
        visible: true; implicitWidth: 920; implicitHeight: 640
        DesktopWidgetSurface { id: desktop; anchors.fill: parent; screenName: "A"; wallpaper: "" }
        DesktopWidgetSurface { id: others; anchors.fill: parent; screenName: "B"; visible: false; preview: true; wallpaper: "" }
        WidgetSample { id: sample; kind: "fileShelf"; symbol: "bookmarks"; width: 240; height: 96; x: 620; y: 120 }
        Loader { id: dock; visible: false; active: Config.ready; sourceComponent: DockShelf { dock: DockContext {} } }
        WidgetAppearanceOptions { id: panel; uid: root.shelf; x: 420; y: 265; width: 480 }
    }
    function check(ok, label) { if (!ok) { console.log("CHECK_FAIL", label); Qt.quit(); } return ok; }
    function samePixels(card) {
        const live = input.grabImage(card), example = input.grabImage(sample);
        return live.pixel(5, Math.floor(live.height / 2)).toString() === example.pixel(5, 48).toString();
    }
    Timer {
        interval: 180; repeat: true; running: true
        onTriggered: {
            if (!Config.ready || !DesktopWidgets.personalLoaded) return;
            const card = desktop.itemFor(root.shelf);
            if (root.step === 0) {
                Config.options.background.widgets.instances = [];
                Config.options.background.widgets.sharedLayout = false;
                Config.options.appearance.animationSpeed = 0;
                Config.options.appearance.palette.roleOverrides = {primary:'#e1ae74', secondary:'#72bd99', tertiary:'#719ddb', surface_container:'#29201b', on_surface:'#faf0dc'};
                for (const def of DesktopWidgets.catalog) {
                    const uid = DesktopWidgets.add(def.type, def.type === 'fileShelf' ? 'A' : 'B', 24, 80);
                    root.added[def.type] = uid;
                    if (def.type === 'fileShelf') root.shelf = uid;
                }
            } else if (root.step === 1) {
                if (!card || Object.entries(root.added).some(([type, uid]) => type !== 'fileShelf' && !others.itemFor(uid))) return;
                const types = Object.entries(root.added);
                const column = [card, others.itemFor(root.added.systemMonitor), others.itemFor(root.added.favorites)];
                if (!root.check(types.every(([type,uid]) => (type === 'fileShelf' ? card : others.itemFor(uid)).illustrated), 'a new widget kept the classic design')) return;
                for (const [size, width] of [['small', 256], ['large', 400], ['medium', 320]]) {
                    for (const widget of column) DesktopWidgets.update(widget.instanceUid, {size});
                    if (!root.check(column.every(widget => widget.width === width && widget.placedWidth === width),
                            'file shelf, system monitor and favorites differ in rendered width at ' + size)) return;
                    for (const [type, uid] of types) {
                        const widget = type === 'fileShelf' ? card : others.itemFor(uid);
                        const bounds = DesktopWidgets.extent(Object.assign({}, widget.instance, {size}));
                        if (!root.check(bounds.width === width && bounds.height > 0 && bounds.height % 8 === 0,
                                type + ' does not fit the ' + size + ' grid')) return;
                    }
                }
                if (!root.check(Qt.colorEqual(sample.color, dock.item.background.color) && types.every(([type, uid]) =>
                    Qt.colorEqual((type === 'fileShelf' ? card : others.itemFor(uid)).illustrationBackground, dock.item.background.color)),
                        'widget or catalog background differs from the dock')) return;
                if (!root.check(card.configEntry.view === 'grid' && Qt.colorEqual(card.illustrationAccent, Appearance.colors.colPrimary) && root.samePixels(card), 'catalog and desktop first palette')) return;
                root.previousColor = sample.color.toString();
                Config.options.appearance.transparency.automatic = false;
                Config.options.appearance.transparency.backgroundTransparency = 0.35;
                Config.options.appearance.transparency.enable = true;
                Config.options.appearance.palette.roleOverrides = {primary:'#367aa5', secondary:'#a45259', tertiary:'#887129', surface_container:'#f0ede5', on_surface:'#191825'};
            } else if (root.step === 2) {
                if (sample.color.toString() === root.previousColor) return;
                if (!root.check(Qt.colorEqual(card.illustrationBackground, dock.item.background.color) && sample.color.a < 0.7
                        && Qt.colorEqual(card.illustrationBackground, sample.color) && root.samePixels(card), 'dock opacity or palette mismatch')) return;
                const presets = input.findChild(panel, 'widgetPresetChoice');
                const accents = input.findChild(panel, 'widgetAccentChoice');
                if (!root.check(presets.currentValue === 'dock' && !accents.visible, 'custom controls visible on a preset')) return;
                presets.selected('custom');
                if (!root.check(accents.visible, 'missing custom controls')) return;
                accents.selected('secondary');
                input.findChild(panel, 'widgetDesignChoice').selected('outline');
                input.findChild(panel, 'widgetCornerChoice').selected('square');
            } else if (root.step === 3) {
                if (!root.check(card.outlined && card.illustrationRadius === 3 && Qt.colorEqual(card.illustrationAccent, Appearance.colors.colSecondary), 'per-instance outline, accent and corners')) return;
                const copy = DesktopWidgets.duplicate(root.shelf, 'B');
                panel.uid = copy;
                input.findChild(panel, 'widgetDesignChoice').selected('classic');
                if (!root.check(card.outlined && panel.look.design === 'classic', 'editing copy changed source style')) return;
                input.mouseClick(input.findChild(panel, 'widgetAccent-custom'));
            } else if (root.step === 4) {
                const picker = input.findChild(panel, 'widgetColorDialog');
                if (!root.check(picker.visible, 'cannot choose a custom color in classic style')) return;
                picker.selectedColor = '#e23873';
                picker.accept();
            } else if (root.step === 5) {
                const copy = others.itemFor(panel.uid);
                if (!root.check(copy && Qt.colorEqual(copy.colAccent, '#e23873') && Qt.colorEqual(card.illustrationAccent, Appearance.colors.colSecondary)
                        && DesktopWidgets.optionsFor(copy.instance).appearance.accent === '#e23873', 'custom color did not stay with its instance')) return;
                input.findChild(panel, 'widgetAccentChoice').selected('primary');
            } else if (root.step === 6) {
                if (!root.check(Qt.colorEqual(others.itemFor(panel.uid).colAccent, Appearance.colors.colPrimary), 'return to theme color')) return;
                input.mouseClick(input.findChild(panel, 'widgetBackground-custom'));
            } else if (root.step === 7) {
                const picker = input.findChild(panel, 'widgetColorDialog');
                if (!root.check(picker.visible, 'missing background picker')) return;
                picker.selectedColor = '#80d6e5f4';
                picker.accept();
            } else if (root.step === 8) {
                if (!root.check(Qt.colorEqual(others.itemFor(panel.uid).illustrationBackground, '#80d6e5f4')
                        && Qt.colorEqual(card.illustrationBackground, dock.item.background.color), 'background should change only on the chosen copy')) return;
                input.findChild(panel, 'widgetPresetChoice').selected('dock');
            } else if (root.step === 9) {
                if (!root.check(Qt.colorEqual(others.itemFor(panel.uid).illustrationBackground, dock.item.background.color), 'restore the dock background')) return;
                input.findChild(panel, 'widgetPresetChoice').selected('custom');
            } else {
                if (!root.check(Qt.colorEqual(others.itemFor(panel.uid).illustrationBackground, '#80d6e5f4')
                        && panel.look.design === 'classic', 'custom style lost when changing presets')) return;
                console.log('DRIVER_PASS'); Qt.quit();
            }
            root.step++;
        }
    }
    Timer { interval: 10000; running: true; onTriggered: { console.log('CHECK_FAIL timeout', root.step); Qt.quit(); } }
}
''', initial_config={'dock': {'pinnedApps': []}})
        self.assertIn('DRIVER_PASS', output, output[-8000:])
        self.assertNotIn('CHECK_FAIL', output)
        self.pages.assert_clean(output)

    def test_named_styles_are_per_instance_and_preserve_legacy_custom_settings(self):
        output = self.pages.run_driver(r'''
import QtQuick
import QtTest
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.settings
import qs.modules.ii.background.widgets
ShellRoot {
    id: root
    property int step: 0
    readonly property var presets: ["dock", "tonal", "surface", "transparent", "outline", "classic", "secondary", "tertiary"]
    TestCase { id: input; when: false }
    FloatingWindow {
        implicitWidth: 920; implicitHeight: 680; visible: true
        DesktopWidgetSurface { id: desktop; anchors.fill: parent; preview: true; screenName: "A"; wallpaper: "" }
        WidgetAppearanceOptions { id: form; uid: "old"; x: 370; width: 510 }
    }
    function check(ok, label) { if (!ok) { console.log("CHECK_FAIL", label, step); Qt.quit(); } return ok; }
    Timer {
        interval: 90; running: Config.ready; repeat: true
        onTriggered: {
            const card = desktop.itemFor("old"), other = desktop.itemFor("classic");
            if (!card || !other) return;
            const picker = input.findChild(form, "widgetPresetChoice");
            const bg = input.findChild(form, "widgetBackgroundChoice");
            if (!root.step) {
                if (!root.check(form.preset === "custom" && bg.visible && bg.currentValue === "#452829"
                        && card.outlined && card.illustrationRadius === 3 && Qt.colorEqual(card.illustrationAccent, Appearance.colors.colTertiary),
                        "saved custom combination")) return;
            } else if (root.step <= root.presets.length) {
                const mode = root.presets[root.step - 1];
                const colors = Appearance.colors;
                const expected = mode === "transparent" ? "transparent" : mode === "tonal" ? DesktopWidgetStyle.background("tonal", colors)
                    : mode === "surface" ? DesktopWidgetStyle.background("surface", colors) : colors.colLayer0;
                if (!root.check(!bg.visible && picker.currentValue === mode && Qt.colorEqual(card.illustrationBackground, expected)
                        && card.outlined === (mode === "outline") && card.illustrated === (mode !== "classic")
                        && Qt.colorEqual(card.illustrationAccent, mode === "secondary" ? colors.colSecondary : mode === "tertiary" ? colors.colTertiary : colors.colPrimary),
                        "rendered preset " + mode)) return;
                if (!root.check(other.design === "classic" && other.backgroundChoice === "surface"
                        && Config.options.background.widgets.cardStyle === "surface", "changed the other card or global setting")) return;
            } else {
                if (!root.check(form.preset === "custom" && bg.visible && card.outlined && card.illustrationRadius === 3
                        && Qt.colorEqual(card.illustrationBackground, "#452829") && Qt.colorEqual(card.illustrationAccent, Appearance.colors.colTertiary),
                        "custom choices lost after cycling presets")) return;
                console.log("DRIVER_PASS"); Qt.quit(); return;
            }
            picker.selected(root.presets[root.step] ?? "custom");
            root.step++;
        }
    }
    Timer { interval: 6000; running: true; onTriggered: { console.log("CHECK_FAIL timeout", root.step); Qt.quit(); } }
}
''', initial_config={'appearance': {'animationSpeed': 0}, 'background': {'widgets': {'cardStyle': 'surface', 'sharedInstances': [
            dict(uid='old', type='fileShelf', size='medium', x=15, y=15, screen='*', placementStrategy='free',
                 options={'appearance': {'design': 'outline', 'background': '#452829', 'accent': 'tertiary', 'corners': 'square'}}),
            dict(uid='classic', type='calendar', size='small', x=10, y=370, screen='*', placementStrategy='free', options={})
        ]}}})
        self.assertIn('DRIVER_PASS', output, output[-5000:])
        self.assertNotIn('CHECK_FAIL', output)
        self.pages.assert_clean(output)

    def test_monitor_footprints_stay_fixed_as_readings_arrive(self):
        output = self.pages.run_driver(r'''
import QtQuick
import QtTest
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.ii.background.widgets
ShellRoot {
    id: root
    property int step: 0
    property var baseline
    TestCase { id: input; when: false }
    function bounds(card) {
        const bars = card.compactCpu ? input.findChild(card, "desktopCpuBars") : null;
        return [card.x, card.y, card.width, card.height, card.placedWidth, card.placedHeight, card.analysisGeneration,
                bars?.x, bars?.width];
    }
    FloatingWindow {
        visible: true; implicitWidth: 850; implicitHeight: 600
        DesktopWidgetSurface { id: desktop; anchors.fill: parent; screenName: "A"; wallpaper: "" }
    }
    Timer {
        interval: 120; running: Config.ready; repeat: true
        onTriggered: {
            const cards = ["cpu", "full"].map(uid => desktop.itemFor(uid));
            if (cards.some(card => !card)) return;
            if (!root.step) {
                for (const card of cards) card.widgetActive = false;
                ResourceUsage.cpuUsageHistory = [];
                ResourceUsage.memoryUsageHistory = [];
                ResourceUsage.swapTotal = 0;
                DesktopSensors.temperature = -1;
            } else if (root.step === 1) {
                root.baseline = JSON.stringify(cards.map(root.bounds));
                if (!cards[0].compactCpu || cards[1].compactCpu || !cards.every(card =>
                    DesktopWidgets.extent(card.instance).width === card.placedWidth && card.x + card.placedWidth === desktop.width)) {
                    console.log("CHECK_FAIL initial footprint", root.baseline); Qt.quit(); return;
                }
            } else if (root.step <= 5 && root.baseline !== JSON.stringify(cards.map(root.bounds))) {
                console.log("CHECK_FAIL geometry changed", root.baseline, JSON.stringify(cards.map(root.bounds))); Qt.quit(); return;
            }
            if (root.step > 0) {
                const loaded = root.step % 2 === 1;
                ResourceUsage.cpuUsage = loaded ? 1 : 0;
                ResourceUsage.cpuUsageHistory = loaded ? [0.1, 0.9, 1] : [];
                ResourceUsage.memoryUsageHistory = loaded ? [0.3, 0.7] : [];
                ResourceUsage.swapTotal = loaded ? 4096 : 0;
                DesktopSensors.temperature = loaded ? 99 : -1;
                DesktopSensors.diskUsed = loaded ? 800 * 1024 ** 3 : 0;
                DesktopSensors.diskSize = loaded ? 2 * 1024 ** 4 : 1;
            }
            if (root.step === 1 || root.step === 6) {
                const cpu = cards[0], text = input.findChild(cpu, "desktopCpuPercent");
                const scale = root.step === 1 ? 0.8 : 1.25;
                if (cpu.scale !== 1 || cpu.width !== Math.round(320 * scale) || text.font.pixelSize !== Math.round(27 * scale)
                    || text.renderType !== Text.CurveRendering) {
                    console.log("CHECK_FAIL scaled bitmap or wrong glyph size"); Qt.quit(); return;
                }
            }
            if (root.step === 5) DesktopWidgets.update("cpu", {size: "large"});
            if (root.step === 6) { console.log("DRIVER_PASS"); Qt.quit(); }
            root.step++;
        }
    }
    Timer { interval: 5000; running: true; onTriggered: { console.log("CHECK_FAIL timeout"); Qt.quit(); } }
}
''', initial_config={'background': {'widgets': {'sharedInstances': [
            dict(uid='cpu', type='systemMonitor', screen='*', x=1000, y=900, size='small', placementStrategy='free',
                 options={'appearance': {'design': 'catalog'}}),
            dict(uid='full', type='systemMonitor', screen='*', x=1000, y=900, size='large', placementStrategy='free',
                 options={'showSwap': True}),
        ]}}})
        self.assertIn('DRIVER_PASS', output, output[-5000:])
        self.pages.assert_clean(output)

    def test_palette_edit_during_config_save(self):
        output = self.pages.run_driver(r'''
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.settings.preview
ShellRoot {
    id: root
    Component.onCompleted: Quickshell.watchFiles = false
    property int step: 0
    property double editedAt: 0
    ThemePaletteEditor { id: editor; pageShown: true }
    FileView { id: disk; path: Config.filePath; blockAllReads: true; blockWrites: true; printErrors: false }
    // Both timers fire in the same animation frame. A stale asynchronous save
    // would feed the first color back into the adapter after the second edit.
    Timer {
        id: secondEdit
        interval: Config.readWriteDelay
        onTriggered: {
            editor.save("#386489");
            root.editedAt = Date.now();
            root.step = 2;
        }
    }
    Timer {
        interval: 25; running: true; repeat: true
        onTriggered: {
            if (!Config.ready) return;
            if (root.step === 0) {
                Config.readWriteDelay = 300;
                editor.role = "primary";
                editor.save("#785544");
                secondEdit.start();
                root.step++; return;
            }
            if (root.step === 1) return;
            if (root.step === 2) {
                if (Date.now() - root.editedAt < 750) return;
                disk.reload();
                const config = JSON.parse(disk.text());
                if (!Qt.colorEqual(Appearance.colors.colPrimary, "#386489") || config.appearance.palette.roleOverrides.primary !== "#386489") {
                    console.log("CHECK_FAIL previous write replaced the second palette edit"); Qt.quit(); return;
                }
                // A distinct writer updates a different role and the running shell must see it.
                config.appearance.palette.roleOverrides.secondary = "#8c596b";
                disk.setText(JSON.stringify(config));
                root.step++; return;
            }
            if (Qt.colorEqual(Appearance.colors.colSecondary, "#8c596b") && Qt.colorEqual(Appearance.colors.colPrimary, "#386489")) {
                console.log("DRIVER_PASS"); Qt.quit();
            }
        }
    }
    Timer { interval: 5500; running: true; onTriggered: { console.log("CHECK_FAIL timeout", root.step); Qt.quit(); } }
}''', initial_config={'appearance': {'animationSpeed': 0}})
        self.assertIn('DRIVER_PASS', output, output[-3500:])
        self.assertNotIn('CHECK_FAIL', output)
        self.pages.assert_clean(output)

    def test_shared_and_separate_layouts_keep_positions_and_private_content(self):
        screens = [dict(name='Left', x=0, y=0, width=1280, height=800, logicalDpi=96),
                   dict(name='Right', x=1280, y=0, width=1600, height=900, logicalDpi=96)]
        output = self.pages.run_driver(r'''
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services
ShellRoot {
    id: root
    Component.onCompleted: Quickshell.watchFiles = false
    property int step: 0
    property string pinned: ""
    property string rightUid: ""
    function check(ok, label) { if (!ok) { console.log('CHECK_FAIL',label); Qt.quit(); } return ok; }
    FileView { id: disk; path: Config.filePath; blockLoading: true }
    Timer {
        interval: 100; running: true; repeat: true
        onTriggered: {
            if (!Config.ready || !DesktopWidgets.personalLoaded) return;
            const s = DesktopWidgets, left = 'Left', right = 'Right';
            if (root.step === 0) {
                if (!root.check(s.sharedLayout, 'new desktop must start shared')) return;
                root.pinned = s.add('fileShelf', left, 34, 69);
                s.editLinks(root.pinned, 'add', ['file:///tmp/Common']);
                s.move(root.pinned, right, 205, 190, left);
                if (!root.check(s.allItems.length === 1 && s.itemsForScreen(left)[0].uid === root.pinned &&
                    s.itemsForScreen(right)[0].x === 205 && s.itemsForScreen('Future output')[0].screen === '*', 'one shared identity after moving')) return;
                const copy = s.duplicate(root.pinned, right);
                s.editLinks(copy, 'remove', ['file:///tmp/Common']);
                if (!root.check(s.itemsForScreen(left).length === 2 && s.personalFor(root.pinned).links.length === 1, 'duplicate has independent contents')) return;
                s.remove(copy);
                s.setSharedLayout(false, right);
                const l = s.itemsForScreen(left)[0], r = s.itemsForScreen(right)[0];
                if (!root.check(!s.sharedLayout && r && l && r.uid !== l.uid && l.uid !== root.pinned &&
                    s.personalFor(r.uid).links[0].label === 'Common' && l.x === r.x, 'first split retains both copies')) return;
                root.rightUid = r.uid;
                s.move(r.uid, right, 30, 70);
                s.editLinks(r.uid, 'rename', ['file:///tmp/Common'], 'Only on the right');
                s.remove(l.uid);
                s.setSharedLayout(true, right);
                if (!root.check(s.itemsForScreen(left)[0]?.uid === root.pinned && s.itemsForScreen(right)[0].x === 205 &&
                    s.personalFor(root.pinned).links[0].label === 'Common', 'shared layout failed to restore')) return;
                s.setSharedLayout(false, left);
                if (!root.check(!s.itemsForScreen(left).length && s.itemsForScreen(right)[0]?.x === 30 &&
                    s.personalFor(root.rightUid).links[0].label === 'Only on the right', 'separate layout lost edits')) return;
                s.setSharedLayout(true, left);
                const preset = Presets.readPreset(JSON.stringify({dockWidgets:{config:{background:{widgets:{sharedLayout:true,
                    sharedInstances:[{uid:'x',screen:'*',type:'fileShelf',options:{links:['secret']}}]}}}}}));
                if (!root.check(!JSON.stringify(preset).includes('secret'), 'export of shared private content')) return;
                root.step++;
            } else {
                disk.reload();
                const saved = JSON.parse(disk.text()).background?.widgets;
                if (!saved?.sharedLayout || !Array.isArray(saved.sharedInstances) || !Array.isArray(saved.instances)) return;
                if (!root.check(s.itemsFrom(saved, right)[0].uid === root.pinned && saved.instances[0].uid === root.rightUid &&
                    !JSON.stringify(saved).includes('/tmp/Common'), 'saved mode or privacy')) return;
                console.log('DRIVER_PASS'); Qt.quit();
            }
        }
    }
    Timer { interval: 7000; running: true; onTriggered: { console.log('CHECK_FAIL timeout',root.step); Qt.quit(); } }
}
''', screens=screens, initial_config={'background': {'widgets': {'clock': {'enable': False}}}})
        self.assertIn('DRIVER_PASS', output, output[-5000:])
        self.assertNotIn('CHECK_FAIL', output)
        self.pages.assert_clean(output)

    def test_classic_clocks_expose_the_wallpaper_around_their_face(self):
        output = self.pages.run_driver(r'''
import QtQuick
import QtTest
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.ii.background.widgets.clock
ShellRoot {
    TestCase { id: input; when: false }
    FloatingWindow {
        visible: true; implicitWidth: 350; implicitHeight: 350
        Rectangle {
            id: wallpaper; anchors.fill: parent; color: "#52bd97"
            ClockWidget {
                id: clock; x: 0; y: 0; fadeOnLoad: false; preview: true
                property int variant: 0
                configEntry: DesktopWidgets.optionsFor({type: "clock", uid: "legacy-clock", x: 0, y: 0,
                    placementStrategy: "free", options: variant === 0 ? {} : variant === 1 ? {style: "digital"}
                        : {style: "digital", appearance: {preset: "dock"}}})
            }
        }
    }
    Timer {
        interval: 450; running: true; repeat: true
        onTriggered: {
            if (!Config.ready || !clock.visible) return;
            const image = input.grabImage(wallpaper);
            const wallpaperShows = Qt.colorEqual(image.pixel(12, 35), wallpaper.color);
            if (wallpaperShows !== (clock.variant !== 2)
                    || (clock.variant === 0 && Qt.colorEqual(image.pixel(clock.width/2, clock.height/2), wallpaper.color))
                    || (clock.variant === 1 && !clock.needsColText)) {
                console.log("CHECK_FAIL background for clock variant", clock.variant); Qt.quit(); return;
            }
            if (clock.variant < 2) clock.variant++;
            else { console.log("DRIVER_PASS"); Qt.quit(); }
        }
    }
}
''')
        self.assertIn('DRIVER_PASS', output, output[-5000:])
        self.pages.assert_clean(output)

    def test_numeric_dial_has_a_painted_face_and_separate_readout(self):
        output = self.pages.run_driver(r'''
import QtQuick
import QtTest
import Quickshell
import qs.modules.common
import qs.modules.ii.background.widgets.clock
ShellRoot {
    Component.onCompleted: Quickshell.watchFiles = false
    TestCase { id: input; when: false }
    FloatingWindow {
        visible: true; implicitWidth: 250; implicitHeight: 250
        Rectangle { anchors.fill: parent; color: '#ecac76' }
        CookieClock {
            id: dial; anchors.centerIn: parent; desktopDial: true; preview: true
            colBackground: '#30201c'; colOnBackground: '#eaddd8'; colBackgroundInfo: '#f5e5dd'
            options: ({sides:12, dialNumberStyle:'numbers', dateStyle:'border', timeIndicators:true,
                hourMarks:false, hourHandStyle:'classic', minuteHandStyle:'classic', secondHandStyle:'hide', useSineCookie:false})
        }
    }
    Timer {
        interval: 600; running: true; repeat: true
        onTriggered: {
            if (!Config.ready) return;
            const face = input.findChild(dial, 'cookieDialFace');
            if (!face?.item || !face.visible || !dial.compactReadout) { console.log('CHECK_FAIL dial face or readout'); Qt.quit(); return; }
            const img = input.grabImage(dial);
            let filled = 0, samples = 0;
            for (let x = 55; x <= 175; x += 8) for (let y = 55; y <= 175; y += 8) {
                samples++; if (Qt.colorEqual(img.pixel(x,y), dial.colBackground)) filled++;
            }
            console.log(filled / samples > 0.6 ? 'DRIVER_PASS' : 'CHECK_FAIL transparent dial', filled, samples);
            Qt.quit();
        }
    }
}
''')
        self.assertIn('DRIVER_PASS', output, output[-5000:])
        self.pages.assert_clean(output)
