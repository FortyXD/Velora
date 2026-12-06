<h1 align="center">
  <img src=".github/assets/velora-banner.svg" alt="Velora — A desktop shaped around you" width="1200">
</h1>

<p align="center"><strong>Your desktop. Every detail.</strong><br>Hyprland + Quickshell · Arch Linux</p>

<p align="center">
  <a href="#installation"><strong>Install Velora →</strong></a> ·
  <a href="#pick-a-mood">Looks</a> ·
  <a href="#make-it-yours">Customize</a> ·
  <a href="#all-your-settings">Settings</a> ·
  <a href="#documentation">Docs</a>
</p>

<a href=".github/assets/demos/styles.gif"><img src=".github/assets/demos/styles.gif" alt="A real Velora desktop switching from Autumn to Komona Sunset to Mountain and back" width="1200"></a>

<p align="center">Autumn → Komona Sunset → Mountain. A whole new desktop in one preset.</p>

## Pick a mood

<table>
  <tr>
    <td width="33%" align="center"><a href=".github/assets/demos/autumn.png"><img src=".github/assets/demos/autumn.png" alt="Autumn desktop" width="100%"></a><br><strong>Autumn · the default</strong><br><sub><a href="dots/.config/quickshell/ii/assets/images/autumn.NOTICE.md"><strong>© Josef Bartoň · Copyright & permission</strong></a></sub></td>
    <td width="33%" align="center"><a href=".github/assets/demos/komona-sunset.png"><img src=".github/assets/demos/komona-sunset.png" alt="Komona Sunset desktop" width="100%"></a><br><strong>Komona Sunset</strong><br><sub>David Revoy · <a href="dots/.config/quickshell/ii/assets/images/komona-sunset.NOTICE.md">CC BY 4.0</a></sub></td>
    <td width="33%" align="center"><a href=".github/assets/demos/mountain-night.png"><img src=".github/assets/demos/mountain-night.png" alt="Mountain desktop" width="100%"></a><br><strong>Mountain</strong><br><sub>Andy Betts · <a href="dots/.config/quickshell/ii/assets/images/mountain-night.NOTICE.md">CC BY-SA 4.0</a></sub></td>
  </tr>
</table>

## Make it yours

<a href=".github/assets/demos/bar.gif"><img src=".github/assets/demos/bar.gif" alt="Editing the actual desktop bar: adding and moving weather, then changing the bar's edge and shape" width="1200"></a>

<p align="center">Add it. Move it. Change the shape. Put it on another edge.</p>

<table>
  <tr>
    <td width="50%"><a href=".github/assets/demos/widgets.gif"><img src=".github/assets/demos/widgets.gif" alt="Adding a calendar, notes and a working Pomodoro timer to the real desktop" width="100%"></a><br><strong>Widgets that work for you</strong></td>
    <td width="50%"><a href=".github/assets/demos/lock.gif"><img src=".github/assets/demos/lock.gif" alt="Changing clock placement and size in the full-screen lock editor" width="100%"></a><br><strong>Your lock screen, too</strong></td>
  </tr>
</table>

## More than a pretty desktop

<a href=".github/assets/demos/workflow.gif"><img src=".github/assets/demos/workflow.gif" alt="Opening a real file manager, workspace overview, app library and notification sidebar" width="1200"></a>

<p align="center">Apps, workspaces, quick controls and notifications. Right where you need them.</p>

## All your settings

<a href=".github/assets/demos/settings-style.gif"><img src=".github/assets/demos/settings-style.gif" alt="Appearance, wallpaper, widgets, desktop, bar, sidebars and lock screen settings" width="1200"></a>

<table>
  <tr>
    <td width="50%"><a href=".github/assets/demos/settings-device.gif"><img src=".github/assets/demos/settings-device.gif" alt="Display, keyboard, shortcuts, mouse, sound and battery settings" width="100%"></a><br><strong>Displays, input, shortcuts, sound & battery</strong></td>
    <td width="50%"><a href=".github/assets/demos/settings-system.gif"><img src=".github/assets/demos/settings-system.gif" alt="Wi-Fi, VPN, Bluetooth, general settings, default apps, notifications, search, tools and advanced settings" width="100%"></a><br><strong>Connections, apps, tools & everything else</strong></td>
  </tr>
</table>

## Easy on your battery

<a href=".github/assets/demos/energy.gif"><img src=".github/assets/demos/energy.gif" alt="Choosing automatic and manual energy saving in Velora's real settings window" width="1200"></a>

Pause live wallpapers, reduce effects and slow background polling. **Automatically on battery, or whenever you choose.**

<p align="center"><a href="#installation"><strong>Make it yours. Install Velora ↓</strong></a><br><sub><a href="docs/screenshots.md">Real session recordings · stills · artwork credits</a></sub></p>

## Installation

**Local search:** optional [Velora Lens](docs/lens.md) finds files, projects,
configurations, photos and video frames by meaning, name or recorded activity.
Its index is encrypted; background content processing waits for idle time on
external power. Enable it in Settings → Search.

