"""Source package and user-template behavior without installing host packages."""
import io
import errno
import json
from pathlib import Path
import subprocess
from unittest.mock import patch

from test_velora import IsolatedTest, PROJECT, git, velora
from installer import builds
from installer.runtime import sync_runtime


class SourceBuildTests(IsolatedTest):
    def test_native_build_uses_disk_cache_and_releases_it_after_failure(self):
        with self.assertRaisesRegex(OSError, "build failed"):
            with builds.build_workspace("velora-package-") as tmp:
                workspace = Path(tmp)
                self.assertEqual(workspace.parent, self.base / "cache/velora/builds")
                (workspace / "partial-object").touch()
                raise OSError("build failed")
        self.assertFalse(workspace.exists())

    def test_core_source_option_excludes_binary_package_installation(self):
        args = velora.parser().parse_args(["install", "--build-from-source"])
        features, _ = velora.selected_features(args)
        selected = velora.source_selection(args, features)
        self.assertEqual(selected, ["hyprland", "quickshell"])
        with patch.object(velora, "missing_packages", side_effect=lambda packages: list(packages)):
            repo, _ = velora.package_plan(features, source_packages=selected)
        self.assertNotIn("hyprland", repo)
        self.assertNotIn("quickshell", repo)

    def test_saved_source_builds_can_be_disabled(self):
        velora.write_json(velora.state_dir() / "installation.json", {"build_from_source": ["quickshell"]})
        args = velora.parser().parse_args(["install", "--no-source-builds"])
        features, _ = velora.selected_features(args)
        self.assertEqual(velora.source_selection(args, features), [])

    def test_unknown_and_binary_only_source_packages_are_rejected(self):
        for name in ("unknown-package", "darkly-bin"):
            args = velora.parser().parse_args(["install", "--build-from-source", name])
            features, _ = velora.selected_features(args)
            with self.assertRaises(velora.VeloraError):
                velora.source_selection(args, features)

    def test_skip_aur_cannot_be_bypassed_by_source_builds(self):
        args = velora.parser().parse_args(["install", "--skip-aur", "--build-from-source", "mpvpaper"])
        features, _ = velora.selected_features(args)
        with self.assertRaisesRegex(velora.VeloraError, "conflicts"):
            velora.source_selection(args, features)

    def test_official_source_recipe_is_fetched_built_and_recorded(self):
        commands = []

        def run(command, **kwargs):
            commands.append([str(part) for part in command])
            if command[:3] == ["git", "rev-parse", "HEAD"]:
                return "recipe-revision"
            if command == ["pacman", "-Qq"]:
                return "quickshell"
            if command == ["pacman", "-Q", "quickshell"]:
                return "quickshell 0.3.0-1"
            return ""

        state = self.base / "source-state"
        builds.build_dependency("quickshell", official=True, run=run, state=state, cache=self.base / "packages")
        self.assertTrue(any(command[:5] == ["pkgctl", "repo", "clone", "--protocol", "https"] for command in commands))
        self.assertTrue(any(command[:3] == ["makepkg", "--syncdeps", "--install"] for command in commands))
        self.assertEqual(json.loads((state / "quickshell.json").read_text())["recipe"], "recipe-revision")
        commands.clear()
        builds.build_dependency("quickshell", official=True, run=run, state=state, cache=self.base / "packages")
        self.assertFalse(any(command[0] == "makepkg" for command in commands))

    def test_failed_native_build_does_not_record_success(self):
        def run(command, **kwargs):
            if command[0] == "makepkg":
                raise velora.VeloraError("build failed")
            return "revision" if command[0] == "git" else ""

        state = self.base / "source-state"
        with self.assertRaisesRegex(velora.VeloraError, "build failed"):
            builds.build_dependency("mpvpaper", official=False, run=run, state=state, cache=self.base / "packages")
        self.assertFalse((state / "mpvpaper.json").exists())

    def test_package_dry_run_creates_no_build_files(self):
        output = self.base / "packages"
        with patch.object(velora, "run") as run:
            builds.build_package(PROJECT, output, {}, run, dry=True, install=True)
            self.assertTrue(all(call.kwargs.get("dry") for call in run.call_args_list))
        self.assertFalse(output.exists())

    def test_existing_build_tools_and_missing_recipe_dependency_use_a_full_upgrade(self):
        output = self.base / "packages"
        package = output / "velora-1-1-any.pkg.tar.zst"
        commands = []
        def run(command, **kwargs):
            commands.append(command)
            if command == ["pacman-conf", "DBPath"]:
                return str(self.base / "db")
            if command == ["makepkg", "--printsrcinfo"]:
                return "pkgbase = velora\n\tdepends = python>=3.11\n\tmakedepends_x86_64 = cmake\n\tmakedepends_aarch64 = other"
            if command == ["makepkg", "--packagelist"]:
                package.touch()
                return str(package)
            return ""
        with patch.object(builds, "prepare_package"), patch.object(builds.platform, "machine", return_value="x86_64"), \
                patch.object(builds.shutil, "which", return_value="/usr/bin/makepkg"), \
                patch.object(builds, "missing_packages", return_value=["cmake"]) as missing:
            builds.build_package(PROJECT, output, {}, run)
        missing.assert_called_once_with(["base-devel", "cmake", "python>=3.11"], run)
        self.assertEqual(commands[2], ["sudo", "pacman", "-Syu", "--needed", "--", "cmake"])
        self.assertIn("--syncdeps", commands[3])

    def test_second_install_respects_an_existing_pacman_lock_in_the_configured_database(self):
        database = self.base / "custom-package-db"
        database.mkdir()
        lock = database / "db.lck"
        lock.touch()
        with (patch.object(velora.shutil, "which", return_value="/usr/bin/test-tool"),
              patch.object(velora.login_manager, "verify_system_bus_policies"),
              patch.object(velora, "run", return_value=str(database)) as run):
            with self.assertRaisesRegex(ValueError, "pacman database is locked"):
                velora.preflight(velora.parser().parse_args(["install", "--yes"]), {})
            with self.assertRaisesRegex(ValueError, "pacman database is locked"):
                builds.build_package(PROJECT, self.base / "packages", {}, run)
            self.assertTrue(all(call.args[0] == ["pacman-conf", "DBPath"] for call in run.call_args_list))
        self.assertTrue(lock.exists())
        self.assertFalse((self.base / "packages").exists())

    def test_package_snapshot_contains_sources_and_omits_runtime_settings(self):
        source = self.base / "source"
        (source / "packaging/arch").mkdir(parents=True)
        (source / "packaging/arch/PKGBUILD.in").write_text((PROJECT / "packaging/arch/PKGBUILD.in").read_text())
        private = source / "dots/.config/velora"
        private.mkdir(parents=True)
        (private / "config.json").write_text('{"private": true}')
        (private / "config.example.json").write_text('{}')
        (private / "actions").mkdir()
        (private / "actions/private").touch()
        legacy = source / "dots/.config/illogical-impulse"
        legacy.mkdir()
        (legacy / "config.json").write_text('{"old": true}')
        (source / "VERSION").write_text("0.1.0")
        (source / "LICENSE").write_text("license")
        (source / "NOTICE").write_text("notice")
        (source / "velora").write_text("#!/bin/sh\n")
        metadata = {"version": "0.1.0", "source_revision": "a" * 40, "commit_count": 1}
        build = self.base / "build"
        recipe = builds.prepare_package(source, build, metadata, velora.run)
        snapshot = build / "snapshot/velora"
        self.assertFalse((snapshot / "dots/.config/velora/config.json").exists())
        self.assertFalse((snapshot / "dots/.config/velora/actions").exists())
        self.assertFalse((snapshot / "dots/.config/illogical-impulse").exists())
        self.assertTrue((snapshot / "dots/.config/velora/config.example.json").exists())
        self.assertEqual(json.loads((snapshot / ".velora-package.json").read_text()), metadata)
        self.assertNotIn("@SHA256@", recipe.read_text())
        subprocess.run(["bash", "-n", str(recipe)], check=True)

    def test_packaged_source_rejects_symlinks_outside_the_project(self):
        source = self.base / "source"
        source.mkdir()
        outside = self.base / "private"
        outside.write_text("private data")
        (source / "link").symlink_to(outside)
        with self.assertRaisesRegex(ValueError, "outside the project"):
            builds.copy_source(source / "link", self.base / "copy", source)

    def test_snapshot_preserves_a_relocated_directory_while_old_paths_are_in_the_index(self):
        source = self.base / "source"
        original = source / "dots-extra"
        original.mkdir(parents=True)
        (original / "example").write_text("optional config")
        git(source, "init")
        git(source, "add", "dots-extra")
        destination = source / "resources/optional-configs"
        destination.parent.mkdir()
        original.rename(destination)
        original.symlink_to(destination.relative_to(source), target_is_directory=True)
        recipe = source / "packaging/arch/PKGBUILD.in"
        recipe.parent.mkdir(parents=True)
        recipe.write_text("@VERSION@ @SHA256@")

        build = self.base / "build"
        builds.prepare_package(source, build, {"version": "1", "source_revision": "a" * 40}, velora.run)
        snapshot = build / "snapshot/velora"
        self.assertEqual((snapshot / "dots-extra").readlink(), Path("resources/optional-configs"))
        self.assertEqual((snapshot / "dots-extra/example").read_text(), "optional config")


