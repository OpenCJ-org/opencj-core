# The OpenCJ Desert Eagle and RPG

`weapons.gsc` gives every CoD4 player `deserteagle_mp` as the spawn loadout
and `rpg_mp` in action slot 4 (or their shop skins, which are full clones with
only model names changed). Both are refilled with `giveMaxAmmo`. Damage
between players is ignored, so the weapons matter for movement, timing,
feedback and looks, not for combat.

## Values that matter for CoDJumper

| Key | DE | RPG | Why it matters |
| --- | --- | --- | --- |
| moveSpeedScale | 1 | 1 | Equal, so carrying either weapon gives the same movement. Changing one breaks parity between the two and every recorded run |
| adsMoveSpeedScale | 2 | 1 | pmove uses it instead of `moveSpeedScale` in ADS. Its practical effect on CJ speed with the pistol is unverified; test before relying on or changing it |
| sprintDurationScale | 1 | 1000 | Sprint time multiplier; with the RPG out, sprint effectively never runs out |
| fireTime | 0.05 | 0.33 | Shot cadence. For the RPG it is the minimum gap between rockets when it stays loaded (`rpgsustain`) |
| fireType | Single Shot | absent (Full Auto) | With `rpgsustain`, holding fire can repeat rockets every `fireTime` (verify in game before documenting as a technique) |
| clipSize / maxAmmo / startAmmo | 7 / 42 / 21 | 1 / 1000 / 1000 | One rocket per clip; scripts refill on every shot |
| reloadTime, reloadAddTime | 1.96, 1.429 | 1, 0.2 | RPG ammo is added 0.2 s into its 1 s reload; `slowreload` changes reload speed through `perk_weapReloadMultiplier`, not the file |
| raiseTime, dropTime, quickRaiseTime, quickDropTime, firstRaiseTime | 0.55, 0.449, 0.25, 0.25, 0.25 | 0.73, 0.467, 0.75, 0.25, 0.73 | Switch timing between pistol and RPG (`rpgputaway`/`rpgswitch`, load with RPG) |
| adsFire | 0 | 1 | Firing the RPG from the hip enters ADS first |
| adsTransInTime | 0.15 | 0.5 | ADS entry time; relevant because the RPG must be in ADS to fire |
| projectileSpeed, projectileSpeedUp | - | 1500, 500 | Rocket flight speed; fixes how quickly a rocket fired at a surface explodes |
| projectileLifetime | - | 5 | Rockets that hit nothing disappear after 5 s |
| projImpactExplode | - | 1 | Explodes on contact |
| explosionRadius | - | 300 | Radius of the explosion |
| explosionInnerDamage / OuterDamage, damage | 0 / 0, 50 | 0 / 0, 0 | No damage; the engine still runs the damage callback with at least 1 |
| destabilizeDistance | - | 60000 | Rockets fly straight |
| hipViewKick*, adsViewKick* | 60-80 | 100-150 hip, 20-95 ADS | Camera jolt on firing |

Everything in the view-model placement, sway, bob, idle, sounds, effects and
icons groups is presentation only.

## The RPG at run time

1. The engine fires the rocket and calls `CodeCallback_RPGFired`;
   `events/rpgfired.gsc` hides it from everyone but the shooter, starts the
   run, records timing, and calls `weapons::onRPGFired` (refill,
   `rpgputaway`, `rpgsustain`), statistics, AFK and tutorial handlers.
2. On impact the projectile explodes with `explosionRadius 300` and zero
   damage. `events/playerdamage.gsc` returns for RPG weapons before
   `finishPlayerDamage`, which is where the stock engine applies knockback
   (scaled from damage, capped at 60, times `g_knockback / 250`).
3. Where the RPG push itself is applied was not traced by static reading of
   the engine and scripts. Find it, or measure it in game, before claiming
   that `explosionRadius` or `projectileSpeed` change push strength.
4. `server-ext/opencj_autofps.cpp` treats an airborne upward gain of at least
   50 units/s within 500 ms of an RPG shot as an RPG push.

## Levers for tutorial or practice variants

Tutorial runs never count for rankings (see
`docs/reference/gameplay/tutorial-mode.md`), but R14 still applies: a variant
must not leak into competitive runs through saves, loads, mode switches or
restored runs, and the player must leave tutorial mode with the normal weapon.

- **Keep physics identical by default.** Learning only transfers if timing,
  speed and rocket flight match the real weapon. Change shared values only as
  an explicit, labelled assist.
- **Presentation-only aids** (same physics, new weapon file or model index):
  rocket light colour (`projectileRed/Green/Blue`), a trail (`projTrailEffect`)
  or a larger explosion effect (`projExplosionEffect`) to show the path and
  where it burst; a distinct sound when the raise finishes
  (`raiseSoundPlayer`, `notetrackSoundMap`); a training reticle
  (`reticleCenter`, sizes); a training skin through a model index, which
  costs no weapon slot.
- **Assists that change physics** (tutorial only, labelled, reviewed under
  R14): shorter `raiseTime`/`quickRaiseTime`, lower `fireTime`, slower
  `projectileSpeed`, larger `explosionRadius` if it proves to affect the push.
- **Runtime levers without a weapon file**: `setMoveSpeedScale`,
  `SetSpreadOverride`, perks and `perk_*` client cvars, HUD hints from
  scripts, and the RPG fired callback for feedback.
- **Costs**: each new weapon file uses a scarce weapon definition slot,
  grows mod.ff and needs a client release; every name check (`isRPG`,
  loadout, demo and preview code) must know it. A model index is free in
  slots but can only change models.
