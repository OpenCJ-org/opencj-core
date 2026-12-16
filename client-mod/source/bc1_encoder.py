"""DXT1 (BC1) texture compression that keeps detailed pictures cleaner than Pillow's encoder.

Pillow picks each 4x4 block's two end colours from the block's per-channel extremes.
That works for smooth areas but leaves coloured noise where a block mixes several
colours, which shows when a picture is drawn at its own size. Here each block's end
colours lie on the line that best fits its pixels (the principal axis), and are then
improved by least squares for the chosen palette slots, as texture tools such as
squish do. Plain Python, spread over the CPU's cores.
"""

import multiprocessing
import struct

BLOCK_PX = 4
# The GPU mixes the two middle palette colours at 1/3 and 2/3 between the end colours.
PALETTE_WEIGHTS = (1.0, 0.0, 2.0 / 3.0, 1.0 / 3.0)
POWER_ITERATIONS = 6
REFINEMENT_PASSES = 2


def encode_565(colour):
    """Round an RGB colour to 5-6-5 bits; return the packed value and the colour it decodes to."""
    red = min(31, max(0, int(colour[0] * 31.0 / 255.0 + 0.5)))
    green = min(63, max(0, int(colour[1] * 63.0 / 255.0 + 0.5)))
    blue = min(31, max(0, int(colour[2] * 31.0 / 255.0 + 0.5)))
    packed = (red << 11) | (green << 5) | blue
    decoded = ((red << 3) | (red >> 2), (green << 2) | (green >> 4), (blue << 3) | (blue >> 2))
    return packed, decoded


def principal_axis(pixels, mean):
    """Direction of greatest colour spread in the block, by power iteration."""
    red_red = red_green = red_blue = green_green = green_blue = blue_blue = 0.0
    for red, green, blue in pixels:
        red -= mean[0]
        green -= mean[1]
        blue -= mean[2]
        red_red += red * red
        red_green += red * green
        red_blue += red * blue
        green_green += green * green
        green_blue += green * blue
        blue_blue += blue * blue
    axis = (1.0, 1.0, 1.0)
    for _ in range(POWER_ITERATIONS):
        x = red_red * axis[0] + red_green * axis[1] + red_blue * axis[2]
        y = red_green * axis[0] + green_green * axis[1] + green_blue * axis[2]
        z = red_blue * axis[0] + green_blue * axis[1] + blue_blue * axis[2]
        length = max(abs(x), abs(y), abs(z))
        if length == 0.0:
            return None
        axis = (x / length, y / length, z / length)
    return axis


def assign_palette(pixels, first, second):
    """Palette slot nearest to each pixel for two decoded end colours, and the total error."""
    palette = []
    for weight in PALETTE_WEIGHTS:
        palette.append(tuple(weight * a + (1.0 - weight) * b for a, b in zip(first, second)))
    slots = []
    total_error = 0.0
    for red, green, blue in pixels:
        best_slot = 0
        best_error = None
        for slot, (palette_red, palette_green, palette_blue) in enumerate(palette):
            error = (
                (red - palette_red) ** 2 + (green - palette_green) ** 2 + (blue - palette_blue) ** 2
            )
            if best_error is None or error < best_error:
                best_slot = slot
                best_error = error
        slots.append(best_slot)
        total_error += best_error
    return slots, total_error


def least_squares_ends(pixels, slots):
    """End colours that best reproduce the pixels for the given slots, or None if undetermined."""
    sum_aa = sum_ab = sum_bb = 0.0
    sum_ax = [0.0, 0.0, 0.0]
    sum_bx = [0.0, 0.0, 0.0]
    for pixel, slot in zip(pixels, slots):
        first_weight = PALETTE_WEIGHTS[slot]
        second_weight = 1.0 - first_weight
        sum_aa += first_weight * first_weight
        sum_ab += first_weight * second_weight
        sum_bb += second_weight * second_weight
        for channel in range(3):
            sum_ax[channel] += first_weight * pixel[channel]
            sum_bx[channel] += second_weight * pixel[channel]
    determinant = sum_aa * sum_bb - sum_ab * sum_ab
    if abs(determinant) < 1e-6:
        return None
    first = tuple((sum_ax[c] * sum_bb - sum_bx[c] * sum_ab) / determinant for c in range(3))
    second = tuple((sum_bx[c] * sum_aa - sum_ax[c] * sum_ab) / determinant for c in range(3))
    return first, second


