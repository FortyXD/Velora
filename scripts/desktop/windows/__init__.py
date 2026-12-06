"""Proton application library for the user's Velora session."""
import contextlib
from dataclasses import dataclass
import fcntl
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shlex
import shutil
import subprocess
import sys

from . import catalog, desktop, releases


ARG_COUNTS = {"status": (0, 0), "open": (1, 1), "launch": (1, 1), "add": (1, 1),
              "discover": (0, 1), "import": (1, 2), "configure": (3, 3), "winetricks": (2, 2),
              "relocate": (2, 2), "remove": (1, 1), "purge": (1, 1), "releases": (1, 2), "download": (2, 2)}
PACMAN_CONFIG = Path("/etc/pacman.conf")


def state_dir():
    return catalog.xdg("XDG_STATE_HOME", ".local/state") / "velora/windows-apps"


def storage():
    return catalog.data_home() / "velora/windows-apps"


def read_state():
    path = state_dir() / "library.json"
    try:
        state = json.loads(path.read_text())
    except FileNotFoundError:
        return {"enabled": False, "apps": {}, "runner": "", "associations": []}
    for app in state["apps"].values():
        if app.get("group") in state.get("runners", {}):
            app.setdefault("runner", state["runners"][app["group"]])
    return state


@contextlib.contextmanager
def lock(key, shared=False, wait=True):
    if not re.fullmatch(r"[a-z0-9-]+", key):
        raise ValueError("Invalid environment identifier.")
    directory = state_dir() / "locks"
    directory.mkdir(parents=True, exist_ok=True)
    with (directory / key).open("a+") as handle:
        flags = fcntl.LOCK_SH if shared else fcntl.LOCK_EX
        try:
            fcntl.flock(handle, flags if wait else flags | fcntl.LOCK_NB)
        except BlockingIOError as exc:
            raise ValueError("This environment is in use. Close its applications and retry.") from exc
        yield handle


@contextlib.contextmanager
def launch_session(group, runner):
    # Wine processes can share a prefix and wineserver only with the same build.
    # Serialize the short admission step, then keep a shared lock for the run.
    with contextlib.ExitStack() as session:
        with lock("start-" + group):
            handle = session.enter_context(lock(group, shared=True))
            handle.seek(0)
            selection = json.dumps(runner or "auto")
            if handle.read() != selection:
                session.close()
                handle = session.enter_context(lock(group, wait=False))
                handle.truncate(0)
                handle.write(selection)
                handle.flush()
                fcntl.flock(handle, fcntl.LOCK_SH)
        yield


@contextlib.contextmanager
def edit(require_enabled=True):
    with lock("library"):
        state = read_state()
        if require_enabled and not state["enabled"]:
            raise ValueError("Enable Windows applications in Advanced settings.")
        yield state
        desktop.write_file(state_dir() / "library.json", json.dumps(state, ensure_ascii=False))
        desktop.publish(state["apps"], state["enabled"])


def runtime_packages(packages):
    """Match any missing 32-bit Vulkan provider to the installed 64-bit drivers."""
    if not shutil.which("pacman") or platform.machine() != "x86_64":
        return packages
    check = subprocess.run(["pacman", "-T", "lib32-vulkan-driver"], capture_output=True)
    if check.returncode != 127:
        return packages
    installed = subprocess.run(["pacman", "-Qq"], capture_output=True, text=True)
    if installed.returncode:
        return packages
    names = set(installed.stdout.splitlines())
    drivers = names.intersection({"nvidia-utils", "vulkan-radeon", "vulkan-intel", "vulkan-nouveau",
                                 "vulkan-virtio", "vulkan-swrast", "vulkan-gfxstream", "vulkan-dzn"})
    return [*packages, *sorted("lib32-" + driver for driver in drivers)]


@dataclass(frozen=True)
class RepositorySetup:
    problem: str = ""
    upgrade: bool = False
    enable_multilib: bool = False


def repository_setup(*, packages_missing):
    if platform.machine() != "x86_64" or not shutil.which("pacman") or not shutil.which("pacman-conf"):
        return RepositorySetup("Windows applications require Arch Linux x86_64.")
    if not packages_missing:
        return RepositorySetup()
    repos = subprocess.run(["pacman-conf", "--repo-list"], capture_output=True, text=True)
    if repos.returncode:
        return RepositorySetup(repos.stderr.strip() or "Could not read the pacman configuration.")
    if "multilib" not in repos.stdout.splitlines():
        try:
            stock = re.search(r"^#\[multilib\]\n#Include = /etc/pacman\.d/mirrorlist$", PACMAN_CONFIG.read_text(), re.M)
        except OSError:
            stock = None
        return RepositorySetup("Enable [multilib] and its Include line in /etc/pacman.conf, then run sudo pacman -Syu.",
                               upgrade=bool(stock), enable_multilib=bool(stock))
    if subprocess.run(["pacman", "-Si", "multilib/umu-launcher"], stdout=subprocess.DEVNULL,
                      stderr=subprocess.DEVNULL).returncode:
        return RepositorySetup("Refresh the Arch package databases with sudo pacman -Syu, then retry.", upgrade=True)
    return RepositorySetup()


