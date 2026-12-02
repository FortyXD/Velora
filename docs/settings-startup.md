# Resident settings

Enable **Advanced → Shell options → Prewarm settings** to start the settings host hidden five seconds after the main shell's configuration is ready. This is opt-in and disabled by default (`settings.prewarm: false` in `config.json`). This pays Quickshell's QML import scan before the first normal settings request, without delaying desktop startup. Super+I, the desktop entry, update progress and shell deep links all use `scripts/settings-app` to show the same process over IPC.

The launcher is installed with the shell; it needs Python 3 and Quickshell, already required by Velora. From a checkout, use `dots/.config/quickshell/ii/scripts/settings-app` instead of the installed path below. Run it in a desktop session, not a container: it needs the session's Wayland and Quickshell runtime sockets.

```bash
# Show the last selected page, or start the host if prewarm has not run.
~/.config/quickshell/ii/scripts/settings-app

# Initialize imports and the window's object tree, if prewarm is enabled.
~/.config/quickshell/ii/scripts/settings-app --prewarm

# Navigate an existing window, including already constructed pages.
~/.config/quickshell/ii/scripts/settings-app --page tools --section screen-recording
~/.config/quickshell/ii/scripts/settings-app --page ai --add-connection
~/.config/quickshell/ii/scripts/settings-app --search 'wallpaper'
```

`--page`, `--section`, `--search` and `--add-connection` also accept the existing `QS_SETTINGS_PAGE`, `QS_SETTINGS_SECTION`, `QS_SETTINGS_SEARCH` and `QS_AI_ADD_CONNECTION=1` environment defaults. These values are sent with each request, not stored in the resident host's environment. `--help` lists the options. Direct `qs -p .../settings.qml` remains useful for development, but bypasses launcher single-instance coordination and should not be used by production entry points.

With prewarm enabled, closing the window hides it. Showing a minimized window restores it. The resident host survives a main-panel restart; if it crashes, the next launch request starts it again. With prewarm disabled, closing settings exits its process and releases its memory. Disabling the preference while settings are hidden also stops the resident host; disabling it in the visible window takes effect on close. A delayed prewarm request that arrives after disabling the preference exits without retaining a host. A runtime file lock and Quickshell's duplicate prevention serialize concurrent cold requests. Startup and IPC waits are bounded; failures are reported to stderr and `$XDG_STATE_HOME/velora/settings.log` (default `~/.local/state/velora/settings.log`).

## Memory and page loading

The optional hidden prewarm constructs no settings pages. Ordinary navigation constructs only the selected page, asynchronously; closing or minimizing suspends its active work. Previously visited pages remain cached for fast return.

Full-text search is an explicit exception: it constructs the other pages to discover their controls, preserving search coverage. Search indexing is debounced and stops when search ends or the window is hidden. Search and visiting more pages can therefore increase resident memory. There is no automatic whole-app page warmup during prewarm or visible idle.

An initial local measurement was about 168 MiB PSS for the hidden host, versus about 830 MiB after the old automatic all-page warmup. These are examples, not fixed limits; Qt, the graphics driver, selected pages and shared libraries affect the result. The first request made before prewarm finishes still waits for the remaining startup work.

To stop the resident host for debugging (the next request can start it again):

```bash
qs -p "$(realpath ~/.config/quickshell/ii/settings.qml)" kill
```

## Tests

```bash
python3 -m unittest discover -s tests -p test_settings_app.py -v
python3 -m unittest discover -s tests -p test_settings_loading.py -v
```

Launcher tests use private offscreen Quickshell instances. The host tests use isolated configuration roots, a private D-Bus and fake connectivity services; the latter also need the Rust toolchain. No test should touch the running desktop.
