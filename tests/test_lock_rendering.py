"""Real clock/button components; no session lock, IPC or power actions."""
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

PROJECT = Path(__file__).resolve().parents[1]
MODULES = PROJECT / 'dots/.config/quickshell/ii/modules'
RUNNER = shutil.which('qmltestrunner6') or next((str(p) for p in (
    Path('/usr/lib/qt6/bin/qmltestrunner'), Path('/usr/lib64/qt6/bin/qmltestrunner')
) if p.is_file()), None)


def fixture(root):
    shutil.copytree(MODULES / 'common/widgets/shapes', root / 'shapes',
                    ignore=shutil.ignore_patterns('.git'))
    for name, folder in {
        'StyledText': 'common/widgets', 'MaterialSymbol': 'common/widgets',
        'ClockText': 'ii/background/widgets/clock', 'DigitalClock': 'ii/background/widgets/clock',
        'LockClock': 'ii/lock', 'SessionActionButton': 'ii/sessionScreen',
        'SessionActionShape': 'ii/sessionScreen', 'SessionActionSymbol': 'ii/sessionScreen',
    }.items():
        source = (MODULES / folder / f'{name}.qml').read_text()
        source = re.sub(r'^import qs[^\n]*\n', '', source, flags=re.M)
        source = source.replace('../../common/widgets/shapes/', 'shapes/')
        (root / f'{name}.qml').write_text('import "theme"\n' + source)
    shutil.copytree(MODULES.parent / 'assets/fonts', root / 'fonts')
    source = (root / 'SessionActionSymbol.qml').read_text()
    (root / 'SessionActionSymbol.qml').write_text(source.replace('../../../assets/fonts/', 'fonts/'))
    # Inactive alternative only: these tests use the actual digital clock.
    (root / 'CookieClock.qml').write_text('import QtQuick\nItem {}\n')
    theme = root / 'theme'
    theme.mkdir()
    bodies = {
        'Appearance': '''
    property real animationSpeed: 1
    function scaledDuration(ms) { return animationSpeed > 0 ? Math.round(ms / animationSpeed) : 0; }
    property QtObject fast: QtObject {
        property int duration: scaledDuration(100)
        property int type: Easing.Linear
        property var bezierCurve: [0,0,1,1,1,1]
        property Component colorAnimation: ColorAnimation { duration: scaledDuration(100) }
    }
    property var animation: ({elementMoveFast: fast})
    property var animationCurves: ({expressiveFastSpatialDuration: 200, expressiveFastSpatial: [0.42,1.67,0.21,0.90,1,1]})
    property var font: ({family: {main: "Google Sans Flex", numbers: "Google Sans Flex",
        expressive: "Space Grotesk", iconMaterial: "Material Symbols Rounded"},
        pixelSize: {small: 15, normal: 16, large: 17, huge: 22}, variableAxes: {main: {}}})
    property var rounding: ({small: 8})
    property var colors: ({colPrimary: "#ffdbb5", colOnPrimary: "#4d2900",
        colSecondaryContainer: "#ccc0ad", colOnSecondaryContainer: "#4d2900",
        colOnLayer0: "#eee0d2", colSubtext: "#ccc0ad", colShadow: "#77000000"})
    property var m3colors: ({m3onBackground: "#eee0d2", m3primary: "#ffdbb5"})''',
        'Config': '''property var options: ({lock: {showLockedText: true}, background: {widgets: {clock: {
            styleLocked: "digital", digital: {vertical: false, animateChange: false, showDate: true,
            font: {size: 107, family: "Google Sans Flex", weight: 350, width: 100, roundness: 0}},
            quote: {enable: false, text: ""}}}}})''',
        'DateTime': 'property string time: "12:48"; property string longDate: "Thursday, December 3"',
        'Translation': 'function tr(text) { return text === "Locked" ? "Заблокировано" : text; }',
    }
    for name, body in bodies.items():
        (theme / f'{name}.qml').write_text(f'pragma Singleton\nimport QtQuick\nQtObject {{ {body} }}\n')
    (theme / 'qmldir').write_text(''.join(f'singleton {name} 1.0 {name}.qml\n' for name in bodies))


class LockRenderingTests(unittest.TestCase):
    @unittest.skipUnless(RUNNER, 'Qt Quick Test is not installed')
    def test_rendering_and_event_driven_motion(self):
        with tempfile.TemporaryDirectory(prefix='velora-lock-rendering-') as directory:
            root = Path(directory)
            fixture(root)
            for name in ('tst_lockrendering.qml', 'tst_sessionsymbols.qml'):
                shutil.copy2(PROJECT / 'tests/qml' / name, root)
            for scale in ('1', '1.25', '1.666667', '2'):
                with self.subTest(scale=scale):
                    result = subprocess.run([RUNNER, '-input', str(root), '-o', '-,txt'],
                        env={**os.environ, 'QT_QPA_PLATFORM': 'offscreen',
                             'QT_QPA_PLATFORMTHEME': 'generic', 'QT_QUICK_BACKEND': 'software',
                             'QT_SCALE_FACTOR': scale}, capture_output=True, text=True, timeout=30)
                    output = result.stdout + result.stderr
                    self.assertEqual(result.returncode, 0, output)
                    self.assertNotIn('QWARN', output)

    def test_original_entrance_is_preserved(self):
        source = (MODULES / 'ii/sessionScreen/SessionScreen.qml').read_text()
        rise = source.split('component Rise: Item {', 1)[1].split('\n    Loader {', 1)[0]
        self.assertIn('scale: rise.appeared ? 1 : 0.9', rise)
        self.assertIn('Behavior on scale', rise)


if __name__ == '__main__':
    unittest.main()
