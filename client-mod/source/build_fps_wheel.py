"""Build the FPS wheel strips: one strip per strafe key mode, with and without hax rates.

The strip is drawn by the client's compass ticker tape, which scrolls its picture by the view
yaw every frame: the centre of the visible part is texture position (north - view yaw) / 360,
with north 90 (graphics.gsc). So texture column u shows world yaw 90 - 360 u, and a sector sits
at the screen position of the direction it describes. Each sector shows the frame rate that
gains the most horizontal speed in an air strafe while looking that way.

Physics: air acceleration (PM_Accelerate with wish speed 190 and acceleration 1) followed by the
engine's per-axis velocity rounding after every frame; that model matches the measured engine gain
tables in cj-movement-mechanics (references/strafing.md). A player holds one view angle and only
switches the frame rate, so all rates are compared at the same strafe: the wish direction leads
the velocity by the textbook angle acos((190 - a) / speed) plus a margin, held for 60 ms. At the
textbook angle itself the step is cut short and the gain collapses; players hold 4-9 degrees
more (measured from demos), and 5-10 degrees gives the same zones. With that model the zones
barely move with speed: a strip drawn for 350 u/s stays within 0.6 u/s per second of the best
gain from 250 to 2000 u/s. Against two demos it lost 0.2-0.6 u/s per second on average.

250+ and 250-: both are 250 zones. In 250+ (orange) each frame's push only steps the velocity
component the strafe is turning towards: all new speed. In 250- (light orange) it also takes a
step off the component the velocity is leaving: speed still rises, less, and the next zone is
where 250 starts losing speed. Other CJ tools call them 250 and 251.

Labels: each zone wide enough carries its name (333, 250+, 250-, 200, 125). The ticker tape
stretches the strip sideways to the field of view, so labels are drawn pre-squeezed for a 16:9
screen at field of view 90 (OpenCJ's default) and look slightly wider or narrower at others.

Requires Pillow and the DejaVu Sans Bold font (as build_mode_icons.py). Writes cod4/images/<name>.iwi (uncompressed, one level), cod4/materials/<name>
and review PNGs in assets/fps-wheel. This script is the editable source; there are no separate
texture inputs.
"""

import math
from pathlib import Path

from PIL import Image
from PIL import ImageDraw
from PIL import ImageFont

from iwi_texture import IWI_FORMAT_RGBA
from iwi_texture import encode_iwi

CLIENT_ROOT = Path(__file__).resolve().parents[1]

STANDARD_RATES = (333, 250, 125)
HAX_RATES = (333, 250, 200, 125)
AIR_WISH_SPEED_UPS = 190
COMPARISON_HORIZON_MS = 60
# Below this gain (u/s per second) a direction counts as "no useful gain".
MIN_USEFUL_GAIN = 15
STRIP_SPEED_UPS = 350
# 333 FPS adds 0.57 u/s per frame (190 x 3 ms); the textbook angle uses it.
TEXTBOOK_FRAME_GAIN_UPS = 0.57
STRAFE_ANGLE_MARGIN_DEGREES = 7
TRANSFER_ZONE = 251  # 250-: 250 that also takes speed off the axis being left
NORTH_YAW_DEGREES = 90
# Key mode: wish direction relative to the view, in degrees (W+A wishes 45 degrees left of the
# view, A alone 90). Names keep the 16 characters of the material template.
KEY_MODES = {"wa": 45, "wd": -45, "a_": 90, "d_": -90}
RATE_SETS = {"s": STANDARD_RATES, "h": HAX_RATES}

STRIP_WIDTH_PX = 8192  # 360 degrees: about 1 screen pixel per column at 1440p and FOV 90, so text is sharp
STRIP_HEIGHT_PX = 32
STRIP_ALPHA = 210
LABELS = {333: "333", 250: "250+", TRANSFER_ZONE: "250-", 200: "200", 125: "125"}
LABEL_COLOUR = (20, 20, 20, 255)
LABEL_FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
# The screen the labels are squeezed for: 2560x1440 at field of view 90, with the strip 10 of
# hud.menu's 480 virtual units tall. Its horizontal field of view on 16:9 is
# 2 x atan(tan(45) x 4/3) = 106.26 degrees.
REFERENCE_SCREEN_WIDTH_PX = 2560
REFERENCE_STRIP_HEIGHT_PX = 30
REFERENCE_VIEW_WIDTH_DEGREES = 106.26
LABEL_HEIGHT_SCREEN_PX = 20
LABEL_MARGIN_SCREEN_PX = 8
LABEL_SUPERSAMPLE = 4
COLOURS = {
    333: (93, 202, 165),
    250: (239, 159, 39),
    TRANSFER_ZONE: (248, 207, 140),
    200: (237, 147, 177),
    125: (175, 169, 236),
}
NO_GAIN_COLOUR = (25, 25, 25)

