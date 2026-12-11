"""Encode and decode the CoD4 IWI layout shared by first-party texture generators."""

import io
import struct

from PIL import Image

IWI_VERSION_COD4 = 6
IWI_FORMAT_RGBA = 1
IWI_FORMAT_RGB = 2
IWI_FORMAT_DXT1 = 11
IWI_FORMAT_DXT3 = 12
IWI_FORMAT_DXT5 = 13
IWI_HEADER_BYTES = 28
IWI_RECORDED_MIP_OFFSETS = 4
IWI_FORMAT_OFFSET = 4
IWI_FLAGS_OFFSET = 5
IWI_DIMENSIONS_OFFSET = 6
IWI_FLAG_NO_MIPMAPS = 0x2

DXT_FOURCC_BY_FORMAT = {
    IWI_FORMAT_DXT1: b"DXT1",
    IWI_FORMAT_DXT3: b"DXT3",
    IWI_FORMAT_DXT5: b"DXT5",
}
# Each DXT block covers 4x4 pixels: DXT1 stores 8 bytes per block, DXT3 and DXT5 store 16.
DXT_BLOCK_BYTES_BY_FORMAT = {
    IWI_FORMAT_DXT1: 8,
    IWI_FORMAT_DXT3: 16,
    IWI_FORMAT_DXT5: 16,
}

DDS_HEADER_BYTES = 124
DDS_PIXEL_FORMAT_BYTES = 32
DDS_RESERVED_BYTES = 44
DDS_FLAG_CAPS = 0x1
DDS_FLAG_HEIGHT = 0x2
DDS_FLAG_WIDTH = 0x4
DDS_FLAG_PIXEL_FORMAT = 0x1000
DDS_FLAG_LINEAR_SIZE = 0x80000
DDS_PIXEL_FORMAT_FOURCC = 0x4
DDS_CAPS_TEXTURE = 0x1000
# A DDS file is the four-byte "DDS " magic, then the header; the pixel format's
# FourCC sits 80 bytes into that header.
DDS_FILE_HEADER_BYTES = 4 + DDS_HEADER_BYTES
DDS_FOURCC_OFFSET = 84


