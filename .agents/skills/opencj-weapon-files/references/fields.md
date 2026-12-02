# IW3 weapon file keys

Every key below is in the engine's field table (`_bg_weapons_load_obj.asm`,
identical to OpenAssetTools' IW3 `WeaponFields.h`). Any other key is ignored.

Columns:

- **Type**: engine field type. `ms` = written in seconds, stored in
  milliseconds. `bool` = 0/1. Asset types name an asset; empty means none.
- **Range (def)**: Mod Tools Asset Manager limits and default from the bullet,
  projectile or grenade template. They guide sensible values; the engine does
  not enforce them (see SKILL.md for real load checks). `-` = no editor limit.
- **DE / RPG**: current values in OpenCJ `deserteagle_mp` and `rpg_mp`.
  `·` = key absent (reads as 0/empty/first enum value).

Units: distances in world units (1 unit = 1 inch), angles in degrees, speeds
in units per second.

## Identity and classification

| Key | Type | Range (def) | Meaning | DE | RPG |
| --- | --- | --- | --- | --- | --- |
| displayName | string | - | Localized string alias shown on the HUD | WEAPON_DESERTEAGLE | WEAPON_RPG |
| AIOverlayDescription | string | - | Localized alias shown when aiming at a friendly (SP) | · | empty |
| modeName | string | - | Localized fire-mode text (selective fire) | · | empty |
| playerAnimType | enum | see list | Third-person animation set. Engine values: none, other, pistol, smg, autorifle, mg, sniper, rocketlauncher, explosive, grenade, turret, c4, m203, hold, briefcase | pistol | rocketlauncher |
| weaponType | enum | bullet | bullet, grenade, projectile, binoculars. Decides hitscan, thrown or fired projectile | bullet | projectile |
| weaponClass | enum | - | rifle, mg, smg, spread, pistol, grenade, rocketlauncher, turret, non-player, item. Used by scripts and HUD | pistol | rocketlauncher |
| inventoryType | enum | primary | primary, offhand, item, altmode. `item` weapons sit outside the primary slots (RPG in action slot 4) | primary | item |
| fireType | enum | - | Full Auto, Single Shot, 2-Round Burst, 3-Round Burst, 4-Round Burst: behaviour while fire is held | Single Shot | · (no effect: one-rocket clip reloads after every shot) |
| offhandClass | enum | None | None, Frag Grenade, Smoke Grenade, Flash Grenade: which offhand button throws it | None | · |
| penetrateType | enum | - | none, small, medium, large: bullet penetration through surfaces | medium | · |
| impactType | enum | - | none, bullet_small, bullet_large, bullet_ap, shotgun, grenade_bounce, grenade_explode, rocket_explode, projectile_dud: impact effect set (fx/iw_impacts) | bullet_large | bullet_large |
| stance | enum | - | stand, duck, prone: stance a mounted/turret weapon forces | stand | · |
| script | string | - | Unused script hook name | · | · |
| altWeapon | string | - | Weapon switched to by the alternate/selective-fire key (e.g. grenade launcher) | · | empty |
| rifleBullet | bool | 0-1 (1) | Rifle bullets pass through bodies and pick the highest-priority hit location along the path; pistol bullets stop at the first hit | 0 | · |
| armorPiercing | bool | 0-1 (0) | Damages armoured targets | 0 | · |
| silenced | bool | 0-1 (0) | Weapon counts as silenced (no radar ping in stock MP) | 0 | · |
| enhanced | bool | 0-1 (0) | Upgraded version of weapons sharing its ammo | 0 | · |
| blocksProne | bool | 0-1 (0) | Player cannot go prone with it | 0 | 0 |
| avoidDropCleanup | bool | 0-1 (0) | Dropped copies are not deleted to make room | 0 | 0 |
| useHintString, dropHintString | string | - | Use/drop hint text (localized alias) | · | · |

## Models and hide tags

