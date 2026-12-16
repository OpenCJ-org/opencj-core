"""Render a looping menu film from licensed CoD4 GLB meshes and decoded stock clips.

Run inside Blender with --python-exit-code 1. Models, textures and decoded animation
tracks are external licensed inputs; this repository stores only the scene recipe.
"""

import argparse
import bisect
import json
import math
from pathlib import Path
import struct
import sys

import bpy
from mathutils import Matrix
from mathutils import Quaternion
from mathutils import Vector

INCH_TO_METRE = 0.0254
ENGINE_GRAVITY_UNITS_S2 = 800
STOCK_JUMP_HEIGHT_UNITS = 39
CAMERA_FOCUS_HEIGHT_M = 0.85


def parse_arguments():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model-dir", type=Path, required=True)
    parser.add_argument("--animation-dir", type=Path, required=True)
    parser.add_argument("--weapon-dir", type=Path, required=True)
    parser.add_argument("--material-inputs", type=Path, required=True)
    parser.add_argument("--planet-inputs", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--scene", type=Path, default=Path(__file__).parents[1] / "assets/main-menu/scene.json")
    parser.add_argument("--first-frame", type=int, default=0)
    parser.add_argument("--last-frame", type=int)
    parser.add_argument("--samples", type=int, default=16)
    parser.add_argument("--frame-step", type=int, default=1)
    parser.add_argument("--save-blend", action="store_true")
    parser.add_argument("--layers", action="store_true", help="Render a fixed sky and native-resolution cropped RGBA foreground")
    separator = sys.argv.index("--") if "--" in sys.argv else len(sys.argv)
    return parser.parse_args(sys.argv[separator + 1:])


def read_glb_skeleton(path):
    """Keep the original bone axes; Blender may choose different display axes."""
    payload = path.read_bytes()
    if payload[:4] != b"glTF":
        raise ValueError(f"Expected a binary glTF model: {path}")
    json_size = struct.unpack_from("<I", payload, 12)[0]
    document = json.loads(payload[20:20 + json_size])
    joints = set(document["skins"][0]["joints"])
    skeleton = {}

    def visit(index, parent_name, parent_matrix):
        node = document["nodes"][index]
        if index not in joints:
            return
        rotation = node.get("rotation", [0, 0, 0, 1])
        quaternion = Quaternion((rotation[3], *rotation[:3]))
        local_matrix = Matrix.Translation(node.get("translation", [0, 0, 0])) @ quaternion.to_matrix().to_4x4()
        if parent_name is None:
            local_matrix = Matrix.Rotation(math.pi / 2, 4, "X") @ local_matrix
        global_matrix = parent_matrix @ local_matrix
        skeleton[node["name"]] = {
            "parent": parent_name,
            "translation": local_matrix.to_translation(),
            "rotation": local_matrix.to_quaternion(),
            "bind": global_matrix,
        }
        for child in node.get("children", []):
            visit(child, node["name"], global_matrix)

    visit(document["skins"][0]["skeleton"], None, Matrix.Identity(4))
    return skeleton


def import_character_part(path):
    existing = set(bpy.context.scene.objects)
    bpy.ops.import_scene.gltf(filepath=str(path))
    imported = set(bpy.context.scene.objects) - existing
    armatures = [obj for obj in imported if obj.type == "ARMATURE"]
    if len(armatures) != 1:
        raise ValueError(f"Expected one rig in {path}, got {len(armatures)}")
    armature = armatures[0]
    skeleton = read_glb_skeleton(path)
    corrections = {}
    for name, bone in skeleton.items():
        corrections[name] = bone["bind"].inverted() @ armature.data.bones[name].matrix_local
    meshes = [obj for obj in imported if obj.type == "MESH" and not obj.name.startswith("Icosphere")]
    for obj in imported:
        if obj.name.startswith("Icosphere"):
            bpy.data.objects.remove(obj, do_unlink=True)
    return armature, skeleton, corrections, meshes


def load_material_inputs(manifest_path):
    """Require every prepared stock texture before starting the expensive render."""
    document = json.loads(manifest_path.read_text())
    if document.get("format") != "OpenCJ private Blender material inputs v1":
        raise ValueError("Unsupported stock-material input manifest")
    materials = document["materials"]
    for material_name, material in materials.items():
        for role in ["diffuse", "normal", "specular", "gloss"]:
            filename = material[role]
            if role == "normal" and filename is None:
                continue
            texture_path = manifest_path.parent / filename
            if not texture_path.is_file():
                raise FileNotFoundError(f"Missing {material_name} {role} texture: {texture_path}")
    return materials


def make_stock_material(material_name, inputs, directory):
    """Retain stock color/relief/specular variation with an offline PBR approximation."""
    material = bpy.data.materials.new(f"menu_stock::{material_name}")
    material.use_nodes = True
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    shader = nodes.get("Principled BSDF")
    shader.inputs["Metallic"].default_value = inputs["metallic_suggestion"]
    textures = {}
    for role in ["diffuse", "normal", "specular", "gloss"]:
        filename = inputs[role]
        if filename is None:
            continue
        texture = nodes.new("ShaderNodeTexImage")
        texture.image = bpy.data.images.load(str(directory / filename), check_existing=True)
        texture.image.colorspace_settings.name = "sRGB" if role == "diffuse" else "Non-Color"
        texture.label = f"Original CoD4 {role}"
        textures[role] = texture
    links.new(textures["diffuse"].outputs["Color"], shader.inputs["Base Color"])
    if inputs["alpha_mode"] == "CLIP":
        cutoff = nodes.new("ShaderNodeMath")
        cutoff.operation = "GREATER_THAN"
        cutoff.inputs[1].default_value = inputs["alpha_cutoff"]
        links.new(textures["diffuse"].outputs["Alpha"], cutoff.inputs[0])
        links.new(cutoff.outputs[0], shader.inputs["Alpha"])
    if "normal" in textures:
        normal = nodes.new("ShaderNodeNormalMap")
        normal.inputs["Strength"].default_value = 1.0
        links.new(textures["normal"].outputs["Color"], normal.inputs["Color"])
        links.new(normal.outputs["Normal"], shader.inputs["Normal"])
    specular = nodes.new("ShaderNodeRGBToBW")
    links.new(textures["specular"].outputs["Color"], specular.inputs["Color"])
    links.new(specular.outputs["Val"], shader.inputs["Specular IOR Level"])
    links.new(textures["specular"].outputs["Color"], shader.inputs["Specular Tint"])
    roughness = nodes.new("ShaderNodeMapRange")
    roughness.inputs["From Min"].default_value = 0
    roughness.inputs["From Max"].default_value = 1
    roughness.inputs["To Min"].default_value = 0.9
    roughness.inputs["To Max"].default_value = 0.12
    links.new(textures["gloss"].outputs["Color"], roughness.inputs["Value"])
    links.new(roughness.outputs["Result"], shader.inputs["Roughness"])
    return material


def apply_stock_materials(parts, inputs, directory):
    """Preserve the original per-surface material assignment across body/head/weapon."""
    prepared = {}
    for part in parts:
        _, _, _, meshes = part
        for mesh in meshes:
            for index, imported in enumerate(mesh.data.materials):
                material_name = imported.name
                if material_name not in inputs:
                    base_name, separator, suffix = material_name.rpartition(".")
                    if separator and suffix.isdecimal() and base_name in inputs:
                        material_name = base_name
                    else:
                        raise ValueError(f"Stock material has no prepared textures: {material_name}")
                if material_name not in prepared:
                    prepared[material_name] = make_stock_material(material_name, inputs[material_name], directory)
                mesh.data.materials[index] = prepared[material_name]


def make_material(name, colour, roughness=0.6, metallic=0.0, emission=0.0):
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    shader = material.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = (*colour, 1)
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Metallic"].default_value = metallic
    shader.inputs["Emission Color"].default_value = (*colour, 1)
    shader.inputs["Emission Strength"].default_value = emission
    return material


def cube(name, centre, dimensions, material, bevel=0.03):
    bpy.ops.mesh.primitive_cube_add(size=1, location=centre)
    obj = bpy.context.object
    obj.name = name
    obj.dimensions = dimensions
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    obj.data.materials.append(material)
    if bevel:
        modifier = obj.modifiers.new("Soft manufactured edges", "BEVEL")
        modifier.width = bevel
        modifier.segments = 2
        obj.modifiers.new("Weighted corner normals", "WEIGHTED_NORMAL")
    return obj


def octagonal_platform(centre, width, depth, deck, chassis, trim):
    """An inset deck on a tapered eight-sided frame, repeated at every landing."""
    corner = min(width, depth) * 0.16
    half_width = width / 2
    half_depth = depth / 2
    outline = [(-half_width + corner, -half_depth), (half_width - corner, -half_depth),
               (half_width, -half_depth + corner), (half_width, half_depth - corner),
               (half_width - corner, half_depth), (-half_width + corner, half_depth),
               (-half_width, half_depth - corner), (-half_width, -half_depth + corner)]
    vertices = []
    for scale, height in [(0.8, -0.36), (1.0, -0.035), (0.95, 0.0)]:
        for x, y in outline:
            vertices.append(centre + Vector((x * scale, y * scale, height)))
    faces = [tuple(reversed(range(8)))]
    for ring in range(2):
        for index in range(8):
            following = (index + 1) % 8
            faces.append((ring * 8 + index, ring * 8 + following,
                          (ring + 1) * 8 + following, (ring + 1) * 8 + index))
    faces.append(tuple(range(16, 24)))
    mesh = bpy.data.meshes.new("Tapered octagonal platform")
    mesh.from_pydata(vertices, [], faces)
    mesh.materials.append(chassis)
    mesh.materials.append(deck)
    mesh.polygons[-1].material_index = 1
    platform = bpy.data.objects.new(mesh.name, mesh)
    bpy.context.collection.objects.link(platform)
    bevel = platform.modifiers.new("Machined platform corners", "BEVEL")
    bevel.width = 0.018
    bevel.segments = 2
    platform.modifiers.new("Platform weighted normals", "WEIGHTED_NORMAL")
    for index, (x, y) in enumerate(outline):
        next_x, next_y = outline[(index + 1) % len(outline)]
        midpoint = centre + Vector(((x + next_x) / 2, (y + next_y) / 2, -0.028))
        edge = cube("Cyan platform perimeter", midpoint,
                    (math.hypot(next_x - x, next_y - y), 0.022, 0.022), trim, 0.006)
        edge.rotation_euler.z = math.atan2(next_y - y, next_x - x)
    for offset in [-0.38, 0.38]:
        cube("Deck panel seam", centre + Vector((offset, 0, 0.002)),
             (0.012, depth * 0.68, 0.006), chassis, 0.001)
    for x in [-width * 0.31, width * 0.31]:
        for y in [-depth * 0.31, depth * 0.31]:
            cube("Inset deck fastener", centre + Vector((x, y, 0.005)),
                 (0.06, 0.06, 0.009), chassis, 0.015)
    cube("Floating platform underlight", centre - Vector((0, 0, 0.29)),
         (width * 0.5, depth * 0.5, 0.018), trim, 0.01)


def textured_metal(name, colour, metallic, roughness, grain_scale):
    material = make_material(name, colour, roughness, metallic)
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    noise = nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = grain_scale
    noise.inputs["Detail"].default_value = 3
    bump = nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.24
    bump.inputs["Distance"].default_value = 0.035
    links.new(noise.outputs["Fac"], bump.inputs["Height"])
    links.new(bump.outputs["Normal"], nodes.get("Principled BSDF").inputs["Normal"])
    return material


def course_materials():
    """The platform and bounce materials, shared with the player guide's renders."""
    chassis = make_material("Blue black platform chassis", (0.012, 0.024, 0.04), 0.35, 0.65)
    deck = textured_metal("Inset brushed blue steel deck", (0.11, 0.18, 0.23), 0.5, 0.5, 90)
    cyan = make_material("Cyan platform edge lights", (0.025, 0.53, 0.68), 0.35, emission=2.2)
    stone = textured_metal("Pale mineral bounce face", (0.42, 0.46, 0.5), 0.0, 0.86, 45)
    stone_nodes = stone.node_tree.nodes
    stone_links = stone.node_tree.links
    mineral_noise = stone_nodes.new("ShaderNodeTexNoise")
    mineral_noise.inputs["Scale"].default_value = 3.2
    mineral_noise.inputs["Detail"].default_value = 3
    mineral_colour = stone_nodes.new("ShaderNodeValToRGB")
    mineral_colour.color_ramp.elements[0].position = 0.32
    mineral_colour.color_ramp.elements[0].color = (0.075, 0.078, 0.08, 1)
    mineral_colour.color_ramp.elements[1].position = 0.68
    mineral_colour.color_ramp.elements[1].color = (0.32, 0.30, 0.27, 1)
    stone_links.new(mineral_noise.outputs["Fac"], mineral_colour.inputs["Fac"])
    stone_links.new(mineral_colour.outputs["Color"], stone_nodes.get("Principled BSDF").inputs["Base Color"])
    dark_stone = make_material("Dark faceted bounce body", (0.028, 0.043, 0.065), 0.8, 0.0)
    side_stone = make_material("Bounce cut side facets", (0.065, 0.085, 0.11), 0.8, 0.0)
    amber = make_material("Amber bounce trim", (1.0, 0.27, 0.025), 0.35, emission=2.8)
    return {
        "chassis": chassis, "deck": deck, "cyan": cyan, "stone": stone,
        "dark_stone": dark_stone, "side_stone": side_stone, "amber": amber,
    }


def faceted_bounce(face_point, rotation, run, span, rise, materials):
    """A solid faceted stone whose working face rises along the rotated +x axis.

    The face plane passes through face_point with slope rise / run; its lower edge
    lies 0.42 of the rise below that point.
    """
    origin = face_point - Vector((0, 0, rise * 0.42))
    low_x = -run * 0.42
    high_x = run * 0.58
    # All six front vertices remain on the validated contact plane.
    points = [
        (low_x, -span * 0.34, 0),
        (low_x + run * 0.10, -span / 2, rise * 0.10),
        (high_x, -span * 0.36, rise),
        (high_x, span * 0.36, rise),
        (low_x + run * 0.10, span / 2, rise * 0.10),
        (low_x, span * 0.34, 0),
        (high_x + 0.46, -span * 0.31, rise * 0.55),
        (high_x + 0.46, span * 0.31, rise * 0.55),
        (high_x + 1.0, -span * 0.36, -0.22),
        (high_x + 1.0, span * 0.36, -0.22),
        (low_x - 0.035, -span * 0.40, -0.22),
        (low_x - 0.035, span * 0.40, -0.22),
    ]
    vertices = [origin + rotation @ Vector(point) for point in points]
    faces = [(0, 1, 2, 3, 4, 5), (2, 6, 7, 3), (6, 8, 9, 7),
             (0, 10, 8, 6, 2, 1), (5, 4, 3, 7, 9, 11),
             (0, 5, 11, 10), (10, 11, 9, 8)]
    mesh = bpy.data.meshes.new("Solid faceted stone bounce")
    mesh.from_pydata(vertices, [], faces)
    mesh.materials.append(materials["dark_stone"])
    mesh.materials.append(materials["stone"])
    mesh.materials.append(materials["side_stone"])
    mesh.polygons[0].material_index = 1
    mesh.polygons[1].material_index = 2
    mesh.polygons[3].material_index = 2
    wedge = bpy.data.objects.new(mesh.name, mesh)
    bpy.context.collection.objects.link(wedge)
    bevel = wedge.modifiers.new("Clipped stone edges", "BEVEL")
    bevel.width = 0.022
    bevel.segments = 2
    wedge.modifiers.new("Stone facet normals", "WEIGHTED_NORMAL")
    marker_position = origin + rotation @ Vector((low_x + 0.18, -span * 0.45, 0.24))
    marker = cube("Small amber side inset", marker_position, (0.18, 0.025, 0.025), materials["amber"], 0.005)
    marker.rotation_euler = rotation.to_euler()
    return wedge


def build_course(config):
    """A forward repeating course with blue landing decks and faceted stone bounces."""
    materials = course_materials()
    course = config["floating_course"]
    start, contact, _, direction, period = course_positions(config)
    angle = math.radians(course["bounce_angle_degrees"])
    heading = math.radians(course["course_heading_degrees"])
    rotation = Matrix.Rotation(heading, 4, "Z")
    run = course["bounce_run_m"]
    span = course["bounce_width_m"]
    rise = run * math.tan(angle)
    width, depth = course["platform_size_m"]
    for repeat in range(-1, 3):
        offset = direction * (repeat * period)
        octagonal_platform(start + offset, width, depth, materials["deck"], materials["chassis"],
                           materials["cyan"])
        visual_contact = contact + offset + direction * course["bounce_visual_forward_offset_m"]
        faceted_bounce(visual_contact, rotation, run, span, rise, materials)


def sky_view_basis(config):
    rotation = Matrix.Rotation(math.radians(config["floating_course"]["course_heading_degrees"]), 4, "Z")
    offset = rotation @ Vector(config["camera"]["offset_m"])
    forward = (Vector((0, 0, CAMERA_FOCUS_HEIGHT_M)) - offset).normalized()
    right = forward.cross(Vector((0, 0, 1))).normalized()
    up = right.cross(forward).normalized()
    return forward, right, up


def build_night_world(config):
    """A procedural environment in every direction; no ground or backdrop plane."""
    world = bpy.context.scene.world
    world.use_nodes = True
    world.cycles.sampling_method = "NONE"
    nodes = world.node_tree.nodes
    links = world.node_tree.links
    nodes.clear()
    output = nodes.new("ShaderNodeOutputWorld")
    background = nodes.new("ShaderNodeBackground")
    background.inputs["Strength"].default_value = 0.8
    coordinate = nodes.new("ShaderNodeTexCoord")
    separate = nodes.new("ShaderNodeSeparateXYZ")
    links.new(coordinate.outputs["Normal"], separate.inputs["Vector"])
    remap = nodes.new("ShaderNodeMapRange")
    remap.inputs["From Min"].default_value = 1
    remap.inputs["From Max"].default_value = -1
    links.new(separate.outputs["Z"], remap.inputs["Value"])
    gradient = nodes.new("ShaderNodeValToRGB")
    stops = [(0, (0.001, 0.003, 0.012, 1)), (0.36, (0.003, 0.008, 0.027, 1)),
             (0.49, (0.008, 0.019, 0.048, 1)), (0.56, (0.004, 0.009, 0.034, 1)),
             (0.7, (0.0015, 0.003, 0.017, 1)), (1, (0.0005, 0.001, 0.008, 1))]
    ramp = gradient.color_ramp
    ramp.elements.remove(ramp.elements[1])
    ramp.elements[0].position, ramp.elements[0].color = stops[0]
    for position, colour in stops[1:]:
        ramp.elements.new(position).color = colour
    ramp.interpolation = "EASE"
    links.new(remap.outputs["Result"], gradient.inputs["Fac"])
    voronoi = nodes.new("ShaderNodeTexVoronoi")
    voronoi.inputs["Scale"].default_value = 70
    links.new(coordinate.outputs["Normal"], voronoi.inputs["Vector"])
    stars = nodes.new("ShaderNodeMath")
    stars.operation = "LESS_THAN"
    stars.inputs[1].default_value = 0.055
    links.new(voronoi.outputs["Distance"], stars.inputs[0])
    star_colour = nodes.new("ShaderNodeMixRGB")
    star_colour.blend_type = "MULTIPLY"
    star_colour.inputs[0].default_value = 1
    star_colour.inputs[2].default_value = (3.0, 4.0, 6.0, 1)
    links.new(stars.outputs[0], star_colour.inputs[1])
    combine = nodes.new("ShaderNodeMixRGB")
    combine.blend_type = "ADD"
    combine.inputs[0].default_value = 1
    forward, right, up = sky_view_basis(config)
    band_normal = (up * 0.74 + right * 0.66 + forward * 0.08).normalized()
    band_distance = nodes.new("ShaderNodeVectorMath")
    band_distance.operation = "DOT_PRODUCT"
    band_distance.inputs[1].default_value = band_normal
    links.new(coordinate.outputs["Normal"], band_distance.inputs[0])
    absolute_distance = nodes.new("ShaderNodeMath")
    absolute_distance.operation = "ABSOLUTE"
    links.new(band_distance.outputs["Value"], absolute_distance.inputs[0])
    band = nodes.new("ShaderNodeMapRange")
    band.interpolation_type = "SMOOTHERSTEP"
    band.inputs["From Min"].default_value = 0
    band.inputs["From Max"].default_value = 0.22
    band.inputs["To Min"].default_value = 1
    band.inputs["To Max"].default_value = 0
    links.new(absolute_distance.outputs[0], band.inputs["Value"])
    clouds = nodes.new("ShaderNodeTexNoise")
    clouds.inputs["Scale"].default_value = 9
    clouds.inputs["Detail"].default_value = 6
    clouds.inputs["Roughness"].default_value = 0.72
    links.new(coordinate.outputs["Normal"], clouds.inputs["Vector"])
    density = nodes.new("ShaderNodeMath")
    density.operation = "MULTIPLY"
    links.new(band.outputs["Result"], density.inputs[0])
    links.new(clouds.outputs["Fac"], density.inputs[1])
    galaxy = nodes.new("ShaderNodeMixRGB")
    galaxy.blend_type = "MULTIPLY"
    galaxy.inputs[0].default_value = 1
    galaxy.inputs[2].default_value = (0.055, 0.035, 0.13, 1)
    links.new(density.outputs[0], galaxy.inputs[1])
    nebula_sky = nodes.new("ShaderNodeMixRGB")
    nebula_sky.blend_type = "ADD"
    nebula_sky.inputs[0].default_value = 1
    links.new(gradient.outputs["Color"], nebula_sky.inputs[1])
    links.new(galaxy.outputs["Color"], nebula_sky.inputs[2])
    links.new(nebula_sky.outputs["Color"], combine.inputs[1])
    links.new(star_colour.outputs["Color"], combine.inputs[2])
    # The galaxy is decorative; non-camera rays keep the approved starfield lighting.
    original_sky = nodes.new("ShaderNodeMixRGB")
    original_sky.blend_type = "ADD"
    original_sky.inputs[0].default_value = 1
    links.new(gradient.outputs["Color"], original_sky.inputs[1])
    links.new(star_colour.outputs["Color"], original_sky.inputs[2])
    light_path = nodes.new("ShaderNodeLightPath")
    camera_sky = nodes.new("ShaderNodeMixRGB")
    links.new(light_path.outputs["Is Camera Ray"], camera_sky.inputs[0])
    links.new(original_sky.outputs["Color"], camera_sky.inputs[1])
    links.new(combine.outputs["Color"], camera_sky.inputs[2])
    links.new(camera_sky.outputs["Color"], background.inputs["Color"])
    links.new(background.outputs[0], output.inputs["Surface"])


def load_planet_inputs(manifest_path):
    document = json.loads(manifest_path.read_text())
    textures = document["textures"]
    for key in ["gas_giant", "rocky"]:
        texture_path = manifest_path.parent / textures[key]["file"]
        if not texture_path.is_file():
            raise FileNotFoundError(f"Missing celestial texture: {texture_path}")
    return textures


def make_planet_material(name, texture_path, rocky, radius):
    """Use a real full-sphere planetary map under separately linked sunlight."""
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    shader = nodes.get("Principled BSDF")
    shader.inputs["Roughness"].default_value = 0.88 if rocky else 0.65
    shader.inputs["Metallic"].default_value = 0
    shader.inputs["Specular IOR Level"].default_value = 0.15
    texture = nodes.new("ShaderNodeTexImage")
    texture.image = bpy.data.images.load(str(texture_path), check_existing=True)
    texture.image.colorspace_settings.name = "sRGB"
    texture.extension = "REPEAT"
    links.new(texture.outputs["Color"], shader.inputs["Base Color"])
    if rocky:
        # Modest image relief is an artistic approximation, not a lunar height map.
        relief = nodes.new("ShaderNodeBump")
        relief.inputs["Strength"].default_value = 0.22
        relief.inputs["Distance"].default_value = radius * 0.018
        links.new(texture.outputs["Color"], relief.inputs["Height"])
        links.new(relief.outputs["Normal"], shader.inputs["Normal"])
    return material


def make_planet_rings(radius, rotation):
    """Thin dusty annuli with a broad gap, fine radial variation and real shadows."""
    segments = 192
    inner_radius = radius * 1.32
    outer_radius = radius * 2.08
    vertices = []
    for index in range(segments):
        angle = math.tau * index / segments
        for ring_radius in [inner_radius, outer_radius]:
            vertices.append((ring_radius * math.cos(angle), ring_radius * math.sin(angle), 0))
    faces = []
    for index in range(segments):
        following = (index + 1) % segments
        faces.append((2 * index, 2 * following, 2 * following + 1, 2 * index + 1))
    mesh = bpy.data.meshes.new("Dusty planetary annuli")
    mesh.from_pydata(vertices, [], faces)
    uv = mesh.uv_layers.new(name="Ring coordinates")
    for polygon in mesh.polygons:
        index = polygon.index
        coordinates = [(index / segments, 0), ((index + 1) / segments, 0),
                       ((index + 1) / segments, 1), (index / segments, 1)]
        for loop_index, coordinate in zip(polygon.loop_indices, coordinates):
            uv.data[loop_index].uv = coordinate
    rings = bpy.data.objects.new("Ringed storm planet dust rings", mesh)
    bpy.context.collection.objects.link(rings)
    rings.rotation_euler = rotation.to_euler()
    material = make_material("Icy mineral ring particles", (0.32, 0.29, 0.25), 0.95)
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    shader = nodes.get("Principled BSDF")
    coordinates = nodes.new("ShaderNodeTexCoord")
    separate = nodes.new("ShaderNodeSeparateXYZ")
    links.new(coordinates.outputs["UV"], separate.inputs["Vector"])
    pattern = nodes.new("ShaderNodeValToRGB")
    pattern.color_ramp.elements.remove(pattern.color_ramp.elements[1])
    stops = [(0.0, (0.15, 0.14, 0.13, 0.0)), (0.07, (0.32, 0.30, 0.27, 0.7)),
             (0.40, (0.44, 0.41, 0.36, 0.8)), (0.49, (0.12, 0.11, 0.10, 0.05)),
             (0.56, (0.10, 0.09, 0.08, 0.0)), (0.62, (0.56, 0.53, 0.48, 0.85)),
             (0.90, (0.33, 0.32, 0.30, 0.6)), (1.0, (0.20, 0.20, 0.19, 0.0))]
    pattern.color_ramp.elements[0].position, pattern.color_ramp.elements[0].color = stops[0]
    for position, colour in stops[1:]:
        pattern.color_ramp.elements.new(position).color = colour
    links.new(separate.outputs["Y"], pattern.inputs["Fac"])
    links.new(pattern.outputs["Color"], shader.inputs["Base Color"])
    radial_noise = nodes.new("ShaderNodeTexNoise")
    radial_noise.noise_dimensions = "1D"
    radial_noise.inputs["Scale"].default_value = 120
    radial_noise.inputs["Detail"].default_value = 2
    links.new(separate.outputs["Y"], radial_noise.inputs["W"])
    opacity = nodes.new("ShaderNodeMath")
    opacity.operation = "MULTIPLY"
    links.new(pattern.outputs["Alpha"], opacity.inputs[0])
    links.new(radial_noise.outputs["Fac"], opacity.inputs[1])
    links.new(opacity.outputs[0], shader.inputs["Alpha"])
    rings.data.materials.append(material)
    return rings


def make_atmosphere(radius, rotation, light_direction):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=64, ring_count=32, radius=radius * 1.018)
    atmosphere = bpy.context.object
    atmosphere.name = "Thin illuminated planetary atmosphere"
    atmosphere.rotation_euler = rotation.to_euler()
    for polygon in atmosphere.data.polygons:
        polygon.use_smooth = True
    material = bpy.data.materials.new("Sunlit blue atmospheric limb")
    material.use_nodes = True
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    nodes.clear()
    output = nodes.new("ShaderNodeOutputMaterial")
    transparent = nodes.new("ShaderNodeBsdfTransparent")
    emission = nodes.new("ShaderNodeEmission")
    emission.inputs["Color"].default_value = (0.025, 0.12, 0.32, 1)
    emission.inputs["Strength"].default_value = 0.6
    fresnel = nodes.new("ShaderNodeFresnel")
    fresnel.inputs["IOR"].default_value = 1.08
    geometry = nodes.new("ShaderNodeNewGeometry")
    sunlight = nodes.new("ShaderNodeVectorMath")
    sunlight.operation = "DOT_PRODUCT"
    sunlight.inputs[1].default_value = light_direction
    links.new(geometry.outputs["Normal"], sunlight.inputs[0])
    lit_limb = nodes.new("ShaderNodeMath")
    lit_limb.operation = "MULTIPLY"
    lit_limb.use_clamp = True
    links.new(fresnel.outputs["Fac"], lit_limb.inputs[0])
    links.new(sunlight.outputs["Value"], lit_limb.inputs[1])
    blend = nodes.new("ShaderNodeMixShader")
    links.new(lit_limb.outputs[0], blend.inputs[0])
    links.new(transparent.outputs[0], blend.inputs[1])
    links.new(emission.outputs[0], blend.inputs[2])
    links.new(blend.outputs[0], output.inputs["Surface"])
    atmosphere.data.materials.append(material)
    atmosphere.visible_shadow = False
    return atmosphere


