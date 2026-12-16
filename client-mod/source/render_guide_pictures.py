"""Render the player guide's lesson pictures with the main-menu film's soldier and course.

Run inside Blender with --python-exit-code 1. Every path comes from guide_movement.py,
which applies CoD4's per-frame movement rules; the soldier is posed with stock
CoD4 clips at points along it. Earlier moments are drawn as ghosts: translucent,
glowing silhouettes without the soldier's textures. Models, textures and decoded
animations are the film's licensed private inputs
(client-mod/assets/main-menu/video/material-inputs.md); this file and
client-mod/assets/main-menu/scene.json are the only tracked inputs.

Writes <picture>.png and <picture>-labels.json into the output folder. The labels
file gives, in the guide menu's 300 x 169 picture box units, where named points of
the scene appear, so the menu's labels can be placed on them.
"""

import argparse
import json
import math
import random
from pathlib import Path
import sys

import bmesh
import bpy
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Matrix
from mathutils import Quaternion
from mathutils import Vector

SOURCE = Path(__file__).resolve().parent
sys.path.insert(0, str(SOURCE))

import guide_movement as movement  # noqa: E402
import render_main_menu_scene as film  # noqa: E402

FILM_SCENE = SOURCE.parent / "assets/main-menu/scene.json"
UNIT_TO_METRE = film.INCH_TO_METRE
MENU_BOX_WIDTH = 300
MENU_BOX_HEIGHT = 169
# Every lesson flies at 333 FPS, the standard mode's usual strafing rate.
FRAME_MS = 3
AIRBORNE_CLIP = "pb_runjump_takeoff_pistol"
AIRBORNE_CLIP_SECONDS = 0.6
GROUNDED_CLIP = "pb_runjump_land_pistol"
GROUNDED_CLIP_SECONDS = 0.15
# The RPG is held by the stock RPG run; mid-stride for the air, the stride's start
# for the takeoff.
RPG_CLIP = "pb_combatrun_forward_rpg"
RPG_AIRBORNE_CLIP_SECONDS = 0.25
RPG_GROUNDED_CLIP_SECONDS = 0.0
PATH_HEIGHT_UNITS = 2
# A 3:1 bounce face (about 71.6 degrees), as in the main-menu film.
FACE_RISE_PER_RUN = 3.0
# Bounces are drawn as CJ maps build them: a thin tilted slab or wedge, so the face
# reads as a steep rectangle.
BOUNCE_THICKNESS_UNITS = 10
# In the course picture the RPG jump starts after a run along the platform the bounces
# land on, so the explosion is clear of that platform's checkpoint marker.
COURSE_RPG_RUN_UP_UNITS = 90
# The bounce lesson's rebound and the course's paths.
ORANGE = (1.0, 0.42, 0.08)
WHITE = (0.85, 0.9, 0.95)
GHOST_COLOUR = (0.45, 0.8, 1.0)
# A path segment's colour shows its frame rate, as in the FPS lesson. Saturated and
# with a low glow: brighter, the view transform washes them towards white.
FPS_COLOURS = {3: (0.0, 0.7, 1.0), 4: (0.25, 1.0, 0.05), 8: (1.0, 0.35, 0.0)}
FPS_PATH_GLOW = 1.1
# Technique paths recorded in game with tutorial autostrafe and AutoFPS, from standing
# still to the last moment of strafing (see the file's "about").
TECHNIQUES_FILE = SOURCE.parent / "assets/guide/techniques.json"
FRAME_MS_BY_FPS = {333: 3, 250: 4, 125: 8}
GROUND_PATH_COLOUR = (0.5, 0.55, 0.6)
# Each technique's platform reaches just past its takeoff, where the player jumps from
# the edge, and a little beyond the prestrafe on the other sides.
TECHNIQUE_EDGE_MARGIN_UNITS = 6
TECHNIQUE_PLATFORM_MARGIN_UNITS = 28
TECHNIQUE_LENS_MM = 45
# Path thickness as a share of the picture's width, so it reads the same at any scale.
TECHNIQUE_PATH_WIDTH_FRACTION = 0.0022
TECHNIQUE_BOUNCE_SPAN_UNITS = 110
TECHNIQUE_ROW_GAP_UNITS = 110
# From above the fall does not show, so recorded reaches look out of reach next to
# each other; both technique jumps are drawn this far from their takeoff.
TECHNIQUE_DRAWN_REACH_UNITS = 680
# The course's distance jump: run speed after a strafe, the fall to the bounce and the
# bounce face's height.
COURSE_DISTANCE_SPEED_UNITS_S = 420.0
COURSE_DISTANCE_DROP_UNITS = 180.0
COURSE_DISTANCE_FACE_UNITS = 90.0
# The FPS picture's bars and scale lines lie on this plane behind the soldiers.
FPS_SCALE_PLANE_Y = 60
# Fixed, so every render scatters the blast's sprites alike.
BLAST_SEED = 7
BLAST_SCALE = 0.55
# The RPG platform's front edge lies this far past where the rocket hits.
RPG_EDGE_MARGIN_UNITS = 4
# The takeoff ghost's view pitch: straight down, and a little past to read clearly.
RPG_LOOK_DOWN_DEGREES = 105
RPG_BLAST_SCALE = 0.33
# The beginner's picture draws only the end of the recorded prestrafe, on a platform
# of a usual size, with a bounce in proportion to its closer view.
BEGINNER_PRESTRAFE_S = 0.15
BEGINNER_PLATFORM_UNITS = 100
BEGINNER_BOUNCE_SPAN_UNITS = 64
BEGINNER_BOUNCE_RISE_UNITS = 24
# Bones bent to look down, from the hips up (body skeleton names), with their share
# of the pitch: mostly the spine, which the arms and weapon follow, so the weapon
# points at the floor as the player aims there.
# Top views look straight down (the user's choice over a tipped view); --top-tilt
# tips them that many degrees towards the bounce faces for comparison renders. A
# long lens keeps the paths' plane close to its true shape.
TOP_VIEW_TILT_DEGREES = 0
# Bounce faces in the top views rise 1.43 per unit across (55 degrees): still steeper
# than the 45.6 degrees past which the ground is too steep to stand on, so they bounce,
# but from above their face shows. The side views keep the steeper FACE_RISE_PER_RUN.
TOP_VIEW_FACE_RISE_PER_RUN = 1.43
# Stock CoD4 map textures (decoded to PNG with the private inputs), and how many units
# one copy of each covers.
PLATFORM_TEXTURE = "ch_metal_diamondplating_col.png"
BOUNCE_TEXTURE = "concrete_wall_01.png"
STOCK_TEXTURE_UNITS = {PLATFORM_TEXTURE: 32, BOUNCE_TEXTURE: 64}
# A bounce face is darker at its foot and lighter at its top edge, so from above it
# reads as a slope rather than a flat card.
SLOPE_SHADING = (0.5, 1.25)
TOP_VIEW_LENS_MM = 70
# Bounces in a clean tiled concrete, like CoD4 map brushes: square tiles of this size.
TILE_UNITS = 16
# The FPS picture by view direction: where each rate gains the most while W+A turns
# the view left, in degrees past the grid line just crossed, with its frame time (the
# FPS wheel's zones, cj-movement-mechanics strafing.md, 350-450 u/s). The pattern
# repeats every 90 degrees.
GRID_ZONES = ((0, 3, 4), (3, 26, 8), (26, 73, 3), (73, 90, 4))
GRID_RING_INNER_UNITS = 70
GRID_RING_OUTER_UNITS = 125
GRID_FLOOR_UNITS = 230
GRID_VIEW_YAW_DEGREES = 50
LOOK_DOWN_BONES = (("j_spinelower", 1.5), ("j_spineupper", 2), ("j_spine4", 2.5), ("j_neck", 1), ("j_head", 1))


def parse_arguments():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model-dir", type=Path, required=True)
    parser.add_argument("--weapon-dir", type=Path, required=True)
    parser.add_argument("--animation-dir", type=Path, required=True)
    parser.add_argument("--material-inputs", type=Path, required=True)
    parser.add_argument("--rpg-weapon-dir", type=Path, help="Export holding weapon_rpg7_lod0.glb")
    parser.add_argument("--rpg-material-inputs", type=Path,
                        help="Prepared materials of the soldier and weapon_rpg7_lod0.glb")
    parser.add_argument("--explosion-dir", type=Path,
                        help="The stock explosion textures from prepare_guide_explosion.py")
    parser.add_argument("--texture-dir", type=Path,
                        help="Stock map textures as PNG: PLATFORM_TEXTURE and BOUNCE_TEXTURE")
    parser.add_argument("--top-tilt", type=float, default=TOP_VIEW_TILT_DEGREES,
                        help="Degrees the strafe and technique views are tipped")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--picture", action="append", help="Render only these pictures")
    parser.add_argument("--samples", type=int, default=64)
    parser.add_argument("--width", type=int, default=1600)
    parser.add_argument("--height", type=int, default=900)
    separator = sys.argv.index("--") if "--" in sys.argv else len(sys.argv)
    return parser.parse_args(sys.argv[separator + 1:])


def metres(point_units):
    return Vector(point_units) * UNIT_TO_METRE


class Kit:
    """A weapon with its model, prepared materials and the stock poses that hold it."""

    def __init__(self, weapon_path, material_inputs, airborne_pose, grounded_pose):
        self.weapon_path = weapon_path
        self.material_directory = material_inputs.parent
        self.materials = film.load_material_inputs(material_inputs)
        self.airborne_pose = airborne_pose
        self.grounded_pose = grounded_pose


def load_clip(directory, name):
    """One decoded stock clip, indexed by bone like film.load_clips."""
    clip = json.loads((directory / f"{name}.json").read_text())
    clip["by_bone"] = {track["bone"]: track for track in clip["tracks"]}
    return clip


