# Modifier-only layout switching

Velora's default Alt+Shift switches layouts on the first participating modifier
release, not on press. This leaves Alt+Shift+Tab and other shortcuts available.
The `keyboard.layout` action can be remapped in Settings. A configured XKB
`grp:` option still takes precedence; no saved keyboard preferences are migrated
or overwritten by this change.

## Gesture rules

Layout switching permits **typing rollover**: a letter already held before the
first chord modifier does not invalidate the chord. It may be released before or
after the modifiers. A letter pressed *after* a chord modifier is a shortcut,
not rollover, and cancels that attempt even if the letter is then released.

Cancellation lasts for an attempt, not until the whole keyboard is idle. Once a
required modifier kind has been released, a fresh press can start another attempt
while the other modifier remains held. A shortcut key still held from the failed
attempt does not become permissible rollover on retry, even after changing
modifier sides or releasing all modifiers. Its shortcut provenance lasts until
that key is released.

Examples (`down` / `up` denote physical events):

| Events | Layout switches |
| --- | --- |
| A down, Alt down, Shift down, A up, Shift up, Alt up | 1 |
| A down, Alt down, Shift down, Shift up, Alt up, A up | 1 |
| Alt down, Shift down, Tab down/up, Shift up, Alt up | 0 |
| Alt down, A down/up, Shift down/up, Alt up | 0 |
| Alt down, Shift down, Tab down/up, Shift up, Shift down/up, Alt up | 1, on the new Shift tap |

Both left/right sides and either press/release order work. Adding another physical
Shift while Shift is already held does not constitute a new chord. Release-only
events never arm an action. Duplicate press events do not refresh cancelled
attempts. Existing mouse/wheel interruption and canvas gesture handling remain.
Search on Super and other modifier-only actions keep their strict clean-tap
policy; they do not inherit layout-switching rollover.

## Event ordering and lifecycle

The raw `input.keyboard.key` hook observes XKB keycodes before Hyprland's native
keybind manager processes the event. The handler updates its own held state, then
passes a single-event release token to the native release binding. The binding
retains native session-lock, inhibitor and submap filtering. It also checks the
current submap against the returned keybind handle's owner: native release
matching alone uses the submap at press and could otherwise escape shortcut
capture. Universal bindings retain their universal scope. A suppressed token
cannot be replayed by releasing the other modifier later.

Native release listeners use the same physical XKB codes as the raw tracker.
Symbolic `Shift_L`/`Shift_R` bindings impose an exact-sided-modifier constraint in
Hyprland 0.57; that would suppress the first release when both Shift keys are
held. Numeric bindings avoid this mismatch without bypassing native filtering.

Submap changes discard attempts and release tokens, but do not pretend physically
held keys have been released. A new modifier press can begin a new attempt.

When `hl.is_key_down` is available, old held records are reconciled before each
new raw event. Any stale record invalidates the old attempt. The incoming event
is then applied explicitly because the native API still describes pre-event
state. This is event-driven: no timer, polling process or keyboard daemon.

The API is native keybind state, **not** a direct physical-keyboard query. This
cannot fix events missing from both trackers, distinguish two devices holding the
same keycode, or infer all keys held before a configuration reload. No such
guarantees are made. Reconciliation is optional for older Lua APIs; gesture
handling itself does not depend on it.

Ordering references for Hyprland 0.57.2:

- `src/config/lua/LuaEventHandler.cpp` (`input.keyboard.key` bridge)
- `src/managers/input/InputManager.cpp` (`onKeyboardKey`)
- `src/keybinds/Manager.cpp` (raw-event processing and native release filtering)
- `src/config/lua/bindings/LuaBindingsToplevel.cpp` (`is_key_down`)
- `src/keybinds/InputState.cpp` (native pressed records)

## Validation

Run the isolated tests (Lua must be installed):

```sh
python3 -m unittest discover -s tests -p 'test_modifier_taps.py' -v
python3 -m unittest discover -s tests -p 'test_shortcut_registry.py' -v
```

The adapter models the verified hook/native-release ordering, including a
session-lock-suppressed callback and submap-at-press release matching. It never
sends input to the desktop. The registry tests also exercise remapping, the XKB
guard, and strict Super behavior. CI installs Lua so these tests are not silently
skipped due to its absence.

Before shipping, also validate with an actual supported Hyprland session:

1. Keep a rollback path and use a disposable session or log-only test binding.
2. Exercise the sequences above, repeated Shift taps while Alt stays held, both
   modifier sides, and mouse/wheel cancellation.
3. Check that Alt+Shift+Tab still switches windows without switching layout.
4. Check search on Super, submap transitions, lock and shortcut inhibition.
5. Verify XKB `grp:` settings still prevent a second Lua layout switch.

The automated adapter tests do not replace this compositor-level smoke test.

### Recorded compositor smoke test

On 2026-12-03, the candidate passed **32/32 controlled scenarios** in Hyprland
0.57.2 (`11cbc6c577b84ffb1edf4df3fc5b6128c3ae6947`). A dedicated Wayland virtual
keyboard used a standard evdev/pc105 keymap and physical key events, with explicit
modifier-state updates. A disposable empty window and consuming bindings in two
temporary submaps isolated test input from applications. The unmodified candidate
module was loaded with an adapter retaining real `hl.on`, `hl.bind`, keybind
handles, `hl.is_key_down`, and native dispatch filtering. Actions incremented
counters instead of switching layouts or opening search.

Passed cases included all 16 side/press/release combinations, six rollover
switches with Alt retained, an old letter held through commit, Alt+Shift+Tab
cancellation, retry after cancellation, dual-side first-release behavior,
shortcut-key provenance across Alt-side handoff, strict Super behavior, explicit
cancellation, capture-submap escape prevention, and recovery after return.

The first setup attempt stopped before sending any keys because it used the old
`focuswindow` dispatcher; cleanup succeeded. The successful run used the current
Lua focus dispatcher. Both runs had an external cleanup watchdog and an emergency
exit binding. Afterward all 209 original bindings matched exactly, temporary
hooks/bindings/client were removed, the original submap was restored, no test
keys remained down, and XKB options and per-device layouts were unchanged. The
compositor's main-keyboard selection changed after virtual-device removal; this
is separate from per-device layout state.

This validates the event/release path for a Wayland virtual keyboard, **not** a
physical keyboard acceptance test, real lock/unlock, shortcut inhibition, mouse
or canvas input, or end-to-end layout switching. Those checks remain distinct;
the existing user's XKB switcher was not disabled for this smoke test.
