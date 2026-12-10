"""Compose the OpenCJ loading screen backgrounds from installed maps' own loading images.

Each variant is a shard collage of 46 or 47 maps; every map appears in exactly one variant
(source/loading_backgrounds.json). The shards fill the band between the loading screen's header
and its route records, whose cyan lines frame it; a dark title window behind the game's own
centred title text (gametype, map name, mod) keeps that text readable.

The texture holds only that band: the menu draws it between the header and the route records,
so all of its pixels go to the shards. The collage is drawn at twice the design size and scaled
down once, which keeps shard edges and seams crisp.

Run on the source host, passing the installed usermaps folder that holds the map archives:
    python3 source/build_loading_backgrounds.py --usermaps <usermaps>
Every source is checked against its recorded SHA-256 before anything is written. Writes the
runtime images and materials under cod4/, their mod.csv lines, and review previews and the map
list in assets/loading-backgrounds/.

To add a new map, first check a text-free crop (fractions of the image: left top right bottom):
    python3 source/build_loading_backgrounds.py --usermaps <usermaps> --add-map mp_new \
        --crop 0 0 1 0.6 --preview /tmp/mp_new-crop.png
then run the same command without --preview. That records the map's loading image in the
manifest, adds it to the background with the fewest maps (or --variant N) and rebuilds.
"""

from pathlib import Path
import argparse
import hashlib
import io
import json
import random
import re
import zipfile

from PIL import Image, ImageDraw

from build_map_previews import IWI_LOADING_SCREEN_FLAGS, build_material, load_material_template
from iwi_texture import IWI_FORMAT_DXT1, decode_iwi, encode_iwi

ROOT = Path(__file__).resolve().parents[1]
COD4 = ROOT / "cod4"
MANIFEST = ROOT / "source/loading_backgrounds.json"
REVIEW_FOLDER = ROOT / "assets/loading-backgrounds"
MATERIAL_PREFIX = "opencj_loading_"
REVIEW_SIZE = (1280, 720)
DDS_HEADER_BYTES = 128
README = REVIEW_FOLDER / "README.md"
# Map loading images live in the map's IWD; images packed into a fastfile are not read.
LOADING_IMAGE_PATTERN = re.compile(r"images/(loadscreen_[^/]+|[^/]*_load(screen)?[^/]*)\.iwi$", re.IGNORECASE)
PREVIEW_CROP_COLOR = (0, 255, 0)
PREVIEW_CROP_WIDTH = 4
SEAM_COLOR = (5, 9, 11)
SEAM_WIDTH = 7
SUPERSAMPLE = 2
WINDOW_TOP_COLOR = (13, 21, 25)
WINDOW_BOTTOM_COLOR = (5, 9, 11)
# Keep the layout reproducible so a rebuild from the same manifest gives the same image.
LAYOUT_SEED = 11
SEED_JITTER = (0.15, 0.85)


def load_manifest():
    """Read the manifest and check that every map is listed once and has a source."""
    manifest = json.loads(MANIFEST.read_text())
    seen = set()
    for variant in manifest["variants"]:
        for map_name in variant:
            if map_name in seen:
                raise ValueError("Map listed in more than one variant: " + map_name)
            if map_name not in manifest["sources"]:
                raise ValueError("Variant map has no source: " + map_name)
            seen.add(map_name)
    unused = set(manifest["sources"]) - seen
    if unused:
        raise ValueError("Sources not used by any variant: " + ", ".join(sorted(unused)))
    return manifest


def load_source(usermaps, map_name, source):
    """Return the verified, cropped loading image of one map."""
    archive_path = usermaps / source["archive"]
    with zipfile.ZipFile(archive_path) as archive:
        iwi_bytes = archive.read(source["member"])
    if hashlib.sha256(iwi_bytes).hexdigest() != source["sha256"]:
        raise ValueError("Loading image changed since it was selected: " + map_name)
    image = decode_iwi(iwi_bytes)
    left, top, right, bottom = source["crop"]
    crop_box = (
        round(left * image.width),
        round(top * image.height),
        round(right * image.width),
        round(bottom * image.height),
    )
    return image.crop(crop_box)


def cover(image, width, height):
    """Scale to fill width x height without distortion and cut the overflow evenly."""
    scale = max(width / image.width, height / image.height)
    scaled_width = max(width, round(image.width * scale))
    scaled_height = max(height, round(image.height * scale))
    scaled = image.resize((scaled_width, scaled_height), Image.Resampling.LANCZOS)
    left = (scaled_width - width) // 2
    top = (scaled_height - height) // 2
    return scaled.crop((left, top, left + width, top + height))


