"""Free windows (hyprland/modes/floating.lua) and the mode switch, run against a stand-in for Hyprland."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
import test_connectivity_qml as qml
import test_connectivity_pages as pages

PROJECT = Path(__file__).resolve().parents[1]
HYPR = PROJECT / 'dots/.config/hypr'
LUA = shutil.which('lua5.4') or shutil.which('lua')


@unittest.skipUnless(LUA, 'Lua 5.4 is not installed')
class WindowModeTests(unittest.TestCase):
    def lua(self, script=None, env=None, code=None):
        command = [LUA, '-e', f'package.path="{HYPR}/?.lua;"..package.path']
        command += ['-e', code] if code else [script]
        return subprocess.run(command, env={**os.environ, **(env or {})}, capture_output=True, text=True, timeout=20)

    def test_free_windows_snap_minimize_and_remember(self):
        with tempfile.TemporaryDirectory(prefix='velora-free-') as state:
            result = self.lua(str(PROJECT / 'tests/lua/floating_spec.lua'), {'VELORA_TEST_STATE': state})
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_gestures_keep_the_old_ones_and_follow_overrides(self):
        with tempfile.TemporaryDirectory(prefix='velora-gestures-') as runtime:
            result = self.lua(str(PROJECT / 'tests/lua/gestures_spec.lua'), {'VELORA_TEST_STATE': runtime})
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_mode_comes_from_the_settings_file(self):
        with tempfile.TemporaryDirectory(prefix='velora-mode-') as config:
            custom = Path(config) / 'hypr/custom'
            custom.mkdir(parents=True)
            probe = 'print(require("hyprland.window_mode").current())'
            self.assertEqual(self.lua(env={'XDG_CONFIG_HOME': config}, code=probe).stdout.strip(), 'tiling')
            (custom / 'shell_settings.json').write_text(json.dumps({'general:layout': 'dwindle', 'shell:windowMode': 'floating'}, indent=4))
            self.assertEqual(self.lua(env={'XDG_CONFIG_HOME': config}, code=probe).stdout.strip(), 'floating')
            (custom / 'shell_settings.json').write_text(json.dumps({'shell:windowMode': 'canvas'}))
            self.assertEqual(self.lua(env={'XDG_CONFIG_HOME': config}, code=probe).stdout.strip(), 'canvas')
            (custom / 'shell_settings.json').write_text(json.dumps({'shell:windowMode': 'tiling'}))
            self.assertEqual(self.lua(env={'XDG_CONFIG_HOME': config}, code=probe).stdout.strip(), 'tiling')

    def test_only_the_matching_window_plugin_is_loaded(self):
        probe = '''
            hl = { version = function() return os.getenv("TEST_VERSION") end,
                   config = function() end, on = function() end, plugin = { load = print } }
            package.loaded["hyprland.window_actions"] = { setup = function() end }
            package.loaded["hyprland.modes.floating"] = true
            local mode = require("hyprland.window_mode")
            mode.current = function() return "floating" end
            mode.load()
        '''
        with tempfile.TemporaryDirectory() as data:
            root = Path(data) / 'velora/hypr'
            root.mkdir(parents=True)
            legacy = root / 'libvelora-windows.so'
            legacy.touch()
            for version, expected in [('0.57.0', str(legacy)), ('0.57.2', '')]:
                result = self.lua(code=probe, env={'XDG_DATA_HOME': data, 'TEST_VERSION': version})
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout.strip(), expected)
            matching = root / '0.57.2' / legacy.name
            matching.parent.mkdir()
            matching.touch()
            result = self.lua(code=probe, env={'XDG_DATA_HOME': data, 'TEST_VERSION': '0.57.2'})
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout.strip(), str(matching))


@unittest.skipUnless(qml.QT_TEST_RUNNER, 'Qt 6 Quick Test is not installed')
class GestureMotionTests(unittest.TestCase):
    def test_snap_highlight_motion(self):
        with tempfile.TemporaryDirectory(prefix='velora-snap-motion-') as directory:
            root = Path(directory)
            qml.write_singletons(root, {
                'Appearance': 'property bool animate: true; property var colors: ({colPrimary: "#83b8ff"}); '
                              'property var rounding: ({windowRounding: 12}); function scaledDuration(ms) { return animate ? ms : 0; }',
                'ColorUtils': 'function transparentize(color, amount) { return Qt.rgba(0.5, 0.7, 1, 1 - amount); }',
            })
            (root / 'WindowSnapHighlight.qml').write_text(qml.production('modules/common/panels/WindowSnapHighlight.qml'))
            qml.ConnectivityQmlTests().run_tests(root, 'tst_window_snap_highlight.qml')

    def test_interactive_panels(self):
        with tempfile.TemporaryDirectory(prefix='velora-gesture-motion-') as directory:
            root = Path(directory)
            qml.write_common(root)
            qml.write_singletons(root, {
                'Appearance': 'property bool animate: true; readonly property real animationSpeed: animate ? 1 : 0; '
                              'function scaledDuration(ms) { return animate ? Math.round(ms) : 0; }',
                'Hyprland': 'signal rawEvent(var event); signal focusedWorkspaceChanged(); '
                            'property var commands: []; function dispatch(command) { commands = commands.concat([command]); }',
                'GlobalStates': 'property bool overviewOpen: false; property bool appLibraryOpen: false',
                'FreeWindows': 'property int calls: 0; function showDesktop() { calls++; }',
            })
            shutil.copyfile(PROJECT / 'tests/qml/ElapsedTimer.qml', root / 'ElapsedTimer.qml')
            (root / 'FrameMotion.qml').write_text(qml.production('modules/common/FrameMotion.qml'))
            (root / 'GestureReveal.qml').write_text(qml.production('services/GestureReveal.qml'))
            (root / 'TouchpadGestures.qml').write_text(qml.production('services/TouchpadGestures.qml'))
            with (root / 'qmldir').open('a') as stream:
                stream.write('singleton TouchpadGestures 1.0 TouchpadGestures.qml\n')
            qml.ConnectivityQmlTests().run_tests(root, 'tst_touchpad_gestures.qml')


@unittest.skipUnless(pages.QS and pages.CARGO and pages.DBUS, 'needs the isolated Quickshell runtime')
class DesktopChooserTests(unittest.TestCase):
    def test_settings_follow_the_selected_window_behavior(self):
        pages.SettingsPagesTests.setUpClass()
        driver = (PROJECT / 'tests/qml/WindowSettingsFixture.qml').read_text()
        hyprctl = """case "$1" in