def build_planets(config, texture_inputs, texture_directory):
    """Translate the complete distant system with the camera; keep directions fixed."""
    forward, right, up = sky_view_basis(config)
    light_direction = (-right * 0.5 + up * 0.7 - forward * 0.45).normalized()
    celestial_collection = bpy.data.collections.new("Celestial sunlight receivers only")
    bpy.context.scene.collection.children.link(celestial_collection)
    bpy.ops.object.light_add(type="SUN")
    sunlight = bpy.context.object
    sunlight.name = "Isolated celestial sunlight"
    sunlight.data.energy = 2.0
    sunlight.data.angle = math.radians(1.2)
    sunlight.data.color = (1.0, 0.93, 0.83)
    sunlight.rotation_euler = light_direction.to_track_quat("Z", "Y").to_euler()
    sunlight.light_linking.receiver_collection = celestial_collection
    planets = []
    for definition in config["celestial_background"]["planets"]:
        direction = (forward + right * definition["right_offset"] + up * definition["up_offset"]).normalized()
        axis = (up * 0.86 - forward * 0.40 + right * 0.24).normalized()
        rotation = axis.to_track_quat("Z", "Y").to_matrix().to_4x4()
        longitude = Matrix.Rotation(math.radians(definition["longitude_degrees"]), 4, "Z")
        bpy.ops.mesh.primitive_uv_sphere_add(segments=96, ring_count=48, radius=definition["radius_m"])
        planet = bpy.context.object
        planet.name = definition["name"]
        surface_rotation = rotation
        if definition["pole_flip"]:
            surface_rotation = surface_rotation @ Matrix.Rotation(math.pi, 4, "X")
        if "focus_uv" in definition:
            focus_u, focus_v = definition["focus_uv"]
            uv_values = planet.data.uv_layers.active.data
            closest_loop = min(range(len(uv_values)),
                               key=lambda index: (uv_values[index].uv.x - focus_u) ** 2
                               + (uv_values[index].uv.y - focus_v) ** 2)
            vertex_index = planet.data.loops[closest_loop].vertex_index
            feature = planet.data.vertices[vertex_index].co
            view_local = surface_rotation.inverted() @ (-direction)
            feature_angle = math.atan2(feature.y, feature.x)
            view_angle = math.atan2(view_local.y, view_local.x)
            longitude = Matrix.Rotation(view_angle - feature_angle, 4, "Z") @ longitude
        planet.rotation_euler = (surface_rotation @ longitude).to_euler()
        for polygon in planet.data.polygons:
            polygon.use_smooth = True
        texture = texture_inputs[definition["texture_key"]]
        material = make_planet_material(definition["name"], texture_directory / texture["file"],
                                        definition["texture_key"] == "rocky", definition["radius_m"])
        planet.data.materials.append(material)
        components = [planet]
        if definition["rings"]:
            components.append(make_planet_rings(definition["radius_m"], rotation))
            components.append(make_atmosphere(definition["radius_m"], rotation, light_direction))
        for component in components:
            celestial_collection.objects.link(component)
            component.visible_diffuse = False
            component.visible_glossy = False
            component.visible_transmission = False
            component.visible_volume_scatter = False
            planets.append((component, direction, definition["distance_m"]))
    return planets


