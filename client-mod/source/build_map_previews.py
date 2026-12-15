"""Pack map-list and vote previews into sheets of fixed cells.

Every preview is one cell of a 4096x2048 DXT1 sheet, so the client mod adds one image
and one material per sheet instead of one per map. The menus pass the cell number in
the item colour's alpha, and the sheet's shader (source/map_preview_sheet.hlsl) draws
that cell, as the country flag atlas does.

Run on the source host from the client-mod directory, with the folder holding the
installed maps (the original loading images are read from the map archives):

    python3 source/build_map_previews.py --usermaps /path/to/usermaps

Each map keeps the cell recorded in source/map_previews.json; add a new map at the end
so no other preview moves. The build checks every source against its recorded SHA-256
and every packed cell against its source, then writes the sheets, their materials, the
shader's technique files, the mod.csv lines and the server's cell list
(server-gsc/opencj/mappreviews.gsc). `--server-list` rewrites only the server list.

The two maps whose preview is a game capture also use that capture as their own
loading screen (their loading zones name loadscreen_<map>, shipped in the OpenCJ
IWD). `--loading-screens` writes only those images and needs no map archives.
Requires Pillow.
"""

import argparse
import hashlib
import io
import json
import math
from pathlib import Path
import struct
import zipfile

from PIL import Image, ImageChops, ImageStat

from bc1_encoder import encode_bc1, worker_pool
from iwi_texture import (
    IWI_FORMAT_DXT1,
    IWI_FORMAT_RGBA,
    decode_iwi,
    encode_iwi,
    encode_mip_payload,
    mipmaps,
)

ROOT = Path(__file__).resolve().parents[1]
COD4 = ROOT / "cod4"
MANIFEST = ROOT / "source/map_previews.json"
SERVER_PREVIEW_LIST = ROOT.parent / "server-gsc/opencj/mappreviews.gsc"

# The map list draws a preview at 218x120 menu units, 654x360 pixels at 2560x1440.
# A cell of that size shows the picture at the screen's own resolution there; both
# sides are multiples of four, so every cell starts and ends on a DXT block.
CELL_WIDTH_PX = 656
CELL_HEIGHT_PX = 360
# Repeated edge pixels around each cell keep filtering, and the mip levels the vote
# menus use, from blending in the neighbouring preview.
GUTTER_PX = 8
SLOT_WIDTH_PX = CELL_WIDTH_PX + 2 * GUTTER_PX
SLOT_HEIGHT_PX = CELL_HEIGHT_PX + 2 * GUTTER_PX
SHEET_WIDTH_PX = 4096
SHEET_HEIGHT_PX = 2048
SHEET_COLUMNS = SHEET_WIDTH_PX // SLOT_WIDTH_PX
SHEET_ROWS = SHEET_HEIGHT_PX // SLOT_HEIGHT_PX
CELLS_PER_SHEET = SHEET_COLUMNS * SHEET_ROWS
# The stock loader stages one image in a 6 MiB scratch buffer, including its mip chain.
IMAGE_SCRATCH_LIMIT_BYTES = 6 * 1024 * 1024
# No picmip (keep full size at any texture quality setting), clamp U and V.
SHEET_IWI_FLAGS = 0xC1
# A packed cell below this PSNR against its own source is the wrong picture or in the
# wrong place. Measured December 2026: compression leaves 26 dB or more on the busiest
# previews, while a cell compared with a neighbour's picture scores 4 to 15 dB.
MINIMUM_CELL_PSNR_DB = 20.0

SHEET_MATERIAL_PREFIX = "opencj_map_previews_"
SHADER_NAME = "opencj_map_preview"
GENERIC_PREVIEW_MATERIAL = "opencj_map_generic"
# The menus pass a cell as (selector + 0.25) / 255 in the item's alpha; 255 gives the
# generic picture's plain 2D material full opacity.
GENERIC_PREVIEW_SELECTOR = 255

TEMPLATE_NAME = b"opencj_rank_1"
NAME_POINTER_OFFSET = 0
IMAGE_POINTER_OFFSET = 4
DIMENSIONS_OFFSET = 24
SAMPLER_POINTER_OFFSET = 64
TEXTURE_POINTER_OFFSET = 72
TECHNIQUE_NAME_OFFSET = 76
TECHNIQUE_NAME = b"2d\0"
# The missing-image placeholder keeps its own lossless 2D material.
IWI_PREVIEW_FLAGS = 193
# Loading-screen images keep the flags and DXT1 layout their loading zones expect.
IWI_LOADING_SCREEN_FLAGS = 195


