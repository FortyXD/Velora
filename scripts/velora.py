#!/usr/bin/env python3
"""Velora's Arch installer and updater. Uses only the Python standard library."""
from __future__ import annotations

import argparse
from contextlib import ExitStack, contextmanager
from datetime import datetime, timezone
import errno
import fcntl
from fnmatch import fnmatchcase
from functools import partial
import hashlib
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import stat
import subprocess
import sys
import tempfile
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen
from xml.etree.ElementTree import ParseError

if sys.version_info < (3, 11):
    sys.exit("Velora requires Python 3.11 or newer. Install the Arch 'python' package.")
import tomllib

sys.path.insert(0, str(Path(__file__).resolve().parent))
import update_gui
from desktop import desktop_quote, greeter, kde, login_manager, windows
from installer import builds
from installer.journal import move_to_backup, read_changes, record_change
from installer.runtime import publish_template, sync_runtime

ROOT = Path(__file__).resolve().parents[1]


class VeloraError(Exception):
    """A maintenance failure whose message can be shown directly to the CLI user."""
    pass


class NoUpstream(VeloraError):
    """The checked-out branch follows no remote."""


def run(command, *, cwd=None, capture=False, dry=False, env=None, timeout=None):
    """Execute one command with a stable locale. Turn a child failure or timeout into a CLI diagnostic."""
    command = [str(arg) for arg in command]
    gui = os.environ.get("VELORA_GUI_UPDATE") == "1"
    package_sudo = Path(__file__).with_name("package-sudo")
    executable = Path(command[1] if command[0] == "sudo" and len(command) > 1 else command[0]).name
    package_write = executable in ("pacman", "makepkg", "yay", "paru") and any(
        arg in ("--syncdeps", "--install") or arg.startswith(("-S", "-U", "-s")) for arg in command[1:])
    if gui and package_write:
        index = command.index("--") if "--" in command else len(command)
        if "--noconfirm" not in command:
            command.insert(index, "--noconfirm")
        if executable in ("yay", "paru"):
            command[index:index] = ["--sudoflags=-A", *(["--answerclean", "None", "--answerdiff", "None", "--answeredit", "None"]
                                                        if executable == "yay" else ["--skipreview"])]
    protect = package_write and (gui or Path("/run/systemd/seats").is_dir())
    if protect and command[:2] == ["sudo", "pacman"]:
        # This also works when the installed version of the GUI worker predates the wrapper.
        command = ["/usr/bin/bash", str(package_sudo), *command[1:]]
    if dry:
        print("  Would run: " + shlex.join(command))
        return ""
    sys.stdout.flush()
    environment = dict(os.environ if env is None else env, LANG="C.UTF-8", LC_ALL="C.UTF-8")
    try:
        with ExitStack() as stack:
            if protect and executable in ("makepkg", "yay", "paru"):
                # The build runs as the user. Protect pacman when the helper calls sudo.
                folder = Path(stack.enter_context(tempfile.TemporaryDirectory(prefix="velora-package-")))
                (folder / "sudo").symlink_to(package_sudo)
                environment["PATH"] = str(folder) + os.pathsep + environment.get("PATH", os.defpath)
            result = subprocess.run(command, cwd=cwd, env=environment, text=True,
                                    capture_output=capture, check=True, timeout=timeout)
    except subprocess.CalledProcessError as error:
        detail = "\n".join(part.strip() for part in (error.stdout, error.stderr) if part and part.strip()) if capture else ""
        raise VeloraError(f"Command failed ({error.returncode}): {shlex.join(command)}"
                          + (f"\n{detail}" if detail else "")) from error
    except (OSError, subprocess.TimeoutExpired) as error:
        raise VeloraError(f"Could not run {command[0]}: {error}") from error
    return result.stdout.strip() if capture else ""


def xdg(name, default):
    """Resolve an XDG directory override with a home-relative fallback."""
    return Path(os.environ.get(name) or Path.home() / default).expanduser().absolute()


def state_dir():
    """Return the per-user root for install records, update status and recovery journals."""
    return xdg("XDG_STATE_HOME", ".local/state") / "velora"


def read_json(path, default=None):
    """Treat a missing state file as a first run. Propagate malformed JSON so it can be diagnosed."""
    try:
        return json.loads(path.read_text())
    except FileNotFoundError:
        return {} if default is None else default


def write_json(path, data):
    """Replace a state file only after the new JSON has been written and flushed to disk."""
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as temp:
        temp_path = Path(temp.name)
        try:
            json.dump(data, temp, indent=2)
            temp.write("\n")
            temp.flush()
            os.fsync(temp.fileno())
            os.replace(temp_path, path)
        finally:
            temp_path.unlink(missing_ok=True)


@contextmanager
def operation_lock(filename="operation.lock", busy_message="Another Velora operation is running. Wait for it to finish."):
    """Keep concurrent writers of the same state out until the context exits."""
    state_dir().mkdir(parents=True, exist_ok=True)
    with (state_dir() / filename).open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as error:
            raise VeloraError(busy_message) from error
        yield


def manifest():
    """Load component definitions and validate package names before building a pacman command."""
    with (ROOT / "dependencies/arch.toml").open("rb") as source:
        data = tomllib.load(source)
    if data.get("version") != 1 or not data.get("features"):
        raise VeloraError("Unsupported dependency manifest.")
    for feature in data["features"].values():
        for package in feature.get("repo", []) + feature.get("aur", []):
            if not re.fullmatch(r"[a-zA-Z0-9@_+][a-zA-Z0-9@._+:-]*", package):
                raise VeloraError(f"Invalid package name in manifest: {package!r}")
            if package.startswith("illogical-impulse-"):
                raise VeloraError("Legacy metapackages are not supported by Velora.")
    return data["features"]


def preferences():
    """Read the choices recorded by the last installation for reuse during updates and relinking."""
    return read_json(state_dir() / "installation.json")


def package_metadata():
    """Read the source revision embedded in an Arch package. An empty mapping denotes a checkout."""
    return read_json(ROOT / ".velora-package.json")


def update_options():
    """Combine saved update settings with the legacy installation timer preference."""
    saved = read_json(state_dir() / "update-settings.json")
    return {"channel": saved.get("channel", "branch"),
            "automatic_checks": saved.get("automatic_checks", not preferences().get("no_updates", False))}


def update_units():
    """The user service and timer that check for updates. systemd calls the entry point directly,
    without relying on the login PATH."""
    service = ("[Unit]\nDescription=Check for Velora updates\n\n[Service]\nType=oneshot\n"
               f"ExecStart=/usr/bin/bash {systemd_quote(ROOT / 'velora')} update --check --notify\n"
               "Environment=GIT_TERMINAL_PROMPT=0\nTimeoutStartSec=90\n")
    timer = ("[Unit]\nDescription=Check for Velora updates every six hours\n\n[Timer]\n"
             "OnStartupSec=5min\nOnUnitActiveSec=6h\nRandomizedDelaySec=10min\n\n"
             "[Install]\nWantedBy=timers.target\n")
    return service, timer


def configure_updates(args):
    """Persist the selected channel and reconcile the user's timer when automatic checks change."""
    options = update_options()
    if args.channel is not None:
        options["channel"] = args.channel
    if args.automatic_checks is not None:
        enabled = args.automatic_checks == "on"
        units = xdg("XDG_CONFIG_HOME", ".config") / "systemd/user"
        service = units / "velora-update.service"
        timer = units / "velora-update.timer"
        service_text, timer_text = update_units()
        if enabled and (not service.exists() or service.read_text() != service_text
                        or not timer.exists() or timer.read_text() != timer_text):
            # A checkout used without 'velora install' gets its timer here instead; a moved one gets its new path
            units.mkdir(parents=True, exist_ok=True)
            service.write_text(service_text)
            timer.write_text(timer_text)
        if service.exists():
            run(["systemctl", "--user", "daemon-reload"])
            run(["systemctl", "--user", "enable" if enabled else "disable", "--now", "velora-update.timer"])
        options["automatic_checks"] = enabled
    write_json(state_dir() / "update-settings.json", options)
    print(json.dumps(options))


def latest_release(repository):
    """Resolve a GitHub remote to a published stable tag and validate it as a Git ref."""
    match = re.fullmatch(r"(?:https://github\.com/|git@github\.com:)([\w.-]+)/([\w.-]+?)(?:\.git)?/?", repository)
    if not match:
        raise VeloraError("The release channel requires a github.com repository remote.")
    owner, name = match.groups()
    request = Request(f"https://api.github.com/repos/{owner}/{name}/releases/latest",
                      headers={"Accept": "application/vnd.github+json", "User-Agent": "Velora-updater"})
    try:
        with urlopen(request, timeout=20) as response:
            release = json.load(response)
    except HTTPError as error:
        if error.code == 404:
            raise VeloraError("No published GitHub release is available. Choose branch updates to follow development changes.") from error
        raise VeloraError(f"GitHub release lookup failed (HTTP {error.code}). Try again later.") from error
    except (URLError, TimeoutError, OSError, ValueError) as error:
        raise VeloraError(f"Could not check GitHub releases: {error}") from error
    tag = release.get("tag_name")
    if not isinstance(tag, str) or not tag or release.get("draft") or release.get("prerelease"):
        raise VeloraError("GitHub did not return a published stable release.")
    run(["git", "check-ref-format", f"refs/tags/{tag}"], capture=True)
    return {"version": tag, "url": release.get("html_url", "")}


def compare_package_revision(repository, current, target):
    """Return the installed commit's ahead and behind counts relative to the update target."""
    if current == target:
        return 0, 0
    match = re.fullmatch(r"(?:https://github\.com/|git@github\.com:)([\w.-]+)/([\w.-]+?)(?:\.git)?/?", repository)
    if not match:
        raise VeloraError("Package updates require a GitHub repository URL.")
    owner, name = match.groups()
    request = Request(f"https://api.github.com/repos/{owner}/{name}/compare/{current}...{target}",
                      headers={"Accept": "application/vnd.github+json", "User-Agent": "Velora-updater"})
    try:
        with urlopen(request, timeout=20) as response:
            comparison = json.load(response)
        if comparison.get("status") not in ("ahead", "behind", "identical", "diverged"):
            raise ValueError("GitHub returned an unknown commit relationship")
        return int(comparison["behind_by"]), int(comparison["ahead_by"])
    except (URLError, TimeoutError, OSError, ValueError, KeyError) as error:
        raise VeloraError("Could not compare the installed package with GitHub. Ensure its source commit is published before updating: " + str(error)) from error


def build_metadata(root=None):
    """Preserve the packaged revision when repacking, or derive it from the source checkout."""
    root = ROOT if root is None else root
    existing = read_json(root / ".velora-package.json")
    if existing:
        return existing
    revision = run(["git", "rev-parse", "HEAD"], cwd=root, capture=True)
    branch = run(["git", "branch", "--show-current"], cwd=root, capture=True)
    return {"version": (root / "VERSION").read_text().strip(),
            "source_revision": revision,
            "source_repository": run(["git", "remote", "get-url", "origin"], cwd=root, capture=True),
            "source_branch": branch or "main",
            "commit_count": int(run(["git", "rev-list", "--count", "HEAD"], cwd=root, capture=True))}


def prepare_source_tree():
    """Initialize submodules and align them with the revisions recorded by the checkout."""
    status = run(["git", "submodule", "status", "--recursive"], cwd=ROOT, capture=True)
    if any(line and line[0] in "-+U" for line in status.splitlines()):
        run(["git", "submodule", "update", "--init", "--recursive"], cwd=ROOT)


def source_selection(args, features, *, wizard=False):
    """Resolve source-build requests against enabled components and persist them on the parsed arguments."""
    selection = args.build_from_source
    saved = preferences().get("build_from_source", [])
    allowed = {pkg for item in features.values() for pkg in item.get("repo", []) + item.get("aur", [])}
    if selection is None:
        selected = [pkg for pkg in saved if pkg in allowed]
    else:
        selected = sorted(set(filter(None, selection.split(","))))
    if wizard and selection is None and sys.stdin.isatty() and not args.yes and not args.dry_run:
        choice = input("Build dependencies from source [Enter to keep " + (", ".join(selected) or "none")
                       + "; 'core' for Hyprland/Quickshell, package names, or 'none']: ").strip()
        if choice:
            selected = [] if choice == "none" else ["hyprland", "quickshell"] if choice == "core" else sorted(set(choice.replace(" ", "").split(",")))
    invalid = set(selected) - allowed
    if invalid:
        raise VeloraError("Source builds must name dependencies in the selected components: " + ", ".join(sorted(invalid)))
    binary = [pkg for pkg in selected if pkg.endswith("-bin")]
    if binary:
        raise VeloraError("Binary-only recipes cannot be built from source: " + ", ".join(binary))
    aur = {pkg for item in features.values() for pkg in item.get("aur", [])}
    if args.skip_aur and aur.intersection(selected):
        raise VeloraError("--skip-aur conflicts with a selected AUR source build.")
    args.source_packages = sorted(selected)
    return args.source_packages


def selected_features(args, *, wizard=False):
    """Return the enabled component mapping and excluded names, respecting required components."""
    features = manifest()
    saved = preferences()
    excluded = set(saved.get("without", [])) if args.without is None else set(filter(None, args.without.split(",")))
    opt_ins = {name for name, item in features.items() if item.get("opt_in")}
    requested = set(filter(None, (getattr(args, "with_features", "") or "").split(",")))
    if requested - opt_ins or (args.without is not None and requested & excluded):
        raise VeloraError("Conflicting or unknown opt-in components: " + ", ".join(sorted(requested)))
    excluded -= requested
    excluded |= opt_ins - set(saved.get("opt_ins", [])) - requested
    unknown = excluded - features.keys()
    required = {name for name, item in features.items() if item.get("required")}
    if unknown or excluded & required:
        raise VeloraError("Unknown or required features cannot be excluded: "
                          + ", ".join(sorted(unknown | (excluded & required))))
    if wizard and sys.stdin.isatty() and not args.yes and not args.dry_run:
        optional = [name for name in features if name not in required]
        print("\nVelora installer — Arch Linux\n")
        print("Required: " + ", ".join(sorted(required)))
        for index, name in enumerate(optional, 1):
            marker = " " if name in excluded else "x"
            print(f"  {index}. [{marker}] {name}: {features[name]['description']}")
        choice = input("\nKeep selection [Enter], or enter optional component numbers (or 'none'): ").strip()
        if choice:
            try:
                numbers = [] if choice.lower() == "none" else [int(part) for part in choice.replace(",", " ").split()]
                if any(number < 1 or number > len(optional) for number in numbers):
                    raise ValueError
            except ValueError as error:
                raise VeloraError("Enter component numbers from the list, separated by spaces.") from error
            chosen = {optional[number - 1] for number in numbers}
            excluded = set(optional) - chosen
    if "windows-apps" in features and "windows-apps" not in excluded:
        features["windows-apps"] = dict(features["windows-apps"], repo=windows.runtime_packages(features["windows-apps"]["repo"]))
    args.opt_ins = sorted(opt_ins - excluded)
    return {name: item for name, item in features.items() if name not in excluded}, sorted(excluded)


