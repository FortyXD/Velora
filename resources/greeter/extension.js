// SPDX-License-Identifier: GPL-3.0-only
import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import St from 'gi://St';
import {Extension, InjectionManager} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as Config from 'resource:///org/gnome/shell/misc/config.js';
import {createWallpaper} from './shaderWallpaper.js';
import {LoginDialog} from 'resource:///org/gnome/shell/gdm/loginDialog.js';

function allocate(actor, x, y, width, height) {
    actor.allocate(new Clutter.ActorBox({x1: Math.round(x), y1: Math.round(y),
        x2: Math.round(x + width), y2: Math.round(y + height)}));
}

// Display frames from the atlas published by greeter_wallpaper.py. Pause playback when the view is
// hidden or power saving disables animation.
function mediaLoop(animation) {
    if (!animation || !/^animation-[a-f0-9]{64}\.jpg$/.test(animation.atlas) ||
        !Number.isInteger(animation.count) || animation.count < 2 || animation.count > 64) return null;
    const file = Gio.File.new_for_path('/var/lib/velora-greeter/' + animation.atlas);
    if (file.query_file_type(Gio.FileQueryInfoFlags.NOFOLLOW_SYMLINKS, null) !== Gio.FileType.REGULAR) return null;
    const view = new St.Widget({reactive:false, clip_to_allocation:true, x_expand:true, y_expand:true});
    const sheet = new St.Widget({reactive:false, style:`background-image: url("${file.get_path()}"); background-size: cover;`});
    view.add_child(sheet);
    const columns = Math.min(8, animation.count);
    let frame = 0;
    function draw() {
        const scale = Math.max(view.width / 512, view.height / 288);
        const w = 512 * scale, h = 288 * scale;
        sheet.set_size(columns * w, Math.ceil(animation.count / columns) * h);
        sheet.set_position((view.width - w) / 2 - (frame % columns) * w,
                           (view.height - h) / 2 - Math.floor(frame / columns) * h);
    }
    view.connect('notify::allocation', draw);
    let timer = 0;
    const settings = St.Settings.get();
    const power = Gio.PowerProfileMonitor.dup_default();
    function playback() {
        if (timer) { GLib.source_remove(timer); timer = 0; }
        sheet.visible = settings.enable_animations && !power.power_saver_enabled;
        if (view.mapped && sheet.visible) {
            timer = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 125, () => {
                frame = (frame + 1) % animation.count; draw(); return GLib.SOURCE_CONTINUE;
            });
        }
    }
    const charge = power.connect('notify::power-saver-enabled', playback);
    const preference = settings.connect('notify::enable-animations', playback);
    view.connect('notify::mapped', playback);
    playback();
    view.connect('destroy', () => { settings.disconnect(preference); power.disconnect(charge); if (timer) GLib.source_remove(timer); });
    return view;
}

