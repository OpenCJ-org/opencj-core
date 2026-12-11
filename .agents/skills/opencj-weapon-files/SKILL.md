---
name: opencj-weapon-files
description: Read, explain, change or review CoD4 (IW3) weapon files (weapons/mp/<name>, WEAPONFILE key/value format) for OpenCJ, including what every key does, value types, allowed ranges and defaults, which keys the engine ignores, how values reach the server and client, the Desert Eagle and RPG settings, and weapon-based ideas for tutorial or practice modes. Also use opencj-coding-guidelines.
---

# OpenCJ weapon files

A weapon file is one line of `WEAPONFILE\key\value\key\value…`. The linker
compiles it into a `WeaponDef` inside mod.ff; the server and every client load
that same compiled definition. Read this skill before explaining or changing
any key, and read the reference that matches the task.

Read `opencj-coding-guidelines` and the current core instructions first.
Weapon files are client assets: follow the client asset and client resource
review rules. Gameplay changes are subject to R14. Visual skins, models,
icons and their budgets belong to `opencj-weapon-skins`; do not duplicate them here.

## References

- [references/fields.md](references/fields.md): every key the IW3 engine
  parses, grouped by purpose, with value type, editor range/default, meaning
  and the OpenCJ Desert Eagle and RPG values.
- [references/opencj-weapons.md](references/opencj-weapons.md): what the two
  OpenCJ weapons actually do, which values matter for CoDJumper movement, the
  RPG flow through scripts, and levers for tutorial or practice variants.

## Source map

- Weapon files: `client-mod/cod4/weapons/mp/` (`deserteagle_mp`, `rpg_mp`, and
  the Beta skin clones `deagle_beta_glitch_mp`, `rpg_beta_glitch_mp`). They are
  linked by `weapon,mp/<name>` lines in `client-mod/cod4/mod.csv`.
- Loadout and RPG behaviour: `server-gsc/opencj/weapons.gsc`,
  `server-gsc/opencj/events/rpgfired.gsc`, `server-gsc/opencj/events/playerdamage.gsc`.
- Engine: `cod4x-server/src/xassets/weapondef.h` (struct and offsets),
  `cod4x-server/src/asmsource/_bg_weapons_load_obj.asm` (field table, enum
  strings, load checks), `_bg_pmove.asm` (movement reads).
- Mod Tools Asset Manager templates `deffiles/bulletweapon.gdf`,
  `projectileweapon.gdf`, `grenadeweapon.gdf`: editor ranges, defaults and
  tooltips. They are Activision files; quote facts, not their text.

## Format rules (verified)

- Keys are case-sensitive names from the engine table in fields.md. The loader
  looks each table key up in the string; keys not in the table are ignored
  silently. A key omitted from the file reads as empty: numbers 0, booleans
  off, assets none, strings empty. How an omitted enum resolves is
  unverified; state enums explicitly in new files.
- Ignored keys found in OpenCJ files: `isHandModelOverridable`,
  `adsZoomGunFov`, `projectileDLight`, `shellEjectEffect`,
  `lastShotEjectEffect`, `worldClipDropEffect`. They come from editor templates
  or other games and have no effect in CoD4. Do not use them to explain
  behaviour.
- Value types (engine field types):
  - `INT` and `FLOAT`: decimal text.
  - `MILLISECONDS`: written in **seconds** (`0.33`), stored as whole
    milliseconds (330).
  - `QBOOLEAN`: `0` or `1`.
  - Enum: one of the engine's strings, matched without regard to case
    (`rpg_mp` uses `none` where the engine lists `None`). Use the engine list
    in fields.md; the editor templates offer a shorter or different list.
  - Asset names: `XMODEL` (xmodel name), `MATERIAL`, `FX` (path under `fx/`
    without extension), `SOUND` (sound alias), `ANIM_NAME` (xanim). Empty means
    none. A missing asset fails the link or loads a default.
  - `hideTags`: up to 8 tag names, one per line. `notetrackSoundMap`: up to 16
    lines of `notetrack soundalias`. `bounceSound`: a base alias; the engine
    appends a surface suffix (`_default`, `_concrete`, …).
- Size: the loader rejects a file too long to parse (the skins skill measures
  the limit as 0x27FF bytes). Drop empty keys before adding new ones; the
  current files are 9287 (`deserteagle_mp`) and 8839 bytes (`rpg_mp`).
