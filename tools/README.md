# Native desktop components

Use the shell service's command name to find the native implementation. The [Cargo workspace](Cargo.toml) builds the Rust services together. The offline translator has a separate manifest and lockfile. The Qt and Hyprland plugins use CMake.

| UI feature or artifact | Start reading | What crosses the boundary |
| --- | --- | --- |
| Shell helper commands | [velora-helper dispatcher](velora-helper/src/main.rs) | The subcommand selects the module. Each handler owns its arguments, output format and exit status. |
| Widget placement and screenshot selection | [image_analysis](velora-helper/src/image_analysis) | `region` finds a place for a widget on a wallpaper. `find-regions` proposes object bounds in a screenshot. Both share the RGB decoding and resizing code. |
| Window thumbnails and recording | [previews.rs](velora-helper/src/previews.rs), [recorder](velora-helper/src/recorder) | The thumbnail broker streams frames for current subscriptions. The recorder owns the recording process, audio sources and capture state. |
| Colors, battery history and file conversion | [palette](velora-helper/src/palette), [power](velora-helper/src/power), [toolbox](velora-helper/src/toolbox) | These modules apply generated palettes, aggregate battery samples and run file jobs requested by QML. |
| Chat history and Lens setup status | [desktop_state.rs](velora-helper/src/desktop_state.rs) | The helper dispatches these commands to its sibling executable `velora-desktop-state`. Keep both binaries together when testing an installation. |
| Wi-Fi, VPN and Bluetooth | [connectivity protocol](velora-connectivityd/src/protocol.rs), [request dispatch](velora-connectivityd/src/service.rs) | A shell process sends JSON lines over stdin. The daemon talks to NetworkManager and BlueZ over D-Bus and sends replies, snapshots and prompts over stdout. [Test stand-ins](velora-connectivity-fakes/src) supply these interfaces on a private bus. |
| Lens search | [socket server and bridge](velora-searchd/src/main.rs), [engine](velora-searchd/src/engine.rs) | The shell bridge connects to the user service. The engine owns indexing policy and the encrypted store. Extraction and model inference run in [workers](velora-searchd/python). |
| Desktop assistant | [stdio server](velora-agentd/src/main.rs), [task](velora-agentd/src/task.rs), [transactions](velora-agentd/python/transactions.py) | A submission gets a task and transaction ID. Approvals and cancellation refer to that work. The journal records which changes can be rolled back. |
| Offline translation | [translator](velora-translate/src/main.rs) | Each input line carries an ID, source and target languages and text. The worker replies with the same ID and either text or an error. |
| Window decorations and infinite canvas | [plugin.cpp](velora-windows/plugin.cpp), [canvas.cpp](velora-windows/canvas.cpp) | Lua invokes operations registered with Hyprland. The canvas maps stored window rectangles through a camera for rendering and hit testing. |
| Compositor debug display | [hud.cpp](velora-debug-hud/hud.cpp), [resource sampler](velora-helper/src/debug_monitor.rs) | The plugin sends frame events to the panel. The separate sampler supplies CPU, GPU and process measurements. |
| KDE file dialogs | [Qt plugin](velora-file-dialog/plugin.cpp) | The generic plugin locates the KIO dialog's existing folder action. The installer also configures the environment of the KDE portal service. |

The archive recipe and installer determine which of these binaries a user receives. A successful local Cargo build puts executables in `tools/target/`. The installed shell can still be launching an older copy from `~/.local/bin`. Check the wrapper used by the failing service and compare both binaries before investigating its protocol. [Installer and diagnostics guide](../docs/development.md)

To browse the Rust module and function documentation locally, run the following command from the repository root. Open `tools/target/doc/velora_helper/index.html` for the helper's command dispatch and image analysis algorithms.

```sh
cargo doc --locked --workspace --no-deps --document-private-items --manifest-path tools/Cargo.toml
```
