import argparse
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import call
from unittest.mock import patch

SCRIPT = Path(__file__).resolve().parents[1] / "scripts/setup-dev.py"
spec = importlib.util.spec_from_file_location("development_setup", SCRIPT)
setup = importlib.util.module_from_spec(spec)
spec.loader.exec_module(setup)
dev = setup.dev


class DevelopmentSetupTests(unittest.TestCase):
    def test_restart_starts_database_and_checks_schema_before_server(self):
        with patch.object(dev, "compose") as compose:
            dev.start_server(restart=True)
        self.assertEqual(compose.call_args_list, [
            call("up", "-d", "--wait", "--wait-timeout", "330", "db"),
            call("run", "--rm", "--no-deps", "-T", "database-tools", "--check"),
            call("up", "-d", "--wait", "--force-recreate", "server"),
        ])

    def test_failed_schema_check_prevents_server_start(self):
        with patch.object(dev, "compose", side_effect=[None, ValueError("schema")]) as compose:
            with self.assertRaisesRegex(ValueError, "schema"):
                dev.start_server()
        self.assertEqual(compose.call_count, 2)

    def test_new_setup_refuses_resources_without_their_configuration(self):
        for replies in (["container-id", ""], ["", "existing-volume"]):
            with self.subTest(replies=replies):
                with patch.object(dev, "development_identity", return_value=("dev-test", "dev-test_db")):
                    with patch.object(setup.subprocess, "check_output", side_effect=replies):
                        with self.assertRaisesRegex(ValueError, "already exists"):
                            setup.check_new_target()

    def test_old_compose_fails_before_contacting_the_daemon(self):
        with patch.object(setup.sys, "platform", "linux"), patch.object(
            setup.shutil, "which", return_value="/tool"
        ), patch.object(setup.subprocess, "check_output", return_value="2.19.0") as query:
            with self.assertRaisesRegex(ValueError, "2.20"):
                setup.check_prerequisites()
        self.assertEqual(query.call_count, 1)

    def test_existing_unowned_volume_is_only_verified(self):
        configuration = {
            "name": "test-dev",
            "volumes": {"database": {"name": "test-dev_database"}},
            "services": {"build": {"volumes": [{"source": "/checkout"}]}},
        }
        replies = ["test-dev_database\n", json.dumps([{"Labels": {}}])]
        with patch.object(setup.subprocess, "check_output", side_effect=replies), patch.object(
            dev, "run"
        ) as run:
            self.assertFalse(setup.prepare_volume(configuration))
        run.assert_not_called()

    def test_missing_volume_is_labeled_for_this_checkout_and_project(self):
        configuration = {
            "name": "test-dev",
            "volumes": {"database": {"name": "test-dev_database"}},
            "services": {"build": {"volumes": [{"source": "/checkout"}]}},
        }
        with patch.object(setup.subprocess, "check_output", return_value=""), patch.object(
            dev, "run"
        ) as run:
            self.assertTrue(setup.prepare_volume(configuration))
        run.assert_called_once_with(
            "docker", "volume", "create", "--label",
            setup.VOLUME_OWNER_LABEL + "=test-dev:/checkout", "test-dev_database",
        )

    def test_stock_windows_game_is_accepted_without_linux_libraries(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / "main").mkdir()
            (root / "zone").mkdir()
            (root / "mod.ff").touch()
            (root / "mod.iwd").touch()
            (root / "zone/english").mkdir()
            (root / "zone/english/mp_killhouse.ff").touch()
            setup.validate_assets(root, root, "mp_killhouse")

    def test_stopped_database_is_stopped_again_after_setup_failure(self):
        self.assert_database_state_restored(was_running=False)

    def test_running_database_is_left_running_after_setup_failure(self):
        self.assert_database_state_restored(was_running=True)

    def assert_database_state_restored(self, *, was_running):
        with tempfile.TemporaryDirectory() as temporary:
            here = Path(temporary) / "dev-tools"
            here.mkdir()
            (here / ".env").write_text("existing private config")
            binary = here.parent / "cod4x-server/bin/cod4x18_dedrun"
            binary.parent.mkdir(parents=True)
            binary.touch()
            configuration = {
                "services": {"server": {
                    "volumes": [
                        {"target": "/game", "source": "/game"},
                        {"target": "/mod-assets", "source": "/mod"},
                    ],
                    "environment": {"START_MAP": "mp_killhouse"},
                }},
            }
            def execute_compose(*arguments):
                if "--initialize-if-empty" in arguments:
                    raise ValueError("partial schema")
            with patch.object(dev, "HERE", here), patch.object(
                setup, "check_prerequisites"
            ), patch.object(setup, "validate_assets"), patch.object(
                dev, "compose_configuration", return_value=configuration
            ), patch.object(setup, "prepare_volume", return_value=True), patch.object(
                setup.subprocess, "check_output", return_value="db-id" if was_running else ""
            ), patch.object(dev, "compose", side_effect=execute_compose) as compose:
                with self.assertRaisesRegex(ValueError, "partial schema"):
                    setup.setup(argparse.Namespace())
            stop = call("stop", "db")
            if was_running:
                self.assertNotIn(stop, compose.call_args_list)
            else:
                self.assertEqual(compose.call_args_list[-1], stop)
            self.assertEqual((here / ".env").read_text(), "existing private config")


if __name__ == "__main__":
    unittest.main()