def aim_at(obj, position):
    obj.rotation_euler = (Vector(position) - obj.location).to_track_quat("-Z", "Y").to_euler()


def build_lighting():
    lights = []
    for name, location, energy, size, colour in [
        ("Teal rim", (-1.0, 3.2, 4.5), 1100, 3.0, (0.10, 0.85, 1.0)),
        ("Soft frontal fill", (4.0, -5.0, 5.0), 450, 5.0, (0.38, 0.56, 0.66)),
        ("Warm edge", (-4.0, -0.5, 3.0), 500, 2.0, (0.8, 0.95, 1.0)),
    ]:
        bpy.ops.object.light_add(type="AREA", location=location)
        light = bpy.context.object
        light.name = name
        light.data.energy = energy
        light.data.shape = "DISK"
        light.data.size = size
        light.data.color = colour
        lights.append((light, Vector(location)))
    return lights


def load_clips(directory):
    clips = {}
    for name in ["pb_runjump_takeoff_pistol", "pb_runjump_land_pistol"]:
        clip = json.loads((directory / f"{name}.json").read_text())
        clip["by_bone"] = {track["bone"]: track for track in clip["tracks"]}
        clips[name] = clip
    return clips


def sample_channel(channel, clip_frame, rotation=False):
    frames = channel["frames"]
    right = bisect.bisect_right(frames, clip_frame)
    left = max(0, right - 1)
    right = min(right, len(frames) - 1)
    first = channel["values"][left]
    second = channel["values"][right]
    factor = 0.0
    if frames[right] != frames[left]:
        factor = (clip_frame - frames[left]) / (frames[right] - frames[left])
    if rotation:
        first = Quaternion((first[3], *first[:3]))
        second = Quaternion((second[3], *second[:3]))
        return first.slerp(second, factor)
    return Vector(first).lerp(Vector(second), factor)