def install_packages(packages, *, upgrade=False, enable_multilib=False):
    command = ["/usr/bin/pacman", "-Syu" if upgrade else "-S", "--needed", "--noconfirm", "--", *packages]
    if enable_multilib:
        # Authorize both system changes together. The shell code is fixed and
        # passes the configuration path and pacman arguments through verbatim.
        edit_stanza = r"/^#\[multilib\]$/{N;s|^#\[multilib\]\n#Include = /etc/pacman\.d/mirrorlist$|[multilib]\nInclude = /etc/pacman.d/mirrorlist|;}"
        command = ["/usr/bin/sh", "-ec", '/usr/bin/sed --follow-symlinks -i "$1" "$2"\nshift 2\nexec "$@"',
                   "velora-windows-apps", edit_stanza, str(PACMAN_CONFIG), *command]
    print("Installing Windows support packages…", file=sys.stderr, flush=True)
    if sys.stdin.isatty():
        result = subprocess.run(["sudo", "--", *command], stdout=sys.stderr)
    else:
        result = subprocess.run(["pkexec", "--disable-internal-agent", *command],
                                stdin=subprocess.DEVNULL, stdout=sys.stderr)
        if result.returncode in (126, 127):
            raise ValueError("Administrator authorization was not granted.")
    if result.returncode:
        raise ValueError("Package installation did not finish. Retry to enable Windows applications.")


def setup_system(missing, *, allow_upgrade=True):
    """Recheck the current repositories before requesting a package transaction."""
    setup = repository_setup(packages_missing=bool(missing))
    if setup.problem and not (allow_upgrade and setup.upgrade):
        raise ValueError(setup.problem)
    if missing:
        install_packages(missing, upgrade=setup.upgrade, enable_multilib=setup.enable_multilib)


def log_path(key):
    return state_dir() / "logs" / (key + ".log")


def execute(command, key, *, env=None, cwd=None):
    log = log_path(key)
    log.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with log.open("w") as out:
        try:
            if key == "setup":
                with subprocess.Popen(command, env=env, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                      text=True, errors="replace") as process:
                    for line in process.stdout:
                        out.write(line)
                        out.flush()
                        print(line.rstrip(), file=sys.stderr, flush=True)
                    if code := process.wait():
                        raise subprocess.CalledProcessError(code, command)
            else:
                subprocess.run(command, env=env, cwd=cwd, stdout=out, stderr=subprocess.STDOUT, check=True)
        except (OSError, subprocess.CalledProcessError) as exc:
            print(exc, file=out)
            raise ValueError(f"{exc} ({log})") from exc


def run_proton(prefix, runner, arguments, key, cwd=None):
    prefix.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ, WINEPREFIX=str(prefix), GAMEID=f"umu-velora_{key}")
    env.pop("PROTONPATH", None)
    if runner and runner != "auto":
        if not catalog.is_proton(Path(runner)):
            raise ValueError("The selected Proton build is unavailable.")
        env["PROTONPATH"] = runner
    env["WINEDLLOVERRIDES"] = ";".join(filter(None, (env.get("WINEDLLOVERRIDES", "").rstrip(";"), "winemenubuilder.exe=d")))
    execute(["umu-run", *arguments], key, env=env, cwd=cwd)


def prefix_ready(prefix):
    return (prefix / ".velora-ready").is_file() and (prefix / "drive_c/windows").is_dir()


def prepare_prefix(prefix, runner, key):
    # An empty umu-run invocation creates the prefix, but some Proton builds
    # then report a failed launch. A successful built-in command verifies both.
    run_proton(prefix, runner, ["cmd.exe", "/d", "/c", "exit", "0"], key)
    (prefix / ".velora-ready").touch()