| Key | Type | Range (def) | Meaning | DE | RPG |
| --- | --- | --- | --- | --- | --- |
| gunModel, gunModel2 … gunModel16 | xmodel | - | First-person view models; `giveWeapon(name, index)` picks one (index 0 = gunModel). An empty slot falls back to index 0 | viewmodel_desert_eagle | viewmodel_rpg7 |
| worldModel, worldModel2 … worldModel16 | xmodel | - | Third-person model paired with the same index | weapon_desert_eagle_silver | weapon_rpg7 |
| handModel | xmodel | - | View hands attached to the view model | viewmodel_base_viewhands | same |
| worldClipModel | xmodel | - | Magazine model dropped/shown in third person | · | empty |
| rocketModel | xmodel | - | Rocket attached to the view model while the clip is loaded | · | viewmodel_rpg7_rocket |
| knifeModel, worldKnifeModel | xmodel | - | Knife shown during melee (view/world) | viewmodel_knife, weapon_parabolic_knife | same |
| projectileModel | xmodel | - | Model of the fired projectile or thrown grenade | · | projectile_rpg7 |
| hideTags | tags | max 8 | Bone/tag names hidden on the model, one per line | · | · |

## View-model animations

All `ANIM_NAME` (xanim names). Timing comes from the matching `*Time` key; the
animation is scaled to that time.

| Key | Plays when | DE | RPG |
| --- | --- | --- | --- |
| idleAnim, emptyIdleAnim | idle with ammo / empty clip | viewmodel_desert_eagle_idle (both) | viewmodel_rpg_idle, viewmodel_rpg_idle_empty |
| fireAnim, lastShotAnim | firing / firing the last round | viewmodel_desert_eagle_fire | viewmodel_rpg_fire |
| holdFireAnim | grenade pull-back hold | · | · |
| detonateAnim | detonator press | · | · |
| rechamberAnim | bolt/pump between shots | · | · |
| meleeAnim, meleeChargeAnim | knife / lunge knife | viewmodel_M4m203_knife_melee_1/_2 | same |
| reloadAnim, reloadEmptyAnim | reload with rounds left / from empty | viewmodel_desert_eagle_reload, _reload_empty | viewmodel_rpg_reload, · |
| reloadStartAnim, reloadEndAnim | segmented (shell-by-shell) reload start/end | · | · |
| raiseAnim, dropAnim | switching to / away from the weapon | _pullout, _putaway | viewmodel_rpg_pullout, _putaway |
| firstRaiseAnim | first raise after spawn/pickup | _pullout | viewmodel_rpg_pullout |
| altRaiseAnim, altDropAnim | switching to/from the alt weapon | _pullout, _putaway | same as raise/drop |
| quickRaiseAnim, quickDropAnim | fast switch (e.g. after grenade, script switch) | _pullout, _putaway | same |
| emptyRaiseAnim, emptyDropAnim | raise/drop with an empty clip | _pullout, _putaway | same |
| sprintInAnim, sprintLoopAnim, sprintOutAnim | entering, holding, leaving sprint | _sprint_in/_loop/_out | viewmodel_rpg_sprint_* |
| nightVisionWearAnim, nightVisionRemoveAnim | night-vision goggles on/off | · | empty |
| adsFireAnim, adsLastShotAnim, adsRechamberAnim | fire/last shot/rechamber in ADS | _ADS_fire | viewmodel_rpg_fire |
| adsUpAnim, adsDownAnim | entering/leaving ADS | _ADS_up, _ADS_down | viewmodel_rpg_ads_up, _ads_down |

## Timers (state lengths)

All `ms` (seconds in the file). Editor range 0-10 s unless noted. These are
shared gameplay: they decide when the weapon can act.

