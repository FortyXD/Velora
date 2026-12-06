# Login and file previews

`velora install --login-theme velora` opts into the Autumn GDM appearance.
New GDM setups select this appearance automatically. Use `--login-theme keep` to retain the standard appearance. The installer remembers that choice for updates.
`velora greeter status` reports support and installation state.
`velora greeter restore` restores the original files and returns the saved choice
to `keep`. Changes appear on the next GDM start; installation does not end a session.

These features arrive through the normal **Settings > General > Software Update**
flow or `velora update`; there is no separate administration panel. Dolphin's
toolbar, the file-dialog addon, File Preview and KDE preferences are installed in
the user's home directory. Administrator authorization is needed for missing
system packages, the first GDM opt-in, or changed system resources. An unchanged
GDM installation and already configured system services are checked without
privileges and skipped on repeat updates. Package installations managed by pacman
still require its normal authorization. No passwordless root helper is installed.

**Install update** starts a user service and displays progress directly in Settings,
without opening a terminal. Closing Settings does not interrupt installation;
reopening the page restores its progress and result. The GUI reconciles dependencies
for the saved component selection, including installations originally bootstrapped
with `--skip-packages`. A normal graphical password prompt is opened by sudo only
when authorization is required; Velora never stores that password. Errors and
cancelled authorization leave a **Retry update** button. Retrying also finishes an
installation whose source download already succeeded. Progress and a private log
are stored in `~/.local/state/velora/gui-update.json` and `gui-update.log`.

The extension runs in GDM on stable GNOME Shell **51.x** releases, including 51.2.
Other major versions and prereleases use the standard login. Native GDM authentication, user and
session selection, keyboard layout, accessibility and power controls remain in
GNOME. System assets live under `/usr/share/gnome-shell/extensions/velora-greeter@velora`;
the original configuration backup is `/var/lib/velora/greeter`. No GNOME library,
PAM configuration or compiled shell resource is replaced. Autumn is the fallback
background. Opting into this theme also installs automatic wallpaper synchronization
for the installing account. Existing Velora GDM installations receive the bridge
through the same update button, with normal authorization once for its system files.
Subsequent wallpaper changes require no password or terminal commands.

Under **Wallpaper > Login screen wallpaper**, enable **Use desktop colors on the
login screen** to apply the designated account's Material colors to the login
dialog, logo, selection and controls. This is independent of wallpaper sync.
The bridge carries nine RGB colors. Turning the setting off restores Autumn.

**Use desktop wallpaper on the login screen** controls wallpaper synchronization. Disabling it
returns to Autumn and deletes the generated wallpaper copies. The login background
is public to all users of the computer. It follows one designated account; an update
from another account does not change that ownership. Velora wallpaper changes and
GNOME's `picture-uri`, `picture-uri-dark` and light/dark preference are observed
automatically. In **Settings → Lock screen → Background and motion**, choose independent files for the lock and login screens or select **Same as lock screen**. The lock screen loops a GIF, animated WebP or muted video at its original duration. For GDM the bridge prepares a poster and up to eight seconds of animation at 8 fps, using 512 × 288 pixel frames. The original media stays in the user session. The bridge accepts local files up to 64 MiB.
Missing or unsupported files retain the last working background.
**Animate built-in wallpapers on the login screen** also renders the selected
Aurora, Liquid, Neon grid or Dunes preset with the desktop colors, speed and
frame rate. The bridge carries a preset index, playback settings and four RGB
colors alongside the still image. This is off by default. GDM uses the still image when animations
are disabled or the preset is unavailable. Media animation pauses with the power saver.

The bridge has two separate processes:

- A user service observes settings, debounces changes and decodes images inside
  bubblewrap with no network or home access, just the opened input. Limits cover
  input size (64 MiB), decoded dimensions (24 million source pixels), memory, CPU
  and elapsed time. Output is bounded RGB, at most 2560×1600, without metadata.
- A socket-activated system service runs as the non-login `velora-greeter-sync`
  account, **not root**. Kernel socket credentials must match the configured UID;
  logind must report an active local graphical session with no locked hint. This
  is account-based authorization, not a guarantee that the sending process itself
  originated at the local keyboard. No active local graphical session means refusal.
  The service accepts only bounded appearance data or a reset request, never source paths,
  URLs, commands or compressed images. It checks the session again before publication.

