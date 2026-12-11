"""Offline checks for installing development client builds without unloading the mod."""

import hashlib
import importlib.util
from pathlib import Path
import tempfile
import unittest
from unittest import mock

SOURCE = Path(__file__).resolve().parents[1] / "scripts/dev_client_assets.py"
SPEC = importlib.util.spec_from_file_location("dev_client_assets", SOURCE)
installer = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(installer)


class ClientInstallTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        root = Path(self.directory.name)
        self.build = root / "build"
        self.build.mkdir()
        self.mod_ff = self.build / "mod.ff"
        self.mod_ff.write_bytes(b"new fastfile")
        self.iwd = self.build / "z_opencj.iwd"
        self.iwd.write_bytes(b"new archive")
        self.mod_folder = root / "mods/opencj_dev"
        self.mod_folder.mkdir(parents=True)
        (self.mod_folder / "mod.ff").write_bytes(b"old fastfile")
        (self.mod_folder / "z_opencj.iwd").write_bytes(b"old archive")
        (self.mod_folder / "opencj_menu.iwd").write_bytes(b"menu archive")
        self.expected_name = "z_opencj_" + hashlib.sha256(b"new archive").hexdigest()[:8] + ".iwd"

    def test_build_iwd_gets_a_content_name_and_replaces_older_ones(self):
        result = installer.install_client(self.mod_ff, self.iwd, self.mod_folder)

        self.assertEqual(result, {"iwd": self.expected_name, "stillOpen": []})
        self.assertEqual(
            sorted(path.name for path in self.mod_folder.iterdir()),
            sorted(["mod.ff", "mod.ff.previous", "opencj_menu.iwd", self.expected_name]),
        )
        self.assertEqual((self.mod_folder / self.expected_name).read_bytes(), b"new archive")
        self.assertEqual((self.mod_folder / "mod.ff").read_bytes(), b"new fastfile")
        self.assertEqual((self.mod_folder / "mod.ff.previous").read_bytes(), b"old fastfile")

    def test_iwd_the_game_holds_open_is_kept_and_reported(self):
        locked_iwd = self.mod_folder / "z_opencj.iwd"
        original_unlink = Path.unlink

        def unlink_unless_locked(path, *args, **kwargs):
            if path == locked_iwd:
                raise PermissionError("in use by the game")
            return original_unlink(path, *args, **kwargs)

        with mock.patch.object(Path, "unlink", unlink_unless_locked):
            result = installer.install_client(self.mod_ff, self.iwd, self.mod_folder)

        self.assertEqual(result["stillOpen"], ["z_opencj.iwd"])
        self.assertTrue(locked_iwd.exists())
        self.assertEqual((self.mod_folder / self.expected_name).read_bytes(), b"new archive")

    def test_older_build_iwd_is_removed_on_the_next_install(self):
        older = self.mod_folder / "z_opencj_0123abcd.iwd"
        older.write_bytes(b"older build")

        installer.install_client(self.mod_ff, self.iwd, self.mod_folder)

        self.assertFalse(older.exists())
        self.assertTrue((self.mod_folder / "opencj_menu.iwd").exists())

    def test_repeating_an_install_keeps_one_build_iwd(self):
        installer.install_client(self.mod_ff, self.iwd, self.mod_folder)
        installer.install_client(self.mod_ff, self.iwd, self.mod_folder)

        build_iwds = [path.name for path in self.mod_folder.glob("z_opencj*.iwd")]
        self.assertEqual(build_iwds, [self.expected_name])
        self.assertFalse(list(self.mod_folder.glob("*.next")))

    def test_missing_build_output_changes_nothing(self):
        before = sorted(path.name for path in self.mod_folder.iterdir())

        with self.assertRaisesRegex(ValueError, "Missing build output"):
            installer.install_client(self.build / "absent.ff", self.iwd, self.mod_folder)

        self.assertEqual(sorted(path.name for path in self.mod_folder.iterdir()), before)

    def test_locked_fastfile_fails_without_leaving_a_temporary_copy(self):
        with mock.patch.object(installer.os, "replace", side_effect=[None, PermissionError("in use")]):
            with self.assertRaisesRegex(RuntimeError, "holds mod.ff open"):
                installer.install_client(self.mod_ff, self.iwd, self.mod_folder)

        self.assertFalse((self.mod_folder / "mod.ff.next").exists())
        self.assertEqual((self.mod_folder / "mod.ff").read_bytes(), b"old fastfile")


class ServerMapQueryTests(unittest.TestCase):
    def test_unanswered_status_query_reads_as_server_down(self):
        with mock.patch.object(installer.socket, "socket") as socket_factory:
            socket_factory.return_value.recv.side_effect = OSError("timed out")

            self.assertIsNone(installer.server_map(("127.0.0.1", 28960)))


if __name__ == "__main__":
    unittest.main()