**Desktop assistant:** the optional [assistant harness](docs/assistant.md) adds
local Ollama or API dialogue, typed desktop actions, confirmed terminal commands
and application interaction. It works on CPU, supports larger custom models,
and can prepare the local CPU model on external power when memory permits.
The switch is **Settings → AI → Models & connections → Prepare the local assistant after login**. Lens remains usable independently.

Open **Settings → AI → Models & connections** to pick a local model, set conversation context and choose when to release its memory. Gemma 4 E4B is the default local model and passed all 42 language and tool checks. Ministral 3 3B was the fastest in the desktop-action check. A local assistant can find apps, windows and file names without asking. Under **AI → File access** you can turn this off or choose trusted folders for reading. **Settings → Search** controls launcher sources, personal folders and indexing. [Assistant settings](docs/assistant.md)

Attach a working folder to ask the assistant to process its files and check the resulting output. It can run a Python, Bash or JavaScript program, show the proposed file changes for approval, and operate controls exposed by an application's accessibility interface. [Desktop tasks and permissions](docs/assistant.md)

In **Settings → Lock screen → Background and motion**, choose an image, GIF, animated WebP or muted video. The Velora GDM login screen can follow the desktop, match the lock screen or use its own file. [Lock and login backgrounds](docs/desktop-extras.md)

**Arch Linux is the only supported distribution.** Start with working graphics drivers, a normal user account, network access, and sudo configured. Velora uses Hyprland's Lua configuration format.

### 1. Install Git and Python

```bash
sudo pacman -Syu --needed git python
```

### 2. Download and install Velora

Run these commands as your normal user. The installer requests sudo when needed.

```bash
git clone --recurse-submodules https://github.com/FortyXD/Velora.git ~/Velora
cd ~/Velora
./velora install
```

The installer lets you choose optional components and review its plan. It installs dependencies, builds the native desktop tools, and backs up configuration files before linking them. Existing shell settings are preserved; a failed linking attempt restores the files it changed.

### 3. Start your desktop

Log out and select **Hyprland** in your login screen. Without a login manager, start `start-hyprland` from a TTY. Follow the setup assistant, then open **Settings → Displays** to check resolution and scale. Review your keyboard layout and wallpaper path, too; the included configuration contains the maintainer's display defaults.

### Your first two minutes

<a href=".github/assets/demos/onboarding.gif"><img src=".github/assets/demos/onboarding.gif" alt="Velora's first-run assistant: language, screen, desktop layout, appearance and optional extras" width="1200"></a>

1. **Make it comfortable.** Choose your language and check your display.
2. **Make it yours.** Pick a layout and wallpaper, then choose free or tiled windows. Extras are optional.
3. **Try the guided tour.** Practice opening apps, switching workspaces and using quick controls on your own desktop.

<a href=".github/assets/demos/tour.gif"><img src=".github/assets/demos/tour.gif" alt="The built-in guided tour: overview, app library, and switching between a tiled terminal and file manager" width="1200"></a>

