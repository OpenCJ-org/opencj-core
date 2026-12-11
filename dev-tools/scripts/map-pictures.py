"""Review a map's pictures and hide listed ones behind a question mark.

`sheet` draws every picture in a map folder's IWD files into numbered contact
sheets, with an index of each number's checksum, for the add-map review.

`hide` writes zzz_replaced_images.iwd for a map folder. It holds a question mark
under the file name of every picture whose checksum is listed in
dev-tools/setup/hidden-map-pictures.json. The game reads the IWD
files of a map folder only while that map is loaded and lets the last one in name
order win, so this file hides the pictures in that map alone and the map's own
files stay byte-for-byte original.

Requires dev-tools/requirements-art.txt.
"""

import argparse
import hashlib
import json
from pathlib import Path
import re
import struct
import sys
import tempfile
import zipfile

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "client-mod/source"))
from iwi_texture import IWI_DIMENSIONS_OFFSET, decode_iwi, encode_like_original

MANIFEST = ROOT / "dev-tools/setup/hidden-map-pictures.json"
PLACEHOLDER = ROOT / "client-mod/assets/map-replacements/mp_bouncer_training/missing-picture.png"
OVERRIDE_IWD_NAME = "zzz_replaced_images.iwd"
HIDE_REASONS = (
    "nudity or sexual content",
    "realistic gore",
    "hate or abuse joke",
    "obscene gesture",
    "offensive text",
    "drug promotion",
    "mocking a real person",
    "crude or suggestive",
    "political or terror parody",
)
MAP_NAME_PATTERN = re.compile(r"[a-z0-9_]{1,64}")
CHECKSUM_PATTERN = re.compile(r"[0-9a-f]{64}")

SHEET_COLUMNS = 6
SHEET_ROWS = 5
THUMBNAIL_PX = 200
LABEL_HEIGHT_PX = 30
TILE_MARGIN_PX = 4
# Every server must install identical bytes: a player who downloaded the file
# from one server would otherwise download it again from the next.
FIXED_ZIP_TIMESTAMP = (1980, 1, 1, 0, 0, 0)


def sha256_bytes(data):
    return hashlib.sha256(data).hexdigest()


def list_map_pictures(map_folder):
    """Return (IWD name, entry name, bytes) for each picture the map's own IWD files ship.

    A previous override IWD in the folder is skipped: its pictures are ours, not the map's.
    """
    pictures = []
    for iwd_path in sorted(map_folder.glob("*.iwd")):
        if iwd_path.name == OVERRIDE_IWD_NAME:
            continue
        with zipfile.ZipFile(iwd_path) as archive:
            for entry in archive.infolist():
                entry_name = entry.filename.lower()
                if entry_name.startswith("images/") and entry_name.endswith(".iwi"):
                    pictures.append((iwd_path.name, entry.filename, archive.read(entry)))
    return pictures


def load_hidden_pictures(manifest_path):
    """Read and validate the hidden-picture list; return its entries keyed by checksum."""
    manifest = json.loads(manifest_path.read_text())
    if manifest.get("version") != 1 or not isinstance(manifest.get("pictures"), list):
        raise ValueError(str(manifest_path) + ": expected version 1 with a pictures list")
    hidden_by_checksum = {}
    for entry in manifest["pictures"]:
        checksum = entry.get("sha256", "")
        maps = entry.get("maps")
        if not CHECKSUM_PATTERN.fullmatch(checksum):
            raise ValueError("Invalid picture checksum: " + repr(checksum))
        if checksum in hidden_by_checksum:
            raise ValueError("Picture listed twice: " + checksum)
        if entry.get("reason") not in HIDE_REASONS:
            raise ValueError(checksum + ": reason must be one of " + ", ".join(HIDE_REASONS))
        if not isinstance(maps, list) or not maps:
            raise ValueError(checksum + ": needs the maps it was reviewed in")
        for map_name in maps:
            if not isinstance(map_name, str) or not MAP_NAME_PATTERN.fullmatch(map_name):
                raise ValueError(checksum + ": invalid map name " + repr(map_name))
        hidden_by_checksum[checksum] = entry
    return hidden_by_checksum