| Key | Range (def) | Meaning | DE | RPG |
| --- | --- | --- | --- | --- |
| fireTime | 0-10 (0.1) | Time per shot. 0.05 is the practical floor (1200 rpm) | 0.05 | 0.33 |
| fireDelay | 0-10 (0.1) | Delay from pressing fire to the shot | 0 | 0 |
| rechamberTime | 0-10 (0.1) | Rechamber state length (bolt/pump weapons) | 0.1 | · |
| rechamberBoltTime | 0-10 (0) | Point in rechamber when the bolt sound/shell happens | 0 | · |
| holdFireTime | 0-10 (0.1) | Grenade pull-back length | 0 | · |
| detonateTime, detonateDelay | 0-10 (0.2, 0.1) | Detonate animation length / delay before detonation | 0 | · |
| meleeTime, meleeDelay | 0-10 (0.7, 0.25) | Melee cycle length / delay to the hit | 0.8, 0.129 | 0.8, 0.13 |
| meleeChargeTime, meleeChargeDelay | 0-10 (0) | Same for the lunge melee | 1.159, 0.159 | 1.16, 0.16 |
| reloadTime | 0-10 (2) | Reload with rounds left | 1.96 | 1 |
| reloadEmptyTime | 0-10 (2) | Reload from empty | 2.099 | · |
| reloadAddTime | 0-10 (0) | Point in the reload when ammo is added (reload can be cancelled after it) | 1.429 | 0.2 |
| reloadShowRocketTime | 0-10 (0) | Point in the reload when `rocketModel` reappears | 0 | 0.1 |
| reloadStartTime, reloadStartAddTime, reloadEndTime | 0-10 (0) | Segmented reload start/its ammo point/end | 0 | · |
| raiseTime, dropTime | 0-10 (0.5) | Switch to / away from the weapon | 0.55, 0.449 | 0.73, 0.467 |
| firstRaiseTime | 0-10 (0.5) | First raise | 0.25 | 0.73 |
| quickRaiseTime, quickDropTime | 0-10 (0.5) | Quick switch | 0.25, 0.25 | 0.75, 0.25 |
| emptyRaiseTime, emptyDropTime | 0-10 (0.5) | Raise/drop with an empty clip | 0.25, 0.449 | 0.73, 0.467 |
| altRaiseTime, altDropTime | 0-10 (0.5) | To/from the alt weapon | 0, 0 | 0.733, 0.467 |
| sprintInTime, sprintLoopTime, sprintOutTime | 0-10 (0.5) | Sprint transitions and loop length | 0.3, 0.699, 0.3 | 0.3, 1, 0.3 |
| adsTransInTime, adsTransOutTime | 0-10 (0.3, 0.6) | Hip to ADS and back | 0.15, 0.15 | 0.5, 0.5 |
| adsReloadTransTime | 0-5 (0.6) | Time after a reload starts before ADS can be re-entered | 0.6 | 0.6 |
| nightVisionWearTime, nightVisionRemoveTime | 0-10 (0.5) | Goggle animations | 0 | 0 |
| nightVisionWearTimeFadeOutEnd, nightVisionWearTimePowerUp, nightVisionRemoveTimePowerDown, nightVisionRemoveTimeFadeInStart | 0-10 (0) | Points in those animations for screen fades | 0 | 0 |
| fuseTime | 0-100 (4) | Grenade fuse from throw | 0 | · |
| aifuseTime | - | Fuse for AI throws (SP) | 0 | · |

## Ammunition and reload rules

| Key | Type | Range (def) | Meaning | DE | RPG |
| --- | --- | --- | --- | --- | --- |
| clipSize | int | 0-999 (10) | Rounds per clip | 7 | 1 |
| maxAmmo | int | 0-999 (100) | Reserve ammo cap | 42 | 1000 |
| startAmmo | int | 0-1000 (0) | Ammo given with the weapon (one clip is loaded from it) | 21 | 1000 |
| ammoName | string | - | Reserve pool name; weapons with the same name share reserve | .357 magnum | rpg |
| clipName | string | - | Clip pool name; shared by selective-fire pairs | deserteagle_mp | rpg_mp |
| sharedAmmoCapName, sharedAmmoCap | string, int | 0-999 | Cap shared by all weapons with the same cap name | ·, 0 | · |
| shotCount | int | 1-20 (1) | Pellets per shot (shotguns) | 1 | · |
| clipOnly | bool | 0-1 | No reserve: the weapon is its clip | 0 | 0 |
| noPartialReload | bool | 0-1 | Reload only when `reloadAmmoAdd` (or a whole clip) fits | 0 | 0 |
| segmentedReload | bool | 0-1 | Reload in segments (shotguns, Enfield) | 0 | · |
| reloadAmmoAdd, reloadStartAdd | int | 0-999 | Rounds added per segment / on the first segment | 0, 0 | 1, · |
| dropAmmoMin, dropAmmoMax | int | 0-999 | Ammo in a dropped copy | 1, 7 | 1, 2 |
| lowAmmoWarningThreshold | float | 0-1 (0.33) | Clip fraction for the low-ammo warning | 0.33 | 0.33 |
| cancelAutoHolsterWhenEmpty | bool | 0-1 | Do not auto-switch away when empty | 0 | 0 |
| suppressAmmoReserveDisplay | bool | 0-1 | Hide the reserve count | 0 | 0 |
| noAdsWhenMagEmpty | bool | 0-1 | No ADS with an empty clip | 0 | 0 |
| requireLockonToFire | bool | 0-1 | Cannot fire until script grants lock-on | 0 | 0 |