def missing_packages(packages):
    """Ask the package backend which requested dependencies still need installation."""
    return builds.missing_packages(packages, run)


def matugen_can_select_source():
    """Check the installed executable for the color-selection option used by the desktop."""
    executable = system_tool("matugen")
    if not executable:
        return False
    try:
        return "--source-color-index" in run([executable, "--help"], capture=True, timeout=10)
    except VeloraError:
        return False


POLKIT_QML = Path("/usr/lib/qt6/qml/Quickshell/Services/Polkit/qmldir")


def package_plan(features, skip_aur=False, source_packages=()):
    """Return missing official and AUR packages after accounting for source builds and runtime capabilities."""
    repo = sorted({pkg for item in features.values() for pkg in item.get("repo", [])})
    aur = [] if skip_aur else sorted({pkg for item in features.values() for pkg in item.get("aur", [])})
    missing = set(missing_packages(repo + aur))
    # A package can still be registered after its font files were lost. Include it
    # in the repair transaction even when pacman -T accepts the installed version.
    package_fonts = {family: pkg for family, pkg in FONT_PACKAGES.items() if pkg in repo and pkg not in missing}
    if package_fonts and (tool := font_tool("fc-list")):
        installed = font_names(run([tool, "--format", "%{family}\\n"], capture=True))
        missing.update(pkg for family, pkg in package_fonts.items() if not font_names(family) & installed)
    # pacman -T accepts virtual providers, including builds missing a module or CLI we use.
    if "quickshell" in repo and not POLKIT_QML.is_file():
        missing.add("quickshell")
    if "matugen" in repo and "matugen" not in missing and not matugen_can_select_source():
        if "matugen" not in source_packages and not missing_packages(["matugen-bin"]):
            # Legacy desktop metapackages depend on this exact AUR name.
            if not skip_aur:
                aur = sorted(set(aur) | {"matugen-bin"})
                missing.add("matugen-bin")
        else:
            missing.add("matugen")
    return [pkg for pkg in repo if pkg in missing and pkg not in source_packages], [pkg for pkg in aur if pkg in missing and pkg not in source_packages]


FONT_PACKAGES = {
    "Google Sans Flex": None,
    "Material Symbols Rounded": "ttf-material-symbols-variable",
    "Space Grotesk": None,
    "Readex Pro": None,
    "JetBrains Mono NF": "ttf-jetbrains-mono-nerd",
    "Hack Nerd Font": "ttf-hack-nerd",
    "Noto Sans": "noto-fonts",
    "Noto Sans CJK JP": "noto-fonts-cjk",
    "Noto Sans CJK KR": "noto-fonts-cjk",
    "Noto Color Emoji": "noto-fonts-emoji",
}

UI_FONT_HASHES = {
    # SHA-256 of the unmodified typeface and its license (LF line endings).
    "Google Sans Flex": ("a9ac770798857d5e8ac593ced42b22e40a7c08cec98319f92b0eccc2783a77ba",
                         "157713e50cf5033c08b79959e2ece86b064daed73cfff8e4cadb8cbf4401414c"),
    "Space Grotesk": ("acad6de1fc93436f5c0f1f4137751ef04f1aea3063e7036535970ffcfbd79f72",
                      "c6dec685825f73b18c20926fddc65e8315642e12986f15db0699170940a09efc"),
    "Readex Pro": ("268bba7e1e8f3b14d798b3fb0e40ebaa3fc39308c9ac0020e2faf6df181cc30e",
                   "b41267a3903a45955f77b44596e080480c577fb7221df59672d0bc8cd8cd4b6f"),
    "Material Symbols Rounded": ("7e74e36533ccee12c2b81e75bfcf3ccf123d3bb7e7e46d65d94445f23db0c97c",
                                 "58d1e17ffe5109a7ae296caafcadfdbe6a7d176f0bc4ab01e12a689b0499d8bd"),
}


def font_names(text):
    """Normalize comma-separated fontconfig family aliases for case- and spacing-insensitive comparison."""
    # Fontconfig exposes aliases separated by commas; spacing differs between Qt and fontconfig.
    return {re.sub(r"[\s_-]", "", name).casefold() for line in text.splitlines()
            for name in line.split(",") if name.strip()}


def system_tool(name):
    """Prefer distribution binaries for desktop probes when another toolchain shadows them on PATH."""
    # Conda can shadow fontconfig (with a separate config/cache) and curl (with stale CA paths).
    # The desktop needs the system font database, even when installing from such a terminal.
    system = Path("/usr/bin") / name
    if name == "qsb" and Path("/usr/lib/qt6/bin/qsb").is_file():
        return "/usr/lib/qt6/bin/qsb"
    return str(system) if system.is_file() else shutil.which(name)


def font_tool(name):
    return system_tool(name)


def font_installed(family):
    """Check the font families visible to fontconfig in the current environment."""
    tool = font_tool("fc-list")
    if not tool:
        return False
    return bool(font_names(family) & font_names(run([tool, "--format", "%{family}\\n"], capture=True)))


def ui_font_directory(family):
    """Locate the private data directory where Velora repairs this font family."""
    return xdg("XDG_DATA_HOME", ".local/share") / ("fonts/velora-" + family.lower().replace(" ", "-"))


def verify_font_files(family, font, license_file):
    """Verify both the bundled font and its license against the recorded hashes."""
    actual = (hashlib.sha256(font.read_bytes()).hexdigest(),
              hashlib.sha256(license_file.read_bytes().replace(b"\r\n", b"\n")).hexdigest())
    for path, digest, expected in zip((font, license_file), actual, UI_FONT_HASHES[family]):
        if digest != expected:
            raise VeloraError(f"SHA-256 mismatch for {path.name}. The file is incomplete or damaged.")


def ui_font_needs_install(family):
    """Detect a missing family or damage to the bundled copy managed in the user's data directory."""
    if not font_installed(family):
        return True
    target = ui_font_directory(family)
    if FONT_PACKAGES[family] is None and target.is_dir():
        try:
            verify_font_files(family, target / (family.lower().replace(" ", "-") + ".ttf"), target / "LICENSE.txt")
        except (OSError, VeloraError):
            return True
    return False


def install_ui_font(family):
    """Repair a UI font in the user's font directory and verify its reported family."""
    # The icon font normally comes from pacman. Keep the fallback for --skip-packages
    # installations which have the other official fonts but lack this one.
    slug = family.lower().replace(" ", "-")
    target = ui_font_directory(family)
    target.mkdir(parents=True, exist_ok=True)
    print(f"Installing the {family} font...", flush=True)
    with tempfile.TemporaryDirectory(prefix=".install-", dir=target) as temporary:
        staging = Path(temporary)
        font = staging / f"{slug}.ttf"
        license_file = staging / "LICENSE.txt"
        if FONT_PACKAGES[family] is None:
            source = ROOT / "resources/fonts" / slug
            shutil.copyfile(source / "OFL.txt", license_file)
            shutil.copyfile(source / font.name, font)
        else:
            base = "https://raw.githubusercontent.com/google/material-design-icons/10ecc14790612ca8fd164e3f4ffe9c16fc50d5b7"
            for path, url in ((license_file, f"{base}/LICENSE"),
                              (font, f"{base}/variablefont/MaterialSymbolsRounded%5BFILL%2CGRAD%2Copsz%2Cwght%5D.ttf")):
                run([font_tool("curl") or "curl", "--fail", "--location", "--silent", "--show-error", "--retry", "2",
                     "--connect-timeout", "15", "--max-time", "180", "--output", path, "--url", url], timeout=600)
        verify_font_files(family, font, license_file)
        actual = run([font_tool("fc-scan"), "--format", "%{family}\\n", font], capture=True)
        if not font_names(family) & font_names(actual):
            raise VeloraError(f"The font file does not provide {family} (found: {actual or 'no font family'}).")
        license_file.replace(target / license_file.name)
        font.replace(target / font.name)


def install_fonts(dry=False):
    """Do not apply desktop configuration until every default font is actually available."""
    if dry:
        print("  Would refresh the font cache and verify: " + ", ".join(FONT_PACKAGES))
        for family in UI_FONT_HASHES:
            if ui_font_needs_install(family):
                source = FONT_PACKAGES[family] or "the bundled font files"
                print(f"  Would install or repair {family} from {source}.")
        return
    for tool in ("fc-list", "fc-cache", "fc-scan"):
        if not font_tool(tool):
            raise VeloraError(f"Missing command: {tool}. Install fontconfig, then run 'velora deps'.")
    run([font_tool("fc-cache"), "-f"], timeout=180)
    failures = []
    installed = False
    for family in UI_FONT_HASHES:
        if not ui_font_needs_install(family):
            continue
        try:
            install_ui_font(family)
            installed = True
        except (VeloraError, OSError) as error:
            failures.append(f"{family}: {error}")
    if installed:
        run([font_tool("fc-cache"), "-f"], timeout=180)
    missing = [family for family in FONT_PACKAGES if not font_installed(family)]
    if missing or failures:
        details = [f"{family}" + (f" ({FONT_PACKAGES[family]})" if FONT_PACKAGES[family] else "") for family in missing]
        message = "Required fonts are missing: " + ", ".join(details) if missing else "Required font repair failed"
        raise VeloraError(message + ".\n"
                          + ("\n".join(failures) + "\n" if failures else "")
                          + "Run 'velora deps' to repair fonts before applying the desktop configuration.")
    print("Required fonts: all installed.")


def preflight(args, features):
    """Check tools, source paths and package-manager readiness before installation changes begin."""
    errors = []
    if "windows-apps" in features and not args.skip_packages:
        missing = missing_packages(features["windows-apps"]["repo"])
        setup = windows.repository_setup(packages_missing=bool(missing))
        if setup.problem:
            errors.append(setup.problem)
    for tool in ("bash", "git", "python3"):
        if not shutil.which(tool):
            errors.append(f"Missing command: {tool}")
    if not args.skip_packages:
        for tool in ("pacman", "sudo"):
            if not shutil.which(tool):
                errors.append(f"Missing command: {tool}. Package installation supports Arch Linux only.")
    for source in ("dots/.config/hypr/hyprland.lua", "dots/.config/quickshell/ii/shell.qml", "home/.zshrc", "home/.tmux.conf",
                   "dots/.config/velora/config.example.json", "tools/velora-helper/Cargo.toml",
                   "dependencies/system/70-velora-uinput.rules", "dependencies/system/velora-uinput.conf",
                   "dependencies/system/ydotool-user.conf"):
        if not (ROOT / source).exists():
            errors.append(f"Repository file is missing: {source}. Use a complete clone of Velora.")
    if errors:
        raise VeloraError("Preflight failed:\n  - " + "\n  - ".join(errors))
    if not args.skip_packages and not args.dry_run:
        login_manager.verify_system_bus_policies()
        builds.verify_pacman_idle(run)


def bluetooth_adapters_present(sysfs=Path("/sys/class/bluetooth")):
    """A controller is visible even when bluetooth.service is not running."""
    return any(adapter.is_dir() for adapter in sysfs.glob("hci[0-9]*"))


def service_active(unit, *, user=False):
    """Return whether systemd reports a unit active in the requested manager."""
    try:
        return run(["systemctl", *(["--user"] if user else []), "is-active", unit], capture=True, timeout=10) == "active"
    except VeloraError:
        return False


def ensure_system_service(unit, *, dry=False):
    """Enable and start a system unit when its current state needs repair."""
    if service_active(unit):
        try:
            enabled = run(["systemctl", "is-enabled", unit], capture=True, timeout=10)
            if enabled in ("enabled", "static", "alias"):
                return
        except VeloraError:
            pass
    run(["sudo", "systemctl", "enable", "--now", unit], dry=dry)


NETWORK_COMPETITORS = ("systemd-networkd.service", "systemd-networkd.socket", "iwd.service", "connman.service",
                       "dhcpcd.service", "dhcpcd@*.service", "wpa_supplicant@*.service",
                       "wpa_supplicant-nl80211@*.service", "wpa_supplicant-wired@*.service")


def competing_network_units(*, dry=False):
    """Return active and boot-enabled competitors, accounting for iwd used by NetworkManager."""
    def listed(command, states):
        # systemctl returns status 1 for an unmatched unit argument, including on a healthy NM-only boot.
        output = run(["systemctl", command, "--plain", "--no-legend", "--no-pager", f"--state={states}"],
                     capture=True, timeout=10)
        units = {line.split()[0] for line in output.splitlines() if line.strip()}
        return {unit for unit in units if any(fnmatchcase(unit, pattern) for pattern in NETWORK_COMPETITORS)}

    try:
        active = listed("list-units", "active,activating,reloading")
        enabled = listed("list-unit-files", "enabled")
    except VeloraError:
        if not dry:
            raise
        print("  Could not inspect systemd here. The installer will check network services on the running system.")
        return set(), set()
    if "iwd.service" in active | enabled and (nm := system_tool("NetworkManager")):
        config = run([nm, "--print-config"], capture=True, timeout=10)
        # An iwd backend named in NM's merged device configuration is part of its Wi-Fi stack.
        if re.search(r"^wifi\.backend\s*=\s*iwd\s*$", config, re.MULTILINE):
            active.discard("iwd.service")
            enabled.discard("iwd.service")
    return active, enabled


