"""Package native-resolution sky tiles and cropped CoD4 menu animation layers.

Requires Pillow with DXT5 DDS encoding. The renderer supplies a fixed full-size
background, cropped RGBA frames and their full-canvas pixel bounds in render.json.
"""

import argparse
import hashlib
import io
import json
from pathlib import Path
import struct

from PIL import Image
from PIL import ImageChops

from build_notification_glow import build_material
from iwi_texture import IWI_FORMAT_DXT5, IWI_FORMAT_RGBA, encode_iwi

CLIENT = Path(__file__).resolve().parents[1]
COD4 = CLIENT / "cod4"
SHADER_NAME = "opencj_menu_video"
CANVAS_SIZE = (2560, 1440)
ATLAS_SIDE_PX = 2048
BACKGROUND_TILE_SIDE_PX = 1024
GUTTER_PX = 4
CELL_QUANTUM_PX = 8
MAX_PAGE_COUNT = 48
# The blue vertex byte holds a three-bit column index and five-bit frame index.
MAX_PAGE_COLUMNS = 8
MAX_PAGE_FRAMES = 32
MAX_FRAME_COUNT = 216
MAX_FRAMES_PER_SECOND = 60
# Loaded one at a time through the stock IWI reader's 6 MiB temporary buffer.
IMAGE_SCRATCH_LIMIT_BYTES = 6 * 1024 * 1024
IWI_UI_FLAGS = 0xC3  # No picmip, no mipmaps, clamp U and V.
DDS_HEADER_BYTES = 128
DDS_FOURCC_OFFSET = 84
MATERIAL_STRING_POINTER_OFFSETS = (0, 4, 64, 72)
TECHNIQUE_NAME_OFFSET = 76
UI_HEIGHT = 480
UI_WIDTH = 640


def digest(content):
    return hashlib.sha256(content).hexdigest()


def read_inputs(directory, fps):
    """Reject partial, resized or mixed renders before publishing any generated asset."""
    record = json.loads((directory / "render.json").read_text())
    if record.get("layer_format") != "fixed-sky-cropped-rgba-v1":
        raise ValueError("Expected the renderer's cropped RGBA layer format")
    if (record.get("width"), record.get("height")) != CANVAS_SIZE:
        raise ValueError("The complete render canvas must be 2560x1440")
    frame_count = record["frame_count"]
    if not 1 <= frame_count <= MAX_FRAME_COUNT or record["fps"] != fps:
        raise ValueError("Frame count or FPS does not match the delivery profile")
    layers = record["layers"]
    if len(layers) != frame_count or record["frame_step"] != 1:
        raise ValueError("A complete contiguous render is required")
    entries = []
    for index, layer in enumerate(layers):
        filename = f"frame_{index:04d}.png"
        if layer["frame"] != index or layer["file"] != filename:
            raise ValueError("Layer numbering must start at zero without gaps")
        bounds = layer["bounds"]
        if len(bounds) != 4 or any(type(value) is not int for value in bounds):
            raise ValueError(f"Invalid native pixel bounds: {filename}")
        left, top, right, bottom = bounds
        if not (0 <= left < right <= CANVAS_SIZE[0] and 0 <= top < bottom <= CANVAS_SIZE[1]):
            raise ValueError(f"Layer leaves the native canvas: {filename}")
        content = (directory / filename).read_bytes()
        with Image.open(io.BytesIO(content)) as image:
            if image.mode != "RGBA" or image.size != (right - left, bottom - top):
                raise ValueError(f"Layer pixels do not match their native bounds: {filename}")
        entries.append({"frame": index, "file": filename, "bounds": bounds, "sha256": digest(content)})
    background_bytes = (directory / "background.png").read_bytes()
    with Image.open(io.BytesIO(background_bytes)) as image:
        if image.size != CANVAS_SIZE:
            raise ValueError("Background must retain its native 2560x1440 pixels")
        background = image.convert("RGBA")
        if background.getextrema()[3] != (255, 255):
            raise ValueError("The fixed background must be opaque")
    return entries, background, digest(background_bytes)


def group_bounds(entries):
    return [min(entry["bounds"][0] for entry in entries),
            min(entry["bounds"][1] for entry in entries),
            max(entry["bounds"][2] for entry in entries),
            max(entry["bounds"][3] for entry in entries)]


