"""Build the vote panel's icons and the generic map picture.

The vote HUD (hud.menu, "Vote" menu) shows a picture cell next to the vote's title:
the map's own preview for a map vote, a clock with a plus for an extension and a
stop sign for ending the map. A check mark marks the player's own ballot. Maps whose
preview does not ship in the mod use the generic map picture, a crop of the
shard collage from the loading screen backgrounds; the map list and the
end-of-map vote use it too (server-gsc/opencj/maps.gsc previewImage).

Icons are cloned from the compiled 2D badge material (opencj_icon_fps_any) like
the mode badges; the generic picture is cloned from the 2D preview material like
the map previews.

Requires Pillow and CairoSVG. Run from anywhere:

    python client-mod/source/build_vote_images.py
"""

from pathlib import Path
import hashlib
import io
import json

import cairosvg
from PIL import Image

from build_map_previews import build_material, load_material_template
from build_mode_icons import MATERIAL_TEMPLATE as ICON_TEMPLATE
from build_mode_icons import clone_badge_material, encode_badge_texture
from iwi_texture import decode_iwi

CLIENT_ROOT = Path(__file__).resolve().parents[1]
COD4 = CLIENT_ROOT / "cod4"
ART_DIRECTORY = CLIENT_ROOT / "assets/vote-icons"
# Icon material name, its SVG and its square texture size in pixels.
ICONS = (
    ("opencj_vote_extend", "extend.svg", 256),
    ("opencj_vote_end", "end.svg", 256),
    ("opencj_vote_check", "check.svg", 128),
)
GENERIC_MATERIAL = "opencj_map_generic"
GENERIC_SOURCE_IMAGE = COD4 / "images/opencj_loading_3.iwi"
# Crop of the shard band, as fractions of the band texture: below the dark title
# window, a region with the 53:30 shape of the vote panel's picture cell. The band
# texture is stretched, so the crop's pixel shape differs from its screen shape.
GENERIC_CROP = (0.40, 0.45, 0.743, 0.987)
# The map list shows the picture at 218 x 120 units (about 490 x 270 pixels at 1080p),
# the vote panel at 53 x 30. 1024 x 512 keeps the large preview sharp, and the mip
# chain keeps the small cell from shimmering.
GENERIC_SIZE_PX = (1024, 512)
PREVIEW_PROPERTIES_TEMPLATE = "opencj_rank_1"


def render_icon(svg_name, size_px):
    """Rasterize one SVG into a square RGBA texture."""
    png = cairosvg.svg2png(
        bytestring=(ART_DIRECTORY / svg_name).read_bytes(),
        output_width=size_px,
        output_height=size_px,
    )
    return Image.open(io.BytesIO(png)).convert("RGBA")


def add_icon_gdt_entry(gdt_text, material_name):
    """Copy the badge template's GDT entry for an icon, right after the template's own.

    The entries sit inside the file's outer braces, so a new one must not be appended
    after the end of the file.
    """
    template_header = '\t"' + ICON_TEMPLATE + '" ( "material.gdf" )\n'
    start = gdt_text.index(template_header)
    end = gdt_text.index("\n\t}\n", start) + len("\n\t}\n")
    block = gdt_text[start:end].replace(ICON_TEMPLATE, material_name)
    return gdt_text[:end] + block + gdt_text[end:]


def generic_map_picture():
    """Crop the generic map picture out of a loading-screen shard band."""
    band = decode_iwi(GENERIC_SOURCE_IMAGE.read_bytes())
    left, top, right, bottom = GENERIC_CROP
    crop = band.crop(
        (
            round(band.width * left),
            round(band.height * top),
            round(band.width * right),
            round(band.height * bottom),
        )
    )
    return crop.resize(GENERIC_SIZE_PX, Image.Resampling.LANCZOS).convert("RGBA")


def prepare_outputs():
    """Build every file in memory, then return them to be written together."""
    outputs = {}
    previews = {}
    gdt_path = CLIENT_ROOT / "source/cod4/source_data/opencj_icons.gdt"
    gdt_text = gdt_path.read_text()
    csv_path = COD4 / "mod.csv"
    csv_lines = csv_path.read_text().splitlines()

    for material_name, svg_name, size_px in ICONS:
        texture = render_icon(svg_name, size_px)
        outputs[COD4 / "images" / (material_name + ".iwi")] = encode_badge_texture(texture)
        outputs[COD4 / "materials" / material_name] = clone_badge_material(material_name)
        tga = io.BytesIO()
        texture.save(tga, format="TGA")
        outputs[CLIENT_ROOT / "source/texture_source" / (material_name + ".tga")] = tga.getvalue()
        previews[material_name] = texture
        header = '\t"' + material_name + '" ( "material.gdf" )\n'
        if header not in gdt_text:
            gdt_text = add_icon_gdt_entry(gdt_text, material_name)
        entry = "material," + material_name
        if entry not in csv_lines:
            csv_lines.insert(csv_lines.index("material," + ICON_TEMPLATE) + 1, entry)

    generic = generic_map_picture()
    outputs[COD4 / "images" / (GENERIC_MATERIAL + ".iwi")] = encode_badge_texture(generic)
    outputs[COD4 / "materials" / GENERIC_MATERIAL] = build_material(
        load_material_template(), GENERIC_MATERIAL, GENERIC_SIZE_PX
    )
    outputs[COD4 / "material_properties" / GENERIC_MATERIAL] = (
        COD4 / "material_properties" / PREVIEW_PROPERTIES_TEMPLATE
    ).read_bytes()
    previews[GENERIC_MATERIAL] = generic
    entry = "material," + GENERIC_MATERIAL
    if entry not in csv_lines:
        csv_lines.append(entry)

    outputs[gdt_path] = gdt_text.encode()
    outputs[csv_path] = ("\n".join(csv_lines) + "\n").encode()
    for material_name, image in previews.items():
        preview = io.BytesIO()
        image.save(preview, format="PNG")
        outputs[ART_DIRECTORY / (material_name + ".png")] = preview.getvalue()
    return outputs


def manifest_for(outputs):
    """Hashes of the inputs and generated files, for review and rebuild checks."""
    files = {}
    inputs = [ART_DIRECTORY / svg_name for _, svg_name, _ in ICONS]
    inputs += [GENERIC_SOURCE_IMAGE, Path(__file__).resolve()]
    for path in inputs:
        content = path.read_bytes()
        files[str(path.relative_to(CLIENT_ROOT))] = hashlib.sha256(content).hexdigest()
    for path, content in sorted(outputs.items()):
        if path.suffix in (".gdt", ".csv"):
            continue
        files[str(path.relative_to(CLIENT_ROOT))] = hashlib.sha256(content).hexdigest()
    return {
        "icons": {name: {"svg": svg, "texture_px": size} for name, svg, size in ICONS},
        "generic_map_picture": {
            "source": str(GENERIC_SOURCE_IMAGE.relative_to(CLIENT_ROOT)),
            "crop_fractions": GENERIC_CROP,
            "texture_px": GENERIC_SIZE_PX,
        },
        "sha256": files,
    }


def main():
    outputs = prepare_outputs()
    manifest = manifest_for(outputs)
    for path, content in outputs.items():
        path.write_bytes(content)
    (ART_DIRECTORY / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    print("Built", len(ICONS), "vote icons and the generic map picture.")


if __name__ == "__main__":
    main()
