"""Synthetic map-picture checks; requires the artwork build dependencies."""

import hashlib
import importlib.util
import json
from pathlib import Path
import sys
import tempfile
import unittest
import zipfile

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "client-mod/source"))
from iwi_texture import IWI_FORMAT_DXT1, IWI_FORMAT_DXT5, IWI_FORMAT_RGB, encode_iwi, encode_like_original

SCRIPT = ROOT / "dev-tools/scripts/map-pictures.py"
SPEC = importlib.util.spec_from_file_location("map_pictures", SCRIPT)
map_pictures = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(map_pictures)

NO_MIPMAPS = 0x2
# Payload sizes follow the IWI layout: DXT1 is 8 bytes per 4x4 block, DXT5 is 16,
# uncompressed RGB is 3 bytes per pixel; mips run down to one pixel.
DXT1_4X4_SINGLE = encode_iwi(4, 4, [bytes(8)], IWI_FORMAT_DXT1, NO_MIPMAPS)
DXT5_8X8_MIPPED = encode_iwi(8, 8, [bytes(64), bytes(16), bytes(16), bytes(16)], IWI_FORMAT_DXT5)
RGB_4X4_MIPPED = encode_iwi(4, 4, [bytes(48), bytes(12), bytes(3)], IWI_FORMAT_RGB)
HARMLESS_PICTURE = encode_iwi(4, 4, [b"\x01" * 8], IWI_FORMAT_DXT1, NO_MIPMAPS)


def checksum(data):
    return hashlib.sha256(data).hexdigest()


class EncodeLikeOriginalTests(unittest.TestCase):
    def test_each_supported_format_keeps_header_and_length(self):
        with Image.new("RGB", (16, 16), "red") as image:
            for name, original in [
                ("DXT1 without mips", DXT1_4X4_SINGLE),
                ("DXT5 with mips", DXT5_8X8_MIPPED),
                ("RGB with mips", RGB_4X4_MIPPED),
            ]:
                with self.subTest(name):
                    encoded = encode_like_original(image, original)
                    self.assertEqual(encoded[:28], original[:28])
                    self.assertEqual(len(encoded), len(original))
                    self.assertNotEqual(encoded, original)

    def test_texture_with_wrong_length_is_rejected(self):
        with Image.new("RGB", (4, 4)) as image:
            with self.assertRaisesRegex(ValueError, "original is"):
                encode_like_original(image, DXT1_4X4_SINGLE + bytes(8))

    def test_non_texture_is_rejected(self):
        with Image.new("RGB", (4, 4)) as image:
            with self.assertRaisesRegex(ValueError, "Not an IWI"):
                encode_like_original(image, bytes(36))


class HidePicturesTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.root = Path(self.directory.name)
        self.map_folder = self.root / "mp_synthetic"
        self.map_folder.mkdir()
        (self.map_folder / "mp_synthetic.ff").write_bytes(b"zone")
        self.map_iwd = self.map_folder / "mp_synthetic.iwd"
        with zipfile.ZipFile(self.map_iwd, "w") as archive:
            archive.writestr("images/Explicit.iwi", DXT5_8X8_MIPPED)
            archive.writestr("images/harmless.iwi", HARMLESS_PICTURE)
            archive.writestr("maps/mp/mp_synthetic.gsc", b"main() {}")
        self.output = self.root / "out"

    def tearDown(self):
        self.directory.cleanup()

    def write_manifest(self, pictures):
        path = self.root / "hidden-pictures.json"
        path.write_text(json.dumps({"version": 1, "pictures": pictures}))
        return path

    def listed(self, data, maps):
        return {"sha256": checksum(data), "reason": "nudity or sexual content", "maps": maps}

    def test_only_listed_picture_is_replaced_under_its_own_name(self):
        original_map = self.map_iwd.read_bytes()
        manifest = self.write_manifest([self.listed(DXT5_8X8_MIPPED, ["mp_synthetic"])])
        replaced = map_pictures.hide_pictures(self.map_folder, self.output, manifest)
        self.assertEqual(replaced, ["images/Explicit.iwi"])
        with zipfile.ZipFile(self.output / "zzz_replaced_images.iwd") as archive:
            self.assertEqual(archive.namelist(), ["images/Explicit.iwi"])
            replacement = archive.read("images/Explicit.iwi")
        self.assertEqual(replacement[:28], DXT5_8X8_MIPPED[:28])
        self.assertNotEqual(replacement, DXT5_8X8_MIPPED)
        self.assertEqual(self.map_iwd.read_bytes(), original_map)

    def test_picture_reviewed_in_another_map_is_still_hidden(self):
        manifest = self.write_manifest([self.listed(DXT5_8X8_MIPPED, ["mp_other"])])
        replaced = map_pictures.hide_pictures(self.map_folder, self.output, manifest)
        self.assertEqual(replaced, ["images/Explicit.iwi"])

    def test_map_without_listed_pictures_gets_no_file(self):
        manifest = self.write_manifest([self.listed(b"another picture", ["mp_other"])])
        replaced = map_pictures.hide_pictures(self.map_folder, self.output, manifest)
        self.assertEqual(replaced, [])
        self.assertFalse((self.output / "zzz_replaced_images.iwd").exists())

    def test_other_map_version_is_refused_and_previous_output_kept(self):
        self.output.mkdir()
        previous = self.output / "zzz_replaced_images.iwd"
        previous.write_bytes(b"previous build")
        manifest = self.write_manifest([
            self.listed(DXT5_8X8_MIPPED, ["mp_synthetic"]),
            self.listed(b"picture from another release", ["mp_synthetic"]),
        ])
        with self.assertRaisesRegex(ValueError, "another version of the map"):
            map_pictures.hide_pictures(self.map_folder, self.output, manifest)
        self.assertEqual(previous.read_bytes(), b"previous build")

    def test_existing_override_is_not_read_as_map_content(self):
        manifest = self.write_manifest([self.listed(DXT5_8X8_MIPPED, ["mp_synthetic"])])
        map_pictures.hide_pictures(self.map_folder, self.map_folder, manifest)
        first_build = (self.map_folder / "zzz_replaced_images.iwd").read_bytes()
        replaced = map_pictures.hide_pictures(self.map_folder, self.map_folder, manifest)
        self.assertEqual(replaced, ["images/Explicit.iwi"])
        self.assertEqual((self.map_folder / "zzz_replaced_images.iwd").read_bytes(), first_build)

    def test_rebuild_is_byte_identical(self):
        manifest = self.write_manifest([self.listed(DXT5_8X8_MIPPED, ["mp_synthetic"])])
        map_pictures.hide_pictures(self.map_folder, self.root / "first", manifest)
        map_pictures.hide_pictures(self.map_folder, self.root / "second", manifest)
        first = (self.root / "first/zzz_replaced_images.iwd").read_bytes()
        second = (self.root / "second/zzz_replaced_images.iwd").read_bytes()
        self.assertEqual(first, second)

    def test_invalid_manifest_entries_are_rejected(self):
        valid = self.listed(DXT5_8X8_MIPPED, ["mp_synthetic"])
        cases = {
            "short checksum": dict(valid, sha256="abc"),
            "unknown reason": dict(valid, reason="ugly"),
            "no maps": dict(valid, maps=[]),
            "bad map name": dict(valid, maps=["../mp_x"]),
        }
        for name, entry in cases.items():
            with self.subTest(name):
                manifest = self.write_manifest([entry])
                with self.assertRaises(ValueError):
                    map_pictures.hide_pictures(self.map_folder, self.output, manifest)
        duplicate = self.write_manifest([valid, valid])
        with self.assertRaisesRegex(ValueError, "listed twice"):
            map_pictures.hide_pictures(self.map_folder, self.output, duplicate)

    def test_contact_sheet_index_lists_each_distinct_picture(self):
        sheets = self.root / "sheets"
        count = map_pictures.write_contact_sheets(self.map_folder, sheets)
        index = json.loads((sheets / "index.json").read_text())
        self.assertEqual(count, 2)
        self.assertEqual(
            {entry["sha256"] for entry in index},
            {checksum(DXT5_8X8_MIPPED), checksum(HARMLESS_PICTURE)},
        )
        self.assertTrue((sheets / "sheet1.png").is_file())


if __name__ == "__main__":
    unittest.main()
