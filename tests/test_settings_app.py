"""Exercise the resident settings launcher with private Quickshell instances."""

import importlib.machinery
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
import unittest
from unittest import mock

import test_shell_session as session

LAUNCHER = (
    Path(__file__).resolve().parents[1]
    / "dots/.config/quickshell/ii/scripts/settings-app"
)
loader = importlib.machinery.SourceFileLoader("settings_app", str(LAUNCHER))
spec = importlib.util.spec_from_loader(loader.name, loader)
app = importlib.util.module_from_spec(spec)
loader.exec_module(app)

FIXTURE = """import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
ApplicationWindow {
    id: root
    visible: Quickshell.env("QS_SETTINGS_START_HIDDEN") !== "1"
    property int opens: 0
    property var request: []
    onClosing: event => { event.accepted = false; root.hide(); }
    IpcHandler {
        target: "settings"
        function ping(): string { return "ok"; }
        function open(page: string, section: string, search: string, addConnection: bool): string {
            root.opens++;
            root.request = [page, section, search, addConnection];
            root.showNormal();
            return "ok";
        }
        function hide(): void { root.close(); }
        function state(): string {
            return JSON.stringify({visible: root.visible, opens: root.opens, request: root.request,
                stale: Quickshell.env("QS_AI_ADD_CONNECTION") ?? ""});
        }
    }
}
"""


class LauncherUnitTests(unittest.TestCase):
    def test_ipc_requires_a_reply_from_the_settings_handler(self):
        for status, output, accepted in [(0, "", False), (1, "ok\n", False), (0, "ok\n", True)]:
            with self.subTest(status=status, output=output), mock.patch.object(
                app.subprocess, "run", return_value=subprocess.CompletedProcess([], status, stdout=output)
            ):
                self.assertEqual(app.ipc("ping"), accepted)

    def test_ipc_timeout_is_not_a_success(self):
        with mock.patch.object(
            app.subprocess, "run", side_effect=subprocess.TimeoutExpired("qs", 2)
        ):
            self.assertFalse(app.ipc("ping"))

    def test_existing_process_does_not_spawn_or_hide(self):
        with (
            mock.patch.object(app, "ipc", return_value=True) as ipc,
            mock.patch.object(app.subprocess, "Popen") as spawn,
        ):
            self.assertEqual(app.launch(True, "", "", "", False), 0)
            ipc.assert_called_once_with("ping")
            spawn.assert_not_called()
        with mock.patch.object(app, "ipc", return_value=True) as ipc:
            self.assertEqual(
                app.launch(False, "ai", "connection", "a quoted ' query", True), 0
            )
            ipc.assert_called_once_with(
                "open", "ai", "connection", "a quoted ' query", "true"
            )

    def test_stalled_startup_terminates_then_kills_owned_process(self):
        with tempfile.TemporaryDirectory(
            prefix="velora settings timeout "
        ) as directory:
            with (
                mock.patch.dict(
                    os.environ, XDG_RUNTIME_DIR=directory, XDG_STATE_HOME=directory
                ),
                mock.patch.object(app, "ipc", return_value=False),
                mock.patch.object(app.time, "monotonic", side_effect=[0, 21]),
                mock.patch.object(app.subprocess, "Popen") as spawn,
                mock.patch.object(app.sys, "stderr"),
            ):
                process = spawn.return_value
                process.poll.return_value = None
                process.wait.side_effect = [subprocess.TimeoutExpired("qs", 3), 0]
                self.assertEqual(app.launch(True, "", "", "", False), 1)
                process.terminate.assert_called_once_with()
                process.kill.assert_called_once_with()
                self.assertEqual(process.wait.call_count, 2)

    def test_slow_readiness_waits_without_another_spawn(self):
        with tempfile.TemporaryDirectory(
            prefix="velora settings readiness "
        ) as directory:
            with (
                mock.patch.dict(
                    os.environ, XDG_RUNTIME_DIR=directory, XDG_STATE_HOME=directory
                ),
                mock.patch.object(
                    app, "ipc", side_effect=[False, False, False, False, True]
                ),
                mock.patch.object(app.time, "sleep"),
                mock.patch.object(app.subprocess, "Popen") as spawn,
            ):
                spawn.return_value.poll.return_value = None
                self.assertEqual(app.launch(True, "", "", "", False), 0)
                spawn.assert_called_once()
                spawn.return_value.terminate.assert_not_called()

    def test_declined_prewarm_returns_without_waiting_for_ipc(self):
        with tempfile.TemporaryDirectory(
            prefix="velora settings declined "
        ) as directory:
            with (
                mock.patch.dict(
                    os.environ, XDG_RUNTIME_DIR=directory, XDG_STATE_HOME=directory
                ),
                mock.patch.object(app, "ipc", return_value=False),
                mock.patch.object(app.subprocess, "Popen") as spawn,
            ):
                spawn.return_value.poll.return_value = 0
                self.assertEqual(app.launch(True, "", "", "", False), 0)
                spawn.return_value.terminate.assert_not_called()
                self.assertEqual(
                    spawn.call_args.kwargs["env"]["QS_SETTINGS_PREWARM"], "1"
                )
                self.assertEqual(
                    spawn.call_args.kwargs["env"]["QS_SETTINGS_START_HIDDEN"], "1"
                )


