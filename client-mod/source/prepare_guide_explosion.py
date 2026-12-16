"""Decode the stock CoD4 explosion textures the guide's RPG picture builds its blast from.

The RPG-7's rockets explode on metal with explosions/default_explosion
(raw/fx/iw_impacts.csv in the Mod Tools): fireball sprites (exp_igc), a larger flash
(explosion_flash_atlas, 2 by 2 frames), sparks (spark_atlas, 4 by 4) and smoke
(smk_white_atlas, 8 by 4). This writes each as an RGBA PNG, alpha kept, into a private
folder for render_guide_pictures.py --explosion-dir. The images are the game's
licensed assets: read them from your own installation and do not commit them.

usage: prepare_guide_explosion.py <game main folder> <output folder>
"""

import argparse
import io
from pathlib import Path
import struct
import sys
import zipfile

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))

import iwi_texture  # noqa: E402

# Archive in the game's main folder holding each image.
IMAGES = {
    "exp_igc": "iw_01.iwd",
    "explosion_flash_atlas": "iw_01.iwd",
    "spark_atlas": "iw_03.iwd",
    "smk_white_atlas": "iw_03.iwd",
}


def decode_with_alpha(iwi_bytes):
    """The largest mip as RGBA; iwi_texture.decode_iwi drops alpha, which the smoke needs."""
    format_code = iwi_bytes[iwi_texture.IWI_FORMAT_OFFSET]
    width, height = struct.unpack_from("<HH", iwi_bytes, iwi_texture.IWI_DIMENSIONS_OFFSET)
    if format_code not in iwi_texture.DXT_FOURCC_BY_FORMAT:
        return iwi_texture.decode_iwi(iwi_bytes).convert("RGBA")
    block_count = max(1, (width + 3) // 4) * max(1, (height + 3) // 4)
    payload_bytes = block_count * iwi_texture.DXT_BLOCK_BYTES_BY_FORMAT[format_code]
    payload = iwi_bytes[len(iwi_bytes) - payload_bytes:]
    container = iwi_texture.dds_container(width, height, iwi_texture.DXT_FOURCC_BY_FORMAT[format_code],
                                          payload_bytes)
    with Image.open(io.BytesIO(container + payload)) as compressed:
        return compressed.convert("RGBA")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("main_folder", type=Path, help="The game's main folder (iw_01.iwd, iw_03.iwd)")
    parser.add_argument("output", type=Path)
    options = parser.parse_args()
    options.output.mkdir(parents=True, exist_ok=True)
    for name, archive in IMAGES.items():
        with zipfile.ZipFile(options.main_folder / archive) as files:
            image = decode_with_alpha(files.read(f"images/{name}.iwi"))
        image.save(options.output / f"{name}.png")
        print(f"{name}: {image.size[0]} x {image.size[1]}")


if __name__ == "__main__":
    main()
