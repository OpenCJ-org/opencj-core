"""Decode licensed CoD4 GLB/material exports into private Blender texture inputs.

Requires Pillow. Supply the original DDS images and Unlinker material JSON; no
textures are downloaded, painted or copied into the distributed client source.
"""

import argparse
import hashlib
import json
from pathlib import Path
import struct

from PIL import Image
from PIL import ImageMath

CHARACTER_MODELS = (
    "body_mp_usmc_specops_lod0.glb",
    "head_mp_usmc_tactical_mich_stripes_nomex_lod0.glb",
)
WEAPON_MODEL = "weapon_desert_eagle_silver_lod0.glb"
SLOPE_RANGE = 4.08
SLOPE_OFFSET = 2.08


def file_record(path):
    content = path.read_bytes()
    return {"path": str(path.resolve()), "sha256": hashlib.sha256(content).hexdigest()}


def read_glb(path):
    """Read the embedded glTF description while leaving meshes and UVs untouched."""
    content = path.read_bytes()
    if len(content) < 20 or content[:4] != b"glTF":
        raise ValueError(f"Expected a binary glTF model: {path.name}")
    version, total_size, json_size, chunk_type = struct.unpack_from("<4I", content, 4)
    if version != 2 or total_size != len(content) or chunk_type != 0x4E4F534A:
        raise ValueError(f"Unsupported GLB header: {path.name}")
    if 20 + json_size > len(content):
        raise ValueError(f"Truncated GLB JSON: {path.name}")
    return json.loads(content[20:20 + json_size])


def source_materials(export_root, material_root, model_names):
    """Match every original GLB surface material with its exact engine sampler metadata."""
    materials = {}
    model_records = []
    for model_name in model_names:
        model_path = export_root / "model_export" / model_name
        document = read_glb(model_path)
        model_records.append(file_record(model_path))
        for material in document["materials"]:
            name = material["name"]
            metadata_path = (material_root / (name + ".json")).resolve()
            if not metadata_path.is_relative_to(material_root.resolve()):
                raise ValueError(f"Material path escapes its export: {name}")
            metadata = json.loads(metadata_path.read_text())
            samplers = {entry["semantic"]: entry["image"] for entry in metadata["textures"]}
            color_slot = material["pbrMetallicRoughness"]["baseColorTexture"]["index"]
            image_index = document["textures"][color_slot]["source"]
            diffuse_name = Path(document["images"][image_index]["uri"]).name
            if diffuse_name != samplers["colorMap"] + ".dds":
                raise ValueError(f"GLB diffuse and stock material disagree: {name}")
            if name in materials:
                if materials[name]["samplers"] != samplers:
                    raise ValueError(f"Conflicting shared material: {name}")
                continue
            materials[name] = {
                "samplers": samplers,
                "metadata": metadata,
                "metadata_path": metadata_path,
                "image_root": export_root / "images",
            }
    return materials, model_records


def decode_image(path):
    with Image.open(path) as original:
        return original.convert("RGBA")


def decode_slope_normal(image):
    """Convert CoD4's packed X/Y slopes into normalized tangent-space RGB, preserving +Y."""
    slope_x = ImageMath.lambda_eval(
        lambda values: values["channel"] * (SLOPE_RANGE / 255.0) - SLOPE_OFFSET,
        channel=image.getchannel("A").convert("F"),
    )
    slope_y = ImageMath.lambda_eval(
        lambda values: values["channel"] * (SLOPE_RANGE / 255.0) - SLOPE_OFFSET,
        channel=image.getchannel("G").convert("F"),
    )
    inverse_length = ImageMath.lambda_eval(
        lambda values: (values["x"] ** 2 + values["y"] ** 2 + 1.0) ** -0.5,
        x=slope_x,
        y=slope_y,
    )
    channels = []
    for component in (slope_x, slope_y, Image.new("F", image.size, 1.0)):
        encoded = ImageMath.lambda_eval(
            lambda values: values["component"] * values["inverse"] * 127.5 + 128.0,
            component=component,
            inverse=inverse_length,
        )
        channels.append(encoded.convert("L"))
    return Image.merge("RGB", channels)