The service can write only `/var/lib/velora-greeter`, applies fixed blur/dimming,
and atomically publishes immutable JPEG names and `current.json`. It retains the current and previous posters and their animation atlases. The GDM extension watches that manifest, validates filenames, and
falls back to bundled Autumn when no valid image is available. The daemon exits
after 30 seconds idle; the user watcher uses settings notifications and a 15-second
fallback for session activation or editing an existing image. Broken images are
not repeatedly decoded until the input changes. No sudoers or polkit exemption is
installed. Original system configs and startup drop-ins are backed up and restored
by `velora greeter restore`; restoration also stops both services and deletes the
generated images. The disabled non-login system account is retained to avoid UID reuse.

Dolphin gains its native Create Folder action before the menu button. The Velora
Qt6 generic plugin pins KIO's existing action at the right edge of file dialogs,
including KDE portal dialogs. It uses KDE's normal operation and error handling.
Session environment and a user service override load the plugin. Reopen running
Dolphin instances and start a new desktop session after first installation.

Dolphin's hover selection toggles are off by default. Git status badges remain
opt-in under Dolphin's version-control plugins; installation and updates no longer
enable the Git plugin automatically. These marks are independent of AI search.

`velora preview PATH...` opens a separate File Preview window. Space or Escape
closes it, Left/Right switches files, and Enter opens the current file in its
default application. Dolphin's File Preview service action uses Space; its previous
selection-mode shortcut moves to Shift+Space. Text fields keep ordinary typing.
Images, GIF, video, audio, PDF, bounded text and archive listings are supported.
Video starts muted; audio waits for Play. Unsupported or damaged files retain an
Open action and metadata. PDF rendering and archive listing run in bounded child
processes; archives are never extracted.

### Desktop widgets

Open **Settings → Widgets** or right-click the wallpaper and choose **Add widget**.
**Same widgets on all screens** starts enabled. The map shows one desktop.
Adding a widget, pinning a file, or moving a card updates every connected
screen. Turn the switch off beside **Arrange on desktop** to arrange each
monitor independently. The first split gives each screen its own copies.
Velora remembers both layouts when you switch back. Previously configured
per-monitor layouts are available in the separate mode.

In the separate layout, drag a card to either display, or select it and use
**Move to** or **Duplicate to** for a specific monitor. Right-click a widget
on the desktop or its map and choose **Delete widget** to remove it.
The card follows the pointer as you drag and settles into place on release.
Cards of the same size share a width. Place two cards in a column or row by
dragging until their edges line up with a guide, on the desktop or on the map.
The same guides align a card with the edges or center of a visible bar block.
A horizontal bar guides columns and a vertical bar guides rows. The block
you line up with is outlined as you drag.
Drop an existing card outside all monitor frames on the map to remove it.
Press **Escape** before releasing to keep it. In a separate layout this
removes the card from its source monitor. In a shared layout it removes the
card from all screens.
On the desktop, hold **Super** and drag the visible part of a card. Release to
save the position or press **Escape** to cancel. **Arrange widgets** lets you
use the mouse or arrow keys without holding Super.

The map stays in place as you scroll through the catalog or the selected
widget's settings. **Enlarge screen preview** shows the selected monitor
on its own. **Collapse preview** restores the full map. Select a card or choose it from the list below the map to edit that
instance. **Emptiest spot** and **Busiest spot** move the card to an area
of the wallpaper with less or more detail. It keeps that spot as you move
other cards.

Search the catalog by name or purpose and use **+** to add the widget to the
selected display. New widgets share the dock's background color and opacity.
Under **Widget appearance**, the **Style** picker applies to the selected
copy. It includes **Same as dock**, **Tonal**, **Surface**, **Transparent**,
**Outlined**, **Classic** and the theme accent colors. **Custom style** opens
the background, accent, design and corner controls. The copy remembers its
custom settings when you switch styles. Catalog previews use
sample data and stay still without starting sensors or opening your files.

Drop files and folders from Dolphin onto a **File shelf** to pin links to them.
You can also choose **Pin a folder** from the shelf's actions or its settings.
In **Folder** or **File shelf**, right-click an entry to open it, preview it
or copy its path. With an entry selected, **Space** opens File Preview and
**Enter** opens the file.
Each shelf keeps its own links and labels, including after duplication. A
**Folder** widget follows the contents of one directory. **Tasks** shares its
list with the sidebar. In **Favorite applications**, click **+** to search
installed apps and check or uncheck them. The launcher shares these favorites.
**Audio spectrum** draws a live curve from the current audio output, with
bass on the left and treble on the right. The curve settles when playback stops.

