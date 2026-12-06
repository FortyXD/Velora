"""Render app-library icons when the running shell's theme lookup misses installed apps."""
import base64
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

import test_connectivity_qml as qml


@unittest.skipUnless(qml.QT_TEST_RUNNER, 'needs Qt Quick Test')
class AppLibraryIconTests(unittest.TestCase):
    def test_theme_xdg_and_desktop_file_icons(self):
        with tempfile.TemporaryDirectory() as work:
            root = Path(work)
            data = root / 'data'
            svg = '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64"><circle cx="32" cy="32" r="30" fill="red"/></svg>'
            for file in ('icons/hicolor/scalable/apps/velora-test.svg', 'pixmaps/velora-pixmap.svg', 'absolute #icon.svg'):
                path = data / file
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(svg)
            (root / 'theme.svg').write_text(svg)
            (root / 'generic.svg').write_text(svg)
            png = data / 'icons/hicolor/64x64/apps/velora-raster.png'
            png.parent.mkdir(parents=True)
            png.write_bytes(base64.b64decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a0yMAAAAASUVORK5CYII='))
            (root / 'AppIcon.qml').write_text(qml.production('modules/ii/appLibrary/AppIcon.qml'))
            (root / 'Singleton.qml').write_text('import QtQuick\nQtObject {}')
            (root / 'FileUtils.qml').write_text(qml.production('modules/common/functions/FileUtils.qml'))
            (root / 'qmldir').write_text('singleton FileUtils 1.0 FileUtils.qml\n')
            qml.write_singletons(root, {'Quickshell': '''
                function iconPath(name, check) {
                    if (name === "velora-themed") return Qt.resolvedUrl("theme.svg").toString();
                    if (name === "application-x-executable") return Qt.resolvedUrl("generic.svg").toString();
                    return "";
                }'''})
            fixture = root / 'tst_icons.qml'
            fixture.write_text('''import QtQuick
import QtTest
TestCase {
    when: windowShown
    AppIcon { id: tile; icon: "" }
    function checkIcon(name, path) {
        tile.icon = name;
        tryCompare(tile, "source", Qt.resolvedUrl(path));
        tryCompare(tile, "status", Image.Ready);
    }
    function test_icons() {
        checkIcon("velora-themed", "theme.svg");
        checkIcon("velora-test", "data/icons/hicolor/scalable/apps/velora-test.svg");
        checkIcon("velora-raster", "data/icons/hicolor/64x64/apps/velora-raster.png");
        checkIcon("velora-pixmap.svg", "data/pixmaps/velora-pixmap.svg");
        const absolute = Qt.resolvedUrl("data/absolute%20%23icon.svg").toString();
        checkIcon(decodeURIComponent(absolute.substring(7)), absolute);
        checkIcon(absolute, absolute);
        checkIcon("velora-uninstalled", "generic.svg");
        checkIcon("", "generic.svg");
        tile.desktopId = "velora-test";
        checkIcon(absolute + ".missing", "data/icons/hicolor/scalable/apps/velora-test.svg");
    }
}
''')
            result = subprocess.run([qml.QT_TEST_RUNNER, '-input', str(fixture), '-o', '-,txt'],
                                    env={**os.environ, 'XDG_DATA_HOME': str(data), 'XDG_RUNTIME_DIR': work,
                                         'QT_QPA_PLATFORM': 'offscreen', 'QT_QPA_PLATFORMTHEME': 'generic',
                                         'QT_QUICK_BACKEND': 'software'}, capture_output=True, text=True, timeout=20)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