def plan_network(args):
    """Resolve whether to keep the current network stack or migrate it on the next boot."""
    if args.skip_packages:
        return
    saved = preferences()
    if args.network_manager is None and saved.get("network_manager") == "keep":
        args.network_manager = "keep"
    if args.network_manager == "keep":
        print("  Network: keep the existing network service configuration.")
        return
    active, enabled = competing_network_units(dry=args.dry_run)
    if not active and not enabled:
        print("  Network: enable and start NetworkManager.")
        return
    print("  Network services detected: " + ", ".join(sorted(active | enabled)))
    print("  Switching to NetworkManager takes effect at the next boot. Connections configured only in the"
          " previous manager may need their password or IP settings entered once.")
    if args.network_manager is None:
        if sys.stdin.isatty() and not args.yes and not args.dry_run:
            answer = input("Use NetworkManager for Velora Wi-Fi at next boot? [Y/n] ").strip().lower()
            args.network_manager = "migrate" if answer in ("", "y", "yes") else "keep"
        elif not saved:
            args.network_manager = "migrate"
    if args.network_manager == "migrate":
        print("  Network: schedule NetworkManager for next boot (choose --network-manager keep to opt out).")
    else:
        print("  Network: keep existing services (use --network-manager migrate to switch).")


def restore_network_boot(plan):
    """Replay the saved unit enablement choices after an interrupted network migration."""
    units = plan["previous"]
    if not all(isinstance(unit, str) and not unit.startswith("-") and "/" not in unit
               and any(fnmatchcase(unit, pattern) for pattern in NETWORK_COMPETITORS) for unit in units):
        raise VeloraError("Invalid network unit in the configuration backup.")
    if units:
        run(["sudo", "systemctl", "enable", "--", *units])
    if plan["enable_nm"]:
        run(["sudo", "systemctl", "disable", "--", "NetworkManager.service"])
    print("Previous network services restored for the next boot.")


def configure_network(args, backup=None):
    """Apply the selected boot configuration and record recovery information before switching units."""
    if args.skip_packages or args.network_manager == "keep":
        return
    active, enabled = competing_network_units(dry=args.dry_run)
    if not active and not enabled:
        ensure_system_service("NetworkManager.service", dry=args.dry_run)
        return
    units = ", ".join(sorted(active | enabled))
    if args.network_manager != "migrate":
        print(f"Existing network services: {units}. To use Velora Wi-Fi, run 'velora deps --network-manager migrate' and reboot.")
        return
    # Keep the live installer connection, even if a retry finds both managers already running.
    # Enable the replacement first so a failed enable cannot leave the next boot without networking.
    previous = sorted(enabled)
    if not args.dry_run:
        status = run(["systemctl", "list-unit-files", "NetworkManager.service", "--no-legend", "--no-pager"], capture=True)
        plan = {"previous": previous, "enable_nm": "enabled" not in status.split()[:2]}
        if backup:
            write_json(backup / "network-boot.json", plan)
    try:
        run(["sudo", "systemctl", "enable", "NetworkManager.service"], dry=args.dry_run)
        if previous:
            run(["sudo", "systemctl", "disable", *previous], dry=args.dry_run)
    except (VeloraError, KeyboardInterrupt):
        if not backup and not args.dry_run:
            restore_network_boot(plan)
        raise
    print("Reboot after installation for NetworkManager to take over from " + units + ".")


def files_equal(source, target):
    """Compare file contents for idempotent installation. A missing file requires installation."""
    try:
        return Path(source).read_bytes() == Path(target).read_bytes()
    except OSError:
        return False


def input_ready():
    """Check whether the desktop's virtual input device exists."""
    # uaccess grants access when the user becomes active on a seat. An SSH update
    # must not request root just because its caller is not the graphical user yet.
    return Path('/dev/uinput').exists()


UINPUT_RULES = {
    "velora-uinput.conf": Path("/etc/modules-load.d/velora-uinput.conf"),
    "70-velora-uinput.rules": Path("/etc/udev/rules.d/70-velora-uinput.rules"),
}


def remember_system_change(backup, filename, **changes):
    """Merge recovery details into the system integration record for this backup."""
    path = backup / filename
    write_json(path, dict(read_json(path), **changes))


def configure_desktop_services(args, backup=None):
    """Set up audio and virtual input for the selected installation and record reversible system changes."""
    # uaccess grants only the active local session access to uinput. Do not add the user to the
    # input group, which would also grant access to physical keyboard event devices.
    input_changed = False
    for name, target in UINPUT_RULES.items():
        source = ROOT / "dependencies/system" / name
        if not files_equal(source, target):
            options = []
            if os.path.lexists(target):
                if backup:
                    old = target.lstat()
                    remember_system_change(backup, "uinput-files.json", **{name: [old.st_dev, old.st_ino]})
                    options = ["--backup=simple", "--suffix=.velora-" + backup.name]
                else:
                    options = ["--backup=numbered"]
                print(f"Backing up the existing system configuration at {target} before replacement.")
            run(["sudo", "install", "-DTm644", *options, source, target], dry=args.dry_run)
            input_changed = True
    needs_input_module = not input_ready()
    if needs_input_module:
        run(["sudo", "modprobe", "uinput"], dry=args.dry_run)
    if input_changed or needs_input_module:
        run(["sudo", "udevadm", "control", "--reload-rules"], dry=args.dry_run)
        run(["sudo", "udevadm", "trigger", "--subsystem-match=misc", "--sysname-match=uinput"], dry=args.dry_run)
        run(["sudo", "udevadm", "settle"], dry=args.dry_run)

    dropin = xdg("XDG_CONFIG_HOME", ".config") / "systemd/user/ydotool.service.d/velora.conf"
    override = ROOT / "dependencies/system/ydotool-user.conf"
    if not files_equal(override, dropin):
        if backup:
            journal_file(backup / "journal.jsonl", dropin, content=override.read_text())
        else:
            options = ["--backup=numbered"] if os.path.lexists(dropin) else []
            run(["install", "-DTm644", *options, override, dropin], dry=args.dry_run)
    units = ["pipewire.socket", "pipewire-pulse.socket", "wireplumber.service", "ydotool.service"]
    # Write unit links for this user even when their service manager is offline.
    run(["systemctl", "--user", "--root=/", "enable", *units], dry=args.dry_run)
    try:
        run(["systemctl", "--user", "daemon-reload"], dry=args.dry_run)
        # start is a no-op for a daemon still listening on the pre-install socket.
        # Check on retries too, in case installation stopped after writing the override.
        runtime = os.environ.get("XDG_RUNTIME_DIR")
        if runtime and service_active("ydotool.service", user=True) and not (Path(runtime) / "ydotool.sock").is_socket():
            run(["systemctl", "--user", "restart", "ydotool.service"], dry=args.dry_run)
        run(["systemctl", "--user", "start", *units], dry=args.dry_run)
    except VeloraError as error:
        print(f"User services are enabled for the next login, but could not start here: {error}")


RUNTIME_COMMANDS = {
    "desktop": ("Hyprland", "hyprctl", "qs", "hypridle", "hyprlock", "hyprsunset", "kitty"),
    "shell": ("python3", "nmcli", "wpctl", "pw-record", "pw-play", "pactl", "wl-copy", "wl-paste",
              "cliphist", "ydotool", "ydotoold", "brightnessctl", "ddcutil", "curl", "jq", "magick", "file",
              "notify-send", "kdialog", "gsettings", "secret-tool", "qalc", "fish", "qsb"),
    "applications": ("dolphin", "systemsettings", "plasma-systemmonitor", "foot", "fuzzel", "tmux", "zsh",
                     "starship", "fzf", "eza", "bat", "rg", "zoxide"),
    "toolbox": ("yt-dlp", "qrencode", "zbarimg", "pdfinfo", "pdftoppm", "qpdf", "7z", "pandoc", "gs"),
    "live-wallpapers": ("mpvpaper",),
    "windows-apps": ("umu-run", "wrestool"),
}
QML_RUNTIME_MODULES = ("QtQuick", "QtQuick/Controls", "QtQuick/Layouts", "QtQuick/Effects", "QtMultimedia",
                       "QtPositioning", "Qt5Compat/GraphicalEffects", "QtQuick/Controls/FluentWinUI3",
                       "QtCore", "QtQml", "QtQml/Models", "QtQuick/Dialogs", "QtQuick/Shapes", "QtQuick/Window",
                       "QtQuick/Controls/Material", "Qt/labs/folderlistmodel", "Qt/labs/qmlmodels", "Qt/labs/synchronizer",
                       "org/kde/kirigami", "org/kde/syntaxhighlighting", "Quickshell", "Quickshell/Hyprland",
                       "Quickshell/Wayland", "Quickshell/Io", "Quickshell/Bluetooth", "Quickshell/Services/Pam",
                       "Quickshell/Services/Pipewire", "Quickshell/Services/Polkit", "Quickshell/Widgets",
                       "Quickshell/Services/Mpris", "Quickshell/Services/Notifications", "Quickshell/Services/SystemTray",
                       "Quickshell/Services/UPower")


def runtime_problems(features, *, skip_aur=False, qml_root=Path("/usr/lib/qt6/qml")):
    """Collect missing executables, QML modules and other runtime requirements for the selected features."""
    problems = []
    for feature, commands in RUNTIME_COMMANDS.items():
        if feature not in features or (skip_aur and feature == "live-wallpapers"):
            continue
        for command in commands:
            if not system_tool(command):
                problems.append(f"Missing command: {command} ({feature})")
    if "desktop" in features:
        for module in QML_RUNTIME_MODULES:
            if not (qml_root / module / "qmldir").is_file():
                problems.append(f"Missing QML module: {module}")
    if "shell" in features:
        if not matugen_can_select_source():
            problems.append("Incompatible matugen: Velora palettes require --source-color-index. "
                            "Enable AUR updates for an installed matugen-bin or install the repository matugen.")
        if not connection_service():
            problems.append("Missing connection service: velora-connectivityd (shell)")
        helper = native_helper_path()
        executable = str(helper) if helper.is_file() else system_tool("velora-helper")
        if not executable:
            problems.append("Missing native helper: velora-helper (shell)")
        else:
            try:
                run([executable, "--version"], capture=True, timeout=5)
            except VeloraError as error:
                problems.append(f"Could not start the native shell helper: {error}")
    return problems


def verify_runtime(features, args):
    """Stop installation with the collected diagnostics if the desktop cannot load its dependencies."""
    if args.dry_run:
        print("  Would verify runtime commands, QML modules and the native shell helper.")
        return
    problems = runtime_problems(features, skip_aur=args.skip_aur)
    if problems:
        raise VeloraError("Desktop runtime checks failed:\n  - " + "\n  - ".join(problems)
                          + "\nRun 'velora deps' to repair dependencies before applying configuration.")
    print("Desktop runtime: all required commands and libraries are available.")


def install_dependencies(args, features):
    """Reconcile official packages, AUR packages and requested source builds for the selected components."""
    if args.skip_packages:
        print("Skipping packages and system services (--skip-packages).")
        return
    update_gui.report_phase("dependencies")
    sources = getattr(args, "source_packages", [])
    repo, aur = package_plan(features, args.skip_aur, sources)
    print(f"Dependencies to install or repair: {len(repo)} Arch packages, {len(aur)} AUR packages.", flush=True)
    if repo:
        # The plan already skips healthy packages. --needed would skip a same-version
        # Quickshell reinstall even when its Polkit module is absent from disk.
        run(["sudo", "pacman", "-Syu", "--", *repo], dry=args.dry_run)
    if sources:
        prerequisites = ["base-devel", "git"]
        if any(pkg in item.get("repo", []) for pkg in sources for item in features.values()):
            prerequisites.append("devtools")
        run(["sudo", "pacman", "-Syu", "--needed", "--", *prerequisites], dry=args.dry_run)
        official = {pkg for item in features.values() for pkg in item.get("repo", [])}
        for name in sources:
            update_gui.report_phase("building")
            builds.build_dependency(name, official=name in official, run=run,
                                   state=state_dir() / "source-builds",
                                   cache=xdg("XDG_CACHE_HOME", ".cache") / "velora/packages",
                                   dry=args.dry_run, force=args.rebuild)
    if aur:
        if not (repo or sources):
            # AUR helpers may ask pacman for official dependencies using the sync database.
            run(["sudo", "pacman", "-Syu"], dry=args.dry_run)
        update_gui.report_phase("packages")
        helper = shutil.which("yay") or shutil.which("paru")
        if not helper:
            if args.dry_run:
                print("  Would build yay from https://aur.archlinux.org/yay.git using makepkg.")
            else:
                print("No AUR helper found. Building yay from its AUR recipe.", flush=True)
                with builds.build_workspace("velora-yay-") as temporary:
                    checkout = Path(temporary) / "yay"
                    run(["git", "clone", "--depth=1", "https://aur.archlinux.org/yay.git", checkout])
                    run(["makepkg", "-si", "--needed"], cwd=checkout)
            helper = shutil.which("yay") or "yay"
        run([helper, "-S", "--needed", "--", *aur], dry=args.dry_run)
    if not args.dry_run and (repo or aur or sources):
        expected = set(repo + aur + list(sources))
        for item in features.values():
            expected.update(item.get("repo", ()))
            if not args.skip_aur:
                expected.update(item.get("aur", ()))
        missing = missing_packages(sorted(expected))
        if missing:
            raise VeloraError("Package installation is incomplete. Still missing: " + ", ".join(missing)
                              + ". Check the package manager output, then rerun 'velora deps'.")
    if not args.dry_run:
        login_manager.verify_system_bus_policies()
    update_gui.report_phase("services")
    ensure_system_service("power-profiles-daemon", dry=args.dry_run)
    if "shell" in features and args.command != "install":
        configure_desktop_services(args)
    if "shell" in features and bluetooth_adapters_present():
        ensure_system_service("bluetooth.service", dry=args.dry_run)
    elif "shell" in features:
        print("No Bluetooth adapter detected; leaving bluetooth.service unchanged. "
              "After connecting one, run 'velora deps'.")


