---
name: opencj-weapon-skins
description: Create, update or debug OpenCJ weapon and player skins, custom or imported weapon and player models, shop entries and icons, from visual design through build and in-game verification. Also use opencj-coding-guidelines.
---

# OpenCJ weapon and player skins

Read `opencj-coding-guidelines` and the current core instructions first. Source,
build-tool locations and deployment rules come from the selected installation's
private operator notes. Keep source authoritative; Windows asset staging is a
build dependency, not another source checkout.

## References in this skill

- [pipeline.md](references/pipeline.md): the path from flat UV artwork through the
  converter, packaging and picmip to the decoded shader maths and the screen.
- [rendering.md](references/rendering.md): every material feature, what lit models
  cannot do, value choices, legibility and viewing conditions. Read it before designing.
- [formats.md](references/formats.md): measured layouts of materials, IWI images,
  xmodel, xmodelparts, xmodelsurfs, XMODEL_EXPORT and weapon files.
- [custom-models.md](references/custom-models.md): stock pistol/RPG/player
  skeletons, making or importing meshes, licensing, converter commands.
- [delivery.md](references/delivery.md): model indices versus weapon files,
  client pool costs, shop wiring and the build checklist.

## Read the maintained source

- Generator: `client-mod/source/build_beta_skins.py`; asset provenance and mesh
  findings: `client-mod/assets/beta-skins/README.md`. Read both before changes.
- Shop: `server-gsc/opencj/shop.gsc`; player models: `playermodels.gsc`; weapon
  registries: `weapons.gsc` in the same directory.
- Build/deploy: `docs/operations/client-assets.md` and the installation's private
  client-asset runbook. Apply the client-resource review before expanding packs.
- Stock game IWDs, Mod Tools raw assets and extracted models are external inputs.
  Keep working copies and evidence private; preserve their provenance and notices.
  Mod Tools `raw/` holds every stock xmodelparts and viewmodel xanim; its
  `model_export` holds IW's M16, view-hands and base-character exports.

## Choose the approach

1. **Retexture** a stock mesh (cheapest): recolour or repaint the colour map,
   tune the specular colour/gloss and `envMapParms`, optionally add the unused
   stock normal map or a detail map. Clone stock binaries for renames and value
   changes; convert new material layouts with Mod Tools. `colorTint` and vertex
   colour do nothing on lit models.
2. **Remap UVs** on a stock mesh for one-sided marks (backpack mark) or to give a
   magnified part its own texels.
3. **New geometry** on a stock skeleton: a new pistol/RPG shape, glow strips with an
   unlit additive material, accessories. Start from an OpenAssetTools dump of the stock
   model when editing stock geometry (verified round trip). See custom-models.md.
4. **Attachments** for players: rigid models attached to body bones by script.

Deliver new weapon skins as model indices on the existing weapon where possible
(delivery.md); each separate weapon file consumes a scarce, non-expandable weapon slot.
Every skin costs resident models, materials and images on every map: check budgets.

## Workflow

1. Design for the real viewing conditions: first person at wide FOV, mirrored UVs,
   picmip 1–2, no bloom, dark and probe-less CJ maps. Make proposal sheets, then
   render proposals on the real mesh using the generator's `render_model` and inspect
   both sides and the first-person direction. World meshes include
   `weapon_desert_eagle_lod01` and `weapon_rpg7_lod01`; view meshes include
   `viewmodel_desert_eagle1` and `viewmodel_rpg71`. Explain what an offline preview
   does and does not prove.
2. Use the generator's current arguments and configured input paths. Its Pillow
   environment is an installation dependency, not a committed virtualenv. Review
   generated textures (also at mip 1–2), icons and mesh previews before building.
   For converter-built assets, keep the generated XMODEL_EXPORT/TGA/GDT inputs and
   their recipe in source; stage them under unique names and convert materials
   before models.
3. Stage the intended client inputs in the existing Windows Mod Tools installation.
   Follow the maintained builder/runbook, preserve custom files, inspect diagnostics
   and require fresh successful outputs. Converter and linker can return 0 after an
   error: read their logs. Preserve unrelated package entries; resolve any
   installation-only assets from the private manifest before replacing an IWD. Do not
   silently drop them or invent a canonical stock source.
4. Build a matching script/asset release and retain rollback copies. Use authoritative
   console status to capture and restore the active map. Only rented servers
   require the maintenance player check and occupancy-based restart restriction;
   development servers do not. For a required rented-server check, public UDP
   status alone does not prove the server is empty.
5. Verify actual runtime links, hashes, shop catalogue and startup diagnostics.
   Coordinate shared runtime resources when necessary; do not assume a source
   checkout is the deployed script tree.
