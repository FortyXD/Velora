"""Compare every baked menu state with Qt's native raster reference on the GPU."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

from test_lock_rendering import fixture

PROJECT = Path(__file__).resolve().parents[1]
ICONS = ('lock', 'dark_mode', 'logout', 'restart_alt', 'power_settings_new')


class SessionSymbolPixelsTests(unittest.TestCase):
    def test_all_states_match_native_geometry(self):
        from PIL import Image
        if not all(shutil.which(tool) for tool in ('g++', 'pkg-config')):
            self.skipTest('Qt development tools unavailable')
        flags = subprocess.run(['pkg-config', '--cflags', '--libs', 'Qt6Quick', 'Qt6Gui'],
                               capture_output=True, text=True, timeout=10)
        if flags.returncode:
            self.skipTest('Qt Quick development libraries unavailable')
        # The OpenGL scene graph needs a display on GLX builds, even with Qt's offscreen QPA.
        xvfb = shutil.which('xvfb-run')
        if not xvfb and not os.environ.get('DISPLAY'):
            self.skipTest('requires Xvfb or an X display for the OpenGL scene graph')
        virtual_display = [xvfb, '-a', '-s', '-screen 0 1440x1500x24 -nolisten tcp'] if xvfb else []
        with tempfile.TemporaryDirectory(prefix='velora-symbol-pixels-') as directory:
            root = Path(directory)
            fixture(root)
            render = root / 'render'
            subprocess.run(['g++', '-fPIC', str(PROJECT / 'tests/qml/alignment_render.cpp'),
                            '-o', str(render), *flags.stdout.split()], check=True, timeout=60)
            for scale in (1, 1.08, 0.92):
                # Magnified geometry is compared untransformed: transforming the native
                # raster itself introduces pixel stair-steps and is not a valid golden.
                for size in ((40, 100) if scale == 1 else (40,)):
                    cells = []
                    for step in range(11):
                        for column, icon in enumerate(ICONS):
                            for native in (False, True):
                                x = (column + (5 if native else 0)) * 120
                                renderer = 'renderType: Text.NativeRendering;' if native else ''
                                cells.append(f'''Item {{ x:{x}; y:{step * 120}; width:120; height:120
                                    SessionActionSymbol {{ anchors.centerIn:parent; text:"{icon}";
                                        iconSize:{size}; fill:{step / 10}; scale:{scale}; color:"white"; {renderer} }} }}''')
                    qml = root / 'grid.qml'
                    qml.write_text('import QtQuick\nRectangle { width:1200; height:1320; color:"black"\n'
                                   + '\n'.join(cells) + '\n}\n')
                    image_path = root / 'pixels.png'
                    result = subprocess.run([*virtual_display, str(render), str(qml), str(image_path)],
                        env={**os.environ, 'QT_QPA_PLATFORM': 'xcb' if xvfb else 'offscreen',
                             'QT_QPA_PLATFORMTHEME': 'generic', 'QT_QUICK_BACKEND': 'rhi',
                             'QSG_RHI_BACKEND': 'opengl', 'QT_SCALE_FACTOR': '1'},
                        capture_output=True, text=True, timeout=15)
                    self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                    self.assertNotIn('Error', result.stderr)
                    image = Image.open(image_path).convert('L')
                    for step in range(11):
                        for column, icon in enumerate(ICONS):
                            with self.subTest(icon=icon, step=step, scale=scale, size=size):
                                a = image.crop((column * 120, step * 120, (column + 1) * 120, (step + 1) * 120))
                                b = image.crop((600 + column * 120, step * 120, 600 + (column + 1) * 120, (step + 1) * 120))
                                self.assertIsNotNone(a.getbbox())
                                pa = list(a.get_flattened_data() if hasattr(a, 'get_flattened_data') else a.getdata())
                                pb = list(b.get_flattened_data() if hasattr(b, 'get_flattened_data') else b.getdata())
                                # Permit different edge AA, not missing fill, spurs or internal seams.
                                delta = [abs(x - y) for x, y in zip(pa, pb)]
                                self.assertLess(sum(delta) / len(delta), 3)
                                self.assertLess(sum(value > 64 for value in delta), 160)


if __name__ == '__main__':
    unittest.main()