# Sampler flags: no picmip, no mipmaps (the material filters without them), clamp V only; the
# ticker tape repeats the strip horizontally, so U must wrap.
IWI_STRIP_FLAGS = 1 | 2 | 128
MATERIAL_TEMPLATE = "opencj_minimapbg"


def engine_round(component):
    """Round half up, as the engine snaps each velocity component after a frame."""
    return math.floor(component + 0.5)


def strafe_gain(speed_ups, heading_degrees, frame_rate, wish_offset_degrees):
    """Horizontal speed gained per second over the horizon, with the view turning with velocity."""
    frame_ms = round(1000 / frame_rate)
    frame_seconds = frame_ms / 1000
    frame_count = max(1, round(COMPARISON_HORIZON_MS / frame_ms))
    velocity_x = engine_round(speed_ups * math.cos(math.radians(heading_degrees)))
    velocity_y = engine_round(speed_ups * math.sin(math.radians(heading_degrees)))
    start_speed = math.hypot(velocity_x, velocity_y)
    for _ in range(frame_count):
        wish_radians = math.atan2(velocity_y, velocity_x) + math.radians(wish_offset_degrees)
        wish_x = math.cos(wish_radians)
        wish_y = math.sin(wish_radians)
        speed_along_wish = velocity_x * wish_x + velocity_y * wish_y
        speed_to_add = AIR_WISH_SPEED_UPS - speed_along_wish
        if speed_to_add > 0:
            step = min(frame_seconds * AIR_WISH_SPEED_UPS, speed_to_add)
            velocity_x = engine_round(velocity_x + step * wish_x)
            velocity_y = engine_round(velocity_y + step * wish_y)
    return (math.hypot(velocity_x, velocity_y) - start_speed) / (frame_count * frame_seconds)


def held_strafe_angle_degrees(speed_ups):
    """Angle from the velocity to the wish direction in a held strafe: textbook plus the margin."""
    textbook = math.degrees(math.acos((AIR_WISH_SPEED_UPS - TEXTBOOK_FRAME_GAIN_UPS) / speed_ups))
    return textbook + STRAFE_ANGLE_MARGIN_DEGREES


def steps_both_axes(speed_ups, heading_degrees, wish_degrees, frame_rate):
    """Whether one frame's push rounds to a step on both world axes (the transfer zone)."""
    frame_seconds = round(1000 / frame_rate) / 1000
    velocity_x = engine_round(speed_ups * math.cos(math.radians(heading_degrees)))
    velocity_y = engine_round(speed_ups * math.sin(math.radians(heading_degrees)))
    wish_x = math.cos(math.radians(wish_degrees))
    wish_y = math.sin(math.radians(wish_degrees))
    speed_to_add = AIR_WISH_SPEED_UPS - (velocity_x * wish_x + velocity_y * wish_y)
    if speed_to_add <= 0:
        return False
    step = min(frame_seconds * AIR_WISH_SPEED_UPS, speed_to_add)
    return engine_round(step * wish_x) != 0 and engine_round(step * wish_y) != 0


def best_zone(view_degrees, wish_from_view_degrees, rates):
    """The zone to show when looking at this world yaw: a rate, TRANSFER_ZONE or 0 (no gain)."""
    strafe_angle = held_strafe_angle_degrees(STRIP_SPEED_UPS)
    if wish_from_view_degrees < 0:
        strafe_angle = -strafe_angle
    wish = view_degrees + wish_from_view_degrees
    heading = wish - strafe_angle
    gains = {rate: strafe_gain(STRIP_SPEED_UPS, heading, rate, strafe_angle) for rate in rates}
    best_rate = max(gains, key=gains.get)
    if gains[best_rate] <= MIN_USEFUL_GAIN:
        return 0
    if best_rate == 250 and steps_both_axes(STRIP_SPEED_UPS, heading, wish, 250):
        return TRANSFER_ZONE
    return best_rate


def strip_zones(wish_from_view_degrees, rates):
    """Zone per texture column; column u shows world yaw NORTH - 360 u."""
    zones = []
    for column in range(STRIP_WIDTH_PX):
        world_yaw = NORTH_YAW_DEGREES - 360 * (column + 0.5) / STRIP_WIDTH_PX
        zones.append(best_zone(world_yaw, wish_from_view_degrees, rates))
    return zones


def zone_runs(zones):
    """(first column, column count, zone) for each run of equal zones around the circular strip."""
    column_count = len(zones)
    start = next((column for column in range(column_count) if zones[column] != zones[column - 1]), 0)
    runs = []
    run_start = start
    for offset in range(1, column_count + 1):
        column = (start + offset) % column_count
        if offset == column_count or zones[column] != zones[run_start]:
            run_length = (column - run_start) % column_count or column_count
            runs.append((run_start, run_length, zones[run_start]))
            run_start = column
    return runs