def fit_placeholder(placeholder, width, height):
    """Centre the square question mark on its own background colour at any aspect ratio."""
    background_colour = placeholder.getpixel((0, 0))
    canvas = Image.new("RGB", (width, height), background_colour)
    side = min(width, height)
    question_mark = placeholder.resize((side, side), Image.Resampling.LANCZOS)
    canvas.paste(question_mark, ((width - side) // 2, (height - side) // 2))
    return canvas


def build_replacements(map_folder, hidden_by_checksum, placeholder):
    """Return {entry name: question-mark texture} for the map's hidden pictures.

    Raises ValueError, before anything is written, when a picture the list names
    for this map is missing: the folder then holds a different version of the map,
    which needs a new review rather than a partial override.
    """
    map_name = map_folder.name
    expected = set()
    for checksum, entry in hidden_by_checksum.items():
        if map_name in entry["maps"]:
            expected.add(checksum)

    replacements = {}
    replaced_names = set()
    found = set()
    for iwd_name, entry_name, data in list_map_pictures(map_folder):
        checksum = sha256_bytes(data)
        if checksum not in hidden_by_checksum:
            continue
        found.add(checksum)
        # File lookups ignore case, so one replacement covers every spelling of a name.
        if entry_name.lower() in replaced_names:
            continue
        width, height = struct.unpack_from("<HH", data, IWI_DIMENSIONS_OFFSET)
        if width == 0 or height == 0:
            raise ValueError(iwd_name + ":" + entry_name + " has no pixels")
        image = fit_placeholder(placeholder, width, height)
        replacements[entry_name] = encode_like_original(image, data)
        replaced_names.add(entry_name.lower())

    missing = expected - found
    if missing:
        raise ValueError(
            map_name + " is missing " + str(len(missing)) + " reviewed picture(s); "
            + "this looks like another version of the map, so review it again"
        )
    return replacements


def write_override_iwd(replacements, output_path):
    """Write the override IWD reproducibly through a temporary file, then move it into place."""
    with tempfile.NamedTemporaryFile(
        dir=output_path.parent, prefix=".override-", suffix=".iwd", delete=False
    ) as temporary:
        candidate = Path(temporary.name)
    try:
        with zipfile.ZipFile(candidate, "w") as archive:
            for entry_name in sorted(replacements):
                info = zipfile.ZipInfo(entry_name, FIXED_ZIP_TIMESTAMP)
                info.compress_type = zipfile.ZIP_DEFLATED
                info.external_attr = 0o644 << 16
                archive.writestr(info, replacements[entry_name], compresslevel=9)
        with zipfile.ZipFile(candidate) as archive:
            if archive.testzip() is not None or sorted(archive.namelist()) != sorted(replacements):
                raise ValueError("The written override IWD did not read back correctly")
        candidate.chmod(0o644)
        candidate.replace(output_path)
    finally:
        candidate.unlink(missing_ok=True)


def hide_pictures(map_folder, output_folder, manifest_path=MANIFEST):
    """Build the map's override IWD in output_folder; return the replaced entry names.

    When no listed picture is in the map, nothing is written and the list is empty.
    """
    hidden_by_checksum = load_hidden_pictures(manifest_path)
    with Image.open(PLACEHOLDER) as source:
        placeholder = source.convert("RGB")
    replacements = build_replacements(map_folder, hidden_by_checksum, placeholder)
    if not replacements:
        return []
    output_folder.mkdir(parents=True, exist_ok=True)
    write_override_iwd(replacements, output_folder / OVERRIDE_IWD_NAME)
    return sorted(replacements)


def draw_tile(number, data, files):
    """Draw one numbered thumbnail, or a visible notice when the picture cannot be decoded."""
    tile = Image.new("RGB", (THUMBNAIL_PX, THUMBNAIL_PX + LABEL_HEIGHT_PX), (24, 24, 24))
    draw = ImageDraw.Draw(tile)
    try:
        picture = decode_iwi(data)
        picture.thumbnail((THUMBNAIL_PX, THUMBNAIL_PX))
        tile.paste(picture, (0, 0))
    except ValueError as error:
        draw.text((6, 6), "cannot decode:\n" + str(error)[:60], fill=(255, 90, 90))
    entry_name = files[0].split(":", 1)[1]
    draw.text((4, THUMBNAIL_PX + 4), str(number) + " " + entry_name[7:-4][:28], fill=(255, 220, 0))
    return tile


def write_contact_sheets(map_folder, output_folder):
    """Save numbered contact sheets of each distinct picture and index.json mapping numbers to checksums."""
    files_by_checksum = {}
    data_by_checksum = {}
    for iwd_name, entry_name, data in list_map_pictures(map_folder):
        checksum = sha256_bytes(data)
        files_by_checksum.setdefault(checksum, []).append(iwd_name + ":" + entry_name)
        data_by_checksum[checksum] = data

    output_folder.mkdir(parents=True, exist_ok=True)
    index = []
    tiles = []
    for number, checksum in enumerate(sorted(files_by_checksum, key=lambda key: files_by_checksum[key][0])):
        files = files_by_checksum[checksum]
        index.append({"number": number, "sha256": checksum, "files": files})
        tiles.append(draw_tile(number, data_by_checksum[checksum], files))

    tile_width = THUMBNAIL_PX + TILE_MARGIN_PX
    tile_height = THUMBNAIL_PX + LABEL_HEIGHT_PX + TILE_MARGIN_PX
    tiles_per_sheet = SHEET_COLUMNS * SHEET_ROWS
    for first in range(0, len(tiles), tiles_per_sheet):
        sheet = Image.new("RGB", (SHEET_COLUMNS * tile_width, SHEET_ROWS * tile_height))
        for position, tile in enumerate(tiles[first:first + tiles_per_sheet]):
            column = position % SHEET_COLUMNS
            row = position // SHEET_COLUMNS
            sheet.paste(tile, (column * tile_width, row * tile_height))
        sheet.save(output_folder / ("sheet" + str(first // tiles_per_sheet + 1) + ".png"))
    (output_folder / "index.json").write_text(json.dumps(index, indent=2) + "\n")
    return len(index)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    sheet_command = commands.add_parser("sheet", help="draw contact sheets of a map's pictures")
    sheet_command.add_argument("map_folder", type=Path)
    sheet_command.add_argument("--output-dir", required=True, type=Path)
    hide_command = commands.add_parser("hide", help="build the map's zzz_replaced_images.iwd")
    hide_command.add_argument("map_folder", type=Path)
    hide_command.add_argument("--output-dir", required=True, type=Path)
    options = parser.parse_args()

    map_folder = options.map_folder.resolve()
    if not (map_folder / (map_folder.name + ".ff")).is_file():
        parser.error("Expected a map folder containing <map>.ff")
    if options.command == "sheet":
        count = write_contact_sheets(map_folder, options.output_dir)
        print("Drew " + str(count) + " distinct pictures into " + str(options.output_dir))
        return
    replaced = hide_pictures(map_folder, options.output_dir)
    if not replaced:
        print(map_folder.name + ": no listed pictures; no override IWD written")
        return
    output = options.output_dir / OVERRIDE_IWD_NAME
    print(map_folder.name + ": " + str(len(replaced)) + " picture(s) hidden in " + str(output)
          + " sha256 " + sha256_bytes(output.read_bytes()))


if __name__ == "__main__":
    main()
