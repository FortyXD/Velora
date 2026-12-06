"""Opt-in, shell shortcuts, import ownership and launch arguments under private XDG roots."""
import hashlib
import importlib.util
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile
import unittest
from unittest.mock import patch

from test_velora import IsolatedTest, velora

windows = velora.windows
catalog = windows.catalog
desktop = windows.desktop


class WindowsTests(IsolatedTest):
    def setUp(self):
        super().setUp()
        self.env = patch.dict(os.environ, {"XDG_DATA_DIRS": str(self.base / "system"), "XDG_CURRENT_DESKTOP": "Hyprland",
                                           "DISPLAY": ":test", "WINEPREFIX": str(self.base / "wine")})
        self.env.start()
        self.addCleanup(self.env.stop)
        self.runner = self.base / "bin/umu-run"
        self.runner.parent.mkdir()
        self.runner.write_text("""#!/usr/bin/python3
import json, os, sys
from pathlib import Path
prefix = Path(os.environ["WINEPREFIX"])
(prefix / "drive_c/windows").mkdir(parents=True, exist_ok=True)
with Path(os.environ["CALLS"]).open("a") as out:
    print(json.dumps([sys.argv[1:], str(prefix), os.environ.get("PROTONPATH"), os.getcwd()]), file=out)
if any("setup" in arg.lower() for arg in sys.argv[1:]) and sys.argv[1] != "start.exe":
    start = prefix / "drive_c/ProgramData/Microsoft/Windows/Start Menu/Programs"
    start.mkdir(parents=True, exist_ok=True)
    (start / "Program.lnk").write_bytes(b"fixture")
    (start / "Uninstall.lnk").write_bytes(b"fixture")
""")
        self.runner.chmod(0o755)
        self.calls = self.base / "calls"
        env = patch.dict(os.environ, {"PATH": str(self.runner.parent) + ":" + os.defpath, "CALLS": str(self.calls)})
        env.start()
        self.addCleanup(env.stop)

    def test_opt_in_and_update_from_legacy_checkout_or_package(self):
        self.assertNotIn("windows-apps", velora.selected_features(velora.parser().parse_args(["install"]))[0])
        velora.write_json(velora.state_dir() / "installation.json", {"without": ["toolbox"]})
        args = velora.parser().parse_args(["install", "--without", "toolbox"])
        self.assertNotIn("windows-apps", velora.selected_features(args)[0])
        args = velora.parser().parse_args(["install", "--with", "windows-apps"])
        features, without = velora.selected_features(args)
        self.assertIn("windows-apps", features)
        child = velora.parser().parse_args(velora.install_command("velora", args, without)[1:])
        self.assertIn("windows-apps", velora.selected_features(child)[0])
        velora.record_windows_selection(True)
        self.assertIn("windows-apps", velora.selected_features(velora.parser().parse_args(["doctor"]))[0])
        velora.record_windows_selection(False)
        self.assertNotIn("windows-apps", velora.selected_features(velora.parser().parse_args(["deps"]))[0])
        self.assertIn("toolbox", velora.preferences()["without"])
        with self.assertRaises(velora.VeloraError):
            velora.selected_features(velora.parser().parse_args(["install", "--with", "windows-apps", "--without", "windows-apps"]))

    def test_system_setup_authorizes_stock_multilib_and_update_together(self):
        config = self.base / "pacman.conf"
        original = "#[multilib-testing]\n#Include = /etc/pacman.d/mirrorlist\n#[multilib]\n#Include = /etc/pacman.d/mirrorlist\n"
        config.write_text(original)
        recorder = self.base / "packages"
        stubs = {"pacman-conf": "echo core", "pacman": "exit 0",
                 "record-pacman": 'printf "%s\\n" "$@" > "$RECORDER"'}
        for name, script in stubs.items():
            stub = self.runner.parent / name
            stub.write_text("#!/bin/sh\n" + script + "\n")
            stub.chmod(0o755)
        auth = self.runner.parent / "pkexec"
        auth.write_text("""#!/usr/bin/python3
import os, shutil, sys
from pathlib import Path
assert sys.argv[1] == "--disable-internal-agent"
assert not sys.stdin.isatty()
if os.environ.get("DENY"):
    sys.exit(126)
args = sys.argv[2:]
args[args.index("/usr/bin/pacman")] = shutil.which("record-pacman")
with Path(os.environ["RECORDER"] + ".auth").open("a") as out:
    print("authorized", file=out)
os.execv(args[0], args)
""")
        auth.chmod(0o755)
        with patch.object(windows, "PACMAN_CONFIG", config), patch.dict(os.environ, {"RECORDER": str(recorder)}), \
                patch.object(windows.sys.stdin, "isatty", return_value=False):
            with self.assertRaisesRegex(ValueError, "multilib"):
                windows.setup_system(["umu-launcher"], allow_upgrade=False)
            with patch.dict(os.environ, {"DENY": "1"}), self.assertRaisesRegex(ValueError, "authorization"):
                windows.setup_system(["umu-launcher"])
            self.assertEqual(config.read_text(), original)
            self.assertFalse(recorder.exists())
            windows.setup_system(["umu-launcher"])
            self.assertEqual(recorder.with_suffix(".auth").read_text().splitlines(), ["authorized"])
            self.assertEqual(config.read_text(), original.replace("#[multilib]\n#Include", "[multilib]\nInclude"))
            self.assertEqual(recorder.read_text().splitlines(), ["-Syu", "--needed", "--noconfirm", "--", "umu-launcher"])
            custom = "#[multilib]\n#Include = /private/list\n"
            config.write_text(custom)
            self.assertFalse(windows.repository_setup(packages_missing=True).upgrade)
            with self.assertRaisesRegex(ValueError, "multilib"):
                windows.setup_system(["umu-launcher"])
            windows.setup_system([])
            self.assertEqual(config.read_text(), custom)
            self.assertEqual(recorder.with_suffix(".auth").read_text().splitlines(), ["authorized"])

    def test_background_update_check_allows_setup_but_installations_exclude_each_other(self):
        # All dependencies are installed. Even a stale setup-system click should
        # prepare this user's prefix without inspecting the sync DB or authorizing pacman.
        for name in ("pacman", "pacman-conf"):
            stub = self.runner.parent / name
            stub.write_text("#!/bin/sh\nexit 1\n")
            stub.chmod(0o755)

        def checking(args):
            self.assertTrue(args.check)
            with self.assertRaisesRegex(velora.VeloraError, "update operation"):
                velora.main(["update"])
            velora.main(["windows-apps", "setup-system"])

        with patch.object(velora, "missing_windows_packages", return_value=[]), \
                patch.object(windows, "install_packages") as install, patch.object(velora, "update", checking):
            velora.main(["update", "--check"])
            velora.main(["windows-apps", "enable"])
            install.assert_not_called()
        self.assertTrue(windows.read_state()["enabled"])
        self.assertEqual(len(self.calls.read_text().splitlines()), 1)
        with velora.operation_lock(), self.assertRaisesRegex(velora.VeloraError, "Another Velora operation"):
            velora.main(["windows-apps", "disable"])
        self.assertTrue(windows.read_state()["enabled"])
        velora.main(["windows-apps", "disable"])
        self.assertFalse(windows.read_state()["enabled"])

    def test_terminal_authorizes_only_the_package_command(self):
        with patch.object(windows.sys.stdin, "isatty", return_value=True), \
                patch.object(windows.subprocess, "run", return_value=subprocess.CompletedProcess([], 0)) as run:
            windows.install_packages(["umu-launcher"])
        self.assertEqual(run.call_args.args[0], ["sudo", "--", "/usr/bin/pacman", "-S", "--needed", "--noconfirm", "--", "umu-launcher"])
        with patch.object(os, "geteuid", return_value=0), self.assertRaisesRegex(velora.VeloraError, "normal user"):
            velora.main(["windows-apps", "enable"])
        self.assertFalse(velora.state_dir().exists())

    def test_partial_runtime_then_retry_and_mime_ownership(self):
        mime = Path(os.environ["XDG_CONFIG_HOME"]) / "mimeapps.list"
        mime.parent.mkdir()
        mime.write_text("[Default Applications]\napplication/x-msi=old.desktop;\ntext/plain=keep.desktop;")
        with patch.object(windows, "run_proton", side_effect=ValueError("offline")), self.assertRaises(ValueError):
            windows.activate(True)
        self.assertFalse(windows.read_state()["enabled"])
        windows.activate(True)
        self.assertIn("application/x-msi=" + desktop.HANDLER + ";old.desktop;", mime.read_text())
        self.assertIn("text/plain=keep.desktop;\n", mime.read_text())
        mime.write_text(mime.read_text().replace("application/x-msi=" + desktop.HANDLER, "application/x-msi=new.desktop"))
        windows.activate(True)
        self.assertIn("application/x-msi=new.desktop;", mime.read_text())
        windows.activate(False)
        self.assertNotIn(desktop.HANDLER, mime.read_text())
        self.assertIn("application/x-msi=new.desktop;", mime.read_text())
        mime.write_text("[Default Applications]")
        windows.activate(True)
        self.assertIn("\napplication/vnd.ms-msi=" + desktop.HANDLER + ";\n", mime.read_text())

    @unittest.skipUnless(shutil.which("xdg-mime"), "needs xdg-utils")
    def test_generic_xdg_finds_the_installed_windows_handler(self):
        with tempfile.TemporaryDirectory(prefix="velora-xdg-") as folder, \
                patch.dict(os.environ, XDG_CONFIG_HOME=folder):
            helper = Path(folder) / "quickshell/ii/scripts/helper"
            helper.parent.mkdir(parents=True)
            helper.symlink_to(velora.ROOT / "dots/.config/quickshell/ii/scripts/helper")
            windows.activate(True)
            for mime in desktop.MIMES:
                self.assertEqual(subprocess.check_output(["xdg-mime", "query", "default", mime], text=True).strip(),
                                 desktop.HANDLER, mime)

    def test_portable_entry_arguments_location_and_purge(self):
        windows.activate(True)
        source = self.base / "Тест $50 % Программа.exe"
        source.touch()
        key = windows.add_portable(source)
        self.assertEqual(key, windows.add_portable(source))
        file = catalog.data_home() / "applications" / f"org.velora.Windows.{key}.desktop"
        if shutil.which("desktop-file-validate"):
            subprocess.run(["desktop-file-validate", str(file), str(file.with_name(desktop.HANDLER))], check=True)
        self.assertNotIn(str(source), file.read_text().split("Exec=")[1].splitlines()[0])
        runner = self.base / "custom build"
        runner.mkdir()
        for name in ("proton", "toolmanifest.vdf"):
            (runner / name).touch()
        windows.configure(key, "runner", str(runner))
        windows.configure(key, "arguments", '"two words" "100%"')
        self.assertIn(str(runner), windows.status()["builds"])
        windows.open_file(source)
        args, prefix, selected, cwd = json.loads(self.calls.read_text().splitlines()[-1])
        self.assertEqual((args, selected, cwd), ([str(source), "two words", "100%"], str(runner), str(source.parent)))
        windows.dispatch("winetricks", [key, "corefonts vcrun2022"])
        self.assertEqual(json.loads(self.calls.read_text().splitlines()[-1])[:3], [["winetricks", "corefonts", "vcrun2022"], prefix, str(runner)])
        moved = source.rename(self.base / "Moved.exe")
        with patch.object(windows, "dialog", return_value=str(moved)):
            windows.launch(key)
        self.assertEqual(windows.read_state()["apps"][key]["target"], str(moved))
        windows.activate(False)
        self.assertFalse(file.exists())
        self.assertTrue(Path(prefix).exists())
        windows.activate(True)
        self.assertTrue(file.is_file())
        with patch.object(windows.shutil, "rmtree", side_effect=OSError("interrupted")), self.assertRaises(OSError):
            windows.remove(key, True)
        self.assertFalse(file.exists())
        with self.assertRaisesRegex(ValueError, "Finish deleting"):
            windows.launch(key)
        windows.remove(key, True)
        self.assertFalse(Path(prefix).exists())
        self.assertTrue(moved.is_file())

    def test_exe_and_msi_publish_program_not_installer(self):
        windows.activate(True)
        for ext in (".exe", ".msi"):
            path = self.base / ("Тест setup" + ext)
            path.touch()
            with patch.object(windows, "dialog", return_value="install"):
                windows.open_file(path)
            windows.install(path)
        apps = list(windows.read_state()["apps"].values())
        self.assertEqual([app["name"] for app in apps], ["Program", "Program"])
        self.assertNotEqual(apps[0]["group"], apps[1]["group"])
        for app in apps:
            windows.launch(app["id"])
            self.assertEqual(json.loads(self.calls.read_text().splitlines()[-1])[0], ["start.exe", "/unix", app["target"]])
        calls = [json.loads(line)[0] for line in self.calls.read_text().splitlines()]
        self.assertTrue(any(c[:2] == ["msiexec.exe", "/i"] and c[2].startswith("Z:") for c in calls))
        one = self.base / "one.exe"
        one.touch()
        with patch.object(windows, "dialog", return_value="once"):
            windows.open_file(one)
        self.assertEqual(len(windows.read_state()["apps"]), 2)

    def test_independent_runners_for_shortcuts_from_one_installer(self):
        windows.activate(True)
        setup = self.base / "setup.exe"
        setup.touch()
        windows.install(setup)
        first = next(iter(windows.read_state()["apps"].values()))
        second = Path(first["target"]).with_name("Second.lnk")
        second.touch()
        windows.install(setup)
        key = next(a["id"] for a in windows.read_state()["apps"].values() if a["name"] == "Second")
        builds = []
        for name in ("UMU-Proton-10", "GE-Proton11"):
            build = self.base / name
            build.mkdir()
            for filename in ("proton", "toolmanifest.vdf"):
                (build / filename).touch()
            builds.append(str(build))
        # Libraries saved before per-application choice used a group-wide override.
        with windows.edit() as state:
            state["runners"] = {first["group"]: builds[0]}
            for app in state["apps"].values():
                app.pop("runner", None)
        windows.configure(key, "runner", builds[1])
        windows.install(setup)
        windows.launch(first["id"])
        windows.launch(key)
        calls = [json.loads(line) for line in self.calls.read_text().splitlines()[-2:]]
        self.assertEqual([call[2] for call in calls], builds)
        self.assertEqual(calls[0][1], calls[1][1])
        with windows.launch_session(first["group"], builds[0]):
            with windows.launch_session(first["group"], builds[0]):
                with self.assertRaisesRegex(ValueError, "in use"):
                    windows.launch(key)
        windows.configure(key, "runner", "")
        windows.launch(key)
        self.assertIsNone(json.loads(self.calls.read_text().splitlines()[-1])[2])
        self.assertEqual({a["runner"] for a in windows.status()["apps"]}, {"", builds[0]})

    def test_release_install_before_opt_in_verifies_and_publishes_atomically(self):
        native = catalog.data_home() / "Steam"
        flatpak = Path.home() / ".var/app/com.valvesoftware.Steam/data/Steam"
        for root in (native, flatpak):
            (root / "steamapps").mkdir(parents=True)
        out = io.BytesIO()
        with tarfile.open(fileobj=out, mode="w:gz") as archive:
            for filename in ("toolmanifest.vdf", "proton"):
                archive.addfile(tarfile.TarInfo("GE-Proton10/" + filename), io.BytesIO())
        data = out.getvalue()
        tag = "GE-Proton10"
        filename = tag + "-x86_64.tar.gz"
        archive = dict(name=filename, size=len(data), digest="sha256:" + hashlib.sha256(data).hexdigest())
        release = dict(tag_name=tag, assets=[archive, dict(name=tag + "-aarch64.tar.gz")])
        with patch.object(windows.releases, "upstream", return_value=[release]):
            batch = windows.dispatch("releases", ["ge"])
        self.assertIsNone(batch["nextPage"])
        with patch.object(windows.releases, "upstream", return_value=[release] * 30) as request:
            self.assertEqual(windows.dispatch("releases", ["ge", "2"])["nextPage"], 3)
            self.assertIn("page=2", request.call_args.args[1])
        target = Path(batch["versions"][0]["path"])
        self.assertEqual(target.parent, flatpak / "compatibilitytools.d")
        with patch.object(windows.releases, "upstream", return_value=release):
            with patch.object(windows.releases, "urlopen", return_value=io.BytesIO(b"bad")), self.assertRaises(ValueError):
                windows.dispatch("download", ["ge", tag])
            self.assertFalse(target.exists())
            with patch.object(windows.releases, "urlopen", return_value=io.BytesIO(data)) as get:
                windows.dispatch("download", ["ge", tag])
                windows.dispatch("download", ["ge", tag])
                self.assertIn(filename, get.call_args.args[0])
                self.assertEqual(get.call_count, 1)
        self.assertTrue((native / "compatibilitytools.d" / target.name).samefile(target))
        old_tag = "UMU-Proton-9"
        name = old_tag + ".tar.gz"
        old = dict(tag_name=old_tag, assets=[dict(name=name, size=len(data)), dict(name=old_tag + ".sha512sum")])
        checksum = f"{hashlib.sha512(data).hexdigest()}  {name}\n".encode()
        with patch.object(windows.releases, "upstream", return_value=old), \
                patch.object(windows.releases, "urlopen", side_effect=[io.BytesIO(checksum), io.BytesIO(data)]):
            windows.dispatch("download", ["umu", old_tag])
        self.assertIn(str(target), windows.dispatch("status", [])["builds"])
        windows.dispatch("configure", ["default", "runner", str(target)])
        self.assertFalse(windows.read_state()["enabled"])
        self.assertEqual(windows.read_state()["runner"], str(target))

    def test_existing_umu_and_legacy_downloads_are_recognized_in_release_lists(self):
        tag = "UMU-Proton-11.0-2e"
        older = "GE-Proton10-5"
        for folder, source, release_tag in (
            (catalog.data_home() / "Steam/compatibilitytools.d" / (tag + "-x86_64"), "umu", tag),
            (catalog.data_home() / "velora/windows-apps/builds" / older, "ge", older),
        ):
            folder.mkdir(parents=True)
            for name in ("toolmanifest.vdf", "proton"):
                (folder / name).touch()
            release = dict(tag_name=release_tag, assets=[dict(name=release_tag + "-x86_64.tar.gz", size=5,
                                                               digest="sha256:" + "0" * 64)])
            with patch.object(windows.releases, "upstream", return_value=[release]) as api:
                listing = windows.dispatch("releases", [source])
                self.assertEqual(listing["versions"][0]["path"], str(folder))
                windows.dispatch("download", [source, release_tag])
                api.assert_called_once()

    def test_wine_and_steam_import_reuses_existing_desktop_files(self):
        windows.activate(True)
        prefix = Path(os.environ["WINEPREFIX"])
        relative = Path("ProgramData/Microsoft/Windows/Start Menu/Programs/Editor.lnk")
        target = prefix / "drive_c" / relative
        target.parent.mkdir(parents=True)
        target.write_bytes(b"lnk")
        folder = catalog.data_home() / "applications"
        wine = folder / "existing-wine.desktop"
        winpath = 'C:' + chr(92) + str(relative).replace('/', chr(92))
        wine.write_text('[Desktop Entry]\nName=Wine Editor\nType=Application\nExec=env "WINEPREFIX=' + str(prefix)
                        + '" wine "' + winpath.replace(chr(92), chr(92)*4) + '"\n')
        steam = folder / "existing-steam.desktop"
        steam.write_text("[Desktop Entry]\nName=Steam game\nType=Application\nExec=steam steam://rungameid/1234\n")
        game = dict(id=catalog.identity("steam", "1234"), name="Game", kind="steam", client="steam", appid="1234")
        with patch.object(catalog, "steam_apps", return_value=[game]):
            candidates = catalog.discover()
            self.assertEqual({a["desktop"] for a in candidates}, {str(steam), str(wine)})
            for app in candidates:
                for _ in range(2):
                    windows.dispatch("import", [app["id"]])
                with patch.object(windows, "execute") as launch:
                    windows.launch(app["id"])
                    launch.assert_called_once_with(["gio", "launch", app["desktop"]], app["id"])
                if app["kind"] == "wine":
                    windows.configure(app["id"], "runner", "auto")
                    windows.dispatch("import", [app["id"]])
                    entry = folder / f"org.velora.Windows.{app['id']}.desktop"
                    self.assertIn("Wine Editor (Proton)", entry.read_text())
                    windows.launch(app["id"])
                    args, used_prefix, runner, _ = json.loads(self.calls.read_text().splitlines()[-1])
                    self.assertEqual((args, used_prefix, runner), (["start.exe", "/unix", str(target)], str(prefix), None))
                    windows.configure(app["id"], "runner", "")
                    self.assertFalse(entry.exists())
                windows.remove(app["id"], False)
        self.assertTrue(steam.is_file() and wine.is_file() and target.is_file())
        self.assertFalse(list(folder.glob("org.velora.Windows.*.desktop")))

    @unittest.skipUnless(importlib.util.find_spec("vdf"), "needs the windows-apps python-vdf package")
    def test_native_and_flatpak_steam_libraries(self):
        import vdf
        for client, root in (("steam", catalog.data_home() / "Steam"),
                             ("flatpak", Path.home() / ".var/app/com.valvesoftware.Steam/data/Steam")):
            library = self.base / (client + " games")
            info = root / "steamapps/libraryfolders.vdf"
            info.parent.mkdir(parents=True)
            info.write_text(vdf.dumps({"libraryfolders": {"0": {"path": str(library)}}}, pretty=True))
            steamapps = library / "steamapps"
            appid = "121" if client == "steam" else "124"
            (steamapps / "common/Game").mkdir(parents=True)
            (steamapps / f"compatdata/{appid}/pfx/drive_c").mkdir(parents=True)
            for number, name in [(appid, "Game"), ("777", "Native game")]:
                (steamapps / f"appmanifest_{number}.acf").write_text(vdf.dumps({
                    "AppState": {"appid": number, "name": name, "installdir": "Game"}
                }, pretty=True))
        self.assertEqual({(a["appid"], a["client"]) for a in catalog.steam_apps()},
                         {("121", "steam"), ("124", "flatpak")})
