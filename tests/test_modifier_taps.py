"""Exercise the shipped modifier-tap handler, without sending input to the desktop."""
import json
from pathlib import Path
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]
LUA = shutil.which('lua')
PRELUDE = r'''
package.path = SOURCE .. '/dots/.config/hypr/?.lua;' .. package.path
local hooks, binds, down, pressed_submaps, dispatched = {}, {}, {}, {}, {}
local submap, definition_submap, locked = 'global', 'global', false
hl = {
    on = function(event, callback)
        hooks[event] = hooks[event] or {}
        table.insert(hooks[event], callback)
    end,
    is_key_down = function(code) return down[code] == true end,
    get_current_submap = function() return submap end,
    dispatch = function(action) dispatched[#dispatched + 1] = action end,
}
package.preload['hyprland.helpers'] = function() return {
    bind = function(mods, key, callback, options)
        local handle = {key = key, callback = callback, options = options, submap = definition_submap,
            submap_universal = options.submap_universal == true}
        binds[#binds + 1] = handle
        return handle
    end,
} end
local tracker = require('hyprland.modifier_taps').new()
tracker:bind({'Alt'}, 'Shift', 'layout', {}, true)
tracker:bind({}, 'Super', 'search', {})
local function emit(event, ...)
    for _, callback in ipairs(hooks[event] or {}) do callback(...) end
end
local function input(code, pressed)
    -- Hyprland emits the raw hook before native keybind handling updates down-state.
    emit('input.keyboard.key', code, 0, pressed and 1 or 0)
    if pressed then
        down[code] = true
        pressed_submaps[code] = submap
    else
        for _, bind in ipairs(binds) do
            if bind.key == 'code:' .. code and bind.options.release
                and (bind.submap_universal or bind.submap == (pressed_submaps[code] or submap))
                and (not locked or bind.options.locked) then bind.callback() end
        end
        down[code] = nil
        pressed_submaps[code] = nil
    end
end
local function press(code) input(code, true) end
local function release(code) input(code, false) end
local function change_submap(value)
    submap = value
    emit('keybinds.submap', value)
end
local function count(action)
    local result = 0
    for _, value in ipairs(dispatched) do if value == action then result = result + 1 end end
    return result
end
local function expect(action, expected)
    assert(count(action) == expected, action .. ': expected ' .. expected .. ', got ' .. count(action))
end
'''


