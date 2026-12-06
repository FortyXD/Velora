"""Terminal input regressions on a private tmux socket, never the user's panes."""
import errno
import fcntl
import os
from pathlib import Path
import pty
import runpy
import select
import shutil
import struct
import subprocess
import sys
import tempfile
import termios
import time
import types
import unittest
from unittest.mock import Mock, patch

PROJECT = Path(__file__).resolve().parents[1]
CONFIG = PROJECT / 'dots/.config/tmux/tmux.conf'


@unittest.skipUnless(shutil.which('tmux'), 'tmux is not installed')
class TerminalClipboardTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='velora-clipboard-')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.log = self.root / 'input'
        self.socket = str(self.root / 'socket')
        self.env = {**os.environ, 'HOME': str(self.root),
                    'XDG_CONFIG_HOME': str(self.root), 'TERM': 'xterm-kitty',
                    'SHELL': '/bin/sh'}
        for name in ('TMUX', 'ZDOTDIR', 'BASH_ENV', 'ENV'):
            self.env.pop(name, None)
        fixture = self.root / 'fixture.py'
        fixture.write_text(
            'import os,signal,sys,tty\nfrom pathlib import Path\n'
            'log=Path(sys.argv[1])\n'
            'tty.setcbreak(0)\n'
            'signal.signal(signal.SIGINT,lambda *_:log.open("a").write("INT\\n"))\n'
            'sys.stdout.write("\\x1b[2J\\x1b[HSELECT THIS TEXT\\r\\nsecond line\\r\\n\\x1b[?2004h")\n'
            'sys.stdout.flush()\n'
            'while True:\n'
            ' data=os.read(0,4096)\n'
            ' with log.open("a") as stream:stream.write(data.hex()+"\\n")\n')
        conf = self.root / 'tmux.conf'
        # Fake clipboard: no desktop clipboard reads/writes or helper builds.
        conf.write_text(CONFIG.read_text() + '\nset -g status off\n'
                        'set -s copy-command "cat >/dev/null"\n'
                        'set -g set-clipboard off\n'
                        'set -g default-shell /bin/sh\n')
        self.command('-f', str(conf), 'new-session', '-d', '-s', 'test',
                     'python3 ' + str(fixture) + ' ' + str(self.log))
        self.addCleanup(self.stop_server)
        self.master, slave = pty.openpty()
        self.addCleanup(os.close, self.master)
        fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack('HHHH', 24, 80, 0, 0))
        self.client = subprocess.Popen(['tmux', '-S', self.socket, 'attach', '-t', 'test'],
                                       stdin=slave, stdout=slave, stderr=slave, env=self.env)
        os.close(slave)
        self.drain(.4)

    def command(self, *args):
        return subprocess.check_output(['tmux', '-S', self.socket, *args],
                                       env=self.env, text=True, stderr=subprocess.STDOUT).strip()

    def stop_server(self):
        subprocess.run(['tmux', '-S', self.socket, 'kill-server'],
                       env=self.env, capture_output=True)
        if hasattr(self, 'client'):
            self.client.wait(timeout=5)

    def drain(self, seconds=.15):
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            if select.select([self.master], [], [], .02)[0]:
                try:
                    os.read(self.master, 65536)
                except OSError as error:
                    if error.errno != errno.EIO:
                        raise
                    self.fail(f"tmux client exited during attach or input (TERM={self.env['TERM']})")

    def reset(self, mode, keys='emacs'):
        self.command('copy-mode', '-q')
        self.command('switch-client', '-T', 'root')
        self.command('set-window-option', 'mode-keys', keys)
        if mode != 'normal':
            self.command('copy-mode')
        if mode == 'selection':
            # Same table selected by MouseDragEnd1Pane; keep copy mode active.
            self.command('switch-client', '-T', 'velora-selection')
        self.drain()
        self.log.write_text('')

    def input(self):
        lines = self.log.read_text().splitlines()
        return b''.join(bytes.fromhex(line) for line in lines if line != 'INT')

    def test_one_ctrl_c_reaches_process_in_normal_copy_and_selection_states(self):
        for keys in ('emacs', 'vi'):
            for mode in ('normal', 'copy', 'selection'):
                with self.subTest(keys=keys, mode=mode):
                    self.reset(mode, keys)
                    os.write(self.master, b'\x03')
                    self.drain()
                    self.assertEqual(self.log.read_text(), 'INT\n')
                    self.assertEqual(self.command('display', '-p', '#{pane_in_mode}'), '0')

    def test_paste_preserves_brackets_in_normal_copy_and_selection_states(self):
        # Includes a tmux prefix and newline: neither may execute a tmux binding.
        payload = 'Привет\n'.encode() + b'\x02c'
        paste = b'\x1b[200~' + payload + b'\x1b[201~'
        for keys in ('emacs', 'vi'):
            for mode in ('normal', 'copy', 'selection'):
                with self.subTest(keys=keys, mode=mode):
                    self.reset(mode, keys)
                    os.write(self.master, paste)
                    self.drain()
                    self.assertEqual(self.input(), paste)
                    self.assertEqual(self.command('display', '-p', '#{pane_in_mode}'), '0')
                    self.assertEqual(self.command('list-windows', '-F', '#{window_index}'), '0')

    def test_selection_typing_still_passes_the_first_key_once(self):
        self.reset('selection')
        os.write(self.master, b'x')
        self.drain()
        self.assertEqual(self.input(), b'x')
        self.assertEqual(self.command('display', '-p', '#{pane_in_mode}'), '0')

    def test_mouse_selection_is_copied_and_next_paste_keeps_its_brackets(self):
        self.reset('normal')
        for event in (b'\x1b[<0;1;1M', b'\x1b[<32;8;1M', b'\x1b[<32;15;1M', b'\x1b[<0;15;1m'):
            os.write(self.master, event)
            self.drain(.08)
        self.assertEqual(self.command('display', '-p', '#{selection_present}'), '1')
        self.assertEqual(self.command('display', '-p', '#{client_key_table}'), 'velora-selection')
        self.assertTrue(self.command('show-buffer').startswith('SELECT'))
        os.write(self.master, b'\x1b[200~hello\x1b[201~')
        self.drain()
        self.assertEqual(self.input(), b'\x1b[200~hello\x1b[201~')

    def test_copy_kitten_can_recopy_single_character_selection(self):
        self.reset('copy', 'vi')
        self.command('send-keys', '-X', 'history-top')
        self.command('send-keys', '-X', 'start-of-line')
        self.command('send-keys', '-X', 'begin-selection')
        self.assertEqual(self.command('display', '-p', '#{selection_present}'), '0')
        self.assertEqual(self.command('display', '-p', '#{selection_active}'), '1')
        handler = types.ModuleType('kittens.tui.handler')
        handler.result_handler = lambda **kwargs: lambda func: func
        with patch.dict(sys.modules, {'kittens.tui.handler': handler}):
            kitten = runpy.run_path(str(PROJECT / 'dots/.config/kitty/clipboard.py'))

        def run(args, **kwargs):
            return subprocess.run([args[0], '-S', self.socket, *args[1:]],
                                  env=self.env, **kwargs)

        for _ in range(2):
            self.command('set-buffer', 'unrelated stale buffer')
            kitten['copy_tmux_selection'](self.client.pid, run=run)
            self.assertEqual(self.command('show-buffer'), 'S')

    def test_ctrl_c_in_search_prompt_only_cancels_search(self):
        for keys, search in (('vi', b'/'), ('emacs', b'\x12')):
            with self.subTest(keys=keys):
                self.reset('copy', keys)
                os.write(self.master, search)
                self.drain()
                os.write(self.master, b'\x03')
                self.drain()
                self.assertEqual(self.log.read_text(), '')
                self.assertEqual(self.command('display', '-p', '#{pane_in_mode}'), '1')
                os.write(self.master, b'\x03')
                self.drain()
                self.assertEqual(self.log.read_text(), 'INT\n')

    def test_escape_only_cancels_selection_without_interrupting(self):
        self.reset('selection')
        os.write(self.master, b'\x1b')
        self.drain(.7)
        self.assertEqual(self.log.read_text(), '')
        self.assertEqual(self.command('display', '-p', '#{pane_in_mode}'), '0')


