# Custom and imported models

Use this for a new pistol or RPG shape, attachments, or player-model geometry.
Retexturing a stock mesh needs none of it.

## What a weapon needs

A weapon has a **view model** (first person, animated with the hands) and a
**world model** (third person, shop mannequin, dropped weapon). Stock animations
(`xanim`) are bound to bone **names**, and each frame sets those bones' local
transforms. A new gun that uses the stock skeleton, with its parts weighted to the same
bones at the same bind positions, reuses every stock animation, timing value and the
hands; nothing else in the weapon file has to change.

### Stock pistol view skeleton

Every stock CoD4 pistol view model (Desert Eagle, M1911, M9, USP) has the same bones.
Desert Eagle bind pose, model space in inches, +X forward, +Y left, +Z up:

| Bone | Parent | Position | Driven by stock animations as |
| --- | --- | --- | --- |
| `j_gun` | root | 0, 0, 0 | whole gun, attached to the hands' `tag_weapon` |
| `j_bolt` | `j_gun` | −1.230, 0.075, 1.676 | slide (recoil, empty lock-back) |
| `j_press_rear` | `j_gun` | −2.554, 0.057, 0.486 | hammer |
| `tag_brass` | `j_gun` | −0.747, 0.000, 1.559, rotated (quaternion xyz −0.653, 0.271, −0.653) | shell ejection; X axis = eject direction |
| `tag_clip` | `j_gun` | −1.474, 0.079, −1.361 | magazine during reloads |
| `tag_flash` | `j_gun` | 5.996, 0.085, 1.293 | muzzle flash origin |

The Desert Eagle view mesh spans about x −4.3…7.4, y ±0.8, z −4.3…2.2, in three
surfaces with 1,140 triangles and 674 unique vertices. Every vertex is rigidly bound
to one bone: 357 frame (`j_gun`), 271 slide (`j_bolt`), 24 hammer (`j_press_rear`),
22 magazine base (`tag_clip`). The hands hold the grip below `j_bolt`, behind
`tag_clip`; keep the grip, trigger guard and slide where the stock ones are or the
fingers clip through.

Stock pistol animations drive the hands rig plus `j_gun`, `j_bolt`, `j_press_rear`,
`tag_brass`, `tag_clip` and `tag_flash`. The RPG view model uses `j_gun`,
`j_front_aim_flip` (6.145, 0.583, 3.723), `j_rear_aim_flip` (−4.349, 0.606, 3.941),
`tag_clip` (14.173, 0, 2.362) and `tag_flash` (6.863, 0, 2.362); its rocket is a separate
`rocketModel` with one `tag_clip` bone.

### Stock world skeleton

- Pistol world model root `tag_weapon`; `j_pistol_grip` at (−10.459, 0, −1.623) with
  `tag_brass` and `tag_flash` chained below it. The stock world Desert Eagle mesh
  lies at x −13.1…−1.5 relative to `tag_weapon`. LODs: 460 triangles to 100 units,
  186 to 350, 42 beyond (collision LOD 2). RPG world: 982 / 454 / 50 at the same
  distances; RPG projectile 84 / 36 / 8 (to 100 / 350 / 2000). View hands: 4,532.
  Keep the stock offsets so the gun sits in the third-person hand.
- RPG world model root `tag_weapon` with `tag_flash`, `tag_origin`, `tag_rocket`,
  `tag_fx`.
- The M16 sample shipped with Mod Tools (`model_export/modern_weapons/m16`) shows
  a complete world model with high/medium/low LOD exports and its GDT entry.

Measure positions again with an xmodelparts dump of the stock files rather than
retyping; the tables are a reference, not a source of truth.

## Editable copies of stock models (OpenAssetTools)

OpenAssetTools' Unlinker (`--model-format XMODEL_EXPORT|GLB|OBJ`, `--gdt`,
`--include-assets xmodel,material`) dumps stock models from the game's fastfiles
(for weapons, `zone/english/common_mp.ff`) as XMODEL_EXPORT v6 with bones, weights,
UVs, normals and every LOD, plus materials as JSON. GLB opens in Blender. Use the
installation's existing build of it; keep dumps private (they are Activision assets).

Round trip verified (December 2026): the dumped Desert Eagle view model, with its
material line renamed from `mc/mtl_…` to the raw material name, converted back to
byte-identical xmodelparts, the same surface split (124/823/675 vertices,
84/604/452 triangles), positions within 0.008 units, UVs within 0.0005 and normals
within about 0.1° for matched vertices. So stock geometry can be edited (UV remaps,
added glow surfaces, extra parts) and recompiled instead of binary-patched.

`skinOverride` in an xmodel GDT entry (`<exported material> <new material>` per line)
swaps materials at conversion: one export can produce several skin models.

## Ways to produce the mesh