def activate(enable):
    state = read_state()
    prepared = prefix_ready(storage() / "one-time")
    if enable and not prepared and (os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY")):
        print("Preparing Proton…", flush=True, file=sys.stderr)
        prepare_prefix(storage() / "one-time", state["runner"], "setup")
    if not enable and not state["enabled"] and not state["associations"]:
        return
    with edit(require_enabled=False) as state:
        changed = enable != state["enabled"]
        state["enabled"] = enable
        if changed and enable:
            state["associations"] = list(map(str, desktop.mime_paths()))
            state["pending_associations"] = True
    # Persist intent before touching MIME files so an interrupted setup can be retried.
    if not enable or state.get("pending_associations"):
        for path in state["associations"]:
            desktop.mime_file(Path(path), enable)
        with edit(require_enabled=False) as state:
            state.pop("pending_associations", None)
            if not enable:
                state["associations"] = []


def local_file(value, extensions):
    path = Path(value).expanduser().absolute()
    if path.suffix.lower() not in extensions or not path.is_file():
        raise ValueError("Choose an existing Windows application file.")
    return path


def app_for(state, key, *, deleting=False):
    if not state["enabled"] or key not in state["apps"]:
        raise ValueError("This application is no longer available.")
    app = state["apps"][key]
    if app.get("deleting") and not deleting:
        raise ValueError("Finish deleting this environment in Advanced settings.")
    return app


def owned_app(target, group, kind):
    key = catalog.identity(kind, group, target)
    exe = target if target.suffix.lower() == ".exe" else catalog.shortcut_exe(target, storage() / "prefixes" / group)
    icon = catalog.extract_icon(exe, storage() / "icons" / (key + ".png"))
    return dict(id=key, kind=kind, group=group, target=str(target), name=target.stem,
                icon=icon, args=[])


def add_portable(path):
    path = local_file(path, {".exe"})
    group = catalog.identity("portable", path)
    with edit() as state:
        existing = next((a for a in state["apps"].values() if a.get("kind") == "portable" and a["target"] == str(path)), None)
        if existing:
            return app_for(state, existing["id"])["id"]
        app = owned_app(path, group, "portable")
        state["apps"].setdefault(app["id"], app)
    return app["id"]


def run_target(prefix, runner, path, args, key):
    if path.suffix.lower() == ".lnk":
        # Proton tracks the launched application. Wine's extra /wait on a
        # shell link can report an error after its window closed successfully.
        command = ["start.exe", "/unix", str(path), *args]
    elif path.suffix.lower() == ".msi":
        command = ["msiexec.exe", "/i", "Z:" + str(path).replace("/", "\\"), *args]
    else:
        command = [str(path), *args]
    run_proton(prefix, runner, command, key, cwd=path.parent)


def dialog(*args):
    result = subprocess.run(["kdialog", "--title", tr("Windows applications"), *args], capture_output=True, text=True)
    if result.returncode not in (0, 1, 2):
        raise ValueError(result.stderr.strip() or "Could not open the file dialog.")
    return result.stdout.strip() if result.returncode == 0 else None


def tr(key):
    config = catalog.xdg("XDG_CONFIG_HOME", ".config") / "velora/config.json"
    try:
        lang = json.loads(config.read_text()).get("language", {}).get("ui", "auto")
    except (OSError, ValueError):
        lang = "auto"
    if lang == "auto":
        lang = next((os.environ[k] for k in ("LC_ALL", "LC_MESSAGES", "LANG") if os.environ.get(k)), "en")
    if lang.startswith("ru"):
        source = Path(__file__).resolve().parents[3] / "dots/.config/quickshell/ii/translations/ru_RU.json"
        return json.loads(source.read_text()).get(key, key)
    return key


def install(path):
    path = local_file(path, {".exe", ".msi"})
    with path.open("rb") as stream:
        group = catalog.identity("installer", path, hashlib.file_digest(stream, "sha256").hexdigest())
    prefix = storage() / "prefixes" / group
    with lock(group, wait=False):
        state = read_state()
        if not state["enabled"]:
            raise ValueError("Enable Windows applications in Advanced settings.")
        if any(app.get("deleting") and app.get("group") == group for app in state["apps"].values()):
            raise ValueError("Finish deleting this environment in Advanced settings.")
        runner = state.get("runners", {}).get(group, state["runner"])
        # Skip shortcuts shipped by Wine/Proton itself on a new installation.
        if not prefix_ready(prefix):
            prepare_prefix(prefix, runner, group)
            # A Wine desktop can point into the login user's real Desktop. Keep
            # shortcuts from this managed installer inside its own environment.
            for personal in (prefix / "drive_c/users").glob("*/Desktop"):
                if personal.is_symlink() and not personal.resolve().is_relative_to(prefix.resolve()):
                    personal.unlink()
                    personal.mkdir()
        baseline = prefix / ".velora-stock-shortcuts.json"
        if not baseline.exists():
            desktop.write_file(baseline, json.dumps([str(p.relative_to(prefix)) for p in catalog.shortcut_files(prefix)]))
        stock = set(json.loads(baseline.read_text()))
        run_target(prefix, runner, path, [], group)
        targets = [p for p in catalog.shortcut_files(prefix) if str(p.relative_to(prefix)) not in stock]
        if not targets:
            choice = dialog("--getopenfilename", str(prefix / "drive_c"), "*.exe *.EXE|" + tr("Windows executable"))
            if not choice:
                return
            exe = local_file(choice, {".exe"}).resolve()
            if not exe.is_relative_to((prefix / "drive_c").resolve()):
                raise ValueError("Choose an executable in this installation.")
            targets = [exe]
        with edit() as state:
            current = {str(target) for target in targets}
            stale = [key for key, app in state["apps"].items()
                     if app.get("group") == group and app["target"] not in current]
            for key in stale:
                del state["apps"][key]
                (storage() / "icons" / (key + ".png")).unlink(missing_ok=True)
            for target in targets:
                app = owned_app(target, group, "installed")
                previous = state["apps"].get(app["id"], {})
                state["apps"][app["id"]] = dict(app, args=previous.get("args", []), runner=previous.get("runner", ""))


def open_file(value):
    state = read_state()
    if not state["enabled"]:
        raise ValueError("Enable Windows applications in Advanced settings.")
    path = local_file(value, {".exe", ".msi"})
    if path.suffix.lower() == ".msi":
        if dialog("--yesno", tr("Install this Windows package?") + "\n" + str(path)) is not None:
            install(path)
        return
    for app in state["apps"].values():
        if app.get("target") == str(path):
            return launch(app["id"])
    action = dialog("--menu", path.name, "once", tr("Run once"), "portable", tr("Add to applications"),
                    "install", tr("Run installer"))
    if action == "portable":
        add_portable(path)
    elif action == "install":
        install(path)
    elif action == "once":
        with lock("one-time", wait=False):
            run_target(storage() / "one-time", read_state()["runner"], path, [], "one-time")


def launch(key):
    state = read_state()
    app = app_for(state, key)
    if app["kind"] == "wine" and app.get("runner"):
        prefix = Path(app["prefix"])
        target = Path(app["target"])
        if not target.is_file():
            raise ValueError("The application file is missing.")
        with launch_session(catalog.identity("wine", prefix), app["runner"]):
            run_target(prefix, app["runner"], target, [], key)
    elif app.get("desktop") and Path(app["desktop"]).is_file():
        execute(["gio", "launch", app["desktop"]], key)
    elif app["kind"] == "steam":
        command = ["flatpak", "run", "com.valvesoftware.Steam"] if app["client"] == "flatpak" else ["steam"]
        execute([*command, "-applaunch", app["appid"]], key)
    elif app["kind"] == "wine":
        execute(["wine", "start", "/unix", app["target"]], key, env=dict(os.environ, WINEPREFIX=app["prefix"]))
    else:
        group = app["group"]
        runner = app.get("runner") or state["runner"]
        with launch_session(group, runner):
            state = read_state()
            app = app_for(state, key)
            target = Path(app["target"])
            if not target.is_file() and app["kind"] == "portable":
                new = dialog("--getopenfilename", str(Path.home()), "*.exe *.EXE|" + tr("Locate the moved executable"))
                if not new:
                    return
                target = relocate(key, new)
            if not target.is_file():
                raise ValueError("The application file is missing.")
            run_target(storage() / "prefixes" / group, runner, target, app["args"], key)


def relocate(key, value):
    path = local_file(value, {".exe"})
    with edit() as state:
        app = app_for(state, key)
        if app["kind"] != "portable":
            raise ValueError("Choose a portable application.")
        app["target"] = str(path)
    return path


def configure(key, field, value):
    if field == "runner" and value not in ("", "auto"):
        path = Path(value).expanduser().absolute()
        if not catalog.is_proton(path):
            raise ValueError("Choose a Proton directory containing proton and toolmanifest.vdf.")
        value = str(path)
    with edit(require_enabled=key != "default") as state:
        if key == "default" and field == "runner":
            state["runner"] = value
            return
        app = app_for(state, key)
        if field == "runner" and ("group" in app or app["kind"] == "wine"):
            app["runner"] = value
            return
        if "group" not in app:
            raise ValueError("This application is managed by Steam or Wine.")
        if field == "arguments":
            app["args"] = shlex.split(value)
        else:
            raise ValueError("Unknown application setting.")


def remove(key, purge):
    app = app_for(read_state(), key, deleting=purge)
    group = app.get("group")
    if purge and not group:
        raise ValueError("This application is managed by Steam or Wine.")
    with lock(group, wait=False) if group else contextlib.nullcontext():
        if purge:
            # Withdraw every launcher before removing any files. An interrupted
            # deletion stays visible in Settings and can be finished on retry.
            with edit() as state:
                app_for(state, key, deleting=True)
                for sibling in state["apps"].values():
                    if sibling.get("group") == group:
                        sibling["deleting"] = True
            prefix = storage() / "prefixes" / group
            if prefix.exists():
                shutil.rmtree(prefix)
        with edit() as state:
            app_for(state, key, deleting=purge)
            keys = [k for k, a in state["apps"].items() if a.get("group") == group] if purge else [key]
            if purge:
                state.get("runners", {}).pop(group, None)
            for k in keys:
                del state["apps"][k]
                (storage() / "icons" / (k + ".png")).unlink(missing_ok=True)


def installed_builds(state):
    return catalog.proton_builds([state["runner"], *(app.get("runner") for app in state["apps"].values())])


def status(*, packages_missing=None):
    state = read_state()
    groups = {}
    for app in state["apps"].values():
        if group := app.get("group"):
            groups.setdefault(group, []).append(app["name"])
    apps = []
    for app in state["apps"].values():
        group = app.get("group")
        log = log_path(app["id"])
        apps.append(dict(app, arguments=shlex.join(app.get("args", [])), siblings=groups.get(group, []),
                         runner=app.get("runner", ""), log=str(log) if log.is_file() else ""))
    check_repositories = not state["enabled"] if packages_missing is None else packages_missing
    setup = repository_setup(packages_missing=check_repositories)
    return dict(enabled=state["enabled"], runner=state["runner"], apps=sorted(apps, key=lambda a: a["name"].casefold()),
                builds=installed_builds(state),
                problem=setup.problem, systemSetup=setup.upgrade,
                prepared=not packages_missing and not setup.problem and prefix_ready(storage() / "one-time") and bool(shutil.which("umu-run")),
                setupLog=str(log_path("setup")) if log_path("setup").is_file() else "")


def dispatch(action, args):
    minimum, maximum = ARG_COUNTS[action]
    if not minimum <= len(args) <= maximum:
        raise ValueError(f"Incorrect number of arguments for windows-apps {action}.")
    if action == "status":
        return status()
    if action == "releases":
        return releases.available(*args, builds=installed_builds(read_state()))
    if action == "download":
        with lock("download-" + catalog.identity(*args)):
            releases.install(*args, builds=installed_builds(read_state()))
        return
    if action == "configure":
        return configure(*args)
    if not read_state()["enabled"]:
        raise ValueError("Enable Windows applications in Advanced settings.")
    if action == "discover":
        return catalog.discover(*args)
    if action == "import":
        key, *prefix = args
        candidates = catalog.discover(*prefix)
        app = next((a for a in candidates if a["id"] == key), None)
        if not app:
            raise ValueError("This application is no longer available.")
        if app["kind"] == "wine" and not app.get("icon"):
            target = Path(app["target"])
            exe = target if target.suffix.lower() == ".exe" else catalog.shortcut_exe(target, Path(app["prefix"]))
            app["icon"] = catalog.extract_icon(exe, storage() / "icons" / (key + ".png"))
        with edit() as state:
            if app["kind"] == "wine" and key in state["apps"]:
                app["runner"] = state["apps"][key].get("runner", "")
            state["apps"][key] = app
    elif action == "open":
        open_file(*args)
    elif action == "launch":
        launch(*args)
    elif action == "add":
        add_portable(*args)
    elif action == "relocate":
        relocate(*args)
    elif action in ("remove", "purge"):
        remove(args[0], action == "purge")
    elif action == "winetricks":
        key, value = args
        verbs = value.split()
        if not verbs or not all(re.fullmatch(r"[a-zA-Z][a-zA-Z0-9_-]*", v) for v in verbs):
            raise ValueError("Enter Winetricks component names separated by spaces.")
        app = app_for(read_state(), key)
        if "group" not in app:
            raise ValueError("This application is managed by Steam or Wine.")
        group = app["group"]
        with lock(group, wait=False):
            state = read_state()
            app = app_for(state, key)
            prefix = storage() / "prefixes" / group
            receipt = prefix / "winetricks.log"
            installed = set(receipt.read_text(errors="replace").splitlines()) if receipt.is_file() else set()
            remaining = [verb for verb in dict.fromkeys(verbs) if verb not in installed]
            if remaining:
                run_proton(prefix, app.get("runner") or state["runner"], ["winetricks", *remaining], key)
    else:
        raise ValueError("Unknown Windows application operation.")