class Inputs:
    """The film's private inputs, loaded once."""

    def __init__(self, options, film_config):
        self.options = options
        self.film = film_config
        self.clips = film.load_clips(options.animation_dir)
        self.kits = {
            "pistol": Kit(options.weapon_dir / f"{film_config['weapon_model']}_lod0.glb",
                          options.material_inputs,
                          (AIRBORNE_CLIP, AIRBORNE_CLIP_SECONDS),
                          (GROUNDED_CLIP, GROUNDED_CLIP_SECONDS)),
        }
        if options.rpg_weapon_dir and options.rpg_material_inputs:
            self.clips[RPG_CLIP] = load_clip(options.animation_dir, RPG_CLIP)
            self.kits["rpg"] = Kit(options.rpg_weapon_dir / "weapon_rpg7_lod0.glb",
                                   options.rpg_material_inputs,
                                   (RPG_CLIP, RPG_AIRBORNE_CLIP_SECONDS),
                                   (RPG_CLIP, RPG_GROUNDED_CLIP_SECONDS))


class Soldier:
    """One imported soldier: body, head and the kit's weapon."""

    def __init__(self, inputs, kit_name):
        options = inputs.options
        film_config = inputs.film
        self.kit = inputs.kits[kit_name]
        self.body = film.import_character_part(options.model_dir / f"{film_config['body_model']}_lod0.glb")
        self.head = film.import_character_part(options.model_dir / f"{film_config['head_model']}_lod0.glb")
        self.weapon = film.import_character_part(self.kit.weapon_path)
        film.apply_stock_materials([self.body, self.head, self.weapon], self.kit.materials,
                                   self.kit.material_directory)
        self.root_offset_units = film_config["motion"]["fixed_root_offset_units"]

    def meshes(self):
        return self.body[3] + self.head[3] + self.weapon[3]

    def place(self, inputs, origin_units, yaw_degrees, airborne, look_down_degrees=0):
        """Stand the soldier's feet on the player origin, facing the view yaw.

        look_down_degrees bends the spine, neck and head forward, as the game's
        third-person view controllers do for a player looking down.
        """
        clip_name, clip_seconds = self.kit.grounded_pose
        if airborne:
            clip_name, clip_seconds = self.kit.airborne_pose
        body_armature, body_skeleton, _, _ = self.body
        _, head_skeleton, _, _ = self.head
        weapon_armature = self.weapon[0]
        body_pose = film.clip_local_pose(body_skeleton, inputs.clips[clip_name], clip_seconds)
        head_pose = film.clip_local_pose(head_skeleton, inputs.clips[clip_name], clip_seconds)
        if look_down_degrees:
            look_down(body_skeleton, body_pose, look_down_degrees)
        position = metres(origin_units) - Vector((0, 0, self.root_offset_units * UNIT_TO_METRE))
        transform = Matrix.Translation(position) @ Matrix.Rotation(math.radians(yaw_degrees), 4, "Z")
        transform = transform @ Matrix.Scale(UNIT_TO_METRE, 4)
        body_armature.matrix_world = transform
        _, source_globals = film.pose_character(self.body, self.head, body_pose, head_pose)
        weapon_armature.matrix_world = transform @ source_globals["tag_weapon_right"]

    def make_ghost(self, opacity):
        """Draw this soldier as an earlier moment: a glowing see-through silhouette."""
        material = ghost_material(opacity)
        for mesh in self.meshes():
            mesh.visible_shadow = False
            for index in range(len(mesh.data.materials)):
                mesh.data.materials[index] = material


def look_down(skeleton, pose, degrees):
    """Pitch the upper body down by degrees, shared over the spine, neck and head.

    Each bone turns about the character's left axis (CoD4 models face +x with +y
    left; turning about +y tips +x towards -z), expressed in that bone's own frame.
    This approximates the game's view pitch controllers; it is not their exact split.
    """
    chain = [(name, weight) for name, weight in LOOK_DOWN_BONES if name in skeleton]
    total_weight = sum(weight for _, weight in chain)
    left_axis = Vector((0, 1, 0))
    for name, weight in chain:
        globals_now = film.global_pose(skeleton, pose)
        local_axis = (globals_now[name].to_3x3().inverted() @ left_axis).normalized()
        translation, rotation = pose[name]
        pose[name] = (translation, rotation @ Quaternion(local_axis, math.radians(degrees) * weight / total_weight))


def ghost_material(opacity):
    """Translucent pale-cyan glow, brighter at the silhouette's edges, without textures.

    The edges come from the surface facing away from the camera (Layer Weight's
    facing), which reads as an afterimage rather than another player.
    """
    material = bpy.data.materials.new(f"Guide ghost {opacity:.2f}")
    material.use_nodes = True
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    nodes.clear()
    output = nodes.new("ShaderNodeOutputMaterial")
    transparent = nodes.new("ShaderNodeBsdfTransparent")
    glow = nodes.new("ShaderNodeEmission")
    glow.inputs["Color"].default_value = (*GHOST_COLOUR, 1)
    glow.inputs["Strength"].default_value = 1.6
    layer = nodes.new("ShaderNodeLayerWeight")
    layer.inputs["Blend"].default_value = 0.4
    edges = nodes.new("ShaderNodeMapRange")
    edges.inputs["To Min"].default_value = 0.25
    edges.inputs["To Max"].default_value = 1.0
    links.new(layer.outputs["Facing"], edges.inputs["Value"])
    coverage = nodes.new("ShaderNodeMath")
    coverage.operation = "MULTIPLY"
    coverage.inputs[1].default_value = opacity
    links.new(edges.outputs["Result"], coverage.inputs[0])
    mix = nodes.new("ShaderNodeMixShader")
    links.new(coverage.outputs["Value"], mix.inputs["Fac"])
    links.new(transparent.outputs["BSDF"], mix.inputs[1])
    links.new(glow.outputs["Emission"], mix.inputs[2])
    links.new(mix.outputs["Shader"], output.inputs["Surface"])
    return material


def place_soldier(inputs, sample, airborne=True, ghost=None, yaw_degrees=None, kit="pistol",
                  look_down_degrees=0):
    """A soldier at a sample's origin; ghost is the opacity of an earlier moment."""
    soldier = Soldier(inputs, kit)
    yaw = sample.view_yaw_degrees if yaw_degrees is None else yaw_degrees
    soldier.place(inputs, sample.origin, yaw, airborne, look_down_degrees)
    if ghost is not None:
        soldier.make_ghost(ghost)
    return soldier


def emissive(name, colour, strength):
    return film.make_material(name, colour, 0.4, emission=strength)


def path_line(name, samples, colour, radius_units=0.7, strength=4.0, floor_height=None):
    """A thin glowing tube through each sample's origin, or along the floor under it."""
    curve = bpy.data.curves.new(name, "CURVE")
    curve.dimensions = "3D"
    curve.bevel_depth = radius_units * UNIT_TO_METRE
    curve.bevel_resolution = 2
    spline = curve.splines.new("POLY")
    spline.points.add(len(samples) - 1)
    for point, sample in zip(spline.points, samples):
        x, y, z = sample.origin
        height = z + PATH_HEIGHT_UNITS if floor_height is None else floor_height
        point.co = (*metres((x, y, height)), 1)
    line = bpy.data.objects.new(name, curve)
    line.data.materials.append(emissive(name + " glow", colour, strength))
    line.visible_shadow = False
    bpy.context.collection.objects.link(line)
    return line


def add_sun(direction_degrees=(50, 0, 35), strength=2.5):
    """A sun for long scenes that the film's three nearby area lights cannot reach;
    by default it shines from the front right, towards the course picture's camera side."""
    bpy.ops.object.light_add(type="SUN")
    sun = bpy.context.object
    sun.data.energy = strength
    sun.data.color = (0.75, 0.88, 1.0)
    sun.rotation_euler = tuple(math.radians(angle) for angle in direction_degrees)
    return sun


def tiled_material(name, colours, grout, roughness=0.7, coordinates_output="UV"):
    """Square TILE_UNITS tiles in two close shades with thin darker grout, on the
    surface's UV coordinates (in metres) or, with "Object", its position."""
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    shader = nodes.get("Principled BSDF")
    shader.inputs["Roughness"].default_value = roughness
    coordinates = nodes.new("ShaderNodeTexCoord")
    tiles = nodes.new("ShaderNodeTexBrick")
    tiles.offset = 0.0
    tiles.squash = 1.0
    tiles.inputs["Color1"].default_value = (*colours[0], 1)
    tiles.inputs["Color2"].default_value = (*colours[1], 1)
    tiles.inputs["Mortar"].default_value = (*grout, 1)
    tiles.inputs["Scale"].default_value = 1.0
    tiles.inputs["Mortar Size"].default_value = 0.5 * UNIT_TO_METRE
    tiles.inputs["Brick Width"].default_value = TILE_UNITS * UNIT_TO_METRE
    tiles.inputs["Row Height"].default_value = TILE_UNITS * UNIT_TO_METRE
    links.new(coordinates.outputs[coordinates_output], tiles.inputs["Vector"])
    links.new(tiles.outputs["Color"], shader.inputs["Base Color"])
    return material