def move_journal_entry(source, destination):
    """Restore a backed-up path across filesystems while retaining directory permissions and symlinks."""
    source = Path(source)
    if source.is_symlink() or not source.is_dir():
        shutil.move(str(source), destination)
        return
    info = source.stat()
    mode = stat.S_IMODE(info.st_mode)
    # On Linux, moving a directory to another parent requires updating its "..".
    grant_write = info.st_uid == os.getuid() and not mode & stat.S_IWUSR
    if grant_write:
        source.chmod(mode | stat.S_IWUSR)
    try:
        try:
            source.rename(destination)
        except OSError as error:
            if error.errno != errno.EXDEV:
                raise
            shutil.copytree(source, destination, symlinks=True)
            if grant_write:
                destination.chmod(mode)
            # The intact backup now has its own copies, with the original modes.
            for folder, _, _ in os.walk(source):
                if not os.access(folder, os.W_OK | os.X_OK):
                    os.chmod(folder, os.stat(folder).st_mode | stat.S_IRWXU)
            shutil.rmtree(source)
    finally:
        if grant_write:
            (source if source.exists() else destination).chmod(mode)


def restore_journal(journal):
    """Validate backups first, then replay entries in reverse order using a persistent progress cursor."""
    if not journal.exists():
        if journal.with_suffix(".restored").exists() and pending_system_restore(journal.parent):
            restore_backup_system(journal.parent)
            (journal.parent / "in-progress").unlink(missing_ok=True)
            return
        raise VeloraError(f"Installation journal does not exist: {journal}")
    entries = read_changes(journal)
    journal.with_name("rollback-space").unlink(missing_ok=True)
    progress = journal.with_suffix(".restore-progress")
    completed = int(progress.read_bytes() or b"0") if progress.exists() else 0
    if not 0 <= completed <= len(entries):
        raise VeloraError(f"Invalid restore progress in {progress}.")
    pending = []
    # Validate every remaining backup before changing any target.
    for entry in list(reversed(entries))[completed:]:
        target, backup = Path(entry["target"]), entry["backup"]
        if not target.is_absolute() or (backup and not Path(os.path.abspath(backup)).is_relative_to(journal.parent.absolute())):
            raise VeloraError("Invalid path in the installation journal.")
        if backup and not os.path.lexists(backup):
            if entry.get("original") and os.path.lexists(target):
                current = target.lstat()
                if entry["original"] == [current.st_dev, current.st_ino, stat.S_IFMT(current.st_mode)]:
                    # A failed move left the original at its target.
                    temporary = Path(backup + ".partial")
                    if os.path.lexists(temporary):
                        if temporary.is_symlink() or not temporary.is_dir():
                            temporary.unlink()
                        else:
                            shutil.rmtree(temporary)
                    pending.append(None)
                    continue
            temporary = backup + ".partial"
            if entry.get("original") and not os.path.lexists(target) and os.path.lexists(temporary):
                os.rename(temporary, backup)
            else:
                raise VeloraError(f"Backup is missing: {backup}. No files have been restored.")
        pending.append(entry)
    stamp = datetime.now().strftime("%Y%m%d-%H%M%S-%f")
    if pending:
        with progress.open("r+b" if progress.exists() else "w+b", buffering=0) as cursor:
            def advance(count):
                value = f"{count:020d}".encode()
                cursor.seek(0)
                if cursor.write(value) != len(value):
                    raise OSError(errno.ENOSPC, "Could not save restore progress", str(progress))
                os.fsync(cursor.fileno())
            # Allocate the progress record while the rollback reserve is available.
            advance(completed)
            for index, entry in enumerate(pending, completed):
                if entry:
                    target = Path(entry["target"])
                    if os.path.lexists(target):
                        # Keep later edits as well, including user-created directories.
                        recovery = journal.parent / f"before-restore-{stamp}" / str(index)
                        recovery.parent.mkdir(parents=True, exist_ok=True)
                        move_journal_entry(target, recovery)
                    if entry["backup"]:
                        saved = Path(entry["backup"])
                        target.parent.mkdir(parents=True, exist_ok=True)
                        if saved.parent.stat().st_dev == target.parent.stat().st_dev:
                            move_journal_entry(saved, target)
                        elif saved.is_symlink() or not saved.is_dir():
                            shutil.copy2(saved, target, follow_symlinks=False)
                        else:
                            # Keep the backup intact if copying to a different filesystem fills it.
                            shutil.copytree(saved, target, symlinks=True)
                advance(index + 1)
    journal.rename(journal.with_suffix(".restored"))
    progress.unlink(missing_ok=True)
    print(f"Configuration restored. Later files were kept in {journal.parent}.")
    restore_backup_system(journal.parent)
    (journal.parent / "in-progress").unlink(missing_ok=True)


def pending_system_restore(backup):
    """Check whether this backup still has system-level integration state to replay."""
    return any((backup / name).is_file() for name in ("network-boot.json", "login-boot.json", "uinput-files.json"))


def restore_backup_system(backup):
    """Restore the boot and desktop integration settings recorded alongside a file journal."""
    path = backup / "network-boot.json"
    if path.is_file():
        restore_network_boot(read_json(path))
        path.rename(path.with_suffix(".restored"))
    path = backup / "login-boot.json"
    if path.is_file():
        changes = read_json(path)
        login_manager.restore_boot(changes, run)
        if changes.get("new_theme") and (greeter.STATE / "manifest.json").is_file():
            run(["sudo", "python3", "-I", ROOT / "scripts/desktop/greeter.py", "restore"])
        path.rename(path.with_suffix(".restored"))
        print("Previous graphical login settings restored for the next boot.")
    path = backup / "uinput-files.json"
    if path.is_file():
        for name, original in read_json(path).items():
            target = UINPUT_RULES[name]
            saved = target.with_name(target.name + ".velora-" + backup.name)
            if os.path.lexists(saved):
                run(["sudo", "mv", "-T", "--backup=numbered", "--", saved, target])
            elif not os.path.lexists(target) or [target.lstat().st_dev, target.lstat().st_ino] != original:
                raise VeloraError(f"Original system configuration is missing: {saved}")
        run(["sudo", "udevadm", "control", "--reload-rules"])
        path.rename(path.with_suffix(".restored"))


def recover_interrupted_install():
    """Find unfinished install journals and replay them before starting another installation."""
    for marker in sorted((state_dir() / "backups").glob("*/in-progress"), reverse=True):
        backup = marker.parent
        print(f"Recovering the interrupted installation from {backup}.")
        if (backup / "journal.jsonl").exists():
            restore_journal(backup / "journal.jsonl")
        else:
            restore_backup_system(backup)
            marker.unlink(missing_ok=True)


def journal_target_matches(target, content=None, link=None, remove=False):
    """Check whether a registration target already has the requested link or exact file contents."""
    if link and target.is_symlink():
        try:
            return target.readlink() == link or target.samefile(link)
        except OSError:
            return False
    return content is not None and not target.is_symlink() and target.is_file() and target.read_bytes() == content.encode()


def journal_file(journal, target, content=None, link=None, remove=False):
    """Record the original target before replacing or removing a managed integration file."""
    if journal_target_matches(target, content, link, remove):
        return
    target.parent.mkdir(parents=True, exist_ok=True)
    backup = ""
    if os.path.lexists(target):
        backup = str(journal.parent / "integration" / str(len(journal.read_text().splitlines())))
        Path(backup).parent.mkdir(parents=True, exist_ok=True)
    record_change(journal, target, backup)
    if backup:
        move_to_backup(target, backup)
    if remove:
        return
    if link:
        target.symlink_to(link)
    else:
        target.write_text(content)


def systemd_quote(value):
    """Quote a single argument for a generated systemd unit, including literal percent and dollar signs."""
    # systemd expands percent specifiers and dollar variables inside ExecStart.
    return '"' + str(value).replace("\\", "\\\\").replace('"', '\\"').replace("%", "%%").replace("$", "$$") + '"'


def lens_service_unit(binary):
    """Build the per-user Lens service definition for the chosen daemon executable."""
    return (
        "[Unit]\nDescription=Velora Lens private search\nPartOf=graphical-session.target\n\n"
        "[Service]\nType=simple\n"
        f"ExecStart={systemd_quote(binary)} serve\n"
        "Restart=on-failure\nRestartSec=5\nUMask=0077\nNice=10\nIOSchedulingClass=idle\n"
        "LimitCORE=0\nMemoryHigh=2G\nMemoryMax=3G\nRestrictAddressFamilies=AF_UNIX AF_NETLINK\n"
    )


def install_qt_library(tool, build_dir, relative, *, dry):
    """Prefer the packaged library and rebuild from the current source path for checkout installs."""
    relative = Path(relative)
    destination = xdg("XDG_DATA_HOME", ".local/share") / "velora/qt6" / relative
    source = ROOT / "lib/qt6" / relative
    if not source.is_file():
        build = xdg("XDG_CACHE_HOME", ".cache") / "velora" / build_dir
        run(["cmake", "--fresh", "-S", ROOT / "tools" / tool, "-B", build,
             "-DBUILD_TESTING=OFF", "-DCMAKE_BUILD_TYPE=Release"], dry=dry)
        run(["cmake", "--build", build, "--parallel", "2"], dry=dry)
        source = build / relative.name
    if dry:
        print(f"  Would install {tool} at {destination}")
    else:
        install_shared_library(source, destination)
    return destination.parent


def build_file_dialog(*, dry=False):
    install_qt_library("velora-file-dialog", "file-dialog-build", "plugins/generic/libvelora-file-dialog.so", dry=dry)


def build_widget_cursor(*, dry=False):
    tool = "velora-widget-cursor"
    module = install_qt_library(tool, "widget-cursor-build", "qml/Velora/WidgetCursor/libvelorawidgetcursor.so", dry=dry)
    if not dry:
        for name in ("qmldir", "Instance.qml"):
            publish_template(ROOT / "tools" / tool / name, module / name)


def install_shared_library(source, destination):
    """Publish a library by rename so processes using its previous inode can finish."""
    destination.parent.mkdir(parents=True, exist_ok=True)
    # Running Qt applications keep the old inode until they exit.
    with tempfile.NamedTemporaryFile(dir=destination.parent, delete=False) as output:
        temporary = Path(output.name)
        try:
            with source.open("rb") as binary:
                shutil.copyfileobj(binary, output)
            output.flush()
            os.fchmod(output.fileno(), 0o755)
            os.replace(temporary, destination)
        finally:
            temporary.unlink(missing_ok=True)



def install_hypr_plugin(name, directory, bundled, target, requirement, missing, *, dry):
    """Prefer a bundled compositor plugin, building locally when compatible headers are present."""
    library = f"lib{name}.so"
    source = bundled / library
    if not source.is_file():
        if not dry and (not shutil.which("pkg-config") or
                        subprocess.run(["pkg-config", "--exists", requirement]).returncode):
            print(missing)
            return
        build = xdg("XDG_CACHE_HOME", ".cache") / "velora" / directory
        run(["cmake", "--fresh", "-S", ROOT / "tools" / name, "-B", build, "-DCMAKE_BUILD_TYPE=Release"], dry=dry)
        run(["cmake", "--build", build, "--parallel", "2"], dry=dry)
        source = build / library
    if dry:
        print(f"  Would install {name}: {target / library}")
    else:
        install_shared_library(source, target / library)


def build_window_plugin(*, dry=False):
    """Select compositor plugins for the installed Hyprland version and ABI."""
    bundled = ROOT / "lib/hypr"
    target = xdg("XDG_DATA_HOME", ".local/share") / "velora/hypr"
    missing = "Free windows can use compositor shortcuts. Canvas needs a matching Hyprland 0.57.x plugin."
    try:
        compositor = json.loads(run(["Hyprland", "--version-json"], capture=True))
    except (VeloraError, ValueError):
        compositor = {}
    version = compositor.get("version", "")
    abi = compositor.get("abiHash", "")
    if re.fullmatch(r"0\.57\.\d+", version) and abi:
        install_hypr_plugin("velora-windows", "windows-build", bundled / abi, target / version,
                            f"hyprland = {version}", missing, dry=dry)
    elif dry:
        print("  Would install the window plugin for a compatible Hyprland compositor.")
    else:
        print(missing)
    install_hypr_plugin("velora-debug-hud", "debug-hud-build", bundled, target, "hyprland >= 0.57.0",
                        "The performance panel needs Hyprland 0.57 development headers for frame timing and pressed keys.",
                        dry=dry)


def preview(paths):
    """Keep decoded files in a private runtime directory for the lifetime of the File Preview process."""
    paths = [str(Path(path).expanduser().absolute()) for path in paths]
    shell = xdg("XDG_CONFIG_HOME", ".config") / "quickshell/ii/quicklook.qml"
    if not shell.exists():
        shell = ROOT / "dots/.config/quickshell/ii/quicklook.qml"
    runtime = os.environ.get("XDG_RUNTIME_DIR")
    if not runtime or Path(runtime).stat().st_uid != os.getuid():
        raise VeloraError("File Preview requires an active desktop session")
    with tempfile.TemporaryDirectory(prefix="velora-quicklook-", dir=runtime) as directory:
        environment = dict(os.environ, VELORA_PREVIEW_PATHS=json.dumps(paths), VELORA_PREVIEW_DIR=directory)
        # Keep the temporary images alive exactly as long as the separate viewer.
        process = subprocess.Popen(["qs", "-p", str(shell)], env=environment)
        try:
            process.wait()
        finally:
            if process.poll() is None:
                process.terminate()
                process.wait(timeout=5)