def prepare_material(name, source, output):
    """Decode original color/spec/gloss and convert only the engine-specific normal encoding."""
    samplers = source["samplers"]
    stem = name.removeprefix("mc/")
    image_root = source["image_root"]
    diffuse_path = image_root / (samplers["colorMap"] + ".dds")
    specular_path = image_root / (samplers["specularMap"] + ".dds")
    diffuse = decode_image(diffuse_path)
    specular = decode_image(specular_path)
    images = {
        "diffuse": diffuse,
        "specular": specular.convert("RGB"),
        "gloss": specular.getchannel("A"),
    }
    sources = {"diffuse": file_record(diffuse_path), "specular": file_record(specular_path)}
    if samplers["normalMap"] != "$identitynormalmap":
        normal_path = image_root / (samplers["normalMap"] + ".dds")
        images["normal"] = decode_slope_normal(decode_image(normal_path))
        sources["normal"] = file_record(normal_path)
    outputs = {}
    for role, image in images.items():
        destination = output / f"{stem}_{role}.png"
        image.save(destination)
        outputs[role] = {
            "file": destination.name,
            "sha256": hashlib.sha256(destination.read_bytes()).hexdigest(),
            "size": list(image.size),
        }
    alpha_modes = {state["alphaTest"] for state in source["metadata"]["stateBits"]}
    uses_cutout = "ge128" in alpha_modes
    return {
        "diffuse": outputs["diffuse"]["file"],
        "normal": outputs.get("normal", {}).get("file"),
        "specular": outputs["specular"]["file"],
        "gloss": outputs["gloss"]["file"],
        "alpha_mode": "CLIP" if uses_cutout else "OPAQUE",
        "alpha_cutoff": 0.5 if uses_cutout else None,
        "stock_technique": source["metadata"]["techniqueSet"],
        "stock_constants": source["metadata"]["constants"],
        "surface_type_bits": source["metadata"]["surfaceTypeBits"],
        "metallic_suggestion": 0.0,
        "roughness_note": "Inverse gloss is a Blender approximation, not CoD4's Phong equation.",
        "input_material": file_record(source["metadata_path"]),
        "input_images": sources,
        "outputs": outputs,
    }


def prepare(options):
    """Resolve stock surface mappings and record private source/output hashes together."""
    character_materials, models = source_materials(
        options.character_export, options.character_materials, CHARACTER_MODELS
    )
    weapon_materials, weapon_models = source_materials(
        options.weapon_export, options.weapon_materials, (options.weapon_model,)
    )
    overlap = set(character_materials) & set(weapon_materials)
    if overlap:
        raise ValueError(f"Character and weapon exports overlap: {sorted(overlap)}")
    all_materials = character_materials | weapon_materials
    provenance = {
        "character_fastfile": file_record(options.character_fastfile),
        "weapon_fastfile": file_record(options.weapon_fastfile),
        "models": models + weapon_models,
        "generator": file_record(Path(__file__)),
    }
    options.output.mkdir(parents=True, exist_ok=True)
    materials = {}
    for name, material in all_materials.items():
        materials[name] = prepare_material(name, material, options.output)
    manifest = {
        "format": "OpenCJ private Blender material inputs v1",
        "color_space": {
            "diffuse": "sRGB",
            "normal": "Non-Color",
            "specular": "Non-Color",
            "gloss": "Non-Color",
        },
        "normal_conversion": "normalize((A/255*4.08-2.08, G/255*4.08-2.08, 1)); RGB=(N+1)/2",
        "provenance": provenance,
        "materials": materials,
    }
    (options.output / "materials.json").write_text(json.dumps(manifest, indent=2) + "\n")
    print(f"Prepared {len(materials)} original stock materials in the supplied private output.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--character-export", type=Path, required=True)
    parser.add_argument("--weapon-export", type=Path, required=True)
    parser.add_argument("--character-materials", type=Path, required=True)
    parser.add_argument("--weapon-materials", type=Path, required=True)
    parser.add_argument("--character-fastfile", type=Path, required=True)
    parser.add_argument("--weapon-fastfile", type=Path, required=True)
    parser.add_argument("--weapon-model", default=WEAPON_MODEL,
                        help="Weapon GLB in the weapon export's model_export folder")
    parser.add_argument("--output", type=Path, required=True)
    prepare(parser.parse_args())


if __name__ == "__main__":
    main()