class RuntimeTemplateTests(IsolatedTest):
    def setUp(self):
        super().setUp()
        self.source = self.base / "source"
        self.file = self.source / "dots/.config/example/config"
        self.file.parent.mkdir(parents=True)
        self.file.write_text("original")
        (self.source / "home").mkdir()
        self.runtime = self.base / "runtime"

    def test_package_refresh_updates_unedited_templates(self):
        sync_runtime(self.source, self.runtime)
        self.file.write_text("updated upstream")
        self.assertEqual(sync_runtime(self.source, self.runtime), [])
        self.assertEqual((self.runtime / self.file.relative_to(self.source)).read_text(), "updated upstream")

    def test_short_write_preserves_the_previous_template_and_allows_retry(self):
        from installer import runtime
        sync_runtime(self.source, self.runtime)
        relative = self.file.relative_to(self.source)
        target = self.runtime / relative
        self.file.write_text("updated upstream")

        def partial_copy(source, destination, **kwargs):
            Path(destination).write_text("upd")
            raise OSError(errno.ENOSPC, "disk full")

        with patch.object(runtime.shutil, "copy2", side_effect=partial_copy), self.assertRaises(OSError):
            sync_runtime(self.source, self.runtime)
        self.assertEqual(target.read_text(), "original")
        self.assertEqual(sync_runtime(self.source, self.runtime), [])
        self.assertEqual(target.read_text(), "updated upstream")

        target.write_text("local edits")
        self.file.write_text("next version")
        self.assertEqual(sync_runtime(self.source, self.runtime), [relative.as_posix()])
        self.file.write_text("another version")
        with patch.object(runtime.shutil, "copy2", side_effect=partial_copy), self.assertRaises(OSError):
            sync_runtime(self.source, self.runtime)
        self.assertEqual(target.read_text(), "local edits")
        self.assertEqual((self.runtime / ".incoming" / relative).read_text(), "next version")

    def test_template_can_change_between_a_file_and_a_dangling_symlink(self):
        sync_runtime(self.source, self.runtime)
        target = self.runtime / self.file.relative_to(self.source)
        self.file.unlink()
        self.file.symlink_to("elsewhere")
        self.assertEqual(sync_runtime(self.source, self.runtime), [])
        self.assertEqual(target.readlink(), Path("elsewhere"))
        self.file.unlink()
        self.file.write_text("regular file")
        self.assertEqual(sync_runtime(self.source, self.runtime), [])
        self.assertFalse(target.is_symlink())
        self.assertEqual(target.read_text(), "regular file")

    def test_local_edits_survive_with_incoming_conflict_copy(self):
        sync_runtime(self.source, self.runtime)
        target = self.runtime / self.file.relative_to(self.source)
        target.write_text("local change")
        self.file.write_text("upstream change")
        conflicts = sync_runtime(self.source, self.runtime)
        self.assertEqual(conflicts, ["dots/.config/example/config"])
        self.assertEqual(target.read_text(), "local change")
        self.assertEqual((self.runtime / ".incoming/dots/.config/example/config").read_text(), "upstream change")

    def test_deleted_upstream_templates_are_removed_only_if_unedited(self):
        other = self.file.parent / "local"
        other.write_text("original")
        sync_runtime(self.source, self.runtime)
        local = self.runtime / other.relative_to(self.source)
        local.write_text("local change")
        self.file.unlink()
        other.unlink()
        sync_runtime(self.source, self.runtime)
        self.assertFalse((self.runtime / "dots/.config/example/config").exists())
        self.assertEqual(local.read_text(), "local change")

    def test_package_refresh_retains_legacy_settings_listed_by_an_old_package(self):
        old = Path("dots/.config/illogical-impulse")
        (self.source / old / "actions").mkdir(parents=True)
        names = ("config.json", "actions/translate", "config.example.json")
        for name in names:
            (self.source / old / name).write_text(name)
        sync_runtime(self.source, self.runtime)
        for name in names:
            (self.source / old / name).unlink()
        new = self.source / "dots/.config/velora/config.example.json"
        new.parent.mkdir()
        new.write_text("{}")
        self.assertEqual(sync_runtime(self.source, self.runtime), [])
        for name in ("config.json", "actions/translate"):
            self.assertEqual((self.runtime / old / name).read_text(), name)
        self.assertFalse((self.runtime / old / "config.example.json").exists())
        self.assertTrue((self.runtime / new.relative_to(self.source)).is_file())

    def test_external_runtime_directory_link_is_not_written_through(self):
        target = self.runtime / "dots/.config"
        target.mkdir(parents=True)
        external = self.base / "external"
        external.mkdir()
        (target / "example").symlink_to(external)
        with self.assertRaisesRegex(ValueError, "outside the runtime"):
            sync_runtime(self.source, self.runtime)
        self.assertFalse((external / "config").exists())


