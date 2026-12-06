# Developing Velora

Velora targets Arch Linux with Hyprland's Lua configuration and a Quickshell desktop. The project is hosted at `FortyXD/Velora`.

## Where to start

Choose the process that owns the failure. For example, the Settings window can save a preference successfully while the panel still shows stale data. That puts the next breakpoint in the panel's file watcher or service callback.

| Change or symptom | First source to open | Next place to look |
| --- | --- | --- |
| Install, relink, restore or update | [CLI dispatch and workflows](../scripts/velora.py) | [File linker](../scripts/install.sh), [recovery journal](../scripts/installer/journal.py), [package builds](../scripts/installer/builds.py) |
| Login manager, greeter or file-manager defaults | [Desktop integration](../scripts/desktop) | [GDM extension and service units](../resources/greeter), [login and file preview guide](desktop-extras.md) |
| Panels, settings, widgets or a missing control | [Shell source guide](../dots/.config/quickshell/ii/README.md) | The panel family loader, then the feature's QML service |
| Shortcut, gesture, monitor or window mode | [Compositor source guide](../dots/.config/hypr/README.md) | [Load order](../dots/.config/hypr/hyprland.lua), shipped defaults and personal overrides |
| Shell feature starts but has no data | [Native component map](../tools/README.md) | The service's command wrapper and the native handler for its subcommand |
| Arch dependency or ABI mismatch | [Component manifest](../dependencies/arch.toml) | [Arch package recipe](../packaging/arch/PKGBUILD.in) and plugin build selection in the CLI |

The root `velora` executable resolves its own symlink before starting Python. `install.sh`, `setup` and `diagnose` are compatibility commands. `dots/` mirrors the desktop's XDG layout. `dots/.config/` holds application configuration and `dots/.local/share/` holds session assets and integration files. [home](../home) contains the zsh and tmux entry files installed directly under the home directory. Optional examples live in [resources/optional-configs](../resources/optional-configs). The `dots-extra` link keeps older references usable. The [upstream file map](reference/upstream-file-map.yaml) is a migration reference.

## Trace an installation or update

1. In `scripts/velora.py`, `selected_features` and `package_plan` turn saved preferences and the component manifest into a plan. `install` coordinates native builds, file linking and system setup. Use `./velora install --dry-run --skip-packages` to see which configuration paths would be replaced.
2. `link_configuration` starts a backup and passes its journal to `scripts/install.sh`. The linker records each replacement before moving the original. `restore_journal` validates the backups, then replays them in reverse order. An interrupted installation leaves an `in-progress` marker beside its journal.
3. Checkout installs link into the working tree. Packaged installs first refresh a writable copy with [sync_runtime](../scripts/installer/runtime.py). It compares the user's file and incoming template against a saved fingerprint. On a conflict, inspect the matching path under `$XDG_DATA_HOME/velora/runtime/.incoming/`.
4. The updater records the target revision separately from completion of the installer. If the code is already current but installation needs finishing, inspect `./velora status` and `last-update.json`. For a Settings-initiated update, [the GUI worker](../scripts/update_gui.py) writes both a short progress snapshot and the full `gui-update.log` under `$XDG_STATE_HOME/velora/`. The usual state root is `~/.local/state`. [Update and recovery guide](updates.md)

## Editing the desktop

Edit files under `dots/.config/`. Installed links expose those changes to the desktop. The shell reads personal settings from `$XDG_CONFIG_HOME/velora/config.json`. Edit `dots/.config/velora/config.example.json` to change defaults for new users.

Run `hyprctl reload` to reload the compositor configuration. Press **Ctrl+Super+R** to restart the main panel with automatic crash recovery. A separate settings window stays open.

Settings can optionally be prewarmed in a separate resident process (Advanced → Shell options → Prewarm settings, off by default), with pages loaded on demand. See [resident settings](settings-startup.md) for launcher flags, lifecycle, memory tradeoffs and tests.

Keep the `ii` configuration identifier and existing internal compatibility paths unless implementing and testing a migration. Use **Velora** in user-facing project identity.

## Diagnose a running desktop

