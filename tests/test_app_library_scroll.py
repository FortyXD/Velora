"""Send native Qt wheel events over a clickable tile in the app library's horizontal pager."""
import os
from pathlib import Path
import shutil
import tempfile
import unittest
from unittest.mock import patch

import test_connectivity_qml as qml

try:
    from PyQt6.QtCore import QPoint, QPointF, Qt, QUrl
    from PyQt6.QtGui import QGuiApplication, QInputDevice, QPointingDevice, QWheelEvent
    from PyQt6.QtQuick import QQuickView
    from PyQt6.QtTest import QTest
except ImportError:
    QQuickView = None


@unittest.skipUnless(QQuickView, 'needs Qt Quick and PyQt6')
class AppLibraryScrollTests(unittest.TestCase):
    def test_wheel_and_two_finger_paging_over_tiles(self):
        with tempfile.TemporaryDirectory() as work, patch.dict(os.environ, {
            'XDG_RUNTIME_DIR': work, 'QT_QUICK_BACKEND': 'software', 'QML_DISABLE_DISK_CACHE': '1',
        }):
            app = QGuiApplication(['library-test', '-platform', 'offscreen', '-platformtheme', 'generic'])
            (Path(work) / 'PageScrollArea.qml').write_text(qml.production('modules/ii/appLibrary/PageScrollArea.qml'))
            (Path(work) / 'FrameMotion.qml').write_text(qml.production('modules/common/FrameMotion.qml'))
            shutil.copyfile(Path(__file__).parent / 'qml/ElapsedTimer.qml', Path(work) / 'ElapsedTimer.qml')
            fixture = Path(work) / 'fixture.qml'
            fixture.write_text('''import QtQuick
Item {
    id: root
    width: 400; height: 300
    property alias page: pager.currentPage
    property alias offset: pages.contentX
    property alias target: pager.destination
    property alias duration: pager.settleDuration
    property int clicks: 0
    ListView {
        id: pages; anchors.fill: parent; anchors.margins: 35; orientation: ListView.Horizontal
        snapMode: ListView.SnapOneItem; interactive: !pager.tracking; currentIndex: -1; model: 6; clip: true
        delegate: MouseArea { width: pages.width; height: pages.height; onClicked: root.clicks++ }
    }
    PageScrollArea { id: pager; anchors.fill: parent; view: pages; settleDuration: 0 }
}
''')
            view = QQuickView()
            view.setSource(QUrl.fromLocalFile(str(fixture)))
            self.assertFalse(view.errors(), [error.toString() for error in view.errors()])
            view.show()
            app.processEvents()
            pad = QPointingDevice('pad', 12345, QInputDevice.DeviceType.TouchPad, QPointingDevice.PointerType.Finger,
                                  QInputDevice.Capability.Position | QInputDevice.Capability.PixelScroll, 4, 0)
            phases = Qt.ScrollPhase
            tile = QPoint(155, 110)

            def wheel(phase, pixel=(0, 0), angle=(0, 0), *, mouse=False, position=tile):
                event = QWheelEvent(QPointF(position), QPointF(view.mapToGlobal(position)), QPoint(*pixel), QPoint(*angle),
                                    Qt.MouseButton.NoButton, Qt.KeyboardModifier.NoModifier, phase, False,
                                    Qt.MouseEventSource.MouseEventNotSynthesized if mouse else Qt.MouseEventSource.MouseEventSynthesizedBySystem,
                                    QPointingDevice.primaryPointingDevice() if mouse else pad)
                app.sendEvent(view, event)
                app.processEvents()
                return view.rootObject().property('page')

            def offset():
                return view.rootObject().property('offset')

            # Both axes work over a tile. The grid moves before release, including a reversal.
            self.assertEqual(wheel(phases.ScrollBegin), 0)
            wheel(phases.ScrollUpdate, (2, -12), (24, -144))
            first = offset()
            self.assertGreater(first, 0)
            wheel(phases.ScrollUpdate, (3, -18), (36, -216))
            second = offset()
            self.assertGreater(second, first)
            wheel(phases.ScrollUpdate, (9, 6), (108, 72))
            self.assertLess(offset(), second)
            self.assertEqual(wheel(phases.ScrollEnd), 0)
            self.assertEqual(offset(), 0)

            wheel(phases.ScrollBegin)
            wheel(phases.ScrollUpdate, (0, -40))
            QTest.qWait(260)  # Pausing with fingers down doesn't finish a phased scroll.
            partial = offset()
            self.assertGreater(partial, 0)
            self.assertLess(partial, 100)
            wheel(phases.ScrollUpdate, (0, -32))
            self.assertGreater(offset(), partial)
            self.assertEqual(wheel(phases.ScrollMomentum, (0, -80)), 1)
            self.assertEqual(wheel(phases.ScrollEnd), 1)
            self.assertEqual(offset(), 330)

            wheel(phases.ScrollBegin)
            wheel(phases.ScrollUpdate, (60, 2))
            self.assertLess(offset(), 330)
            self.assertEqual(wheel(phases.ScrollEnd), 0)

            # A single long motion can cross multiple pages; a detented wheel stays discrete.
            wheel(phases.ScrollBegin)
            wheel(phases.ScrollUpdate, (0, -260))
            wheel(phases.ScrollUpdate, (0, -280))
            self.assertEqual(wheel(phases.ScrollEnd), 2)
            self.assertEqual(wheel(phases.NoScrollPhase, angle=(0, -60), mouse=True), 2)
            self.assertEqual(wheel(phases.NoScrollPhase, angle=(0, -60), mouse=True), 3)
            self.assertEqual(wheel(phases.NoScrollPhase, (0, -10), (0, -120), mouse=True, position=QPoint(6, 6)), 4)

            # Some drivers omit phases or report only angle deltas.
            wheel(phases.NoScrollPhase, (0, -44))
            self.assertGreater(offset(), 4 * 330)
            QTest.qWait(200)
            self.assertEqual(offset(), 5 * 330)
            wheel(phases.ScrollBegin)
            wheel(phases.ScrollUpdate, angle=(0, 360))
            self.assertLess(offset(), 5 * 330)
            self.assertEqual(wheel(phases.ScrollEnd), 4)

            # A seat can identify an unphased, high-resolution touchpad as a mouse.
            wheel(phases.NoScrollPhase, (0, 8), (0, 96), mouse=True)
            self.assertLess(offset(), 4 * 330)
            wheel(phases.NoScrollPhase, (0, -8), (0, -96), mouse=True)
            QTest.qWait(170)
            self.assertEqual(offset(), 4 * 330)

            # Pick up a settling page from its visible position and reverse it.
            view.rootObject().setProperty('duration', 220)
            wheel(phases.ScrollBegin)
            wheel(phases.ScrollUpdate, (0, -120))
            QTest.qWait(30)
            wheel(phases.ScrollEnd)
            QTest.qWait(40)
            caught = offset()
            self.assertGreater(caught, 4 * 330)
            self.assertLess(caught, 5 * 330)
            wheel(phases.ScrollBegin)
            self.assertAlmostEqual(offset(), caught, delta=2)
            wheel(phases.ScrollUpdate, (0, 140))
            QTest.qWait(25)
            self.assertLess(offset(), caught)
            wheel(phases.ScrollEnd)
            QTest.qWait(260)
            self.assertEqual(offset() % 330, 0)
            QTest.mouseClick(view, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier, tile)
            self.assertEqual(view.rootObject().property('clicks'), 1)


if __name__ == '__main__':
    unittest.main()
