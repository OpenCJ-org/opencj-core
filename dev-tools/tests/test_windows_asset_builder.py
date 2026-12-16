"""Offline checks for private client-build validation and owned shader resources."""

import contextlib
import hashlib
import importlib.util
import io
import json
from pathlib import Path
import struct
import subprocess
import tempfile
import types
import unittest
from unittest import mock
import zipfile

SOURCE = Path(__file__).resolve().parents[2] / "client-mod/source/build_client_assets_windows.py"
SPEC = importlib.util.spec_from_file_location("windows_asset_builder", SOURCE)
builder = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(builder)


class ShaderLookupTests(unittest.TestCase):
    def test_registration_preserves_vertex_records_and_is_repeatable(self):
        vertex_record = struct.pack("<II", 0x12345678, 0xFEDC)
        existing_pixel = struct.pack("<II", 0x20, 0x99)
        original = struct.pack("<I", 1) + vertex_record + struct.pack("<I", 1) + existing_pixel

        updated, file_id = builder.register_shader_name(original, "a")

        # A one-byte name hashes to its ASCII code; the file ID reverses and complements it.
        self.assertEqual(file_id, 0x9EFFFFFF)
        expected = (
            struct.pack("<I", 1)
            + vertex_record
            + struct.pack("<I", 2)
            + existing_pixel
            + struct.pack("<II", 0x61, 0x9EFFFFFF)
        )
        self.assertEqual(updated, expected)
        self.assertEqual(builder.register_shader_name(updated, "a"), (updated, file_id))

    def test_invalid_lookup_is_rejected(self):
        fixtures = {
            "truncated header": b"\x00",
            "truncated vertex records": struct.pack("<II", 1, 0),
            "truncated pixel records": struct.pack("<II", 0, 1),
            "unsorted pixel hashes": (
                struct.pack("<II", 0, 2) + struct.pack("<IIII", 2, 20, 1, 10)
            ),
            "conflicting file identifier": (
                struct.pack("<II", 0, 1) + struct.pack("<II", 0x61, 0x1234)
            ),
        }
        for description, table in fixtures.items():
            with self.subTest(description=description), self.assertRaises(ValueError):
                builder.register_shader_name(table, "a")