repl) if test -e "$XDG_RUNTIME_DIR/without-window-plugin"; then echo false false false
      elif grep -Eq '"shell:windowMode"[[:space:]]*:[[:space:]]*"canvas"' "$XDG_CONFIG_HOME/hypr/custom/shell_settings.json"; then echo true true true
      else echo true true false; fi ;;
--batch) python3 - "$2" <<'PY'
import json, os, sys
from pathlib import Path
path = Path(os.environ['XDG_CONFIG_HOME']) / 'hypr/custom/shell_settings.json'
values = json.loads(path.read_text()) if path.exists() else {}
for request in sys.argv[1].split(';'):
    key = request.removeprefix('j/getoption ')
    if key in values:
        value = values[key]
        kind = {str: 'str', bool: 'bool', int: 'int', float: 'float'}[type(value)]
        print(json.dumps({'option': key, kind: value}))
PY
esac"""
        output = pages.SettingsPagesTests().run_driver(driver, tool_stubs={
            'hyprctl': hyprctl,
            'qs': 'shift 2\nexec /usr/bin/qs -p "$XDG_RUNTIME_DIR/../shell/shell.qml" "$@"',
        })
        self.assertIn('DRIVER_PASS', output, output[-6000:])
        self.assertNotRegex(output, r'CHECK_FAIL|TypeError|ReferenceError|Binding loop|Cannot assign|Unable to assign')

    def test_windows_and_desktop_destinations(self):
        pages.SettingsPagesTests.setUpClass()
        driver = (PROJECT / 'tests/qml/TaskViewChooserFixture.qml').read_text()
        output = pages.SettingsPagesTests().run_driver(driver, service_overrides={
            'HyprlandData.qml': '''pragma Singleton
import Quickshell
Singleton {
    property var workspaceIds: [1, 2, 4]
    property var windowByAddress: ({ "0xabc": { workspace: {id: 2} } })
    function clientForToplevel(item) { return null; }
    function toplevelsForWorkspace(id) { return []; }
}''',
            'TouchpadGestures.qml': '''pragma Singleton
import QtQuick
import Quickshell
Singleton {
    property QtObject overview: QtObject { property real progress: 1 }
    property string command: ""
    function leaveOverview(value) { command = value; }
}''',
        })
        self.assertIn('DRIVER_PASS', output, output[-4000:])
        issues = [line for line in output.splitlines() if 'CHECK_FAIL' in line or
                  ('TaskView' in line and pages.PROBLEMS.search(line))]
        self.assertEqual(issues, [])


if __name__ == '__main__':
    unittest.main()
