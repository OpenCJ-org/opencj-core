"""Synthetic map-preview sheet checks; requires the artwork build dependencies."""

import contextlib
import hashlib
import io
import json
from pathlib import Path
import re
import sys
import tempfile
import unittest
from unittest import mock
import zipfile

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "client-mod/source"))
import bc1_encoder
import build_map_previews as previews
from iwi_texture import IWI_FORMAT_DXT1, dds_container, encode_iwi, encode_mip_payload

# A small layout keeps the synthetic sheets fast: 2 x 2 cells of 16x8 pixels, 4-pixel gutters.
SMALL_LAYOUT = {
    "CELL_WIDTH_PX": 16,
    "CELL_HEIGHT_PX": 8,
    "GUTTER_PX": 4,
    "SLOT_WIDTH_PX": 24,
    "SLOT_HEIGHT_PX": 16,
    "SHEET_WIDTH_PX": 64,
    "SHEET_HEIGHT_PX": 32,
    "SHEET_COLUMNS": 2,
    "SHEET_ROWS": 2,
    "CELLS_PER_SHEET": 4,
}


def decode_bc1(payload, width, height):
    container = dds_container(width, height, b"DXT1", len(payload))
    with Image.open(io.BytesIO(container + payload)) as image:
        return image.convert("RGB")


def striped_picture(colour, stripe_colour):
    """A picture with a pattern, so a cell in the wrong place cannot match by accident."""
    picture = Image.new("RGB", (64, 64), colour)
    draw = ImageDraw.Draw(picture)
    for left in range(0, 64, 16):
        draw.rectangle((left, 0, left + 7, 63), fill=stripe_colour)
    return picture


def original_loading_screen(picture):
    """An IWI as map archives ship it: DXT1 without mip levels."""
    payload = bc1_encoder.encode_bc1(picture)
    return encode_iwi(picture.width, picture.height, [payload], IWI_FORMAT_DXT1, flags=0x2)


class Bc1EncoderTests(unittest.TestCase):
    def test_block_of_two_exact_colours_decodes_unchanged(self):
        # Both colours are exactly representable in 5-6-5 bits.
        picture = Image.new("RGB", (4, 4), (247, 251, 247))
        picture.paste((0, 0, 0), (0, 0, 2, 4))

        decoded = decode_bc1(bc1_encoder.encode_bc1(picture), 4, 4)

        self.assertEqual(list(decoded.getdata()), list(picture.getdata()))

    def test_single_colour_block_never_uses_the_transparent_slot(self):
        picture = Image.new("RGB", (4, 4), (100, 140, 60))

        decoded = decode_bc1(bc1_encoder.encode_bc1(picture), 4, 4)

        for pixel in decoded.getdata():
            self.assertLess(max(abs(a - b) for a, b in zip(pixel, (100, 140, 60))), 9)

    def test_mixed_colours_come_out_cleaner_than_with_pillow(self):
        palette = [(200, 40, 40), (40, 160, 60), (230, 200, 90), (60, 60, 160), (20, 20, 20)]
        picture = Image.new("RGB", (32, 32))
        picture.putdata([palette[(x * 7 + y * 13) % 5] for y in range(32) for x in range(32)])

        ours = decode_bc1(bc1_encoder.encode_bc1(picture), 32, 32)
        pillows = decode_bc1(encode_mip_payload(picture, IWI_FORMAT_DXT1), 32, 32)

        ours_db = previews.peak_signal_to_noise_db(picture, ours)
        pillows_db = previews.peak_signal_to_noise_db(picture, pillows)
        self.assertGreater(ours_db, pillows_db + 1.0, f"ours {ours_db:.1f} dB, Pillow {pillows_db:.1f} dB")

    def test_picture_smaller_than_a_block_gets_one_block(self):
        self.assertEqual(len(bc1_encoder.encode_bc1(Image.new("RGB", (2, 1), "red"))), 8)


class PreviewMaterialTests(unittest.TestCase):
    def test_technique_material_matches_the_compiled_flag_atlas_layout(self):
        template = previews.load_material_template()

        material = previews.build_material(
            template, "opencj_flag_atlas_0", (1024, 1024), technique_name="opencj_flag_atlas"
        )

        expected = (ROOT / "client-mod/cod4/materials/opencj_flag_atlas_0").read_bytes()
        self.assertEqual(material, expected)


class SheetPackingTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.usermaps = Path(self.directory.name)
        layout = contextlib.ExitStack()
        for name, value in SMALL_LAYOUT.items():
            layout.enter_context(mock.patch.object(previews, name, value))
        self.addCleanup(layout.close)
        self.pictures = {
            "mp_red": striped_picture("red", "white"),
            "mp_green": striped_picture("green", "black"),
            "mp_blue": striped_picture("blue", "yellow"),
            "mp_grey": striped_picture("grey", "red"),
            "mp_fifth": striped_picture("purple", "cyan"),
        }
        self.entries = []
        for cell, (map_name, picture) in enumerate(self.pictures.items()):
            self.entries.append(self.write_map(map_name, picture, cell))

    def write_map(self, map_name, picture, cell):
        image_bytes = original_loading_screen(picture)
        folder = self.usermaps / map_name
        folder.mkdir()
        member = "images/loadscreen_" + map_name + ".iwi"
        with zipfile.ZipFile(folder / (map_name + ".iwd"), "w") as archive:
            archive.writestr(member, image_bytes)
        return {
            "map": map_name,
            "cell": cell,
            "kind": "original_loading_screen",
            "archive": map_name + "/" + map_name + ".iwd",
            "member": member,
            "sha256": hashlib.sha256(image_bytes).hexdigest(),
        }

    def test_each_cell_shows_its_own_map(self):
        sheets = previews.build_sheets(self.entries, self.usermaps, None)

        self.assertEqual(sorted(sheets), [0, 1])
        for sheet_index, (image_bytes, payload_bytes, lowest_db) in sheets.items():
            self.assertLessEqual(payload_bytes, previews.IMAGE_SCRATCH_LIMIT_BYTES)
            self.assertGreaterEqual(lowest_db, previews.MINIMUM_CELL_PSNR_DB)
            self.assertEqual(image_bytes[:4], b"IWi\x06")
            self.assertEqual(image_bytes[5], previews.SHEET_IWI_FLAGS)

    def test_picture_in_the_wrong_cell_fails_the_build(self):
        sheets = previews.build_sheets(self.entries[:4], self.usermaps, None)
        image_bytes = sheets[0][0]
        red = previews.cell_picture(self.pictures["mp_red"])
        green = previews.cell_picture(self.pictures["mp_green"])

        with self.assertRaises(ValueError) as raised:
            previews.check_packed_cells(image_bytes, {0: ("mp_green", green), 1: ("mp_red", red)}, 0)

        self.assertIn("does not show mp_green", str(raised.exception))

    def test_changed_source_is_refused(self):
        self.entries[2]["sha256"] = "0" * 64

        with self.assertRaises(ValueError) as raised:
            previews.build_sheets(self.entries, self.usermaps, None)

        self.assertIn("mp_blue", str(raised.exception))


class ManifestTests(unittest.TestCase):
    def manifest_with(self, entries):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        path = Path(directory.name) / "map_previews.json"
        path.write_text(json.dumps({"maps": entries}))
        return mock.patch.object(previews, "MANIFEST", path)

    def test_cells_must_follow_list_order(self):
        entries = [{"map": "mp_a", "cell": 0}, {"map": "mp_b", "cell": 2}]
        with self.manifest_with(entries), self.assertRaises(ValueError):
            previews.read_manifest()

    def test_a_map_cannot_have_two_cells(self):
        entries = [{"map": "mp_a", "cell": 0}, {"map": "mp_a", "cell": 1}]
        with self.manifest_with(entries), self.assertRaises(ValueError):
            previews.read_manifest()

    def test_server_list_matches_the_manifest(self):
        manifest = previews.read_manifest()

        generated = previews.server_preview_list(manifest)

        self.assertEqual(previews.SERVER_PREVIEW_LIST.read_bytes(), generated)
        not_used = set(manifest["notUsed"])
        self.assertFalse(not_used & {entry["map"] for entry in manifest["maps"]})


class ShaderLayoutTests(unittest.TestCase):
    def test_shader_uses_the_builder_layout(self):
        source = (ROOT / "client-mod/source/map_preview_sheet.hlsl").read_text()
        numbers = set(re.findall(r"(\d+)\.0\b", source))

        for value in (
            previews.SLOT_WIDTH_PX,
            previews.SLOT_HEIGHT_PX,
            previews.CELL_WIDTH_PX,
            previews.CELL_HEIGHT_PX,
            previews.GUTTER_PX,
            previews.SHEET_WIDTH_PX,
            previews.SHEET_HEIGHT_PX,
            previews.SHEET_COLUMNS,
            previews.CELLS_PER_SHEET - 1,
        ):
            self.assertIn(str(value), numbers, f"{value} is missing from the shader")


if __name__ == "__main__":
    unittest.main()
