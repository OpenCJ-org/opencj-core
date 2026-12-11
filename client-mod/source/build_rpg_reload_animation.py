"""Write the RPG reload animation without its camera motion.

The stock viewmodel_rpg_reload animates the tag_camera bone, and the client moves the
player's view with that bone. OpenCJ's short reload plays the animation several times
faster, which turns that small camera sway into a jolt. This script copies the stock
animation and renames its tag_camera track to a bone the view model does not have, so
the client ignores it. The arms, launcher and rocket keep their stock motion.

Usage:
    python build_rpg_reload_animation.py --stock-animation <Mod Tools>/raw/xanim/viewmodel_rpg_reload
"""

import argparse
from pathlib import Path

CLIENT_MOD_COD4 = Path(__file__).resolve().parents[1] / "cod4"
OUTPUT_ANIMATION = CLIENT_MOD_COD4 / "xanim" / "viewmodel_rpg_reload_nocamera"
CAMERA_BONE_NAME = b"tag_camera"
# Same length as CAMERA_BONE_NAME: the bone name table is read in place, so a rename of
# a different length would shift every following byte of the file.
UNUSED_BONE_NAME = b"tag_unused"


def find_bone_name(animation, bone_name):
    """Return the offset of the one null-terminated bone name, or fail."""
    terminated_name = bone_name + b"\0"
    offsets = []
    search_start = 0
    while True:
        offset = animation.find(terminated_name, search_start)
        if offset < 0:
            break
        is_name_start = offset == 0 or animation[offset - 1] == 0
        if is_name_start:
            offsets.append(offset)
        search_start = offset + 1
    if len(offsets) != 1:
        raise ValueError(f"Expected one {bone_name.decode()} bone name, found {len(offsets)}")
    return offsets[0]


def remove_camera_motion(stock_animation):
    """Return the stock animation bytes with the camera track renamed to an unused bone."""
    if len(CAMERA_BONE_NAME) != len(UNUSED_BONE_NAME):
        raise ValueError("Bone names must have the same length")
    if UNUSED_BONE_NAME + b"\0" in stock_animation:
        raise ValueError(f"The animation already has a {UNUSED_BONE_NAME.decode()} bone")
    camera_offset = find_bone_name(stock_animation, CAMERA_BONE_NAME)
    animation = bytearray(stock_animation)
    animation[camera_offset:camera_offset + len(UNUSED_BONE_NAME)] = UNUSED_BONE_NAME
    return bytes(animation)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--stock-animation", type=Path, required=True)
    options = parser.parse_args()

    stock_animation = options.stock_animation.read_bytes()
    animation = remove_camera_motion(stock_animation)

    OUTPUT_ANIMATION.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT_ANIMATION.write_bytes(animation)
    print(f"Wrote {OUTPUT_ANIMATION} ({len(animation)} bytes)")


if __name__ == "__main__":
    main()