def screen_pixels_per_column():
    return REFERENCE_SCREEN_WIDTH_PX * 360 / (REFERENCE_VIEW_WIDTH_DEGREES * STRIP_WIDTH_PX)


def screen_pixels_per_row():
    return REFERENCE_STRIP_HEIGHT_PX / STRIP_HEIGHT_PX


def render_label(text):
    """The label as it should look on screen, squeezed into texture columns and rows."""
    font = ImageFont.truetype(LABEL_FONT, LABEL_HEIGHT_SCREEN_PX * LABEL_SUPERSAMPLE)
    left, top, right, bottom = font.getbbox(text)
    on_screen = Image.new("RGBA", (right - left, bottom - top), (0, 0, 0, 0))
    ImageDraw.Draw(on_screen).text((-left, -top), text, font=font, fill=LABEL_COLOUR)
    screen_width = on_screen.width / LABEL_SUPERSAMPLE
    screen_height = on_screen.height / LABEL_SUPERSAMPLE
    texture_size = (
        max(1, round(screen_width / screen_pixels_per_column())),
        max(1, round(screen_height / screen_pixels_per_row())),
    )
    return on_screen.resize(texture_size, Image.Resampling.LANCZOS), screen_width


def draw_strip(zones):
    strip = Image.new("RGBA", (STRIP_WIDTH_PX, STRIP_HEIGHT_PX))
    for column, zone in enumerate(zones):
        colour = COLOURS.get(zone, NO_GAIN_COLOUR)
        for row in range(STRIP_HEIGHT_PX):
            strip.putpixel((column, row), (*colour, STRIP_ALPHA))
    for first_column, column_count, zone in zone_runs(zones):
        if zone not in LABELS:
            continue
        label, label_screen_width = render_label(LABELS[zone])
        run_screen_width = column_count * screen_pixels_per_column()
        if run_screen_width < label_screen_width + 2 * LABEL_MARGIN_SCREEN_PX:
            continue
        centre_column = first_column + column_count / 2
        top_row = round((STRIP_HEIGHT_PX - label.height) / 2)
        left_column = round(centre_column - label.width / 2)
        paste_wrapped(strip, label, left_column, top_row)
    return strip


def paste_wrapped(strip, label, left_column, top_row):
    """Composite the label column by column, wrapping columns past either edge (the strip repeats)."""
    for label_column in range(label.width):
        strip_column = (left_column + label_column) % STRIP_WIDTH_PX
        column_image = label.crop((label_column, 0, label_column + 1, label.height))
        strip.alpha_composite(column_image, (strip_column, top_row))


def screen_preview(strip):
    """The whole strip as it looks on the reference screen (360 degrees side by side)."""
    width = round(STRIP_WIDTH_PX * screen_pixels_per_column())
    return strip.resize((width, REFERENCE_STRIP_HEIGHT_PX), Image.Resampling.BILINEAR)


def write_material(name):
    """Copy the minimap background material under a new name.

    The compiled file stores its material and image names as strings at fixed offsets; a name of
    the template's length keeps those offsets valid, so the names here are 16 characters.
    """
    template = (CLIENT_ROOT / "cod4/materials" / MATERIAL_TEMPLATE).read_bytes()
    template_name = MATERIAL_TEMPLATE.encode()
    if len(name) != len(template_name):
        raise ValueError(f"{name} must have {len(template_name)} characters like {MATERIAL_TEMPLATE}")
    if template.count(template_name) != 2:
        raise ValueError(f"{MATERIAL_TEMPLATE} no longer names its material and image once each")
    (CLIENT_ROOT / "cod4/materials" / name).write_bytes(template.replace(template_name, name.encode()))


def build():
    review_folder = CLIENT_ROOT / "assets/fps-wheel"
    review_folder.mkdir(exist_ok=True)
    for key_mode, wish_from_view in KEY_MODES.items():
        for rate_set, rates in RATE_SETS.items():
            name = f"ocj_fpsstrip_{key_mode}{rate_set}"
            strip = draw_strip(strip_zones(wish_from_view, rates))
            texture = encode_iwi(
                STRIP_WIDTH_PX, STRIP_HEIGHT_PX, [strip.tobytes("raw", "BGRA")], IWI_FORMAT_RGBA,
                flags=IWI_STRIP_FLAGS,
            )
            (CLIENT_ROOT / "cod4/images" / f"{name}.iwi").write_bytes(texture)
            screen_preview(strip).save(review_folder / f"{name}.png")
            write_material(name)
            print(f"{name}: drawn for {STRIP_SPEED_UPS} u/s")


if __name__ == "__main__":
    build()