def candidate(pixels, first_colour, second_colour):
    """Quantize two end colours and return (error, packed ends, slots) in four-colour order."""
    first_packed, first_decoded = encode_565(first_colour)
    second_packed, second_decoded = encode_565(second_colour)
    if first_packed == second_packed:
        # Equal ends would select the three-colour mode with a transparent slot, so use
        # slot 0 only.
        error = sum(
            sum((pixel[c] - first_decoded[c]) ** 2 for c in range(3)) for pixel in pixels
        )
        return error, (first_packed, second_packed), [0] * len(pixels)
    if first_packed < second_packed:
        # Four-colour mode needs the first end to be the larger value.
        first_packed, second_packed = second_packed, first_packed
        first_decoded, second_decoded = second_decoded, first_decoded
    slots, error = assign_palette(pixels, first_decoded, second_decoded)
    return error, (first_packed, second_packed), slots


def refined_candidate(pixels, first, second):
    """Quantize two starting end colours, then improve them by least squares."""
    best = candidate(pixels, first, second)
    for _ in range(REFINEMENT_PASSES):
        ends = least_squares_ends(pixels, best[2])
        if ends is None:
            break
        clamped = [tuple(min(255.0, max(0.0, value)) for value in end) for end in ends]
        refined = candidate(pixels, clamped[0], clamped[1])
        if refined[0] >= best[0]:
            break
        best = refined
    return best


def encode_block(pixels):
    """Eight bytes of DXT1 data for one block of 16 RGB pixels (row by row).

    Two starting pairs are tried: the ends of the principal axis, best where a block
    mixes distinct colours, and the per-channel extremes, best for smooth gradients.
    """
    mean = tuple(sum(pixel[c] for pixel in pixels) / len(pixels) for c in range(3))
    highest = tuple(float(max(pixel[c] for pixel in pixels)) for c in range(3))
    lowest = tuple(float(min(pixel[c] for pixel in pixels)) for c in range(3))
    best = refined_candidate(pixels, highest, lowest)
    axis = principal_axis(pixels, mean)
    if axis is not None:
        projections = [
            sum((pixel[c] - mean[c]) * axis[c] for c in range(3)) for pixel in pixels
        ]
        low = min(projections)
        high = max(projections)
        first = tuple(min(255.0, max(0.0, mean[c] + axis[c] * high)) for c in range(3))
        second = tuple(min(255.0, max(0.0, mean[c] + axis[c] * low)) for c in range(3))
        along_axis = refined_candidate(pixels, first, second)
        if along_axis[0] < best[0]:
            best = along_axis
    _, (first_packed, second_packed), slots = best
    indices = 0
    for position, slot in enumerate(slots):
        indices |= slot << (2 * position)
    return struct.pack("<HHI", first_packed, second_packed, indices)


def encode_block_row(task):
    """Encode one row of blocks from raw RGB bytes covering four pixel rows."""
    row_bytes, width = task
    encoded = bytearray()
    for block_left in range(0, width, BLOCK_PX):
        pixels = []
        for row in range(BLOCK_PX):
            start = (row * width + block_left) * 3
            for column in range(BLOCK_PX):
                offset = start + column * 3
                pixels.append((row_bytes[offset], row_bytes[offset + 1], row_bytes[offset + 2]))
        encoded += encode_block(pixels)
    return bytes(encoded)


def padded_to_blocks(image):
    """Extend a picture smaller than a block (the last mip levels) by repeating its edge."""
    width = max(BLOCK_PX, (image.width + BLOCK_PX - 1) // BLOCK_PX * BLOCK_PX)
    height = max(BLOCK_PX, (image.height + BLOCK_PX - 1) // BLOCK_PX * BLOCK_PX)
    if (width, height) == image.size:
        return image
    padded = image.resize((width, height), resample=0)
    padded.paste(image, (0, 0))
    return padded


def encode_bc1(image, pool=None):
    """DXT1 data for an RGB picture, blocks left to right and top to bottom."""
    picture = padded_to_blocks(image.convert("RGB"))
    raw = picture.tobytes()
    row_stride = picture.width * 3 * BLOCK_PX
    tasks = [
        (raw[top : top + row_stride], picture.width) for top in range(0, len(raw), row_stride)
    ]
    if pool is None:
        rows = [encode_block_row(task) for task in tasks]
    else:
        rows = pool.map(encode_block_row, tasks, chunksize=8)
    return b"".join(rows)


def worker_pool():
    """A process pool for encode_bc1; the caller closes it."""
    return multiprocessing.Pool()