class ShaderOwnershipTests(unittest.TestCase):
    def make_compiler(self, status):
        compiler = builder.ShaderCompiler.__new__(builder.ShaderCompiler)

        def compile_function(*arguments):
            arguments[-2]._obj.value = 101
            arguments[-1]._obj.value = 102
            return status

        compiler.compile_function = compile_function
        return compiler

    def test_failed_compile_releases_both_outputs(self):
        compiler = self.make_compiler(-1)
        released = []
        with tempfile.TemporaryDirectory() as directory:
            with (
                mock.patch.object(builder, "read_blob", return_value=b"synthetic compiler error"),
                mock.patch.object(
                    builder, "release_blob", side_effect=lambda blob: released.append(blob.value)
                ),
            ):
                with self.assertRaisesRegex(RuntimeError, "synthetic compiler error"):
                    compiler.compile(b"invalid", "ps_2_0", Path(directory) / "compiler.log")
        self.assertEqual(released, [101, 102])

    def test_log_failure_still_releases_both_outputs(self):
        compiler = self.make_compiler(0)
        released = []
        with tempfile.TemporaryDirectory() as directory:
            with (
                mock.patch.object(builder, "read_blob", return_value=b""),
                mock.patch.object(
                    builder, "release_blob", side_effect=lambda blob: released.append(blob.value)
                ),
            ):
                with self.assertRaises(OSError):
                    compiler.compile(b"source", "ps_2_0", Path(directory))
        self.assertEqual(released, [101, 102])

    def test_second_profile_failure_preserves_lookup_and_bytecode(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            paths = builder.BuildPaths(root / "task", root / "install", root / "game")
            paths.evidence.mkdir(parents=True)
            paths.shader_source.parent.mkdir()
            paths.shader_source.write_bytes(b"synthetic shader")
            shader_folder = paths.raw / "shader_bin"
            shader_folder.mkdir(parents=True)
            lookup = shader_folder / "shader_names"
            lookup.write_bytes(struct.pack("<II", 0, 0))
            _, file_id = builder.shader_identifier(builder.SHADER_NAME)
            bytecode_path = shader_folder / f"ps_2_0_{file_id:08x}"
            bytecode_path.write_bytes(b"previous bytecode")
            before = {path.name: path.read_bytes() for path in shader_folder.iterdir()}
            compiler = mock.Mock()
            compiler.compile.side_effect = [
                struct.pack("<I", 0xFFFF0200),
                RuntimeError("SM3 failed"),
            ]
            with mock.patch.object(builder, "ShaderCompiler", return_value=compiler):
                with self.assertRaisesRegex(RuntimeError, "SM3 failed"):
                    builder.compile_shaders(paths)
            after = {path.name: path.read_bytes() for path in shader_folder.iterdir()}
            self.assertEqual(after, before)


class VideoShaderBuildTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        root = Path(self.directory.name)
        self.paths = builder.BuildPaths(root / "task", root / "install", root / "game")
        self.paths.evidence.mkdir(parents=True)
        self.paths.shader_source.parent.mkdir()
        self.paths.shader_source.write_bytes(b"flag source")
        self.paths.video_shader_source.write_bytes(b"video source")
        techset = self.paths.stage / "techsets/opencj_menu_video.techset"
        techset.parent.mkdir(parents=True)
        techset.write_text('"unlit": opencj_menu_video;')
        self.shader_folder = self.paths.raw / "shader_bin"
        self.shader_folder.mkdir(parents=True)
        (self.shader_folder / "shader_names").write_bytes(struct.pack("<II", 0, 0))
        self.flag_sm2 = struct.pack("<II", 0xFFFF0200, 11)
        self.flag_sm3 = struct.pack("<II", 0xFFFF0300, 12)
        self.video_sm2 = struct.pack("<II", 0xFFFF0200, 21)
        self.video_sm3 = struct.pack("<II", 0xFFFF0300, 22)

    def test_flag_and_video_profiles_have_distinct_registered_outputs(self):
        compiler = mock.Mock()
        compiler.compile.side_effect = [
            self.flag_sm2, self.flag_sm3, self.video_sm2, self.video_sm3
        ]
        compiler.disassemble.return_value = b"synthetic assembly"
        with mock.patch.object(builder, "ShaderCompiler", return_value=compiler):
            builder.compile_shaders(self.paths)

        expected_shaders = (
            (builder.SHADER_NAME, self.flag_sm2, self.flag_sm3, ""),
            (builder.VIDEO_SHADER_NAME, self.video_sm2, self.video_sm3, "menu-video-"),
        )
        for shader_name, sm2, sm3, prefix in expected_shaders:
            with self.subTest(shader=shader_name):
                _, file_id = builder.shader_identifier(shader_name)
                for profile, bytecode in (("ps_2_0", sm2), ("ps_3_0", sm3)):
                    output = self.shader_folder / f"{profile}_{file_id:08x}"
                    self.assertEqual(output.read_bytes(), struct.pack("<I", 8) + bytecode)
                self.assertEqual(
                    (self.paths.evidence / (prefix + "compiled-shader.bin")).read_bytes(), sm2
                )
        lookup = (self.shader_folder / "shader_names").read_bytes()
        self.assertEqual(struct.unpack_from("<II", lookup), (0, 2))
        self.assertEqual(
            [call.args[0] for call in compiler.compile.call_args_list],
            [b"flag source", b"flag source", b"video source", b"video source"],
        )

    def test_video_failure_preserves_previous_flag_and_video_outputs(self):
        for shader_name in (builder.SHADER_NAME, builder.VIDEO_SHADER_NAME):
            _, file_id = builder.shader_identifier(shader_name)
            (self.shader_folder / f"ps_2_0_{file_id:08x}").write_bytes(b"previous bytecode")
        before = {path.name: path.read_bytes() for path in self.shader_folder.iterdir()}
        compiler = mock.Mock()
        compiler.compile.side_effect = [
            self.flag_sm2, self.flag_sm3, self.video_sm2, RuntimeError("video SM3 failed")
        ]
        with mock.patch.object(builder, "ShaderCompiler", return_value=compiler):
            with self.assertRaisesRegex(RuntimeError, "video SM3 failed"):
                builder.compile_shaders(self.paths)
        after = {path.name: path.read_bytes() for path in self.shader_folder.iterdir()}
        self.assertEqual(after, before)


class PreviewShaderInputTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        root = Path(self.directory.name)
        installation = root / "ModTools"
        self.paths = builder.BuildPaths(
            installation / "Mods/opencj/cod4/_preview", installation, root / "game"
        )

    def stage_techset(self, shader_name):
        techset = self.paths.stage / "techsets" / (shader_name + ".techset")
        techset.parent.mkdir(parents=True, exist_ok=True)
        techset.write_text('"unlit": ' + shader_name + ";")

    def test_staged_preview_techset_adds_its_shader(self):
        self.stage_techset(builder.PREVIEW_SHADER_NAME)

        shaders = builder.shader_inputs(self.paths)

        self.assertEqual(
            [name for name, _, _ in shaders], [builder.SHADER_NAME, builder.PREVIEW_SHADER_NAME]
        )
        self.assertEqual(shaders[1][1], self.paths.preview_shader_source)

    def test_preview_without_video_does_not_require_video_inputs(self):
        self.stage_techset(builder.PREVIEW_SHADER_NAME)

        with self.assertRaises(ValueError) as raised:
            builder.validate_inputs(self.paths)

        missing = str(raised.exception)
        self.assertIn(str(self.paths.preview_shader_source), missing)
        self.assertNotIn(str(self.paths.video_manifest), missing)


class VideoAssetManifestTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        root = Path(self.directory.name)
        installation = root / "ModTools"
        self.paths = builder.BuildPaths(
            installation / "Mods/opencj/cod4/_video", installation, root / "game"
        )
        required_files = [
            self.paths.installed_builder,
            self.paths.shader_source,
            self.paths.video_shader_source,
            self.paths.stage / "mod.csv",
            installation / "raw/fileSysCheck.cfg",
            installation / "raw/shader_bin/shader_names",
        ]
        required_files.extend(
            installation / "bin" / name
            for name in ("linker_pc.exe", "MSVCP71.DLL", "msvcr71.dll", "mss32.dll")
        )
        for path in required_files:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b"synthetic prerequisite")
        for name in ("techsets", "techniques", "statemaps", "shader_bin", "ui", "ui_mp", "mp"):
            (installation / "raw" / name).mkdir(parents=True, exist_ok=True)
        (self.paths.stage / "licenses").mkdir()
        (self.paths.game_directory / "main").mkdir(parents=True)
        assets = [
            "ui_mp/opencj_main_video.inc",
            "techniques/opencj_menu_video.tech",
            "techsets/opencj_menu_video.techset",
            "techsets/sm2/opencj_menu_video.techset",
            "images/opencj_menu_video_0.iwi",
            "materials/opencj_menu_video_0",
            "material_properties/opencj_menu_video_0",
        ]
        records = {}
        for relative_path in assets:
            path = self.paths.stage / relative_path
            path.parent.mkdir(parents=True, exist_ok=True)
            content = ("synthetic " + relative_path).encode()
            path.write_bytes(content)
            records[relative_path] = {
                "bytes": len(content), "sha256": hashlib.sha256(content).hexdigest()
            }
        shader_hash = hashlib.sha256(self.paths.video_shader_source.read_bytes()).hexdigest()
        self.manifest = {"image_count": 1, "shader_sha256": shader_hash, "files": records}
        self.paths.video_manifest.write_text(json.dumps(self.manifest))

    def test_matching_video_bundle_passes_without_creating_output(self):
        builder.validate_inputs(self.paths)
        self.assertFalse(self.paths.toolroot.exists())

    def test_stale_shader_include_or_page_is_rejected_before_build_output(self):
        stale_files = (
            self.paths.video_shader_source,
            self.paths.stage / "ui_mp/opencj_main_video.inc",
            self.paths.stage / "images/opencj_menu_video_0.iwi",
        )
        for path in stale_files:
            with self.subTest(asset=path.name):
                original = path.read_bytes()
                try:
                    path.write_bytes(original + b"stale")
                    with self.assertRaisesRegex(ValueError, "mismatch"):
                        builder.build(self.paths)
                    self.assertFalse(self.paths.toolroot.exists())
                finally:
                    path.write_bytes(original)

    def test_manifest_cannot_omit_the_generated_include(self):
        del self.manifest["files"]["ui_mp/opencj_main_video.inc"]
        self.paths.video_manifest.write_text(json.dumps(self.manifest))
        with self.assertRaisesRegex(ValueError, "complete generated asset/include set"):
            builder.build(self.paths)
        self.assertFalse(self.paths.toolroot.exists())

    def test_flag_only_staging_requires_neither_video_source_nor_manifest(self):
        (self.paths.stage / "techsets/opencj_menu_video.techset").unlink()
        self.paths.video_shader_source.unlink()
        self.paths.video_manifest.unlink()
        builder.validate_inputs(self.paths)
        self.assertFalse(self.paths.toolroot.exists())