def load_material_template():
    """Validate the known 2D material layout before changing its string pointers."""
    template = (COD4 / "materials/opencj_rank_1").read_bytes()
    technique_end = TECHNIQUE_NAME_OFFSET + len(TECHNIQUE_NAME)
    if len(template) < technique_end:
        raise ValueError("Preview material template is truncated")
    expected_strings = {
        NAME_POINTER_OFFSET: TEMPLATE_NAME,
        IMAGE_POINTER_OFFSET: TEMPLATE_NAME,
        SAMPLER_POINTER_OFFSET: b"colorMap",
        TEXTURE_POINTER_OFFSET: TEMPLATE_NAME,
    }
    for pointer_offset, expected_name in expected_strings.items():
        string_offset = struct.unpack_from("<I", template, pointer_offset)[0]
        if template[string_offset:].split(b"\0", 1)[0] != expected_name:
            raise ValueError(f"Unexpected preview material string at pointer {pointer_offset}")
    if template[TECHNIQUE_NAME_OFFSET:technique_end] != TECHNIQUE_NAME:
        raise ValueError("Preview material template must use the 2d technique")
    return template


def build_material(template, material_name, dimensions, technique_name=None):
    """Rename the template's strings and shift the pointers that follow them.

    With technique_name the material uses that technique set instead of 2d.
    """
    material = bytearray(template)
    encoded_name = material_name.encode("ascii")
    name_growth = len(encoded_name) - len(TEMPLATE_NAME)
    # Image and texture pointers follow one name; the sampler pointer follows two.
    for pointer_offset, preceding_names in (
        (IMAGE_POINTER_OFFSET, 1),
        (TEXTURE_POINTER_OFFSET, 1),
        (SAMPLER_POINTER_OFFSET, 2),
    ):
        string_offset = struct.unpack_from("<I", material, pointer_offset)[0]
        struct.pack_into(
            "<I", material, pointer_offset, string_offset + preceding_names * name_growth
        )
    struct.pack_into("<HH", material, DIMENSIONS_OFFSET, *dimensions)
    if technique_name is not None:
        # The technique name sits inline before the strings, so they all move with it.
        technique_growth = len(technique_name) - len(TECHNIQUE_NAME.rstrip(b"\0"))
        for pointer_offset in (
            NAME_POINTER_OFFSET,
            IMAGE_POINTER_OFFSET,
            SAMPLER_POINTER_OFFSET,
            TEXTURE_POINTER_OFFSET,
        ):
            string_offset = struct.unpack_from("<I", material, pointer_offset)[0]
            struct.pack_into("<I", material, pointer_offset, string_offset + technique_growth)
        technique_end = TECHNIQUE_NAME_OFFSET + len(TECHNIQUE_NAME)
        material = (
            material[:TECHNIQUE_NAME_OFFSET]
            + technique_name.encode("ascii")
            + b"\0"
            + material[technique_end:]
        )
    return bytes(material).replace(TEMPLATE_NAME, encoded_name)


def read_manifest():
    """Reject a manifest whose cells are not unique, in order from 0, or out of range."""
    manifest = json.loads(MANIFEST.read_text())
    entries = manifest["maps"]
    cells = [entry["cell"] for entry in entries]
    if cells != list(range(len(entries))):
        raise ValueError("Preview cells must be unique and numbered from 0 in list order")
    map_names = [entry["map"] for entry in entries]
    if len(set(map_names)) != len(map_names):
        raise ValueError("A map is listed twice in the preview manifest")
    return manifest


def read_source_pixels(entry, usermaps):
    """Return one map's preview picture as RGB after checking its recorded checksum."""
    if entry["kind"] == "original_loading_screen":
        with zipfile.ZipFile(usermaps / entry["archive"]) as archive:
            source_bytes = archive.read(entry["member"])
    elif entry["kind"] == "starting_area_capture":
        source_bytes = (ROOT / entry["source"]).read_bytes()
    else:
        raise ValueError(f"Unknown preview kind for {entry['map']}: {entry['kind']}")
    if hashlib.sha256(source_bytes).hexdigest() != entry["sha256"]:
        raise ValueError(f"Preview source of {entry['map']} does not match its checksum")
    if entry["kind"] == "original_loading_screen":
        return decode_iwi(source_bytes)
    with Image.open(io.BytesIO(source_bytes)) as capture:
        return capture.convert("RGB")