def mipmaps(image):
    """Keep the full-size image first and finish at one pixel in each dimension."""
    images = [image]
    while images[-1].width > 1 or images[-1].height > 1:
        previous = images[-1]
        next_width = max(1, previous.width // 2)
        next_height = max(1, previous.height // 2)
        # RGBA resampling uses premultiplied alpha so transparent edges stay clean.
        images.append(previous.resize((next_width, next_height), Image.Resampling.LANCZOS))
    return images


def encode_iwi(width, height, encoded_mips, format_code, flags=0):
    """Write offsets from the file start, followed by smallest-to-largest mip payloads."""
    if not encoded_mips:
        raise ValueError("An IWI texture needs at least one mip payload")
    header = b"IWi" + bytes((IWI_VERSION_COD4, format_code, flags))
    header += struct.pack("<HHH", width, height, 1)
    file_sizes = []
    for first_mip in range(IWI_RECORDED_MIP_OFFSETS):
        # A single-level texture repeats its one file size in all four header slots.
        stored_first_mip = min(first_mip, len(encoded_mips) - 1)
        payload_bytes = sum(len(mip) for mip in encoded_mips[stored_first_mip:])
        file_sizes.append(IWI_HEADER_BYTES + payload_bytes)
    header += struct.pack("<4I", *file_sizes)
    return header + b"".join(reversed(encoded_mips))


def encode_like_original(image, original_iwi):
    """Encode an image with an existing texture's format, size, flags and mip layout.

    The original 28-byte header is kept unchanged, so the result is a drop-in
    replacement for that texture. Raises ValueError for a texture this encoder cannot
    reproduce, and when the result's length differs from the original's: that means
    the layout was misread, and the game could misread the result too.
    """
    if len(original_iwi) < IWI_HEADER_BYTES or original_iwi[:3] != b"IWi":
        raise ValueError("Not an IWI texture")
    if original_iwi[3] != IWI_VERSION_COD4:
        raise ValueError("Unsupported IWI version: " + str(original_iwi[3]))
    format_code = original_iwi[IWI_FORMAT_OFFSET]
    flags = original_iwi[IWI_FLAGS_OFFSET]
    width, height = struct.unpack_from("<HH", original_iwi, IWI_DIMENSIONS_OFFSET)
    if width == 0 or height == 0:
        raise ValueError("IWI texture has no pixels")

    full_size = image.resize((width, height), Image.Resampling.LANCZOS)
    levels = [full_size]
    if not flags & IWI_FLAG_NO_MIPMAPS:
        levels = mipmaps(full_size)
    payloads = []
    for level in levels:
        payloads.append(encode_mip_payload(level, format_code))

    encoded = original_iwi[:IWI_HEADER_BYTES] + b"".join(reversed(payloads))
    if len(encoded) != len(original_iwi):
        raise ValueError(
            "Re-encoded texture is " + str(len(encoded)) + " bytes, original is "
            + str(len(original_iwi))
        )
    return encoded


def encode_mip_payload(image, format_code):
    """Return one mip level's pixel bytes in the given IWI format, without a header."""
    if format_code == IWI_FORMAT_RGBA:
        return image.convert("RGBA").tobytes("raw", "BGRA")
    if format_code == IWI_FORMAT_RGB:
        return image.convert("RGB").tobytes("raw", "BGR")
    if format_code not in DXT_FOURCC_BY_FORMAT:
        raise ValueError("Unsupported IWI format: " + str(format_code))

    fourcc = DXT_FOURCC_BY_FORMAT[format_code]
    # DXT1 gets opaque pixels so the encoder never chooses its one-bit alpha blocks.
    source_mode = "RGB" if format_code == IWI_FORMAT_DXT1 else "RGBA"
    output = io.BytesIO()
    image.convert(source_mode).save(output, format="DDS", pixel_format=fourcc.decode("ascii"))
    dds = output.getvalue()
    if dds[DDS_FOURCC_OFFSET:DDS_FOURCC_OFFSET + 4] != fourcc:
        raise ValueError("The image encoder did not produce " + fourcc.decode("ascii"))
    return dds[DDS_FILE_HEADER_BYTES:]


def decode_iwi(iwi_bytes):
    """Return the largest mip of a CoD4 IWI texture as an RGB image.

    Supports the uncompressed and DXT formats that map loading screens use. Raises ValueError
    for another version or format, and for a file shorter than its full-size payload.
    """
    if len(iwi_bytes) < IWI_HEADER_BYTES or iwi_bytes[:3] != b"IWi":
        raise ValueError("Not an IWI texture")
    if iwi_bytes[3] != IWI_VERSION_COD4:
        raise ValueError("Unsupported IWI version: " + str(iwi_bytes[3]))
    format_code = iwi_bytes[4]
    width, height = struct.unpack_from("<HH", iwi_bytes, 6)
    if format_code == IWI_FORMAT_RGBA:
        payload_bytes = width * height * 4
    elif format_code == IWI_FORMAT_RGB:
        payload_bytes = width * height * 3
    elif format_code in DXT_FOURCC_BY_FORMAT:
        block_count = max(1, (width + 3) // 4) * max(1, (height + 3) // 4)
        payload_bytes = block_count * DXT_BLOCK_BYTES_BY_FORMAT[format_code]
    else:
        raise ValueError("Unsupported IWI format: " + str(format_code))
    if len(iwi_bytes) < IWI_HEADER_BYTES + payload_bytes:
        raise ValueError("IWI texture is truncated")
    # Mips are stored smallest first, so the full-size payload ends the file.
    payload = iwi_bytes[len(iwi_bytes) - payload_bytes:]
    if format_code == IWI_FORMAT_RGBA:
        return Image.frombytes("RGBA", (width, height), payload, "raw", "BGRA").convert("RGB")
    if format_code == IWI_FORMAT_RGB:
        return Image.frombytes("RGB", (width, height), payload, "raw", "BGR")
    container = dds_container(width, height, DXT_FOURCC_BY_FORMAT[format_code], payload_bytes)
    with Image.open(io.BytesIO(container + payload)) as compressed:
        return compressed.convert("RGB")


def dds_container(width, height, fourcc, payload_bytes):
    """Build a minimal DDS header so Pillow's decoder can read one DXT payload."""
    header_flags = (
        DDS_FLAG_CAPS | DDS_FLAG_HEIGHT | DDS_FLAG_WIDTH | DDS_FLAG_PIXEL_FORMAT | DDS_FLAG_LINEAR_SIZE
    )
    header = struct.pack("<IIIIIII", DDS_HEADER_BYTES, header_flags, height, width, payload_bytes, 0, 1)
    header += bytes(DDS_RESERVED_BYTES)
    header += struct.pack(
        "<II4sIIIII", DDS_PIXEL_FORMAT_BYTES, DDS_PIXEL_FORMAT_FOURCC, fourcc, 0, 0, 0, 0, 0
    )
    header += struct.pack("<IIIII", DDS_CAPS_TEXTURE, 0, 0, 0, 0)
    return b"DDS " + header

