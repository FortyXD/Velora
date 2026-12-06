"""Discover launchable Windows shortcuts and installed Steam applications."""
import configparser
import hashlib
import os
from pathlib import Path, PureWindowsPath
import re
import shlex
import struct
import subprocess


def identity(*parts):
    return hashlib.sha256("\0".join(map(str, parts)).encode()).hexdigest()[:32]


def xdg(key, fallback):
    return Path(os.environ.get(key) or Path.home() / fallback)


def data_home():
    return xdg("XDG_DATA_HOME", ".local/share")


def steam_roots():
    flatpak = Path.home() / ".var/app/com.valvesoftware.Steam"
    roots = [(data_home() / "Steam", "steam"), (Path.home() / ".local/share/Steam", "steam"),
             (Path.home() / ".steam/steam", "steam"), (Path.home() / ".steam/root", "steam"),
             (flatpak / ".local/share/Steam", "flatpak"),
             (flatpak / "data/Steam", "flatpak")]
    return list(dict.fromkeys((path.resolve(), client) for path, client in roots))


def valve_file(path):
    if not path.is_file():
        return {}
    # Installed alongside umu. Import lazily so Settings works before opt-in.
    try:
        import vdf
    except ImportError as exc:
        raise ValueError("Install the python-vdf package to read Steam libraries.") from exc
    def lowercase_keys(value):
        if isinstance(value, dict):
            return {key.lower(): lowercase_keys(item) for key, item in value.items()}
        return value

    try:
        with path.open(encoding="utf-8", errors="replace") as stream:
            return lowercase_keys(vdf.load(stream))
    except (OSError, ValueError, SyntaxError):
        return {}


def libraries(root):
    paths = [root]
    for folder in ("steamapps", "config"):
        for value in valve_file(root / folder / "libraryfolders.vdf").get("libraryfolders", {}).values():
            path = value.get("path") if isinstance(value, dict) else value
            if isinstance(path, str) and Path(path).is_absolute():
                paths.append(Path(path))
    return list(dict.fromkeys(paths))


def is_proton(path):
    return (path / "proton").is_file() and (path / "toolmanifest.vdf").is_file()


def builds_directory():
    # A Flatpak client can read its own data directory. Native Steam and umu
    # use the host compatibilitytools.d directory on other installations.
    for root, client in steam_roots():
        if client == "flatpak" and (root / "steamapps").is_dir():
            return root / "compatibilitytools.d"
    return data_home() / "Steam/compatibilitytools.d"


def proton_builds(configured=()):
    dirs = [data_home() / "velora/windows-apps/builds", Path("/usr/share/steam/compatibilitytools.d"),
            data_home() / "umu/compatibilitytools"]
    for root, _ in steam_roots():
        if root.is_dir():
            dirs.append(root / "compatibilitytools.d")
            try:
                libs = libraries(root)
            except ValueError:  # python-vdf is optional until Windows support is enabled.
                libs = [root]
            dirs.extend(lib / "steamapps/common" for lib in libs)
    builds = {str(p.resolve()) for folder in dirs for p in folder.glob("*") if is_proton(p)}
    builds.update(path for path in configured if path and path != "auto" and is_proton(Path(path)))
    return sorted(builds, key=lambda p: (Path(p).name.casefold(), p))


def steam_apps():
    seen = set()
    for root, client in steam_roots():
        if not root.is_dir():
            continue
        config = valve_file(root / "config/config.vdf").get("installconfigstore", {}).get("software", {})
        mappings = config.get("valve", {}).get("steam", {}).get("compattoolmapping", {})
        for library in libraries(root):
            base = library / "steamapps"
            for manifest in sorted(base.glob("appmanifest_*.acf")):
                app = valve_file(manifest).get("appstate", {})
                appid = app.get("appid", "")
                if not appid.isascii() or not appid.isdecimal() or appid in seen:
                    continue
                override = app.get("userconfig", {}).get("platform_override_source", "")
                tool = mappings.get(appid, {}).get("name", "").lower()
                has_prefix = (base / "compatdata" / appid / "pfx/drive_c").is_dir()
                if override == "linux" or not (override == "windows" or "proton" in tool or has_prefix):
                    continue
                if not app.get("installdir") or not (base / "common" / app["installdir"]).is_dir():
                    continue
                seen.add(appid)
                yield dict(id=identity("steam", appid), kind="steam", name=app.get("name") or appid,
                           appid=appid, client=client, icon=f"steam_icon_{appid}")


def shortcut_files(prefix):
    drive = prefix / "drive_c"
    folders = [drive / "ProgramData/Microsoft/Windows/Start Menu/Programs"]
    for user in (drive / "users").glob("*"):
        folders.extend([user / "AppData/Roaming/Microsoft/Windows/Start Menu/Programs", user / "Desktop"])
    seen = set()
    for folder in folders:
        # Some Wine desktops are symlinks to the user's Linux desktop.
        if not folder.resolve().is_relative_to(drive.resolve()):
            continue
        for path in sorted(folder.rglob("*")):
            if path.suffix.lower() != ".lnk" or not path.is_file() or not path.resolve().is_relative_to(drive.resolve()):
                continue
            if re.search(r"uninstall|unins\d*\b|деинстал|удаление|удалить", path.stem, re.I):
                continue
            target = shortcut_target(path, prefix)
            if target and target.suffix.lower() not in (".exe", ".com", ".bat", ".cmd"):
                continue
            with path.open("rb") as link:
                key = (path.stem.casefold(), str(target) if target else link.read(4096))
            if key not in seen:
                seen.add(key)
                yield path


