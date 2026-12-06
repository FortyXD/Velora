# Velora 0.2.3

Arrange desktop widgets on individual monitors, open files from a desktop shelf, and choose how live workspace previews behave. Software updates can finish an active package transaction when the terminal or desktop session closes.

## Desktop and applications

- Configure clocks, weather, system readings, media, notes, timers, calendar, tasks, favorites, audio spectrum, folders and file shelves from **Settings → Widgets**.
- Classic desktop clocks sit directly on the wallpaper. The analog face keeps its shape and digital text adapts to the wallpaper.
- Configure window layouts, touchpad gestures and live previews. Enable the performance overlay to inspect resource usage and processes.
- Windows application support is optional. Its settings manage Proton runners and application entries. Dolphin can offer setup when opening a Windows executable.

## Community contributions

- @impala-tape fixed Wi-Fi profile reuse and reconnection, lock-screen typography and session icons, large-wallpaper decoding, Alt+Shift keyboard layout switching, and Kitty/tmux interrupt and clipboard behavior. [#31](https://github.com/FortyXD/Velora/pull/31) · [#34](https://github.com/FortyXD/Velora/pull/34) · [#35](https://github.com/FortyXD/Velora/pull/35) · [#36](https://github.com/FortyXD/Velora/pull/36) · [#37](https://github.com/FortyXD/Velora/pull/37)
- @LumbaBalumba made Settings load pages on demand and added an optional resident Settings process. Prewarming is off by default. [#33](https://github.com/FortyXD/Velora/pull/33)

## Install or update

Open **Settings → General → Software Update** or run `velora update --interactive --channel release`. The session menu honors the shutdown inhibitor while pacman is working. Log out and back in once the update finishes. [Upgrade guide](https://github.com/FortyXD/Velora/blob/v0.2.3/docs/updates.md)

For a package installation, download the Arch package and `SHA256SUMS` into the same directory. Run `sha256sum --check SHA256SUMS`, update Arch with `sudo pacman -Syu`, and install the verified package with `sudo pacman -U ./velora-0.2.3.*-x86_64.pkg.tar.zst`. Run `velora install` as your regular user to apply it to your desktop. [Installation guide](https://github.com/FortyXD/Velora/blob/v0.2.3/docs/installation.md)
