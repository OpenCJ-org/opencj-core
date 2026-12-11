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
| sprintDurationScale | 1 | 1000 | Sprint time multiplier, capped by the engine at 16.383 s; it cannot make sprint unlimited. The engine itself keeps every player's sprint full (opencj_onClientThink), so this value no longer matters |
| fireTime | 0.05 | 0.33 | Shot cadence; the RPG reloads after every shot anyway |
| fireType | Single Shot | absent | No visible effect on the RPG: with a one-rocket clip it reloads after every shot, also with `rpgsustain` (confirmed by players) |
| clipSize / maxAmmo / startAmmo | 7 / 42 / 21 | 1 / 1000 / 1000 | One rocket per clip; scripts refill reserve on every shot |
| reloadTime, reloadAddTime | 1.96, 1.429 | 1, 0.2 | Scaled by `perk_weapReloadMultiplier`, because players spawn with `specialty_fastreload`. `weapons.gsc` sets the server value (engine default 0.5) to 0.25, so the RPG reloads in 0.25 s and gets its rocket 0.05 s in. The server's value decides the timing; `slowreload` sets only the client's copy to 1, which slows the animation and prediction |
| reloadAnim | stock | viewmodel_rpg_reload_nocamera | The stock RPG reload animation moves `tag_camera`, which the client applies to the player's view; played 4x faster it jolts the view. `client-mod/source/build_rpg_reload_animation.py` writes a copy with that track renamed to an unused bone, so the view stays still and the arms keep their motion. Both RPG weapon files use it |
| raiseTime, dropTime, quickRaiseTime, quickDropTime, firstRaiseTime | 0.55, 0.449, 0.25, 0.25, 0.25 | 0.73, 0.467, 0.75, 0.25, 0.73 | Switch timing between pistol and RPG (`rpgputaway`/`rpgswitch`, load with RPG) |
| adsFire | 0 | 1 | Firing the RPG from the hip enters ADS first |
| adsTransInTime | 0.15 | 0.5 | ADS entry time; relevant because the RPG must be in ADS to fire |
| weaponType, weaponClass | bullet, pistol | projectile, rocketlauncher | A projectile weapon whose class is not `grenade` gets the fixed RPG push (below) |
| projectileSpeed, projectileSpeedUp | - | 1500, 500 | Rocket flight only; no effect on the push |
| projectileLifetime | - | 5 | Rockets that hit nothing disappear after 5 s |
| projImpactExplode | - | 1 | Explodes on contact |
| explosionRadius | - | 300 | Radius of the explosion; no effect on the push |
| explosionInnerDamage / OuterDamage, damage | 0 / 0, 50 | 0 / 0, 0 | No damage; the engine still runs the damage callback with at least 1 |
| destabilizeDistance | - | 60000 | Rockets fly straight |
| hipViewKick*, adsViewKick* | 60-80 | 100-150 hip, 20-95 ADS | Camera jolt on firing |

Everything in the view-model placement, sway, bob, idle, sounds, effects and
icons groups is presentation only. All four OpenCJ weapon files set the hip and
ADS sway scales and `hipIdleAmount`/`adsIdleAmount` to 0, so the view model does
not sway when turning or wobble at rest; `build_beta_skins.py` applies the same
keys (`WEAPON_SWAY_KEYS`) to the files it writes.

## Where the RPG push comes from (verified)

The push is recoil applied **when the rocket is fired**, not by the explosion.

- Server `FireWeapon` (`cod4x-server/src/asmsource/_g_weapon.asm`) sends every
  `weaponType projectile` weapon whose `weaponClass` is not `grenade` to
  `Weapon_RocketLauncher_Fire`. After `G_FireRocket` spawns the rocket, the
  stock engine added a fixed `-64 * forward` to the shooter's `ps.velocity`.
  OpenCJ replaces that block with a call to `Ext_ApplyRPGPush`
  (`cod4x-server/src/opencj_main.cpp`), which uses the shooter's own push
  speed. `forward` is the unit view direction from the weapon parameters,
  without the rocket's random spread.
- The per-player speed is set by `self setRPGPushSpeed(speed)` (0 to 1000
  units/s; other values return false and keep the current speed) and read by
  `self getRPGPushSpeed()`. It is 64 (stock) on connect. No weapon file key,
  dvar or `g_knockback` changes it. Straight down gives `+speed` upward; at
  pitch `p` the upward part is `speed * sin(p)`.
- Tutorial runs use 85, normal runs 64. `tutorial.gsc` `_setRunMode` sets the
  speed on every run mode change, so a normal run never fires with 85.
- It is server game code, not shared pmove, so clients do not predict it; it
  reaches the client in the next snapshot.
- The explosion adds nothing. `G_ExplodeMissile` → `G_RadiusDamage` →
  `G_Damage` → `G_DamageClient` contain no velocity change; the only stock
  knockback is in `finishPlayerDamage`, and `events/playerdamage.gsc` returns
  for RPG weapons before calling it. (With zero file damage the engine forces
  the damage to 1, so stock knockback would be negligible anyway.)
- Measured 2026-12-02 in an isolated `mp_killhouse` server with a test bot
  firing horizontally: velocity `(-64, 0, 0)` on the firing frame, then ground
  friction (-36, -8, 0). Identical with `g_knockback` 0, 1000 and 3000, and with
  the rocket exploding 40 units in front of the bot. Bots cannot be pitched down
  in that harness, so the vertical case rests on the code. The `tutorial-mode`
  catalogue group repeats the measurement for 64 and 85.

## The RPG at run time

1. `FireWeapon` fires the rocket, applies the push above, then calls
   `CodeCallback_RPGFired(rpg, name, angle, time)`. `events/rpgfired.gsc` hides
   the rocket from everyone but the shooter, starts the run, records timing,
   and calls `weapons::onRPGFired` (refill, `rpgputaway`, `rpgsustain`),
   statistics, AFK and tutorial handlers. Velocity read in this callback
   already includes the push.
2. On impact the projectile explodes with `explosionRadius 300` and zero
   damage; the damage callback ignores it (see above).
3. `server-ext/opencj_autofps.cpp` treats an airborne upward gain of at least
   50 units/s within 500 ms of an RPG shot as an RPG push.

## Changing the push strength

- **Weapon file**: impossible; the value is not read from the weapon.
- **Per-player speed** (implemented): `setRPGPushSpeed`, applied in the same
  place as the stock push. Any new mode that changes it must set it on every
  mode change, as `_setRunMode` does, and keep R14: competitive runs use 64.
- The `autofps` push detection (upward gain of at least 50 units/s) holds for
  any speed of at least 64 fired looking well down.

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
  R14): shorter `raiseTime`/`quickRaiseTime`, a stronger push (see above; not
  through the weapon file).
- **Runtime levers without a weapon file**: `setMoveSpeedScale`,
  `SetSpreadOverride`, perks and `perk_*` client cvars, HUD hints from
  scripts, and the RPG fired callback for feedback.
- **Costs**: each new weapon file uses a scarce weapon definition slot,
  grows mod.ff and needs a client release; every name check (`isRPG`,
  loadout, demo and preview code) must know it. A model index is free in
  slots but can only change models.
