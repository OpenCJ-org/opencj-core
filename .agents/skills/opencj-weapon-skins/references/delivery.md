# Delivering skins: model indices, shop wiring and client budgets

## Two ways to give a player a skin

**A. Separate weapon file per skin** (current Beta collection: `deagle_beta_glitch_mp`,
`rpg_beta_glitch_mp`). Each skin is a full clone of the stock weapon with only model
names changed. Costs one weapon definition per skin. Can also change `rocketModel`
and `projectileModel`. Every name-based check (`isRPG`, loadout lookup, demo and
preview code) must know the extra names.

**B. Model index on one weapon** (how stock CoD4 camos work). A weapon file holds
up to sixteen view/world model pairs: `gunModel`/`worldModel` (index 0) through
`gunModel16`/`worldModel16` (index 15). `giveWeapon(name, index)` selects the pair;
the stock class script does `GiveWeapon(weapon, camo_num)`.

- The index is stored per weapon in `playerState.weaponmodels[]` and sent to
  other clients as the 4-bit `weaponModel` entity field, so first and third
  person both show it.
- The server uses the index only when it is at most 255 **and** that `gunXModel`
  slot is non-null; otherwise it silently uses 0. It never checks the index against
  the 16-slot array, so GSC must validate 0–15 itself before calling.
- `getWeaponModel(weapon, index)` returns the model name for checks.
- Costs no weapon definition: the same `deserteagle_mp`/`rpg_mp` name keeps every
  name-based gameplay check unchanged.
- Limits: sixteen pairs per weapon; one `rocketModel`, `projectileModel` and hands
  per weapon, so all RPG skins share the rocket. Changing the skin of a weapon the
  player already carries needs a take/give cycle (*unverified*: confirm ammo,
  current-weapon and action-slot restoration in game).
- Each added name grows the weapon file; keep it under 0x27FF bytes.
- Proven in practice: a community CJ mod ships twelve Desert Eagle
  skins in one weapon file (`gunModel2`–`12` with matching `worldModel2`–`12`).

Settings that belong to the **weapon**, shared by every model index:

| Weapon key | Visual effect |
| --- | --- |
| `hideTags` | hides mesh parts weighted to the named bones |
| `standMove*`, `standRot*`, `duckedOfs*`, `proneOfs*`, sway/bob keys | where the view model sits and how it moves |
| `adsZoomFov` | ADS FOV |
| `viewFlashEffect`, `worldFlashEffect`, shell-eject effects | muzzle flash and shells (FX assets) |
| `projTrailEffect`, `projIgnitionEffect`, `projExplosionEffect` | RPG rocket effects |
| `projectileRed/Green/Blue` | the rocket's dynamic light colour |
| `rocketModel`, `projectileModel`, `handModel` | one each per weapon |
| `hudIcon`, `killIcon`, `dpadIcon`, `ammoCounterIcon` (+ ratios) | HUD icons |

A skin that needs its own flash colour, rocket trail or rocket must use a separate
weapon file (approach A).

Prefer **B** for new skins. Weapon definitions cannot be enlarged with `r_xassetnum`
(the engine excludes the weapon pool), and installed maps can already use most of
the 128 weapon slots. Moving existing skins from A to B is a gameplay-script change
with ownership/equipment data implications; plan it as its own task.

## What every skin costs on the client

Everything linked into mod.ff is resident from map load, whether or not anyone owns
or equips the skin. Per weapon skin:

| Pool (client default) | Cost per skin | Notes |
| --- | --- | --- |
| Models (1,000) | 2 (view + world); RPG with own rocket/projectile 4 | expandable with `r_xassetnum xmodel=N` only if the client allocates it |
| Materials (2,048, not expandable) | 1–2 | world and view usually share one |
| Images (2,400) | 2–4 | colour, specular, optional normal/detail, icon |
| Weapons (128, not expandable) | 0 with model indices, 1 per separate weapon file | |
| Technique sets (1,024) | 0 if stock techsets | a new combination (e.g. `l_sm_r0c0d0n0s0`) adds one |

Player models add body, head and view-hands models (3) plus their materials and
images. Read `docs/reference/client-resource-budgets.md` and the installation's
private `dev-tools/local/client-resource-budget/current.md` before adding skins;
models and weapons have been in the critical band on some installed maps. Report
critical pressure to the user per the client-resource rule.

Share images where possible: world and view models share one material, and a skin
family can reuse one colour map with different specular maps and `envMapParms`.
A colour variant needs its own colour map: lit models ignore `colorTint`.

## Shop wiring (current code)

- `server-gsc/opencj/shop.gsc` registers items (`_addItem(key, category, name,
  icon material, slot, resource, price)`); `resource(slot)` returns the equipped
  item's resource or `default`.
- `weapons.gsc` maps resources to weapon names (`_registerLoadout`,
  `_registerRPG`), precaches them and gives them in `_giveWeapons`. A model-index
  design would map the resource to an index and pass it to `giveWeapon`.
- `playermodels.gsc` registers body, view hands and head attachments per resource.
- Icons are 2D materials precached by the shop; keep them named
  `opencj_shop_<slot>_<collection>_<slug>`.
- Ownership keys are permanent. Never reuse a removed key for a different item.

## Build and deployment checklist

The shared build reference, `docs/operations/client-assets.md`, covers what
goes into `mod.ff` and the IWD, staging, backups, linker output and compiled
inspection. This checklist adds the skin-specific steps.

1. Generate or convert assets; inspect textures at full size and at mip 1–2.
2. Render offline previews on the real mesh (`render_model`) from both sides and
   from the first-person direction; state what offline renders cannot show
   (lighting, reflections, picmip, FOV).
3. Stage into the Windows Mod Tools build, add `mod.csv` lines for new weapon files,
   xmodels, materials and images as the builder requires, and preserve
   installation-only package entries.
4. Inspect the compiled fastfile and IWD: every referenced model, material and
   image must be present; stock images must not be repackaged.
5. Deploy matching mod.ff, IWD and scripts together; fully restart the server so the
   advertised fastfile checksum changes; follow the player/map guard. On a server
   installed with `opencj.sh`, `sudo opencj client-mod install` does the install,
   restart and check.
6. Verify in game with the user's own capture: stock map with reflection probes,
   a typical custom CJ map, first and third person, low texture setting.
