"""Render the bounce hint waypoint and register its material.

The bounce hint is the floating icon that shows a player where the bounce for
their next jump is (server-gsc/opencj/bouncehints.gsc). It is drawn like the
checkpoint waypoint: a white stroke the HUD tints with the route color, over a
black contrast edge. The material is the compiled checkpoint tint material,
renamed, so the icon draws with exactly the same technique and blending.

Requires Pillow and CairoSVG. Run from anywhere:

    python client-mod/source/build_bounce_hint.py
"""

from pathlib import Path
import hashlib
import json
import struct

from build_checkpoint_materials import SUPERSAMPLE_FACTOR, TEXTURE_SIZE_PX
from build_checkpoint_materials import encode_iwi, render_waypoint

CLIENT_ROOT = Path(__file__).resolve().parents[1]
ART_DIRECTORY = CLIENT_ROOT / "assets/bounce-hint"
ASSET_NAME = "opencj_bounce_hint"
# The compiled world-sprite material the checkpoint waypoints draw with.
MATERIAL_TEMPLATE = "opencj_checkpoint_tint"
# Header fields before this offset are fixed-size structure data; the strings
# (name, image name, technique, constant and sampler names) follow it.
MATERIAL_STRINGS_START = 96
POINTER_SIZE_BYTES = 4
WHITE = "#ffffff"


def material_strings(material):
    """Map each string's start offset to its bytes, for the string area."""
    strings = {}
    offset = MATERIAL_STRINGS_START
    while offset < len(material):
        end = material.index(b"\0", offset)
        if end > offset:
            strings[offset] = bytes(material[offset:end])
        offset = end + 1
    return strings


def clone_material(new_name):
    """Rename the template material and shift every stored pointer into its strings.

    A pointer moves by the length change of each renamed string that lies before
    the string it points to. Header pointers that point into the header itself
    stay unchanged.
    """
    template_name = MATERIAL_TEMPLATE.encode("ascii")
    encoded_name = new_name.encode("ascii")
    material = bytearray((CLIENT_ROOT / "cod4/materials" / MATERIAL_TEMPLATE).read_bytes())
    strings = material_strings(material)
    renamed_offsets = []
    for offset, text in strings.items():
        if text == template_name:
            renamed_offsets.append(offset)
    if len(renamed_offsets) != 2:
        raise ValueError("Template must name itself and its image exactly once each")
    if b"colorTint" not in strings.values():
        raise ValueError("Template must keep the colorTint constant the HUD color sets")
    name_growth = len(encoded_name) - len(template_name)
    pointer_count = 0
    for field_offset in range(0, MATERIAL_STRINGS_START, POINTER_SIZE_BYTES):
        target = struct.unpack_from("<I", material, field_offset)[0]
        if target not in strings:
            continue
        renamed_before = sum(1 for offset in renamed_offsets if offset < target)
        struct.pack_into("<I", material, field_offset, target + renamed_before * name_growth)
        pointer_count += 1
    if pointer_count < 5:
        raise ValueError(f"Expected at least five string pointers, found {pointer_count}")
    return bytes(material).replace(template_name, encoded_name)


def register_material():
    """Add the material to mod.csv right after its template, once."""
    csv_path = CLIENT_ROOT / "cod4/mod.csv"
    entries = csv_path.read_text().splitlines()
    entry = "material," + ASSET_NAME
    if entry in entries:
        return
    entries.insert(entries.index("material," + MATERIAL_TEMPLATE) + 1, entry)
    csv_path.write_text("\n".join(entries) + "\n")


def record_file(manifest, path):
    content = path.read_bytes()
    manifest[str(path.relative_to(CLIENT_ROOT))] = {
        "sha256": hashlib.sha256(content).hexdigest(),
        "bytes": len(content),
    }


def main():
    """Build everything in memory before writing any output."""
    texture = render_waypoint((ART_DIRECTORY / "bounce-hint.svg").read_bytes(), WHITE)
    image_bytes = encode_iwi(texture)
    material_bytes = clone_material(ASSET_NAME)

    tga_path = CLIENT_ROOT / "source/texture_source" / (ASSET_NAME + ".tga")
    iwi_path = CLIENT_ROOT / "cod4/images" / (ASSET_NAME + ".iwi")
    material_path = CLIENT_ROOT / "cod4/materials" / ASSET_NAME
    preview_path = ART_DIRECTORY / "bounce-hint.png"
    texture.save(tga_path)
    iwi_path.write_bytes(image_bytes)
    material_path.write_bytes(material_bytes)
    texture.save(preview_path)
    register_material()

    files = {}
    for path in (
        ART_DIRECTORY / "bounce-hint.svg",
        Path(__file__).resolve(),
        tga_path,
        iwi_path,
        material_path,
        preview_path,
    ):
        record_file(files, path)
    manifest = {
        "texture_size_px": TEXTURE_SIZE_PX,
        "supersample_factor": SUPERSAMPLE_FACTOR,
        "format": "CoD4 RGBA, complete mip chain, clamp U/V",
        "material_template": MATERIAL_TEMPLATE,
        "files": files,
    }
    (ART_DIRECTORY / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    print(f"Built {ASSET_NAME}: texture, material and mod.csv entry.")


if __name__ == "__main__":
    main()