def stock_texture_material(name, path, roughness, coordinates_output, slope_shading=False):
    """A stock map texture repeating every STOCK_TEXTURE_UNITS units, on UV coordinates
    in metres or the object's position; slope_shading darkens it towards the foot of a
    bounce face (bounce_slab's "Slope" UV map)."""
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    shader = nodes.get("Principled BSDF")
    shader.inputs["Roughness"].default_value = roughness
    coordinates = nodes.new("ShaderNodeTexCoord")
    mapping = nodes.new("ShaderNodeMapping")
    repeat = 1.0 / (STOCK_TEXTURE_UNITS[path.name] * UNIT_TO_METRE)
    mapping.inputs["Scale"].default_value = (repeat, repeat, repeat)
    image = nodes.new("ShaderNodeTexImage")
    image.image = bpy.data.images.load(str(path), check_existing=True)
    links.new(coordinates.outputs[coordinates_output], mapping.inputs["Vector"])
    links.new(mapping.outputs["Vector"], image.inputs["Vector"])
    if not slope_shading:
        links.new(image.outputs["Color"], shader.inputs["Base Color"])
        return material
    slope = nodes.new("ShaderNodeUVMap")
    slope.uv_map = "Slope"
    along = nodes.new("ShaderNodeSeparateXYZ")
    links.new(slope.outputs["UV"], along.inputs["Vector"])
    light = nodes.new("ShaderNodeMapRange")
    light.inputs["To Min"].default_value = SLOPE_SHADING[0]
    light.inputs["To Max"].default_value = SLOPE_SHADING[1]
    links.new(along.outputs["Y"], light.inputs["Value"])
    shade = nodes.new("ShaderNodeMix")
    shade.data_type = "RGBA"
    shade.blend_type = "MULTIPLY"
    shade.inputs["Factor"].default_value = 1.0
    links.new(image.outputs["Color"], shade.inputs["A"])
    links.new(light.outputs["Result"], shade.inputs["B"])
    links.new(shade.outputs["Result"], shader.inputs["Base Color"])
    return material


def guide_materials(options):
    """The film's platform materials, with stock map textures for bounces (light
    concrete) and the top views' platforms (dark diamond plate) instead of the film's
    cloudy mineral stone, so the two read apart. Without --texture-dir, plain tiles."""
    materials = dict(film.course_materials())
    materials["side_stone"] = film.make_material("Guide bounce edges", (0.2, 0.22, 0.25), 0.75)
    if options.texture_dir:
        materials["stone"] = stock_texture_material("Guide bounce concrete", options.texture_dir / BOUNCE_TEXTURE,
                                                    0.85, "UV", slope_shading=True)
        materials["block"] = stock_texture_material("Guide platform plate", options.texture_dir / PLATFORM_TEXTURE,
                                                    0.5, "Object")
        return materials
    materials["stone"] = tiled_material("Guide bounce face", ((0.46, 0.49, 0.52), (0.42, 0.45, 0.48)),
                                        (0.2, 0.22, 0.24))
    materials["block"] = tiled_material("Guide platform tiles", ((0.11, 0.16, 0.21), (0.10, 0.15, 0.19)),
                                        (0.05, 0.07, 0.09), 0.6, "Object")
    return materials


def block_platform(left, right, bottom, top, materials, thickness_units=16):
    """A solid platform like a map brush, its top at height 0: the top views' platform,
    where the film's thin deck read as a flat drawing. Dark tiles with the film's cyan
    edge light, so it stands apart from the light bounces."""
    centre = metres(((left + right) / 2, (bottom + top) / 2, -thickness_units / 2))
    size = metres((right - left, top - bottom, thickness_units))
    film.cube("Guide platform", centre, size, materials["block"], bevel=1.2 * UNIT_TO_METRE)
    inset = 1.5
    curve = bpy.data.curves.new("Guide platform edge", "CURVE")
    curve.dimensions = "3D"
    curve.bevel_depth = 0.7 * UNIT_TO_METRE
    spline = curve.splines.new("POLY")
    corners = [(left + inset, bottom + inset), (right - inset, bottom + inset),
               (right - inset, top - inset), (left + inset, top - inset)]
    spline.points.add(len(corners) - 1)
    for point, (x, y) in zip(spline.points, corners):
        point.co = (*metres((x, y, 0.2)), 1)
    spline.use_cyclic_u = True
    edge = bpy.data.objects.new("Guide platform edge", curve)
    edge.data.materials.append(materials["cyan"])
    edge.visible_shadow = False
    bpy.context.collection.objects.link(edge)


def deck(centre_units, materials, width_units=83, depth_units=75):
    """The film's octagonal landing platform, centred under a player origin."""
    film.octagonal_platform(metres(centre_units), width_units * UNIT_TO_METRE,
                            depth_units * UNIT_TO_METRE, materials["deck"],
                            materials["chassis"], materials["cyan"])


def bounce_slab(face, materials, span_units=70, lip=False):
    """A thin tilted slab whose front is the movement model's face, from the face's
    point on its bottom edge up to its top height."""
    normal = Vector(face.normal)
    horizontal = math.hypot(normal.x, normal.y)
    towards_player = Vector((normal.x, normal.y, 0)) / horizontal
    up_slope = -towards_player * normal.z + Vector((0, 0, horizontal))
    across = Vector((0, 0, 1)).cross(towards_player)
    slant = (face.top_height - face.point[2]) / horizontal
    bottom = Vector(face.point)
    front = [bottom - across * (span_units / 2), bottom + across * (span_units / 2)]
    front += [front[1] + up_slope * slant, front[0] + up_slope * slant]
    back = [corner - normal * BOUNCE_THICKNESS_UNITS for corner in front]
    vertices = [metres(corner) for corner in front + back]
    faces = [(0, 1, 2, 3), (4, 7, 6, 5), (0, 4, 5, 1), (3, 2, 6, 7), (0, 3, 7, 4), (1, 5, 6, 2)]
    mesh = bpy.data.meshes.new("Bounce slab")
    mesh.from_pydata(vertices, [], faces)
    outward = bmesh.new()
    outward.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(outward, faces=outward.faces)
    # Tiles laid along the face: across it and up the slope, in metres.
    uv_layer = outward.loops.layers.uv.new("Face tiles")
    # How far up the face, 0 at its foot and 1 at its top edge, for slope shading; the
    # other sides get the middle.
    slope_layer = outward.loops.layers.uv.new("Slope")
    foot = metres(bottom)
    face_length = slant * UNIT_TO_METRE
    for polygon in outward.faces:
        for loop in polygon.loops:
            corner = loop.vert.co
            loop[uv_layer].uv = (corner.dot(across), corner.dot(up_slope))
            height = (corner - foot).dot(up_slope) / face_length if polygon.index == 0 else 0.5
            loop[slope_layer].uv = (0.0, height)
    outward.to_mesh(mesh)
    outward.free()
    # The face and its back in the pale stone, so the slab reads from either side;
    # the thin edges darker.
    mesh.materials.append(materials["stone"])
    mesh.materials.append(materials["side_stone"])
    for polygon in mesh.polygons[2:]:
        polygon.material_index = 1
    slab = bpy.data.objects.new(mesh.name, mesh)
    bpy.context.collection.objects.link(slab)
    if lip:
        # The film's amber bounce trim along the top edge: marks the slope as a bounce
        # in the top views, where its face is small.
        edge = bpy.data.curves.new("Bounce lip", "CURVE")
        edge.dimensions = "3D"
        edge.bevel_depth = 0.9 * UNIT_TO_METRE
        spline = edge.splines.new("POLY")
        spline.points.add(1)
        spline.points[0].co = (*metres(front[3] + normal * 0.5), 1)
        spline.points[1].co = (*metres(front[2] + normal * 0.5), 1)
        trim = bpy.data.objects.new("Bounce lip", edge)
        trim.data.materials.append(materials["amber"])
        trim.visible_shadow = False
        bpy.context.collection.objects.link(trim)
    bevel = slab.modifiers.new("Slab edges", "BEVEL")
    bevel.width = 0.8 * UNIT_TO_METRE
    bevel.segments = 2
    slab.modifiers.new("Slab normals", "WEIGHTED_NORMAL")
    return slab


def face_at_contact(origin_units, arrival, below_units=30, above_units=60, rise_per_run=FACE_RISE_PER_RUN):
    """A bounce face square to the world's axes, facing back along the arrival's main
    axis, that the hull's nearest bottom corner touches at the origin; it reaches
    below_units under that point and above_units over it."""
    if abs(arrival[0]) >= abs(arrival[1]):
        ahead = Vector((math.copysign(1, arrival[0]), 0, 0))
    else:
        ahead = Vector((0, math.copysign(1, arrival[1]), 0))
    normal = Vector(movement.Face((0, 0, 0), tuple(-ahead * rise_per_run + Vector((0, 0, 1))), 0).normal)
    horizontal = math.hypot(normal.x, normal.y)
    corner = Vector(origin_units) + ahead * movement.HULL_HALF_WIDTH_UNITS
    up_slope = ahead * normal.z + Vector((0, 0, horizontal))
    bottom = corner - up_slope * (below_units / horizontal)
    return movement.Face(tuple(bottom), tuple(normal), origin_units[2] + above_units)