def clip_local_pose(skeleton, clip, seconds):
    frame = max(0.0, seconds * clip["fps"])
    if clip["looped"]:
        frame %= clip["last_frame"]
    else:
        frame = min(clip["last_frame"], frame)
    pose = {}
    for name, bone in skeleton.items():
        translation = bone["translation"].copy()
        rotation = bone["rotation"].copy()
        track = clip["by_bone"].get(name)
        if track:
            # IW3 uses absolute local rotations and offsets from bind translations.
            rotation = sample_channel(track["rotation"], frame, True)
            translation += sample_channel(track["translation"], frame)
        pose[name] = (translation, rotation)
    return pose


def movement_parameters(config):
    """Use IW3 slope projection, a 333 FPS approach and a 250 FPS soft-landing rebound."""
    motion = config["motion"]
    gravity = motion["illustrative_gravity_units_s2"] * INCH_TO_METRE
    jump_speed = motion["takeoff_vertical_units_s"] * INCH_TO_METRE
    drop = motion["drop_units"] * INCH_TO_METRE
    approach_speed = motion["contact_horizontal_units_s"] * INCH_TO_METRE
    fall_time = (jump_speed + math.sqrt(jump_speed ** 2 + 2 * gravity * drop)) / gravity
    fall_speed = jump_speed - gravity * fall_time
    angle = math.radians(config["floating_course"]["bounce_angle_degrees"])
    speed = math.hypot(approach_speed, fall_speed)
    outward_speed = speed * math.cos(angle)
    # IW3's jump-height clamp uses engine gravity, not the FPS-rounded flight gravity.
    maximum_upward_speed = math.sqrt(2 * ENGINE_GRAVITY_UNITS_S2
                                   * (motion["drop_units"] + STOCK_JUMP_HEIGHT_UNITS)) * INCH_TO_METRE
    upward_speed = min(speed * math.sin(angle), maximum_upward_speed)
    rebound_gravity = motion["rebound_gravity_units_s2"] * INCH_TO_METRE
    return_time = (upward_speed + math.sqrt(upward_speed ** 2 - 2 * rebound_gravity * drop)) / rebound_gravity
    return gravity, jump_speed, fall_time, approach_speed, outward_speed, upward_speed, return_time