## Damage (bullets and melee)

| Key | Type | Range (def) | Meaning | DE | RPG |
| --- | --- | --- | --- | --- | --- |
| damage | int | 0-1000 (30) | Damage per bullet up to `maxDamageRange` | 50 | 0 |
| minDamage | int | 0-1000 (30) | Damage beyond `minDamageRange`; linear between | 30 | · |
| maxDamageRange, minDamageRange | float | 1-15000, 1-16000 | Fall-off start and end | 350, 1200 | · |
| playerDamage, minPlayerDamage | int | 0-1000 | Damage an AI does to the player (SP) | 150, 0 | · |
| meleeDamage | int | 0-1000 (25) | Melee damage | 135 | 135 |
| locNone, locHelmet, locHead, locNeck, locTorsoUpper, locTorsoLower, locRight/LeftArmUpper/Lower, locRight/LeftHand, locRight/LeftLegUpper/Lower, locRight/LeftFoot, locGun | float | 0-10 | Per-hit-location damage multipliers | head/helmet 1.4, gun 0, rest 1 | · (all 0) |

OpenCJ ignores damage between players, and RPG damage never reaches
`finishPlayerDamage`, so these keys do not shape CoDJumper play.

## Explosives and projectiles

None of these keys sets the RPG push: it is a per-player recoil (64 units/s
stock, 85 in tutorial runs) applied when any non-grenade projectile weapon
fires (see opencj-weapons.md).