def sprite_material(name, image, frame, grid, strength, additive, tint=(1, 1, 1), opacity=1.0):
    """A material showing one frame of a texture atlas, as the game's effect sprites do.

    Additive sprites (the game's effect_add materials: fire, flash, sparks) add their
    colour to what is behind and are otherwise clear; others (smoke) cover by their
    alpha, lit like a surface."""
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    nodes.clear()
    output = nodes.new("ShaderNodeOutputMaterial")
    coordinates = nodes.new("ShaderNodeTexCoord")
    mapping = nodes.new("ShaderNodeMapping")
    columns, rows = grid
    column, row = frame
    mapping.inputs["Scale"].default_value = (1 / columns, 1 / rows, 1)
    # Image rows count from the top; texture coordinates from the bottom.
    mapping.inputs["Location"].default_value = (column / columns, (rows - 1 - row) / rows, 0)
    links.new(coordinates.outputs["UV"], mapping.inputs["Vector"])
    texture = nodes.new("ShaderNodeTexImage")
    texture.image = image
    texture.extension = "CLIP"
    links.new(mapping.outputs["Vector"], texture.inputs["Vector"])
    colour = nodes.new("ShaderNodeMixRGB")
    colour.blend_type = "MULTIPLY"
    colour.inputs[0].default_value = 1
    colour.inputs[2].default_value = (*tint, 1)
    links.new(texture.outputs["Color"], colour.inputs[1])
    clear = nodes.new("ShaderNodeBsdfTransparent")
    if additive:
        glow = nodes.new("ShaderNodeEmission")
        glow.inputs["Strength"].default_value = strength
        weighted = nodes.new("ShaderNodeMixRGB")
        weighted.blend_type = "MULTIPLY"
        weighted.inputs[0].default_value = 1
        links.new(colour.outputs["Color"], weighted.inputs[1])
        links.new(texture.outputs["Alpha"], weighted.inputs[2])
        links.new(weighted.outputs["Color"], glow.inputs["Color"])
        add = nodes.new("ShaderNodeAddShader")
        links.new(clear.outputs[0], add.inputs[0])
        links.new(glow.outputs[0], add.inputs[1])
        links.new(add.outputs[0], output.inputs["Surface"])
    else:
        surface = nodes.new("ShaderNodeBsdfPrincipled")
        surface.inputs["Roughness"].default_value = 1.0
        links.new(colour.outputs["Color"], surface.inputs["Base Color"])
        links.new(colour.outputs["Color"], surface.inputs["Emission Color"])
        surface.inputs["Emission Strength"].default_value = strength
        cover = nodes.new("ShaderNodeMath")
        cover.operation = "MULTIPLY"
        cover.inputs[1].default_value = opacity
        links.new(texture.outputs["Alpha"], cover.inputs[0])
        mix = nodes.new("ShaderNodeMixShader")
        links.new(cover.outputs[0], mix.inputs["Fac"])
        links.new(clear.outputs[0], mix.inputs[1])
        links.new(surface.outputs[0], mix.inputs[2])
        links.new(mix.outputs[0], output.inputs["Surface"])
    return material


def sprite(name, material, centre_units, size_units, camera, roll_degrees=0.0, along=None, stretch=1.0):
    """A square card facing the camera, as the game draws effect sprites.

    With along, a tail sprite: stretched by stretch along that direction as seen from
    the camera (the game's spark tails)."""
    centre = Vector(metres(centre_units))
    towards_camera = (camera.location - centre).normalized()
    if along is None:
        up = Vector((0, 0, 1)) - towards_camera * towards_camera.z
        if up.length < 1e-6:
            up = Vector((0, 1, 0))
        up = Matrix.Rotation(math.radians(roll_degrees), 3, towards_camera) @ up.normalized()
    else:
        up = Vector(along) - towards_camera * Vector(along).dot(towards_camera)
        up.normalize()
    right = up.cross(towards_camera).normalized()
    half_width = size_units * UNIT_TO_METRE / 2
    half_height = half_width * stretch
    corners = [centre - right * half_width - up * half_height, centre + right * half_width - up * half_height,
               centre + right * half_width + up * half_height, centre - right * half_width + up * half_height]
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(corners, [], [(0, 1, 2, 3)])
    uv = mesh.uv_layers.new()
    for loop, coordinate in zip(uv.data, [(0, 0), (1, 0), (1, 1), (0, 1)]):
        loop.uv = coordinate
    mesh.materials.append(material)
    card = bpy.data.objects.new(name, mesh)
    card.visible_shadow = False
    bpy.context.collection.objects.link(card)
    return card


def rpg_blast(position_units, explosion_dir, camera, k=None):
    """The stock RPG-7 explosion on metal (explosions/default_explosion) about a tenth of
    a second in: its flash and fireball sprites, spark tails thrown out and up, and the
    first smoke, from the game's own textures (prepare_guide_explosion.py).

    Drawn at k (by default BLAST_SCALE) of the game's size: at full size it hides the
    player above it."""
    images = {name: bpy.data.images.load(str(explosion_dir / f"{name}.png"))
              for name in ("exp_igc", "explosion_flash_atlas", "spark_atlas", "smk_white_atlas")}
    chance = random.Random(BLAST_SEED)
    centre = Vector(position_units)
    k = BLAST_SCALE if k is None else k
    smoke = [sprite_material(f"Blast smoke {frame}", images["smk_white_atlas"], (frame, 0), (8, 4), 0.25,
                             False, (0.42, 0.4, 0.38), 0.7) for frame in range(4)]
    for index in range(5):
        offset = Vector((chance.uniform(-30, 30), chance.uniform(5, 30), chance.uniform(18, 45))) * k
        sprite(f"Blast smoke {index}", smoke[index % 4], centre + offset, chance.uniform(70, 105) * k, camera,
               chance.uniform(0, 360))
    flash = sprite_material("Blast flash", images["explosion_flash_atlas"], (0, 0), (2, 2), 3.0, True)
    sprite("Blast flash", flash, centre + Vector((0, 0, 30)) * k, 150 * k, camera, chance.uniform(0, 360))
    fireball = sprite_material("Blast fireball", images["exp_igc"], (0, 0), (1, 1), 3.5, True)
    for index in range(4):
        offset = Vector((chance.uniform(-22, 22), chance.uniform(-12, 12), chance.uniform(12, 40))) * k
        sprite(f"Blast fireball {index}", fireball, centre + offset, chance.uniform(60, 95) * k, camera,
               chance.uniform(0, 360))
    spark = sprite_material("Blast spark", images["spark_atlas"], (2, 1), (4, 4), 6.0, True)
    for index in range(24):
        heading = chance.uniform(0, 2 * math.pi)
        climb = chance.uniform(0.15, 1.2)
        direction = Vector((math.cos(heading), math.sin(heading), climb)).normalized()
        length = chance.uniform(30, 75) * k
        middle = centre + Vector((0, 0, 8)) * k + direction * (length / 2 + chance.uniform(15, 45) * k)
        sprite(f"Blast spark {index}", spark, middle, length / 4, camera, along=direction, stretch=4.0)
    bpy.ops.object.light_add(type="POINT", location=metres(centre + Vector((0, 0, 25))))
    light = bpy.context.object
    light.data.energy = 400
    light.data.color = (1.0, 0.55, 0.2)


def add_camera(location_units, target_units, lens_mm, ortho_scale_units=None):
    bpy.ops.object.camera_add()
    camera = bpy.context.object
    camera.data.lens = lens_mm
    camera.data.clip_end = 5000
    if ortho_scale_units is not None:
        camera.data.type = "ORTHO"
        camera.data.ortho_scale = ortho_scale_units * UNIT_TO_METRE
    camera.location = metres(location_units)
    film.aim_at(camera, metres(target_units))
    return camera


def add_lighting(centre_units):
    """The film's three area lights, placed around this picture's subject."""
    centre = metres(centre_units)
    for light, offset in film.build_lighting():
        light.location = centre + offset
        film.aim_at(light, centre + Vector((0, 0, 1)))


def prepare_scene(options, camera_location_units, target_units, lens_mm, ortho_scale_units=None,
                  film_lights=True):
    """Empty the file, then the film's sky and render settings for this camera, and the
    film's area lights around the target unless film_lights is False."""
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    camera = add_camera(camera_location_units, target_units, lens_mm, ortho_scale_units)
    offset = (Vector(camera_location_units) - Vector(target_units)) * UNIT_TO_METRE
    heading = math.degrees(math.atan2(-offset.y, -offset.x))
    sky_config = {
        "width": options.width,
        "height": options.height,
        "fps": 24,
        "floating_course": {"course_heading_degrees": heading},
        "camera": {"offset_m": list(offset)},
    }
    scene = film.configure_render(sky_config, options.samples)
    scene.camera = camera
    if film_lights:
        add_lighting(target_units)
    return scene, camera


def label_point(scene, camera, point_units):
    """Where a scene point appears in the menu's picture box, or None behind the camera."""
    projected = world_to_camera_view(scene, camera, metres(point_units))
    if projected.z <= 0:
        return None
    return [round(projected.x * MENU_BOX_WIDTH, 1), round((1 - projected.y) * MENU_BOX_HEIGHT, 1)]


def render(scene, camera, output, name, labels_units, facts=None):
    scene.render.filepath = str(output / f"{name}.png")
    result = bpy.ops.render.render(write_still=True)
    if "FINISHED" not in result:
        raise RuntimeError(f"Rendering {name} was cancelled")
    labels = {label: label_point(scene, camera, point) for label, point in labels_units.items()}
    record = {"labels": labels, "facts": facts or {}}
    (output / f"{name}-labels.json").write_text(json.dumps(record, indent=2) + "\n")
    print(f"Rendered {name}", flush=True)


def apex(samples):
    return max(samples, key=lambda sample: sample.origin[2])


def at_fraction(samples, fraction):
    return samples[min(len(samples) - 1, round(fraction * (len(samples) - 1)))]


def shifted(samples, offset_units):
    """The same samples moved by an offset, for chaining sections of a route."""
    moved = []
    for sample in samples:
        origin = tuple(o + d for o, d in zip(sample.origin, offset_units))
        moved.append(movement.Sample(sample.time_s, origin, sample.velocity, sample.view_yaw_degrees,
                                     sample.frame_ms, sample.side))
    return moved


def glow_only(line):
    """Colour from the glow alone: lit, a thin tube's shading and highlights wash it
    towards white."""
    shader = line.data.materials[0].node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = (0, 0, 0, 1)
    shader.inputs["Specular IOR Level"].default_value = 0.0


def fps_path(name, samples, radius_units, strength, floor_height=None):
    """The path in one glowing segment per frame rate (FPS_COLOURS); each command's
    colour is its own frame time."""
    segments = []
    for previous, sample in zip(samples, samples[1:]):
        if not segments or segments[-1][0] != sample.frame_ms:
            segments.append((sample.frame_ms, [previous]))
        segments[-1][1].append(sample)
    for index, (frame_ms, segment) in enumerate(segments):
        glow_only(path_line(f"{name} {index} {frame_ms} ms", segment, FPS_COLOURS[frame_ms], radius_units,
                            strength, floor_height))


