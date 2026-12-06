"""Publish Velora's desktop entries and reversibly register its file handler."""
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

from .. import desktop_quote
from .catalog import data_home, xdg

HANDLER = "org.velora.Windows.desktop"
MIMES = ("application/x-msdownload", "application/vnd.microsoft.portable-executable",
         "application/x-msi", "application/vnd.ms-msi")


def write_file(path, content):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=path.parent, delete=False) as out:
        temporary = Path(out.name)
        try:
            out.write(content)
            out.flush()
            os.fsync(out.fileno())
            os.replace(temporary, path)
        finally:
            temporary.unlink(missing_ok=True)


def field(value):
    return value.replace("\\", "\\\\").replace("\n", "\\n").replace("\r", "\\r").replace("\t", "\\t")


def command():
    path = xdg("XDG_CONFIG_HOME", ".config") / "quickshell/ii/scripts/helper"
    # Generic xdg-mime looks up the first Exec word literally, including quotes.
    # Quote only paths that need desktop-entry escaping.
    if re.fullmatch(r"[\w./-]+", str(path)):
        return f"{path} windows-apps"
    return desktop_quote(path) + " windows-apps"


def publish(apps, enabled):
    folder = data_home() / "applications"
    folder.mkdir(parents=True, exist_ok=True)
    entries = {}
    if enabled:
        entries[HANDLER] = ("Name=Windows applications\nName[ru]=Windows-приложения\nNoDisplay=true\n"
                            f"Exec={command()} open %f\nMimeType={';'.join(MIMES)};\n")
        for app in apps.values():
            original = app.get("desktop") and Path(app["desktop"]).is_file()
            if app.get("deleting") or (original and not app.get("runner")):
                continue
            category = "Game" if app["kind"] == "steam" else "Utility"
            name = app["name"] + " (Proton)" if original else app["name"]
            entry = (f"Name={field(name)}\nExec={command()} launch {app['id']}\n"
                     f"Icon={field(app.get('icon') or 'application-x-executable')}\nCategories={category};\n")
            # Proton's XWayland windows advertise steam_app_<SteamAppId>. umu
            # derives that ID from GAMEID, including for non-Steam programs.
            if app.get("group"):
                entry += f"StartupWMClass=steam_app_velora_{app['id']}\n"
            elif app["kind"] == "steam":
                entry += f"StartupWMClass=steam_app_{app['appid']}\n"
            entries[f"org.velora.Windows.{app['id']}.desktop"] = entry
    changed = False
    for name, body in entries.items():
        path = folder / name
        content = "[Desktop Entry]\nType=Application\nTerminal=false\nX-Velora-Windows=true\n" + body
        if not path.exists() or path.read_text() != content:
            write_file(path, content)
            changed = True
    for path in folder.glob("org.velora.Windows*.desktop"):
        if path.name not in entries and "\nX-Velora-Windows=true\n" in path.read_text(errors="replace"):
            path.unlink()
            changed = True
    if changed and shutil.which("update-desktop-database"):
        subprocess.run(["update-desktop-database", str(folder)], check=True)


def mime_file(path, enable):
    """Prepend our handler while active. Drop only that item when restoring the list."""
    original = path.read_text() if path.exists() else ""
    lines = original.splitlines(keepends=True)
    header = "[Default Applications]"
    start = next((i + 1 for i, line in enumerate(lines) if line.strip() == header), None)
    if start is None:
        if not enable:
            return
        if original and not original.endswith("\n"):
            lines.append("\n")
        lines.append(header + "\n")
        start = len(lines)
    end = next((i for i in range(start, len(lines)) if lines[i].strip().startswith("[")), len(lines))
    section = []
    remaining = set(MIMES)
    for line in lines[start:end]:
        key, sep, values = line.partition("=")
        if not sep or key.strip() not in remaining:
            section.append(line)
            continue
        remaining.remove(key.strip())
        names = [name for name in values.strip().split(";") if name]
        if enable:
            if names[:1] == [HANDLER]:
                section.append(line)
                continue
            names = [HANDLER] + [n for n in names if n != HANDLER]
        else:
            if HANDLER not in names:
                section.append(line)
                continue
            names = [n for n in names if n != HANDLER]
        if names:
            section.append(key + "=" + ";".join(names) + ";\n")
    if enable:
        if not lines[start - 1].endswith("\n"):
            lines[start - 1] += "\n"
        if remaining and section and not section[-1].endswith("\n"):
            section[-1] += "\n"
        section.extend(mime + "=" + HANDLER + ";\n" for mime in sorted(remaining))
    content = "".join(lines[:start] + section + lines[end:])
    if original != content:
        write_file(path, content)


def mime_paths():
    config = xdg("XDG_CONFIG_HOME", ".config")
    paths = [config / "mimeapps.list"]
    # Also handle desktop-specific priorities in KDE/Hyprland sessions.
    paths.extend(config / f"{name.lower()}-mimeapps.list" for name in os.environ.get("XDG_CURRENT_DESKTOP", "").split(":")
                 if re.fullmatch(r"[a-zA-Z0-9_-]+", name))
    return [paths[0], *(path for path in dict.fromkeys(paths[1:]) if path.is_file())]