@unittest.skipUnless(shutil.which("gio"), "requires Gio desktop-entry support")
class DesktopEntryTests(unittest.TestCase):
    def test_desktop_entry_launches_with_spaced_custom_and_default_config_paths(self):
        desktop = (
            LAUNCHER.parents[4]
            / ".local/share/applications/org.velora.Settings.desktop"
        )
        for custom in (True, False):
            with (
                self.subTest(custom_config=custom),
                tempfile.TemporaryDirectory(prefix="velora desktop ") as directory,
            ):
                root = Path(directory)
                config = root / ("config with spaces" if custom else ".config")
                launcher = config / "quickshell/ii/scripts/settings-app"
                launcher.parent.mkdir(parents=True)
                marker = root / "launched"
                launcher.write_text('#!/bin/sh\nprintf success > "$LAUNCH_MARKER"\n')
                launcher.chmod(0o755)
                environment = {
                    **os.environ,
                    "HOME": str(root),
                    "XDG_CONFIG_HOME": str(config) if custom else "",
                    "LAUNCH_MARKER": str(marker),
                    "DBUS_SESSION_BUS_ADDRESS": f"unix:path={root}/no-bus",
                }
                result = subprocess.run(
                    ["gio", "launch", str(desktop)],
                    env=environment,
                    capture_output=True,
                    text=True,
                    timeout=5,
                )
                self.assertEqual(result.returncode, 0, result.stderr)
                deadline = time.monotonic() + 3
                while not marker.exists() and time.monotonic() < deadline:
                    time.sleep(0.02)
                self.assertEqual(marker.read_text(), "success")


@unittest.skipUnless(shutil.which("qs"), "requires Quickshell")
class SettingsLauncherTests(unittest.TestCase):
    launch = session.ShellSessionTests.launch
    instances = session.ShellSessionTests.instances

    def setUp(self):
        session.ShellSessionTests.setUp(self)
        self.shell = self.root / "config/quickshell/ii"
        (self.shell / "scripts").mkdir(parents=True)
        self.launcher = self.shell / "scripts/settings-app"
        shutil.copy2(LAUNCHER, self.launcher)
        self.settings = self.shell / "settings.qml"
        self.settings.write_text(FIXTURE)
        self.addCleanup(self.stop_host)

    def stop_host(self):
        subprocess.run(
            ["qs", "-p", str(self.settings), "kill"],
            env=self.env,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=5,
        )

    def call(self, function, *args):
        return subprocess.run(
            [
                "qs",
                "-p",
                str(self.settings),
                "ipc",
                "call",
                "settings",
                function,
                *args,
            ],
            env=self.env,
            capture_output=True,
            text=True,
            check=True,
            timeout=5,
        ).stdout.strip()

    def run_launcher(self, *args):
        process = self.launch(self.launcher, *args)
        self.assertEqual(process.wait(timeout=25), 0)

    def test_prewarm_reopen_deep_links_and_crash_recovery(self):
        self.env["QS_AI_ADD_CONNECTION"] = "1"
        self.run_launcher("--prewarm")
        pid = self.instances()[str(self.settings)]
        self.assertEqual(
            json.loads(self.call("state")),
            dict(visible=False, opens=0, request=[], stale=""),
        )
        self.run_launcher(
            "--page",
            "ai",
            "--section",
            "connection",
            "--search",
            "quoted ' query",
            "--add-connection",
        )
        self.assertEqual(
            json.loads(self.call("state"))["request"],
            ["ai", "connection", "quoted ' query", True],
        )
        self.call("hide")
        self.assertFalse(json.loads(self.call("state"))["visible"])
        self.env.pop("QS_AI_ADD_CONNECTION")
        self.run_launcher()
        self.assertEqual(self.instances()[str(self.settings)], pid)
        self.assertEqual(json.loads(self.call("state"))["request"], ["", "", "", False])
        self.run_launcher("--prewarm")
        self.assertTrue(
            json.loads(self.call("state"))["visible"], "prewarm hid an open window"
        )
        os.kill(pid, 9)
        time.sleep(0.1)
        self.run_launcher("--page", "updates")
        self.assertNotEqual(self.instances()[str(self.settings)], pid)
        self.assertEqual(json.loads(self.call("state"))["request"][0], "updates")

    def test_concurrent_cold_prewarm_and_opens_share_one_process(self):
        processes = [
            self.launch(self.launcher, *args)
            for args in [
                ("--prewarm",),
                ("--page", "wifi"),
                ("--page", "sound"),
                ("--prewarm",),
            ]
        ]
        for process in processes:
            self.assertEqual(process.wait(timeout=25), 0)
        instances = self.instances()
        self.assertEqual(list(instances), [str(self.settings)])
        state = json.loads(self.call("state"))
        self.assertTrue(state["visible"])
        self.assertEqual(state["opens"], 2)

    def test_startup_failure_returns_error(self):
        self.settings.write_text("this is not valid QML\n")
        self.assertEqual(self.launch(self.launcher).wait(timeout=10), 1)
        self.assertEqual(self.instances(), {})
