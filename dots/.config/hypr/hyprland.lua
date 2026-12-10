-- Hyprland 0.55+ Lua configuration.

-- Start with the shipped environment, then apply custom overrides. Keep the generated monitor
-- configuration late in the load order so saved display choices take effect.
require("hyprland.env")
require("custom.env")

local variables = require("custom.variables")

if not variables.dont_load_default_execs then
    require("hyprland.execs")
end

if not variables.dont_load_default_general then
    require("hyprland.general")
    require("hyprland.touchscreen").setup()
    pcall(require, "custom.previous_keyboard")
end

-- Free or tiled windows (Settings → Desktop → Windows). Before the rules, so a rule for a
-- particular app still wins over "every window floats".
require("hyprland.window_mode").load()

if not variables.dont_load_default_rules then
    require("hyprland.rules")
end

if not variables.dont_load_default_colors then
    -- Generated from the wallpaper (matugen); a new checkout starts without it
    if not pcall(require, "hyprland.colors") then
        require("hyprland.colors_default")
    end
end

if not variables.dont_load_default_keybinds then
    require("hyprland.keybinds")
end

-- Touchpad gestures, with the changes made in Settings → Mouse & touchpad
require("hyprland.gestures").setup()

require("custom.execs")
require("custom.general")
require("custom.rules")

-- Options changed in the settings app (Super+I). Generated, see custom/shell_settings.lua.
pcall(require, "custom.shell_settings")

local debug_overlay = hl.get_config("debug:overlay")
if debug_overlay == true or debug_overlay == 1 then
    local data = os.getenv("XDG_DATA_HOME") or (os.getenv("HOME") .. "/.local/share")
    local path = data .. "/velora/hypr/libvelora-debug-hud.so"
    local plugin = io.open(path, "rb")
    if plugin then
        plugin:close()
        hl.plugin.load(path)
    end
end

-- nwg-displays compatibility files, converted to Lua.
require("workspaces")
require("monitors")
-- Displays changed in the settings app. Generated, see custom/monitors.lua.
pcall(require, "custom.monitors")

require("hyprland.shellOverrides.main")