| Key | Type | Range (def) | Meaning | DE | RPG |
| --- | --- | --- | --- | --- | --- |
| explosionRadius | int | 0-10000 (300) | Radius of the explosion's damage/effect | 0 | 300 |
| explosionRadiusMin | int | 0-10000 (0) | Inner radius (full damage) | 0 | · |
| explosionInnerDamage, explosionOuterDamage | int | 0-10000 (10) | Damage at the centre / at the edge | 0 | 0 |
| damageConeAngle | float | 0-180 (180) | Cone of the explosion; 180 = sphere | 0 | 180 |
| projectileSpeed | int | 0-10000 (600) | Launch speed along the view. Must be > 0 for projectile weapons | 0 | 1500 |
| projectileSpeedUp | int | 0-10000 (0) | Extra upward launch speed (documented for grenades; its effect on rockets is unverified) | 0 | 500 |
| projectileSpeedForward | int | -10000-10000 | Extra horizontal speed along the view yaw | 0 | · |
| projectileActivateDist | int | 0-10000 | Distance before it can explode; earlier hits are duds | 0 | 0 |
| projectileLifetime | float | 0-10000 (30) | Seconds before it is removed | 0 | 5 |
| timeToAccelerate, projectileCurvature | float | - | Acceleration time / curve of the flight path | 0 | · |
| projImpactExplode | bool | 0-1 (1) | Explodes on impact (else bounces until fuse) | 0 | 1 |
| projExplosionType | enum | - | grenade, rocket, flashbang, none, dud, smoke, heavy explosive (editor also lists molotov, which IW3 lacks) | grenade | rocket |
| projExplosionEffect, projExplosionSound | fx, sound | - | Effect/sound on explosion, in addition to the impact table | · | empty |
| projExplosionEffectForceNormalUp | bool | 0-1 | Orient the effect straight up | 0 | 0 |
| projDudEffect, projDudSound | fx, sound | - | Effect/sound for a dud | · | empty |
| projTrailEffect | fx | - | Effect attached behind the projectile | · | · |
| projIgnitionDelay | int | 0-10000 (0) | Milliseconds before the rocket ignites | 0 | 0 |
| projIgnitionEffect, projIgnitionSound | fx, sound | - | Effect/sound at ignition | · | empty |
| projectileSound | sound | - | Looping sound on the projectile | · | empty |
| projectileRed, projectileGreen, projectileBlue | float | 0-1 | Colour of the projectile's dynamic light | 0 | 0.75, 0.3, 1 |
| destabilizeDistance | int | 0-32000 (30000) | Distance before the projectile starts wandering | 0 | 60000 (never) |
| destabilizationRateTime | float | 0-10 | Time between wander course changes (>= 0) | 0 | 0 |
| destabilizationCurvatureMax | float | 0-1e7 (10) | Maximum wander curvature, degrees per second | 0 | 0 |
| guidedMissileType | enum | None | None, Sidewinder, Hellfire, Javelin | None | None |
| maxSteeringAccel | float | 0-1e6 (3000) | Guided missile steering limit | 0 | 3000 |
| stickiness | enum | - | Don't stick, Stick to all, Stick to ground, Stick to ground, maintain yaw | Don't stick | · |
| hasDetonator, timedDetonation | bool | 0-1 (0, 1) | Remote detonation / explode after `fuseTime` | 0, 0 | · |
| rotate | bool | 0-1 (1) | Projectile spins in flight | 0 | · |
| cookOffHold | bool | 0-1 | Holding the throw button runs the fuse | 0 | · |
| holdButtonToThrow | bool | 0-1 | Fire must be held through the pull-back; forces crouch, no movement | 0 | · |
| freezeMovementWhenFiring | bool | - | Player cannot move while firing | 0 | · |
| parallel*Bounce, perpendicular*Bounce | float | 0-1 (0.5) | Grenade bounce damping along/against each surface type (29 surfaces: Default, Bark, Brick, Carpet, Cloth, Concrete, Dirt, Flesh, Foliage, Glass, Grass, Gravel, Ice, Metal, Mud, Paper, Plaster, Rock, Sand, Snow, Water, Wood, Asphalt, Ceramic, Plastic, Rubber, Cushion, Fruit, PaintedMetal) | all 0 | all 0.5 |
| bounceSound | sound base | - | Base alias; surface suffix appended | · | empty |

## Movement (shared pmove)

| Key | Type | Range (def) | Meaning | DE | RPG |
| --- | --- | --- | --- | --- | --- |
| moveSpeedScale | float | 0-5 (1) | Multiplies player speed while holding the weapon; pmove then also applies the player's `setMoveSpeedScale` value | 1 | 1 |
| adsMoveSpeedScale | float | 0-5 (1) | Replaces `moveSpeedScale` while in ADS | 2 | 1 |
| sprintDurationScale | float | 0-5 (1) | Multiplies sprint duration; BG_GetMaxSprintTime caps the result at 16383 ms | 1 | 1000 |

A scale of 0 or less is skipped. Speed scales change real movement and must
match on server and client.

## Crosshair, spread and reticle