Official KDE packages provide Git integration, video/document thumbnails and
Filelight disk usage analysis. Existing KDE settings are supplemented. The KDE
palette is applied from Velora's generated colors without requiring KWin or a
separate theme daemon; disabling Qt application theming still takes precedence.

On Hyprland 0.57.0, window thumbnails use a separate `grim -T` capture broker.
Stable window IDs distinguish identical titles. The first capture uses the
window dimensions supplied by Hyprland and corrects for output scaling or
resizing from the returned image. Two captures can run at once. First frames
take priority over updates, with the selected Alt+Tab window first. Four
captures can start in an initial burst. The shared budget then replenishes at
sixteen starts per second. Moving windows refresh at up to 8 FPS, static windows
settle at two polls per second, and energy saving takes one frame.

Alt+Tab prepares thumbnails on the first keypress. The dock, workspace bar
and Waffle start preparing on hover. When the popup opens, every window in the
current group is selectable. Each card shows its own title and icon until its
image is ready. Moving to another app immediately switches the group. An
individual capture failure leaves that window selectable while capture retries.

Decoded images for the eight most recently viewed windows are shared across
these surfaces for up to 30 seconds after use. Reopening a popup can show its
last image while a fresh capture runs. A new image replaces the previous one
after decoding. Identical captures skip encoding and disk writes. Capture
stops and private frame files are removed when the last subscriber leaves.
Closing a source window discards its cached image, and locking clears the cache.

See [QEMU scenarios](../tests/qemu/README.md) for guest setup, signed regression
packages, snapshots, assertions and screenshot collection.


### Free windows and the infinite canvas

Select a tile in **Settings → Desktop → How windows behave**, then open
**Window settings**. Dwindle has controls for splits and resizing. Master
has controls for the main area and the stack. Free windows has controls for
remembering window geometry, snapping to nearby edges and dragging into snap
layouts. Infinite canvas has controls for wheel zoom, the navigation minimap
and its fit and reset shortcuts. **All window modes** contains the shared
border and focus settings.

In Free windows, use the title bar or Alt+Space to minimize, maximize, restore
or close a window. The dock, taskbar and Alt+Tab can restore it. Super+Down restores a
maximized window and minimizes a free window. Super+Z opens snap layouts.
Drag the title bar to a side for half the screen, a corner for a quarter, or the
top to maximize. A highlight shows the destination while you hold the mouse.
You can also hold Super and drag any part of the window with the left mouse
button. If the title ends up offscreen, Velora brings it back into reach.
Each Wayland window can draw its own header or request a Velora title bar.
Brave and VS Code keep their built-in controls by default. XWayland windows
use their Motif hints and GTK frame extents. Changing a window's decoration
preference updates the frame while it is open. Alt+Space offers a per-app override.

On the infinite canvas, the workspaces and monitors look at one shared plane.
Hold Super (the Windows key) while navigating. With a mouse, press the scroll
wheel and drag to move around, or turn the wheel to zoom around the pointer.
On a touchpad, slide two fingers to move around or pinch to zoom.
The desktop shows these gestures when you enter the canvas and in **Window settings**.
Super+Home frames the open windows and Super+End returns to
100%. Super+left drag moves a window and Super+right drag resizes it. A minimap
appears during navigation. Maximizing uses the active monitor's work area.

The canvas saves each camera and the positions of each application's windows in
`$XDG_STATE_HOME/velora/windows.json`. Free windows stores its per-window
geometry in `window-geometry.lua` in the same directory, normally
`~/.local/state/velora/`. Reopening an application restores its window
positions. The installer uses a matching native module for Hyprland 0.57.x
or builds one against the installed headers. Free windows also supports the
window menu, panel and compositor shortcuts when the module is unavailable.

## Velora application themes

With **Settings → Appearance → Terminal colors → Color the terminal** enabled, btop and tmux follow the wallpaper palette. Changing wallpapers updates the graphs and selection in an open btop and the status line, borders and copy mode in existing Velora tmux sessions. Both use the terminal's light or dark palette, including **Keep the terminal dark**.

btop uses **Velora** on a fresh installation or when migrating its stock theme. To switch from a personal theme, select **Options → Color theme → Velora** in btop.

Kate offers **Velora** under **Configure Kate → Color Themes**. The installer selects it for a standard automatic Breeze setup. A fresh neofetch setup starts with Velora branding. To use it with an existing configuration, run `neofetch --config "${XDG_CONFIG_HOME:-$HOME/.config}/neofetch/velora.conf"`.
