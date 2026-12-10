"""Exercise the real Lua discovery code without reading events or changing Hyprland."""
import shutil
import subprocess
from pathlib import Path
import unittest

PROJECT = Path(__file__).resolve().parents[1]
MODULE = PROJECT / 'dots/.config/hypr/hyprland/touchscreen.lua'
LUA = shutil.which('lua')


class TouchscreenMappingTests(unittest.TestCase):
    def test_defaults_load_before_user_overrides(self):
        config = (PROJECT / 'dots/.config/hypr/hyprland.lua').read_text()
        self.assertLess(config.index('require("hyprland.touchscreen").setup()'),
                        config.index('require("custom.general")'))
        self.assertIn('dont_load_default_general', config)

    @unittest.skipUnless(LUA, 'Lua is not installed')
    def test_discovery_and_application(self):
        result = subprocess.run([LUA, '-', str(MODULE)], input=r'''
local module = dofile(arg[1])
local function device(name, event)
    return 'N: Name="' .. name .. '"\nH: Handlers=mouse0 ' .. event .. ' \n\n'
end
local devices = device("Built-In Touch, Sensor", "event6")
    .. device("USB Touch", "event7") .. device("Touchpad", "event8")
local files = {
    ["/sys/class/input/event6/dev"] = "13:70\n",
    ["/sys/class/input/event7/dev"] = "13:71\n",
    ["/sys/class/input/event8/dev"] = "13:72\n",
    ["/run/udev/data/c13:70"] = "E:ID_INPUT_TOUCHSCREEN=1\nE:ID_INTEGRATION=internal\n",
    ["/run/udev/data/c13:71"] = "E:ID_INPUT_TOUCHSCREEN=1\nE:ID_INTEGRATION=external\n",
    ["/run/udev/data/c13:72"] = "E:ID_INPUT_TOUCHPAD=1\nE:ID_INTEGRATION=internal\n",
}
local function read(path) return files[path] end
for _, panel in ipairs({"eDP-1", "eDP-2", "LVDS-1", "DSI-1"}) do
    local mappings = module.discover(devices, {"HDMI-A-1", panel}, read)
    assert(#mappings == 1, "only the internal touchscreen should be mapped")
    assert(mappings[1].name == "built-in-touch--sensor", "Hyprland name normalization")
    assert(mappings[1].output == panel, "detect the panel connector, do not hard-code eDP-1")
end
assert(#module.discover(devices, {"HDMI-A-1"}, read) == 0, "no built-in panel")
assert(#module.discover(devices, {"eDP-1", "DSI-1"}, read) == 0, "ambiguous panels")
assert(#module.discover(devices, {"eDP-1"}, function() return nil end) == 0, "missing metadata")
local duplicate = devices .. device("Built-In Touch, Sensor", "event9")
assert(#module.discover(duplicate, {"eDP-1"}, read) == 0, "ambiguous device names")
local normalized_collision = device("Built In Touch, Sensor", "event6")
    .. device("Built,In Touch, Sensor", "event9")
assert(#module.discover(normalized_collision, {"eDP-1"}, read) == 0, "normalized names collide")
local suffix_collision = device("touch", "event7") .. device("touch", "event9")
    .. device("touch-1", "event6")
assert(#module.discover(suffix_collision, {"eDP-1"}, read) == 0,
    "raw names must not target a suffix allocated to another device")
assert(#module.discover(device("USB Touch", "event7"), {"eDP-1"}, read) == 0,
    "external-only touchscreen must not be mapped")
files["/run/udev/data/c13:70"] = "E:ID_INPUT_TOUCHSCREEN=1\n"
assert(#module.discover(devices, {"eDP-1"}, read) == 0, "unknown integration is not internal")
files["/run/udev/data/c13:70"] = "E:ID_INPUT_TOUCHSCREEN=1\nE:ID_INTEGRATION=internal\n"

-- Exercise setup with fake filesystem data, then apply a normal user override.
files["/proc/bus/input/devices"] = devices
files["/sys/class/drm/card0-eDP-2/status"] = "connected\n"
files["/sys/class/drm/card0-HDMI-A-1/status"] = "connected\n"
files["/sys/class/drm/card0-DSI-1/status"] = "disconnected\n"
local original_open, original_popen = io.open, io.popen
io.open = function(path)
    if not files[path] then return nil end
    return {read = function() return files[path] end, close = function() end}
end
io.popen = function(command)
    assert(command == "ls -1 /sys/class/drm 2>/dev/null")
    local connectors = {"card0", "card0-eDP-2", "card0-HDMI-A-1", "card0-DSI-1", "renderD128"}
    local i = 0
    return {lines = function() return function() i = i + 1; return connectors[i] end end,
            close = function() end}
end
local rules = {}
hl = {device = function(spec) rules[spec.name] = spec.output end}
module.setup()
assert(rules["built-in-touch--sensor"] == "eDP-2", "apply per-device default")
assert(rules["usb-touch"] == nil and rules["touchpad"] == nil, "leave other devices untouched")
hl.device({name = "built-in-touch--sensor", output = "HDMI-A-1"})
assert(rules["built-in-touch--sensor"] == "HDMI-A-1", "later user override wins")
-- Missing metadata sources are a no-op, not a configuration error.
local function unexpected() error("must not configure a device") end
hl.device = unexpected
files["/proc/bus/input/devices"] = nil
io.popen = unexpected
module.setup()
files["/proc/bus/input/devices"] = devices
io.popen = function() return nil end
module.setup()
io.open, io.popen = original_open, original_popen
''', capture_output=True, text=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


if __name__ == '__main__':
    unittest.main()