def shard_seeds(shard_count, compose_width, band_top, band_height, rng):
    """One jittered seed per shard on a grid sized to the band, dropping spare cells at random."""
    band_aspect = compose_width / band_height
    columns = max(1, round((shard_count * band_aspect) ** 0.5))
    rows = -(-shard_count // columns)
    cells = [(column, row) for row in range(rows) for column in range(columns)]
    for spare in rng.sample(cells, len(cells) - shard_count):
        cells.remove(spare)
    seeds = []
    for column, row in cells:
        seed_x = (column + rng.uniform(*SEED_JITTER)) * compose_width / columns
        seed_y = band_top + (row + rng.uniform(*SEED_JITTER)) * band_height / rows
        seeds.append((seed_x, seed_y))
    return seeds


def clip_to_half_plane(polygon, keep_point, other_point):
    """Keep the part of a convex polygon nearer to keep_point than to other_point."""
    normal_x = other_point[0] - keep_point[0]
    normal_y = other_point[1] - keep_point[1]
    middle_x = (keep_point[0] + other_point[0]) / 2
    middle_y = (keep_point[1] + other_point[1]) / 2

    def signed_distance(point):
        return (point[0] - middle_x) * normal_x + (point[1] - middle_y) * normal_y

    clipped = []
    for index, current in enumerate(polygon):
        following = polygon[(index + 1) % len(polygon)]
        current_distance = signed_distance(current)
        following_distance = signed_distance(following)
        if current_distance <= 0:
            clipped.append(current)
        if (current_distance < 0) != (following_distance < 0):
            fraction = current_distance / (current_distance - following_distance)
            clipped.append(
                (
                    current[0] + fraction * (following[0] - current[0]),
                    current[1] + fraction * (following[1] - current[1]),
                )
            )
    return clipped


def shard_cells(seeds, band_box):
    """The Voronoi cell of every seed inside the band, as polygons."""
    left, top, right, bottom = band_box
    cells = []
    for seed in seeds:
        cell = [(left, top), (right, top), (right, bottom), (left, bottom)]
        for other in seeds:
            if other is not seed and cell:
                cell = clip_to_half_plane(cell, seed, other)
        cells.append(cell)
    return cells


def draw_inner_edges(draw, polygon, band_top, band_bottom, color, width):
    """Outline a polygon except along the band's top and bottom, where the menu draws its lines."""
    for index, start in enumerate(polygon):
        end = polygon[(index + 1) % len(polygon)]
        on_band_edge = any(
            abs(start[1] - edge_y) < 1 and abs(end[1] - edge_y) < 1 for edge_y in (band_top, band_bottom)
        )
        if not on_band_edge:
            draw.line([start, end], fill=color, width=width)
            # Round joints: a dot at each corner hides the gaps between thick line ends.
            radius = width // 2
            draw.ellipse([end[0] - radius, end[1] - radius, end[0] + radius, end[1] + radius], fill=color)


def vertical_gradient(size, top_color, bottom_color):
    """An image fading from top_color at the top to bottom_color at the bottom."""
    width, height = size
    column = Image.new("RGB", (1, height))
    for row in range(height):
        share = row / max(1, height - 1)
        column.putpixel(
            (0, row),
            tuple(round(top + (bottom - top) * share) for top, bottom in zip(top_color, bottom_color)),
        )
    return column.resize((width, height))


def compose_variant(crops, compose_size, band, title_window):
    """Draw the full-screen collage at SUPERSAMPLE times compose_size; returns an RGB image.

    band holds the top and bottom of the shard area as fractions of the height; outside it the
    image is dark. title_window is a polygon in fractions of the image, drawn as an empty shard.
    """
    compose_width = compose_size[0] * SUPERSAMPLE
    compose_height = compose_size[1] * SUPERSAMPLE
    band_top = round(compose_height * band[0])
    band_bottom = round(compose_height * band[1])
    seam_width = SEAM_WIDTH * SUPERSAMPLE + 1
    rng = random.Random(LAYOUT_SEED)
    seeds = shard_seeds(len(crops), compose_width, band_top, band_bottom - band_top, rng)
    cells = shard_cells(seeds, (0, band_top, compose_width, band_bottom))

    image = Image.new("RGB", (compose_width, compose_height), SEAM_COLOR)
    for crop, cell in zip(crops, cells):
        if len(cell) < 3:
            raise ValueError("A shard has no area; check the seed layout")
        left = int(min(x for x, _ in cell))
        top = int(min(y for _, y in cell))
        right = int(max(x for x, _ in cell)) + 1
        bottom = int(max(y for _, y in cell)) + 1
        mask = Image.new("L", (compose_width, compose_height), 0)
        ImageDraw.Draw(mask).polygon(cell, fill=255)
        piece = Image.new("RGB", (compose_width, compose_height))
        piece.paste(cover(crop, right - left, bottom - top), (left, top))
        image.paste(piece, (0, 0), mask)

    draw = ImageDraw.Draw(image)
    for cell in cells:
        draw_inner_edges(draw, cell, band_top, band_bottom, SEAM_COLOR, seam_width)

    window = [(x * compose_width, y * compose_height) for x, y in title_window]
    # A window corner meant to sit on the band edge snaps to it, so no sliver of shards shows.
    window = [(x, band_top if abs(y - band_top) < 2 * SUPERSAMPLE else y) for x, y in window]
    window_mask = Image.new("L", image.size, 0)
    ImageDraw.Draw(window_mask).polygon(window, fill=255)
    fill = vertical_gradient(image.size, WINDOW_TOP_COLOR, WINDOW_BOTTOM_COLOR)
    image = Image.composite(fill, image, window_mask)
    # A thin bright edge does not survive DXT1 (it breaks into dots), so the window keeps
    # only the dark seam that every shard has.
    draw_inner_edges(ImageDraw.Draw(image), window, band_top, band_bottom, SEAM_COLOR, seam_width)
    return image


def band_texture(collage, band, image_size):
    """Cut the shard band out of the full-screen collage and scale it to the texture size once."""
    band_top = round(collage.height * band[0])
    band_bottom = round(collage.height * band[1])
    band_image = collage.crop((0, band_top, collage.width, band_bottom))
    return band_image.resize(tuple(image_size), Image.Resampling.LANCZOS)


def encode_background(texture):
    """Encode the band texture as DXT1 without mips; the menu stretches it back over the band."""
    output = io.BytesIO()
    texture.save(output, format="DDS", pixel_format="DXT1")
    dds = output.getvalue()
    return encode_iwi(
        texture.width,
        texture.height,
        [dds[DDS_HEADER_BYTES:]],
        IWI_FORMAT_DXT1,
        flags=IWI_LOADING_SCREEN_FLAGS,
    )


def prepare_outputs(manifest, usermaps):
    """Build every image, material and manifest line in memory before writing any file."""
    template = load_material_template()
    properties = (COD4 / "material_properties/opencj_rank_1").read_bytes()
    outputs = {}
    material_lines = []
    for variant_number, variant in enumerate(manifest["variants"], start=1):
        crops = [load_source(usermaps, map_name, manifest["sources"][map_name]) for map_name in variant]
        collage = compose_variant(
            crops, manifest["composeSize"], manifest["shardBand"], manifest["titleWindow"]
        )
        material_name = MATERIAL_PREFIX + str(variant_number)
        texture = band_texture(collage, manifest["shardBand"], manifest["imageSize"])
        outputs[COD4 / "images" / (material_name + ".iwi")] = encode_background(texture)
        outputs[COD4 / "materials" / material_name] = build_material(
            template, material_name, tuple(manifest["imageSize"])
        )
        outputs[COD4 / "material_properties" / material_name] = properties
        material_lines.append("material," + material_name)
        review = io.BytesIO()
        collage.resize(REVIEW_SIZE, Image.Resampling.LANCZOS).save(review, format="JPEG", quality=90)
        outputs[REVIEW_FOLDER / ("variant-" + str(variant_number) + ".jpg")] = review.getvalue()

    csv_path = COD4 / "mod.csv"
    manifest_text = csv_path.read_text()
    existing_lines = manifest_text.splitlines()
    for line in material_lines:
        if line not in existing_lines:
            manifest_text += line + "\n"
    outputs[csv_path] = manifest_text.encode()
    return outputs


def find_loading_image(usermaps, map_name):
    """Return (archive path, member name, image bytes) of a map's loading image in its IWDs."""
    for archive_path in sorted((usermaps / map_name).glob("*.iwd")):
        with zipfile.ZipFile(archive_path) as archive:
            members = [member for member in archive.namelist() if LOADING_IMAGE_PATTERN.search(member)]
            # Prefer an image named after the map, then a loadscreen_ image.
            members.sort(key=lambda member: (map_name not in member.lower(), "loadscreen" not in member.lower()))
            if members:
                return archive_path, members[0], archive.read(members[0])
    raise ValueError("No loading image found in the IWDs of " + map_name)


def check_crop(crop):
    """A crop is left, top, right, bottom as fractions of the image, with some area."""
    left, top, right, bottom = crop
    inside = all(0 <= value <= 1 for value in crop)
    if not inside or left >= right or top >= bottom:
        raise ValueError("Crop must be left top right bottom between 0 and 1, with left < right and top < bottom")


def write_crop_preview(usermaps, map_name, crop, preview_path):
    """Save the map's loading image with the crop outlined, to check that no text is inside."""
    _, _, iwi_bytes = find_loading_image(usermaps, map_name)
    image = decode_iwi(iwi_bytes)
    left, top, right, bottom = crop
    box = [left * image.width, top * image.height, right * image.width - 1, bottom * image.height - 1]
    ImageDraw.Draw(image).rectangle(box, outline=PREVIEW_CROP_COLOR, width=PREVIEW_CROP_WIDTH)
    image.save(preview_path)


def add_map(manifest, usermaps, map_name, crop, variant_number):
    """Record a map's loading image and crop, add it to a background and save the manifest.

    Without variant_number the map goes to the background with the fewest maps. Returns the
    background number used. Refuses a map that is already listed.
    """
    if map_name in manifest["sources"]:
        raise ValueError(map_name + " is already in the manifest")
    archive_path, member, iwi_bytes = find_loading_image(usermaps, map_name)
    variants = manifest["variants"]
    if variant_number is None:
        variant_number = min(range(1, len(variants) + 1), key=lambda number: len(variants[number - 1]))
    if not 1 <= variant_number <= len(variants):
        raise ValueError("Background number must be between 1 and " + str(len(variants)))
    manifest["sources"][map_name] = {
        "archive": archive_path.relative_to(usermaps).as_posix(),
        "member": member,
        "sha256": hashlib.sha256(iwi_bytes).hexdigest(),
        "crop": list(crop),
    }
    variants[variant_number - 1].append(map_name)
    MANIFEST.write_text(json.dumps(manifest, indent=2) + "\n")
    return variant_number


def review_readme(manifest):
    """The review folder's README: what the backgrounds are and which maps each one uses."""
    lines = [
        "# Loading screen backgrounds",
        "",
        "Five shard collages shown between the map loading screen's header and its route records; the",
        "server picks one at random for each map load and each player joining. A dark window in the upper",
        "middle keeps the game's own title text (gametype, map name, mod) readable. Each is built from the",
        "maps' own loading images, cropped so their titles and credits do not show. Every map appears in",
        "exactly one background.",
        "",
        "`source/build_loading_backgrounds.py` rebuilds them and adds new maps; its docstring shows how.",
        "It checks each source against the SHA-256 recorded in `source/loading_backgrounds.json`, so a",
        "changed map package stops the build instead of silently changing the artwork. The previews here",
        "are review copies; the game uses `cod4/images/opencj_loading_<n>.iwi`. This file is generated.",
        "",
        "The images belong to the maps' authors. Credit for each map stays with that map; the maps used",
        "are listed below.",
        "",
    ]
    for number, variant in enumerate(manifest["variants"], start=1):
        names = ", ".join(name[3:] if name.startswith("mp_") else name for name in variant)
        lines += ["## Background " + str(number) + " (" + str(len(variant)) + " maps)", "", names, ""]
    return "\n".join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--usermaps", type=Path, required=True, help="folder holding the installed map archives")
    parser.add_argument("--add-map", help="add this map's loading image before building, such as mp_new")
    parser.add_argument("--crop", type=float, nargs=4, metavar=("LEFT", "TOP", "RIGHT", "BOTTOM"),
                        help="text-free part of the new map's image, as fractions from 0 to 1")
    parser.add_argument("--variant", type=int, help="background for the new map (default: the one with fewest maps)")
    parser.add_argument("--preview", type=Path, help="only save the new map's image with its crop outlined")
    arguments = parser.parse_args()
    manifest = load_manifest()
    if arguments.add_map:
        if arguments.crop is None:
            parser.error("--add-map needs --crop")
        check_crop(arguments.crop)
        if arguments.preview:
            write_crop_preview(arguments.usermaps, arguments.add_map, arguments.crop, arguments.preview)
            print("Saved the crop preview to", arguments.preview, "- nothing else changed.")
            return
        variant_number = add_map(manifest, arguments.usermaps, arguments.add_map, arguments.crop, arguments.variant)
        print("Added", arguments.add_map, "to background", variant_number)
        manifest = load_manifest()
    outputs = prepare_outputs(manifest, arguments.usermaps)
    outputs[README] = review_readme(manifest).encode()
    REVIEW_FOLDER.mkdir(exist_ok=True)
    for path, content in outputs.items():
        path.write_bytes(content)
    print("Wrote", len(manifest["variants"]), "loading backgrounds from", len(manifest["sources"]), "maps.")


if __name__ == "__main__":
    main()