def registration_targets(args, without, write):
    """Describe managed files through a callback shared by the install preview and journaled writer."""
    config = xdg("XDG_CONFIG_HOME", ".config")
    data = xdg("XDG_DATA_HOME", ".local/share")
    binary = Path.home() / ".local/bin/velora"
    write(binary, link=ROOT / "velora")
    write(data / "applications/velora-update.desktop", content=(
        "[Desktop Entry]\nType=Application\nName=Update Velora\n"
        "Comment=Review and install Velora updates\nIcon=system-software-update\n"
        f"Exec={desktop_quote(ROOT / 'velora')} update --gui --show-progress\nTerminal=false\nCategories=Settings;DesktopSettings;\n"))
    toolbar = data / "kxmlgui5/dolphin/dolphinui.rc"
    template = ROOT / "dots/.local/share/kxmlgui5/dolphin/dolphinui.rc"
    try:
        toolbar_xml = kde.dolphin_toolbar((toolbar if toolbar.is_file() else template).read_text())
    except (ParseError, UnicodeDecodeError):
        print(f"  Could not read the custom Dolphin toolbar at {toolbar}. Velora will use its default toolbar.")
        toolbar_xml = kde.dolphin_toolbar(template.read_text())
    write(toolbar, content=toolbar_xml)
    plugin_path = data / "velora/qt6/plugins"
    # KDE's portal is D-Bus/systemd activated and does not inherit Hyprland's environment.
    plugin_paths = ":".join(dict.fromkeys([str(plugin_path), *filter(None, os.environ.get("QT_PLUGIN_PATH", "").split(":"))]))
    plugins = ",".join(dict.fromkeys([*filter(None, os.environ.get("QT_QPA_GENERIC_PLUGINS", "").split(",")), "velora-file-dialog"]))
    write(config / "systemd/user/plasma-xdg-desktop-portal-kde.service.d/velora.conf", content=(
        "[Service]\nEnvironment=" + systemd_quote("QT_PLUGIN_PATH=" + plugin_paths) + "\nEnvironment="
        + systemd_quote("QT_QPA_GENERIC_PLUGINS=" + plugins) + "\n"))
    service, timer = update_units()
    write(config / "systemd/user/velora-searchd.service", content=lens_service_unit(native_helper_path("velora-searchd")))
    write(config / "systemd/user/velora-update.service", content=service)
    write(config / "systemd/user/velora-update.timer", content=timer)
    timer_link = config / "systemd/user/timers.target.wants/velora-update.timer"
    automatic = not args.no_updates and update_options()["automatic_checks"]
    if not automatic:
        if os.path.lexists(timer_link):
            write(timer_link, remove=True)
    else:
        write(timer_link, link=config / "systemd/user/velora-update.timer")
    write(state_dir() / "installation.json", content=json.dumps({
        "repository": str(ROOT), "without": without, "skip_aur": args.skip_aur,
        "opt_ins": getattr(args, "opt_ins", preferences().get("opt_ins", [])),
        "skip_packages": args.skip_packages, "no_updates": args.no_updates,
        "build_from_source": getattr(args, "source_packages", []),
        "installation_type": "package" if package_metadata() else "checkout",
        "login_manager": getattr(args, "login_manager_choice", preferences().get("login_manager", "skip")),
        "network_manager": "keep" if getattr(args, "network_manager", None) == "keep"
                           else preferences().get("network_manager") if args.skip_packages else None,
        "login_theme": getattr(args, "login_theme_choice", preferences().get("login_theme", "keep")),
    }, indent=2) + "\n")
    return automatic


def register_installation(journal, args, without):
    """Apply command, launcher, timer and preference registrations through the recovery journal."""
    registration_targets(args, without, partial(journal_file, journal))


def refresh_user_timer():
    """Reload generated units and reconcile the update timer in the running user session."""
    if shutil.which("systemctl"):
        try:
            run(["systemctl", "--user", "daemon-reload"])
            timer_link = xdg("XDG_CONFIG_HOME", ".config") / "systemd/user/timers.target.wants/velora-update.timer"
            if timer_link.exists():
                run(["systemctl", "--user", "start", "velora-update.timer"])
            elif service_active("velora-update.timer", user=True):
                run(["systemctl", "--user", "stop", "velora-update.timer"])
        except VeloraError:
            print("Log in again to apply the update timer configuration.")


def link_environment(extra=None):
    """The environment for scripts/install.sh: a package installation links its writable runtime copy."""
    environment = dict(os.environ, **(extra or {}))
    previous = preferences()
    if previous.get("repository"):
        environment["VELORA_PREVIOUS_SOURCE_ROOT"] = previous["repository"]
    if package_metadata():
        environment["VELORA_SOURCE_ROOT"] = str(xdg("XDG_DATA_HOME", ".local/share") / "velora/runtime")
    return environment


def describe_replacements(args, without):
    """Combine the linker's NUL-delimited replacement list with planned integration changes."""
    environment = link_environment()
    setting_up_services = getattr(args, "command", "install") == "install" and not args.skip_packages
    if setting_up_services:
        environment["VELORA_PREVIEW_KDE"] = "1"
        if "applications" not in without:
            environment["VELORA_PREVIEW_DOLPHIN"] = "1"
    if getattr(args, "build_package", False):
        environment["VELORA_SOURCE_ROOT"] = str(xdg("XDG_DATA_HOME", ".local/share") / "velora/runtime")
    paths = run(["bash", ROOT / "scripts/install.sh", "--list-replacements", "--no-reload"],
                capture=True, env=environment)
    replacements = {Path(path) for path in paths.split("\0") if path}
    for marker in (state_dir() / "backups").glob("*/in-progress"):
        print(f"  Velora will first restore the interrupted installation in {marker.parent}.")
        journal = marker.parent / "journal.jsonl"
        if journal.is_file():
            for entry in read_changes(journal):
                if entry["backup"]:
                    replacements.add(Path(entry["target"]))

    def inspect(target, **change):
        if os.path.lexists(target) and not journal_target_matches(target, **change):
            replacements.add(target)

    registration_targets(args, without, inspect)
    if setting_up_services:
        dropin = xdg("XDG_CONFIG_HOME", ".config") / "systemd/user/ydotool.service.d/velora.conf"
        for name, target in {**UINPUT_RULES, "ydotool-user.conf": dropin}.items():
            if os.path.lexists(target) and not files_equal(ROOT / "dependencies/system" / name, target):
                replacements.add(target)
    if replacements:
        print("  Velora will back up and replace these existing configuration paths:")
        for path in sorted(replacements):
            print("    " + str(path))
        print("  Each listed directory is replaced in full. Restore the originals with 'velora restore BACKUP_ID'.")
    print(f"  Configuration backups: {state_dir() / 'backups'}")


def previous_layouts():
    """Read global XKB choices before adopting an existing multi-layout Hyprland session."""
    if not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE") or not shutil.which("hyprctl"):
        return {}
    settings = {}
    for key in ("kb_layout", "kb_variant", "kb_options"):
        try:
            option = json.loads(run(["hyprctl", "-j", "getoption", "input:" + key], capture=True, timeout=3))
            value = option["str"]
        except (VeloraError, ValueError, KeyError, TypeError):
            return {}
        if value and value != "[[EMPTY]]":
            if not isinstance(value, str) or not re.fullmatch(r"[A-Za-z0-9_,:+.()-]+", value):
                return {}
            settings[key] = value
    return settings if "," in settings.get("kb_layout", "") else {}


def link_configuration(args, without):
    """Links the configuration and registers the command, launcher and update timer; a failed step
    restores every file it replaced. Returns the backup directory."""
    backup = state_dir() / "backups" / datetime.now().strftime("%Y%m%d-%H%M%S-%f")
    backup.mkdir(mode=0o700, parents=True)
    journal = backup / "journal.jsonl"
    journal.touch()
    environment = link_environment({"VELORA_BACKUP_ROOT": str(backup), "VELORA_INSTALL_JOURNAL": str(journal)})
    if package_metadata():
        runtime = Path(environment["VELORA_SOURCE_ROOT"])
        conflicts = sync_runtime(ROOT, runtime)
        if conflicts:
            print("Local edits preserved. Review incoming templates in " + str(runtime / ".incoming"))
            for conflict in conflicts:
                print("  " + conflict)
    hypr = xdg("XDG_CONFIG_HOME", ".config") / "hypr"
    keyboard = previous_layouts() if hypr.is_dir() and not preferences() else {}
    try:
        # Release this space before recovery so a full backup filesystem can still
        # create the directory that keeps the partly installed files.
        (backup / "rollback-space").write_bytes(bytes(65536))
        (backup / "in-progress").touch()
        run(["bash", ROOT / "scripts/install.sh", "--skip-packages", "--no-reload"], env=environment)
        migrated = hypr / "custom/previous_keyboard.lua"
        if keyboard and not os.path.lexists(migrated):
            fields = ", ".join(f"{key} = {json.dumps(value)}" for key, value in keyboard.items())
            journal_file(journal, migrated, content="hl.config({ input = { " + fields + " } })\n")
        if compositor := system_tool("Hyprland"):
            # Config verification also runs during a TTY or headless install.
            with tempfile.TemporaryDirectory(prefix="velora-check-") as runtime_dir:
                run([compositor, "--verify-config", "--config", hypr / "hyprland.lua"],
                    env=dict(os.environ, XDG_RUNTIME_DIR=runtime_dir), capture=True, timeout=30)
            print("Hyprland verified the installed configuration.")
        register_installation(journal, args, without)
    except (Exception, KeyboardInterrupt):
        print("Installation did not finish. Restoring configuration files...", file=sys.stderr)
        restore_journal(journal)
        raise
    if not getattr(args, "finish_system_setup", False):
        (backup / "in-progress").unlink()
        (backup / "rollback-space").unlink()
        activate_configuration(args)
    return backup


def activate_configuration(args):
    """Reload installed units and resume compositor bindings after linking succeeds."""
    refresh_user_timer()
    if not args.no_reload and os.environ.get("HYPRLAND_INSTANCE_SIGNATURE") and shutil.which("hyprctl"):
        try:
            run(["hyprctl", "reload"])
            if run(["hyprctl", "configerrors"], capture=True):
                print("Hyprland reported configuration errors. Inspect them with hyprctl configerrors.")
            else:
                # A reload does not emit hyprland.start. Only resume modules actually loaded
                # by this compositor, respecting custom bindings, execs and active submaps.
                result = run(["hyprctl", "eval",
                              'local m = hl.get_current_submap(); '
                              'if package.loaded["hyprland.keybinds"] and (m == "" or m == "default") then '
                              'hl.dispatch(hl.dsp.submap("global")) end; '
                              'local e = package.loaded["hyprland.execs"]; '
                              'if type(e) == "table" and e.start_shell then e.start_shell() end'], capture=True)
                if result != "ok":
                    print("Hyprland could not activate the installed desktop: " + result)
        except VeloraError:
            print("Configuration installed. Hyprland reload failed; log in again to load it.")


def stale_links():
    """Configuration links that are missing or point elsewhere than this checkout, as the installer's
    own dry run reports them (it prints "Link <target> -> <source>" for each one it would change)."""
    result = subprocess.run(["bash", str(ROOT / "scripts/install.sh"), "--dry-run", "--skip-packages", "--no-reload"],
                            env=link_environment(), text=True, capture_output=True, check=False)
    if result.returncode:
        raise VeloraError("Could not check the configuration links: " + (result.stderr.strip() or "install.sh failed"))
    return [line[len("Link "):].split(" -> ")[0] for line in result.stdout.splitlines() if line.startswith("Link ")]


def relink(args):
    """Points the configuration links, command, launcher and update timer at this checkout again,
    for instance after the checkout was moved or renamed. Packages and fonts are left alone."""
    saved = preferences()
    moved_from = saved.get("repository")
    if moved_from and Path(moved_from) != ROOT:
        print(f"Velora moved: {moved_from} -> {ROOT}")
    options = argparse.Namespace(command="relink", skip_aur=saved.get("skip_aur", False), skip_packages=saved.get("skip_packages", False),
                                 no_updates=saved.get("no_updates", False), no_reload=args.no_reload,
                                 source_packages=saved.get("build_from_source", []))
    describe_replacements(options, saved.get("without", []))
    if args.dry_run:
        run(["bash", ROOT / "scripts/install.sh", "--dry-run", "--skip-packages", "--no-reload"], env=link_environment())
        print("Would register the velora command, update launcher and user timer. No files changed.")
        return
    recover_interrupted_install()
    backup = link_configuration(options, saved.get("without", []))
    print(f"\nConfiguration linked to {ROOT}. Backup: {backup}\nRestart Quickshell or log in again to load it.")


NATIVE_PACKAGES = ("velora-helper", "velora-connectivityd", "velora-searchd", "velora-agentd")
# The helper crate also builds the commands that use GIO. Install these before its launcher.
NATIVE_BINARIES = ("velora-desktop-state", *NATIVE_PACKAGES)


def native_helper_path(name="velora-helper"):
    """Return the per-user executable path shared by checkout and packaged installs."""
    return Path.home() / ".local/bin" / name


def connection_service():
    """Where velora-connectivityd is, the shell's only way to NetworkManager and BlueZ."""
    binary = native_helper_path("velora-connectivityd")
    return str(binary) if binary.is_file() else system_tool("velora-connectivityd")


def native_source_fingerprint():
    """Tie installed binaries to their build inputs, including the desktop release version."""
    files = {ROOT / name for name in ("VERSION", "tools/Cargo.toml", "tools/Cargo.lock", "tools/rust-toolchain.toml")}
    translator = ROOT / "tools/velora-translate"
    if translator.is_dir():
        files.update([translator / "Cargo.toml", translator / "Cargo.lock", *translator.glob("src/**/*.rs")])
    for name in NATIVE_PACKAGES:
        crate = ROOT / "tools" / name
        files.add(crate / "Cargo.toml")
        files.update(path for path in crate.rglob("*") if path.is_file()
                     and not {"target", "tests", ".git", "__pycache__"}.intersection(path.relative_to(crate).parts))
    digest = hashlib.sha256()
    for path in sorted(files):
        digest.update(path.relative_to(ROOT).as_posix().encode() + b"\0")
        digest.update(hashlib.sha256(path.read_bytes()).digest())
    return digest.hexdigest()


def native_tools_current():
    """A source checkout can be current while its installed executables are still from an older one."""
    try:
        saved = read_json(state_dir() / "native-tools.json")
        return (saved.get("source") == native_source_fingerprint()
                and all(os.access(native_helper_path(name), os.X_OK)
                        and saved.get("binaries", {}).get(name) == hashlib.sha256(native_helper_path(name).read_bytes()).hexdigest()
                        for name in NATIVE_BINARIES))
    except (OSError, ValueError, AttributeError, TypeError):
        return False


def packaged_native_path(name):
    """Locate the distribution binary copied into the per-user installation."""
    return Path("/usr/bin") / name


