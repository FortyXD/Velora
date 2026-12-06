import json
import os
from pathlib import Path
import subprocess
from unittest.mock import patch

from test_velora import IsolatedTest, velora

gui = velora.update_gui


class GuiUpdateTests(IsolatedTest):
    def test_failed_progress_writes_do_not_interrupt_the_installer_or_mask_its_result(self):
        binary = self.base / 'velora'
        binary.write_text('#!/bin/sh\necho started\necho finished > "$TEST_MARKER"\nexit 7\n')
        binary.chmod(0o700)
        marker = self.base / 'finished'
        publish = gui.write_status
        def write_status(value):
            if value['status'] == 'running' and value['tail']:
                raise OSError('state storage full')
            publish(value)
        gui.directory().mkdir(parents=True)
        (gui.directory() / 'gui-update.log').symlink_to('/dev/full')
        with patch.dict(os.environ, XDG_RUNTIME_DIR=str(self.base), TEST_MARKER=str(marker)), \
                patch.object(gui, 'write_status', side_effect=write_status):
            self.assertEqual(gui.worker(binary), 1)
        self.assertEqual(marker.read_text(), 'finished\n')
        self.assertEqual(gui.status()['exit_code'], 7)
        self.assertIn('log_error', gui.status())

    def test_progress_opens_updates_in_the_resident_settings_host(self):
        config = self.base / "config with spaces"
        with patch.dict(os.environ, XDG_CONFIG_HOME=str(config)), patch.object(
            gui.subprocess, "Popen"
        ) as spawn:
            gui.show_progress()
        self.assertEqual(
            spawn.call_args.args[0],
            [str(config / "quickshell/ii/scripts/settings-app"), "--page", "updates"],
        )
        self.assertTrue(spawn.call_args.kwargs["start_new_session"])

    def test_worker_records_progress_and_success_without_a_terminal(self):
        binary = self.base / 'fake-velora'
        binary.write_text('#!/bin/sh\nprintf "::velora-phase installing\\nInstalled\\n"\n')
        binary.chmod(0o700)
        with patch.dict(os.environ, XDG_RUNTIME_DIR=str(self.base)):
            self.assertEqual(gui.worker(binary), 0)
        status = gui.status()
        self.assertEqual(status['status'], 'succeeded')
        self.assertEqual(status['phase'], 'installing')
        self.assertEqual(status['tail'], ['Installed'])
        self.assertEqual(Path(status['log']).stat().st_mode & 0o777, 0o600)
        self.assertFalse(list(self.base.glob('velora-update-*')))

    def test_failed_worker_can_be_retried_and_cleans_helpers(self):
        binary = self.base / 'fake-velora'
        binary.write_text('#!/bin/sh\nprintf "authorization cancelled\\n"\nexit 1\n')
        binary.chmod(0o700)
        with patch.dict(os.environ, XDG_RUNTIME_DIR=str(self.base)):
            self.assertEqual(gui.worker(binary), 1)
            self.assertEqual(gui.status()['status'], 'failed')
            binary.write_text('#!/bin/sh\nexit 0\n')
            self.assertEqual(gui.worker(binary), 0)
        self.assertEqual(gui.status()['status'], 'succeeded')
        self.assertFalse(list(self.base.glob('velora-update-*')))

    def test_background_worker_reports_package_stages_and_resumes_after_each_prompt(self):
        transcript = [
            ('::velora-phase dependencies', 'dependencies'),
            ('::velora-phase authorizing', 'authorizing'),
            ('::velora-phase resumed', 'dependencies'),
            (':: Synchronizing package databases...', 'syncing'),
            (':: Starting full system upgrade...', 'dependencies'),
            (':: Retrieving packages...', 'downloading'),
            ('  linux downloading...', 'downloading'),
            ('checking package integrity...', 'verifying'),
            (':: Processing package changes...', 'packages'),
            (':: Running post-transaction hooks...', 'hooks'),
            ('::velora-phase services', 'services'),
            ('::velora-phase authorizing', 'authorizing'),
            ('::velora-phase resumed', 'services'),
            ('::velora-phase building', 'building'),
            ('::velora-phase configuring', 'configuring'),
        ]
        binary = self.base / 'fake-velora'
        binary.write_text("#!/bin/sh\ncat <<'LOG'\n" + '\n'.join(line for line, _ in transcript) + "\nLOG\n")
        binary.chmod(0o700)
        phases = []
        def record(value):
            if value['status'] == 'running':
                phases.append(value['phase'])
        gui.directory().mkdir(parents=True)
        with patch.dict(os.environ, XDG_RUNTIME_DIR=str(self.base)), patch.object(gui, 'write_status', side_effect=record):
            self.assertEqual(gui.worker(binary), 0)
        self.assertEqual(phases, ['checking', *(phase for _, phase in transcript)])

    def test_status_recovers_legacy_progress_without_overwriting_a_running_worker(self):
        gui.write_status({'status': 'running', 'phase': 'authorizing'})
        log = gui.directory() / 'gui-update.log'
        log.write_text('::velora-phase installing\n::velora-phase authorizing\n'
                       '\x1b[1m:: Retrieving packages...\x1b[0m\n' + '  linux downloading...\n' * 4000)
        self.assertEqual(gui.status()['phase'], 'downloading')
        self.assertEqual(json.loads((gui.directory() / 'gui-update.json').read_text())['phase'], 'authorizing')
        with log.open('a') as output:
            output.write('::velora-phase authorizing\n')
        self.assertEqual(gui.status()['phase'], 'authorizing')

    def test_askpass_preserves_dialog_exit_code_and_keeps_markers_off_stdout(self):
        binary = self.base / 'fake-velora'
        # Exercise the worker-generated script with a stand-in for the interactive dialog.
        binary.write_text("""#!/bin/sh
sed 's|/usr/bin/kdialog|"$TEST_DIALOG"|' "$SUDO_ASKPASS" > "$SUDO_ASKPASS.test"
sh "$SUDO_ASKPASS.test" > "$TEST_ANSWER"
""")
        binary.chmod(0o700)
        dialog = self.base / 'dialog'
        dialog.write_text('#!/bin/sh\n[ "$TEST_RESULT" = 0 ] && echo test-response\nexit "$TEST_RESULT"\n')
        dialog.chmod(0o700)
        answer = self.base / 'answer'
        for code in (0, 1):
            with self.subTest(code=code), patch.dict(os.environ, XDG_RUNTIME_DIR=str(self.base),
                     TEST_DIALOG=str(dialog), TEST_ANSWER=str(answer), TEST_RESULT=str(code)):
                self.assertEqual(gui.worker(binary), code)
                self.assertEqual(answer.read_text(), 'test-response\n' if code == 0 else '')
                self.assertEqual((gui.directory() / 'gui-update.log').read_text().splitlines(),
                                 ['::velora-phase authorizing', '::velora-phase resumed'])

    def test_interrupted_service_is_reported_instead_of_spinning_forever(self):
        gui.write_status({'status': 'running'})
        with patch.object(gui.time, 'time', return_value=10**12), patch.object(gui, 'active', return_value=False):
            self.assertEqual(gui.status()['status'], 'failed')

    def test_interrupted_service_is_reported_while_the_state_directory_is_unwritable(self):
        gui.write_status({'status': 'running'})
        with patch.object(gui.time, 'time', return_value=10**12), patch.object(gui, 'active', return_value=False), \
                patch.object(gui, 'write_status', side_effect=OSError('disk full')):
            self.assertEqual(gui.status()['status'], 'failed')

    def test_running_service_is_not_started_twice(self):
        with patch.dict(os.environ, XDG_RUNTIME_DIR=str(self.base)), patch.object(gui, 'active', return_value=True), \
                patch.object(gui.subprocess, 'run') as run:
            gui.start(self.base / 'velora')
        run.assert_not_called()

    def test_gui_package_commands_do_not_wait_for_terminal_input(self):
        result = subprocess.CompletedProcess([], 0, stdout='', stderr='')
        with patch.dict(os.environ, VELORA_GUI_UPDATE='1'), patch.object(velora.subprocess, 'run', return_value=result) as run:
            for command in (['sudo', 'pacman', '-Syu', '--needed', '--', 'dolphin-plugins'],
                            ['makepkg', '-si', '--needed'], ['yay', '-S', '--needed', '--', 'example']):
                velora.run(command)
                self.assertIn('--noconfirm', run.call_args.args[0])
            self.assertIn('--sudoflags=-A', run.call_args.args[0])

    def test_gui_reconciles_dependencies_but_preserves_component_choices(self):
        velora.write_json(velora.state_dir() / 'installation.json',
                          {'skip_packages': True, 'skip_aur': True, 'without': ['toolbox'], 'login_theme': 'velora'})
        with patch.dict(os.environ, VELORA_GUI_UPDATE='1'), patch.object(velora, 'run') as run:
            velora.install_updated_tree()
        command = run.call_args.args[0]
        self.assertNotIn('--skip-packages', command)
        for option in ('--yes', '--no-reload', '--skip-aur', 'toolbox', '--login-theme', 'velora'):
            self.assertIn(option, command)
