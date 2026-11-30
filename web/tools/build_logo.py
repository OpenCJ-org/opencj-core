#!/usr/bin/env python3
"""Build the OpenCJ logo files: SVGs plus PNG exports.

The logo is a night scene: a banded periwinkle sun on the horizon, a starry sky
and a grid floor. A jumper falls in, bounces off the sun's edge and leaps up
over it. Requires CairoSVG (with the Cairo library) for the PNG exports.
"""

import argparse
import math
from pathlib import Path

import cairosvg

# All geometry uses a 128 x 128 canvas, the size the logo was designed at.
CANVAS_SIZE = 128
TILE_CORNER_RADIUS = 28
WHITE = "#ffffff"
STAR_OPACITY = 0.75
SKY_CENTER = "#1a2236"
SKY_EDGE = "#06080c"
GROUND = "#06080c"
BAND = "#0b0e14"
GRID_LINE = "#93a2ec"
GRID_OPACITY = 0.22
SUN_TOP = "#3d4799"
SUN_BOTTOM = "#171c40"
SUN_OPACITY = 0.75
FLARE = "#cfd5fb"
JUMPER_NEAR = "#ffffff"
JUMPER_FAR = "#aab4ee"

# The scene is drawn 10 units lower than designed so the jumper stays inside
# Discord's round avatar crop; the tile and its clip do not move.
SCENE_OFFSET_Y = 10

HORIZON_Y = 96
SUN_CENTER = (64, 96)
SUN_RADIUS = 38
SUN_BANDS = ((20, 108, 74), (14, 114, 82), (10, 118, 89))  # (left x, right x, y)
SUN_BAND_WIDTH = 2.5

# (x, y, radius), kept clear of the sun and of the jumper's path.
STARS = (
    (14, 18, 1.2), (30, 34, 0.8), (46, 14, 1), (70, 12, 0.8), (84, 20, 0.9), (112, 10, 1.3),
    (121, 50, 0.8), (10, 46, 0.9), (24, 56, 0.7), (58, 26, 0.7), (104, 58, 0.8),
)

# The grid floor: lines from a point near the horizon fanning out to the bottom edge.
GRID_BOTTOM_XS = (-50, 0, 32, 64, 96, 128, 178)
GRID_CONVERGENCE = 0.15
GRID_ROW_OFFSETS = (5, 12, 22)

# Where the jumper hits the sun, in degrees on the sun's edge (0 = right, clockwise).
IMPACT_DEGREES = 222
TRAIL_DOT_WIDTH = 3
TRAIL_DASHES = "0.1 7"
INCOMING_TRAIL_OPACITY = 0.45
OUTGOING_TRAIL_END = (82, 52)

# The jumper: thick limbs in a leaping stride, drawn in a 40-unit box.
JUMPER_POSITION = (94, 34)
JUMPER_SCALE = 1.05
JUMPER_BOX_CENTER = (19, 20)
JUMPER_LIMBS = (  # (path, stroke width, color), drawn back to front
    ("M23 14 L31 12 L38 8", 4.2, JUMPER_FAR),
    ("M15 25 L6 29 L-3 31", 5.2, JUMPER_FAR),
    ("M23 12 L15 24", 8, JUMPER_NEAR),
    ("M15 24 L25 27 L27 35", 5.6, JUMPER_NEAR),
    ("M22 15 L31 17 L39 14", 4.4, JUMPER_NEAR),
)
JUMPER_HEAD = (26.5, 5.5, 5.2)

DISCORD_PNG_SIZES = (512, 1024)
FAVICON_PNG_SIZE = 32
APPLE_TOUCH_ICON_SIZE = 180


def number(value):
    """Short, stable number formatting for SVG coordinates."""
    return f"{value:.2f}".rstrip("0").rstrip(".")


def definitions():
    return (
        "<defs>"
        '<radialGradient id="sky" cx="0.5" cy="0.38" r="0.75">'
        f'<stop offset="0" stop-color="{SKY_CENTER}"/><stop offset="1" stop-color="{SKY_EDGE}"/></radialGradient>'
        '<linearGradient id="sun" x1="0" y1="0" x2="0" y2="1">'
        f'<stop offset="0" stop-color="{SUN_TOP}"/><stop offset="1" stop-color="{SUN_BOTTOM}"/></linearGradient>'
        # A soft halo for the impact, drawn with a gradient so PNG export needs no blur filter.
        '<radialGradient id="impact-halo">'
        f'<stop offset="0" stop-color="{WHITE}" stop-opacity="0.6"/><stop offset="1" stop-color="{WHITE}" stop-opacity="0"/></radialGradient>'
        f'<clipPath id="tile-clip"><rect width="{CANVAS_SIZE}" height="{CANVAS_SIZE}" rx="{TILE_CORNER_RADIUS}"/></clipPath>'
        "</defs>"
    )


def tile(shape):
    """shape: "square" (avatars, which platforms crop themselves) or "rounded" (site and browser tab)."""
    if shape == "square":
        return f'<rect width="{CANVAS_SIZE}" height="{CANVAS_SIZE}" fill="url(#sky)"/>'
    return (
        f'<rect width="{CANVAS_SIZE}" height="{CANVAS_SIZE}" rx="{TILE_CORNER_RADIUS}" fill="url(#sky)"/>'
        f'<rect x="0.75" y="0.75" width="126.5" height="126.5" rx="27.3" fill="none" '
        'stroke="#ffffff" stroke-opacity="0.07" stroke-width="1.5"/>'
    )


