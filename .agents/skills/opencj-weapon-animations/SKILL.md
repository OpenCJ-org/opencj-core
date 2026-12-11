---
name: opencj-weapon-animations
description: Change, explain or debug how OpenCJ weapons move on screen in first person - view model animations (xanim) for fire, reload, raise, drop and ADS, how reload and other timings stretch or squeeze them, camera motion baked into animations (tag_camera) that moves the player's view, weapon sway and idle wobble, and derived copies of stock animations built with the Mod Tools. Use for view jolts, shaking, sway or animation speed complaints and before making or changing an animation. Also use opencj-weapon-files for weapon keys and opencj-coding-guidelines for code.
---

# OpenCJ weapon animations

Read `opencj-coding-guidelines`, the current core instructions and, for the
weapon keys involved, `opencj-weapon-files`. Build and deployment rules come
from `docs/operations/client-assets.md` and the installation's private operator
notes. Everything here is client presentation unless a section says otherwise.

## References in this skill

- [xanim-format.md](references/xanim-format.md): what is known about the raw
  xanim files in the Mod Tools, how bone tracks bind by name, and the safe way
  to derive a copy.

## Where things are

- Stock view model animations: the Mod Tools `raw/xanim/<name>` (binary, no
  export source). The weapon file names them in its `*Anim` keys
  (`reloadAnim`, `fireAnim`, `raiseAnim`, `adsUpAnim` ...).
- OpenCJ animations: `client-mod/cod4/xanim/`, linked into `mod.ff` because
  `makeMod.py` copies that folder (`FASTFILE_FOLDERS`) and a weapon file names
  the animation; no `mod.csv` line is needed. They are Activision-derived New
  Game Materials: list each one in `client-mod/NOTICE-ACTIVISION.md`.
- Generators: `client-mod/source/build_*_animation.py`, run against the stock
  file from the user's Mod Tools; commit both the script and its output.
- Weapon files: `client-mod/cod4/weapons/mp/` (`deserteagle_mp`, `rpg_mp` and
  the Beta clones). `client-mod/source/build_beta_skins.py` writes the Desert
  Eagle files and clones the RPG, so lasting key changes go in that generator too.

## Timing scales the animation

The client plays an animation over the duration of its weapon state, so a
shorter state means a faster animation; there is no separate playback speed.

- Reload time is `reloadTime` times `perk_weapReloadMultiplier`, because every
  player spawns with `specialty_fastreload` (`events/spawnplayer.gsc`). The
  server's dvar decides when the weapon can fire again; `weapons.gsc` sets it
  and sends the same value to clients so their prediction matches. A client
  value that differs (for example `!slowreload`, which sends 1) only changes
  that player's animation and prediction.
- OpenCJ uses 0.25, so the RPG's 1 s reload plays 4 times faster than stock.
  Any small motion in a stock animation becomes four times as sharp.
- During a reload the player stays in ADS while the remaining reload time is at
  most `adsReloadTransTime` (bg `PM_UpdateAimDownSightLerp`, state 7). With
  OpenCJ's short reloads that is always true, so reloads never drop ADS.
  `rechamberWhileAds` applies to rechambering (state 6), not to reloads.

## Camera motion inside animations

A view model animation can animate `tag_camera`; the client applies that bone
to the player's view, so the screen moves with the animation. The stock
`viewmodel_rpg_reload` does this. At stock speed it is a mild sway; at OpenCJ's
reload speed players saw it as a view jolt.

- No dvar scales it: the stock client has no camera-animation scale, only
  `player_sprintCameraBob` for sprinting.
- Fix by deriving the animation without that track:
  `client-mod/source/build_rpg_reload_animation.py` renames the `tag_camera`
  bone name to `tag_unused` (same length, so no other byte moves). The view
  model has no such bone, so the client ignores the track while the arms,
  launcher and rocket keep their stock motion. Both RPG weapon files use
  `viewmodel_rpg_reload_nocamera`.
- Check other animations the same way before speeding up a weapon state: list
  the bone names (see the reference) and look for `tag_camera`.

## Sway and idle wobble

These are weapon file keys, not animations, but they move the view model the
same way and players report them together.

- Turning sway: `swayPitchScale`, `swayYawScale`, `swayHorizScale`,
  `swayVertScale` and the `adsSway*` versions. `swayMaxAngle` and
  `swayLerpSpeed` only bound and smooth it.
- Idle wobble: `hipIdleAmount` and `adsIdleAmount` with their `*IdleSpeed`.
  The RPG's speed was already 0, so only the Desert Eagle wobbled visibly.
- OpenCJ sets all eight sway scales and both idle amounts to 0 in every weapon
  file; `build_beta_skins.py` applies the same list (`WEAPON_SWAY_KEYS`).

## Workflow for a change

1. Say what the player sees and when (start of reload, rocket insert, view or
   gun only). Ask the player when you cannot observe it; a view jolt and a gun
   jerk have different causes.
2. Rule out prediction first: compare the server's and the client's value of
   any timing dvar (`perk_weapReloadMultiplier`), since a mismatch makes the
   client correct itself every snapshot.
3. Identify the animation from the weapon file and inspect its bone names.
4. Change the weapon key or write a generator for a derived animation. Keep
   stock names untouched; derived files get a descriptive new name.
5. Build as in `docs/operations/client-assets.md`. The server reads weapon files
   from `mod.ff`, the client from the loose copies in `z_opencj.iwd`, so install
   both from the same build (see `opencj-weapon-files`). Compare the
   compiled weapons and animations with Unlinker
   (`--include-assets weapon,xanim`) against the running build: only the
   intended keys and animations may differ.
6. Install `mod.ff` and `z_opencj.iwd` on the development server and client,
   restart (a fastfile change needs a full restart) and let the player judge the
   motion in game. The client's IWD is locked while the game has the mod
   loaded; ask the player to unload the mod (or quit) before replacing it.