1. **Generate it in code** (parametric pistol from slides, frames, grips, barrels,
   bevels and UV islands), the way the map pipeline generates scene models. Every
   vertex is weighted to one skeleton bone. Fully reproducible and licence-clean.
2. **Model it in Blender** and export XMODEL_EXPORT v6 with a CoD export add-on
   (CoDEmanX/func-vehicle `blender-cod`, Blender 2.78+, CoD4 = v6). Build the armature
   with the exact bone names and bind positions above; weight the parts.
   Use `--python-exit-code 1` for scripted Blender runs.
3. **Import a third-party model** only with a recorded licence that permits
   modification and redistribution (CC0 or CC-BY with attribution). Record source URL,
   author, licence and file hash. Non-commercial or no-derivatives licences, ripped
   models from other games (including other Call of Duty titles) and unknown provenance
   need the user's decision first; do not assume a free download is redistributable.

Other CJ mods' packages often contain assets ripped from later games or other
franchises; they are evidence of techniques, never a source of assets.

Retopologise imported models to a CoD4-like budget (pistol view model about 1–3k
triangles, world model under about 1k with distant LODs) and bake the high-detail
shape into a normal map.

## Converting with Mod Tools

Stage inputs in the selected Mod Tools installation under task-owned unique names:

- `model_export/<folder>/<model>.XMODEL_EXPORT` (and LOD exports)
- `texture_assets/<folder>/*.tga` (power-of-two)
- `source_data/<folder>.gdt` with `material.gdf` and `xmodel.gdf` entries; write
  delimiters as `"name" ( "material.gdf" )`.

Run from `<tools>/bin` with a finite deadline, **materials first**:

```text
converter.exe -nopause -nocachedownload -single material <material>
converter.exe -nopause -nocachedownload -single xmodel <model>
```

A model converted before its materials aborts with "Can't find material … in
raw/material_properties". The converter returns 0 even for that error: read the log.
A model may reference stock materials already present in `raw/materials`.
Image options (picmip, format, tiling) are per image: conflicting options between
two materials sharing a TGA fail and delete the other entries' outputs.
Outputs land in `raw/xmodel/<model>`, `raw/xmodelparts|xmodelsurfs/<model>1` (LOD0;
later LODs get other digits), `raw/materials`, `raw/material_properties` and
`raw/images`. It may rewrite shared stock images such as `$identitynormalmap`
(observed byte-identical); never package stock images.

GDT `xmodel.gdf` fields: `type` `animated` for multi-bone view/world models
(`rigid` for single-bone props), `filename`, `highLodDist`/`mediumLod`/`lowLod`
paths and distances (view models use only LOD0, `highLodDist` 0), `collisionLOD`
`None`.

A converter probe (December 2026) converted a hand-written pistol on the
stock skeleton with three surfaces: phong with normal, detail, specular and tint
(`l_sm_r0c0d0n0s0`), additive unlit glow (`unlit_add`) and texture scroll
(`l_sm_scroll_r0c0`). The bones came through with the exact stock bind pose, and
`parse_surfaces` read the result. It was never linked or seen in game.

## Wiring a custom weapon model

- Add the converted models, materials and images to the build staging, link them
  through the weapon file and `mod.csv`, and keep their raw files with the build
  inputs. Precache follows the weapon (`precacheItem`).
- Third-person and view model must both exist; a missing world model shows the stock
  default or nothing to other players.
- Keep `tag_flash` and `tag_brass` sensible or muzzle flash and shells appear in the air.

## Player models

- MP bodies use a 51-bone subset of the official character rig
  (`model_export/base_character/base_character.XMODEL_EXPORT`, 126 bones, up to eight
  weights per vertex): `tag_origin`, `j_mainroot`, stabiliser bones (`pelvis`,
  `torso_stabilizer`, `back_low`, `back_mid`, `neck`, `head`), spine, limbs to the
  wrists and `tag_weapon_left/right`.
- The attached MP head model is rooted at `j_spine4` and also carries the hands and
  fingers (it uses the body material for them); `attach(model, "")` joins it by bone
  names. Gloves seen in third person therefore come from the head model.
- First-person hands are a separate view-hands model rooted at `tag_view`
  (71 bones including `tag_weapon`, arms, sleeve reshape bones and fingers), set with
  `setViewModel`; weapons need `isHandModelOverridable 1`.
- Rigid cosmetics need no rigging: `attach(model, "<bone>")` puts a single-bone model
  on a body bone (back, head, `tag_weapon_right`). Each distinct attachment is one
  more resident model asset.
- New body geometry must be weighted to the body bones with the stock bind pose;
  the stock player animations then work. Mod Tools ships a hit-box mesh
  (`base_character/multiPlayer_HitBoxModelChar.XMODEL_EXPORT`) for the xmodel GDT
  `hitBoxModel` field; use it for a new body so bullet traces keep stock shapes
  (*unverified* for OpenCJ, which rarely depends on hit boxes).