def landscape():
    """Stars, sun, horizon and grid floor."""
    parts = [f'<circle cx="{x}" cy="{y}" r="{radius}" fill="{WHITE}" fill-opacity="{STAR_OPACITY}"/>'
             for x, y, radius in STARS]
    parts.append(f'<circle cx="{SUN_CENTER[0]}" cy="{SUN_CENTER[1]}" r="{SUN_RADIUS}" '
                 f'fill="url(#sun)" opacity="{SUN_OPACITY}"/>')
    bands = " ".join(f"M{left} {y} H{right}" for left, right, y in SUN_BANDS)
    parts.append(f'<path d="{bands}" stroke="{BAND}" stroke-width="{SUN_BAND_WIDTH}"/>')
    parts.append(f'<rect x="0" y="{HORIZON_Y}" width="{CANVAS_SIZE}" height="{CANVAS_SIZE - HORIZON_Y}" fill="{GROUND}"/>')
    grid = 'stroke="{}" stroke-opacity="{}" stroke-width="1"'.format(GRID_LINE, GRID_OPACITY)
    center_x = CANVAS_SIZE / 2
    for bottom_x in GRID_BOTTOM_XS:
        top_x = center_x + (bottom_x - center_x) * GRID_CONVERGENCE
        parts.append(f'<path d="M{number(top_x)} {HORIZON_Y} L{bottom_x} {CANVAS_SIZE}" {grid}/>')
    for row_offset in GRID_ROW_OFFSETS:
        parts.append(f'<path d="M0 {HORIZON_Y + row_offset} H{CANVAS_SIZE}" {grid}/>')
    return "".join(parts)


def bounce():
    """The two dotted trails, the impact on the sun's edge and the jumper."""
    radians = math.radians(IMPACT_DEGREES)
    impact_x = SUN_CENTER[0] + SUN_RADIUS * math.cos(radians)
    impact_y = SUN_CENTER[1] + SUN_RADIUS * math.sin(radians)
    dots = (f'fill="none" stroke="{WHITE}" stroke-width="{TRAIL_DOT_WIDTH}" '
            f'stroke-linecap="round" stroke-dasharray="{TRAIL_DASHES}"')
    incoming = (f'<path d="M{number(impact_x - 20)} {number(impact_y - 40)} '
                f'Q{number(impact_x - 12)} {number(impact_y - 18)} {number(impact_x)} {number(impact_y)}" '
                f'{dots} stroke-opacity="{INCOMING_TRAIL_OPACITY}"/>')
    outgoing = (f'<path d="M{number(impact_x)} {number(impact_y)} '
                f'Q{number(impact_x + 20)} {number(impact_y - 45)} {OUTGOING_TRAIL_END[0]} {OUTGOING_TRAIL_END[1]}" {dots}/>')
    # The flare lies along the sun's edge at the impact point.
    flare = (f'<g transform="translate({number(impact_x)} {number(impact_y)}) rotate({IMPACT_DEGREES + 90})">'
             f'<ellipse rx="13" ry="5" fill="url(#impact-halo)"/>'
             f'<path d="M-14 0 H14" stroke="{FLARE}" stroke-opacity="0.7" stroke-width="1.6" stroke-linecap="round"/>'
             f'<ellipse rx="7" ry="2" fill="{WHITE}"/></g>')
    return incoming + outgoing + flare + jumper()


def jumper():
    x, y = JUMPER_POSITION
    box_x, box_y = JUMPER_BOX_CENTER
    parts = [f'<g transform="translate({x} {y}) scale({JUMPER_SCALE}) translate({-box_x} {-box_y})">']
    for path, width, color in JUMPER_LIMBS:
        parts.append(f'<path d="{path}" fill="none" stroke="{color}" stroke-width="{width}" '
                     'stroke-linecap="round" stroke-linejoin="round"/>')
    head_x, head_y, head_radius = JUMPER_HEAD
    parts.append(f'<circle cx="{head_x}" cy="{head_y}" r="{head_radius}" fill="{JUMPER_NEAR}"/></g>')
    return "".join(parts)


def logo_svg(shape):
    shift = f'transform="translate(0 {SCENE_OFFSET_Y})"'
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {CANVAS_SIZE} {CANVAS_SIZE}" '
        f'width="{CANVAS_SIZE}" height="{CANVAS_SIZE}" role="img" aria-label="OpenCJ">\n'
        "<title>OpenCJ</title>\n"
        + definitions() + "\n"
        + tile(shape) + "\n"
        + f'<g clip-path="url(#tile-clip)"><g {shift}>{landscape()}</g></g>\n'
        + f"<g {shift}>{bounce()}</g>\n"
        + "</svg>\n"
    )


def write_png(svg_text, output_path, size):
    cairosvg.svg2png(bytestring=svg_text.encode(), write_to=str(output_path),
                     output_width=size, output_height=size)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--static-dir", type=Path, required=True, help="Website static folder")
    parser.add_argument("--brand-dir", type=Path, required=True, help="Folder for avatar exports")
    options = parser.parse_args()

    square_svg = logo_svg("square")
    rounded_svg = logo_svg("rounded")

    options.static_dir.mkdir(parents=True, exist_ok=True)
    options.brand_dir.mkdir(parents=True, exist_ok=True)
    (options.static_dir / "logo-mark.svg").write_text(rounded_svg)
    (options.static_dir / "favicon.svg").write_text(rounded_svg)
    write_png(rounded_svg, options.static_dir / "favicon-32.png", FAVICON_PNG_SIZE)
    write_png(square_svg, options.static_dir / "apple-touch-icon.png", APPLE_TOUCH_ICON_SIZE)

    (options.brand_dir / "opencj-logo.svg").write_text(square_svg)
    (options.brand_dir / "opencj-logo-rounded.svg").write_text(rounded_svg)
    for size in DISCORD_PNG_SIZES:
        write_png(square_svg, options.brand_dir / f"opencj-logo-{size}.png", size)
    print("Logo files written")


if __name__ == "__main__":
    main()