def cell_picture(source):
    """Scale the whole picture to a cell, as the menus already stretch it to their frame."""
    return source.resize((CELL_WIDTH_PX, CELL_HEIGHT_PX), Image.Resampling.LANCZOS)


def padded_slot(picture):
    """Surround a cell picture with copies of its edge pixels, GUTTER_PX wide."""
    slot = Image.new("RGB", (SLOT_WIDTH_PX, SLOT_HEIGHT_PX))
    slot.paste(picture, (GUTTER_PX, GUTTER_PX))
    left_edge = picture.crop((0, 0, 1, CELL_HEIGHT_PX))
    right_edge = picture.crop((CELL_WIDTH_PX - 1, 0, CELL_WIDTH_PX, CELL_HEIGHT_PX))
    slot.paste(left_edge.resize((GUTTER_PX, CELL_HEIGHT_PX)), (0, GUTTER_PX))
    slot.paste(right_edge.resize((GUTTER_PX, CELL_HEIGHT_PX)), (GUTTER_PX + CELL_WIDTH_PX, GUTTER_PX))
    top_edge = slot.crop((0, GUTTER_PX, SLOT_WIDTH_PX, GUTTER_PX + 1))
    bottom_row = GUTTER_PX + CELL_HEIGHT_PX - 1
    bottom_edge = slot.crop((0, bottom_row, SLOT_WIDTH_PX, bottom_row + 1))
    slot.paste(top_edge.resize((SLOT_WIDTH_PX, GUTTER_PX)), (0, 0))
    slot.paste(bottom_edge.resize((SLOT_WIDTH_PX, GUTTER_PX)), (0, bottom_row + 1))
    return slot


def cell_origin(cell_in_sheet):
    """Top-left pixel of a cell's picture (inside its gutter) on its sheet."""
    column = cell_in_sheet % SHEET_COLUMNS
    row = cell_in_sheet // SHEET_COLUMNS
    return (column * SLOT_WIDTH_PX + GUTTER_PX, row * SLOT_HEIGHT_PX + GUTTER_PX)


def encode_sheet(sheet, pool):
    """Encode the sheet and its full mip chain as one DXT1 IWI within the loader's buffer."""
    payloads = [encode_bc1(level, pool) for level in mipmaps(sheet)]
    payload_bytes = sum(len(payload) for payload in payloads)
    if payload_bytes > IMAGE_SCRATCH_LIMIT_BYTES:
        raise ValueError("A preview sheet exceeds the stock image loader's scratch buffer")
    image_bytes = encode_iwi(
        SHEET_WIDTH_PX, SHEET_HEIGHT_PX, payloads, IWI_FORMAT_DXT1, flags=SHEET_IWI_FLAGS
    )
    return image_bytes, payload_bytes


def peak_signal_to_noise_db(expected, actual):
    """PSNR of two RGB pictures of the same size, in decibels."""
    difference = ImageChops.difference(expected, actual)
    mean_squared_error = sum(ImageStat.Stat(difference).sum2) / (3 * expected.width * expected.height)
    if mean_squared_error == 0:
        return math.inf
    return 10 * math.log10(255 * 255 / mean_squared_error)


def check_packed_cells(image_bytes, pictures_by_cell, sheet_index):
    """Decode the written sheet and fail when any cell does not show its own picture."""
    decoded = decode_iwi(image_bytes)
    lowest_db = math.inf
    for cell_in_sheet, (map_name, picture) in pictures_by_cell.items():
        left, top = cell_origin(cell_in_sheet)
        packed = decoded.crop((left, top, left + CELL_WIDTH_PX, top + CELL_HEIGHT_PX))
        quality_db = peak_signal_to_noise_db(picture, packed)
        if quality_db < MINIMUM_CELL_PSNR_DB:
            raise ValueError(
                f"Sheet {sheet_index} cell {cell_in_sheet} does not show {map_name} "
                f"({quality_db:.1f} dB)"
            )
        lowest_db = min(lowest_db, quality_db)
    return lowest_db


