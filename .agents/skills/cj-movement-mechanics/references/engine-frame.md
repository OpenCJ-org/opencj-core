# The engine frame: how one command moves the player

Paths are relative to the core checkout; `cod4x-server` is the engine
submodule. Most movement code is disassembly with readable labels; the jump
code is C.

## Pipeline per user command

The client creates one user command per rendered frame: server time in whole
milliseconds, view angles as 16-bit values (360/65536 degrees), `forwardmove`
and `rightmove` from -127 to 127 (a held key is 127 or -127) and button bits.
It sends several commands per packet; the server runs each one separately.
The frame time of a command is its server time minus the previous one.

Server: `ClientThink_real` (`src/asmsource/_g_active_mp.asm`) fills `pmove_t`:
trace mask `0x2810011` (player solid and player clip) while alive, handler 1,
`ps->speed = g_speed`, and calls `Pmove` (`src/asmsource/_bg_pmove.asm`).
The client runs the same code to predict. `ClientThink_real` clamps the
command time to `level.time + 200` / `level.time - 1000` and the frame to
200 ms; `Pmove` runs a command longer than 66 ms as 66 ms pieces. Server
timing, snapshots and lag are covered in [server-timing](server-timing.md).
Each piece is one `PmoveSingle` pass, inlined in `Pmove`:

1. View angles from the command (`PM_UpdateViewAngles`).
2. `PM_GroundTrace`: trace the hull 0.25 units down.
   - Hull stuck in solid: the all-solid correction (elevators, see
     [surfaces](surfaces.md)), gated by OpenCJ's `Ext_IsPlayerAllowedToEle`.
   - Hit a non-walkable plane (normal z under 0.7): not on ground, ground
     plane set, `Jump_ClearState` (this is what ends a jump's bounce ability).
   - Hit walkable ground after being airborne: the landing (crash-land) code
     scales velocity by 0.67 for hard landings (see
     [fps-height-landing](fps-height-landing.md)).
3. Ducking, sprint, ADS, lean, mantle checks, weapon (`PM_Weapon`).
4. Ground: walk move. `Jump_Check` first; a jump turns the frame into an air
   move. Otherwise `PM_Friction`, `PM_Accelerate` with acceleration 8,
   `PM_StepSlideMove` without gravity.
5. Air (or a non-walkable ground plane): `PM_AirMove`: `PM_Friction`
   (nothing in the air), wish direction and speed, acceleration through
   OpenCJ's `opencj_airAccelerate` (stock `PM_Accelerate` with acceleration 1,
   plus the halfbeat cap when active), clip against a steep ground plane,
   `PM_StepSlideMove` with gravity.
6. Ground trace and events, and at the end of the command
   `Sys_SnapVector(ps->velocity)` (`src/q_math.c`, `f2rint` per axis: round
   to nearest). Origin is not rounded.

Server game code then handles events; firing the RPG adds the RPG push
(`Ext_ApplyRPGPush`, `src/opencj_main.cpp`) after this command's `Pmove`.

## Constants and dvars (values read from the running engine)

| Name | Value | Notes |
| --- | --- | --- |
| `g_speed` | 190 | `ps->speed`; air wish speed and the base of ground speed |
| `g_gravity` | 800 | units/s^2 before rounding |
| `jump_height` | 39 | per player via `setJumpHeight` (old school uses 64) |
| `jump_stepSize` | 18 | automatic step on ground; in a jump limited by the jump line |
| `jump_slowdownEnable` | engine 1, OpenCJ 0 | OpenCJ's CoD4 `cvars.gsc` turns it off |
| `jump_ladderPushVel` | 128 | horizontal speed of a jump off a ladder |
| `friction` / `stopspeed` | 5.5 / 100 | ground only |
| `player_strafeSpeedScale` | 0.8 | ground only |
| `player_backSpeedScale` | 0.7 | ground only |
| `player_sprintSpeedScale` | 1.5 | ground only |
| `player_sprintTime` | 4 s | times weapon `sprintDurationScale`, capped at 16.383 s; OpenCJ keeps sprint full instead |
| `inertiaMax` / `inertiaAngle` | 50 / 0 | never limits CJ acceleration (per-frame gain is far below 50) |
| `bg_fallDamageMinHeight`/`MaxHeight` | engine minimum 128; OpenCJ 100000000/200000000 | no fall damage in OpenCJ |
| `mantle_enable` | 1 | mantling stays enabled |
| Player hull | mins (-15,-15,0), maxs (15,15,70) | crouched and prone are lower; 30x30 footprint |
| Walkable ground | normal z >= 0.7 (about 45.6 degrees) | `trace.walkable` |

## Player state fields that matter

| Field | Meaning in movement |
| --- | --- |
| `pm_flags & 0x4000` | jumped and in the air (`PMF_JUMPING`): bounces and step-ups need it |
| `pm_flags & 0x8000` | sprinting |
| `pm_flags & 0x40` | set by the ADS code when aiming down sights; also silences footsteps; air wish speed x0.4 |
| `pm_flags & 0x80` | hard landing (fall damage); stronger slowdown, never in OpenCJ |
| `pm_flags & 0x8` | on a ladder |
| `pm_flags & 0x400`, `0x80000` | respawned, no-jump: `Jump_Check` refuses |
| `jumpOriginZ` | origin z at takeoff (not takeoff plus height) |
| `jumpTime` | server time of the last jump (500 ms cooldown) |
| `pm_time` | landing slowdown timer (with `jump_slowdownEnable`) |
| `speed` | `g_speed`, set every command by the server |
| `moveSpeedScaleMultiplier` | `setMoveSpeedScale` / OpenCJ `setg_speed`; ground only (see below) |
| `leanf` | lean amount; non-zero lean cuts air wish speed to 40% |