def course_positions(config):
    """Derive repeating-object spacing from forward flight speed and time."""
    _, _, fall_time, approach, outward, _, flight_time = movement_parameters(config)
    motion = config["motion"]
    landing_speed = motion["landing_horizontal_units_s"] * INCH_TO_METRE
    takeoff_speed = landing_speed * motion["landing_speed_multiplier"]
    first_distance = (takeoff_speed + approach) * fall_time / 2
    second_distance = (outward + landing_speed) * flight_time / 2
    heading = math.radians(config["floating_course"]["course_heading_degrees"])
    direction = Vector((math.cos(heading), math.sin(heading), 0))
    start = Vector(config["floating_course"]["platform_centre_m"])
    contact = start + direction * first_distance
    contact.z -= motion["drop_units"] * INCH_TO_METRE
    period = first_distance + second_distance
    return start, contact, start + direction * period, direction, period


def choreography(time_seconds, config):
    """Continue forward through the bounce to the next identical landing platform."""
    gravity, jump_speed, fall_time, approach, outward, upward, flight_time = movement_parameters(config)
    physical_duration = fall_time + flight_time
    phase = (time_seconds % config["duration_seconds"]) / config["duration_seconds"]
    seconds = phase * physical_duration
    start, contact, _, direction, _ = course_positions(config)
    sideways = Vector((-direction.y, direction.x, 0))
    landing_speed = config["motion"]["landing_horizontal_units_s"] * INCH_TO_METRE
    takeoff_speed = landing_speed * config["motion"]["landing_speed_multiplier"]
    if seconds < fall_time:
        elapsed = seconds
        duration = fall_time
        initial_speed = takeoff_speed
        acceleration = (approach - initial_speed) / duration
        origin = start
        z = start.z + jump_speed * elapsed - gravity * elapsed ** 2 / 2
    else:
        elapsed = seconds - fall_time
        duration = flight_time
        initial_speed = outward
        acceleration = (landing_speed - initial_speed) / duration
        origin = contact
        rebound_gravity = config["motion"]["rebound_gravity_units_s2"] * INCH_TO_METRE
        z = contact.z + upward * elapsed - rebound_gravity * elapsed ** 2 / 2
    progress = elapsed / duration
    distance = initial_speed * elapsed + acceleration * elapsed ** 2 / 2
    lateral = config["motion"]["lateral_strafe_m"] * math.sin(progress * math.pi) ** 2
    lateral *= math.sin(progress * math.tau)
    position = origin + direction * distance + sideways * lateral
    position.z = z
    heading = math.radians(config["floating_course"]["course_heading_degrees"])
    yaw = heading + math.radians(16) * math.sin(progress * math.tau)
    return position, "pb_runjump_takeoff_pistol", min(seconds, 0.6), yaw


