"""Development deployments: checks before the server stops, the switch, restoring
on failure, the record, rollback and pruning. Temporary Git repositories and a
fake server; no Docker, database or game server."""

import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time
import unittest
from unittest import mock

SOURCE = Path(__file__).resolve().parents[1] / "scripts/dev_deploy.py"
SPEC = importlib.util.spec_from_file_location("dev_deploy", SOURCE)
dev_deploy = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(dev_deploy)


def git(repository, *arguments):
    identity = ["-c", "user.name=test", "-c", "user.email=test@invalid"]
    return subprocess.run(
        ["git", "-C", str(repository), *identity, *arguments],
        check=True,
        capture_output=True,
        text=True,
    ).stdout.strip()


def commit(repository, name, text):
    path = Path(repository) / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    git(repository, "add", name)
    git(repository, "commit", "-q", "-m", name + ": " + text)
    return git(repository, "rev-parse", "HEAD")


class FakeServer:
    """Stands in for DockerServer; start fails while fail_starts > 0."""

    def __init__(self, map_name="mp_test"):
        self.map_name = map_name
        self.events = []
        self.fail_starts = 0
        self.database_container = "fake-db"

    def current_map(self):
        return self.map_name

    def stop(self):
        self.events.append("stop")

    def start(self, map_name):
        self.events.append("start " + str(map_name))
        if self.fail_starts > 0:
            self.fail_starts -= 1
            raise RuntimeError("the server did not start")
        return map_name

    def apply_migrations(self, integration):
        self.events.append("migrate")


class DeploymentFixture(unittest.TestCase):
    """A core repository with main, an integration branch with an engine checkout,
    and a development environment whose scripts come from a legacy release."""

    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        root = Path(self.directory.name)
        self.core = root / "core"
        self.core.mkdir()
        git(self.core, "init", "-q", "-b", "main")
        for tree in dev_deploy.SCRIPT_TREES:
            commit(self.core, "server-gsc/" + tree + "/main.gsc", "main")
        self.main_commit = git(self.core, "rev-parse", "HEAD")
        git(self.core, "checkout", "-q", "-b", "feature")
        self.feature_commit = commit(self.core, "server-gsc/opencj/feature.gsc", "feature")
        engine = self.core / "cod4x-server"
        engine.mkdir()
        git(engine, "init", "-q", "-b", "opencj")
        commit(engine, "src/engine.c", "opencj")
        (engine / "bin").mkdir()
        self.engine_build = engine / "bin/cod4x18_dedrun"
        self.engine_build.write_bytes(b"new engine")
        future = time.time() + 60
        os.utime(self.engine_build, (future, future))

        self.environment = root / "environment"
        self.runtime = self.environment / dev_deploy.RUNTIME_RELATIVE_PATH
        mod = self.runtime / "mods/opencj"
        mod.mkdir(parents=True)
        engine_path = self.environment / dev_deploy.ENGINE_RELATIVE_PATH
        engine_path.parent.mkdir(parents=True)
        engine_path.write_bytes(b"old engine")
        legacy = self.environment / "dev-tools/local/old-session/release"
        for tree in dev_deploy.SCRIPT_TREES:
            (legacy / "server-gsc" / tree).mkdir(parents=True)
            legacy_target = "/workspace/dev-tools/local/old-session/release/server-gsc/" + tree
            (mod / tree).symlink_to(legacy_target)
        self.legacy = legacy
        self.set_deployed(self.main_commit)
        self.migrations = mock.patch.object(dev_deploy, "migration_status", return_value=([], None))
        self.migrations.start()
        self.addCleanup(self.migrations.stop)

    def set_deployed(self, commit_id):
        (self.legacy / "REVISION").write_text(commit_id + "\n")

    def preflight(self, **overrides):
        options = {
            "core_base": "main",
            "engine_base": "opencj",
            "allow_drop": False,
            "database_container": "fake-db",
        }
        options.update(overrides)
        return dev_deploy.preflight(self.core, self.environment, **options)

    def engine_now(self):
        return (self.environment / dev_deploy.ENGINE_RELATIVE_PATH).read_bytes()