def build_native_helper(dry=False):
    """Install native tools into ~/.local/bin, building checkout sources or copying package binaries.
    This is required even with --skip-packages: these are Velora's own executables, not dependencies.
    A failed build stops installation before configuration is linked."""
    if package_metadata():
        # Copy the packaged pair to the same per-user location used by checkout installs. An old
        # checkout binary in ~/.local/bin must not shadow the upgraded /usr/bin executable.
        built = {name: packaged_native_path(name) for name in NATIVE_BINARIES}
        if dry:
            print("Native tools: would synchronize the packaged executables to ~/.local/bin.")
            return
    else:
        cargo = shutil.which("cargo")
        if not cargo:
            if dry:
                print("Native tools: would build them once cargo is installed.")
                return
            raise VeloraError("Velora's native tools need Rust, and cargo is missing. Install the 'rust' package, then run 'velora deps'.")
        target = xdg("XDG_CACHE_HOME", ".cache") / "velora/cargo-target"
        command = [cargo, "build", "--release", "--locked", "--manifest-path", ROOT / "tools/Cargo.toml"]
        # Build exactly the outputs we install, independent of workspace default-members.
        # Otherwise a cached binary omitted by Cargo's defaults could be stamped current.
        for name in NATIVE_PACKAGES:
            command.extend(["--package", name])
        run(command, cwd=ROOT / "tools", env=dict(os.environ, CARGO_TARGET_DIR=str(target)), dry=dry)
        built = {name: target / "release" / name for name in NATIVE_BINARIES}
    if dry:
        return
    # Validate and stage both outputs before replacing either running executable.
    for name in NATIVE_BINARIES:
        if not built[name].is_file():
            raise VeloraError(f"The build finished without producing {name}.")
    fingerprint = native_source_fingerprint()
    hashes = {}
    staged = {}
    try:
        for name in NATIVE_BINARIES:
            binary = native_helper_path(name)
            binary.parent.mkdir(parents=True, exist_ok=True)
            with tempfile.NamedTemporaryFile(prefix=f".{name}-", dir=binary.parent, delete=False) as output:
                temporary = Path(output.name)
                staged[name] = temporary
                with built[name].open("rb") as source:
                    shutil.copyfileobj(source, output)
            shutil.copystat(built[name], temporary)
            hashes[name] = hashlib.sha256(temporary.read_bytes()).hexdigest()
        for name, temporary in staged.items():
            binary = native_helper_path(name)
            os.replace(temporary, binary)  # A running copy keeps its old file
            print(f"Native tool: {binary}")
    finally:
        for temporary in staged.values():
            temporary.unlink(missing_ok=True)
    # An existing optional installation can keep both of its downloaded models on upgrade.
    translate = xdg("XDG_DATA_HOME", ".local/share") / "folis/translate"
    if all((translate / "models" / pair / "model/model.bin").is_file() for pair in ("en_ru", "ru_en")):
        update_gui.report_phase("translator")
        run(["bash", ROOT / "dots/.config/quickshell/ii/scripts/translate/setup.sh", "--engine-only"])
        update_gui.report_phase("building")
    write_json(state_dir() / "native-tools.json", {"source": fingerprint, "binaries": hashes})


def components_state():
    """Each component with whether it is chosen and whether its packages are all there."""
    saved = preferences()
    without = set(saved.get("without", []))
    result = []
    for name, item in manifest().items():
        packages = item.get("repo", []) + item.get("aur", [])
        if name == "windows-apps":
            packages = windows.runtime_packages(packages)
        missing = missing_packages(packages)
        # Split by source, so the setup assistant installs repository packages with pacman and the rest with an AUR helper
        result.append({"id": name, "description": item["description"], "required": bool(item.get("required")),
                       "selected": name not in without and (not item.get("opt_in") or name in saved.get("opt_ins", [])),
                       "optIn": bool(item.get("opt_in")),
                       "unavailableReason": windows.repository_setup(packages_missing=bool(missing)).problem if name == "windows-apps" else "",
                       "installed": not missing, "missing": len(missing),
                       "packages": len(packages), "packageNames": packages, "missingNames": missing,
                       "missingRepo": [pkg for pkg in missing if pkg not in item.get("aur", [])],
                       "missingAur": [pkg for pkg in missing if pkg in item.get("aur", [])],
                       "aur": bool(item.get("aur"))})
    return result


def add_features(args):
    """`deps --add`: more optional components, kept in the saved selection for later updates."""
    features = manifest()
    added = set(filter(None, args.add.split(",")))
    unknown = added - features.keys()
    if unknown:
        raise VeloraError("Unknown components: " + ", ".join(sorted(unknown)))
    saved = preferences()
    without = sorted(set(saved.get("without", [])) - added)
    requested = set(filter(None, (args.with_features or "").split(",")))
    args.with_features = ",".join(sorted(requested | {name for name in added if features[name].get("opt_in")}))
    args.without = ",".join(without)
    if not args.dry_run and saved:
        # Keep the previous opt-in until its runtime is ready. Other requested
        # components retain the normal deps --add behaviour.
        deferred = set(saved.get("without", [])) & set(args.with_features.split(","))
        write_json(state_dir() / "installation.json", dict(saved, without=sorted(set(without) | deferred)))


def configure_greeter(theme, *, dry=False):
    """Apply the requested GDM theme using the privileged helper when installation requires it."""
    if theme != "velora":
        return
    current = greeter.version()
    if dry and current is None:
        print("  Would verify the installed GNOME Shell version before applying Velora's GDM theme.")
        return True
    if not greeter.supports_version(current):
        print("This GNOME version is not verified; keeping the standard greeter.")
        return False
    elif greeter.is_current(ROOT):
        print("GDM theme: already current; no administrator authorization needed.")
    else:
        run(["sudo", "python3", "-I", ROOT / "scripts/desktop/greeter.py", "apply", "--source", ROOT,
             "--owner-uid", str(os.getuid())], dry=dry)
    return True


def available_greeter_supported():
    """Check whether the available GNOME Shell version is supported by the Velora login theme."""
    installed = greeter.version()
    if installed:
        return greeter.supports_version(installed)
    # Use the local sync database so reviewing the plan does not require a download.
    try:
        info = run(["pacman", "-Si", "--", "gnome-shell"], capture=True, timeout=10)
    except VeloraError:
        return False
    version = re.search(r"^Version\s*:\s*(?:\d+:)?([^\s-]+)-", info, re.MULTILINE)
    return bool(version and greeter.supports_version(version.group(1)))


def login_plan(args, saved, inventory):
    """Resolve the manager and theme together before presenting installation choices."""
    requested = args.login_manager
    theme = args.login_theme or saved.get("login_theme")
    interactive = sys.stdin.isatty() and not args.yes and not args.dry_run
    configured = next((item for item in inventory["managers"] if item["configured"]), {})
    if args.skip_packages:
        return requested or saved.get("login_manager", "skip"), theme or "keep"
    if requested is None and (args.login_theme == "velora" or (theme == "velora" and not saved.get("login_manager"))):
        requested = "gdm"
    elif requested is None and saved and not saved.get("login_manager") and not interactive:
        # Older installations have no recorded greeter preference. An unattended update
        # has no prior choice authorizing installation of a new display manager.
        requested = "skip"
    elif requested is None and not saved.get("login_manager"):
        unused = not any(item["active"] or item["enabled"] for item in inventory["managers"])
        stock_sddm = configured.get("name") == "sddm" and not configured.get("separate_boot_link")
        if configured.get("name") == "gdm" or (theme != "keep" and (stock_sddm or unused)
                                               and inventory.get("inspection_complete", True)
                                               and available_greeter_supported()):
            requested = "gdm"
    if interactive:
        login_manager.describe("skip", inventory)
    choice = login_manager.choose(requested, saved.get("login_manager"), inventory,
                                  interactive=interactive, velora_gdm=theme != "keep")
    if choice == "skip":
        return choice, theme or "keep"
    if choice != "gdm" and args.login_theme == "velora":
        raise VeloraError("--login-theme velora requires GDM. Choose --login-manager gdm.")
    theme = (theme or "velora") if choice == "gdm" else "keep"
    return choice, theme


def install(args):
    """Carry out the confirmed component plan and restore journaled settings if system setup fails."""
    update_gui.report_phase("preparing")
    features, without = selected_features(args, wizard=True)
    # Persist the user's AUR choice, including for subsequent updates.
    if args.skip_aur is None:
        args.skip_aur = preferences().get("skip_aur", False)
    source_selection(args, features, wizard=True)
    if args.build_package is None and sys.stdin.isatty() and not args.yes and not args.dry_run and not package_metadata():
        args.build_package = input("Build and install Velora as an Arch package? [y/N] ").strip().lower() in ("y", "yes")
    preflight(args, features)
    login_inventory = login_manager.inspect()
    args.login_manager_choice, args.login_theme_choice = login_plan(args, preferences(), login_inventory)
    prepare_gdm = configure_greeter if args.login_theme_choice == "velora" else None
    print("\nInstallation plan", flush=True)
    print("  Components: " + ", ".join(features))
    print(f"  Configuration: {xdg('XDG_CONFIG_HOME', '.config')}")
    describe_replacements(args, without)
    print("  Desktop integration: back up MIME and KDE settings before setting default applications and Dolphin shortcuts.")
    print("  Dependencies: " + ("keep installed packages" if args.skip_packages else "install missing packages for the selected components"))
    print("  Bluetooth: " + ("leave system service unchanged (--skip-packages)" if args.skip_packages
                            else "enable service for detected adapter" if bluetooth_adapters_present()
                            else "no adapter detected; leave service unchanged"))
    print("  Desktop services: " + ("leave unchanged (--skip-packages)" if args.skip_packages else
          "enable PipeWire, WirePlumber and the virtual keyboard"))
    plan_network(args)
    print("  Login theme: " + args.login_theme_choice)
    if not args.skip_packages and args.login_manager_choice == "gdm" and any(
            item["name"] == "sddm" and item["configured"] for item in login_inventory["managers"]):
        print("  Next boot: replace the SDDM login screen with GDM; keep the running session. "
              "Use --login-manager existing to retain SDDM.")
    print("  Source builds: " + (", ".join(args.source_packages) or "none"))
    print("  Velora installation: " + ("build an Arch package" if args.build_package else "system package" if package_metadata() else "current checkout"))
    if not args.skip_packages and not args.skip_aur and not (shutil.which("yay") or shutil.which("paru")):
        print("  AUR helper: build yay from AUR if needed (use --skip-aur to omit AUR packages)")
    print("  Update checks: " + ("disabled" if args.no_updates else "every six hours; install on request"))
    login_manager.describe(args.login_manager_choice, login_inventory, skip_packages=args.skip_packages)
    if args.dry_run:
        if args.build_package:
            builds.build_package(ROOT, xdg("XDG_CACHE_HOME", ".cache") / "velora/packages", {}, run, dry=True, install=True)
        if not args.skip_packages:
            install_dependencies(args, features)
        build_native_helper(dry=True)
        build_file_dialog(dry=True)
        build_widget_cursor(dry=True)
        build_window_plugin(dry=True)
        install_fonts(dry=True)
        verify_runtime(features, args)
        if "shell" in features and not args.skip_packages:
            configure_desktop_services(args)
        configure_network(args)
        login_manager.configure(args.login_manager_choice, run, dry=True, skip_packages=args.skip_packages, inventory=login_inventory, prepare_gdm=prepare_gdm)
        run(["bash", ROOT / "scripts/install.sh", "--dry-run", "--skip-packages", "--no-reload"], env=link_environment())
        print("Would register the velora command, update launcher and user timer. No files changed.")
        return
    if sys.stdin.isatty() and not args.yes:
        if input("\nInstall this configuration? [Y/n] ").strip().lower() not in ("", "y", "yes"):
            print("Installation cancelled.")
            return
    elif not sys.stdin.isatty() and not args.yes:
        raise VeloraError("For unattended installation, pass --yes. Use --dry-run to inspect the plan.")
    recover_interrupted_install()
    if args.build_package:
        if package_metadata():
            raise VeloraError("Velora is already installed as a package. Use 'velora package' to rebuild its archive.")
        update_gui.report_phase("building")
        prepare_source_tree()
        builds.build_package(ROOT, xdg("XDG_CACHE_HOME", ".cache") / "velora/packages", build_metadata(), run, install=True)
        run(install_command(Path("/usr/bin/velora"), args, without),
            env=dict(os.environ, VELORA_PARENT_OPERATION=str(os.getpid())))
        return
    if not args.skip_packages:
        install_dependencies(args, features)
    # Prepare the desktop runtime before replacing any configuration files.
    update_gui.report_phase("building")
    if not package_metadata():
        run(["git", "submodule", "update", "--init", "--recursive"], cwd=ROOT)
    build_native_helper()
    build_file_dialog()
    build_widget_cursor()
    build_window_plugin()
    install_fonts()
    verify_runtime(features, args)
    update_gui.report_phase("configuring")
    args.finish_system_setup = True
    backup = link_configuration(args, without)
    try:
        if "shell" in features and not args.skip_packages:
            configure_desktop_services(args, backup)
        configure_network(args, backup)
        remember_login = partial(remember_system_change, backup, "login-boot.json")
        def apply_theme(theme, *, dry=False):
            if greeter.supports_version(greeter.version()) and not (greeter.STATE / "manifest.json").exists():
                remember_login(new_theme=True)
            return configure_greeter(theme, dry=dry)
        login_manager.configure(args.login_manager_choice, run, skip_packages=args.skip_packages,
                                prepare_gdm=apply_theme if prepare_gdm else None, remember=remember_login)
    except (Exception, KeyboardInterrupt):
        print("System setup did not finish. Restoring the configuration backup...", file=sys.stderr)
        restore_journal(backup / "journal.jsonl")
        raise
    (backup / "in-progress").unlink(missing_ok=True)
    (backup / "rollback-space").unlink(missing_ok=True)
    activate_configuration(args)
    windows.activate("windows-apps" in features)
    print(f"\nVelora installed. Backup: {backup}\nRestore with: velora restore {backup.name}")
    print("Log in to Hyprland: the setup assistant starts on its own (later: Shift+Super+Alt+/).")
    print("Open Settings with Super+I. Update Velora from Settings > General > Software Update, or run: velora update")
    print("User configuration lives in the writable runtime directory." if package_metadata()
          else "Keep the checkout in place: your configuration links point to it.")