- Load checks in the engine: a projectile weapon needs `projectileSpeed` above
  0; destabilization settings must be non-negative and within 45 degrees;
  `enemyCrosshairRange` must be below 15000. A file that fails to load becomes
  `defaultweapon_mp`. The editor ranges in fields.md are Asset Manager limits,
  not engine checks: `maxAmmo 1000` and `sprintDurationScale 1000` exceed
  them and still load.

## Weapon files ship twice, and both copies matter

Every build puts the weapon files in `mod.ff` (the `weapon,mp/<name>` lines in
`mod.csv`) and as loose files in `z_opencj.iwd` (`weapons/`). They are not a
leftover: each side reads a different copy.

- The server reads `mod.ff`; it ignored skin weapon files that were only loose in
  the IWD.
- The client reads the loose IWD copy. Measured on dev, 2026-12-11, with
  `rpg_mp` and `deserteagle_mp`: a new `mod.ff` with an old IWD showed the old
  sway and reload animation; with the weapon files removed from the IWD the client
  fell back to the stock weapons (stock sway, and the stock RPG explosion effect,
  which OpenCJ's `rpg_mp` leaves empty), although `mod.ff` held OpenCJ's files.
  Whether new weapon names (the Beta skins) behave the same was not tested.

So a weapon change must ship `mod.ff` and `z_opencj.iwd` from the same build,
together, to the server and to clients. Installing only `mod.ff` leaves players
on the old weapon files while the server runs the new ones. Before installing,
check that the IWD's `weapons/mp/*` match the source files of the build. On the
development server and game, `dev-tools/scripts/dev_client_assets.py` installs
both files together.

## The RPG push is not in the weapon file

When any non-grenade projectile weapon fires, the server adds
`-speed * view direction` to the shooter's velocity (`Weapon_RocketLauncher_Fire`
calls OpenCJ's `Ext_ApplyRPGPush`). The speed is per player: 64 (stock) by
default, 85 in tutorial runs, set from script with `setRPGPushSpeed`. No weapon
key, dvar or explosion setting changes it, and the explosion adds no push in
OpenCJ. Read opencj-weapons.md before designing push changes.

## Where values take effect

- Shared movement and weapon-state code (pmove) runs on the server and is
  predicted by the client from the same mod.ff. Timing, speed scales, ammo,
  fire type and ADS keys must therefore be identical on both sides; changing a
  weapon file needs a client mod build and release, never a server-only edit.
- CoD4X has no script call that edits a `WeaponDef` at runtime. The
  `setWeapon*`/`getWeapon*` functions in `libcod` are for the CoD2 engine only.
  Per-player differences come from separate weapon files, model indices
  (`giveWeapon(name, index)`) or player state: `setMoveSpeedScale`,
  `SetSpreadOverride`, perks and `perk_*` client cvars, as `weapons.gsc` does
  for `slowreload` and `smallcrosshair`.
- A new weapon name costs a weapon definition slot. The pool is fixed (the
  engine excludes it from `r_xassetnum`) and maps already use most of the 128
  slots; prefer a model index for visual-only variants. Every name-based check
  (`openCJ\weapons::isRPG`, loadout lookup, demo and preview code) must know
  an added name.

## Animations and sway

For what the `*Anim` keys play, how reload and other timings speed them up,
camera motion inside animations and the sway and idle keys, use
`opencj-weapon-animations`.

## Workflow for a change

1. Read the current file on the canonical checkout and dump it as key=value
   lines (split on backslash after `WEAPONFILE`). Compare with the other
   OpenCJ weapon and, for skins, its clone; keep clones in step with gameplay
   keys.
2. Look up each key in fields.md. Decide whether it is visual, client-only
   feedback, or shared gameplay. Shared gameplay changes need the R14 review
   and must not make tutorial or practice results eligible.
3. Edit with a structure-aware script, not a text replacement that can match a
   value elsewhere. Keep the single-line format and remove empty keys first if
   the file grows.
4. Build mod.ff with the existing Mod Tools build following the shared build
   reference (`docs/operations/client-assets.md`), verify the weapon loads
   (no `defaultweapon_mp` fallback, no link warning), then test in game:
   firing rate, raise/drop timing, RPG push and HUD. Record unverified
   behaviour as unverified.