class BuildInputTests(unittest.TestCase):
    def test_staged_video_requires_its_shader_source_before_building(self):
        with tempfile.TemporaryDirectory() as directory:
            installation = Path(directory) / "ModTools"
            paths = builder.BuildPaths(
                installation / "Mods/opencj/cod4/_test", installation, Path(directory) / "game"
            )
            techset = paths.stage / "techsets/opencj_menu_video.techset"
            techset.parent.mkdir(parents=True)
            techset.write_text('"unlit": opencj_menu_video;')
            with self.assertRaisesRegex(ValueError, "opencj_menu_video.hlsl"):
                builder.build(paths)
            self.assertFalse(paths.toolroot.exists())

    def test_missing_inputs_create_no_build_tree(self):
        with tempfile.TemporaryDirectory() as directory:
            installation = Path(directory) / "ModTools"
            paths = builder.BuildPaths(
                installation / "Mods/opencj/cod4/_test", installation, Path(directory) / "game"
            )
            with self.assertRaisesRegex(ValueError, "Missing build inputs"):
                builder.build(paths)
            self.assertFalse(paths.root.exists())

    def test_external_build_root_is_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            paths = builder.BuildPaths(
                Path(directory) / "outside", Path(directory), Path(directory)
            )
            with self.assertRaisesRegex(ValueError, "private Mod Tools subfolder"):
                builder.validate_inputs(paths)

    def test_invalid_image_path_is_rejected_before_copy(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            paths = builder.BuildPaths(root / "task", root / "install", root / "game")
            with self.assertRaisesRegex(ValueError, "Invalid stock image"):
                builder.extract_stock_images(
                    paths, ["images/valid.iwi", "images/../../outside.iwi"]
                )
            self.assertFalse(paths.raw.exists())


class NoticePackagingTests(unittest.TestCase):
    def test_conflicting_notice_leaves_archive_unchanged(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            notices = root / "stage/licenses"
            notices.mkdir(parents=True)
            (notices / "new.txt").write_text("new notice")
            (notices / "conflict.txt").write_text("expected notice")
            paths = types.SimpleNamespace(stage=root / "stage", cod4=root / "cod4")
            archive_path = root / "z_opencj.iwd"
            with zipfile.ZipFile(archive_path, "w") as archive:
                archive.writestr("licenses/conflict.txt", "different notice")
            original = archive_path.read_bytes()

            with self.assertRaisesRegex(RuntimeError, "different notice"):
                builder.include_notices(paths)

            self.assertEqual(archive_path.read_bytes(), original)

    def test_missing_notices_are_added_once(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            notices = root / "stage/licenses"
            notices.mkdir(parents=True)
            (notices / "source.txt").write_text("source notice")
            paths = types.SimpleNamespace(stage=root / "stage", cod4=root / "cod4")
            archive_path = root / "z_opencj.iwd"
            with zipfile.ZipFile(archive_path, "w") as archive:
                archive.writestr("images/synthetic.iwi", b"image")

            builder.include_notices(paths)
            builder.include_notices(paths)

            with zipfile.ZipFile(archive_path) as archive:
                self.assertEqual(
                    archive.namelist(), ["images/synthetic.iwi", "licenses/source.txt"]
                )
                self.assertEqual(archive.read("licenses/source.txt"), b"source notice")


MAKE_MOD_SOURCE = SOURCE.parents[1] / "cod4/makeMod.py"
MAKE_MOD_SPEC = importlib.util.spec_from_file_location("canonical_make_mod", MAKE_MOD_SOURCE)
make_mod = importlib.util.module_from_spec(MAKE_MOD_SPEC)
MAKE_MOD_SPEC.loader.exec_module(make_mod)


class CanonicalBuilderTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.installation = Path(self.directory.name) / "Mod Tools"
        self.source = self.installation / "Mods/opencj/cod4"
        self.source.mkdir(parents=True)
        for name in ["bin", "raw", "zone_source", "zone/english"]:
            (self.installation / name).mkdir(parents=True)
        (self.installation / "bin/linker_pc.exe").touch()
        (self.source / "mod.csv").write_text("rawfile,synthetic.txt\n")
        (self.source / "images").mkdir()
        (self.source / "images/synthetic.iwi").write_bytes(b"image")
        (self.source / "licenses").mkdir()
        (self.source / "licenses/source.txt").write_text("source notice")
        for name in ["mod.ff", "z_opencj.iwd"]:
            (self.source.parent / name).write_bytes(b"previous output")

    def linker_result(self, arguments, **options):
        self.assertEqual(Path.cwd(), self.installation / "bin")
        self.assertEqual(
            arguments, ["linker_pc.exe", "-language", "english", "-compress", "-cleanup", "mod"]
        )
        self.assertEqual(options["timeout"], 180)
        (self.installation / "zone/english/mod.ff").write_bytes(b"compiled fastfile")
        return subprocess.CompletedProcess(arguments, 0, "", "")

    def test_build_packages_notices_and_does_not_create_source_folders(self):
        previous_directory = Path.cwd()
        with (
            mock.patch.object(make_mod.subprocess, "run", side_effect=self.linker_result),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            make_mod.build(self.source)

        self.assertEqual(Path.cwd(), previous_directory)
        self.assertEqual((self.source.parent / "mod.ff").read_bytes(), b"compiled fastfile")
        with zipfile.ZipFile(self.source.parent / "z_opencj.iwd") as archive:
            self.assertEqual(archive.read("images/synthetic.iwi"), b"image")
            self.assertEqual(archive.read("licenses/source.txt"), b"source notice")
        self.assertFalse((self.source / "weapons").exists())
        self.assertFalse(list(self.source.glob(".opencj-build-*")))

    def test_ignored_asset_lists_reach_the_linker(self):
        asset_lists = self.source / "zone_source/english/assetlist"
        asset_lists.mkdir(parents=True)
        (asset_lists / "shared_stock.csv").write_text("image,stock_picture\n")
        (self.source / "mod.csv").write_text("ignore,shared_stock\nrawfile,synthetic.txt\n")
        linked_lists = self.installation / "zone_source/english/assetlist"

        def linker_reads_asset_list(arguments, **options):
            self.assertEqual(
                (linked_lists / "shared_stock.csv").read_text(), "image,stock_picture\n"
            )
            return self.linker_result(arguments, **options)

        with (
            mock.patch.object(make_mod.subprocess, "run", side_effect=linker_reads_asset_list),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            make_mod.build(self.source)

        self.assertEqual((self.source.parent / "mod.ff").read_bytes(), b"compiled fastfile")

    def test_invalid_inputs_preserve_previous_outputs(self):
        (self.source / "mod.csv").unlink()
        with self.assertRaisesRegex(ValueError, "Missing build inputs"):
            make_mod.build(self.source)
        for name in ["mod.ff", "z_opencj.iwd"]:
            self.assertEqual((self.source.parent / name).read_bytes(), b"previous output")

    def test_timeout_restores_working_directory_and_leaves_no_stale_outputs(self):
        previous_directory = Path.cwd()
        timeout = subprocess.TimeoutExpired(["linker_pc.exe"], 180)
        with mock.patch.object(make_mod.subprocess, "run", side_effect=timeout):
            with self.assertRaises(subprocess.TimeoutExpired):
                make_mod.build(self.source)
        self.assertEqual(Path.cwd(), previous_directory)
        self.assertFalse((self.source.parent / "mod.ff").exists())
        self.assertFalse((self.source.parent / "z_opencj.iwd").exists())

    def test_zero_exit_without_new_fastfile_is_rejected(self):
        (self.installation / "zone/english/mod.ff").write_bytes(b"stale compiled output")
        result = subprocess.CompletedProcess(["linker_pc.exe"], 0, "", "")
        with mock.patch.object(make_mod.subprocess, "run", return_value=result):
            with self.assertRaisesRegex(RuntimeError, "produced no"):
                make_mod.build(self.source)

    def test_linker_asset_error_is_rejected_even_with_zero_exit(self):
        result = subprocess.CompletedProcess(["linker_pc.exe"], 0, "ERROR: synthetic asset\n", "")
        with (
            mock.patch.object(make_mod.subprocess, "run", return_value=result),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            with self.assertRaisesRegex(RuntimeError, "asset errors"):
                make_mod.build(self.source)

    def test_failed_second_output_move_removes_the_first(self):
        original_replace = Path.replace

        def replace(source, target):
            if Path(target).name == "z_opencj.iwd":
                raise OSError("synthetic publication failure")
            return original_replace(source, target)

        with (
            mock.patch.object(make_mod.subprocess, "run", side_effect=self.linker_result),
            mock.patch.object(Path, "replace", replace),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            with self.assertRaisesRegex(OSError, "publication failure"):
                make_mod.build(self.source)
        self.assertFalse((self.source.parent / "mod.ff").exists())
        self.assertFalse((self.source.parent / "z_opencj.iwd").exists())
        self.assertFalse(list(self.source.glob(".opencj-build-*")))


class InstalledBuilderWrapperTests(unittest.TestCase):
    def test_wrapper_caps_a_builder_supplied_timeout(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            paths = builder.BuildPaths(root / "task", root / "install", root / "game")
            paths.cod4.mkdir(parents=True)
            paths.evidence.mkdir()

            def installed_script(*arguments, **options):
                subprocess.run(["linker_pc.exe"], timeout=180, capture_output=True)

            result = subprocess.CompletedProcess(["linker_pc.exe"], 0, "", "")
            with (
                mock.patch.object(builder.subprocess, "run", return_value=result) as run,
                mock.patch.object(builder.runpy, "run_path", side_effect=installed_script),
            ):
                previous_directory = Path.cwd()
                builder.run_installed_builder(paths)
                self.assertIs(builder.subprocess.run, run)
                self.assertEqual(Path.cwd(), previous_directory)
                run.assert_called_once_with(["linker_pc.exe"], timeout=45, capture_output=True)


if __name__ == "__main__":
    unittest.main()
