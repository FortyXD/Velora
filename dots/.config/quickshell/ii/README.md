# Inside the desktop shell

Quickshell loads this directory as the configuration named `ii`. In imports such as `qs.services`, `qs` refers to this configuration root. A QML filename usually names the component instantiated by its callers. A file with `pragma Singleton` supplies one shared instance **per Quickshell process**.

| Start here | What it owns |
| --- | --- |
| [shell.qml](shell.qml) | The main panel process. Starts desktop services and loads the user's panel family once configuration is ready. |
| [panelFamilies](panelFamilies) | The list of surfaces each family creates and the conditions for loading them. |
| [modules/ii](modules/ii) | The **Velora** family. Each feature has a directory, such as `bar`, `overview`, `dock` or `appLibrary`. |
| [modules/waffle](modules/waffle) | The **Waffle** family. Its taskbar, Start menu and Action Center share backend services with Velora. Check its family loader to see which Velora panels it also uses. |
| [GlobalStates.qml](GlobalStates.qml) | Transient UI state such as whether the overview is open or the session is locked. |
| [modules/common](modules/common) | Shared settings, appearance, widget catalogs, reusable controls and panel surfaces. |
| [services](services) | Adapters between QML consumers and compositor events, devices, helper processes or files. |
| [settings.qml](settings.qml) and [modules/settings](modules/settings) | The standalone Settings window, its page registry and editors. The registry maps a page key to its component. |
| [onboarding.qml](onboarding.qml) and [modules/onboarding](modules/onboarding) | The separately launched setup assistant, its navigation state and pages. |
| [toolbox.qml](toolbox.qml) and [modules/toolbox](modules/toolbox) | Conversion, OCR and other file jobs. `ToolboxJob` reads progress from the native helper. |
| [scripts](scripts) | Installed entry points used by the shell. The `helper`, `lens-service`, `agent-service` and `connectivity-service` wrappers locate the native commands. |
| [defaults](defaults), [assets](assets) and [translations](translations) | Shipped presets, visual resources and UI strings. |

## Follow a change from Settings to a panel

1. Find the page key in `settings.qml` and open its editor in `modules/settings`. Find the property the editor assigns. For example, the resource settings write `Config.options.resources.keepWindowPreviews`.
2. The schema and file watcher are in [Config.qml](modules/common/Config.qml). Each process reads the user's `config.json` through the path resolved by [Directories.qml](modules/common/Directories.qml). If a change disappears after reopening Settings, check the file and the save diagnostic first.
3. Search for the property in the main panel. For window previews, `shell.qml` binds it to `WindowPreviews.preload`. The [preloader](services/WindowPreviewPreloader.qml) acquires a thumbnail, waits for decoding and releases the subscription. The [preview service](services/WindowPreviews.qml) merges requests from multiple views before calling the native helper.
4. If the setting survives a restart but one view still fails, inspect the consumer. [WindowThumbnail.qml](modules/common/widgets/WindowThumbnail.qml) handles the reusable view. The family-specific components decide when a view is visible.

Compositor settings have a separate path. [HyprlandSettings.qml](services/HyprlandSettings.qml) reads the effective values, tracks user overrides and emits Lua for Hyprland. The monitor, keybind and gesture editors have their own services. Use `hyprctl configerrors` after a reload when the file changed on disk but the compositor did not apply it.

## Follow a service request

Find the `Process.command` in the service, then follow that wrapper to the native command. Check how the service marks itself ready, where it correlates replies and what it does on process exit. For example, [ConnectivityBackend.qml](services/ConnectivityBackend.qml) checks the initial protocol version, delivers snapshots to the UI and completes outstanding request callbacks if the daemon exits. This explains how a page can open successfully while its device data is unavailable.

On a running desktop, `qs list -c ii -j` identifies the main instance. Read its recent output with `qs log -c ii -t 80`. For a separate Settings window, select its instance with `qs log --id INSTANCE_ID -t 80`.