def page_layout(bounds):
    """Encode each page's cell dimensions in vertex RGB as multiples of eight pixels."""
    left, top, right, bottom = bounds
    width = right - left + 2 * GUTTER_PX
    height = bottom - top + 2 * GUTTER_PX
    cell_width = (width + CELL_QUANTUM_PX - 1) // CELL_QUANTUM_PX * CELL_QUANTUM_PX
    cell_height = (height + CELL_QUANTUM_PX - 1) // CELL_QUANTUM_PX * CELL_QUANTUM_PX
    if max(cell_width, cell_height) > 255 * CELL_QUANTUM_PX:
        return None
    columns = min(ATLAS_SIDE_PX // cell_width, MAX_PAGE_COLUMNS)
    rows = ATLAS_SIDE_PX // cell_height
    return {"cell_size": [cell_width, cell_height], "columns": columns,
            "capacity": min(columns * rows, MAX_PAGE_FRAMES),
            "bounds": [left, top, left + cell_width - 2 * GUTTER_PX,
                       top + cell_height - 2 * GUTTER_PX]}


def plan_pages(entries):
    """Group nearby frames at full pixel density, stopping before a page would overflow."""
    pages = []
    first = 0
    while first < len(entries):
        end = first
        accepted = None
        while end < len(entries):
            layout = page_layout(group_bounds(entries[first:end + 1]))
            if layout is None or end - first + 1 > layout["capacity"]:
                break
            accepted = layout
            end += 1
        if accepted is None:
            raise ValueError(f"Frame {first} cannot fit a bounded native-resolution page")
        accepted.update({"first_frame": first, "end_frame": end})
        pages.append(accepted)
        first = end
    return pages


def extend_transparent_color(image):
    """Carry nearby RGB into transparent texels without changing the coverage alpha."""
    alpha = image.getchannel("A")
    expanded = image.copy()
    for _ in range(GUTTER_PX):
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            shifted = Image.new("RGBA", expanded.size)
            shifted.paste(expanded, (dx, dy))
            empty = expanded.getchannel("A").point(lambda value: 255 if value == 0 else 0)
            covered = shifted.getchannel("A").point(lambda value: 255 if value else 0)
            expanded.paste(shifted, (0, 0), ImageChops.multiply(empty, covered))
    expanded.putalpha(alpha)
    return expanded


def encode_image(image, compressed):
    if compressed:
        output = io.BytesIO()
        image.save(output, format="DDS", pixel_format="DXT5")
        dds = output.getvalue()
        if dds[DDS_FOURCC_OFFSET:DDS_FOURCC_OFFSET + 4] != b"DXT5":
            raise ValueError("Image encoder did not produce DXT5")
        payload = dds[DDS_HEADER_BYTES:]
        if len(payload) != image.width * image.height:
            raise ValueError("Unexpected DXT5 payload size")
        format_code = IWI_FORMAT_DXT5
    else:
        payload = image.tobytes("raw", "BGRA")
        format_code = IWI_FORMAT_RGBA
    content = encode_iwi(image.width, image.height, [payload], format_code, flags=IWI_UI_FLAGS)
    if len(content) >= IMAGE_SCRATCH_LIMIT_BYTES:
        raise ValueError("Menu image exceeds the native image loader buffer")
    return content


def video_material(template, material_name, dimensions):
    material = bytearray(build_material(template, material_name, dimensions))
    old_technique = b"2d\0"
    end = TECHNIQUE_NAME_OFFSET + len(old_technique)
    if material[TECHNIQUE_NAME_OFFSET:end] != old_technique:
        raise ValueError("Video material template must use the 2d technique")
    technique = SHADER_NAME.encode("ascii") + b"\0"
    growth = len(technique) - len(old_technique)
    for offset in MATERIAL_STRING_POINTER_OFFSETS:
        pointer = struct.unpack_from("<I", material, offset)[0]
        struct.pack_into("<I", material, offset, pointer + growth)
    return bytes(material[:TECHNIQUE_NAME_OFFSET]) + technique + bytes(material[end:])


def add_page(outputs, image, index, template, properties, compressed):
    name = f"{SHADER_NAME}_{index}"
    outputs[Path("images") / (name + ".iwi")] = encode_image(image, compressed)
    if compressed:
        material = video_material(template, name, image.size)
    else:
        material = build_material(template, name, image.size)
    outputs[Path("materials") / name] = material
    outputs[Path("material_properties") / name] = properties
    return name


def prepare_sky(background, outputs, template, properties):
    """Use small lossless power-of-two tiles; pad only outside the visible canvas."""
    tiles = []
    for top in range(0, background.height, BACKGROUND_TILE_SIDE_PX):
        for left in range(0, background.width, BACKGROUND_TILE_SIDE_PX):
            width = min(BACKGROUND_TILE_SIDE_PX, background.width - left)
            height = min(BACKGROUND_TILE_SIDE_PX, background.height - top)
            tile_width = 1 << (width - 1).bit_length()
            tile_height = 1 << (height - 1).bit_length()
            tile = Image.new("RGBA", (tile_width, tile_height), (0, 0, 0, 255))
            tile.paste(background.crop((left, top, left + width, top + height)), (0, 0))
            if height < tile_height:
                edge = tile.crop((0, height - 1, tile_width, height))
                tile.paste(edge.resize((tile_width, tile_height - height)), (0, height))
            name = add_page(outputs, tile, len(tiles), template, properties, False)
            tiles.append({"material": name, "bounds": [left, top, left + tile_width, top + tile_height],
                          "image_size": [tile_width, tile_height]})
    return tiles


def prepare_motion(directory, entries, pages, first_image, outputs, template, properties):
    for page_index, page in enumerate(pages):
        atlas = Image.new("RGBA", (ATLAS_SIDE_PX, ATLAS_SIDE_PX))
        cell_width, cell_height = page["cell_size"]
        left, top, _, _ = page["bounds"]
        for slot, entry in enumerate(entries[page["first_frame"]:page["end_frame"]]):
            content = (directory / entry["file"]).read_bytes()
            if digest(content) != entry["sha256"]:
                raise ValueError("A render changed while it was being packaged")
            image = extend_transparent_color(Image.open(io.BytesIO(content)).convert("RGBA"))
            x = slot % page["columns"] * cell_width + GUTTER_PX + entry["bounds"][0] - left
            y = slot // page["columns"] * cell_height + GUTTER_PX + entry["bounds"][1] - top
            atlas.paste(image, (x, y))
            entry.update({"page": page_index, "selector": slot + 1})
        page["material"] = add_page(outputs, atlas, first_image + page_index, template, properties, True)


def menu_rect(bounds):
    left, top, right, bottom = bounds
    scale = UI_HEIGHT / CANVAS_SIZE[1]
    origin_x = (UI_WIDTH - CANVAS_SIZE[0] * scale) / 2
    return " ".join(f"{value:.9f}" for value in
                    (origin_x + left * scale, top * scale, (right - left) * scale, (bottom - top) * scale))


def selector_color(page, alpha):
    red = page["cell_size"][0] // CELL_QUANTUM_PX
    green = page["cell_size"][1] // CELL_QUANTUM_PX
    frame_count = page["end_frame"] - page["first_frame"]
    blue = (frame_count - 1) * MAX_PAGE_COLUMNS + page["columns"] - 1
    channels = " ".join(f"{(value + 0.25) / 255.0:.9f}" for value in (red, green, blue))
    return f"{channels} {alpha}"


def menu_item(name, material, bounds, color, visible, alpha_expression=None):
    alpha = f"    exp forecolor A {alpha_expression}\n" if alpha_expression else ""
    return f"""itemDef
{{
    name {name}
    rect {menu_rect(bounds)} HORIZONTAL_ALIGN_DEFAULT VERTICAL_ALIGN_DEFAULT
    style WINDOW_STYLE_SHADER
    background "{material}"
    forecolor {color}
{alpha}    visible when ({visible})
    decoration
}}
"""


def menu_include(frame_count, fps, sky, pages, still_frame):
    cycle_ms = round(frame_count * 1000 / fps)
    lines = ["// Generated by build_main_menu_video.py; native pixels, separate sky and moving layers.",
             f"#define MM_VIDEO_CYCLE_MS {cycle_ms}",
             "#define MM_VIDEO_TIME_MS (milliseconds() % MM_VIDEO_CYCLE_MS)"]
    for index, tile in enumerate(sky):
        lines.append(menu_item(f"video_sky_{index}", tile["material"], tile["bounds"], "1 1 1 1", "MM_VISIBLE"))
    still_page = None
    for index, page in enumerate(pages):
        first = page["first_frame"]
        end = page["end_frame"]
        first_ms = (first * cycle_ms + frame_count - 1) // frame_count
        end_ms = (end * cycle_ms + frame_count - 1) // frame_count
        condition = (f'MM_VISIBLE && !dvarBool("opencj_menu_still")\n'
                     f'        && MM_VIDEO_TIME_MS >= {first_ms} && MM_VIDEO_TIME_MS < {end_ms}')
        # Keep this arithmetic simple: the legacy linker rewrites nested calls.
        # The shader bounds the selector if the separate clock reads cross a page.
        alpha = (
            f"(((((MM_VIDEO_TIME_MS * {frame_count}) / {cycle_ms}.0) - {first})"
            " + 1.001) / 255.0)"
        )
        lines.append(menu_item(f"video_page_{index}", page["material"], page["bounds"],
                               selector_color(page, "1"), condition, alpha))
        if first <= still_frame < end:
            still_page = page
    alpha = f"{(still_frame - still_page['first_frame'] + 1.25) / 255.0:.9f}"
    lines.append(menu_item("video_still", still_page["material"], still_page["bounds"],
                           selector_color(still_page, alpha), 'MM_VISIBLE && dvarBool("opencj_menu_still")'))
    return "\n".join(lines).encode("utf-8")


def build(input_directory, output_directory, manifest_path, fps, still_frame):
    if not 1 <= fps <= MAX_FRAMES_PER_SECOND:
        raise ValueError("Invalid playback FPS")
    entries, background, background_hash = read_inputs(input_directory, fps)
    if not 0 <= still_frame < len(entries):
        raise ValueError("Paused frame must belong to this clip")
    pages = plan_pages(entries)
    template = (COD4 / "materials/opencj_rank_1").read_bytes()
    properties = (COD4 / "material_properties/opencj_rank_1").read_bytes()
    outputs = {}
    sky = prepare_sky(background, outputs, template, properties)
    image_count = len(sky) + len(pages)
    if image_count > MAX_PAGE_COUNT:
        raise ValueError(f"Native-resolution layers need {image_count} pages; limit is {MAX_PAGE_COUNT}")
    prepare_motion(input_directory, entries, pages, len(sky), outputs, template, properties)
    outputs[Path("ui_mp/opencj_main_video.inc")] = menu_include(len(entries), fps, sky, pages, still_frame)
    for relative in (f"techniques/{SHADER_NAME}.tech", f"techsets/{SHADER_NAME}.techset",
                     f"techsets/sm2/{SHADER_NAME}.techset"):
        outputs[Path(relative)] = (COD4 / relative).read_bytes()
    shader_source = Path(__file__).with_name("menu_video.hlsl").read_bytes()
    manifest = {
        "format_version": 3, "frame_count": len(entries), "fps": fps,
        "duration_seconds": len(entries) / fps, "content_size": list(CANVAS_SIZE),
        "image_count": image_count, "material_count": image_count,
        "motion_page_count": len(pages), "still_frame": still_frame,
        "atlas_size": [ATLAS_SIDE_PX, ATLAS_SIDE_PX], "gutter": GUTTER_PX,
        "cell_quantum": CELL_QUANTUM_PX, "sky": sky, "pages": pages,
        "background_sha256": background_hash, "frames": entries,
        "format": "BGRA8 sky and DXT5 foreground; no mipmaps or picmip; clamp U/V",
        "texture_payload_bytes": sum(len(content) - 28 for path, content in outputs.items() if path.suffix == ".iwi"),
        "generator_sha256": digest(Path(__file__).read_bytes()), "shader_sha256": digest(shader_source),
        "files": {str(path): {"sha256": digest(content), "bytes": len(content)} for path, content in outputs.items()},
    }
    for relative, content in outputs.items():
        destination = output_directory / relative
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_bytes(content)
    manifest_path.parent.mkdir(parents=True, exist_ok=True)
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n")
    print(f"Packed {len(entries)} native 1440p frames into {len(pages)} motion pages and {len(sky)} lossless sky tiles.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input-frames-dir", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--manifest-output", type=Path, required=True)
    parser.add_argument("--fps", type=int, default=24)
    parser.add_argument("--still-frame", type=int, default=10)
    options = parser.parse_args()
    build(options.input_frames_dir, options.output, options.manifest_output, options.fps, options.still_frame)


if __name__ == "__main__":
    main()
