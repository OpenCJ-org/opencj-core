import argparse
import importlib.util
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("dev", Path(__file__).resolve().parents[1] / "dev.py")
dev = importlib.util.module_from_spec(spec)
spec.loader.exec_module(dev)


class SetupTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.here = self.root / "dev-tools"
        self.here.mkdir()
        (self.root / ".gitmodules").write_text('[submodule "cod4x-server"]\n')
        for name in dev.COMPONENTS:
            (self.root / name).mkdir()
        self.game = self.root / "game files"
        (self.game / "main").mkdir(parents=True)
        (self.game / "zone").mkdir()
        self.mod = self.root / "compiled assets"
        self.mod.mkdir()
        self.args = argparse.Namespace(
            game_dir=str(self.game),
            mod_dir=str(self.mod),
            map="mp_killhouse",
            port=28961,
            bind_ip="127.0.0.1",
        )
        for patcher in (
            patch.object(dev, "HERE", self.here),
            patch.object(dev.os, "getuid", return_value=1000, create=True),
            patch.object(dev.os, "getgid", return_value=1000, create=True),
        ):
            patcher.start()
            self.addCleanup(patcher.stop)

    def test_initializes_only_cod4_and_preserves_configuration(self):
        with patch.object(dev, "run") as run:
            dev.initialize(self.args)
        run.assert_called_once_with(
            "git", "-C", str(self.root), "submodule", "update", "--init", "--", "cod4x-server"
        )
        env = (self.here / ".env").read_text()
        config_path = self.here / "local/runtime/mods/opencj/opencj-dev.cfg"
        config = config_path.read_text()
        password = next(
            line.split("=", 1)[1].strip("'")
            for line in env.splitlines()
            if line.startswith("DB_PASSWORD=")
        )
        self.assertIn(f'set db_pass "{password}"', config)
        self.assertIn('set db_base "openCJ_cod"', config)
        self.assertIn('set opencj_server_id "opencj-dev"', config)
        self.assertIn('set opencj_server_address "127.0.0.1:28961"', config)
        self.assertIn("SERVER_PORT='28961'", env)
        self.assertFalse((self.game / "mods").exists())
        with self.assertRaisesRegex(ValueError, "Already initialized"):
            dev.initialize(self.args)
        self.assertEqual(config_path.read_text(), config)
        self.assertEqual((self.here / ".env").read_text(), env)

    def test_windows_initialization_does_not_require_posix_identity(self):
        with patch.object(dev.sys, "platform", "win32"), patch.object(
            dev.os, "getuid", side_effect=AttributeError("Windows")
        ), patch.object(dev.os, "getgid", side_effect=AttributeError("Windows")), patch.object(
            dev, "run"
        ):
            dev.initialize(self.args)
        environment = (self.here / ".env").read_text()
        self.assertIn("DEV_UID='0'", environment)
        self.assertIn("COMPOSE_FILE='compose.yaml|compose.windows.yaml'", environment)
        self.assertIn("COMPOSE_PATH_SEPARATOR='|'", environment)

    def test_custom_project_persists_an_independent_volume(self):
        with patch.dict(dev.os.environ, {"COMPOSE_PROJECT_NAME": "test-second"}, clear=True):
            with patch.object(dev, "run"):
                dev.initialize(self.args)
        environment = (self.here / ".env").read_text()
        self.assertIn("COMPOSE_PROJECT_NAME='test-second'", environment)
        self.assertIn("DATABASE_VOLUME='test-second_database'", environment)

    def test_advertised_address_overrides_bind_ip_and_uses_external_port(self):
        self.args.bind_ip = "0.0.0.0"
        self.args.server_address = "dev.example.org"
        self.args.server_country = "nl"
        self.args.port = 31234
        with patch.object(dev, "run"), patch.object(dev.server_browser.socket, "socket") as socket:
            dev.initialize(self.args)
        socket.assert_not_called()
        config = (self.here / "local/runtime/mods/opencj/opencj-dev.cfg").read_text()
        self.assertIn('set opencj_server_address "dev.example.org:31234"', config)
        self.assertIn('set opencj_server_location "NL"', config)

    def test_long_project_names_get_distinct_database_sized_ids(self):
        ids = []
        for suffix in ("one", "two"):
            project = "development-project-with-a-long-name-" + suffix
            with patch.dict(dev.os.environ, {"COMPOSE_PROJECT_NAME": project}, clear=True):
                with patch.object(dev, "run"):
                    dev.initialize(self.args)
            config_path = self.here / "local/runtime/mods/opencj/opencj-dev.cfg"
            line = next(line for line in config_path.read_text().splitlines()
                        if line.startswith("set opencj_server_id "))
            server_id = line.split('"')[1]
            self.assertEqual(len(server_id), 32)
            ids.append(server_id)
            config_path.unlink()
            (self.here / ".env").unlink()
        self.assertNotEqual(*ids)

    def test_bad_advertised_address_fails_before_initialization(self):
        self.args.server_address = 'host"; quit'
        with patch.object(dev, "run") as run:
            with self.assertRaisesRegex(ValueError, "hostname"):
                dev.initialize(self.args)
        run.assert_not_called()
        self.assertFalse((self.here / ".env").exists())

    def test_explicit_player_usermaps_are_referenced_without_copying(self):
        maps = self.root / "player maps"
        (maps / "mp_example").mkdir(parents=True)
        fastfile = maps / "mp_example/mp_example.ff"
        fastfile.write_bytes(b"player map")
        self.args.usermaps_dir = str(maps)
        with patch.object(dev, "run"):
            dev.initialize(self.args)
        environment = (self.here / ".env").read_text()
        self.assertIn("USERMAPS_DIR='" + maps.as_posix() + "'", environment)
        self.assertEqual(fastfile.read_bytes(), b"player map")
        self.assertFalse((self.here / "local/usermaps").exists())

    def test_existing_engine_work_is_preserved(self):
        engine = self.root / "cod4x-server"
        engine.mkdir()
        (engine / ".git").write_text("gitdir: ../.git/modules/cod4x-server\n")
        pending = engine / "pending.cpp"
        pending.write_text("uncommitted engine work\n")
        with patch.object(dev.subprocess, "check_output", return_value=str(engine)), patch.object(
            dev, "run"
        ) as run:
            dev.initialize(self.args)
            run.assert_not_called()
        self.assertEqual(pending.read_text(), "uncommitted engine work\n")

    def test_nonempty_engine_without_git_is_preserved(self):
        engine = self.root / "cod4x-server"
        engine.mkdir()
        (engine / "keep.txt").write_text("local work")
        with patch.object(dev, "run") as run:
            with self.assertRaisesRegex(ValueError, "not empty"):
                dev.initialize(self.args)
            run.assert_not_called()
        self.assertEqual((engine / "keep.txt").read_text(), "local work")
        self.assertFalse((self.here / ".env").exists())

    def test_missing_component_is_not_replaced_by_a_clone(self):
        (self.root / "server-gsc").rmdir()
        with patch.object(dev, "run") as run:
            with self.assertRaisesRegex(ValueError, "Missing core component"):
                dev.initialize(self.args)
            run.assert_not_called()
        self.assertFalse((self.here / ".env").exists())

    def test_invalid_paths_fail_before_submodule_initialization(self):
        self.args.game_dir = str(self.root / "missing")
        with patch.object(dev, "run") as run:
            with self.assertRaisesRegex(ValueError, "Required directory"):
                dev.initialize(self.args)
            run.assert_not_called()

    def test_component_copy_without_core_metadata_is_refused(self):
        (self.root / ".gitmodules").unlink()
        with patch.object(dev, "run") as run:
            with self.assertRaisesRegex(ValueError, "complete opencj-core"):
                dev.initialize(self.args)
            run.assert_not_called()


if __name__ == "__main__":
    unittest.main()