def bounce_section(run_speed_units_s, drop_units, face_height_units, landing_height_units,
                   strafe_after=None, zones=None):
    """A running jump that falls onto a face low down, bounces and lands higher.

    Built from the takeoff at the origin along +x. The face's plane meets the hull
    10 units above its bottom edge. The rebound slides up the face to its top edge;
    with strafe_after the player then strafes to that side with the FPS wheel's
    choice of frame rate, as players do to win back the horizontal speed the steep
    face turned upward. Returns the approach, the rebound and the face.
    """
    takeoff = (run_speed_units_s, 0.0, movement.TAKEOFF_SPEED_UNITS_S)
    probe = movement.fly((0.0, 0.0, 0.0), takeoff, FRAME_MS, None, movement.landed_at(-drop_units))
    contact_guess = probe[-1].origin
    bottom = -drop_units - 10
    face_point = (contact_guess[0] + movement.HULL_HALF_WIDTH_UNITS - 10 / FACE_RISE_PER_RUN, 0.0, bottom)
    face = movement.Face(face_point, (-FACE_RISE_PER_RUN, 0.0, 1.0), bottom + face_height_units)
    approach = movement.fly_into_face((0.0, 0.0, 0.0), takeoff, FRAME_MS, face)
    contact = approach[-1]
    velocity = movement.bounce_velocity(contact.velocity, face.normal, contact.origin[2],
                                        movement.JUMP_HEIGHT_UNITS)
    if velocity is None:
        raise ValueError("The guide's bounce would not redirect; adjust its speed or drop")
    landed = movement.landed_at(landing_height_units)
    if strafe_after is None:
        rebound = movement.fly_along_face(contact.origin, velocity, FRAME_MS, face, landed, contact.time_s)
        return approach, rebound, face

    def left_face(previous, sample):
        return sample.origin[2] >= face.top_height

    on_face = movement.fly_along_face(contact.origin, velocity, FRAME_MS, face, left_face, contact.time_s)
    leaving = on_face[-1]
    flight = movement.strafe_with_fps(leaving.origin, leaving.velocity, zones, [333, 250, 125],
                                      lambda previous: strafe_after, landed, leaving.time_s,
                                      in_order=False)
    return approach, on_face + flight[1:], face


def rpg_section(run_speed_units_s, ledge_height_units):
    """A running jump with an RPG shot aimed 85 degrees down on its first air frame,
    flying until it comes down onto a ledge of the given height."""
    takeoff = (run_speed_units_s, 0.0, movement.TAKEOFF_SPEED_UNITS_S)
    first_origin, first_velocity = movement.air_frame((0.0, 0.0, 0.0), takeoff, None, FRAME_MS)
    # The push is added after the firing command's movement (engine-frame.md).
    pushed_velocity = movement.rpg_push(first_velocity, 0, 85)
    start = movement.Sample(0.0, (0.0, 0.0, 0.0), takeoff, 0.0, FRAME_MS)
    rest = movement.fly(first_origin, pushed_velocity, FRAME_MS, None,
                        movement.landed_at(ledge_height_units), FRAME_MS / 1000)
    return [start] + rest


def render_course(inputs, output):
    """Lesson 1: a short CoD4 route: a bounce, an RPG jump for height and a distance
    jump down onto a bounce that carries the player up to the finish.

    Each section starts where the previous one landed, the RPG jump after a short run
    along its platform. The menu stands the game's checkpoint waypoint icon on the
    platforms where checkpoints are.
    """
    zones = movement.FpsZones()
    sections = []
    origin = (0.0, 0.0, 0.0)
    stones = []
    approach, rebound, face = bounce_section(330.0, 120.0, 60.0, 20.0, movement.LEFT, zones)
    sections.append(("Bounce approach", approach))
    sections.append(("Bounce rebound", rebound))
    stones.append(face)
    after_bounces = rebound[-1].origin
    rpg_takeoff = (after_bounces[0] + COURSE_RPG_RUN_UP_UNITS, after_bounces[1], after_bounces[2])
    rpg = shifted(rpg_section(190.0, 60.0), rpg_takeoff)
    run_up = [movement.Sample(0.0, after_bounces, (190.0, 0.0, 0.0), 0.0),
              movement.Sample(0.0, rpg_takeoff, (190.0, 0.0, 0.0), 0.0)]
    sections.append(("RPG run-up", run_up))
    sections.append(("RPG", rpg))
    ledge = rpg[-1].origin
    # The distance jump: a long fall from the RPG ledge onto a bounce, then up to the finish.
    approach, rebound, face = bounce_section(COURSE_DISTANCE_SPEED_UNITS_S, COURSE_DISTANCE_DROP_UNITS,
                                             COURSE_DISTANCE_FACE_UNITS, 0.0, movement.LEFT, zones)
    distance = shifted(approach, ledge)
    sections.append(("Distance approach", distance))
    sections.append(("Distance rebound", shifted(rebound, ledge)))
    stones.append(movement.Face(tuple(p + o for p, o in zip(face.point, ledge)), face.normal,
                                face.top_height + ledge[2]))
    finish = sections[-1][1][-1].origin
    platforms = [(0.0, 0.0, 0.0)]
    for name, samples in sections:
        if name in ("Bounce rebound", "RPG", "Distance rebound"):
            platforms.append(samples[-1].origin)
    xs = [p[0] for p in platforms]
    centre = ((min(xs) + max(xs)) / 2, sum(p[1] for p in platforms) / len(platforms), 20)
    route_length = max(xs) - min(xs)
    # A three-quarter view from the front, at the finish end: the route runs left to
    # right towards the camera and fills the frame, its busiest part (RPG, finish) nearest.
    camera_location = (max(xs) + 0.2 * route_length, centre[1] - 0.85 * route_length,
                       0.36 * route_length)
    target = (centre[0] + 0.1 * route_length, centre[1], 20)
    scene, camera = prepare_scene(inputs.options, camera_location, target, 39)
    # Strong enough that the soldiers far from the film's area lights are not silhouettes.
    add_sun(strength=6.0)
    materials = guide_materials(inputs.options)
    for platform in platforms:
        if platform == after_bounces:
            run_up_centre = (platform[0] + COURSE_RPG_RUN_UP_UNITS / 2, platform[1], platform[2])
            deck(run_up_centre, materials, 83 + COURSE_RPG_RUN_UP_UNITS)
        else:
            deck(platform, materials)
    for stone in stones:
        bounce_slab(stone, materials)
    rpg_blast((rpg[0].origin[0] + 5, rpg[0].origin[1], rpg[0].origin[2]), inputs.options.explosion_dir, camera,
              RPG_BLAST_SCALE)
    for index, (name, samples) in enumerate(sections):
        path_line(f"Course {name} {index}", samples, WHITE, 1.2, 3.0)
    place_soldier(inputs, sections[0][1][-1], ghost=0.55)
    place_soldier(inputs, rpg[0], ghost=0.55, yaw_degrees=0, kit="rpg", look_down_degrees=RPG_LOOK_DOWN_DEGREES)
    place_soldier(inputs, at_fraction(distance, 0.5))
    # Waypoint icons stand on the platform each checkpoint is on: the menu puts the
    # icon's tip on these points.
    labels = {"start": (0.0, 0.0, -30.0)}
    for index, platform in enumerate(platforms[1:-1]):
        labels[f"checkpoint{index + 1}"] = platform
    labels["finish"] = finish
    render(scene, camera, output, "course", labels)


def load_techniques(recorded_only=False):
    """The technique paths: {name: [Sample, ...]}, frame_ms None on the ground, each from
    the standing start to the bounce, the first running direction along +x. With
    recorded_only, the engine's continuation of a recording is left out."""
    document = json.loads(TECHNIQUES_FILE.read_text())
    techniques = {}
    for name, samples in document["techniques"].items():
        techniques[name] = [movement.Sample(sample["time_ms"] / 1000, tuple(sample["origin"]), (0, 0, 0), 0,
                                            FRAME_MS_BY_FPS.get(sample["fps"]))
                            for sample in samples if not (recorded_only and sample["source"] == "engine")]
    return techniques


def smoothed(samples, half_window=2):
    """Positions averaged over five samples. The recordings step by up to a unit where
    the client corrected its prediction, which shows as a jog in a thin path; the
    average moves no point by more than 0.6 units."""
    out = []
    for index, sample in enumerate(samples):
        window = samples[max(0, index - half_window):index + half_window + 1]
        origin = tuple(sum(other.origin[axis] for other in window) / len(window) for axis in range(3))
        out.append(movement.Sample(sample.time_s, origin, sample.velocity, sample.view_yaw_degrees,
                                   sample.frame_ms, sample.side))
    return out


def air_scaled_to_reach(samples, reach_units):
    """The jump's airborne part shrunk about the takeoff, its shape kept, so the end lies
    reach_units from the takeoff; the prestrafe keeps its size.

    From above the fall does not show: a long strafe's bounce would have to be far
    lower to be reached, and drawn at full length it looks out of reach next to the
    other jumps."""
    takeoff = next(index for index, sample in enumerate(samples) if sample.frame_ms)
    origin = samples[takeoff].origin
    end = samples[-1].origin
    # Across the ground only: the picture is a view from above.
    factor = reach_units / math.hypot(end[0] - origin[0], end[1] - origin[1])
    out = list(samples[:takeoff + 1])
    for sample in samples[takeoff + 1:]:
        x, y, z = sample.origin
        point = (origin[0] + (x - origin[0]) * factor, origin[1] + (y - origin[1]) * factor, z)
        out.append(movement.Sample(sample.time_s, point, sample.velocity, sample.view_yaw_degrees,
                                   sample.frame_ms, sample.side))
    return out


def turned(samples, degrees):
    """The samples turned about the origin by the given angle."""
    cos, sin = math.cos(math.radians(degrees)), math.sin(math.radians(degrees))
    out = []
    for sample in samples:
        x, y, z = sample.origin
        out.append(movement.Sample(sample.time_s, (x * cos - y * sin, x * sin + y * cos, z), sample.velocity,
                                   sample.view_yaw_degrees, sample.frame_ms, sample.side))
    return out


