# Changelog

## 0.2.3 — 2026-12-06

- Arrange desktop widgets per monitor. Add folders, file shelves, notes, timers, media, weather and system readings to a layout.
- Configure window layouts, touchpad gestures and workspace preview preloading. An optional performance overlay shows process and resource activity. Windows application support with Proton is opt-in.
- Package transactions survive terminal and session closure. The desktop respects shutdown inhibitors during updates. The installer can repair interrupted Arch installations.
- Saved Wi-Fi credentials and automatic reconnection are more reliable (#31). Settings loads pages on demand and offers an optional resident host, off by default (#33).
- Improve lock-screen text and session icons (#34), bound wallpaper decode memory (#35), make Alt+Shift layout switching reliable (#36) and restore terminal interrupt and clipboard behavior (#37).

## 0.2.2 — 2026-11-27

- Compare a desktop preset with the current setup before choosing which parts to apply. Wallpaper settings include recent backgrounds and previews of built-in animations. The lock screen and GDM greeter support separate backgrounds.
- Settings adds a storage explorer, keyboard and shortcut maps, and controls for default apps. Power analytics shows estimated per-application usage alongside measured battery discharge when available.
- Network settings can import VPN profiles and proxy subscriptions. The optional VPN component includes NetworkManager plugins and the sing-box engine.
- The opt-in local assistant can work with an attached folder, run approved tasks and use application accessibility controls. Model settings include context size, memory retention and optional preparation after login.
- The installer migrates personal settings to `~/.config/velora/` and preserves existing Velora files. Settings can run an update in the background and show its progress when reopened.
- GDM can use the desktop palette and shader wallpapers. The installer repairs incomplete dependencies on existing Hyprland installations and configures the Velora login screen. Thanks to @YakuninVladimir for #27, #28, #29 and #30.
- btop and tmux follow the terminal palette. Fresh neofetch configurations use the two-color Velora logo. The README recordings show the updated desktop.

## 0.2.1 — 2026-11-18

- Toolbox, File Preview, thumbnail management, recording, wallpaper palettes and battery analytics now use native Rust helpers. The sidebar's offline translator runs on demand and reuses its installed models.
- Notes creates copy buttons for the visible list entries and releases them when hidden. Long notes still support editing, selection and autosave.
- Added compositor window controls and touchpad gestures. Settings includes revised device, sound and notification controls, quiet hours and a theme palette editor. The lock screen, panel editor and window previews have also been updated.
- Interactive Zsh sessions share persistent history (#21). Explicit AUR choices override saved installer preferences and diagnostics report missing requested AUR packages (#22).
- Region recording suppresses hot corners until selection ends (#23). Wi-Fi credential prompts distinguish networks with different security settings, and concurrent profile changes are preserved (#24).

## 0.2.0 — 2026-11-13

- Fix repeated “Open with” prompts: save before opening, reuse remembered apps, preserve existing MIME associations and serialize concurrent changes.

- AI launcher results and local Lens indexing have separate switches, both off by default. Semantic/vector preprocessing and media analysis are opt-in; turning off file search stops its background service. Existing provider and model choices are preserved.
- Local assistance adds saved conversations, provider connections and reversible file operations with explicit approval. Choosing an installed model does not start inference.
- File Preview previews images, PDF, video, audio, text and archives. Native KDE file dialogs expose folder creation. New Dolphin configurations disable selection marks and do not enable Git status badges.
- Integrated PRs #12–19: icon alignment, optional tmux links and battery analytics, stable workspace previews, popup click behavior, tray deduplication and safer display arrangement changes.
- Installation includes the native services and file-dialog addon, optional Velora GDM styling and wallpaper synchronization. Graphical updates continue when Settings closes and allow retry after authorization is cancelled.
- Fixed stale CMake configuration after moving a checkout and duplicate first-run setup windows. Package dependencies include the compiled OpenSSL ABI and KDE/Qt runtime libraries.

## 0.1.5 — 2026-11-01

- The installer can detect and reuse a graphical login manager or offer to install one. Setup is optional; GDM is the default choice when none exists, with SDDM also available. Enabling a manager takes effect on the next boot without restarting the current session.
- Autumn tree is included locally for the first desktop and its preset preview, including offline startup. Existing wallpaper choices are preserved, and CJK fonts cover the welcome screen's Japanese and Korean text.
- Hardened remote-image handling, AI-rendered LaTeX, preset configuration serialization, private temporary files and credential transport. VPN exports use private files, Bluetooth receives preserve existing destinations, and runtime/native installation paths reject unsafe symlinks.
- Updated affected Python dependencies and verified the locked environment's compatibility.
- Screen recording stops correctly on an idle desktop and allows healthy encoders time to finalize their output. The cheatsheet fits smaller and portrait displays, and the default Hyprland shadow setting is valid.
- Package source snapshots retain native build inputs without Cargo build caches. Update setup repairs missing or stale timers, native helpers report command failures, and diagnostics fail when the required helper is missing.

## 0.1.4 — 2026-10-31

- Installation and updates synchronize both native executables even with `--skip-packages`. Re-running `velora update` repairs missing or stale binaries when sources are already current. Package installs replace old per-user checkout binaries, and shell launchers consistently prefer the managed pair. This prevents an outdated connection service after upgrading from 0.1.3.
- Wi-Fi, VPN and Bluetooth can be managed inside Velora. Every saved network is listed with its protocol, and its password can be shown, copied or shared as a QR code. Network & VPN lists other connections, with OpenVPN and WireGuard forms, import and export. A connection editor covers addresses, routes, DNS, security including 802.1X, proxy and stored settings. Airplane mode and sharing the connection over Wi-Fi are included.
- Bluetooth lists every paired device with its type, battery and services. Devices can be renamed, trusted, blocked and sent files. Pairing with a PIN or a number to compare works, files can be received, and Bluetooth can be set to come back at login and after sleep as it was left.
- Password prompts: VPNs that ask for a one-time code, and networks with secrets kept per user, now work outside Plasma. Secrets are found where Plasma keeps them.
- Wi-Fi passwords no longer appear in process lists. The shell reaches NetworkManager and BlueZ through a new Rust service, `velora-connectivityd`, which becomes a required part of the installation. Building it needs Rust.
- The current Wi-Fi connection has animated expandable details. Ethernet appears whenever an adapter exists, including when disconnected. Available saved networks lead the nearby list, other networks follow by signal, and saved passwords have a separate section. GHz labels keep their position on open networks.
- Wi-Fi password retries stay inside the network row. New credentials are persisted after a successful activation; failed replacements keep the saved profile and password. Stopping the wait never disconnects a connection. Hidden networks support WPA/WPA2, WPA3 and open security. Ported PR #6 to the Rust backend; thanks to Nikita (@impala-tape).
- Left-clicking sidebar Details opens the corresponding Velora Wi-Fi or Bluetooth settings; right-clicking opens the configured external settings. Loading Bluetooth pages in the background no longer redirects Wi-Fi settings.
- Screenshot settings can include the cursor. Capture entry points share failure-safe clipboard and cursor handling, and finishing region selection does not trigger hot corners until the pointer leaves their trigger area. Thanks to Nikita (@impala-tape), PR #7.
- Shell operations for apps, files, clipboard, system tools, recording status and other helpers now use the native Rust helper instead of separate Python and shell scripts.

## 0.1.3 — 2026-10-30

- A new first-run assistant walks through language and keyboard layouts, networking, displays, window behavior, appearance and optional applications. A desktop tour introduces the shell; the assistant can be reopened with Shift+Super+Alt+/.
- Choose tiled or free windows. Free windows support snapping, minimizing, restoring, snap layouts and a window menu. Alt+Tab switches windows with previews, the bar can show a taskbar, and Super+Shift+Space opens the application library.
- Touchpad gestures can be configured in Settings, with on-screen hints. Hot corners use a rounded trigger area.
- Wallpapers crossfade without resizing the previous image, and appearance presets prepare their wallpaper and palette before switching with a theme transition. A native Rust helper speeds up palette generation, theme staging and desktop widget placement, with Python fallbacks for checkout installations.
- Wallpaper cover scaling follows display resizing, hotplug and fractional scaling for each image layer. Image metadata probes read only the first frame and ignore stale selections. Thanks to Nikita (@impala-tape), PR #5.
- Screen recording offers region or screen capture, silent/system/microphone/mixed audio, device selection, frame rate, quality, format, delay and destination settings. Recording status follows the owned encoder, files are verified before reporting success, and unrelated recorders are preserved. Right-click the bar's recording button to open its settings. Thanks to Nikita (@impala-tape), PR #4.
- General settings now lead to separate pages for software updates, storage, language, date and time. The session screen, tooltips, tray menus and settings navigation have been refreshed, with expanded Russian translations.
- Installation verifies required fonts, runtime commands, QML modules and Python/GTK imports before linking configuration. It repairs desktop audio services and the virtual keyboard, enables NetworkManager when no competing manager is active, and supplies missing platform integration, icons and font dependencies. `velora doctor` reports these checks; `--skip-packages` preserves services and packages.
- Arch packages include the native helper and are built for x86_64 or aarch64 rather than marked architecture independent.

## 0.1.2 — 2026-10-29

- Brightness controls select the backlight belonging to the connected screen on hybrid GPU laptops, instead of sometimes changing an unused GPU's backlight.
- Moving wallpapers keep the full resolution of their source, up to 4K, instead of 1440p, and are encoded at a higher quality. A video made by an earlier version is made again in the background when its look is applied: the look switches at once with the older video, and the new one replaces it when ready.
- Videos are scaled to each screen's size with spline36 instead of bilinear filtering, which is sharper. The still frame shown on the lock screen is saved at a higher JPEG quality.
- Touchpad defaults enable tap-to-click and bottom-right physical clicks. Mouse & Touchpad settings offer a choice between corner and two-finger physical clicks, with tapping controlled separately. Existing custom overrides are preserved; installations without overrides use the new defaults.
- Installs and dependency setup include BlueZ and enable Bluetooth when an adapter is detected. `--skip-packages` leaves packages, the Python environment and system services unchanged, including when used with `velora deps`.
- Wi-Fi status symbols stay upright during connection changes, with a separate activity ring that stops while hidden. Background scans do not animate the bar's connection indicator.

## 0.1.1 — 2026-10-25

- Both sidebars are made of parts you choose and arrange, and any part can go in either sidebar, on its own or as a tab: the top row, sliders, quick toggles, notifications, calendar, to-do, timer, the assistant, translator and image browser, plus new parts:
  - **Media:** what's playing, with its cover and controls.
  - **Weather:** now, the next hours, the coming days and details.
  - **Clipboard:** your copy history, searchable; click to copy again.
  - **Notes:** the overlay's notes, kept in sync.
  - **System:** processor, memory and swap with graphs, network speed, battery and updates.
  - **Quick tools:** screenshot, recording, color picker, text from the screen, screen search, emoji, music recognition, QR codes, file conversion and your own apps.
- The Sidebars page keeps a picture of the sidebar in place beside the settings: drag parts, hide them, click one to set it up, move it to the other sidebar or into tabs, and add parts from a catalog. New installs get a left sidebar with media, weather, quick tools and tabs for the assistant, translator, clipboard and notes; existing sidebars stay as they were.
- The Bar page keeps the bar in view: a strip of the screen with the bar at its edge stays on top, with Widgets, Look, Behavior and Ready-made bars in tabs below, each scrolling on its own, and the selected widget's card beside the catalog.
- Nine new looks with hand-drawn and anime moving wallpapers in place of the three nature videos. Each video is cut to a stretch that repeats without a jump, with a short crossfade where it starts over, and saved at 1440p and 30 fps.
- Looks with moving wallpapers now pause only under a fullscreen window instead of under any window.
- A look's video plays on its card once it has been downloaded; cards no longer stream clips from the web.
- Applying another look while a wallpaper is still downloading no longer switches back to the first one when the download finishes.
- `velora relink` points every configuration link at the checkout again after it was moved or renamed, and `velora doctor` reports links that are missing or point elsewhere. The update timer follows a moved checkout.
- Settings that fail to save now show a notification instead of failing silently.
- Colors generated from the wallpaper and files written by the settings app are no longer tracked by Git, so changing a look or a setting no longer blocks `velora update`. Updates keep your copies.
- Hyprland is no longer reloaded while its configuration can't be reached.
- Video playback in the shell and the settings app uses VA-API only. On laptops with an NVIDIA GPU, Qt no longer wakes the GPU, and once that GPU has crashed it no longer hangs the settings app.

## 0.1.0 — 2026-10-23

First Velora release, developed from Illogical Impulse.

- Customizable bar layouts, desktop widgets, appearance presets, and lock screen editing.
- Expanded sound, networking, notifications, keyboard, and power controls.
- Local, online, video, and shader wallpapers.
- Integrated conversion, downloads, QR, OCR, and color tools.
- Arch-only guided installation with component selection, dependency checks, configuration backups, and recovery.
- Automatic dependency source builds and a self-contained Velora Arch package.
- GitHub branch and stable-release update channels with Settings controls, showing the result and time of the last check; turning on automatic checks sets up the background timer when needed.
- English installation, maintenance, development, and release documentation.
- GPLv3 licensing with upstream and third-party attribution.
- Lock screen editor: drag the clock, greeting, password field, music, weather, notification count and timer in a live miniature or at full size, with animations on locking and unlocking and live wallpapers kept moving behind the blur.
- Weather from met.no with Open-Meteo and wttr.in as fallbacks, located by GPS, a city or the IP address, with an hourly and three-day forecast.
- Six looks with moving wallpapers: three freely licensed videos and three animated backgrounds drawn by the shell. Preset cards play a clip on hover and can be filtered to moving wallpapers.
- Looks can carry a lock screen arrangement.
- The Sidebars page shows each part of the right sidebar as a card in sidebar order, with its own settings, arrows, and a switch. Parts and quick toggles can be dragged in the live pictures; the others make room as you drag.
- Dragging in settings previews keeps working while the page could scroll.
- The installer installs the Qt modules, fonts, and tools the shell needs (Qt 5 Compat, Qt Positioning, the Qt Multimedia FFmpeg backend, Kirigami, KSyntaxHighlighting, libnotify, Material Symbols, Google Sans Flex, and others) and treats packages provided by alternatives such as `curl-git` as installed.
