"""Package the player guide's lesson renders (opencj_guide.menu) as 2D materials.

The pictures are rendered by render_guide_pictures.py inside Blender from the
main-menu film's private game inputs. This reads those renders, stores each as a
1024 x 512 uncompressed RGBA texture with mipmaps (the menu stretches it back to
its 16:9 picture box; DXT1 blocks showed on the thin paths and the text), and writes review copies into client-mod/assets/guide with a
manifest of the renders' and textures' hashes.

Requires Pillow. Rebuild the client package with makeMod.py afterwards.
"""

import argparse
import hashlib
import io
import json
from pathlib import Path

from PIL import Image

from build_map_previews import build_material
from build_map_previews import load_material_template
from iwi_texture import IWI_FORMAT_RGBA
from iwi_texture import encode_iwi
from iwi_texture import encode_mip_payload
from iwi_texture import mipmaps

CLIENT = Path(__file__).resolve().parents[1]
COD4 = CLIENT / "cod4"
REVIEW_FOLDER = CLIENT / "assets/guide"
MATERIAL_PREFIX = "opencj_guide_"
PICTURES = ("course", "strafe", "techniques", "grid", "fps", "bounce", "rpg")
TEXTURE_SIZE = (1024, 512)
REVIEW_SIZE = (960, 540)
RENDER_ASPECT = 16 / 9
# Clamped, mipmapped 2D texture, like the existing map previews.
IWI_GUIDE_FLAGS = 193


def sha256(content):
    return hashlib.sha256(content).hexdigest()


def load_render(path):
    """Refuse a render that is missing or not 16:9, before anything is replaced."""
    if not path.is_file():
        raise FileNotFoundError(f"Missing guide render: {path}")
    with Image.open(path) as render:
        if abs(render.width / render.height - RENDER_ASPECT) > 0.01:
            raise ValueError(f"Guide render is not 16:9: {path.name} {render.size}")
        return render.convert("RGB")


def encode_picture(image):
    """Uncompressed RGBA with every mip level, smallest last, as the IWI writer expects."""
    texture = image.resize(TEXTURE_SIZE, Image.Resampling.LANCZOS)
    payloads = []
    for level in mipmaps(texture):
        payloads.append(encode_mip_payload(level, IWI_FORMAT_RGBA))
    return encode_iwi(texture.width, texture.height, payloads, IWI_FORMAT_RGBA, flags=IWI_GUIDE_FLAGS)


def prepare_outputs(render_folder):
    """Read and encode every picture in memory before any file is replaced."""
    template = load_material_template()
    properties = (COD4 / "material_properties/opencj_rank_1").read_bytes()
    manifest_path = COD4 / "mod.csv"
    manifest = manifest_path.read_text()
    manifest_lines = manifest.splitlines()
    outputs = {}
    records = {}
    for picture_name in PICTURES:
        render_path = render_folder / f"{picture_name}.png"
        image = load_render(render_path)
        material_name = MATERIAL_PREFIX + picture_name
        texture = encode_picture(image)
        outputs[COD4 / "images" / (material_name + ".iwi")] = texture
        outputs[COD4 / "materials" / material_name] = build_material(
            template, material_name, TEXTURE_SIZE
        )
        outputs[COD4 / "material_properties" / material_name] = properties
        review = io.BytesIO()
        image.resize(REVIEW_SIZE, Image.Resampling.LANCZOS).save(review, format="PNG")
        outputs[REVIEW_FOLDER / (picture_name + ".png")] = review.getvalue()
        records[picture_name] = {
            "material": material_name,
            "renderSize": list(image.size),
            "renderSHA256": sha256(render_path.read_bytes()),
            "textureSHA256": sha256(texture),
        }
        manifest_line = "material," + material_name
        if manifest_line not in manifest_lines:
            manifest += manifest_line + "\n"
            manifest_lines.append(manifest_line)
    outputs[manifest_path] = manifest.encode()
    pictures_manifest = {
        "description": "Player guide lesson pictures, rendered by client-mod/source/"
                       "render_guide_pictures.py from private licensed game inputs.",
        "pictures": records,
    }
    outputs[REVIEW_FOLDER / "pictures.json"] = (json.dumps(pictures_manifest, indent=2) + "\n").encode()
    return outputs


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--renders", type=Path, required=True,
                        help="Folder with render_guide_pictures.py's PNG output")
    options = parser.parse_args()
    outputs = prepare_outputs(options.renders.resolve())
    for path, content in outputs.items():
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content)
    print("Prepared " + str(len(PICTURES)) + " guide pictures.")


if __name__ == "__main__":
    main()
