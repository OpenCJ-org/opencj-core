# Private stock material inputs

The loop uses the original body, head and Desert Eagle models and surface maps
from a licensed CoD4 installation. Keep those extracted inputs and decoded PNGs
outside Git. The preparation helper uses Pillow, including its DDS decoder; it
does not download textures or replace the original UVs.

Export the current stock models and their images with Unlinker. The character
export must contain `model_export/body_mp_usmc_specops_lod0.glb`,
`model_export/head_mp_usmc_tactical_mich_stripes_nomex_lod0.glb` and `images/`.
The weapon export must contain
`model_export/weapon_desert_eagle_silver_lod0.glb` and `images/`.
Also export the original `material` assets from the corresponding `mp_crash.ff`
and `common_mp.ff`; the supplied material directories contain `mc/*.json`.
The original fastfiles are supplied separately to record their provenance hashes.

From the repository root, using private absolute paths for each variable:

```sh
python client-mod/source/prepare_main_menu_materials.py \
  --character-export "$CHARACTER_EXPORT" \
  --weapon-export "$WEAPON_EXPORT" \
  --character-materials "$CHARACTER_MATERIALS" \
  --weapon-materials "$WEAPON_MATERIALS" \
  --character-fastfile "$CHARACTER_FASTFILE" \
  --weapon-fastfile "$WEAPON_FASTFILE" \
  --output "$PRIVATE_MATERIAL_OUTPUT"
```

`--weapon-model` selects another weapon GLB from the weapon export (default
`weapon_desert_eagle_silver_lod0.glb`); the player guide's RPG picture uses
`weapon_rpg7_lod0.glb` exported from OpenCJ's `mod.ff`.

The output `materials.json` maps exact glTF material names to PNG filenames
relative to that manifest. Pass it to the scene renderer as `--material-inputs`.
The manifest records hashes of the original fastfiles, models, material metadata,
DDS maps, generator and generated PNGs. Its absolute provenance paths remain
private; they are not client runtime dependencies.

Diffuse RGBA is preserved and uses sRGB. Specular RGB and gloss alpha are split
without changing pixels and use Non-Color. CoD4 normal DDS files contain slopes,
not ordinary RGB tangent normals: `X=A/255*4.08-2.08`, `Y=G/255*4.08-2.08`, then
`N=normalize(X,Y,1)`. The helper encodes `(N+1)/2` into a Non-Color RGB PNG,
preserving positive Y. Feed it through a tangent-space Normal Map node. The
Desert Eagle uses the stock identity normal and has no generated normal image.

The accessories cutout retains its diffuse alpha and a 0.5 cutoff. Character
surfaces remain dielectric. Using gloss for Blender roughness and specular for
its reflection controls is an approximation of the original Phong material;
the rendered preview must still be inspected for cloth detail and metal glare.

## Render the sequence

With Blender installed, the stock animation JSON prepared as described in
[animation-inputs.md](../animation-inputs.md), and the [planet inputs](planet-inputs.md)
prepared in a private directory, run from the repository root:

```sh
blender --background --python-exit-code 1 \
  --python client-mod/source/render_main_menu_scene.py -- \
  --model-dir "$CHARACTER_EXPORT/model_export" \
  --weapon-dir "$WEAPON_EXPORT/model_export" \
  --animation-dir "$ANIMATION_OUTPUT" \
  --material-inputs "$PRIVATE_MATERIAL_OUTPUT/materials.json" \
  --planet-inputs "$PRIVATE_PLANET_INPUTS/planets.json" \
  --scene client-mod/assets/main-menu/scene.json \
  --output "$PRIVATE_FRAME_OUTPUT" \
  --samples 32 --layers
```

Use a new empty private frame directory for each candidate so a partial render
cannot leave older frames mixed into the sequence. Render the complete configured
range with the default frame step for packaging; sparse frame ranges are only
for private inspection. Review contact, platform transition and camera continuity
before passing the completed sequence to the [frame packer](README.md).