def sampled_pose(skeleton, clips, seconds, config):
    """Hold the airborne stock pose through impact; blend only at platform contact."""
    _, clip_name, clip_seconds, _ = choreography(seconds, config)
    pose = clip_local_pose(skeleton, clips[clip_name], clip_seconds)
    _, _, fall_time, _, _, _, return_time = movement_parameters(config)
    phase = (seconds % config["duration_seconds"]) / config["duration_seconds"]
    physical_time = phase * (fall_time + return_time)
    remaining = fall_time + return_time - physical_time
    transition = 0.16
    if physical_time < transition:
        factor = 1 - physical_time / transition
    elif remaining < transition:
        factor = 1 - remaining / transition
    else:
        return pose
    factor = factor * factor * (3 - 2 * factor)
    grounded = clip_local_pose(skeleton, clips["pb_runjump_land_pistol"], 0.15)
    for name, (translation, rotation) in pose.items():
        ground_translation, ground_rotation = grounded[name]
        pose[name] = (translation.lerp(ground_translation, factor), rotation.slerp(ground_rotation, factor))
    return pose


def global_pose(skeleton, local_pose):
    result = {}
    for name, bone in skeleton.items():
        translation, rotation = local_pose[name]
        matrix = Matrix.Translation(translation) @ rotation.to_matrix().to_4x4()
        parent = bone["parent"]
        result[name] = result[parent] @ matrix if parent else matrix
    return result


