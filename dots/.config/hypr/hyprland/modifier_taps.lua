-- Modifier-only shortcuts commit through native release binds, preserving lock,
-- inhibitor and submap filtering. Layout switching additionally permits typing rollover.
local h = require("hyprland.helpers")
local M = {}
local names = {
    Super = { "Super_L", "Super_R" }, Ctrl = { "Control_L", "Control_R" },
    Alt = { "Alt_L", "Alt_R" }, Shift = { "Shift_L", "Shift_R" },
}
local codes = { [37] = "Ctrl", [105] = "Ctrl", [50] = "Shift", [62] = "Shift",
    [64] = "Alt", [108] = "Alt", [133] = "Super", [134] = "Super" }

function M.kind(key)
    for kind, keys in pairs(names) do
        if key == kind or key == keys[1] or key == keys[2] then return kind end
    end
end

function M.new()
    local self = { held = {}, taps = {}, armed = {}, pending = {}, dirty = false }
    local function held_kind(kind)
        for code in pairs(self.held) do if codes[code] == kind then return true end end
        return false
    end
    local function participating(tap)
        for kind in pairs(tap.mods) do if held_kind(kind) then return true end end
        return false
    end
    function self:cancel()
        self.armed = {}; self.pending = {}
        self.dirty = next(self.held) ~= nil
        for _, tap in ipairs(self.taps) do tap.cancelled = participating(tap) end
    end
    local function canvas_gesture()
        local native = hl.plugin and hl.plugin.velora
        return native and native.take_gesture and native.take_gesture()
    end
    local function reset_released_kind(code)
        for _, tap in ipairs(self.taps) do tap.shortcut_keys[code] = nil end
        local kind = codes[code]
        if kind and not held_kind(kind) then
            for _, tap in ipairs(self.taps) do
                if tap.mods[kind] then tap.cancelled = false end
            end
        end
        if next(self.held) == nil then self.dirty = false end
    end
    hl.on("input.keyboard.key", function(code, _, pressed)
        -- A release token belongs to this event only, even if the native bind was
        -- suppressed (for example by the session lock). Never replay it later.
        self.pending = {}
        if pressed ~= 0 and pressed ~= 1 then return end
        -- The raw hook runs BEFORE native keybind tracking applies this event.
        -- Reconcile old records first, then apply the event explicitly. Native
        -- tracking can recover Lua-only stale keys, not missing hardware events.
        if hl.is_key_down then
            local stale = {}
            for keycode in pairs(self.held) do
                if not hl.is_key_down(keycode) then stale[#stale + 1] = keycode end
            end
            if #stale > 0 then
                self:cancel()
                for _, keycode in ipairs(stale) do self.held[keycode] = nil end
                for _, keycode in ipairs(stale) do reset_released_kind(keycode) end
            end
        end
        if pressed == 0 then
            local was_held = self.held[code] ~= nil
            self.held[code] = nil
            for _, tap in ipairs(self.taps) do
                if was_held and tap.mods[codes[code]] and self.armed[tap] then
                    self.armed[tap] = nil
                    self.pending[tap] = true
                end
            end
            reset_released_kind(code)
            return
        end
        if self.held[code] then return end -- Duplicate press, not a new attempt
        local kind = codes[code]
        local same_kind_held = kind and held_kind(kind)
        if kind == "Super" then canvas_gesture() end
        self.held[code] = true
        if not kind then self.dirty = true end
        for _, tap in ipairs(self.taps) do
            if tap.rollover then
                if not participating(tap) then
                    tap.cancelled = false
                elseif not kind or not tap.mods[kind] then
                    tap.cancelled = true
                    -- Remember provenance until this key is released. Replacing
                    -- Alt_L with Alt_R must not turn a shortcut key into rollover.
                    if not kind then tap.shortcut_keys[code] = true end
                else
                    if next(tap.shortcut_keys) then tap.cancelled = true end
                    for keycode in pairs(self.held) do
                        local other = codes[keycode]
                        if other and not tap.mods[other] then tap.cancelled = true end
                    end
                end
                if tap.cancelled then self.armed[tap] = nil end
                -- Adding the other physical Shift/Alt is not a new logical chord.
                if kind and tap.mods[kind] and not same_kind_held then
                    local complete = not tap.cancelled
                    for mod in pairs(tap.mods) do if not held_kind(mod) then complete = false end end
                    self.armed[tap] = complete or nil
                end
            else
                -- Search and other modifier-only actions retain strict clean-tap
                -- semantics; layout rollover must not turn typing into Super taps.
                self.armed[tap] = nil
                local matches = not self.dirty
                for keycode in pairs(self.held) do
                    if not tap.mods[codes[keycode]] then matches = false end
                end
                for mod in pairs(tap.mods) do if not held_kind(mod) then matches = false end end
                if matches then self.armed[tap] = true end
            end
        end
    end)
    -- Retain physically held keys: a submap transition is not a keyboard release.
    -- Discard the old attempt, but allow a fresh press to complete a partial chord.
    -- A fully held chord cannot rearm until a required kind is released/repressed.
    hl.on("keybinds.submap", function()
        self:cancel()
        for _, tap in ipairs(self.taps) do tap.cancelled = false end
    end)
    function self:bind(mods, key, dispatcher, options, rollover)
        local tap = { mods = { [M.kind(key)] = true }, rollover = rollover == true,
            cancelled = false, shortcut_keys = {} }
        for _, mod in ipairs(mods) do tap.mods[mod] = true end
        self.taps[#self.taps + 1] = tap
        local release_options = {}
        for name, value in pairs(options) do release_options[name] = value end
        release_options.release = true
        release_options.ignore_mods = true
        release_options.transparent = true
        release_options.non_consuming = true
        release_options.repeating = nil
        -- Physical codes avoid Hyprland's exact-sided-modifier matching: releasing
        -- Shift_L must still commit when Shift_R is also down (and vice versa).
        for keycode, kind in pairs(codes) do
            if tap.mods[kind] then
                local handle
                local function released()
                    if tap.mods.Super and canvas_gesture() then self:cancel(); return end
                    if not self.pending[tap] then return end
                    self.pending[tap] = nil
                    -- Native releases use the submap at PRESS. Also require the
                    -- owning submap now, so a retained Alt cannot escape capture.
                    if not handle.submap_universal and hl.get_current_submap() ~= handle.submap then return end
                    if type(dispatcher) == "function" then dispatcher() else hl.dispatch(dispatcher) end
                end
                handle = h.bind("", "code:" .. keycode, released, release_options)
            end
        end
    end
    return self
end
return M