class PreflightTests(DeploymentFixture):
    def test_a_legacy_release_is_read_from_its_links_and_revision(self):
        record = dev_deploy.read_record(self.environment)
        self.assertEqual(record["coreCommit"], self.main_commit)
        self.assertEqual(Path(record["release"]), self.legacy)

    def test_an_integration_on_top_of_main_and_the_deployment_passes(self):
        plan = self.preflight()
        self.assertEqual(plan["coreCommit"], self.feature_commit)
        self.assertEqual(plan["dropped"], [])

    def test_missing_base_branches_are_both_named(self):
        git(self.core, "checkout", "-q", "main")
        commit(self.core, "server-gsc/opencj/later.gsc", "later main")
        git(self.core, "checkout", "-q", "feature")
        engine = self.core / "cod4x-server"
        git(engine, "checkout", "-q", "-b", "other", "HEAD")
        git(engine, "checkout", "-q", "opencj")
        commit(engine, "src/later.c", "later opencj")
        git(engine, "checkout", "-q", "other")
        with self.assertRaises(dev_deploy.DeployError) as refused:
            self.preflight()
        self.assertIn("lacks main", str(refused.exception))
        self.assertIn("engine lacks opencj", str(refused.exception))

    def test_deployed_commits_the_integration_lacks_are_listed_and_refused(self):
        git(self.core, "checkout", "-q", "-b", "other-session", "main")
        other = commit(self.core, "server-gsc/opencj/other.gsc", "other session's work")
        git(self.core, "checkout", "-q", "feature")
        self.set_deployed(other)
        with self.assertRaises(dev_deploy.DeployError) as refused:
            self.preflight()
        self.assertIn("other session's work", str(refused.exception))
        self.assertEqual(len(self.preflight(allow_drop=True)["dropped"]), 1)

    def test_uncommitted_changes_and_a_stale_engine_are_refused(self):
        (self.core / "server-gsc/opencj/feature.gsc").write_text("edited")
        past = time.time() - 3600
        os.utime(self.engine_build, (past, past))
        with self.assertRaises(dev_deploy.DeployError) as refused:
            self.preflight()
        self.assertIn("uncommitted changes", str(refused.exception))
        self.assertIn("older than the integration's last commit", str(refused.exception))

    def test_a_refused_migration_history_is_reported(self):
        with mock.patch.object(dev_deploy, "migration_status",
                               return_value=(None, "migration history refused: differs")):
            with self.assertRaisesRegex(dev_deploy.DeployError, "migration history refused"):
                self.preflight()


class SwitchTests(DeploymentFixture):
    def deploy(self, server):
        return dev_deploy.deploy(self.environment, server, self.preflight(), "test deployment")

    def test_deploy_switches_links_and_engine_and_records_the_previous_state(self):
        server = FakeServer()
        record = self.deploy(server)
        self.assertEqual(server.events, ["stop", "start mp_test"])
        self.assertEqual(self.engine_now(), b"new engine")
        release = self.runtime / "releases" / self.feature_commit
        for tree in dev_deploy.SCRIPT_TREES:
            target = os.readlink(self.runtime / "mods/opencj" / tree)
            expected = dev_deploy.container_path(self.environment, release / "server-gsc" / tree)
            self.assertEqual(target, expected)
        self.assertTrue((release / "server-gsc/opencj/feature.gsc").is_file())
        stored = json.loads((self.runtime / dev_deploy.RECORD_NAME).read_text())
        self.assertEqual(stored["coreCommit"], self.feature_commit)
        self.assertEqual(stored["note"], "test deployment")
        self.assertEqual(stored["previous"]["coreCommit"], self.main_commit)
        self.assertEqual(Path(stored["previous"]["engineFile"]).read_bytes(), b"old engine")
        self.assertNotIn("previous", stored["previous"])
        self.assertEqual(record["migrationsApplied"], [])

    def test_a_failed_start_puts_the_previous_engine_and_links_back(self):
        links_before = dev_deploy.read_links(self.runtime)
        server = FakeServer()
        server.fail_starts = 1
        with self.assertRaisesRegex(dev_deploy.DeployError, "previous state was restored"):
            self.deploy(server)
        self.assertEqual(server.events, ["stop", "start mp_test", "start mp_test"])
        self.assertEqual(self.engine_now(), b"old engine")
        self.assertEqual(dev_deploy.read_links(self.runtime), links_before)
        self.assertFalse((self.runtime / dev_deploy.RECORD_NAME).exists())

    def test_pending_migrations_run_after_the_stop(self):
        server = FakeServer()
        with mock.patch.object(dev_deploy, "migration_status", return_value=([43], None)):
            plan = self.preflight()
        dev_deploy.deploy(self.environment, server, plan, "with a migration")
        self.assertEqual(server.events, ["stop", "migrate", "start mp_test"])

    def test_rollback_restores_the_previous_deployment(self):
        links_before = dev_deploy.read_links(self.runtime)
        self.deploy(FakeServer())
        record = dev_deploy.rollback(self.environment, FakeServer())
        self.assertEqual(self.engine_now(), b"old engine")
        self.assertEqual(dev_deploy.read_links(self.runtime), links_before)
        self.assertEqual(record["coreCommit"], self.main_commit)
        self.assertEqual(record["rolledBackFrom"], self.feature_commit)
        with self.assertRaisesRegex(dev_deploy.DeployError, "no previous deployment"):
            dev_deploy.rollback(self.environment, FakeServer())

    def test_releases_that_no_record_names_are_removed(self):
        self.deploy(FakeServer())
        first_release = self.runtime / "releases" / self.feature_commit
        second = commit(self.core, "server-gsc/opencj/second.gsc", "second")
        future = time.time() + 120
        os.utime(self.engine_build, (future, future))
        self.deploy(FakeServer())
        third = commit(self.core, "server-gsc/opencj/third.gsc", "third")
        os.utime(self.engine_build, (future + 60, future + 60))
        record = self.deploy(FakeServer())
        self.assertFalse(first_release.exists())
        self.assertTrue((self.runtime / "releases" / second).is_dir())
        self.assertTrue((self.runtime / "releases" / third).is_dir())
        self.assertIn(self.feature_commit, record["pruned"])


if __name__ == "__main__":
    unittest.main()