## Ground movement

Wish speed: `speed x moveSpeedScaleMultiplier x weapon moveSpeedScale` times
key and stance scales: strafe-only 0.8, backward 0.7, sprint 1.5 (measured)
and the crouch 0.65 / prone 0.15 factors of `PM_CmdScaleForStance` (read from
code). Diagonal keys are normalised, not faster. A player state with
multiplier 0 cannot walk at all, while air movement is unaffected.

Measured top speeds (Desert Eagle, standing, OpenCJ settings): W 190,
W+A 189.5, A 152, S 133, W+sprint and W+A+sprint 285. From rest, 95% of top
speed takes 0.16-0.2 s at any FPS.

`PM_Friction` (walking only, not on slick surfaces, not during knockback):
`drop = max(stopspeed, speed) x friction x frametime`, x0.3 during a hard
landing. Speed under 1 snaps to 0. Measured from 320 u/s with no keys: about
185 after 100 ms, standstill after 0.36-0.41 s.

## Air movement

`PM_AirMove`:

- `wishspeed = ps->speed x max(|forward|, |right|) / 127`: 190 for any held
  key combination. Not scaled by strafe/back keys, sprint or
  `moveSpeedScaleMultiplier`; scaled by 0.4 while ADS (`pm_flags 0x40`) or
  leaning (`leanf != 0`).
- `wishdir` = horizontal view forward x forwardmove + view right x rightmove,
  normalised. W points along the view, W+A 45 degrees left, A 90 degrees left.
- `PM_Accelerate` (acceleration 1): `add = wishspeed - velocity . wishdir`; if
  positive, `velocity += min(add, frametime x max(stopspeed, wishspeed)) x
  wishdir`. With 190 that is at most 0.19 x frame ms per frame.
- On a steep ground plane the velocity is clipped along it (steep faces).
- `PM_StepSlideMove` with gravity: position integrates with the average of the
  start and end vertical speed; velocity keeps the unrounded end value until
  the snap at the end of the command.

The rounding consequences are in [strafing](strafing.md) and
[fps-height-landing](fps-height-landing.md).

## Jump code (`src/bg_jump.cpp`)

- `Jump_Check`: no-jump and respawn flags clear, at least 500 ms since
  `jumpTime`, not mantling, standing stance on ground, jump pressed in this
  command and not held in the previous one. Then `Jump_Start` with the
  player's own jump height.
- `Jump_Start`: `vz = sqrt(2 x gravity x height)` (249.8 for 39), divided by
  the landing factor when slowdown is enabled; `jumpOriginZ = origin z`,
  `PMF_JUMPING`, `pm_time 0`, ground cleared. OpenCJ's
  `opencj_onStartJump` callback follows.
- `Jump_GetStepHeight` / `Jump_IsPlayerAboveMax` / `Jump_ClampVelocity`:
  during a jump, step-ups and bounces may not lift the player above
  `jumpOriginZ + jump height` ("the jump line"); see [surfaces](surfaces.md).
- `Jump_PushOffLadder`: vertical speed x0.75, horizontal 128 away from the
  ladder (reflected when facing it).
- Slowdown functions apply only with `jump_slowdownEnable`.

## Slide and step code (`src/asmsource/_bg_slidemove.asm`)

- `PM_SlideMove`: Quake 3 clip-and-slide, up to four planes, overbounce
  1.001 (`PM_ClipVelocity`). OpenCJ's `OpenCJ_StickyWallRecovery`
  (`src/opencj_stickywalls.c`) adds up to 16 u/s away from a wall hit twice,
  to fix sticking at large coordinates where the stock 1 u/s push is lost to
  float precision. Server only.
- `PM_StepSlideMove`: slide, then try the step-up path (up by step size, slide
  again, trace down) and keep whichever went further horizontally. The
  step-down contact on a steep face calls `PM_ProjectVelocity`, the bounce.
  Details in [surfaces](surfaces.md).
- `PM_ProjectVelocity(v, n)`: `newZ = -(vx nx + vy ny) / nz`;
  `scale = sqrt((vx^2 + vy^2 + vz^2) / (vx^2 + vy^2 + newZ^2))`; the result
  `(vx, vy, newZ) x scale` is applied when `scale < 1`, `newZ < 0` or
  `vz > 0`; otherwise velocity is unchanged. It keeps total speed and points
  it along the plane.

## OpenCJ hooks in the movement path

| Hook | Where | Purpose |
| --- | --- | --- |
| `opencj_airAccelerate` | `PM_AirMove` | halfbeat cap (`server-ext/opencj_movement.cpp`); tutorial autostrafe wish direction (`server-ext/opencj_autostrafe.cpp`) |
| `Ext_IsPlayerAllowedToEle`, `Ext_PlayerNotEle` | `PM_GroundTrace` | elevator permission and detection |
| `Dirty_GetJumpHeight` | `Jump_GetHeight` | per-player jump height |
| `opencj_onStartJump` | `Jump_Start` | script callback |
| `OpenCJ_StickyWallRecovery` | `PM_SlideMove` | wall-sticking fix |
| `Ext_ApplyRPGPush` | `Weapon_RocketLauncher_Fire` | per-player RPG push |
| `opencj_onClientMoveCommand` | after each command | bounce detection, ground changes, movement input, fast-frame FPS evidence, tutorial autostrafe view turn, auto FPS |
