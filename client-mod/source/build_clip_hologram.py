"""Generate the Mod Tools inputs for the translucent clip-marker hologram.

The hologram is the dark OpenCJ player body with its head joined on, frozen in
the rig's bind pose and rebuilt as one rigid model with a single additive,
unlit material. Script models cannot play player animations in CoD4
multiplayer, so the bind pose (arms lowered, hands forward) is what players see.

Inputs are OpenAssetTools XMODEL_EXPORT dumps of `body_opencj_dark` and
`head_opencj_dark` (Unlinker `--model-format XMODEL_EXPORT`). They are derived
from Call of Duty 4 stock assets and are not stored in this repository; see
`client-mod/assets/clip-hologram/README.md`.

The script writes task-owned files beneath a Mod Tools installation:

- `model_export/opencj_clip_hologram/*.XMODEL_EXPORT` (high and medium detail),
- `texture_assets/opencj_clip_hologram/opencj_clip_hologram_col.tga`,
- `source_data/opencj_clip_hologram.gdt`.

Then convert the material before the model:

    converter.exe -nopause -nocachedownload -single material opencj_clip_hologram_glow
    converter.exe -nopause -nocachedownload -single xmodel opencj_clip_hologram
"""

import argparse
import math
import re
import struct
from pathlib import Path

ASSET_NAME = "opencj_clip_hologram"
# GDT entry names share one namespace, so the material cannot reuse the model's name.
MATERIAL_NAME = "opencj_clip_hologram_glow"

# The head model is rooted at this body bone; its vertices are in that bone's frame.
HEAD_ROOT_BONE = "j_spine4"
# Bones present in both exports, used to prove the head lands on the body.
HEAD_ALIGNMENT_BONES = ("j_neck", "j_head")
HEAD_ALIGNMENT_TOLERANCE_UNITS = 0.05

# One bright scan line every SCANLINE_PERIOD_UNITS of height (a player is about 72 units tall).
SCANLINE_PERIOD_UNITS = 4.0
TEXTURE_WIDTH_PX = 8
TEXTURE_HEIGHT_PX = 32
HOLOGRAM_RED = (255, 48, 36)

# Distances at which the converter switches to the next detail level, in map units.
HIGH_DETAIL_DISTANCE = 600
MEDIUM_DETAIL_DISTANCE = 6000


class Bone:
    def __init__(self, name, parent_index):
        self.name = name
        self.parent_index = parent_index
        self.offset = (0.0, 0.0, 0.0)
        self.x_axis = (1.0, 0.0, 0.0)
        self.y_axis = (0.0, 1.0, 0.0)
        self.z_axis = (0.0, 0.0, 1.0)


class Mesh:
    """Vertex positions and triangle corners (vertex index, normal) of one export."""

    def __init__(self):
        self.bones = []
        self.positions = []
        self.triangles = []

    def bone(self, name):
        for bone in self.bones:
            if bone.name == name:
                return bone
        raise ValueError(f"bone {name} is missing from the export")


def parse_vector(text):
    return tuple(float(part) for part in text.replace(",", " ").split())


def parse_export(path):
    """Read bones, vertex positions and triangles; weights and UVs are not needed."""
    mesh = Mesh()
    lines = [line.strip() for line in Path(path).read_text().splitlines()]
    current_bone = None
    current_triangle = None
    section = "header"
    for line in lines:
        if not line or line.startswith("//"):
            continue
        if line.startswith("NUMVERTS"):
            section = "vertices"
            continue
        if line.startswith("NUMFACES"):
            section = "faces"
            continue
        if line.startswith("NUMOBJECTS"):
            section = "objects"
            continue
        if section == "header":
            declaration = re.match(r'BONE (\d+) (-?\d+) "(.*)"$', line)
            if declaration:
                mesh.bones.append(Bone(declaration.group(3), int(declaration.group(2))))
                continue
            block = re.match(r"BONE (\d+)$", line)
            if block:
                current_bone = mesh.bones[int(block.group(1))]
            elif current_bone is not None and line.startswith("OFFSET "):
                current_bone.offset = parse_vector(line[7:])
            elif current_bone is not None and line.startswith("X "):
                current_bone.x_axis = parse_vector(line[2:])
            elif current_bone is not None and line.startswith("Y "):
                current_bone.y_axis = parse_vector(line[2:])
            elif current_bone is not None and line.startswith("Z "):
                current_bone.z_axis = parse_vector(line[2:])
        elif section == "vertices":
            if line.startswith("OFFSET "):
                mesh.positions.append(parse_vector(line[7:]))
        elif section == "faces":
            if line.startswith("TRI "):
                current_triangle = []
                mesh.triangles.append(current_triangle)
            elif line.startswith("VERT "):
                current_triangle.append([int(line[5:]), None])
            elif line.startswith("NORMAL "):
                current_triangle[-1][1] = parse_vector(line[7:])
    for triangle in mesh.triangles:
        if len(triangle) != 3 or any(normal is None for _, normal in triangle):
            raise ValueError(f"{path}: incomplete triangle")
    return mesh