def quarter_turned(samples, quarter_turns):
    """The samples turned by a multiple of 90 degrees about the takeoff, to fit a path
    to the picture's width; a quarter turn keeps it square to the world's axes."""
    turns = {0: (1, 0), 1: (0, 1), 2: (-1, 0), 3: (0, -1)}
    cos, sin = turns[quarter_turns % 4]
    out = []
    for sample in samples:
        x, y, z = sample.origin
        out.append(movement.Sample(sample.time_s, (x * cos - y * sin, x * sin + y * cos, z), sample.velocity,
                                   sample.view_yaw_degrees, sample.frame_ms, sample.side))
    return out


def technique_platform(samples, minimum_units=0.0):
    """(left, right, bottom, top) of the platform the prestrafe runs on: around the
    prestrafe and at least minimum_units each way, with the edge the jump leaves
    through at the takeoff."""
    takeoff = next(index for index, sample in enumerate(samples) if sample.frame_ms)
    ground = samples[:takeoff + 1]
    takeoff_point = Vector(samples[takeoff].origin)
    leaving = Vector(samples[takeoff + 3].origin) - takeoff_point
    xs = [sample.origin[0] for sample in ground]
    ys = [sample.origin[1] for sample in ground]
    left = min(xs) - TECHNIQUE_PLATFORM_MARGIN_UNITS
    right = max(xs) + TECHNIQUE_PLATFORM_MARGIN_UNITS
    bottom = min(ys) - TECHNIQUE_PLATFORM_MARGIN_UNITS
    top = max(ys) + TECHNIQUE_PLATFORM_MARGIN_UNITS
    # The player jumps from the edge the jump leaves through.
    if abs(leaving.x) >= abs(leaving.y):
        if leaving.x > 0:
            right = takeoff_point.x + TECHNIQUE_EDGE_MARGIN_UNITS
        else:
            left = takeoff_point.x - TECHNIQUE_EDGE_MARGIN_UNITS
    elif leaving.y > 0:
        top = takeoff_point.y + TECHNIQUE_EDGE_MARGIN_UNITS
    else:
        bottom = takeoff_point.y - TECHNIQUE_EDGE_MARGIN_UNITS
    # Grown away from the takeoff edge, which stays where the jump leaves.
    if right - left < minimum_units:
        if abs(leaving.x) >= abs(leaving.y) and leaving.x > 0:
            left = right - minimum_units
        elif abs(leaving.x) >= abs(leaving.y):
            right = left + minimum_units
        else:
            middle = (left + right) / 2
            left, right = middle - minimum_units / 2, middle + minimum_units / 2
    if top - bottom < minimum_units:
        if abs(leaving.y) > abs(leaving.x) and leaving.y > 0:
            bottom = top - minimum_units
        elif abs(leaving.y) > abs(leaving.x):
            top = bottom + minimum_units
        else:
            middle = (bottom + top) / 2
            bottom, top = middle - minimum_units / 2, middle + minimum_units / 2
    return left, right, bottom, top


def technique_outline(samples, platform_minimum_units=0.0, bounce_span_units=TECHNIQUE_BOUNCE_SPAN_UNITS):
    """Points around everything a technique draws (path, platform, bounce), for framing
    and spacing."""
    left, right, bottom, top = technique_platform(samples, platform_minimum_units)
    end = samples[-1].origin
    reach = bounce_span_units / 2 + 20
    points = [(left, bottom), (right, bottom), (left, top), (right, top)]
    points += [(end[0] + dx, end[1] + dy) for dx in (-reach, reach) for dy in (-reach, reach)]
    return points + [sample.origin[:2] for sample in samples]


def draw_technique(name, samples, materials, path_radius_units, platform_minimum_units=0.0,
                   bounce_span_units=TECHNIQUE_BOUNCE_SPAN_UNITS, bounce_rise_units=40):
    """One recorded jump on the picture's plane: the platform the prestrafe runs on (its
    edge at the takeoff), the grey prestrafe, the jump coloured by frame rate and a
    bounce slab where the jump meets the bounce. Returns its label points."""
    takeoff = next(index for index, sample in enumerate(samples) if sample.frame_ms)
    ground = samples[:takeoff + 1]
    left, right, bottom, top = technique_platform(samples, platform_minimum_units)
    block_platform(left, right, bottom, top, materials)
    glow_only(path_line(f"{name} prestrafe", ground, GROUND_PATH_COLOUR, path_radius_units, FPS_PATH_GLOW, 0.5))
    fps_path(f"{name} air", samples[takeoff:], path_radius_units, FPS_PATH_GLOW, floor_height=0.5)
    end = Vector(samples[-1].origin)
    arrival = end - Vector(samples[-4].origin)
    contact = (end.x, end.y, 0.0)
    bounce_slab(face_at_contact(contact, arrival, bounce_rise_units / 2, bounce_rise_units,
                                TOP_VIEW_FACE_RISE_PER_RUN), materials, bounce_span_units, lip=True)
    return {"start": samples[0].origin[:2] + (0.0,), "takeoff": samples[takeoff].origin[:2] + (0.0,),
            "bounce": contact}


def technique_phases(samples):
    """Milliseconds at each frame rate in the air; recorded samples are 12 to 16 ms
    apart, not one per frame, so the real times are summed."""
    takeoff = next(index for index, sample in enumerate(samples) if sample.frame_ms)
    phases = []
    for previous, sample in zip(samples[takeoff:], samples[takeoff + 1:]):
        rate = 1000 // sample.frame_ms
        if not phases or phases[-1][0] != rate:
            phases.append([rate, 0])
        phases[-1][1] += round((sample.time_s - previous.time_s) * 1000)
    return phases