def install_command(binary, args, without):
    """Reconstruct the noninteractive install invocation with the selected components and policies."""
    command = [binary, "install", "--yes", "--without", ",".join(without),
               "--build-from-source", ",".join(getattr(args, "source_packages", []))]
    if opt_ins := sorted(set(getattr(args, "opt_ins", [])) - set(without)):
        command += ["--with", ",".join(opt_ins)]
    choice = getattr(args, "login_manager_choice", getattr(args, "login_manager", None))
    if choice is not None:
        command += ["--login-manager", choice]
    theme = getattr(args, "login_theme_choice", getattr(args, "login_theme", None))
    if theme is not None:
        command += ["--login-theme", theme]
    if getattr(args, "network_manager", None):
        command += ["--network-manager", args.network_manager]
    if getattr(args, "skip_aur", None) is False:
        command.append("--with-aur")
    for attribute, flag in (("skip_aur", "--skip-aur"), ("skip_packages", "--skip-packages"),
                            ("no_updates", "--no-updates"), ("no_reload", "--no-reload")):
        if getattr(args, attribute, False):
            command.append(flag)
    return command


def git(*args):
    """Read Git output in the source checkout with a bounded wait."""
    return run(["git", *args], cwd=ROOT, capture=True, timeout=60)


# Rewritten while the desktop runs (colors, the settings app's output). Ignored by Git; older checkouts
# still track them, so they never count as local changes and an update keeps the user's copies.
GENERATED_FILES = (
    "dots/.config/hypr/custom/shell_settings.json", "dots/.config/hypr/custom/shell_settings.lua",
    "dots/.config/hypr/custom/monitors.json", "dots/.config/hypr/custom/monitors.lua",
    "dots/.config/hypr/custom/keybind_overrides.json", "dots/.config/hypr/custom/keybind_overrides.lua",
    "dots/.config/hypr/hyprland/colors.lua", "dots/.config/hypr/hyprlock/colors.conf",
    "dots/.config/fuzzel/fuzzel_theme.ini",
)


def local_changes():
    """Return porcelain status excluding desktop-generated files that older checkouts still track."""
    return git("status", "--porcelain", "--untracked-files=normal", "--", ".",
               *(f":(exclude){path}" for path in GENERATED_FILES))


@contextmanager
def generated_files_kept():
    """Puts the generated files back after the block, even where the incoming commits change or stop tracking them."""
    kept = {path: (ROOT / path).read_bytes() for path in GENERATED_FILES if (ROOT / path).is_file()}
    tracked = git("ls-files", "--", *GENERATED_FILES).split()
    if tracked:
        git("checkout", "--", *tracked)  # A fast-forward refuses to touch locally modified files
    try:
        yield
    finally:
        for path, content in kept.items():
            (ROOT / path).parent.mkdir(parents=True, exist_ok=True)
            (ROOT / path).write_bytes(content)


def installation_pending(revision):
    """Detect an unfinished update or a legacy settings directory that still needs migration."""
    last = read_json(state_dir() / "last-update.json")
    if last.get("complete") is False and last.get("target") == revision:
        return True
    config = xdg("XDG_CONFIG_HOME", ".config")
    legacy, current = config / "illogical-impulse", config / "velora"
    if legacy.is_dir():
        return not current.is_dir() or not legacy.samefile(current) or not os.path.lexists(current / "config.json")
    if legacy.is_symlink() and not legacy.exists():
        # Git removes the old directory if the example was its only file.
        target = legacy.readlink()
        return target.parts[-3:] == ("dots", ".config", "illogical-impulse") or legacy.parent / target == current
    return False


def update_status(*, fetch=True, channel=None):
    """Compare the installed revision with its update target and report conditions that block applying it."""
    channel = channel or update_options()["channel"]
    packaged = package_metadata()
    if packaged:
        repository = packaged["source_repository"]
        branch = packaged["source_branch"]
        release = latest_release(repository) if channel == "release" and fetch else {}
        reference = f"refs/tags/{release['version']}" if release else f"refs/heads/{branch}"
        current = packaged["source_revision"]
        target = current
        if fetch:
            lines = run(["git", "ls-remote", "--", repository, reference, reference + "^{}"], capture=True, timeout=60).splitlines()
            refs = dict(line.split("\t", 1)[::-1] for line in lines if "\t" in line)
            target = refs.get(reference + "^{}", refs.get(reference, ""))
            if not re.fullmatch(r"[0-9a-f]{40,64}", target):
                raise VeloraError("The requested update reference is unavailable on GitHub.")
            ahead, behind = compare_package_revision(repository, current, target)
        else:
            cached = read_json(state_dir() / "update.json")
            ahead = behind = 0
            # pacman may have replaced the package since the previous check.
            if (cached.get("current") == current and cached.get("channel") == channel
                    and cached.get("repository") == repository):
                target = cached.get("target", current)
                ahead, behind = cached.get("ahead", 0), cached.get("behind", 0)
                reference = cached.get("upstream", reference)
                release = {"version": cached.get("latest_version", target[:12]), "url": cached.get("release_url", "")}
        pending = installation_pending(current)
        return {"branch": branch, "repository": repository, "upstream": reference,
                "current": current, "target": target, "available": behind > 0 or pending, "installation_pending": pending,
                "ahead": ahead, "behind": behind, "dirty": False, "diverged": ahead > 0 and behind > 0,
                "current_version": packaged["version"], "latest_version": release.get("version", target[:12]),
                "release_url": release.get("url", ""), "installation_type": "package", "channel": channel,
                "checked_at": datetime.now(timezone.utc).isoformat(), "error": ""}
    branch = git("symbolic-ref", "--quiet", "--short", "HEAD")
    try:
        remote = git("config", f"branch.{branch}.remote")
    except VeloraError as error:
        raise NoUpstream(f"The branch {branch} doesn't follow a remote, so there is nothing to compare it with.") from error
    if remote == ".":
        raise VeloraError("Select a branch tracking your Velora remote before updating.")
    repository = git("remote", "get-url", remote)
    release = latest_release(repository) if channel == "release" and fetch else {}
    if release:
        git("fetch", "--no-recurse-submodules", "--", remote,
            f"+refs/tags/{release['version']}:refs/velora/releases/latest")
        upstream = "refs/velora/releases/latest^{commit}"
    elif channel == "release":
        upstream = "refs/velora/releases/latest^{commit}"
    else:
        if fetch:
            git("fetch", "--no-recurse-submodules", "--", remote)
        upstream = git("rev-parse", "--abbrev-ref", "--symbolic-full-name", "@{upstream}")
    ahead, behind = map(int, git("rev-list", "--left-right", "--count", f"HEAD...{upstream}").split())
    current = git("rev-parse", "HEAD")
    target = git("rev-parse", upstream)
    version_file = ROOT / "VERSION"
    version = version_file.read_text().strip() if version_file.exists() else current[:12]
    pending = installation_pending(current)
    dirty = bool(local_changes())
    blocked = dirty
    if dirty and pending and current == target:
        # Finishing applies the current tree. The installer can still check out submodules,
        # so preserve any locally selected submodule revisions and unresolved merges.
        blocked = bool(git("ls-files", "--unmerged")) or any(
            line.startswith(("+", "U")) for line in git("submodule", "status", "--recursive").splitlines())
    return {"branch": branch, "upstream": upstream, "current": current,
            "target": target, "ahead": ahead, "behind": behind,
            "available": behind > 0 or pending, "installation_pending": pending, "diverged": ahead > 0 and behind > 0,
            "repository": repository, "channel": channel, "installation_type": "checkout",
            "current_version": version, "latest_version": release.get("version", target[:12]),
            "release_url": release.get("url", ""),
            "dirty": dirty, "local_changes_block_update": blocked,
            "checked_at": datetime.now(timezone.utc).isoformat(), "error": ""}


def install_updated_tree(binary=None):
    """Run the installer from the updated source using the previously saved installation choices."""
    saved = dict(preferences())
    if os.environ.get("VELORA_GUI_UPDATE") == "1":
        # The update button includes dependencies for the user's selected components.
        # --skip-packages is useful for a manual bootstrap, not for a complete GUI update.
        saved.update(skip_packages=False, no_reload=True)
    options = argparse.Namespace(**saved, source_packages=saved.get("build_from_source", []))
    run(install_command(binary or ROOT / "velora", options, saved.get("without", [])),
        env=dict(os.environ, VELORA_PARENT_OPERATION=str(os.getpid())))


def update(args):
    """Check or apply an exact revision and track installation completion separately from fetching the source."""
    update_gui.report_phase("checking")
    if args.interactive and not sys.stdin.isatty():
        raise VeloraError("Interactive updates must be opened in a terminal.")
    try:
        status = update_status(fetch=not args.dry_run, channel=args.channel)
    except NoUpstream as error:
        # A local work branch: the scheduled check has nothing to do, which isn't a failure of the service
        if args.check:
            print(f"Velora: {error}")
            return
        raise
    except VeloraError as error:
        if not args.dry_run:
            previous = read_json(state_dir() / "update.json")
            write_json(state_dir() / "update.json", {**previous, "error": str(error),
                       "checked_at": datetime.now(timezone.utc).isoformat()})
        raise
    if args.dry_run:
        print(json.dumps(status, indent=2))
        print("Dry run: compared cached Git refs; did not fetch or change files.")
        return
    previous = read_json(state_dir() / "update.json")
    write_json(state_dir() / "update.json", status)
    if args.json:
        print(json.dumps(status))
    elif status["installation_pending"] and not status["behind"]:
        print("Velora: the source is installed. Finish the update to apply it to your desktop.")
    else:
        print(f"Velora: installed {status['current_version']} ({status['current'][:12]}), available {status['latest_version']}.")
    if args.check:
        newly_available = not previous.get("available") or previous.get("target") != status["target"]
        if args.notify and status["available"] and newly_available and shutil.which("notify-send"):
            try:
                run(["notify-send", "--app-name=Velora", "Velora update available",
                     "Open Settings > General > Software Update, or run velora update."])
            except VeloraError:
                print("Update status saved. The desktop notification service is unavailable.")
        return
    if status["diverged"]:
        raise VeloraError("This branch has diverged from its remote. Merge or rebase your commits before updating; no files were replaced.")
    if status.get("local_changes_block_update", status["dirty"]):
        raise VeloraError("Local changes are present. Review 'git status' and commit your work before updating. Velora will not stash or overwrite it.")
    if not status["available"]:
        if native_tools_current():
            print("Already up to date. Native tools match the installed sources.")
        else:
            print("Sources are up to date. Repairing the installed native tools.")
            update_gui.report_phase("building")
            build_native_helper()
            print("Native tools repaired. The connection service will restart automatically.")
        return
    if args.interactive:
        if status["behind"] and status["installation_type"] == "checkout":
            print(git("log", "--oneline", f"HEAD..{status['upstream']}"))
        elif status["behind"] and status.get("release_url"):
            print(status["release_url"])
        if input("\nInstall these updates and reconcile dependencies? [Y/n] ").strip().lower() not in ("", "y", "yes"):
            print("Update cancelled.")
            return
    old = status["current"]
    if not status["behind"]:
        # The package manager, git pull, or an earlier update already delivered the sources.
        journal = state_dir() / "last-update.json"
        last = read_json(journal)
        if last.get("target") != old or last.get("complete") is not False:
            last = {"previous": old, "target": old, "complete": False}
            write_json(journal, last)
        install_updated_tree(Path("/usr/bin/velora") if status["installation_type"] == "package" else None)
        write_json(journal, dict(last, complete=True))
        write_json(state_dir() / "update.json", {**status, "available": False, "installation_pending": False})
        print("Update installation completed.")
        return
    write_json(state_dir() / "last-update.json", {"previous": old, "target": status["target"], "complete": False})
    if status["installation_type"] == "package":
        with tempfile.TemporaryDirectory(prefix="velora-update-") as temporary:
            checkout = Path(temporary) / "source"
            update_gui.report_phase("fetching")
            run(["git", "clone", "--branch", status["branch"], "--single-branch", "--", status["repository"], checkout])
            run(["git", "checkout", "--detach", status["target"]], cwd=checkout)
            run(["git", "submodule", "update", "--init", "--recursive"], cwd=checkout)
            metadata = build_metadata(checkout)
            metadata["source_branch"] = status["branch"]
            update_gui.report_phase("building")
            builds.build_package(checkout, xdg("XDG_CACHE_HOME", ".cache") / "velora/packages", metadata, run, install=True)
        install_updated_tree(Path("/usr/bin/velora"))
        write_json(state_dir() / "last-update.json", {"previous": old, "target": status["target"], "complete": True})
        write_json(state_dir() / "update.json", {**status, "current": status["target"], "available": False, "installation_pending": False,
                   "current_version": metadata["version"], "behind": 0})
        print("Velora package updated. Restart Quickshell or log in again to load all changes.")
        return
    # Pin the fetched commit so another fetch cannot change what the user reviewed.
    with generated_files_kept():
        git("merge", "--ff-only", status["target"])
    try:
        # The update process holds the lock; the child is the same operation.
        install_updated_tree()
    except VeloraError:
        raise VeloraError("Source updated, but installation did not finish. Retry the update to finish installation. "
                          f"Previous source commit: {old}.")
    write_json(state_dir() / "last-update.json", {"previous": old, "target": status["target"], "complete": True})
    write_json(state_dir() / "update.json", update_status(fetch=False, channel=args.channel))
    print("Update installed. Restart Quickshell or log in again to load all changes.")


