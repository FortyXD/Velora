"""Capture policy and window-close lifecycle, without a compositor or real windows."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
try:
    from PIL import Image
except ImportError:
    Image = None

from test_connectivity_qml import production, write_common, write_singletons, QT_TEST_RUNNER, PROJECT


@unittest.skipUnless(QT_TEST_RUNNER and Image, 'Qt Quick Test and Pillow are required')
class WindowThumbnailTests(unittest.TestCase):
    def test_capture_policy_and_close_lifecycle(self):
        with tempfile.TemporaryDirectory(prefix='velora-thumbnails-') as directory:
            root = Path(directory)
            write_common(root)
            Image.new('RGB', (280, 140), 'red').save(root / 'frame-red.png')
            Image.new('RGB', (280, 140), 'blue').save(root / 'frame-blue.png')
            Image.new('RGB', (1024, 576), 'red').save(root / 'frame-large.png')
            stripes = Image.new('RGB', (720, 405), 'white')
            for x in range(0, stripes.width, 6):
                stripes.paste('black', (x, 0, x + 3, stripes.height))
            stripes.save(root / 'frame-detail.png')
            write_singletons(root, {
                'Quickshell': 'property var screens: [{devicePixelRatio: 1}]; function iconPath(name, fallback) { return ""; } function shellPath(path) { return "/shell/" + path; }',
                'Appearance': 'property var colors: ({colLayer1:"#222222"})',
                'GlobalStates': 'property bool screenLocked: false',
                'HyprlandData': 'property string identifier: ""; function clientForToplevel(toplevel) { return {stableId: toplevel?.windowId || identifier, size: toplevel?.windowSize}; }',
                'ToplevelManager': 'property var activeToplevel: null; property QtObject toplevels: QtObject { property var values: [] }',
            })
            (root / 'StdioCollector.qml').write_text('import QtQuick\nQtObject { property string text; signal streamFinished() }')
            (root / 'WindowPreviewPolicy.qml').write_text(production('services/WindowPreviewPolicy.qml'))
            (root / 'WindowPreviews.qml').write_text(production('services/WindowPreviews.qml'))
            (root / 'WindowPreviewPreloader.qml').write_text(production('services/WindowPreviewPreloader.qml',
                [('Scope {', 'Singleton {')]))
            with (root / 'qmldir').open('a') as stream:
                stream.write('singleton WindowPreviewPolicy 1.0 WindowPreviewPolicy.qml\n')
                stream.write('singleton WindowPreviews 1.0 WindowPreviews.qml\n')
            (root / 'WindowThumbnail.qml').write_text(production('modules/common/widgets/WindowThumbnail.qml'))
            (root / 'WindowPreviewPool.qml').write_text(production('modules/common/widgets/WindowPreviewPool.qml'))
            (root / 'ScreencopyView.qml').write_text('''import QtQuick
Item {
    objectName: "captureBackend"
    property var captureSource: null
    property bool live: false
    property bool paintCursor: false
    property size constraintSize: Qt.size(0, 0)
    readonly property size sourceSize: Qt.size(1920, 1080)
    readonly property bool hasContent: !!captureSource
    property int requests: 0
    implicitWidth: 160; implicitHeight: 90
    onCaptureSourceChanged: { if (captureSource) requests++; }
    function captureFrame() { if (captureSource) requests++; }
}
''')
            shutil.copy2(PROJECT / 'tests/qml/tst_window_thumbnails.qml', root)
            result = subprocess.run([QT_TEST_RUNNER, '-input', str(root / 'tst_window_thumbnails.qml'), '-o', '-,txt'],
                env={**os.environ, 'QT_QPA_PLATFORM': 'offscreen', 'QT_QPA_PLATFORMTHEME': 'generic', 'QT_QUICK_BACKEND': 'software'},
                capture_output=True, text=True, timeout=30)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertNotIn('ReferenceError', result.stdout + result.stderr)
            self.assertNotIn('TypeError', result.stdout + result.stderr)
            # The native renderer scales grabs by the actual screen DPR.
            with Image.open(root / 'native-size.png') as frame:
                self.assertEqual(frame.size, (720, 405))
            result = subprocess.run([QT_TEST_RUNNER, '-input', str(root / 'tst_window_thumbnails.qml'),
                'WindowThumbnails::test_resident_native_grab_has_a_physical_pixel_limit',
                'WindowThumbnails::test_bar_dock_and_switcher_share_first_frame_detail'],
                env={**os.environ, 'QT_QPA_PLATFORM': 'offscreen', 'QT_QPA_PLATFORMTHEME': 'generic',
                     'QT_QUICK_BACKEND': 'software', 'QT_SCALE_FACTOR': '2'},
                capture_output=True, text=True, timeout=15)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            with Image.open(root / 'native-size.png') as frame:
                self.assertEqual(frame.size, (720, 404))