6. Install matching client files with same-volume staging and replacement. Preserve
   a consistent old set if one replacement fails. If files are locked, arrange a
   reload with the player; never terminate their game to deploy.
7. Inspect game-only screenshots or the user's captured result before claiming
   the appearance is correct: a stock map with reflection probes, a typical custom CJ
   map, first and third person. Follow the current capture runbook and preserve the
   player's settings and session.

## Hard-won facts

- Weapon files over 0x27FF bytes are rejected by linker and server: drop empty keys.
  Drop `fireRumble`/`meleeImpactRumble` (Mod Tools lacks the .rmb graphs).
- New weapons load only from `mod.ff` (`weapon,mp/<name>` in `mod.csv`), not loose IWD.
  Overriding stock names (rpg_mp, deserteagle_mp) also needs the mod.csv line.
  The client reads the loose IWD copy of those files instead, so ship `mod.ff` and
  the IWD together (see `opencj-weapon-files`). `isHandModelOverridable 1` lets `setViewModel` hands apply.
- The builder must copy Mod Tools `raw/physic` (RPG projectile presets).
- `weapons::onInit` resets registries, so `shop::onInit` runs after it.
- `giveWeapon(name, index)` picks `gunModel`…`gunModel16`/`worldModel…16`; the
  server falls back to 0 for a null slot but never bounds-checks 16–255: validate in GSC.
- Materials: the stock model layout (3 textures, 2 constants) has pointer slots
  `0x00,0x04,0x34,0x40,0x48,0x4C,0x54,0x58,0x60,0x64,0x78` (colour 0x48, spec 0x60,
  envMapParms floats at 0x68; colorTint at 0x7C is unused by lit models; sampler
  bytes at 0x44/0x50/0x5C); 2D icon materials
  `0x00,0x04,0x34,0x3C,0x40,0x48`. Other layouts differ; read counts at 0x30/0x32.
  Clone by rebuilding the string pool.
- xmodel strings are sequential: rename materials/surfaces by `name\0` replacement
  with an exact expected count. A renamed LOD0 needs a copied xmodelparts file.
- xmodelsurfs v25: vertex = normal, colour, uv@16, binormal, tangent; weighted
  surfaces then u8 weight count, u16 bone, position, 4 bytes per extra weight;
  rigid surfaces are 60 bytes. Positions are bind-pose model space; head surfaces
  are in the head model's root frame.
- The stock MP Desert Eagle has no normal map (`l_sm_r0c0s0`, identity normal);
  `weapon_desert_eagle_nml` exists unused. PC normal maps store Y in RGB, X in alpha.
- Stock weapon textures are not no-picmip: lower texture settings show half or
  quarter resolution. Thin neon lines must survive mip 1–2.
- Mirrored UVs: Deagle grip/slide/barrel and the body's back are shared by both
  sides. Use symmetric emblems on guns; remap UVs for one-sided marks.
- Magnification: judge texel size by what the first-person camera sees, not by
  UV density alone. The RPG tube must be painted from 3D (`TubeStripes`); a detail
  map is the converter-route alternative for fine grain.
- DXT1 turns near-black greys green; snap with `dxt1_neutral`. Glossy black needs
  a strong spec map plus higher envMapParms, not a new model; its look depends on the
  map's reflection probes.
- Phong materials have no emissive slot; painted neon is lit like paint. True glow
  needs an extra surface with an unlit additive material. Do not rely on bloom.
- Specular alpha (gloss) sets both the sun highlight size and the reflection blur;
  envMapParms (min, max ×4, exponent) is a Fresnel ramp over (1 − |N·V|).
- Converter: image options are per image (conflicts delete other entries' outputs);
  GDT paths need doubled backslashes; read logs, exit code 0 means nothing.
- Others usually see the world model at LOD1/LOD2 (186/42 triangles for the Deagle).
- Skin tones: keep them with per-texture `skin_mask` thresholds (wrists vs tan cloth).
- The MP head model also carries the third-person hands (root `j_spine4`).

## Shop rules

- Keys are permanent (ownership). Removed items are marked unavailable at startup.
- Standard items (`pistol.default`, `rpg.default`, `model.default`) are owned by all;
  equipping one deletes the slot's `shopEquipped` row.
- Preview: 7 s, movement allowed, no teleport, no cooldown, preview weapon gets the
  replaced weapon's ammo, saving blocked. Message via `iPrintLn`.

## Keep source and evidence current

Commit generated runtime assets with their recipe and required source notices.
Record third-party model/texture provenance and licence before use (custom-models.md).
Follow the repository release-note trigger; an ordinary skin edit does not itself
require a version bump. Keep installation receipts and observed hashes private.
Report build, deployment and actual client verification separately. Publish only
when authorized by the user.