export default class VeloraGreeter extends Extension {
    enable() {
        // Keep the GDM guard even when Shell's extension version validation is disabled.
        const release = /^(\d+)(?:\.\d+)*$/.exec(Config.PACKAGE_VERSION);
        if (Main.sessionMode.currentMode !== 'gdm' || !this.metadata['shell-version'].includes(release?.[1]))
            return;
        if (typeof LoginDialog.prototype._init !== 'function' || typeof LoginDialog.prototype.vfunc_allocate !== 'function')
            return;
        this._dialogs = new Map();
        this._paletteFile = Gio.File.new_for_path('/var/lib/velora-greeter/palette.css');
        this._reloadPalette();
        try {
            this._wallpaperMonitor = Gio.File.new_for_path('/var/lib/velora-greeter').monitor_directory(Gio.FileMonitorFlags.NONE, null);
        } catch (_) { /* The bundled theme also works without the sync service. */ }
        this._wallpaperMonitor?.connect('changed', () => {
            if (this._wallpaperTimer) GLib.source_remove(this._wallpaperTimer);
            this._wallpaperTimer = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 150, () => {
                this._wallpaperTimer = 0;
                this._reloadPalette();
                for (const view of this._dialogs.values())
                    this._updateBackground(view.background);
                return GLib.SOURCE_REMOVE;
            });
        });
        this._injections = new InjectionManager();
        const extension = this;
        this._injections.overrideMethod(LoginDialog.prototype, '_init', original => function (...args) {
            original.call(this, ...args);
            try { extension._attach(this); } catch (error) { console.error(error); extension.disable(); }
        });
        this._injections.overrideMethod(LoginDialog.prototype, 'vfunc_allocate', original => function (box) {
            original.call(this, box);
            const view = extension._dialogs.get(this);
            if (view) {
                try { extension._layout(this, view, box); } catch (error) { console.error(error); extension.disable(); }
            }
        });
        if (Main.screenShield?._dialog instanceof LoginDialog)
            this._attach(Main.screenShield._dialog);
        this._tick = GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, 1, () => {
            this._updateClock();
            return GLib.SOURCE_CONTINUE;
        });
    }

    _reloadPalette() {
        const theme = St.ThemeContext.get_for_stage(global.stage).get_theme();
        if (!theme) return;
        try {
            const info = this._paletteFile.query_info('etag::value', Gio.FileQueryInfoFlags.NONE, null);
            const tag = info.get_etag();
            if (theme === this._paletteTheme && tag === this._paletteTag) return;
            if (this._paletteTheme) this._paletteTheme.unload_stylesheet(this._paletteFile);
            this._paletteTheme = null;
            theme.load_stylesheet(this._paletteFile);
            this._paletteTheme = theme;
            this._paletteTag = tag;
        } catch (error) {
            if (error.matches?.(Gio.IOErrorEnum, Gio.IOErrorEnum.NOT_FOUND)) {
                this._paletteTheme?.unload_stylesheet(this._paletteFile);
                this._paletteTheme = null;
            } else {
                console.warn('Velora login palette:', error.message);
            }
        }
    }

    _attach(dialog) {
        if (this._dialogs.has(dialog))
            return;
        // If the native structure changes, leave that dialog entirely to GNOME.
        if (!dialog._authPrompt || !dialog._userSelectionBox)
            return;
        const background = new St.Widget({reactive: false, layout_manager: new Clutter.BinLayout()});
        this._updateBackground(background);
        const clock = new St.BoxLayout({orientation: Clutter.Orientation.VERTICAL, reactive: false});
        const time = new St.Label({style_class: 'velora-clock'});
        const date = new St.Label({style_class: 'velora-date'});
        clock.add_child(time);
        clock.add_child(date);
        const brand = new St.BoxLayout({style_class: 'velora-brand', reactive: false});
        brand.add_child(new St.Icon({gicon: Gio.icon_new_for_string(`${this.path}/logo-symbolic.svg`), icon_size: 26}));
        brand.add_child(new St.Label({text: 'Velora', y_align: Clutter.ActorAlign.CENTER}));
        const power = new St.Button({style_class: 'velora-power', can_focus: true,
            accessible_name: 'Power', child: new St.Icon({icon_name: 'system-shutdown-symbolic', icon_size: 20,
                x_align: Clutter.ActorAlign.CENTER, y_align: Clutter.ActorAlign.CENTER})});
        power.connect('clicked', () => Main.panel.statusArea.quickSettings?.menu.toggle());
        dialog.insert_child_at_index(background, 0);
        for (const actor of [clock, brand, power])
            dialog.add_child(actor);
        this._reloadPalette();
        dialog.add_style_class_name('velora-greeter');
        const logoOpacity = dialog._logoBin?.opacity;
        if (dialog._logoBin) dialog._logoBin.opacity = 0;
        const destroyed = dialog.connect('destroy', () => this._dialogs.delete(dialog));
        this._dialogs.set(dialog, {background, clock, time, date, brand, power, destroyed, logoOpacity});
        this._updateClock();
        dialog.queue_relayout();
    }

    _updateBackground(background) {
        let shader = null, animation = null;
        let path = `${this.path}/autumn.jpg`;
        try {
            const manifest = Gio.File.new_for_path('/var/lib/velora-greeter/current.json');
            if (manifest.query_info('standard::size', Gio.FileQueryInfoFlags.NONE, null).get_size() < 4096) {
                const [ok, contents] = manifest.load_contents(null);
                const state = ok ? JSON.parse(new TextDecoder().decode(contents)) : {};
                const name = state.image;
                if (typeof name === 'string' && /^wallpaper-[a-f0-9]{64}\.jpg$/.test(name)) {
                    const candidate = `/var/lib/velora-greeter/${name}`;
                    const info = Gio.File.new_for_path(candidate).query_info('standard::type,standard::size', Gio.FileQueryInfoFlags.NOFOLLOW_SYMLINKS, null);
                    if (info.get_file_type() === Gio.FileType.REGULAR && info.get_size() < 16 * 1024 * 1024) {
                        path = candidate;
                        shader = state.shader ?? null;
                        animation = state.animation ?? null;
                    }
                }
            }
        } catch (_) { /* An unavailable bridge always leaves the bundled wallpaper. */ }
        background.set_style(`background-image: url("${path}"); background-size: cover; background-color: #261812;`);
        const key = JSON.stringify([shader, animation]);
        if (background._shaderKey === key) return;
        background._shaderKey = key;
        background.get_first_child()?.destroy();
        try {
            const actor = mediaLoop(animation) ?? createWallpaper(global.stage, this.path, shader);
            if (actor) background.add_child(actor);
        } catch (error) {
            console.warn('Velora wallpaper:', error.message);
        }
    }

    _updateClock() {
        const now = GLib.DateTime.new_now_local();
        for (const view of this._dialogs.values()) {
            view.time.text = now.format('%H:%M');
            view.date.text = now.format('%A, %e %B');
        }
    }

    _layout(dialog, view, box) {
        const width = box.get_width();
        const height = box.get_height();
        const scale = St.ThemeContext.get_for_stage(global.stage).scale_factor;
        allocate(view.background, 0, 0, width, height);
        // Compact screens retain GNOME's native allocation for accessible authentication.
        const spacious = height / scale >= 720;
        view.clock.visible = spacious;
        if (spacious) {
            const [, clockHeight] = view.clock.get_preferred_height(width);
            allocate(view.clock, 0, height * 0.27, width, clockHeight);
            for (const actor of [dialog._authPrompt, dialog._userSelectionBox]) {
                if (!actor.visible)
                    continue;
                const [, naturalWidth] = actor.get_preferred_width(-1);
                const actorWidth = Math.min(Math.max(300 * scale, naturalWidth), width - 80 * scale);
                const [, naturalHeight] = actor.get_preferred_height(actorWidth);
                const actorHeight = naturalHeight;
                allocate(actor, (width - actorWidth) / 2, Math.max(height * 0.48, height - actorHeight - 64 * scale), actorWidth, actorHeight);
            }
        }
        allocate(view.brand, 32 * scale, 32 * scale, 160 * scale, 32 * scale);
        let powerSize = 40 * scale;
        let powerX = width / 2 + 160 * scale;
        let powerY = height - powerSize - 32 * scale;
        const prompt = dialog._authPrompt;
        if (prompt.visible && prompt._entry?.visible && prompt.cancelButton) {
            const [entryX, entryY] = prompt._entry.get_transformed_position();
            const [entryWidth, entryHeight] = prompt._entry.get_transformed_size();
            const [backX] = prompt.cancelButton.get_transformed_position();
            const [backWidth] = prompt.cancelButton.get_transformed_size();
            const [dialogX, dialogY] = dialog.get_transformed_position();
            // Mirror the Back button around the entry and share its vertical
            // centre. The input well also contains warnings and is taller.
            powerSize = Math.max(32 * scale, backWidth);
            const gap = Math.max(8 * scale, entryX - backX - backWidth);
            powerX = entryX - dialogX + entryWidth + gap;
            powerY = entryY - dialogY + (entryHeight - powerSize) / 2;
        }
        allocate(view.power, Math.max(8 * scale, Math.min(powerX, width - powerSize - 8 * scale)),
            Math.max(8 * scale, Math.min(powerY, height - powerSize - 8 * scale)), powerSize, powerSize);
    }

    disable() {
        this._paletteTheme?.unload_stylesheet(this._paletteFile);
        this._paletteTheme = null;
        this._wallpaperMonitor?.cancel();
        this._wallpaperMonitor = null;
        if (this._wallpaperTimer) GLib.source_remove(this._wallpaperTimer);
        this._wallpaperTimer = 0;
        if (this._tick)
            GLib.source_remove(this._tick);
        this._tick = 0;
        this._injections?.clear();
        for (const [dialog, view] of this._dialogs ?? []) {
            dialog.disconnect(view.destroyed);
            dialog.remove_style_class_name('velora-greeter');
            if (dialog._logoBin && view.logoOpacity !== undefined) dialog._logoBin.opacity = view.logoOpacity;
            for (const actor of [view.background, view.clock, view.brand, view.power])
                actor.destroy();
            dialog.queue_relayout();
        }
        this._dialogs?.clear();
    }
}