def to_body_space(root, point):
    """Map a point from the head root bone's frame into body model space."""
    return tuple(root.offset[axis] + point[0] * root.x_axis[axis] + point[1] * root.y_axis[axis] +
                 point[2] * root.z_axis[axis] for axis in range(3))


def rotate_to_body_space(root, direction):
    return tuple(direction[0] * root.x_axis[axis] + direction[1] * root.y_axis[axis] +
                 direction[2] * root.z_axis[axis] for axis in range(3))


def check_head_alignment(body, head):
    """Fail instead of writing a model whose head floats beside the body."""
    root = body.bone(HEAD_ROOT_BONE)
    for name in HEAD_ALIGNMENT_BONES:
        placed = to_body_space(root, head.bone(name).offset)
        expected = body.bone(name).offset
        error = math.dist(placed, expected)
        if error > HEAD_ALIGNMENT_TOLERANCE_UNITS:
            raise ValueError(f"head bone {name} lands {error:.3f} units from the body's")


def merge(body, head):
    """Return (positions, triangles) of body and head joined in body model space."""
    root = body.bone(HEAD_ROOT_BONE)
    positions = list(body.positions)
    triangles = [list(triangle) for triangle in body.triangles]
    first_head_vertex = len(positions)
    for position in head.positions:
        positions.append(to_body_space(root, position))
    for triangle in head.triangles:
        moved = []
        for vertex_index, normal in triangle:
            moved.append([first_head_vertex + vertex_index, rotate_to_body_space(root, normal)])
        triangles.append(moved)
    return positions, triangles


def format_vector(values, separator):
    return separator.join(f"{value:.6f}" for value in values)


def scanline_uv(position):
    # Map height to V so the texture's scan lines run horizontally around the figure.
    return 0.5, position[2] / SCANLINE_PERIOD_UNITS


def write_export(path, positions, triangles):
    lines = ["// OpenCJ clip-marker hologram, generated by build_clip_hologram.py", "MODEL",
             "VERSION 6", "", "NUMBONES 1", 'BONE 0 -1 "tag_origin"', "", "BONE 0",
             "OFFSET 0.000000, 0.000000, 0.000000", "SCALE 1.000000, 1.000000, 1.000000",
             "X 1.000000, 0.000000, 0.000000", "Y 0.000000, 1.000000, 0.000000",
             "Z 0.000000, 0.000000, 1.000000", "", f"NUMVERTS {len(positions)}"]
    for index, position in enumerate(positions):
        lines += [f"VERT {index}", "OFFSET " + format_vector(position, ", "), "BONES 1",
                  "BONE 0 1.000000", ""]
    lines.append(f"NUMFACES {len(triangles)}")
    for triangle in triangles:
        lines.append("TRI 0 0 0 0")
        for vertex_index, normal in triangle:
            u, v = scanline_uv(positions[vertex_index])
            lines += [f"VERT {vertex_index}", "NORMAL " + format_vector(normal, " "),
                      "COLOR 1.000000 1.000000 1.000000 1.000000", f"UV 1 {u:.6f} {v:.6f}"]
    lines += ["", "NUMOBJECTS 1", 'OBJECT 0 "hologram"', "", "NUMMATERIALS 1",
              f'MATERIAL 0 "{MATERIAL_NAME}" "Lambert" "{ASSET_NAME}_col.tga"',
              "COLOR 0.000000 0.000000 0.000000 1.000000",
              "TRANSPARENCY 0.000000 0.000000 0.000000 1.000000",
              "AMBIENTCOLOR 0.000000 0.000000 0.000000 1.000000",
              "INCANDESCENCE 0.000000 0.000000 0.000000 1.000000", "COEFFS 0.800000 0.000000",
              "GLOW 0.000000 0", "REFRACTIVE 6 1.000000",
              "SPECULARCOLOR -1.000000 -1.000000 -1.000000 1.000000",
              "REFLECTIVECOLOR -1.000000 -1.000000 -1.000000 1.000000",
              "REFLECTIVE -1 -1.000000", "BLINN -1.000000 -1.000000", "PHONG -1.000000"]
    path.write_text("\n".join(lines) + "\n")


def scanline_brightness(row):
    """A sharp bright line followed by a dimmer fading band, repeating each texture height."""
    bright_rows = 3
    if row < bright_rows:
        return 1.0
    fade = (row - bright_rows) / (TEXTURE_HEIGHT_PX - bright_rows)
    return 0.55 - 0.25 * fade