def shortcut_target(path, prefix):
    """Read the local target from Shell Link LinkInfo for discovery and icon extraction.
    Wine itself resolves and launches the original shortcut, including its arguments.
    """
    try:
        with path.open("rb") as stream:
            buf = stream.read(1024 * 1024)
        def number(at):
            return struct.unpack_from("<I", buf, at)[0]
        if number(0) != 0x4c or not number(20) & 2:
            return None
        pos = 76
        if number(20) & 1:
            pos += 2 + struct.unpack_from("<H", buf, pos)[0]
        if not number(pos + 8) & 1:
            return None
        wide = number(pos + 4) >= 36 and number(pos + 28) != 0
        start = pos + number(pos + (28 if wide else 16))
        raw = buf[start:pos + number(pos)]
        if wide:
            value = raw[:len(raw) // 2 * 2].decode("utf-16le", "replace").split("\0")[0]
        else:
            value = raw.split(b"\0")[0].decode("cp1252")
        win = PureWindowsPath(value)
        if win.drive.lower() == "c:":
            resolved = prefix.joinpath("drive_c", *win.parts[1:]).resolve()
            if resolved.is_relative_to((prefix / "drive_c").resolve()) and resolved.is_file():
                return resolved
    except (OSError, ValueError, struct.error):
        pass
    return None


def shortcut_exe(path, prefix):
    target = shortcut_target(path, prefix)
    return target if target and target.suffix.lower() == ".exe" else None


def read_entry(file):
    ini = configparser.ConfigParser(interpolation=None, strict=False)
    try:
        ini.read(file, encoding="utf-8")
        return dict(ini["Desktop Entry"])
    except (OSError, UnicodeError, KeyError, configparser.Error):
        return {}


def wine_entry_target(entry):
    try:
        args = shlex.split(entry.get("exec", "").replace("\\\\", "\\"))
    except ValueError:
        return None
    if not args or args[0] != "env":
        return None
    prefix = next((Path(arg[11:]) for arg in args if arg.startswith("WINEPREFIX=")), None)
    if prefix is None or not prefix.is_absolute():
        return None
    for target in args:
        if target.lower().endswith((".lnk", ".exe")) and target.lower() != "start.exe":
            win = PureWindowsPath(target)
            if win.drive.lower() == "c:":
                return prefix.resolve(), prefix.joinpath("drive_c", *win.parts[1:]).resolve()
            if Path(target).is_absolute():
                return prefix.resolve(), Path(target).resolve()
    return None


def discover(extra_prefix=None):
    prefixes = {Path(os.environ.get("WINEPREFIX") or Path.home() / ".wine").resolve()}
    managed = (data_home() / "velora/windows-apps").resolve()
    if extra_prefix:
        extra = Path(extra_prefix).expanduser().resolve()
        if extra.is_relative_to(managed):
            raise ValueError("This environment already belongs to Velora.")
        if not (extra / "drive_c").is_dir():
            raise ValueError("Choose a Wine prefix containing drive_c.")
        prefixes.add(extra)
    apps = {app["id"]: app for app in steam_apps()}
    linked = {}
    folders = [data_home(), *map(Path, os.environ.get("XDG_DATA_DIRS", "/usr/local/share:/usr/share").split(":"))]
    for folder in folders:
        base = folder / "applications"
        for file in base.rglob("*.desktop"):
            if file.name.startswith("org.velora.Windows"):
                continue
            entry = read_entry(file)
            if entry.get("nodisplay", "").lower() == "true" or entry.get("hidden", "").lower() == "true":
                continue
            match = re.search(r"steam://(?:run|rungameid)/(\d+)\b", entry.get("exec", ""), re.I)
            if match:
                key = identity("steam", match[1])
                if key in apps:
                    apps[key].setdefault("desktop", str(file))
            elif "WINEPREFIX=" in entry.get("exec", ""):
                target = wine_entry_target(entry)
                if target and not target[0].is_relative_to(managed):
                    linked.setdefault(target, (file, entry))
                    prefixes.add(target[0])
    for prefix in sorted(prefixes):
        if prefix.is_relative_to(managed):
            continue
        for path in shortcut_files(prefix):
            key = identity("wine", prefix, path)
            app = dict(id=key, kind="wine", name=path.stem, target=str(path), prefix=str(prefix))
            existing = linked.pop((prefix, path.resolve()), None)
            if not existing:
                existing = linked.pop((prefix, shortcut_exe(path, prefix)), None)
            if existing:
                file, entry = existing
                app.update(desktop=str(file), icon=entry.get("icon", ""), name=entry.get("name", path.stem))
            apps[key] = app
    for (prefix, target), (file, entry) in linked.items():
        if target.is_file():
            key = identity("wine", prefix, target)
            apps[key] = dict(id=key, kind="wine", name=entry.get("name", target.stem), target=str(target),
                             prefix=str(prefix), desktop=str(file), icon=entry.get("icon", ""))
    return sorted(apps.values(), key=lambda app: app["name"].casefold())


def extract_icon(exe, output):
    if not exe:
        return ""
    try:
        from PIL import Image
        from io import BytesIO
        listing = subprocess.check_output(["wrestool", "-l", "-t14", str(exe)], stderr=subprocess.DEVNULL, timeout=5)
        match = re.search(rb"--name=(\d+)\b", listing)
        if not match:
            return ""
        icon = subprocess.check_output(["wrestool", "-x", "-t14", "-n", match[1].decode(), str(exe)],
                                       stderr=subprocess.DEVNULL, timeout=5)
        with Image.open(BytesIO(icon)) as bitmap:
            output.parent.mkdir(parents=True, exist_ok=True)
            bitmap.thumbnail((256, 256))
            bitmap.save(output, "PNG")
        return str(output)
    except (OSError, ValueError, subprocess.SubprocessError):
        return ""
