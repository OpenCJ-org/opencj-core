import argparse
import importlib.util
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import Mock
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "dev-tools"))
sys.path.insert(0, str(ROOT / "dev-tools/scripts"))
import development_download as download
import development_host as host

spec = importlib.util.spec_from_file_location("development_assets", ROOT / "dev-tools/setup/development_assets.py")
assets = importlib.util.module_from_spec(spec)
spec.loader.exec_module(assets)
spec = importlib.util.spec_from_file_location("guided_setup", ROOT / "dev-tools/scripts/setup-dev.py")
setup = importlib.util.module_from_spec(spec)
spec.loader.exec_module(setup)


class GuidedDevelopmentTests(unittest.TestCase):
    def test_existing_docker_does_not_install_or_change_services(self):
        with patch.object(host, "docker_ready", return_value=True), patch.object(
            host, "install_linux_docker"
        ) as install:
            host.ensure_docker(Path("/unused"))
        install.assert_not_called()

    def test_unsupported_linux_refuses_before_any_administration(self):
        with patch.object(host, "require_terminal"), patch.object(
            host.platform, "freedesktop_os_release", return_value={"ID": "other"}
        ), patch.object(host.subprocess, "run") as run:
            with self.assertRaisesRegex(ValueError, "Ubuntu 24.04"):
                host.install_linux_docker()
        run.assert_not_called()

    def test_missing_wsl_installs_prerequisite_and_requires_resume(self):
        replies = [subprocess.CompletedProcess([], 1), subprocess.CompletedProcess([], 0)]
        with patch.object(host, "require_terminal"), patch.object(
            host.subprocess, "run", side_effect=replies
        ) as run, patch.object(host, "download_archive") as fetch:
            with self.assertRaisesRegex(RuntimeError, "Restart Windows"):
                host.install_windows_docker(Path("/unused"))
        self.assertIn("--no-distribution", run.call_args_list[-1].args[0][-1])
        fetch.assert_not_called()

    def test_docker_installer_record_has_a_published_checksum(self):
        records = json.loads((ROOT / "dev-tools/setup/development-sources.json").read_text())
        desktop = records["docker-desktop"]
        self.assertRegex(desktop["sha256"], r"^[a-f0-9]{64}$")
        self.assertTrue(desktop["url"].startswith("https://desktop.docker.com/"))
        self.assertTrue(desktop["checksum_source"].startswith("https://desktop.docker.com/"))

    def test_steam_container_has_no_checkout_or_credential_mount(self):
        command = download.helper_command(
            "tools", "owned-steam", Path("/output"), "owned-download", "owner", None
        )
        mounts = [command[index + 1] for index, value in enumerate(command) if value == "--mount"]
        self.assertEqual(len(mounts), 5)
        self.assertTrue(all("/workspace" not in mount and ".env" not in mount for mount in mounts))
        self.assertIn("--read-only", command)
        self.assertEqual(command[command.index("--log-driver") + 1], "none")
        self.assertIn("-it", command)
        self.assertNotIn("--privileged", command)

    def test_existing_game_is_mounted_read_only_without_terminal(self):
        with patch.object(Path, "stat", return_value=Mock(st_gid=123)):
            command = download.helper_command(
                "tools", "owned-steam", Path("/output"), "owned-download", "owner", Path("/game files")
            )
        self.assertIn("123", command)
        self.assertIn("type=bind,source=/game files,target=/source,readonly", command)
        self.assertNotIn("-it", command)

    def test_noninteractive_download_fails_before_creating_resources(self):
        with patch.object(download.sys.stdin, "isatty", return_value=False), patch.object(
            download.dev, "run"
        ) as run:
            with self.assertRaisesRegex(ValueError, "interactive terminal"):
                download.acquire_game()
        run.assert_not_called()

    def test_zero_exit_does_not_substitute_for_completed_steam_download(self):
        with tempfile.TemporaryDirectory() as temporary:
            with self.assertRaisesRegex(RuntimeError, "Steam did not install"):
                assets.validate_steam_download(Path(temporary))

    def test_login_cache_is_removed_when_steamcmd_fails(self):
        with tempfile.TemporaryDirectory() as temporary:
            work = Path(temporary)
            def extract(archive, home):
                (home / "linux32").mkdir()
                for name in ("steamcmd.sh", "linux32/steamcmd", "linux32/steamerrorreporter"):
                    (home / name).touch()
                (home / "loginusers.vdf").write_text("synthetic token")
            process = Mock()
            process.poll.return_value = 1
            process.returncode = 1
            with patch.object(assets, "extract_archive", side_effect=extract), patch(
                "builtins.input", return_value="fixture_user"
            ), patch.object(assets.subprocess, "Popen", return_value=process) as launch:
                with self.assertRaisesRegex(RuntimeError, "SteamCMD failed"):
                    assets.run_steamcmd(work, work / "archive")
            self.assertFalse((work / "home").exists())
            self.assertTrue((work / "download").exists())
            arguments = launch.call_args.args[0]
            self.assertEqual(arguments[arguments.index("+login") + 1], "fixture_user")
            self.assertNotIn("synthetic token", repr(launch.call_args))

    def test_publication_keeps_game_support_and_notices_but_excludes_login_and_executables(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source = root / "source"
            (source / "main").mkdir(parents=True)
            (source / "main/iw_00.iwd").write_bytes(b"synthetic IWD")
            (source / "zone/english").mkdir(parents=True)
            for name in ("common_mp", "localized_common_mp", "mp_killhouse"):
                (source / "zone/english" / (name + ".ff")).write_bytes(b"synthetic fastfile")
            (source / "steam.exe").write_text("do not publish")
            (source / "loginusers.vdf").write_text("do not publish")
            (source / "usermaps/mp_example").mkdir(parents=True)
            (source / "usermaps/mp_example/mp_example.ff").write_text("mount instead of copying")
            support = root / "support"
            for name in (*assets.SUPPORT_FILES, "readme.txt"):
                path = support / assets.SUPPORT_PREFIX / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text("synthetic support")
            target = root / "game"
            assets.publish_game(source, target, support, {"source": "synthetic"})
            self.assertEqual((target / "main/iw_00.iwd").read_bytes(), b"synthetic IWD")
            self.assertTrue((target / "steamclient.so").is_file())
            self.assertTrue((target / "licenses/cod4x-support-readme.txt").is_file())
            self.assertTrue((target / ".opencj-development-assets").is_file())
            self.assertFalse((target / "steam.exe").exists())
            self.assertFalse((target / "loginusers.vdf").exists())
            self.assertFalse((target / "usermaps/mp_example").exists())

    def test_foreign_asset_output_is_preserved_without_download(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            target = root / "game"
            target.mkdir()
            (target / "keep").write_text("owned elsewhere")
            with patch.object(assets, "dependency_archive") as fetch:
                with self.assertRaisesRegex(RuntimeError, "not owned"):
                    assets.prepare(root / "work", target)
            fetch.assert_not_called()
            self.assertEqual((target / "keep").read_text(), "owned elsewhere")

    def test_interactive_setup_defaults_to_steam_and_saves_no_login_fields(self):
        with tempfile.TemporaryDirectory() as temporary:
            here = Path(temporary)
            mod = here / "mod"
            mod.mkdir()
            (mod / "mod.ff").touch()
            (mod / "mod.iwd").touch()
            arguments = argparse.Namespace(game_dir=None, mod_dir=None, download_game=False)
            with patch.object(setup.dev, "HERE", here), patch.object(
                setup.sys.stdin, "isatty", return_value=True
            ), patch("builtins.input", side_effect=["", str(mod), ""]) as prompt:
                result = setup.collect_inputs(arguments)
            self.assertTrue(result.download_game)
            self.assertIsNone(result.game_dir)
            self.assertEqual(prompt.call_count, 3)
            saved = json.loads((here / "local/development-setup.json").read_text())
            self.assertEqual(set(saved), {"game_dir", "mod_dir", "download_game", "usermaps_dir", "server_address", "server_country"})

    def test_existing_game_prompt_finds_its_compiled_opencj_mod(self):
        with tempfile.TemporaryDirectory() as temporary:
            here = Path(temporary)
            game = here / "game files"
            (game / "main").mkdir(parents=True)
            (game / "zone").mkdir()
            (game / "usermaps").mkdir()
            mod = game / "mods/opencj"
            mod.mkdir(parents=True)
            (mod / "mod.ff").touch()
            (mod / "mod.iwd").touch()
            arguments = argparse.Namespace(game_dir=None, mod_dir=None, download_game=False)
            with patch.object(setup.dev, "HERE", here), patch.object(
                setup.sys.stdin, "isatty", return_value=True
            ), patch("builtins.input", side_effect=["n", str(game)]) as prompt:
                result = setup.collect_inputs(arguments)
            self.assertFalse(result.download_game)
            self.assertEqual(result.mod_dir, str(mod))
            self.assertEqual(result.usermaps_dir, str(game / "usermaps"))
            self.assertEqual(prompt.call_count, 2)

    def test_saved_choices_resume_without_reprompting(self):
        with tempfile.TemporaryDirectory() as temporary:
            here = Path(temporary)
            (here / "local").mkdir()
            mod = here / "mod"
            mod.mkdir()
            (mod / "mod.ff").touch()
            (mod / "mod.iwd").touch()
            (here / "local/development-setup.json").write_text(json.dumps({
                "download_game": True, "game_dir": None, "mod_dir": str(mod),
                "server_address": "dev.example.org",
            }))
            arguments = argparse.Namespace(game_dir=None, mod_dir=None, download_game=False)
            with patch.object(setup.dev, "HERE", here), patch("builtins.input") as prompt:
                result = setup.collect_inputs(arguments)
            prompt.assert_not_called()
            self.assertTrue(result.download_game)
            self.assertEqual(result.mod_dir, str(mod))
            self.assertEqual(result.server_address, "dev.example.org")


if __name__ == "__main__":
    unittest.main()
