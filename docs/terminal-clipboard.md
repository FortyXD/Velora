# Kitty / tmux clipboard and interrupt keys

The desktop launcher runs Kitty → local tmux → zsh (possibly SSH). There are two
independent selections: Kitty's native selection (Shift+mouse bypasses tmux),
and tmux copy-mode selection (ordinary mouse drag with `mouse on`).

## Key contract

- **Ctrl+C** is forwarded to the foreground application. From tmux copy mode it
  first cancels the mode and then forwards Ctrl+C in the same press. In a normal
  terminal this requests SIGINT, not SIGKILL; applications may handle or ignore it.
  **Exception:** an open tmux command/search prompt owns keyboard input. Ctrl+C
  dismisses that prompt first; press it again to exit copy mode and interrupt.
  Pasting while a tmux prompt is open is prompt input, not pane input.
- **Ctrl+Shift+C** copies Kitty's native selection, or, if absent, the active
  selection in the local tmux client belonging to this Kitty window. It never
  falls back to a different client or a stale tmux buffer. Mouse selection still
  copies automatically and stays highlighted.
- **Ctrl+Shift+V** pastes the system clipboard through Kitty. Copy mode is exited
  and bracketed-paste markers are preserved. Kitty's multiline paste confirmation
  remains enabled.
- **Ctrl+V** is not remapped; applications retain their normal literal-next action.
- **Escape** cancels mouse selection without interrupting the process.

The mappings retain Kitty's shifted/ASCII fallback for non-Latin layouts.
The `clipboard.py` kitten runs without a terminal overlay; it checks the child
PID against local tmux clients to find the correct pane. This covers the standard
launcher, not a separate tmux server using a custom socket or remote tmux over SSH.
For remote tmux selection use Shift+mouse to select in Kitty, or configure OSC 52
on the remote host.

## Why failures depended on state

1. Default tmux `copy-mode` / `copy-mode-vi` Ctrl+C only cancels copy mode. After
   scrolling, the first interrupt never reached the process.
2. The custom `velora-selection` table used `send-keys -K` to redispatch the next
   event through the client. A paste's opening event was processed twice and its
   marker was lost; the shell received an unmatched closing marker.
3. Ordinary copy mode swallowed the opening paste event and the remaining paste.
4. Kitty's default copy action cannot see tmux selection. Auto-copy on mouse
   release masked that mismatch until the clipboard was changed elsewhere.

The fix sends events directly to the pane after leaving copy mode. `Any` is a
fallback: existing navigation bindings still win. This also means an otherwise
unbound key now resumes input rather than being discarded in copy mode.

## Reload and tests

The installed configurations are symlinks into this repository. Reload without
closing shells, SSH connections or the tmux server:

```sh
tmux source-file ~/.config/tmux/tmux.conf
kill -USR1 "$KITTY_PID"
```

Run isolated regressions (private socket, pseudo terminal, fake clipboard):

```sh
python3 -m unittest discover -s tests -p test_terminal_clipboard.py -v
```

Tests check one-press SIGINT in normal/copy/selection states with emacs and vi
bindings, exact paste bytes including Unicode, newline and a tmux prefix, real
mouse selection, single-character recopying, Escape, first-key forwarding, search
prompt cancellation and correct clipboard-client routing. The fixture uses
`/bin/sh` with shell-startup overrides removed from its environment.
Tests do not inject input into existing user panes or overwrite the desktop clipboard.