| Key | Type | Range (def) | Meaning | DE | RPG |
| --- | --- | --- | --- | --- | --- |
| hipSpreadStandMin, hipSpreadDuckedMin, hipSpreadProneMin | float | 0-90 (4, 3, 2) | Resting spread per stance | 2, 1.5, 1 | 5, 3.5, 2 |
| hipSpreadMax, hipSpreadDuckedMax, hipSpreadProneMax | float | 0-90 (10) | Maximum spread per stance | 4, 3, 2 | 6, 6, 6 |
| hipSpreadDecayRate | float | 0-50 (1.5) | Recovery rate to the minimum | 4 | 2.5 |
| hipSpreadDuckedDecay, hipSpreadProneDecay | float | 0-10 | Decay multiplier per stance | 1, 1 | 1.375, 1.6 |
| hipSpreadFireAdd | float | 0-1 (0.25) | Growth per shot | 1 | 0.4 |
| hipSpreadMoveAdd | float | 0-10 (0) | Growth while moving | 4.5 | 2.3 |
| hipSpreadTurnAdd | float | 0-10 (0) | Growth while turning | 0 | 0 |
| adsSpread | float | 0-10 (0) | Spread in ADS | 0 | 1.7 |
| reticleCenter, reticleSide | material | - | Crosshair centre and side pieces | ·, reticle_side_small | reticle_flechette, empty |
| reticleCenterSize, reticleSideSize | int | 1-480 (32, 16) | Their sizes in virtual pixels | 4, 8 | 32, 24 |
| reticleMinOfs | int | 0-480 (0) | Minimum side offset from centre | 0 | 17 |
| hipReticleSidePos | float | 0-1 | Side piece position | 0 | 0 |
| activeReticleType | enum | - | None, Pip-On-A-Stick, Bouncing diamond (ADS reticle styles) | None | · |
| adsCrosshairInFrac, adsCrosshairOutFrac | float | 0-1 (1, 0.2) | Part of the ADS transition over which the crosshair fades out/in | 1, 0.2 | 1, 0.2 |
| enemyCrosshairRange | float | 0-10000 (1600), engine < 15000 | Range for name display and crosshair colour | 600 | 1000 |
| crosshairColorChange | bool | 0-1 (1) | Colour the crosshair on friend/foe | 1 | 1 |

`SetSpreadOverride` (the `smallcrosshair` setting) replaces the spread at
runtime without a weapon change.

## Recoil (kick)

Gun kick moves the view model; view kick moves the camera. Each exists for
hip (`hip*`) and ADS (`ads*`). Range -100..100 for kick angles unless noted.

| Key pattern | Meaning | DE hip / ADS | RPG hip / ADS |
| --- | --- | --- | --- |
| …GunKickPitchMin/Max, …GunKickYawMin/Max | View-model kick per shot (negative pitch = up) | -30/-35, -2/18 / all 0 | -5/-3, -15/15 / -30/-20, -17/17 |
| …GunKickAccel (0-1000) | Recentering force | 1000 / 0 | 250 / 250 |
| …GunKickSpeedMax (0-10000), …GunKickSpeedDecay (0-100), …GunKickStaticDecay (0-100) | Maximum kick speed and its decays | 1200, 100, 2 / 2000, 25, 50 | 500, 15, 1 / 1000, 10, 1 |
| …GunKickReducedKickBullets (0-100), …GunKickReducedKickPercent (0-100) | First N shots kick at this percentage | 0, 100 / 0, 0 | · |
| …ViewKickPitchMin/Max, …ViewKickYawMin/Max (-200..200 for ADS) | Camera kick per shot | 60/80, -40/-50 / same | 100/150, -50/-80 / 20/95, -10/30 |
| …ViewKickCenterSpeed (10-10000) | Camera recentering speed | 1500 / 1500 | 1500 / 2500 |
| gunMaxPitch, gunMaxYaw (0-80, 30) | Cap on view-model kick angles | 2, 8 | 30, 30 |
| adsViewErrorMin, adsViewErrorMax (0-90) | Random view error in ADS | 0 | 0 |
| horizViewJitter, vertViewJitter | Turret view jitter | 0 | · |

View kick is the camera jolt the player feels after a shot, for example the
RPG's strong hip view kick.

## ADS (aim down sight) presentation

