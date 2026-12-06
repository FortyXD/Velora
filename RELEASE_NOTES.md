# Velora 0.2.3

That screenshot you downloaded five minutes ago? Give it a home on the new file shelf. In 0.2.3 each monitor can have its own set of desktop widgets, and Velora can finish installing packages even if you close the terminal.

<img src="https://raw.githubusercontent.com/FortyXD/Velora/v0.2.3/.github/assets/0.2.3-desktop-stickers.webp" width="380" alt="A scalloped clock with an autumn leaf and a file shelf full of papers, each drawn as a Velora sticker.">

## 🕰️ Make room on your desktop

Open **Settings → Widgets** and pick a screen. Keep the time and weather on your laptop, and drop files or folders onto a shelf on the big screen. You can also share one layout across both. The classic analog clock sits directly on the wallpaper again, right up to its scalloped edge. Prefer digits? Their color adapts to the wallpaper.

Hover over a workspace on the panel to peek at its windows. You can move into the preview and pick a window, or have the preview close as soon as the pointer leaves the panel. You can also tune window layouts and touchpad gestures, or open the performance overlay to see which process is busy. [Workspace preview settings](https://github.com/FortyXD/Velora/blob/v0.2.3/docs/workspace-previews.md)

## 📦 Closed the terminal mid-update?

If pacman is already installing packages, that transaction now continues when you close the terminal or log out. Open **Settings → General → Software Update** to check progress. Velora’s session menu also respects the shutdown inhibitor while pacman is working.

Windows apps are optional. Open an `.exe` in Dolphin to start setup, then manage your Proton runners and app entries from Settings.

## 🛠️ From the community

- **Settings opens the page you asked for and loads other pages as needed.** Prewarming is off by default. If you like keeping Settings ready between visits, turn on **Prewarm settings**. Thanks, @LumbaBalumba. [#33](https://github.com/FortyXD/Velora/pull/33)
- **Your Wi-Fi remembers you.** Saved networks reuse their existing profiles when reconnecting. **Alt+Shift** switches keyboard layouts reliably again. Thanks, @impala-tape. [#31](https://github.com/FortyXD/Velora/pull/31) · [#36](https://github.com/FortyXD/Velora/pull/36)
- **Big wallpapers use less memory while decoding.** Lock-screen text and session icons also render more consistently. [#35](https://github.com/FortyXD/Velora/pull/35) · [#34](https://github.com/FortyXD/Velora/pull/34)
- **Ctrl+C interrupts the running command again.** Kitty and tmux also agree on how to copy a selection to the clipboard. [#37](https://github.com/FortyXD/Velora/pull/37)

<details>
<summary>🇷🇺 Коротко по-русски</summary>

В **Настройки → Виджеты** можно собрать отдельный рабочий стол для каждого монитора. Оставьте часы и погоду на ноутбуке, а на большом экране заведите полку для файлов. Перетащите на неё скриншот или папку, чтобы закрепить. У классических часов снова видны обои вокруг циферблата.

Если закрыть терминал или выйти из сеанса посреди установки пакетов, pacman сможет закончить текущую транзакцию. Ход обновления можно посмотреть в настройках. Сами настройки теперь загружают страницы по мере открытия. Прогрев по умолчанию выключен.

Из других изменений — интерактивные миниатюры окон, подключаемая поддержка Windows-приложений через Proton, исправления повторного подключения к Wi-Fi, переключения раскладки и буфера обмена в терминале.

</details>

## ⬆️ Get 0.2.3

**Already running Velora?** Open **Settings → General → Software Update**, or review and apply the update in a terminal. Once it finishes, log out and back in. [Upgrade guide](https://github.com/FortyXD/Velora/blob/v0.2.3/docs/updates.md)

```sh
velora update --interactive --channel release
```

**Installing on Arch Linux x86_64?** Download the package and `SHA256SUMS` below into the same directory. Run these commands there, with `velora install` under your regular account. [Installation guide](https://github.com/FortyXD/Velora/blob/v0.2.3/docs/installation.md)

```sh
sha256sum --check SHA256SUMS && sudo pacman -Syu && sudo pacman -U ./velora-0.2.3.*-x86_64.pkg.tar.zst
velora install
```