Reopen setup with **Super+Shift+Alt+/** or from **Settings → About**. **Super+I** opens Settings; **Super+Shift+Escape** closes the setup assistant.

### Optional components

Choose these in the installer, or review your choices later with `./velora components`.

| Component | What it adds |
| --- | --- |
| **Applications** | Dolphin, terminals and everyday desktop utilities. |
| **Live wallpapers** | Video wallpaper playback through mpvpaper. |
| **Toolbox** | Media conversion, downloads and document tools. |

Hyprland, Quickshell, required shell services, fonts and native tools are handled by the installer. You do not need to install the full dependency list by hand. [All components and requirements →](docs/installation.md)

### Build from source

Build Velora as an Arch package and build its core dependencies from source automatically:

```bash
./velora install --build-package --build-from-source
```

Use `--build-package` alone to package Velora, or `--build-from-source` alone to build the core dependencies. To select dependencies explicitly, use `--build-from-source quickshell,hyprland`. Your source-build choices are reused during updates.

<details>
<summary><strong>More installation options</strong> — preview, components, package archives, and flags</summary>

Preview the plan without changing files, or skip package installation on an already prepared system:

```bash
./velora install --dry-run
./velora install --skip-packages
```

Choose components interactively or exclude them explicitly:

```bash
./velora components
./velora install --without toolbox,live-wallpapers
```

Build a package archive without installing it:

```bash
./velora package --output ./artifacts/release
```

Official dependencies come from pacman. AUR packages use **yay** or **paru**. If neither is installed, the installer builds yay from its AUR recipe. Source builds fetch recipes from Arch's packaging repositories or AUR and use makepkg. Package managers retain their normal prompts.

| Flag | Behavior |
| --- | --- |
| `--skip-aur` | Omit AUR packages; mutually exclusive with `--with-aur`. |
| `--with-aur` | Enable AUR packages, overriding a saved `--skip-aur` preference. |
| `--no-reload` | Keep the current Hyprland session running without a reload. |
| `--no-updates` | Disable scheduled update checks. |
| `--login-manager gdm` | Use GNOME's login screen with the Velora appearance. Use `existing` to retain another manager or `skip` to skip login setup. |
| `--yes` | Accept the installer plan; pacman and AUR helpers still prompt normally. |

Checkout installations link configuration into the repository, so keep the checkout in place. Package installations include Velora's actual source and maintenance tools and keep writable configuration under `~/.local/share/velora/runtime/`, preserving local edits when refreshing templates.

</details>

[Read the installation and recovery guide →](docs/installation.md)

## First steps

| Shortcut | Action |
| --- | --- |
| `Super` | Application search |
| `Super+I` | Settings |
| `Super+/` | Shortcut reference |
| `Super+Alt+J` | Bar editor |
| `Super+Shift+I` | Toolbox |
| `Super+N` | Quick settings and notifications |
| `Super+L` | Lock the screen |
| `Super+H` | Open Settings → Network & VPN |

Open **Settings → Presets** to save your current look. **Settings → Wallpaper** shows your three most recently applied backgrounds. You can preview one again, choose a picture or shuffle wallpapers. **Live wallpapers** lets you pick a video or preview a built-in animation. **Motion** controls playback and parallax. Manage daily pictures, online providers and their API keys in **Settings → Advanced → Wallpaper sources**.

Import a VPN link or subscription with **Settings → Network & VPN → From clipboard**, then choose **Connect**. In the GPU widget, hover to see the selected graphics profile and the discrete GPU’s actual power state. **Battery → Power analytics** shows the measured total alongside estimated application and system watts.

## Updates

**Check automatically. Install when you choose.**

1. Open **Settings → General → Software Update**.
2. Choose published GitHub releases or your tracked branch, and toggle automatic checks.
3. Select **Install update**, or **Finish update** if the new files are already installed. Settings shows progress and requests administrator authorization when needed.

A dot in the status indicators opens this page when a Velora update is available. **Optional components** shows missing packages and lets you resume incomplete installations. The page shows installed and available versions. Background checks run approximately every six hours; opening the page also checks when automatic checks are enabled. **Update Velora** in the application launcher opens the same installation flow. Package installations build and install a new Velora package from the selected GitHub source.

```bash
velora update --check
velora update --interactive
velora update-settings --channel release
```

Updates reconcile dependencies and source builds, refresh the native helpers, and apply your saved installation choices. Checkout installations require clean, non-diverged Git history. Package installations retain edited runtime templates and save conflicting incoming templates for review.

<details>
<summary><strong>Maintenance and recovery commands</strong></summary>

```bash
velora doctor        # Diagnose native tools, packages and shell services
velora status        # Inspect installation and update state
velora restore       # List configuration backups
velora restore ID    # Restore a chosen backup
```

If `velora` is not on your PATH yet, use `./velora` from the checkout or `~/.local/bin/velora`.

</details>

[Read about updates and recovery →](docs/updates.md)

## Documentation

| Guide | Find what you need |
| --- | --- |
| [Installation](docs/installation.md) | Prerequisites, optional components, source builds, troubleshooting, and recovery. |
| [Updates](docs/updates.md) | GitHub channels, dependency management, automatic checks, and local edits. |
| [Development](docs/development.md) | Source map, request flow, debugging and local tests. |
| [Release process](docs/release.md) | Validation, packaging, and release preparation. |
| [Gallery and recording](docs/screenshots.md) | Still images, GIF capture, demo profiles and artwork credits. |
| [Third-party licensing](licenses/README.md) | Component licenses and attribution. |

<details>
<summary><strong>Project layout</strong></summary>

```text
velora                 Installation and maintenance command
scripts/               CLI, configuration linker and graphical update worker
scripts/installer/     Package builds, writable templates and recovery journals
scripts/desktop/       KDE settings, login managers and GDM wallpaper integration
dependencies/          Arch dependency components and system integration files
packaging/             Arch package recipe template
dots/.config/          Desktop shell and application configuration
dots/.local/share/     Desktop integration, assets, and helper scripts
home/                  Shell entry files
resources/             Bundled fonts, greeter assets and optional configurations
tools/                 Rust services, Hyprland and Qt plugins, demo recorder
docs/                  Installation, updates, and development guides
tests/                 Python, QML, Lua and QEMU integration tests
licenses/              Third-party notices and license texts
```

Velora stores personal settings in `~/.config/velora/config.json`. Use `velora update` to import settings, presets and actions from an earlier installation, including after a manual `git pull` or package upgrade. Existing Quickshell shortcuts can keep using `qs -c ii`. See the [upgrade guide](docs/updates.md#upgrading-from-the-illogical-impulse-settings-directory).

</details>

Report bugs or request features in [Velora issues](https://github.com/FortyXD/Velora/issues). For installation or update problems, include the command, relevant output, and `velora doctor` results.

## Credits and license

Velora is an independently maintained fork of [Illogical Impulse](https://github.com/end-4/dots-hyprland), with its own development direction. It builds on the work of **end-4 and the Illogical Impulse contributors**, **outfoxxed and Quickshell contributors**, and **Hyprland contributors**. Additional acknowledgements are retained in [NOTICE](NOTICE), with component-specific attribution in [licenses/README.md](licenses/README.md).

Velora is distributed under the **GNU General Public License, version 3**. See [LICENSE](LICENSE). Third-party code and assets retain their respective licenses and attribution.