def write_texture(path):
    """Write an uncompressed 24-bit TGA (bottom-up rows, BGR order)."""
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, TEXTURE_WIDTH_PX,
                         TEXTURE_HEIGHT_PX, 24, 0)
    pixels = bytearray()
    for row_from_bottom in range(TEXTURE_HEIGHT_PX):
        row = TEXTURE_HEIGHT_PX - 1 - row_from_bottom
        brightness = scanline_brightness(row)
        red, green, blue = (round(channel * brightness) for channel in HOLOGRAM_RED)
        pixels += bytes((blue, green, red)) * TEXTURE_WIDTH_PX
    path.write_bytes(header + bytes(pixels))


def write_gdt(path, high_detail_name, medium_detail_name):
    texture = f"texture_assets\\\\{ASSET_NAME}\\\\{ASSET_NAME}_col.tga"
    # Facing surfaces stay faint; edges (silhouette) brighten, which reads as a hologram.
    material_properties = {
        "materialType": "model unlit",
        "surfaceType": "<none>",
        "usage": "<not in editor>",
        "colorMap": texture,
        "tileColor": "tile both",
        "nopicmipColor": "1",
        "blendFunc": "Add",
        "falloff": "1",
        "falloffBeginAngle": "20",
        "falloffEndAngle": "75",
        "falloffBeginColor": "0.220000 0.220000 0.220000 1.000000",
        "falloffEndColor": "0.900000 0.900000 0.900000 1.000000",
    }
    model_properties = {
        "type": "rigid",
        "filename": f"{ASSET_NAME}\\\\{high_detail_name}",
        "collisionLOD": "None",
        "highLodDist": str(HIGH_DETAIL_DISTANCE),
        "mediumLod": f"{ASSET_NAME}\\\\{medium_detail_name}",
        "mediumLodDist": str(MEDIUM_DETAIL_DISTANCE),
    }
    lines = ["{", f'\t"{MATERIAL_NAME}" ( "material.gdf" )', "\t{"]
    for key, value in material_properties.items():
        lines.append(f'\t\t"{key}" "{value}"')
    lines += ["\t}", f'\t"{ASSET_NAME}" ( "xmodel.gdf" )', "\t{"]
    for key, value in model_properties.items():
        lines.append(f'\t\t"{key}" "{value}"')
    lines += ["\t}", "}"]
    path.write_text("\n".join(lines) + "\n")


def build_detail_level(body_path, head_path, output_path):
    body = parse_export(body_path)
    head = parse_export(head_path)
    check_head_alignment(body, head)
    positions, triangles = merge(body, head)
    write_export(output_path, positions, triangles)
    print(f"{output_path.name}: {len(positions)} vertices, {len(triangles)} triangles")


def parse_arguments():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--mod-tools", required=True, type=Path,
                        help="Mod Tools installation that receives the converter inputs")
    parser.add_argument("--dump-dir", required=True, type=Path,
                        help="OpenAssetTools model_export folder with the dark body and head")
    parser.add_argument("--replace", action="store_true",
                        help="overwrite this task's earlier inputs instead of refusing")
    return parser.parse_args()


def main():
    options = parse_arguments()
    model_directory = options.mod_tools / "model_export" / ASSET_NAME
    texture_directory = options.mod_tools / "texture_assets" / ASSET_NAME
    gdt_path = options.mod_tools / "source_data" / f"{ASSET_NAME}.gdt"
    existing = [path for path in (model_directory, texture_directory, gdt_path) if path.exists()]
    if existing and not options.replace:
        raise FileExistsError(f"{existing[0]} already exists; pass --replace to overwrite it")
    model_directory.mkdir(parents=True, exist_ok=True)
    texture_directory.mkdir(parents=True, exist_ok=True)

    # LOD1 keeps the silhouette smooth enough for rim falloff at a fraction of LOD0's cost.
    high_detail_name = f"{ASSET_NAME}.XMODEL_EXPORT"
    medium_detail_name = f"{ASSET_NAME}_medium.XMODEL_EXPORT"
    dump = options.dump_dir
    build_detail_level(dump / "body_opencj_dark_lod1.xmodel_export",
                       dump / "head_opencj_dark_lod1.xmodel_export",
                       model_directory / high_detail_name)
    build_detail_level(dump / "body_opencj_dark_lod3.xmodel_export",
                       dump / "head_opencj_dark_lod3.xmodel_export",
                       model_directory / medium_detail_name)
    write_texture(texture_directory / f"{ASSET_NAME}_col.tga")
    write_gdt(gdt_path, high_detail_name, medium_detail_name)
    print("wrote", model_directory, texture_directory, gdt_path)


if __name__ == "__main__":
    main()