class KittyClipboardTests(unittest.TestCase):
    def setUp(self):
        handler = types.ModuleType('kittens.tui.handler')
        handler.result_handler = lambda **kwargs: lambda func: func
        with patch.dict(sys.modules, {'kittens.tui.handler': handler}):
            self.kitten = runpy.run_path(str(PROJECT / 'dots/.config/kitty/clipboard.py'))

    def test_copy_targets_only_the_tmux_client_in_this_kitty_window(self):
        run = Mock(side_effect=[Mock(stdout='111\t%1\n222\t%2\n'), Mock(stdout='1\n'), Mock()])
        self.kitten['copy_tmux_selection'](222, run=run)
        self.assertEqual(run.call_args_list[-1].args[0],
                         ['tmux', 'send-keys', '-t', '%2', '-X', 'copy-pipe-no-clear'])
        self.assertEqual(run.call_args_list[1].args[0][-3:], ['-t', '%2', '#{||:#{selection_present},#{selection_active}}'])

    def test_copy_without_local_client_or_selection_does_not_copy_stale_buffer(self):
        for clients, selection, count in [('111\t%1\n', '1\n', 1), ('222\t%2\n', '0\n', 2)]:
            run = Mock(side_effect=[Mock(stdout=clients), Mock(stdout=selection)])
            self.kitten['copy_tmux_selection'](222, run=run)
            self.assertEqual(run.call_count, count)

    def test_native_kitty_selection_takes_precedence(self):
        window = Mock()
        window.text_for_selection.return_value = 'selected in Kitty'
        boss = Mock(window_id_map={7: window})
        with patch.dict(self.kitten['handle_result'].__globals__, {'copy_tmux_selection': Mock()}) as scope:
            self.kitten['handle_result']([], None, 7, boss)
            window.copy_to_clipboard.assert_called_once_with()
            scope['copy_tmux_selection'].assert_not_called()


if __name__ == '__main__':
    unittest.main()