@unittest.skipUnless(LUA, 'needs Lua')
class ModifierTapTests(unittest.TestCase):
    def run_lua(self, probe):
        source = 'local SOURCE = ' + json.dumps(str(ROOT)) + '\n' + PRELUDE + probe
        result = subprocess.run([LUA, '-'], input=source, text=True, capture_output=True)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_all_alt_shift_sides_and_press_release_orders(self):
        self.run_lua(r'''
local expected = 0
for _, alt in ipairs({64, 108}) do
    for _, shift in ipairs({50, 62}) do
        for _, reverse_press in ipairs({false, true}) do
            for _, reverse_release in ipairs({false, true}) do
                press(reverse_press and shift or alt); press(reverse_press and alt or shift)
                release(reverse_release and shift or alt); release(reverse_release and alt or shift)
                expected = expected + 1
                expect('layout', expected)
            end
        end
    end
end
''')

    def test_typing_rollover_does_not_poison_repeated_chords(self):
        self.run_lua(r'''
press(38); press(64); press(50); release(38); release(50)
expect('layout', 1)
for i = 2, 6 do
    press(50); release(50)
    expect('layout', i)
end
release(64)
expect('layout', 6)
''')

    def test_shortcut_key_cancels_even_after_it_is_released(self):
        self.run_lua(r'''
for _, key in ipairs({23, 38, 53}) do
    press(64); press(50); press(key); release(key); release(50); release(64)
end
expect('layout', 0)
''')

    def test_cancelled_chord_can_be_retried_without_releasing_alt(self):
        self.run_lua(r'''
press(64); press(50); press(23); release(23); release(50)
expect('layout', 0)
press(50); release(50)
expect('layout', 1)
release(64)
expect('layout', 1)
''')

    def test_extra_modifier_does_not_arm_on_release(self):
        self.run_lua(r'''
press(37); press(64); press(50); release(37); release(50); release(64)
expect('layout', 0)
press(64); press(50); press(37); release(37); release(50); release(64)
expect('layout', 0)
''')

    def test_autorepeat_does_not_rearm_cancelled_chord(self):
        self.run_lua(r'''
press(64); press(50); press(23); release(23)
press(50); press(64)
release(50); release(64)
expect('layout', 0)
''')

    def test_super_shortcut_does_not_open_search_on_release(self):
        self.run_lua(r'''
press(133); press(38); release(38); release(133)
expect('search', 0)
press(133); tracker:cancel(); release(133)
expect('search', 0)
press(133); release(133)
expect('search', 1)
''')

    def test_submap_transition_does_not_commit_pending_chord(self):
        self.run_lua(r'''
press(64); press(50); change_submap('capture'); change_submap('global')
release(50); release(64)
expect('layout', 0)
press(64); press(50); release(50); release(64)
expect('layout', 1)
''')

    def test_rollover_may_remain_held_until_after_commit(self):
        self.run_lua(r'''
press(38); press(64); press(50); release(50); release(64)
expect('layout', 1)
release(38)
expect('layout', 1)
''')

    def test_key_pressed_during_partial_chord_is_not_rollover(self):
        self.run_lua(r'''
press(64); press(38); release(38); press(50); release(50)
expect('layout', 0)
press(50); release(50); release(64)
expect('layout', 1)
''')

    def test_held_shortcut_key_cannot_become_rollover_on_retry(self):
        self.run_lua(r'''
press(64); press(50); press(23); release(50)
press(50); release(50)
expect('layout', 0)
release(23); press(50); release(50); release(64)
expect('layout', 1)
''')

    def test_mouse_cancellation_is_per_attempt(self):
        self.run_lua(r'''
press(64); press(50); tracker:cancel(); release(50)
expect('layout', 0)
press(50); release(50); release(64)
expect('layout', 1)
''')

    def test_second_physical_modifier_does_not_start_another_chord(self):
        self.run_lua(r'''
press(64); press(50); press(62); release(50)
expect('layout', 1)
press(50); release(62); release(50)
expect('layout', 1)
press(62); release(62); release(64)
expect('layout', 2)
''')

    def test_switching_modifier_sides_does_not_reclassify_shortcut_key(self):
        self.run_lua(r'''
press(64); press(50); press(53); press(108)
release(50); release(64)
press(50); release(50)
expect('layout', 0)
release(53); press(50); release(50); release(108)
expect('layout', 1)
''')

    def test_old_typing_is_not_permitted_for_super_search(self):
        self.run_lua(r'''
press(38); press(133); release(38); release(133)
expect('search', 0)
press(133); release(133)
expect('search', 1)
''')

    def test_submap_preserves_held_extra_modifiers(self):
        self.run_lua(r'''
press(37); change_submap('capture'); change_submap('global')
press(64); press(50); release(50); release(64)
expect('layout', 0)
release(37)
press(64); press(50); release(50); release(64)
expect('layout', 1)
''')

    def test_submap_cancels_old_attempt_but_allows_fresh_retry(self):
        self.run_lua(r'''
press(64); press(50); change_submap('capture')
release(50) -- Native release matching uses the submap at press, not current submap.
expect('layout', 0)
change_submap('global'); press(50); release(50); release(64)
expect('layout', 1)
''')

    def test_held_global_modifier_cannot_dispatch_in_another_submap(self):
        self.run_lua(r'''
for _, mode in ipairs({'capture', 'passthrough'}) do
    press(64); change_submap(mode)
    press(50); release(50); press(50); release(64); release(50)
    expect('layout', 0)
    change_submap('global')
end
''')

    def test_bind_owner_comes_from_handle_not_active_registration_submap(self):
        self.run_lua(r'''
submap = 'unrelated-active-submap'
definition_submap = 'custom'
tracker:bind({'Ctrl'}, 'Shift', 'custom-action', {}, true)
change_submap('custom')
press(37); press(50); release(50); release(37)
expect('custom-action', 1)
press(37); change_submap('global'); press(50); release(37); release(50)
expect('custom-action', 1)
''')

    def test_empty_root_submap_and_universal_bind(self):
        self.run_lua(r'''
definition_submap = ''
tracker:bind({'Ctrl'}, 'Shift', 'root-action', {}, true)
change_submap('')
press(37); press(50); release(50); release(37)
expect('root-action', 1)
definition_submap = 'custom'
tracker:bind({'Ctrl'}, 'Alt', 'universal-action', {submap_universal = true}, true)
change_submap('elsewhere')
press(37); press(64); release(64); release(37)
expect('universal-action', 1)
''')

    def test_both_alt_keys_commit_on_first_release_once(self):
        self.run_lua(r'''
press(64); press(50); press(108); release(64)
expect('layout', 1)
release(108); release(50)
expect('layout', 1)
''')

    def test_shortcut_key_provenance_survives_all_modifier_releases(self):
        self.run_lua(r'''
press(64); press(53); release(64)
press(64); press(50); release(50); release(64)
expect('layout', 0)
release(53)
press(64); press(50); release(50); release(64)
expect('layout', 1)
''')

    def test_preexisting_typing_survives_modifier_side_handoff(self):
        self.run_lua(r'''
press(53); press(64); press(50); press(108); release(50); release(64)
expect('layout', 1)
press(50); release(50)
expect('layout', 2)
release(108); release(53)
''')

    def test_suppressed_release_token_cannot_fire_on_other_member(self):
        self.run_lua(r'''
press(64); press(50)
locked = true; release(50)
locked = false; release(64)
expect('layout', 0)
press(64); press(50); release(50); release(64)
expect('layout', 1)
''')

    def test_missing_lua_release_does_not_poison_future_chord(self):
        self.run_lua(r'''
press(38)
down[38] = nil -- Native state was cleared, but Lua missed the release.
press(64); press(50); release(50); release(64)
expect('layout', 1)
''')

    def test_missing_lua_release_of_same_key_is_not_an_autorepeat(self):
        self.run_lua(r'''
press(64); press(50); tracker:cancel()
down[50] = nil
press(50); release(50); release(64)
expect('layout', 1)
''')

    def test_stale_reconciliation_never_commits_old_attempt(self):
        self.run_lua(r'''
press(64); press(50)
down[50] = nil
release(64)
expect('layout', 0)
press(64); press(50); release(50); release(64)
expect('layout', 1)
''')

    def test_stale_shortcut_key_is_removed_from_provenance(self):
        self.run_lua(r'''
press(64); press(50); press(53); release(50)
down[53] = nil
press(50); release(50) -- Conservative cancellation on reconciliation.
expect('layout', 0)
press(50); release(50); release(64)
expect('layout', 1)
''')

    def test_mouse_cancellation_of_partial_chord_is_not_forgiven(self):
        self.run_lua(r'''
press(64); tracker:cancel(); press(50); release(50)
expect('layout', 0)
press(50); release(50); release(64)
expect('layout', 1)
''')

    def test_canvas_gesture_does_not_open_search(self):
        self.run_lua(r'''
local gesture = false
hl.plugin = {velora = {take_gesture = function()
    local result = gesture; gesture = false; return result
end}}
press(133); gesture = true; release(133)
expect('search', 0)
press(133); release(133)
expect('search', 1)
''')

    def test_no_native_state_api_still_supports_typing_rollover(self):
        self.run_lua(r'''
hl.is_key_down = nil
press(38); press(64); press(50); release(38); release(50); release(64)
expect('layout', 1)
''')

    def test_native_release_bind_flags_and_lock_filtering(self):
        self.run_lua(r'''
for _, bind in ipairs(binds) do
    assert(bind.options.release and bind.options.ignore_mods and bind.options.transparent)
    assert(bind.options.non_consuming and not bind.options.repeating)
    assert(not bind.options.locked)
end
locked = true
press(64); press(50); release(50); release(64)
expect('layout', 0)
locked = false
press(64); press(50); release(50); release(64)
expect('layout', 1)
''')


if __name__ == '__main__':
    unittest.main()