def top_view_camera(inputs, outlines, sun_degrees, tilt_towards_degrees, tilt_degrees=None):
    """A camera above the paths' plane, tipped tilt_degrees towards the compass heading
    tilt_towards_degrees (0 = +x), with +y up the picture, framing every outline point.

    Through a lens rather than orthographic: an orthographic camera sees the sky in one
    direction only, a flat colour, and the platforms would not read as floating in the
    open. Returns the scene, the camera and the picture's width in units at the target.
    """
    points = [point for outline in outlines for point in outline]
    xs = [point[0] for point in points]
    ys = [point[1] for point in points]
    target = Vector(((min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2, 0.0))
    # An even sun instead of the film's area lights, which leave a hot spot on whatever
    # platform is under them.
    scene, camera = prepare_scene(inputs.options, tuple(target + Vector((-1.0, 0.0, 500.0))), tuple(target),
                                  TOP_VIEW_LENS_MM, film_lights=False)
    # sun_degrees should light the bounce faces, which look back towards the jumps.
    add_sun(sun_degrees, 1.8)
    camera.data.sensor_width = 36.0
    camera.data.sensor_fit = "HORIZONTAL"
    if tilt_degrees is None:
        tilt_degrees = inputs.options.top_tilt
    tilt = math.radians(tilt_degrees)
    heading = math.radians(tilt_towards_degrees)
    back = Vector((math.cos(heading) * math.sin(tilt), math.sin(heading) * math.sin(tilt), math.cos(tilt)))
    up = Vector((0.0, 1.0, 0.0)) - back * back.y
    up.normalize()
    right = up.cross(back)
    rotation = Matrix((right, up, back)).transposed().to_4x4()
    aspect = scene.render.resolution_x / scene.render.resolution_y
    margin = 0.06
    distance = max(max(xs) - min(xs), (max(ys) - min(ys)) * aspect) * TOP_VIEW_LENS_MM / 36.0
    # Frame the points: centre them and fit the larger extent, a few passes because the
    # tilt makes the far side smaller.
    for _ in range(12):
        camera.matrix_world = Matrix.Translation(metres(target + back * distance)) @ rotation
        bpy.context.view_layer.update()
        projected = [world_to_camera_view(scene, camera, metres((x, y, 0.0))) for x, y in points]
        low_x = min(point.x for point in projected)
        high_x = max(point.x for point in projected)
        low_y = min(point.y for point in projected)
        high_y = max(point.y for point in projected)
        view_width = distance * 36.0 / TOP_VIEW_LENS_MM
        target += right * ((low_x + high_x) / 2 - 0.5) * view_width
        target += up * ((low_y + high_y) / 2 - 0.5) * view_width / aspect
        distance *= max((high_x - low_x) / (1 - 2 * margin), (high_y - low_y) / (1 - 2 * margin))
    camera.matrix_world = Matrix.Translation(metres(target + back * distance)) @ rotation
    bpy.context.view_layer.update()
    return scene, camera, distance * 36.0 / TOP_VIEW_LENS_MM


def render_strafe(inputs, output):
    """Lesson 3: a beginner's strafe jump from straight above: the end of the prestrafe
    on a platform, then a W+A strafe at 125 FPS off its edge to a bounce ahead.

    The jump runs to the left across the picture. A 125 strafe mostly goes forward: the recorded prestrafe turns most in its last quarter
    second, so only its last BEGINNER_PRESTRAFE_S is drawn, and the jump ends where the
    recorded strafe stops gaining.
    """
    samples = smoothed(load_techniques(recorded_only=True)["beginner_125"])
    takeoff = next(index for index, sample in enumerate(samples) if sample.frame_ms)
    samples = [sample for sample in samples if sample.time_s >= samples[takeoff].time_s - BEGINNER_PRESTRAFE_S]
    takeoff = next(index for index, sample in enumerate(samples) if sample.frame_ms)
    leaving = Vector(samples[takeoff + 3].origin) - Vector(samples[takeoff].origin)
    samples = turned(samples, 180 - math.degrees(math.atan2(leaving.y, leaving.x)))
    # This view is much closer than the techniques picture's: a full-size platform and
    # a smaller, lower bounce keep them in proportion.
    outline = technique_outline(samples, BEGINNER_PLATFORM_UNITS, BEGINNER_BOUNCE_SPAN_UNITS)
    # The sun from the right, behind the jump, so the bounce face is lit; the view is
    # tipped to the lower right, so the bounce shows its face and its leaning end.
    scene, camera, width = top_view_camera(inputs, [outline], (0, 40, 0), -45)
    materials = guide_materials(inputs.options)
    labels = draw_technique("Beginner", samples, materials, width * TECHNIQUE_PATH_WIDTH_FRACTION,
                            BEGINNER_PLATFORM_UNITS, BEGINNER_BOUNCE_SPAN_UNITS, BEGINNER_BOUNCE_RISE_UNITS)
    render(scene, camera, output, "strafe", labels, {"beginner_125": technique_phases(samples)})


def strafe_switch_index(samples):
    """The sample where a W+A strafe turns into a W+D one: the path turns left (its
    heading grows) until the switch and right after it, so the switch is where the
    heading peaks in the air. The recordings hold no keys, only positions."""
    takeoff = next(index for index, sample in enumerate(samples) if sample.frame_ms)
    reach = 3

    def heading(index):
        here = samples[index].origin
        ahead = samples[index + reach].origin
        return math.degrees(math.atan2(ahead[1] - here[1], ahead[0] - here[0]))

    return max(range(takeoff, len(samples) - reach), key=heading) + reach // 2


def floor_marker(name, centre_units, radius_units, colour):
    """A small glowing disc on the paths' plane, marking a point of a path."""
    bpy.ops.mesh.primitive_circle_add(vertices=32, radius=radius_units * UNIT_TO_METRE, fill_type="NGON",
                                      location=metres(centre_units))
    marker = bpy.context.object
    marker.name = name
    marker.data.materials.append(emissive(name + " glow", colour, 4.0))
    marker.visible_shadow = False
    return marker


def render_techniques(inputs, output):
    """One recorded jump from straight above, from standing still to the bounce, that
    switches strafes once: W+A, then W+D at the marked point, with AutoFPS going 333,
    250 for each strafe. Forward (the first running direction) is up, so W+A bends left
    and W+D right. The air path is drawn shrunk to TECHNIQUE_DRAWN_REACH_UNITS."""
    switch = quarter_turned(air_scaled_to_reach(smoothed(load_techniques()["switch_3232"]),
                                                TECHNIQUE_DRAWN_REACH_UNITS), 1)
    outline = technique_outline(switch)
    # The sun from behind and the left: the jump runs up the picture, so the bounce face
    # looks down, towards the sun.
    scene, camera, width = top_view_camera(inputs, [outline], (35, -35, 0), -90)
    materials = guide_materials(inputs.options)
    path_width = width * TECHNIQUE_PATH_WIDTH_FRACTION
    labels = draw_technique("switch_3232", switch, materials, path_width)
    takeoff = next(index for index, sample in enumerate(switch) if sample.frame_ms)
    switch_index = strafe_switch_index(switch)
    switch_point = switch[switch_index].origin[:2] + (1.0,)
    floor_marker("Strafe switch", switch_point, path_width * 3.2, WHITE)
    labels["switch"] = switch_point
    labels["first_strafe"] = switch[(takeoff + switch_index) // 2].origin[:2] + (0.0,)
    labels["second_strafe"] = switch[(switch_index + len(switch)) // 2].origin[:2] + (0.0,)
    facts = {"switch_3232": technique_phases(switch), "switch_ms": round(switch[switch_index].time_s * 1000)}
    render(scene, camera, output, "techniques", labels, facts)


def render_fps(inputs, output):
    """Lesson 4: the same standing jump at 333, 250 and 125 FPS, each at its peak, from
    the front.

    Glowing bars mark each peak (46.4, 41.6 and 41.3 units above the deck). Faint
    lines behind them every 10 units give the scale. Bars and lines sit on a plane
    behind the soldiers, each where the camera's line of sight through that height at
    the soldiers meets the plane, so a soldier's feet rest exactly on its bar.
    """
    spacing = 95
    frame_times_ms = [3, 4, 8]
    camera_location = Vector((spacing, -330, 70))
    scene, camera = prepare_scene(inputs.options, tuple(camera_location), (spacing, 0, 40), 40)
    materials = guide_materials(inputs.options)

    def behind(point_units):
        """Where the camera sees point_units on the scale plane, and the size factor."""
        point = Vector(point_units)
        factor = (FPS_SCALE_PLANE_Y - camera_location.y) / (point.y - camera_location.y)
        return camera_location + (point - camera_location) * factor, factor

    scale_glow = emissive("Height scale glow", (0.35, 0.45, 0.5), 0.6)
    labels = {}
    for height in (10, 20, 30, 40, 50):
        centre, factor = behind((spacing, 0, height))
        line = film.cube(f"{height} unit line", metres(tuple(centre)),
                         ((2 * spacing + 90) * UNIT_TO_METRE, 0.5 * UNIT_TO_METRE, 0.5 * UNIT_TO_METRE),
                         scale_glow, 0)
        line.visible_shadow = False
        labels[f"scale{height}"] = (-50, 0, height)
    facts = {}
    for index, frame_ms in enumerate(frame_times_ms):
        x = index * spacing
        deck((x, 0, 0), materials, 70, 70)
        peak = apex(movement.standing_jump(frame_ms))
        top = (x, 0, peak.origin[2])
        place_soldier(inputs, movement.Sample(0, top, (0, 0, 0), 90), yaw_degrees=-90)
        centre, factor = behind(top)
        bar = film.cube(f"{frame_ms} ms peak", metres(tuple(centre)),
                        (60 * factor * UNIT_TO_METRE, 1.2 * UNIT_TO_METRE, 1.2 * UNIT_TO_METRE),
                        emissive(f"{frame_ms} ms peak glow", FPS_COLOURS[frame_ms], 2.0), 0)
        bar.visible_shadow = False
        labels[f"fps{1000 // frame_ms}"] = (x, 0, -20)
        facts[f"peak{1000 // frame_ms}"] = round(peak.origin[2], 2)
    render(scene, camera, output, "fps", labels, facts)


def render_bounce(inputs, output):
    """Lesson 5: a bounce from the side: hit the face low, ride up it, then strafe on.

    The steep face turns most of the speed upward and riding up it costs more; the
    W+A strafe after leaving its top wins horizontal speed back for the landing.
    """
    zones = movement.FpsZones()
    approach, rebound, face = bounce_section(330.0, 120.0, 110.0, 20.0, movement.LEFT, zones)
    landing = rebound[-1].origin
    leaving = next(sample for sample in rebound if sample.origin[2] >= face.top_height)
    centre = (landing[0] / 2, 0, -30)
    scene, camera = prepare_scene(inputs.options, (centre[0], -880, 10), centre, 30)
    materials = guide_materials(inputs.options)
    deck((-20, 0, 0), materials)
    bounce_slab(face, materials)
    deck((landing[0] + 25, landing[1], landing[2]), materials)
    path_line("Bounce approach", approach, WHITE, 0.8, 3.0)
    path_line("Bounce rebound", rebound, ORANGE, 0.9, 5.0)
    place_soldier(inputs, apex(approach), ghost=0.4)
    place_soldier(inputs, approach[-1], ghost=0.55)
    place_soldier(inputs, leaving, ghost=0.65)
    place_soldier(inputs, apex(rebound))
    labels = {
        "jump": at_fraction(approach, 0.15).origin,
        "contact": approach[-1].origin,
        "rise": leaving.origin,
        "strafe": at_fraction(rebound, 0.75).origin,
    }
    facts = {"contact_height": round(approach[-1].origin[2], 1), "face_top": face.top_height,
             "leaving_speed": round(leaving.horizontal_speed()),
             "landing_speed": round(rebound[-1].horizontal_speed()),
             "peak": round(apex(rebound).origin[2], 1), "landing_x": round(landing[0])}
    render(scene, camera, output, "bounce", labels, facts)


def render_rpg(inputs, output):
    """Lesson 6: look down, jump and fire together; the shot lifts the jump onto a ledge.

    The ghost is the takeoff at the platform's front edge: looking straight down, the
    moment of the shot. The rocket, fired 85 degrees down from eye height, explodes on
    the platform right at its edge; the push itself comes with the shot.
    """
    if "rpg" not in inputs.kits:
        raise ValueError("The RPG picture needs --rpg-weapon-dir and --rpg-material-inputs")
    ledge_height = 60.0
    path = rpg_section(190.0, ledge_height)
    landing = path[-1].origin
    centre = (landing[0] / 2, 0, 30)
    scene, camera = prepare_scene(inputs.options, (centre[0], -430, 60), centre, 32)
    materials = guide_materials(inputs.options)
    eye_height = 60
    blast = (eye_height / math.tan(math.radians(85)), 0, 0)
    # The platform's front edge just past where the rocket lands: players jump from the
    # edge and stand just far enough back for the rocket to hit the platform.
    platform_depth = 83
    deck((blast[0] + RPG_EDGE_MARGIN_UNITS - platform_depth / 2, 0, 0), materials, platform_depth)
    deck((landing[0] + 25, 0, ledge_height), materials)
    # Small and low, so the player looking down above it stays clear.
    rpg_blast(blast, inputs.options.explosion_dir, camera, RPG_BLAST_SCALE)
    path_line("Jump with the shot", path, ORANGE, 0.9, 5.0)
    place_soldier(inputs, path[0], ghost=0.55, yaw_degrees=0, kit="rpg", look_down_degrees=RPG_LOOK_DOWN_DEGREES)
    place_soldier(inputs, apex(path), yaw_degrees=0, kit="rpg")
    labels = {
        "look": (-6, 0, 78),
        "fire": blast,
        "push": apex(path).origin,
    }
    facts = {"peak": round(apex(path).origin[2], 1), "ledge": ledge_height}
    render(scene, camera, output, "rpg", labels, facts)


def floor_line(name, start_units, end_units, colour, radius_units, strength):
    """A thin glowing line between two points on the floor."""
    curve = bpy.data.curves.new(name, "CURVE")
    curve.dimensions = "3D"
    curve.bevel_depth = radius_units * UNIT_TO_METRE
    spline = curve.splines.new("POLY")
    spline.points.add(1)
    spline.points[0].co = (*metres(start_units), 1)
    spline.points[1].co = (*metres(end_units), 1)
    line = bpy.data.objects.new(name, curve)
    line.data.materials.append(emissive(name + " glow", colour, strength))
    line.visible_shadow = False
    bpy.context.collection.objects.link(line)
    return line


def glowing_glass(name, colour, strength, coverage):
    """A glowing colour that lets the rest of the light through, so the floor shows below."""
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    nodes.clear()
    output = nodes.new("ShaderNodeOutputMaterial")
    transparent = nodes.new("ShaderNodeBsdfTransparent")
    glow = nodes.new("ShaderNodeEmission")
    glow.inputs["Color"].default_value = (*colour, 1)
    glow.inputs["Strength"].default_value = strength
    mix = nodes.new("ShaderNodeMixShader")
    mix.inputs["Fac"].default_value = coverage
    links.new(transparent.outputs["BSDF"], mix.inputs[1])
    links.new(glow.outputs["Emission"], mix.inputs[2])
    links.new(mix.outputs["Shader"], output.inputs["Surface"])
    return material


def ring_sector(name, start_degrees, end_degrees, inner_units, outer_units, height_units, material):
    """A flat piece of a ring above the floor, from start to end degrees (0 = +x,
    anticlockwise)."""
    steps = max(2, int(end_degrees - start_degrees))
    vertices = []
    for step in range(steps + 1):
        angle = math.radians(start_degrees + (end_degrees - start_degrees) * step / steps)
        direction = Vector((math.cos(angle), math.sin(angle), 0.0))
        vertices.append(metres(direction * inner_units + Vector((0, 0, height_units))))
        vertices.append(metres(direction * outer_units + Vector((0, 0, height_units))))
    faces = [(2 * step, 2 * step + 1, 2 * step + 3, 2 * step + 2) for step in range(steps)]
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(vertices, [], faces)
    mesh.materials.append(material)
    sector = bpy.data.objects.new(name, mesh)
    sector.visible_shadow = False
    bpy.context.collection.objects.link(sector)
    return sector


def fading_floor(radius_units):
    """A round tiled floor that fades out towards its edge, so it floats in the sky
    like the platforms: the grid the map is built on."""
    bpy.ops.mesh.primitive_circle_add(vertices=96, radius=radius_units * UNIT_TO_METRE, fill_type="NGON")
    floor = bpy.context.object
    floor.name = "Grid floor"
    material = tiled_material("Grid floor tiles", ((0.16, 0.19, 0.22), (0.15, 0.18, 0.21)), (0.36, 0.42, 0.46), 0.8)
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    coordinates = next(node for node in nodes if node.bl_idname == "ShaderNodeTexCoord")
    tiles = next(node for node in nodes if node.bl_idname == "ShaderNodeTexBrick")
    # The circle has no useful UVs; the tiles follow its position instead, so the
    # grid lines run along the world's axes.
    links.new(coordinates.outputs["Object"], tiles.inputs["Vector"])
    distance = nodes.new("ShaderNodeVectorMath")
    distance.operation = "LENGTH"
    links.new(coordinates.outputs["Object"], distance.inputs[0])
    fade = nodes.new("ShaderNodeMapRange")
    fade.inputs["From Min"].default_value = radius_units * 0.55 * UNIT_TO_METRE
    fade.inputs["From Max"].default_value = radius_units * UNIT_TO_METRE
    fade.inputs["To Min"].default_value = 1.0
    fade.inputs["To Max"].default_value = 0.0
    links.new(distance.outputs["Value"], fade.inputs["Value"])
    links.new(fade.outputs["Result"], nodes.get("Principled BSDF").inputs["Alpha"])
    floor.data.materials.append(material)
    return floor


def turn_arrow(radius_units, start_degrees, end_degrees, colour):
    """A curved arrow above the floor, turning left (anticlockwise) from start to end."""
    steps = int(end_degrees - start_degrees)
    curve = bpy.data.curves.new("Turn arrow", "CURVE")
    curve.dimensions = "3D"
    curve.bevel_depth = 1.6 * UNIT_TO_METRE
    spline = curve.splines.new("POLY")
    spline.points.add(steps)
    for step in range(steps + 1):
        angle = math.radians(start_degrees + step)
        spline.points[step].co = (*metres((math.cos(angle) * radius_units, math.sin(angle) * radius_units, 1.0)), 1)
    arrow = bpy.data.objects.new("Turn arrow", curve)
    arrow.data.materials.append(emissive("Turn arrow glow", colour, 2.0))
    bpy.context.collection.objects.link(arrow)
    tip_angle = math.radians(end_degrees)
    tip = Vector((math.cos(tip_angle), math.sin(tip_angle), 0.0)) * radius_units
    along = Vector((-math.sin(tip_angle), math.cos(tip_angle), 0.0))
    outward = Vector((math.cos(tip_angle), math.sin(tip_angle), 0.0))
    head = [tip + along * 9, tip - along * 3 + outward * 6, tip - along * 3 - outward * 6]
    mesh = bpy.data.meshes.new("Turn arrow head")
    mesh.from_pydata([metres(point + Vector((0, 0, 1.0))) for point in head], [], [(0, 1, 2)])
    mesh.materials.append(emissive("Turn arrow head glow", colour, 2.0))
    bpy.context.collection.objects.link(bpy.data.objects.new("Turn arrow head", mesh))
    return arrow


def render_grid(inputs, output):
    """Which FPS gains the most for each view direction while W+A turns the view left:
    the map's grid as a tiled floor with its two lines through the player, a ring of
    the FPS zones (GRID_ZONES) around a soldier looking into a 333 zone, and an arrow
    for the turn. Straight from above, north up."""
    reach = GRID_RING_OUTER_UNITS + 28
    outline = [(-reach * 16 / 9, -reach), (reach * 16 / 9, reach)]
    scene, camera, width = top_view_camera(inputs, [outline], (20, -30, 0), 0, tilt_degrees=0)
    # Brighter than the jump pictures, so the soldier reads from above.
    add_sun((10, -20, 0), 1.6)
    fading_floor(GRID_FLOOR_UNITS * 1.4)
    line_end = GRID_FLOOR_UNITS * 1.3
    floor_line("Grid line x", (-line_end, 0, 0.6), (line_end, 0, 0.6), (0.75, 0.9, 1.0), 0.5, 1.2)
    floor_line("Grid line y", (0, -line_end, 0.6), (0, line_end, 0.6), (0.75, 0.9, 1.0), 0.5, 1.2)
    zone_materials = {frame_ms: glowing_glass(f"Zone {frame_ms} ms", FPS_COLOURS[frame_ms], 1.4, 0.8)
                      for frame_ms in FPS_COLOURS}
    for quarter in range(4):
        for start, end, frame_ms in GRID_ZONES:
            ring_sector(f"Zone {quarter} {start}", quarter * 90 + start, quarter * 90 + end,
                        GRID_RING_INNER_UNITS, GRID_RING_OUTER_UNITS, 0.8, zone_materials[frame_ms])
    view = math.radians(GRID_VIEW_YAW_DEGREES)
    view_reach = GRID_RING_OUTER_UNITS + 14
    view_end = (math.cos(view) * view_reach, math.sin(view) * view_reach, 1.2)
    floor_line("View line", (math.cos(view) * 14, math.sin(view) * 14, 1.2), view_end, WHITE, 0.9, 3.0)
    turn_arrow(GRID_RING_OUTER_UNITS + 16, 12, 38, WHITE)
    standing = movement.Sample(0.0, (0.0, 0.0, 0.0), (0.0, 0.0, 0.0), GRID_VIEW_YAW_DEGREES)
    place_soldier(inputs, standing, airborne=False)

    middle = (GRID_RING_INNER_UNITS + GRID_RING_OUTER_UNITS) / 2
    turn_label = math.radians(25)
    labels = {"view": view_end,
              "turn": (math.cos(turn_label) * (GRID_RING_OUTER_UNITS + 30),
                       math.sin(turn_label) * (GRID_RING_OUTER_UNITS + 30), 0.0),
              "grid_line": (GRID_FLOOR_UNITS * 0.9, 0.0, 0.0)}
    # One label per zone of the first quarter; the 250 zone runs on past the next line.
    for start, end, frame_ms in GRID_ZONES[1:]:
        if frame_ms == 4:
            end += GRID_ZONES[0][1]
        centre = math.radians((start + end) / 2)
        labels[f"zone_{1000 // frame_ms}"] = (math.cos(centre) * middle, math.sin(centre) * middle, 0.0)
    render(scene, camera, output, "grid", labels, {"zones": [list(zone) for zone in GRID_ZONES]})


PICTURES = {
    "course": render_course,
    "strafe": render_strafe,
    "techniques": render_techniques,
    "grid": render_grid,
    "fps": render_fps,
    "bounce": render_bounce,
    "rpg": render_rpg,
}

def main():
    options = parse_arguments()
    options.output.mkdir(parents=True, exist_ok=True)
    film_config = json.loads(FILM_SCENE.read_text())
    inputs = Inputs(options, film_config)
    selected = options.picture or list(PICTURES)
    for name in selected:
        if name not in PICTURES:
            raise ValueError(f"Unknown picture: {name}")
    if {"course", "rpg"} & set(selected) and not options.explosion_dir:
        raise ValueError("The course and RPG pictures need --explosion-dir")
    for name in selected:
        PICTURES[name](inputs, options.output)


if __name__ == "__main__":
    main()