def build_sheets(entries, usermaps, pool):
    """Return {sheet index: (IWI bytes, payload bytes, lowest cell PSNR)} for all maps."""
    sheet_count = math.ceil(len(entries) / CELLS_PER_SHEET)
    sheets = {}
    for sheet_index in range(sheet_count):
        sheet = Image.new("RGB", (SHEET_WIDTH_PX, SHEET_HEIGHT_PX))
        pictures_by_cell = {}
        first_cell = sheet_index * CELLS_PER_SHEET
        for entry in entries[first_cell : first_cell + CELLS_PER_SHEET]:
            cell_in_sheet = entry["cell"] - first_cell
            picture = cell_picture(read_source_pixels(entry, usermaps))
            left, top = cell_origin(cell_in_sheet)
            sheet.paste(padded_slot(picture), (left - GUTTER_PX, top - GUTTER_PX))
            pictures_by_cell[cell_in_sheet] = (entry["map"], picture)
        image_bytes, payload_bytes = encode_sheet(sheet, pool)
        lowest_db = check_packed_cells(image_bytes, pictures_by_cell, sheet_index)
        sheets[sheet_index] = (image_bytes, payload_bytes, lowest_db)
    return sheets


def loading_screen_outputs(entries):
    """Loading-screen images of the capture maps, re-encoded exactly as their zones expect."""
    outputs = {}
    for entry in entries:
        loading = entry.get("loadingScreen")
        if loading is None:
            continue
        source = ROOT / entry["source"]
        if hashlib.sha256(source.read_bytes()).hexdigest() != entry["sha256"]:
            raise ValueError(f"Capture of {entry['map']} does not match its checksum")
        with Image.open(source) as capture:
            image = capture.convert("RGBA").resize(
                (loading["width"], loading["height"]), Image.Resampling.LANCZOS
            )
        if loading.get("encoding") == "DXT1_no_mipmaps":
            payloads = [encode_mip_payload(image, IWI_FORMAT_DXT1)]
            image_bytes = encode_iwi(
                image.width, image.height, payloads, IWI_FORMAT_DXT1, flags=IWI_LOADING_SCREEN_FLAGS
            )
        else:
            encoded_mips = [mip.tobytes("raw", "BGRA") for mip in mipmaps(image)]
            image_bytes = encode_iwi(
                image.width, image.height, encoded_mips, IWI_FORMAT_RGBA, flags=IWI_PREVIEW_FLAGS
            )
        if hashlib.sha256(image_bytes).hexdigest() != loading["imageSHA256"]:
            raise ValueError(f"Loading screen of {entry['map']} does not match its checksum")
        outputs[COD4 / "images" / (loading["image"] + ".iwi")] = image_bytes
    return outputs


def fallback_outputs(fallback, template, properties):
    """The question-mark placeholder material, encoded losslessly from its recorded source."""
    source = ROOT / fallback["source"]
    if hashlib.sha256(source.read_bytes()).hexdigest() != fallback["sourceSHA256"]:
        raise ValueError("Missing-image placeholder source does not match its checksum")
    with Image.open(source) as original:
        image = original.convert("RGBA").resize(
            (fallback["width"], fallback["height"]), Image.Resampling.LANCZOS
        )
    encoded_mips = [mip.tobytes("raw", "BGRA") for mip in mipmaps(image)]
    image_bytes = encode_iwi(
        image.width, image.height, encoded_mips, IWI_FORMAT_RGBA, flags=IWI_PREVIEW_FLAGS
    )
    if hashlib.sha256(image_bytes).hexdigest() != fallback["imageSHA256"]:
        raise ValueError("Missing-image placeholder encoding does not match its checksum")
    name = fallback["material"]
    return {
        COD4 / "images" / (name + ".iwi"): image_bytes,
        COD4 / "materials" / name: build_material(template, name, image.size),
        COD4 / "material_properties" / name: properties,
    }


def technique_outputs():
    """Technique files for the sheet shader, the same 2D setup the flag atlas uses."""
    technique = (
        "{\n"
        '    stateMap "default2d";\n'
        '    vertexShader 1.1 "vertcol_simple.hlsl"\n'
        "    {\n"
        "    }\n"
        f'    pixelShader 2.0 "{SHADER_NAME}"\n'
        "    {\n"
        "        colorMapSampler = material.colorMap;\n"
        "    }\n"
        "    vertex.position = code.position;\n"
        "    vertex.color[0] = code.color;\n"
        "    vertex.texcoord[0] = code.texcoord[0];\n"
        "}\n"
    )
    techset = '"unlit":\n ' + SHADER_NAME + ";\n"
    return {
        COD4 / "techniques" / (SHADER_NAME + ".tech"): technique.encode(),
        COD4 / "techsets" / (SHADER_NAME + ".techset"): techset.encode(),
        COD4 / "techsets/sm2" / (SHADER_NAME + ".techset"): techset.encode(),
    }


