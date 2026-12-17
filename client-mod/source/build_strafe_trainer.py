"""Build the strafe trainer strips: one per strafe side and green width (12 in all).

The strip is drawn by the client's compass ticker tape, like the FPS wheel strip
(build_fps_wheel.py): the centre of the visible part is texture position
(north - view yaw) / 360, so texture column u shows world yaw north - 360 u, and screen right
is clockwise. The server (huds/hudstrafetrainer.gsc) sends each player a north yaw that puts the
green centre, texture position 0.5, on the middle of the view directions that gain the most
speed right now.

Colours: green where aiming gains the most; orange on the side of the way the player moves
(the mouse turns too slowly); red beyond the green (too fast). Turning left (A held) the red
side is left of the green on screen, turning right it is right. The strip carries no words:
it slides with every mouse movement, and moving text cannot be read. hud.menu shows one
steady word above the aim line instead.

Requires Pillow (through build_fps_wheel.py's helpers).
Writes cod4/images/<name>.iwi (uncompressed, one level), cod4/materials/<name> and review PNGs
in assets/strafe-trainer.
"""

from PIL import Image

from build_fps_wheel import CLIENT_ROOT
from build_fps_wheel import IWI_STRIP_FLAGS
from build_fps_wheel import STRIP_ALPHA
from build_fps_wheel import screen_preview
from build_fps_wheel import write_material
from iwi_texture import IWI_FORMAT_RGBA
from iwi_texture import encode_iwi

# 360 degrees across: a column is 0.18 degrees, finer than a mouse step at strafing turn rates.
# Without text the strip needs neither the FPS wheel's width nor its height (the tape stretches
# the picture over the item), so each strip is 64 KB instead of 1 MB.
STRIP_WIDTH_PX = 2048
STRIP_HEIGHT_PX = 8

# Green widths in degrees, in strip order; huds/hudstrafetrainer.gsc holds the same list.
GREEN_WIDTHS_DEGREES = (3, 6, 10, 16, 25, 40)
# Material names keep the 16 characters of the template (build_fps_wheel.write_material):
# ocj_strafetrn<l|r>0<width index>.
SIDES = {"l": 1, "r": -1}
GREEN = (100, 200, 70)
ORANGE = (240, 150, 40)
RED = (220, 65, 65)
# A thin dark border at each green edge keeps the edges sharp against orange and red.
EDGE_COLOUR = (25, 25, 25)
EDGE_WIDTH_PX = 2


def colour_at(column, green_width_degrees, side):
    """Colour of a texture column: yaw offset from the green centre decides the part."""
    yaw_offset = (STRIP_WIDTH_PX / 2 - (column + 0.5)) * 360 / STRIP_WIDTH_PX
    half_width = green_width_degrees / 2
    if abs(yaw_offset) <= half_width:
        if half_width - abs(yaw_offset) < EDGE_WIDTH_PX * 360 / STRIP_WIDTH_PX:
            return EDGE_COLOUR
        return GREEN
    # Turning left (side 1) the far edge has the larger yaw: past it is too fast.
    if yaw_offset * side > 0:
        return RED
    return ORANGE


def draw_strip(green_width_degrees, side_key):
    side = SIDES[side_key]
    strip = Image.new("RGBA", (STRIP_WIDTH_PX, STRIP_HEIGHT_PX))
    for column in range(STRIP_WIDTH_PX):
        colour = colour_at(column, green_width_degrees, side)
        for row in range(STRIP_HEIGHT_PX):
            strip.putpixel((column, row), (*colour, STRIP_ALPHA))
    return strip


def build():
    review_folder = CLIENT_ROOT / "assets/strafe-trainer"
    review_folder.mkdir(exist_ok=True)
    for side_key in SIDES:
        for width_index, green_width in enumerate(GREEN_WIDTHS_DEGREES):
            name = f"ocj_strafetrn{side_key}0{width_index}"
            strip = draw_strip(green_width, side_key)
            texture = encode_iwi(
                STRIP_WIDTH_PX, STRIP_HEIGHT_PX, [strip.tobytes("raw", "BGRA")],
                IWI_FORMAT_RGBA, flags=IWI_STRIP_FLAGS,
            )
            (CLIENT_ROOT / "cod4/images" / f"{name}.iwi").write_bytes(texture)
            screen_preview(strip).save(review_folder / f"{name}.png")
            write_material(name)
            print(f"{name}: green {green_width} degrees")


if __name__ == "__main__":
    build()
