-- Default mappings for positively identified built-in touchscreens. External and
-- unknown devices keep Hyprland's behavior; custom.general can override these rules.
local M = {}

local function read(path)
    local file = io.open(path, "r")
    if not file then return nil end
    local text = file:read("a")
    file:close()
    return text
end

local function normalized(name)
    return name:lower():gsub("[ ,\n]", "-")
end

-- Keep discovery separate so tests need neither input-event access nor a compositor.
function M.discover(devices, outputs, read_file)
    local panels = {}
    for _, output in ipairs(outputs) do
        if output:match("^eDP%-") or output:match("^LVDS%-") or output:match("^DSI%-") then
            panels[#panels + 1] = output
        end
    end
    if #panels ~= 1 then return {} end

    local entries, counts = {}, {}
    for block in (devices .. "\n\n"):gmatch("(.-)\n\n") do
        local name = block:match('N: Name="([^"]+)"')
        local handlers = block:match("H: Handlers=([^\n]*)") or ""
        local event = handlers:match("%f[%w](event%d+)%f[%W]")
        if name then
            name = normalized(name)
            counts[name] = (counts[name] or 0) + 1
            if event then entries[#entries + 1] = { name = name, event = event } end
        end
    end

    local mappings = {}
    for _, entry in ipairs(entries) do
        -- Duplicate names acquire enumeration-dependent suffixes in Hyprland.
        -- Do not guess which physical device a suffix refers to.
        local base = entry.name:match("^(.-)%-[1-9]%d*$")
        local suffix_collision = base and counts[base] ~= nil
        if counts[entry.name] == 1 and not suffix_collision then
            local dev = read_file("/sys/class/input/" .. entry.event .. "/dev") or ""
            dev = dev:match("^(%d+:%d+)%s*$")
            local properties = dev and read_file("/run/udev/data/c" .. dev) or ""
            properties = "\n" .. (properties or "") .. "\n"
            if properties:find("\nE:ID_INPUT_TOUCHSCREEN=1\n", 1, true)
                and properties:find("\nE:ID_INTEGRATION=internal\n", 1, true) then
                mappings[#mappings + 1] = { name = entry.name, output = panels[1] }
            end
        end
    end
    return mappings
end

function M.setup()
    local devices = read("/proc/bus/input/devices")
    if not devices then return end
    -- Only constant paths are passed to the shell; device names are data, never commands.
    local listing = io.popen("ls -1 /sys/class/drm 2>/dev/null", "r")
    if not listing then return end
    local outputs = {}
    for connector in listing:lines() do
        local output = connector:match("^card%d+%-(.+)$")
        if output and (read("/sys/class/drm/" .. connector .. "/status") or ""):match("^connected%s*$") then
            outputs[#outputs + 1] = output
        end
    end
    listing:close()
    for _, mapping in ipairs(M.discover(devices, outputs, read)) do
        hl.device(mapping)
    end
end

return M
