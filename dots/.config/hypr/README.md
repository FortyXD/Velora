# Hyprland configuration

Hyprland starts with [hyprland.lua](hyprland.lua). Its `require` calls show the order in which shipped defaults, personal settings and generated files take effect. For example, Velora loads the window mode before application rules so an application can override a mode's default placement. It loads saved monitor settings after the compatibility files so the last layout chosen in Settings takes effect.

| What you are changing | Where it comes from |
| --- | --- |
| Session startup | [execs.lua](hyprland/execs.lua) registers the compositor startup callback. [start-shell.sh](hyprland/scripts/start-shell.sh) starts the Quickshell supervisor. Personal autostart commands go in [custom/execs.lua](custom/execs.lua). |
| Layout, input and window rules | [general.lua](hyprland/general.lua) supplies the base options. [window_mode.lua](hyprland/window_mode.lua) selects tiling, floating or canvas behavior. [rules.lua](hyprland/rules.lua) contains application-specific defaults. |
| Shortcuts | [keybinds.lua](hyprland/keybinds.lua) registers the default bindings and loads [custom/keybinds.lua](custom/keybinds.lua). [keymap.lua](hyprland/keymap.lua) applies saved remaps and publishes the shortcuts displayed by Settings and the cheat sheet. |
| Touchpad gestures | [gestures.lua](hyprland/gestures.lua) merges defaults with the actions saved by the [gesture editor service](../quickshell/ii/services/GestureSettings.qml). It records the result of each registration in the runtime manifest. |
| Settings-generated overrides | The [settings service](../quickshell/ii/services/HyprlandSettings.qml) stores the user's choices in `custom/shell_settings.json` and generates `custom/shell_settings.lua`. Put hand-written compositor options in [custom/general.lua](custom/general.lua). |
| Screen idle and lock | [hypridle.conf](hypridle.conf) defines idle listeners. [hyprlock.conf](hyprlock.conf) configures the hyprlock screen. |

## Trace a missing shortcut

1. Find its ID or description in the built-in or custom bindings. Check [custom/variables.lua](custom/variables.lua) if an entire group of defaults is missing.
2. On the affected session, inspect `hyprctl configerrors` and `hyprctl binds`. A failure while loading Lua can prevent later registrations. Check the effective modifiers and key for a binding that appears there.
3. If the shortcut runs but is absent from the cheat sheet, inspect `$XDG_RUNTIME_DIR/folis-keybinds.json`. The registry publishes described bindings there. The filename is shared with the existing QML reader.
4. If a binding reaches the shell but nothing opens, follow its target into the [Quickshell source guide](../quickshell/ii/README.md). For session startup failures, the supervisor's restart behavior is covered in the [developer guide](../../../docs/development.md#diagnose-a-running-desktop).