def doctor(args):
    """Report missing dependencies, inactive services and stale configuration links for this installation."""
    failed = False
    print("Velora diagnostics — Arch Linux")
    for problem in login_manager.system_bus_policy_errors():
        print(f"  Invalid system D-Bus configuration: {problem}")
        failed = True
    for tool in ("python3", "bash", "git", "pacman", "Hyprland", "qs", "systemctl"):
        found = shutil.which(tool)
        print(f"  {'OK' if found else 'MISSING'}  {tool}" + (f": {found}" if found else ""))
        failed |= found is None
    print("  AUR helper: " + (shutil.which("yay") or shutil.which("paru") or "not installed (use --skip-aur)"))
    features, _ = selected_features(args)
    skip_aur = args.skip_aur if args.skip_aur is not None else preferences().get("skip_aur", False)
    repo, aur = package_plan(features, skip_aur=skip_aur)
    print("  Missing official packages: " + (", ".join(repo) or "none"))
    print("  Missing AUR packages: " + (", ".join(aur) or "none"))
    runtime_errors = runtime_problems(features, skip_aur=skip_aur)
    print("  Desktop runtime: " + ("\n    " + "\n    ".join(runtime_errors) if runtime_errors else "commands and libraries available"))
    if "shell" in features:
        try:
            active_units, enabled_units = competing_network_units()
            competitors = sorted(active_units | enabled_units)
            if competitors:
                print("  Other network services: " + ", ".join(competitors)
                      + ". For Velora Wi-Fi, run 'velora deps --network-manager migrate' and reboot.")
                failed = True
        except VeloraError as error:
            print(f"  Could not inspect network services: {error}")
            failed = True
        for unit, user in (("NetworkManager.service", False), ("pipewire.socket", True),
                           ("pipewire-pulse.socket", True), ("wireplumber.service", True), ("ydotool.service", True)):
            active = service_active(unit, user=user)
            print(f"  Service {unit}: " + ("active" if active else "inactive; run velora deps or log in to the desktop"))
            failed |= not active
    fonts_missing = []
    for family in FONT_PACKAGES:
        installed = not ui_font_needs_install(family) if family in UI_FONT_HASHES else font_installed(family)
        print(f"  Font {family}: " + ("installed" if installed else "missing or damaged; run velora deps"))
        if not installed:
            fonts_missing.append(family)
    helper = shutil.which("velora-helper") or (str(native_helper_path()) if native_helper_path().is_file() else None)
    print("  Native helper: " + (helper or "not built; app shortcuts, thumbnails and other tools won't work (run velora deps)"))
    failed |= helper is None
    print("  Connection service: " + (connection_service() or "not built; Wi-Fi and Bluetooth settings won't work (run velora deps)"))
    stale = stale_links()
    moved_from = preferences().get("repository")
    if moved_from and Path(moved_from) != ROOT and not package_metadata():
        print(f"  Installed from {moved_from}, now running from {ROOT}")
    if stale:
        print(f"  Configuration links: {len(stale)} missing or pointing elsewhere, e.g. {stale[0]}; run velora relink")
    else:
        print("  Configuration links: all point to this installation")
    if failed or repo or aur or fonts_missing or stale or runtime_errors:
        raise VeloraError("Some checks need attention. Run 'velora install --dry-run' to inspect the repair plan.")


def parser():
    """Define CLI subcommands and distinguish absent options from explicit installation choices."""
    result = argparse.ArgumentParser(prog="velora", description="Velora — install, maintain and update your Arch desktop.")
    commands = result.add_subparsers(dest="command")
    for name, description in (("install", "Guided installation or repair"), ("deps", "Install missing dependencies"), ("doctor", "Check the installation without changing it")):
        sub = commands.add_parser(name, help=description)
        sub.add_argument("--with", dest="with_features", metavar="FEATURES", help="Enable opt-in components such as windows-apps")
        sub.add_argument("--without", default=None, help="Comma-separated optional features to omit")
        sub.add_argument("--dry-run", action="store_true", help="Show changes without applying them")
        aur = sub.add_mutually_exclusive_group()
        aur.add_argument("--skip-aur", dest="skip_aur", action="store_true", default=None,
                         help="Omit AUR packages (reuse the saved preference when neither AUR flag is set)")
        aur.add_argument("--with-aur", dest="skip_aur", action="store_false",
                         help="Enable AUR packages, overriding a saved --skip-aur preference")
        sub.add_argument("--skip-packages", action="store_true")
        if name != "doctor":
            sub.add_argument("--network-manager", choices=("migrate", "keep"),
                             help="Switch competing network services to NetworkManager at next boot, or keep the existing setup")
        sub.add_argument("--yes", action="store_true", help="Accept the installer plan; package managers still ask normally")
        sub.add_argument("--no-reload", action="store_true")
        sub.add_argument("--no-updates", action="store_true", help="Do not enable background update checks")
        sub.add_argument("--build-from-source", nargs="?", const="hyprland,quickshell", default=None,
                         metavar="PACKAGES", help="Build core dependencies or comma-separated package names from source")
        sub.add_argument("--no-source-builds", dest="build_from_source", action="store_const", const="",
                         help="Use repository/AUR packages instead of saved source builds")
        sub.add_argument("--rebuild", action="store_true", help="Rebuild selected source packages even when their recipes are unchanged")
        if name == "install":
            sub.add_argument("--login-theme", choices=("keep", "velora"), default=None,
                             help="Select Velora Autumn for GDM (default for new GDM setups), or keep the existing appearance")
            sub.add_argument("--login-manager", choices=login_manager.CHOICES, default=None,
                             help="Choose GDM, SDDM, an existing manager, or skip graphical login setup")
            sub.add_argument("--build-package", action="store_true", default=None,
                             help="Build Velora as an Arch package and install it automatically")
        if name == "deps":
            sub.add_argument("--add", default=None, metavar="FEATURES",
                             help="Comma-separated optional features to add to the saved selection, e.g. from the setup assistant")
    sub = commands.add_parser("windows-apps", help="Manage Windows applications and their Proton environments")
    sub.add_argument("action", choices=("enable", "disable", "setup-system", *windows.ARG_COUNTS))
    sub.add_argument("arguments", nargs=argparse.REMAINDER)
    sub = commands.add_parser("preview", help="File Preview for local files")
    sub.add_argument("paths", nargs="+")
    sub = commands.add_parser("greeter", help="Inspect or restore the system GDM theme")
    sub.add_argument("action", choices=("status", "restore"))
    sub = commands.add_parser("update", help="Check or install updates from your tracked Velora branch")
    sub.add_argument("--check", action="store_true", help="Check only; never install")
    sub.add_argument("--notify", action="store_true", help="Notify once for each new target commit")
    sub.add_argument("--json", action="store_true")
    sub.add_argument("--dry-run", action="store_true")
    sub.add_argument("--interactive", action="store_true", help="Review commits before installing")
    sub.add_argument("--gui", action="store_true", help="Install in the background with graphical authorization and progress")
    sub.add_argument("--gui-status", action="store_true", help="Read the graphical update's progress as JSON")
    sub.add_argument("--show-progress", action="store_true", help="Open Software Update when launching --gui from the application menu")
    sub.add_argument("--channel", choices=("branch", "release"), help="Check branch changes or the latest published GitHub release")
    sub = commands.add_parser("update-settings", help="Configure the GitHub update channel and automatic checks")
    sub.add_argument("--channel", choices=("branch", "release"))
    sub.add_argument("--automatic-checks", choices=("on", "off"))
    sub = commands.add_parser("package", help="Build a self-contained Velora Arch package from these sources")
    sub.add_argument("--output", type=Path, help="Directory for the .pkg.tar.zst archive")
    sub.add_argument("--install", action="store_true", help="Install the built package with pacman")
    sub.add_argument("--dry-run", action="store_true")
    sub = commands.add_parser("relink", help="Point the configuration links at this checkout again, e.g. after moving it")
    sub.add_argument("--dry-run", action="store_true", help="Show changes without applying them")
    sub.add_argument("--no-reload", action="store_true")
    commands.add_parser("status", help="Show saved installation and update state")
    sub = commands.add_parser("components", help="List available dependency components")
    sub.add_argument("--json", action="store_true", help="With whether each one is chosen and installed, for the setup assistant")
    sub = commands.add_parser("restore", help="Restore configuration files from a Velora installation backup")
    sub.add_argument("backup", nargs="?", help="Backup ID; omit to list available backups")
    sub.add_argument("--yes", action="store_true")
    return result


def record_windows_selection(enabled):
    saved = preferences()
    selected, without = set(saved.get("opt_ins", [])), set(saved.get("without", []))
    if enabled:
        selected.add("windows-apps")
        without.discard("windows-apps")
    else:
        selected.discard("windows-apps")
        without.add("windows-apps")
    write_json(state_dir() / "installation.json", dict(saved, opt_ins=sorted(selected), without=sorted(without)))


def missing_windows_packages():
    return missing_packages(windows.runtime_packages(manifest()["windows-apps"]["repo"]))


def windows_command(args):
    action = args.action
    if action not in ("status", "discover", "releases") and os.geteuid() == 0:
        raise VeloraError("Run velora windows-apps as your normal user. It requests administrator access for system packages.")
    if action in ("status", "enable", "disable", "setup-system"):
        if args.arguments:
            raise VeloraError(f"Unexpected arguments for windows-apps {action}.")
        if action == "status":
            print(json.dumps(windows.status(packages_missing=bool(missing_windows_packages())), ensure_ascii=False))
            return
        with operation_lock():
            enabled = action != "disable"
            if enabled:
                windows.setup_system(missing_windows_packages(), allow_upgrade=action == "setup-system")
            windows.activate(enabled)
            record_windows_selection(enabled)
        return
    try:
        result = windows.dispatch(action, args.arguments)
    except (OSError, ValueError) as error:
        if action in ("open", "launch") and (os.environ.get("WAYLAND_DISPLAY") or os.environ.get("DISPLAY")):
            windows.dialog("--error", windows.tr(str(error)))
        raise
    if result is not None:
        print(json.dumps(result, ensure_ascii=False))


def main(argv=None):
    """Dispatch maintenance requests and coordinate operations that share the installation lock."""
    cli = parser()
    args = cli.parse_args(argv)
    if args.command is None:
        if sys.stdin.isatty():
            args = cli.parse_args(["install"])
        else:
            cli.print_help()
            return 0
    if args.command == "windows-apps":
        windows_command(args)
        return 0
    if args.command == "preview":
        preview(args.paths)
        return 0
    if args.command == "update" and (args.gui or args.gui_status):
        if args.gui_status:
            print(json.dumps(update_gui.status()))
        else:
            if args.check or args.interactive or args.dry_run:
                raise VeloraError("Use --gui on its own to install an update from the desktop.")
            update_gui.start(ROOT / 'velora')
            if args.show_progress:
                update_gui.show_progress()
        return 0
    if args.command == "greeter":
        if args.action == "status":
            print(json.dumps(greeter.status(), indent=2))
        else:
            with operation_lock():
                run(["sudo", "python3", "-I", ROOT / "scripts/desktop/greeter.py", "restore"])
                write_json(state_dir() / "installation.json", dict(preferences(), login_theme="keep"))
        return 0
    if args.command == "components":
        if args.json:
            print(json.dumps(components_state()))
            return 0
        for name, item in manifest().items():
            print(f"{name:18} {'required' if item.get('required') else 'optional':8} {item['description']}")
        return 0
    if args.command == "status":
        print(json.dumps({"installation": preferences(), "update": read_json(state_dir() / "update.json"),
                          "update_settings": update_options(),
                          "last_update": read_json(state_dir() / "last-update.json")}, indent=2))
        return 0
    if args.command == "update-settings" and args.channel is None and args.automatic_checks is None:
        print(json.dumps(update_options()))
        return 0
    mutating = args.command in ("install", "deps", "relink", "restore", "package", "update-settings") or (args.command == "update" and not args.check)
    if mutating and not getattr(args, "dry_run", False) and os.geteuid() == 0:
        raise VeloraError("Run Velora as your normal user. It requests sudo only for system packages and services.")

    def execute():
        if args.command == "install":
            install(args)
        elif args.command == "deps":
            if args.add:
                add_features(args)
            features, _ = selected_features(args)
            if args.skip_aur is None:
                args.skip_aur = preferences().get("skip_aur", False)
            source_selection(args, features)
            preflight(args, features)
            install_dependencies(args, features)
            build_native_helper(dry=args.dry_run)
            install_fonts(dry=args.dry_run)
            verify_runtime(features, args)
            if args.network_manager is None and preferences().get("network_manager") == "keep":
                args.network_manager = "keep"
            configure_network(args)
            if not args.dry_run and (args.add or args.with_features or args.without is not None):
                windows.activate("windows-apps" in features)
                if "windows-apps" in features or "windows-apps" in (args.without or "").split(","):
                    record_windows_selection("windows-apps" in features)
        elif args.command == "doctor":
            doctor(args)
        elif args.command == "relink":
            relink(args)
        elif args.command == "update":
            update(args)
        elif args.command == "update-settings":
            configure_updates(args)
        elif args.command == "package":
            output = (args.output or xdg("XDG_CACHE_HOME", ".cache") / "velora/packages").expanduser().absolute()
            if not args.dry_run and not package_metadata():
                prepare_source_tree()
            builds.build_package(ROOT, output, {} if args.dry_run else build_metadata(), run,
                                 dry=args.dry_run, install=args.install)
        elif args.command == "restore":
            backups = state_dir() / "backups"
            if args.backup is None:
                print("Available configuration backups:")
                for backup in sorted(backups.glob("*"), reverse=True):
                    if (backup / "journal.jsonl").is_file() or pending_system_restore(backup):
                        print("  " + backup.name)
                return
            if Path(args.backup).name != args.backup:
                raise VeloraError("Pass a backup ID from 'velora restore', rather than a path.")
            if not args.yes:
                if not sys.stdin.isatty():
                    raise VeloraError("Use --yes for unattended restoration.")
                if input("Restore configuration from this backup? [y/N] ").lower() not in ("y", "yes"):
                    return
            restore_journal(backups / args.backup / "journal.jsonl")
            refresh_user_timer()

    parent_install = args.command == "install" and os.environ.get("VELORA_PARENT_OPERATION") == str(os.getppid())
    listing_backups = args.command == "restore" and args.backup is None
    with ExitStack() as locks:
        if not getattr(args, "dry_run", False) and not parent_install:
            # Checks fetch Git refs and publish update.json. Only another updater
            # or a change to its settings needs to serialize with that work.
            if args.command in ("update", "update-settings"):
                locks.enter_context(operation_lock("update.lock", "Another Velora update operation is running. Wait for it to finish."))
            if mutating and not listing_backups:
                locks.enter_context(operation_lock())
        execute()
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (VeloraError, OSError, ValueError) as error:
        print(f"\nVelora: {error}", file=sys.stderr)
        if sys.argv[1:2] in (["install"], ["deps"], ["relink"]) or len(sys.argv) == 1:
            if isinstance(error, OSError) and error.errno in (errno.ENOSPC, errno.EDQUOT):
                print("Free space on the filesystem shown above.", file=sys.stderr)
            if isinstance(error, PermissionError):
                print("Check the owner and write permission of the path shown above.", file=sys.stderr)
            print("After correcting the error, rerun the same command. Completed packages and builds can be reused.", file=sys.stderr)
        raise SystemExit(1)
    except KeyboardInterrupt:
        print("\nVelora: operation interrupted.", file=sys.stderr)
        raise SystemExit(130)
