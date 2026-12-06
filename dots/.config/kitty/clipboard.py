"""Copy Kitty's selection, or the selection in this window's local tmux client."""
import subprocess

from kittens.tui.handler import result_handler


def main(args):
    pass


def copy_tmux_selection(client_pid, run=subprocess.run):
    """Never guess the latest tmux client: it may belong to another window."""
    try:
        clients = run(['tmux', 'list-clients', '-F', '#{client_pid}\t#{pane_id}'],
                      capture_output=True, text=True, timeout=.5, check=True)
        for line in clients.stdout.splitlines():
            pid, pane = line.split('\t', 1)
            if pid != str(client_pid):
                continue
            # A one-cell vi selection is active even when selection_present is 0.
            selected = run(['tmux', 'display-message', '-p', '-t', pane,
                            '#{||:#{selection_present},#{selection_active}}'],
                           capture_output=True, text=True, timeout=.5, check=True)
            if selected.stdout.strip() == '1':
                run(['tmux', 'send-keys', '-t', pane, '-X', 'copy-pipe-no-clear'],
                    capture_output=True, timeout=.5, check=True)
            return
    except (OSError, ValueError, subprocess.SubprocessError):
        # Not a tmux window, no selection, or a client that has just exited.
        return


@result_handler(no_ui=True)
def handle_result(args, result, target_window_id, boss):
    window = boss.window_id_map.get(target_window_id)
    if window is None:
        return
    if window.text_for_selection():
        window.copy_to_clipboard()
    else:
        copy_tmux_selection(window.child.pid)