def mod_csv_with_materials(material_names):
    """Add any missing material lines to mod.csv, keeping every existing line."""
    csv_path = COD4 / "mod.csv"
    manifest_text = csv_path.read_text()
    existing_lines = manifest_text.splitlines()
    for material_name in material_names:
        line = "material," + material_name
        if line not in existing_lines:
            manifest_text += line + "\n"
            existing_lines.append(line)
    return manifest_text.encode()


def server_preview_list(manifest):
    """GSC that gives the server each map's cell, from the same manifest as the sheets.

    A client draws the engine's placeholder for a material it does not have, so the
    server must only name cells that exist and use the generic map picture otherwise.
    """
    lines = [
        "// Generated by client-mod/source/build_map_previews.py from",
        "// client-mod/source/map_previews.json; do not edit by hand.",
        "",
        "// Cells on one preview sheet; a map's sheet is its cell divided by this.",
        "cellsPerSheet()",
        "{",
        f"    return {CELLS_PER_SHEET};",
        "}",
        "",
        "// The map's cell across all preview sheets, counted from 0, or undefined when",
        "// the client mod has no preview for the map.",
        "previewCell(mapName)",
        "{",
        "    if (!isDefined(level.mapPreviewCells))",
        "    {",
        "        cells = [];",
    ]
    for entry in manifest["maps"]:
        lines.append(f'        cells["{entry["map"]}"] = {entry["cell"]};')
    lines += [
        "        level.mapPreviewCells = cells;",
        "    }",
        "    return level.mapPreviewCells[mapName];",
        "}",
        "",
    ]
    return "\n".join(lines).encode()


def build(usermaps):
    """Validate and pack every preview, then write all generated files together."""
    manifest = read_manifest()
    template = load_material_template()
    properties = (COD4 / "material_properties/opencj_rank_1").read_bytes()
    outputs = fallback_outputs(manifest["fallback"], template, properties)
    outputs.update(loading_screen_outputs(manifest["maps"]))
    with worker_pool() as pool:
        sheets = build_sheets(manifest["maps"], usermaps, pool)
    material_names = [manifest["fallback"]["material"]]
    total_payload_bytes = 0
    for sheet_index, (image_bytes, payload_bytes, lowest_db) in sheets.items():
        name = SHEET_MATERIAL_PREFIX + str(sheet_index)
        outputs[COD4 / "images" / (name + ".iwi")] = image_bytes
        outputs[COD4 / "materials" / name] = build_material(
            template, name, (SHEET_WIDTH_PX, SHEET_HEIGHT_PX), technique_name=SHADER_NAME
        )
        outputs[COD4 / "material_properties" / name] = properties
        material_names.append(name)
        total_payload_bytes += payload_bytes
        print(f"Sheet {sheet_index}: lowest cell quality {lowest_db:.1f} dB")
    outputs.update(technique_outputs())
    outputs[COD4 / "mod.csv"] = mod_csv_with_materials(material_names)
    outputs[SERVER_PREVIEW_LIST] = server_preview_list(manifest)
    for path, content in outputs.items():
        path.write_bytes(content)
    print(
        f"Packed {len(manifest['maps'])} previews into {len(sheets)} sheets; "
        f"{total_payload_bytes} texture bytes"
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--usermaps", type=Path, help="folder holding the installed map archives")
    parser.add_argument(
        "--server-list", action="store_true", help="only rewrite the server's cell list"
    )
    parser.add_argument(
        "--loading-screens",
        action="store_true",
        help="only rewrite the capture maps' loading-screen images",
    )
    options = parser.parse_args()
    if options.server_list:
        SERVER_PREVIEW_LIST.write_bytes(server_preview_list(read_manifest()))
        print("Wrote the server preview list.")
        return
    if options.loading_screens:
        for path, content in loading_screen_outputs(read_manifest()["maps"]).items():
            path.write_bytes(content)
        print("Wrote the capture maps' loading-screen images.")
        return
    if options.usermaps is None:
        parser.error("--usermaps is required to build the sheets")
    build(options.usermaps)


if __name__ == "__main__":
    main()