| Key | Type | Range (def) | Meaning | DE | RPG |
| --- | --- | --- | --- | --- | --- |
| aimDownSight | bool | 0-1 | Weapon can ADS | 1 | 1 |
| adsFire | bool | 0-1 | Fires only in ADS; firing from the hip raises ADS first | 0 | 1 |
| rechamberWhileAds | bool | 0-1 (1) | Can rechamber/reload while ADS | 1 | 1 |
| adsZoomFov | float | 1-160 (65) | FOV in ADS | 65 | 55 |
| adsZoomInFrac, adsZoomOutFrac | float | 0-1 (0.5, 0.1) | Part of the transition used for the zoom | 0.42, 0.08 | 0.5, 0.1 |
| adsAimPitch | float | -30-30 | View-model pitch in ADS | 0 | 0 |
| adsOverlayShader, adsOverlayShaderLowRes | material | - | Scope overlay (quarter image mirrored) | · | empty, · |
| adsOverlayReticle | enum | - | none, crosshair (editor lists more) | none | none |
| adsOverlayInterface | enum | - | None, Javelin, Turret Scope | None | none |
| adsOverlayWidth, adsOverlayHeight | float | 1-640, 1-480 | Overlay size | 220, 220 | 240, 240 |
| adsBobFactor | float | 0-10 (1) | View-model bob in ADS | 0.5 | 1 |
| adsViewBobMult | float | 0-100 (0) | Camera bob multiplier in ADS | 0.25 | 0 |
| adsIdleAmount, adsIdleSpeed | float | 0-150 (25), 0-100 (1) | Idle wobble in ADS | 28, 1 | 25, 0 |
| adsDofStart, adsDofEnd | float | 0-100 | Depth of field in ADS | 8, 12 | 0, 0 |

## View-model placement and motion (visual only)

| Key pattern | Range (def) | Meaning | DE | RPG |
| --- | --- | --- | --- | --- |
| standMoveF/R/U, standRotP/Y/R | -300..300 | Offset/rotation while moving standing | 0/1/-1.7, 0/0/0 | 0/0/-1.7, 0/0/0 |
| duckedOfsF/R/U | -300..300 | Offset when crouched | -0.8/1.2/-1 | -2/0.8/-0.2 |
| duckedMoveF/R/U, duckedRotP/Y/R | -300..300 | Offset/rotation while moving crouched | 0/1/-2, 0 | -1/0/-1.7, 0 |
| proneOfsF/R/U, proneMoveF/R/U, proneRotP/Y/R | -300..300 | Same for prone | 2/2/-1.6, -20/-25/-95, 0/270/-300 | -2/1/-1, -160/3/-120, 0/300/-300 |
| posMoveRate, posProneMoveRate | 0-300 (4, 10) | Speed of those translations | 5, 25 | 6, 25 |
| posRotRate, posProneRotRate | 0-300 (5, 10) | Speed of those rotations | 6, 30 | 6, 30 |
| standMoveMinSpeed, duckedMoveMinSpeed, proneMoveMinSpeed, standRotMinSpeed, duckedRotMinSpeed, proneRotMinSpeed | 0-3000 | Documented as unused | 0 | 110/60/0 |
| hipIdleAmount, hipIdleSpeed | 0-150 (80), 0-100 (1) | Idle wobble at the hip | 30, 1 | 80, 0 |
| idleCrouchFactor, idleProneFactor | 0-1 (0.5, 0.15) | Wobble multiplier per stance | 0.8, 0.6 | 0.5, 0.15 |
| swayMaxAngle, swayLerpSpeed | 0-180 (30), 1-50 (6) | Hip sway when turning | 20, 4 | 30, 6 |
| swayPitchScale, swayYawScale, swayHorizScale, swayVertScale | -2..2 (0.1) | Hip sway components | -1, -1, 0.3, 0.1 | 0.1 each |
| swayShellShockScale | 0-20 (5) | Sway multiplier under shell shock | 5 | 5 |
| adsSway* (MaxAngle, LerpSpeed, Pitch/Yaw/Horiz/VertScale) | as hip | ADS sway | 6, 6, 0.1, 0.1, 0.16, 0.25 | 30, 6, 0.1 each |

## Effects and sounds

FX names are paths under `fx/`; sounds are alias names. Each `…Player` sound
is the owner's version; if empty the owner hears the base sound.