def apply_pose_matrices(armature, targets):
    """Set basis transforms directly so child poses never read stale parent updates."""
    for name, target in targets.items():
        rest = armature.data.bones[name]
        if rest.parent:
            parent_target = targets[rest.parent.name]
            basis = rest.matrix_local.inverted() @ rest.parent.matrix_local
            basis = basis @ parent_target.inverted() @ target
        else:
            basis = rest.matrix_local.inverted() @ target
        armature.pose.bones[name].matrix_basis = basis


def pose_character(body, head, body_pose, head_local):
    body_armature, body_skeleton, body_corrections, _ = body
    head_armature, head_skeleton, head_corrections, _ = head
    source_globals = global_pose(body_skeleton, body_pose)
    body_targets = {name: source_globals[name] @ body_corrections[name] for name in body_skeleton}
    apply_pose_matrices(body_armature, body_targets)
    attachment = body_skeleton["j_spine4"]["bind"]
    head_armature.matrix_world = body_armature.matrix_world @ attachment
    head_globals = {}
    for name, bone in head_skeleton.items():
        if name in source_globals:
            head_globals[name] = source_globals[name]
        else:
            translation, rotation = head_local[name]
            local = Matrix.Translation(translation) @ rotation.to_matrix().to_4x4()
            head_globals[name] = head_globals[bone["parent"]] @ local
    head_targets = {}
    for name in head_skeleton:
        head_targets[name] = attachment.inverted() @ head_globals[name] @ head_corrections[name]
    apply_pose_matrices(head_armature, head_targets)
    sole_height = min(source_globals["j_ball_le"].translation.z, source_globals["j_ball_ri"].translation.z)
    return sole_height, source_globals


def configure_render(config, samples):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 4
    scene.cycles.diffuse_bounces = 2
    scene.cycles.glossy_bounces = 2
    scene.render.resolution_x = config["width"]
    scene.render.resolution_y = config["height"]
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGB"
    scene.render.fps = config["fps"]
    build_night_world(config)
    scene.view_settings.view_transform = "AgX"
    return scene


def clip_camera_polygon(polygon):
    """Clip homogeneous vertices to the camera frustum before perspective division."""
    for axis, sign in ((0, 1), (0, -1), (1, 1), (1, -1), (2, 1), (2, -1)):
        if not polygon:
            break
        clipped = []
        previous = polygon[-1]
        previous_distance = previous.w + sign * previous[axis]
        for current in polygon:
            distance = current.w + sign * current[axis]
            if (distance >= 0) != (previous_distance >= 0):
                fraction = previous_distance / (previous_distance - distance)
                clipped.append(previous + (current - previous) * fraction)
            if distance >= 0:
                clipped.append(current)
            previous = current
            previous_distance = distance
        polygon = clipped
    return polygon


def foreground_pixel_bounds(scene, objects):
    """Include deformed mesh bounds, clipping objects that pass behind the camera."""
    width = scene.render.resolution_x
    height = scene.render.resolution_y
    graph = bpy.context.evaluated_depsgraph_get()
    projection = scene.camera.calc_matrix_camera(graph, x=width, y=height)
    camera_transform = projection @ scene.camera.matrix_world.inverted()
    box_faces = ((0, 1, 2, 3), (4, 5, 6, 7), (0, 1, 5, 4),
                 (2, 3, 7, 6), (0, 3, 7, 4), (1, 2, 6, 5))
    points = []
    for original in objects:
        obj = original.evaluated_get(graph)
        transform = camera_transform @ obj.matrix_world
        corners = [transform @ Vector((*corner, 1.0)) for corner in obj.bound_box]
        for face in box_faces:
            clipped = clip_camera_polygon([corners[index] for index in face])
            points.extend((point.x / point.w * 0.5 + 0.5,
                           0.5 - point.y / point.w * 0.5) for point in clipped)
    if not points:
        raise ValueError("The foreground leaves the camera completely")
    # Four native pixels protect antialiasing; align crops to DXT block boundaries.
    left = max(0, math.floor((min(point[0] for point in points) * width - 4) / 8) * 8)
    top = max(0, math.floor((min(point[1] for point in points) * height - 4) / 8) * 8)
    right = min(width, math.ceil((max(point[0] for point in points) * width + 4) / 8) * 8)
    bottom = min(height, math.ceil((max(point[1] for point in points) * height + 4) / 8) * 8)
    return [left, top, right, bottom]


