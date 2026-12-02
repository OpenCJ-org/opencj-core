#!/usr/bin/env python3
"""Measure CoD4 menu text in 640x480 virtual units from an Unlinker font dump.

The engine picks a font asset for UI_FONT_DEFAULT and UI_FONT_NORMAL from the
real pixel scale, so one string can have different widths at different screen
heights. This tool repeats that selection and the width calculation for each
requested screen height. It reads font JSON files written by the
OpenAssetTools Unlinker; those files are game assets and stay private.
"""

import argparse
import json
from pathlib import Path
import sys

VIRTUAL_SCREEN_HEIGHT = 480
# R_NormalizedTextScale scales glyphs so a font's pixel height spans 48 units
# at textscale 1.0.
NORMALIZED_FONT_HEIGHT = 48.0
# Default values of ui_smallFont, ui_bigFont and ui_extraBigFont.
SMALL_FONT_REAL_SCALE_LIMIT = 0.25
BIG_FONT_REAL_SCALE_LIMIT = 0.40
EXTRA_BIG_FONT_REAL_SCALE_LIMIT = 0.55
# R_GetCharacterGlyph indexes printable ASCII directly from the space glyph
# and falls back to the glyph at this index for unknown characters.
FIRST_DIRECT_GLYPH = 32
LAST_DIRECT_GLYPH = 127
FALLBACK_GLYPH_INDEX = 95
DEFAULT_SCREEN_HEIGHTS = [720, 768, 900, 1080, 1440]


def load_font(fonts_dir, asset_name):
    """Read one dumped font; fail with the missing file name, not a traceback."""
    font_path = fonts_dir / (asset_name + ".json")
    if not font_path.is_file():
        raise FileNotFoundError(f"Font dump not found: {font_path}")
    font_data = json.loads(font_path.read_text(encoding="utf-8"))
    glyphs = font_data["glyphs"]
    if len(glyphs) <= FALLBACK_GLYPH_INDEX:
        raise ValueError(f"{font_path} has too few glyphs for the engine fallback")
    return {
        "name": asset_name,
        "pixel_height": font_data["pixelHeight"],
        "glyphs": glyphs,
        "glyphs_by_letter": {glyph["letter"]: glyph for glyph in glyphs},
    }


def select_font_asset(real_scale):
    """Repeat UI_GetFontHandle for UI_FONT_DEFAULT and UI_FONT_NORMAL."""
    if real_scale <= SMALL_FONT_REAL_SCALE_LIMIT:
        return "smallFont"
    if real_scale >= EXTRA_BIG_FONT_REAL_SCALE_LIMIT:
        return "extraBigFont"
    if real_scale < BIG_FONT_REAL_SCALE_LIMIT:
        return "normalFont"
    return "bigFont"


def find_glyph(font, character):
    """Return the glyph the renderer would draw for one character."""
    code_point = ord(character)
    if FIRST_DIRECT_GLYPH <= code_point <= LAST_DIRECT_GLYPH:
        direct_index = code_point - FIRST_DIRECT_GLYPH
        if direct_index < len(font["glyphs"]):
            return font["glyphs"][direct_index]
    glyph = font["glyphs_by_letter"].get(character)
    if glyph is not None:
        return glyph
    return font["glyphs"][FALLBACK_GLYPH_INDEX]


def is_colour_code(text, index):
    """Match the renderer: '^' followed by '0' to '@' draws nothing."""
    if text[index] != "^" or index + 1 >= len(text):
        return False
    next_character = text[index + 1]
    return next_character != "^" and "0" <= next_character <= "@"


def measure_advance_pixels(font, text):
    """Return the widest line's glyph advance sum, in font pixels."""
    widest_line_pixels = 0
    line_pixels = 0
    index = 0
    while index < len(text):
        if text[index] in "\r\n":
            line_pixels = 0
            index += 1
            continue
        if is_colour_code(text, index):
            index += 2
            continue
        line_pixels += find_glyph(font, text[index])["dx"]
        widest_line_pixels = max(widest_line_pixels, line_pixels)
        index += 1
    return widest_line_pixels


def describe_text(font, text, text_scale):
    """Width, line height and capital height in virtual units."""
    units_per_font_pixel = NORMALIZED_FONT_HEIGHT * text_scale / font["pixel_height"]
    capital_glyph = find_glyph(font, "X")
    exact_width = measure_advance_pixels(font, text) * units_per_font_pixel
    return {
        "font": font["name"],
        "width": exact_width,
        # UI_TextWidth converts the scaled width to an integer.
        "engine_width": int(exact_width),
        "line_height": NORMALIZED_FONT_HEIGHT * text_scale,
        "capital_height": capital_glyph["pixelHeight"] * units_per_font_pixel,
    }


def parse_arguments():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fonts-dir", type=Path, required=True,
                        help="Unlinker output folder that contains normalFont.json")
    parser.add_argument("--scale", type=float, required=True, help="Menu textscale")
    parser.add_argument("--screen-height", type=int, action="append", dest="screen_heights",
                        help="Real screen height in pixels; repeat for several")
    parser.add_argument("--fit-width", type=float,
                        help="Available width in virtual units; report the remaining slack")
    parser.add_argument("text", nargs="+", help="Strings to measure")
    arguments = parser.parse_args()
    if arguments.scale <= 0:
        parser.error("--scale must be positive")
    if arguments.screen_heights is None:
        arguments.screen_heights = DEFAULT_SCREEN_HEIGHTS
    for screen_height in arguments.screen_heights:
        if screen_height <= 0:
            parser.error("--screen-height must be positive")
    return arguments


def main():
    arguments = parse_arguments()
    fonts_by_name = {}
    try:
        for asset_name in ["smallFont", "normalFont", "bigFont", "extraBigFont"]:
            fonts_by_name[asset_name] = load_font(arguments.fonts_dir, asset_name)
    except (OSError, ValueError, KeyError) as error:
        print(f"Cannot read font dump: {error}", file=sys.stderr)
        return 1

    for text in arguments.text:
        print(f"{text!r} at textscale {arguments.scale}")
        for screen_height in arguments.screen_heights:
            real_scale = screen_height / VIRTUAL_SCREEN_HEIGHT * arguments.scale
            font = fonts_by_name[select_font_asset(real_scale)]
            metrics = describe_text(font, text, arguments.scale)
            line = (f"  {screen_height:>5}p {metrics['font']:<12} "
                    f"width {metrics['width']:6.1f} (engine {metrics['engine_width']}) "
                    f"line {metrics['line_height']:5.1f} caps {metrics['capital_height']:5.1f}")
            if arguments.fit_width is not None:
                slack = arguments.fit_width - metrics["width"]
                line += f" slack {slack:6.1f}"
            print(line)
    return 0


if __name__ == "__main__":
    sys.exit(main())
