"""Exercise production wallpaper decode sizing with real raster and vector files."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

PROJECT = Path(__file__).resolve().parents[1]
WIDGETS = PROJECT / 'dots/.config/quickshell/ii/modules/common/widgets'
RUNNER = shutil.which('qmltestrunner6') or next((str(p) for p in (
    Path('/usr/lib/qt6/bin/qmltestrunner'), Path('/usr/lib64/qt6/bin/qmltestrunner')
) if p.is_file()), None)


class WallpaperDecodeTests(unittest.TestCase):
    @unittest.skipUnless(RUNNER, 'Qt Quick Test unavailable')
    def test_decode_limits_and_reactivity(self):
        from PIL import Image
        with tempfile.TemporaryDirectory(prefix='velora-wallpaper-decode-') as directory:
            root = Path(directory)
            for name in ('WallpaperFader.qml', 'WallpaperGeometry.qml'):
                shutil.copy2(WIDGETS / name, root)
            # Real decodes, rather than metadata-only or solid SVG substitutes.
            for name, size in [('small', (256, 144)), ('large', (800, 600))]:
                image = Image.new('RGB', size)
                image.putdata([(x % 256, y % 256, (x + y) % 256)
                               for y in range(size[1]) for x in range(size[0])])
                image.save(root / f'{name}.png')
            (root / 'vector.svg').write_text(
                '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16">'
                '<circle cx="8" cy="8" r="7" fill="red"/></svg>')
            shutil.copy2(PROJECT / 'tests/qml/tst_wallpaperdecode.qml', root)
            result = subprocess.run([RUNNER, '-input', str(root), '-o', '-,txt'],
                env={**os.environ, 'QT_QPA_PLATFORM': 'offscreen', 'QT_QPA_PLATFORMTHEME': 'generic',
                     'QT_QUICK_BACKEND': 'software', 'QT_SCALE_FACTOR': '1'},
                capture_output=True, text=True, timeout=30)
            output = result.stdout + result.stderr
            self.assertEqual(result.returncode, 0, output)
            self.assertNotIn('QWARN', output)


if __name__ == '__main__':
    unittest.main()
