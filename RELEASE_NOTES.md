# Velora 0.2.3

That screenshot you downloaded five minutes ago? Drop it on the new file shelf so you can find it after lunch. In 0.2.3 each monitor can have its own set of desktop widgets. And if you close the terminal while pacman is installing packages, it can finish the transaction.

## A desktop for each screen

Open **Settings → Widgets** and pick a screen. Keep the clock and weather on your laptop, and pin files or folders from Dolphin to a shelf on your second monitor. Turn on **Same widgets on all screens** if you prefer a shared layout.

The classic analog clock sits directly on the wallpaper again, right up to its scalloped edge. Prefer digits? Their color adapts to the wallpaper.

## Pick a window from its preview

Hover over a workspace on the panel to see its windows. Choose **Interactive** to move into the preview and select a window. With **Panel only**, the preview closes as soon as the pointer leaves the panel. You can also adjust window layouts and touchpad gestures, or open the performance overlay to see which process is busy. [Workspace preview settings](https://github.com/FortyXD/Velora/blob/v0.2.3/docs/workspace-previews.md)

Windows app support is optional. Open an `.exe` in Dolphin to start setup, then manage your Proton runners and app entries in Settings.

## Closed the terminal mid-update?

An active pacman transaction now continues when you close the terminal or log out. Reopen **Settings → General → Software Update** to check progress. The session menu also respects the shutdown inhibitor while pacman is working.

Before publishing, we installed the downloadable package on a fresh Arch Linux VM and upgraded a second VM from 0.2.2. Both booted into Hyprland. The upgrade kept the user's preset and custom time format.

## From the community

- **Settings opens the page you asked for** and loads other pages as needed. Prewarming is off by default. Turn on **Prewarm settings** if you want to keep Settings in memory between visits. Thanks, @LumbaBalumba. [#33](https://github.com/FortyXD/Velora/pull/33)
- **Saved Wi-Fi networks reuse their existing profiles** when reconnecting. **Alt+Shift** switches layouts reliably again after fast typing. Thanks to @impala-tape for these and the following fixes. [#31](https://github.com/FortyXD/Velora/pull/31) and [#36](https://github.com/FortyXD/Velora/pull/36)
- **Large wallpapers use less memory while decoding.** Lock-screen text and session icons also render more consistently. [#35](https://github.com/FortyXD/Velora/pull/35) and [#34](https://github.com/FortyXD/Velora/pull/34)
- **Ctrl+C interrupts the running command again.** Kitty and tmux also agree on how to copy a selection to the system clipboard. [#37](https://github.com/FortyXD/Velora/pull/37)

## Get 0.2.3

**Already running Velora?** Open **Settings → General → Software Update**, or review and apply the update in a terminal. Once it finishes, log out and back in. [Upgrade guide](https://github.com/FortyXD/Velora/blob/v0.2.3/docs/updates.md)

```sh
velora update --interactive --channel release
```

**Installing on Arch Linux x86_64?** Download the package and `SHA256SUMS` from this release into the same directory. Run these commands there from your regular account. [Installation guide](https://github.com/FortyXD/Velora/blob/v0.2.3/docs/installation.md)

```sh
sha256sum --check SHA256SUMS &&
  sudo pacman -Syu &&
  sudo pacman -U ./velora-0.2.3.*-x86_64.pkg.tar.zst &&
  velora install
```