| Observation | Check | How to narrow it down |
| --- | --- | --- |
| Session starts with no panel | `hyprctl configerrors`, then `qs list -c ii -j` and `qs log -c ii -t 80` | [start-shell.sh](../dots/.config/hypr/hyprland/scripts/start-shell.sh) hands off to [shell-session](../dots/.config/quickshell/ii/scripts/shell-session). The supervisor gives up after repeated short crashes. Use the first QML error to find the failed import or component. |
| A checkout reports that `qs.modules.common.widgets.shapes` is missing | `git submodule status --recursive` at the repository root | The shared shape components come from a Git submodule. Initialize it with `git submodule update --init --recursive`, then retry the shell or the affected test. [Submodule path](../.gitmodules) |
| A gesture is listed but does nothing | `$XDG_RUNTIME_DIR/velora-gestures.json` | [gestures.lua](../dots/.config/hypr/hyprland/gestures.lua) records registration errors per gesture. If registration succeeded, follow the event to `TouchpadGestures.handle`. Keyboard bindings have a separate manifest, `folis-keybinds.json`. |
| Wi-Fi or Bluetooth UI opens empty | `ConnectivityBackend.problem` and the initial protocol handshake | A missing executable, incompatible protocol and unexpected exit are separate cases. Follow the [connectivity section](#wi-fi-vpn-and-bluetooth) for the corresponding daemon tests. |
| Workspace or task-switcher thumbnails are blank | Inspect the thumbnail subscription and the frame generation at `WindowPreviews.handle` | A stale frame is discarded after a window's subscription changes. The view and broker have focused tests in the [workspace preview guide](workspace-previews.md). |
| Search returns no files | Check the Lens setup status and the daemon's locked/opening state | Follow the bridge, the user service, then the index's source rules. [Lens architecture and tests](lens.md#architecture-and-protection) |
| Search results arrive slowly | Measure the first lexical pass separately from model refinement and QML rendering | The [search implementation report](search-agent-implementation.md#measurements) includes a reproducible engine benchmark and explains which latency its measurements cover. |
| Settings shows a failed update | `./velora update --gui-status` and the first failing command in `gui-update.log` | The timer checks availability. A separate transient unit installs a selected update. The worker's exit code and full log explain a failed installation. |

## Validation

From the checkout root, check the layer you changed. The Python suite uses temporary configuration roots and local Git remotes. The isolated launcher also supplies private devices, sockets and a temporary home. Build native test binaries before using that launcher.

```bash
./velora components
for script in velora install.sh setup diagnose scripts/install.sh; do bash -n "$script" || exit 1; done
cargo build --locked --workspace --manifest-path tools/Cargo.toml
cargo test --locked --workspace --manifest-path tools/Cargo.toml
python3 tests/run_isolated.py -m unittest discover -s tests -p 'test_source_builds.py' -v
python3 tests/run_isolated.py -m unittest discover -s tests -v
```

The Python drivers in [tests](../tests) select the fixtures for each feature. [Qt Quick tests](../tests/qml) exercise components and interactions. [Lua specs](../tests/lua) cover compositor logic. The [QEMU guide](../tests/qemu/README.md) covers a real Arch login, installation, compositor rendering and package updates in a disposable guest. The [validation workflow](../.github/workflows/validate.yml) lists dependencies and required suites.

Write technical documentation and developer comments in English. At a public entry point, describe who calls it, what it accepts and what the caller can observe on failure. Inside a function, explain decisions a reader cannot infer from its name, such as why a callback checks its generation or why the journal must be flushed before moving a file. Preserve third-party license notices and update `licenses/README.md` when adding components.

## Working with the repository

Review `git diff` before publishing because linked configuration directories can contain local paths or runtime-generated changes. Commit intended local edits before using the updater. Test upstream changes with Velora's settings and installation workflow.

## Wi-Fi, VPN and Bluetooth

See [the Wi-Fi guide](wifi.md) for password retries, cancellation and profile persistence.

`velora-connectivityd` talks to NetworkManager, BlueZ, obexd and the Secret Service over D-Bus. It exchanges JSON lines with the shell over stdin and stdout. `services/ConnectivityBackend.qml` keeps the process running. The panel starts it with `--agents` to answer password, pairing and file requests. Settings starts its own daemon with those agents disabled. [Wire protocol](../tools/velora-connectivityd/src/protocol.rs)

- Raise `PROTOCOL_VERSION` in `protocol.rs`, and `protocolVersion` in `ConnectivityBackend.qml`, on any change the other side has to know about. A shell updated without its daemon then says so instead of misreading it.
- Passwords travel over stdin and D-Bus only. `secret::Secret` has no `Serialize` and a redacted `Debug`, so a log line or snapshot can't carry one by accident. Never put one on a command line.
- Edits are applied onto the profile as NetworkManager holds it (`nm/form.rs`), so settings the form doesn't cover are kept. An update without its secrets clears them, which `settings_with_secrets` is for.
- Strings from the daemon reach people through `Translation.tr`. Add a `ru_RU` entry for each new message and run `tests/test_connectivity_qml.py` to verify it.

Tests run the daemon against stand-ins on a private bus with service activation disabled. `tests/test_connectivity_pages.py` adds the Settings pages in Quickshell. The live test below reads the host's NetworkManager state and exercises a temporary profile with automatic connection disabled.

```bash
cargo test --manifest-path tools/Cargo.toml -p velora-connectivityd --test live -- --ignored --test-threads=1
```