class GitHubReleaseTests(IsolatedTest):
    def test_no_published_release_is_reported_explicitly(self):
        error = velora.HTTPError("https://api.github.com/", 404, "Not found", {}, None)
        with patch.object(velora, "urlopen", side_effect=error):
            with self.assertRaisesRegex(velora.VeloraError, "No published GitHub release"):
                velora.latest_release("https://github.com/FortyXD/Velora.git")

    def test_release_lookup_uses_the_canonical_repository_and_tag(self):
        data = io.BytesIO(json.dumps({"tag_name": "v0.2.0", "html_url": "https://github.com/FortyXD/Velora/releases/tag/v0.2.0"}).encode())
        with patch.object(velora, "urlopen", return_value=data) as open_url:
            release = velora.latest_release("https://github.com/FortyXD/Velora.git")
        self.assertEqual(open_url.call_args.args[0].full_url, "https://api.github.com/repos/FortyXD/Velora/releases/latest")
        self.assertEqual(release["version"], "v0.2.0")

    def test_release_preferences_are_shared_with_the_cli(self):
        args = velora.parser().parse_args(["update-settings", "--channel", "release"])
        velora.configure_updates(args)
        self.assertEqual(velora.update_options()["channel"], "release")

    def test_automatic_checks_create_the_timer_for_an_uninstalled_checkout(self):
        units = Path(velora.xdg("XDG_CONFIG_HOME", ".config")) / "systemd/user"
        args = velora.parser().parse_args(["update-settings", "--automatic-checks", "on"])
        with patch.object(velora, "run") as run:
            velora.configure_updates(args)
        self.assertIn("update --check --notify", (units / "velora-update.service").read_text())
        self.assertTrue((units / "velora-update.timer").exists())
        self.assertEqual(run.call_args.args[0], ["systemctl", "--user", "enable", "--now", "velora-update.timer"])
        self.assertTrue(velora.update_options()["automatic_checks"])

    def test_turning_off_checks_without_a_timer_only_saves_the_choice(self):
        args = velora.parser().parse_args(["update-settings", "--automatic-checks", "off"])
        with patch.object(velora, "run") as run:
            velora.configure_updates(args)
        run.assert_not_called()
        self.assertFalse(velora.update_options()["automatic_checks"])

    def test_failed_timer_configuration_does_not_save_a_successful_setting(self):
        service = Path(velora.xdg("XDG_CONFIG_HOME", ".config")) / "systemd/user/velora-update.service"
        service.parent.mkdir(parents=True)
        service.write_text("fixture")
        args = velora.parser().parse_args(["update-settings", "--automatic-checks", "off"])
        with patch.object(velora, "run", side_effect=velora.VeloraError("no user manager")):
            with self.assertRaises(velora.VeloraError):
                velora.configure_updates(args)
        self.assertTrue(velora.update_options()["automatic_checks"])

    def test_package_updates_do_not_offer_an_older_release(self):
        packaged = {"version": "0.2.0", "source_revision": "a" * 40,
                    "source_repository": "https://github.com/FortyXD/Velora.git", "source_branch": "main"}
        with patch.object(velora, "package_metadata", return_value=packaged), \
             patch.object(velora, "latest_release", return_value={"version": "v0.1.0", "url": ""}), \
             patch.object(velora, "run", return_value="b" * 40 + "\trefs/tags/v0.1.0"), \
             patch.object(velora, "compare_package_revision", return_value=(4, 0)):
            status = velora.update_status(channel="release")
        self.assertFalse(status["available"])
        self.assertEqual(status["ahead"], 4)