| Key | DE | RPG |
| --- | --- | --- |
| viewFlashEffect, worldFlashEffect (muzzle flash) | muzzleflashes/pistolflash_view, pistolflash | muzzleflashes/usp_flash_view, beretta_flash_wv |
| viewShellEjectEffect, worldShellEjectEffect, viewLastShotEjectEffect, worldLastShotEjectEffect | shellejects/pistol_view, pistol | · |
| fireSound / fireSoundPlayer | weap_deserteagle_fire_npc / _plr | weap_m4silenced_fire_npc / _plr |
| lastShotSound, loopFireSound, stopFireSound (+Player) | · | lastShot empty |
| emptyFireSound / Player (dry fire) | weap_dryfire_pistol_npc / _plr | weap_dryfire_rifle_npc / _plr |
| pullbackSound / Player (grenade) | · | · |
| meleeSwipeSound / Player, meleeHitSound, meleeMissSound | melee_swing_small, melee_deserteagle_swing_plr | melee_swing_ps_large, melee_rpg_swing_plr |
| rechamberSound, reloadSound, reloadEmptySound, reloadStartSound, reloadEndSound (+Player) | reload/reloadEmpty weap_de50_reload_npc | empty |
| raiseSound / Player, firstRaiseSound / Player | weap_raise, weap_raise_plr | weap_rpg_raise_npc, _plr |
| putawaySound / Player | weap_putaway | weap_rpg_drop_npc, _plr |
| altSwitchSound / Player, detonateSound / Player | · | empty |
| nightVision{Wear,Remove}Sound / Player | · | empty |
| pickupSound / Player, ammoPickupSound / Player | weap_pickup, weap_ammo_pickup | weap_pickup, empty |
| notetrackSoundMap | knife stab and de50 reload notetracks | rpg raise/drop/lift/insert/twist notetracks |

The loader's default strings supply `weap_raise`, `weap_putaway`, `weap_pickup` and
`weap_ammo_pickup` when those are empty.

## HUD icons

| Key | Type | Meaning | DE | RPG |
| --- | --- | --- | --- | --- |
| hudIcon, hudIconRatio | material, enum 1:1/2:1/4:1 | Weapon icon (inventory/HUD) | hud_icon_desert_eagle, 2:1 | hud_icon_rpg, 4:1 |
| ammoCounterIcon, ammoCounterIconRatio | material, enum 1:1/2:1/4:1 | Icon beside the ammo counter | hud_icon_desert_eagle, 4:1 | hud_icon_rpg, 4:1 |
| ammoCounterClip | enum | None, Magazine, ShortMagazine, Shotgun, Rocket, Beltfed, AltWeapon: ammo counter style | Magazine | Rocket |
| killIcon, killIconRatio, flipKillIcon | material, enum, bool | Obituary icon | hud_icon_desert_eagle, 2:1, 1 | hud_icon_rpg, 4:1, 1 |
| dpadIcon, dpadIconRatio | material, enum | Action-slot icon (RPG is in slot 4) | ·, 4:1 | hud_icon_rpg_dpad, 1:1 |

## AI, console aim assist, turrets and rumble (no effect in OpenCJ MP)

| Key | Meaning | DE | RPG |
| --- | --- | --- | --- |
| autoAimRange, aimAssistRange, aimAssistRangeAds, aimPadding | Console aim assist ranges | 0, 600, 600, 0 | 0, 1000, 1000, · |
| fightDist, maxDist | AI engagement distances | 720, 250 | 720, 1400 |
| accuracy, aiSpread, playerSpread | Turret/AI accuracy | 0 | · |
| aiVsAiAccuracyGraph, aiVsPlayerAccuracyGraph | AI accuracy graph files | · | empty |
| leftArc, rightArc, topArc, bottomArc | Turret traverse limits | 0 | · |
| maxVertTurnSpeed, maxHorTurnSpeed, minVertTurnSpeed, minHorTurnSpeed, pitchConvergenceTime, yawConvergenceTime, animHorRotateInc, playerPositionDist | Turret control | 0 | · |
| suppressionTime, maxRange | Turret/AI suppression and range | 0 | · |
| fireRumble, meleeImpactRumble | Controller rumble names | · | empty |
| laserSightDuringNightvision | Infrared laser with goggles | 0 | · |
