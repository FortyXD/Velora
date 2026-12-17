"""The overview must not mistake its own reveal for a dismissal.

Hyprland moves keyboard focus while the panel is being revealed: the sidebar releases its
focus in the same tick the overview takes it, and the search field is focused a tick later.
When `GlobalFocusGrab` is armed synchronously on open, that internal focus shuffle clears the
grab, `dismissed()` fires and the panel closes again immediately - the four finger swipe up
would open the overview and hide it in one motion. `modules/ii/overlay/Overlay.qml` avoids the
same trap with a delayed grab; the overview has to keep doing it.
"""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
SHELL = ROOT / 'dots/.config/quickshell/ii'
OVERVIEW = SHELL / 'modules/ii/overview/Overview.qml'


def handler(source, signal):
    """The body of the Connections block reacting to a GlobalStates/GlobalFocusGrab signal."""
    start = source.index(f'function {signal}(')
    depth, end = 0, start
    for index in range(source.index('{', start), len(source)):
        if source[index] == '{':
            depth += 1
        elif source[index] == '}':
            depth -= 1
            if depth == 0:
                end = index
                break
    return source[start:end]


class OverviewDismissTests(unittest.TestCase):
    source = OVERVIEW.read_text()

    def test_opening_does_not_arm_the_dismissable_directly(self):
        body = handler(self.source, 'onOverviewOpenChanged')
        self.assertNotIn('addDismissable', body,
                         'the grab is armed while the panel is still revealing; a focus move '
                         'during the reveal would dismiss the overview right after it opened')
        self.assertIn('dismissArm.restart()', body)

    def test_dismissal_needs_the_grab_to_be_armed(self):
        body = handler(self.source, 'onDismissed')
        self.assertRegex(body, r'if\s*\(!overviewScope\.dismissArmed\)\s*\{',
                         'an unarmed dismissal must not close the overview')
        self.assertRegex(body, r'if\s*\(GlobalStates\.overviewOpen\)\s*dismissArm\.restart\(\)',
                         'after an ignored dismissal the grab has to be taken again, otherwise '
                         'the open panel stops reacting to clicks outside it')
        closing = body.index('overviewScope.dismissArmed')
        commits = body.index('GlobalStates.overviewOpen = false;')
        self.assertLess(closing, commits, 'a real dismissal still has to close the panel')

    def test_the_grace_period_follows_the_motion_settings(self):
        arm = re.search(r'Timer \{\n\s*id: dismissArm\n\s*interval: ([^\n]+)', self.source)
        self.assertIsNotNone(arm, 'the arming timer is gone')
        self.assertIn('Appearance.animation.elementMoveFast.duration', arm.group(1),
                      'a hardcoded grace period keeps the window open for a dismissal even '
                      'with motion turned off')

    def test_closing_disarms_and_stops_the_pending_arm(self):
        body = handler(self.source, 'onOverviewOpenChanged')
        close = body.split('} else {')[0]
        self.assertIn('overviewScope.dismissArmed = false', close)
        self.assertIn('dismissArm.stop()', close)
        self.assertIn('removeDismissable(panelWindow)', close)


if __name__ == '__main__':
    unittest.main()