def render_fixed_sky(scene, foreground, planets, output):
    """Record the camera-fixed sky once while preserving its scene illumination."""
    for obj in foreground:
        obj.visible_camera = False
    scene.render.filepath = str(output / "background.png")
    if "FINISHED" not in bpy.ops.render.render(write_still=True):
        raise RuntimeError("Background rendering was cancelled")
    for obj in foreground:
        obj.visible_camera = True
    for planet, _, _ in planets:
        planet.visible_camera = False
    scene.render.film_transparent = True
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.use_border = True
    scene.render.use_crop_to_border = True


def render_foreground_frame(scene, foreground, output, frame_index):
    """Render only visible foreground pixels, retaining their full-canvas coordinates."""
    bounds = foreground_pixel_bounds(scene, foreground)
    left, top, right, bottom = bounds
    width = scene.render.resolution_x
    height = scene.render.resolution_y
    # Blender truncates normalized borders to integer pixels. Stay inside each pixel bin.
    scene.render.border_min_x = (left + 0.25) / width
    scene.render.border_max_x = min(1.0, (right + 0.25) / width)
    scene.render.border_min_y = (height - bottom + 0.25) / height
    scene.render.border_max_y = min(1.0, (height - top + 0.25) / height)
    filename = f"frame_{frame_index:04d}.png"
    scene.render.filepath = str(output / filename)
    if "FINISHED" not in bpy.ops.render.render(write_still=True):
        raise RuntimeError("Foreground rendering was cancelled")
    return {"frame": frame_index, "file": filename, "bounds": bounds}


def main():
    options = parse_arguments()
    config = json.loads(options.scene.read_text())
    frame_count = round(config["fps"] * config["duration_seconds"])
    last_frame = options.last_frame if options.last_frame is not None else frame_count - 1
    if options.frame_step < 1:
        raise ValueError("Frame step must be positive")
    if not 0 <= options.first_frame <= last_frame < frame_count:
        raise ValueError("Frame range must lie within the configured loop")
    options.output.mkdir(parents=True, exist_ok=True)
    if options.layers and any(options.output.iterdir()):
        raise ValueError("Layered rendering requires an empty output directory")
    material_inputs = load_material_inputs(options.material_inputs)
    planet_inputs = load_planet_inputs(options.planet_inputs)
    clips = load_clips(options.animation_dir)
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    body = import_character_part(options.model_dir / f"{config['body_model']}_lod0.glb")
    head = import_character_part(options.model_dir / f"{config['head_model']}_lod0.glb")
    weapon = import_character_part(options.weapon_dir / f"{config['weapon_model']}_lod0.glb")
    apply_stock_materials([body, head, weapon], material_inputs, options.material_inputs.parent)
    build_course(config)
    lights = build_lighting()
    bpy.ops.object.camera_add()
    camera = bpy.context.object
    camera.data.type = "PERSP"
    camera.data.lens = config["camera"]["lens_mm"]
    camera.data.clip_end = 5000
    camera.data.shift_x = -0.22
    scene = configure_render(config, options.samples)
    scene.camera = camera
    planets = build_planets(config, planet_inputs, options.planet_inputs.parent)
    celestial_names = {planet.name for planet, _, _ in planets}
    foreground = [obj for obj in scene.objects
                  if obj.type == "MESH" and obj.visible_camera and obj.name not in celestial_names]
    rendered_layers = []
    course_heading = math.radians(config["floating_course"]["course_heading_degrees"])
    course_rotation = Matrix.Rotation(course_heading, 4, "Z")
    camera_offset = course_rotation @ Vector(config["camera"]["offset_m"])
    camera_focus_offset = Vector((0, 0, CAMERA_FOCUS_HEIGHT_M))
    body_armature, body_skeleton, _, _ = body
    _, head_skeleton, _, _ = head
    weapon_armature, _, _, _ = weapon
    for frame_index in range(options.first_frame, last_frame + 1, options.frame_step):
        seconds = frame_index / config["fps"]
        position, _, _, yaw = choreography(seconds, config)
        body_pose = sampled_pose(body_skeleton, clips, seconds, config)
        head_pose = sampled_pose(head_skeleton, clips, seconds, config)
        sole_height, source_globals = pose_character(body, head, body_pose, head_pose)
        transform = Matrix.Translation(position - Vector((0, 0, config["motion"]["fixed_root_offset_units"] * INCH_TO_METRE)))
        transform = transform @ Matrix.Rotation(yaw, 4, "Z") @ Matrix.Scale(INCH_TO_METRE, 4)
        body_armature.matrix_world = transform
        pose_character(body, head, body_pose, head_pose)
        weapon_armature.matrix_world = transform @ source_globals["tag_weapon_right"]
        # A fixed follow offset keeps the jump readable without changing camera scale or angle.
        camera.location = position + camera_offset
        aim_at(camera, position + camera_focus_offset)
        for light, light_offset in lights:
            light.location = position + course_rotation @ light_offset
            aim_at(light, position + Vector((0, 0, 1)))
        for planet, direction, distance in planets:
            planet.location = camera.location + direction * distance
        bpy.context.view_layer.update()
        if options.layers:
            if frame_index == options.first_frame:
                render_fixed_sky(scene, foreground, planets, options.output)
            rendered_layers.append(render_foreground_frame(scene, foreground, options.output, frame_index))
            (options.output / "layers-progress.json").write_text(json.dumps(rendered_layers, indent=2) + "\n")
        else:
            scene.render.filepath = str(options.output / f"frame_{frame_index:04d}.png")
            render_result = bpy.ops.render.render(write_still=True)
            if "FINISHED" not in render_result:
                raise RuntimeError("Scene rendering was cancelled before this frame completed")
        print(f"Rendered frame {frame_index + 1}/{frame_count}", flush=True)
    if options.save_blend:
        bpy.ops.wm.save_as_mainfile(filepath=str(options.output / "scene.blend"))
    manifest = {
        "fps": config["fps"], "frame_count": frame_count,
        "width": config["width"], "height": config["height"],
        "rendered_first_frame": options.first_frame, "rendered_last_frame": last_frame,
        "frame_step": options.frame_step,
        "body_model": config["body_model"], "head_model": config["head_model"],
        "weapon_model": config["weapon_model"],
        "motion": "Stock CoD4 jump/landing clips with a forward repeating course and code-derived illustrative movement; not a native input recording",
        "reference_videos": config["reference_videos"],
        "stock_material_count": len(material_inputs),
        "material_rendering": "Original stock diffuse, decoded slope normals, specular and gloss; Blender shading approximation",
    }
    if options.layers:
        manifest["layer_format"] = "fixed-sky-cropped-rgba-v1"
        manifest["background"] = "background.png"
        manifest["layers"] = rendered_layers
    (options.output / "render.json").write_text(json.dumps(manifest, indent=2) + "\n")


if __name__ == "__main__":
    main()
