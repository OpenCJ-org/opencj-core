---
name: opencj-weapon-skins
description: Create, update or debug OpenCJ weapon and player skins, shop entries and icons, from visual design through build and in-game verification. Also use opencj-coding-guidelines.
---

# OpenCJ weapon and player skins

Read `opencj-coding-guidelines` and the current core instructions first. Source,
build-tool locations and deployment rules come from the selected installation's
private operator notes. Keep source authoritative; Windows asset staging is a
build dependency, not another source checkout.

## Read the maintained source

- Generator: `client-mod/source/build_beta_skins.py`; asset provenance and mesh
  findings: `client-mod/assets/beta-skins/README.md`. Read both before changes.
- Shop: `server-gsc/opencj/shop.gsc`; player models: `playermodels.gsc`; weapon
  registries: `weapons.gsc` in the same directory.
- Build/deploy: `docs/operations/client-assets.md` and the installation's private
  client-asset runbook. Apply the client-resource review before expanding packs.
- Stock game IWDs, Mod Tools raw assets and extracted models are external inputs.
  Keep working copies and evidence private; preserve their provenance and notices.

## Workflow

1. Render proposals on the real mesh using the generator's `render_model` and
   inspect both sides. World meshes include `weapon_desert_eagle_lod01` and
   `weapon_rpg7_lod01`; view meshes include `viewmodel_desert_eagle1` and
   `viewmodel_rpg71`. Explain what an offline preview does and does not prove.
2. Use the generator's current arguments and configured input paths. Its Pillow
   environment is an installation dependency, not a committed virtualenv. Review
   generated textures, icons and mesh previews before building.
3. Stage the intended client inputs in the existing Windows Mod Tools installation.
   Follow the maintained builder/runbook, preserve custom files, inspect diagnostics
   and require fresh successful outputs. Preserve unrelated package entries;
   resolve any installation-only assets from the private manifest before replacing
   an IWD. Do not silently drop them or invent a canonical stock source.
4. Build a matching script/asset release and retain rollback copies. Use authoritative
   console status for the maintenance player check, capture the active map and
   apply the operator's restart rule. Restore that map afterward. Public UDP status
   alone does not prove the server is empty.
5. Verify actual runtime links, hashes, shop catalogue and startup diagnostics.
   Coordinate shared runtime resources when necessary; do not assume a source
   checkout is the deployed script tree.
6. Install matching client files with same-volume staging and replacement. Preserve
   a consistent old set if one replacement fails. If files are locked, arrange a
   reload with the player; never terminate their game to deploy.
7. Inspect game-only screenshots or the user's captured result before claiming
   the appearance is correct. Follow the current capture runbook and preserve
   the player's settings and session.

## Hard-won facts

- Weapon files over 0x27FF bytes are rejected by linker and server: drop empty keys.
  Drop `fireRumble`/`meleeImpactRumble` (Mod Tools lacks the .rmb graphs).
- New weapons load only from `mod.ff` (`weapon,mp/<name>` in `mod.csv`), not loose IWD.
  Overriding stock names (rpg_mp, deserteagle_mp) also needs the mod.csv line so
  clients get it. `isHandModelOverridable 1` lets `setViewModel` hands apply.
- The builder must copy Mod Tools `raw/physic` (RPG projectile presets).
- `weapons::onInit` resets registries, so `shop::onInit` runs after it.
- Materials: model phong pointer slots `0x00,0x04,0x34,0x40,0x48,0x4C,0x54,0x58,0x60,0x64,0x78`
  (colour 0x48, spec 0x60, envMapParms floats at 0x68); 2D icon materials
  `0x00,0x04,0x34,0x3C,0x40,0x48`. Clone by rebuilding the string pool.
- xmodel strings are sequential: rename materials/surfaces by `name\0` replacement
  with an exact expected count. A renamed LOD0 needs a copied xmodelparts file.
- xmodelsurfs v25: vertex = normal, colour, uv@16, binormal, tangent; weighted
  surfaces then u8 weight count, u16 bone, position, 4 bytes per extra weight;
  rigid surfaces are 60 bytes. Head surfaces are in the neck bone frame.
- Mirrored UVs: Deagle grip/slide/barrel and the body's back are shared by both
  sides. Use symmetric emblems on guns; remap UVs for one-sided marks.
- Magnification: judge texel size by what the first-person camera sees, not by
  UV density alone. The RPG tube must be painted from 3D (`TubeStripes`).
- DXT1 turns near-black greys green; snap with `dxt1_neutral`. Glossy black needs
  a strong spec map plus higher envMapParms, not a new model.
- Skin tones: keep them with per-texture `skin_mask` thresholds (wrists vs tan cloth).

## Shop rules

- Keys are permanent (ownership). Removed items are marked unavailable at startup.
- Standard items (`pistol.default`, `rpg.default`, `model.default`) are owned by all;
  equipping one deletes the slot's `shopEquipped` row.
- Preview: 7 s, movement allowed, no teleport, no cooldown, preview weapon gets the
  replaced weapon's ammo, saving blocked. Message via `iPrintLn`.

## Keep source and evidence current

Commit generated runtime assets with their recipe and required source notices.
Follow the repository release-note trigger; an ordinary skin edit does not itself
require a version bump. Keep installation receipts and observed hashes private.
Report build, deployment and actual client verification separately. Publish only
when authorized by the user.