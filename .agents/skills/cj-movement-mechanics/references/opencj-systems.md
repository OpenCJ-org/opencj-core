# What OpenCJ changes, limits or detects

Read the linked maintained pages before changing a system; this page only
connects them to the mechanics.

## Server settings

`server-gsc/opencj/cvars.gsc` (CoD4): `jump_slowdownEnable 0`, fall damage
heights 100000000/200000000 (no fall damage), no player blocking,
`sv_floodProtect 0`. Everything in this skill assumes these values. The
landing cut of 0.67 is not a dvar and still applies. OpenCJ leaves `sv_fps`
at the CoD4X default 20; CoD4X ignores the client's `snaps` and `rate`
(fixed 50 ms snapshots, `sv_maxRate`), so every player gets the same 20
clock nudges a second, see [server-timing](server-timing.md).

## Per-player movement values

| Script call | Engine effect | Used by |
| --- | --- | --- |
| `setJumpHeight(h)` | jump takeoff speed and the jump line (step-ups, bounce cap) | old school, 64 ([old school](../../../../docs/reference/gameplay/old-school.md)) |
| `setRPGPushSpeed(s)` | RPG push, 0-1000, stock 64 | tutorial runs, 85 ([tutorial mode](../../../../docs/reference/gameplay/tutorial-mode.md)) |
| `setg_speed(s)` | `moveSpeedScaleMultiplier = s / g_speed` | `!speedmode` (marks the run as cheating on CoD4) |
| `allowElevate(b)` | whether the all-solid correction runs | elevator allowance |
| `setHalfbeatCorrection(b)` | air acceleration cap | halfbeat policy |

`setg_speed` changes ground speed only on the server: `PM_AirMove` uses
`ps->speed`, which the server sets from the global `g_speed` every command
(code-derived). Speed mode also sends the client a `g_speed` value for its
own prediction.

## FPS modes and detection

Maintained reference: [FPS modes](../../../../docs/reference/gameplay/fps-modes.md).
Runs are 125 (8 ms frames only), standard (stored as `mix`, 250 or 333 at some
point) or hax (anything else: 142, 166, 200, 500, 1000 and so on); a run only
moves up. The server learns FPS from the reported `com_maxfps`, from the
20-command average frame time, and from per-command fast-frame evidence
(`server-ext/opencj_fps_evidence.hpp`). The mechanics explain the split:

- 125, 250 and 333 are the traditional values with known heights.
- 142-200 are lower jumpers but win specific strafe bands (for example 200
  on an axis at about 290-360 u/s, see [strafing](strafing.md)), and their
  stronger gravity before a bounce raises the bounce.
- 500 and 1000 cannot strafe and jump lower, but falling at them into a
  bounce raises it most, they catch small bounce faces more reliably, and
  1000 holds or climbs faces just steeper than walkable
  ([surfaces](surfaces.md)). Brief use is exactly what the fast-frame rules
  look for.
- Server timing that changes command times is covered in
  [server-timing](server-timing.md).

## Tutorial auto FPS

`server-ext/opencj_autofps.cpp` sends `com_maxfps` per command in tutorial
runs: 333 on the ground; in the air the best of 333, 250 and 125 by a 48 ms
simulation with the engine's own acceleration and rounding, keeping the
strafe angle; 333 when it decides whether the next checkpoint is reached
(lighter gravity); 333 during the rise after an RPG push until shortly
before its peak. Its constants (effective gravity 666/750, the rounding) are
the ones in [fps-height-landing](fps-height-landing.md). Tutorial runs never
rank.

## Halfbeat correction

Maintained reference: [FPS history and halfbeat correction](../../../../docs/reference/ui/fps-history.md).
`opencj_airAccelerate` runs at the stock acceleration call. When the run is
scored, mode detection is active and `!allowhalfbeat` is off, a single-key
phase that follows the opposite diagonal (WA -> D, WD -> A, and the S
variants) is limited: the engine accelerates the real input and, from a copy
of the same state, the same input with W (or S) added at the same view; the
horizontal speed may not exceed the larger of the previous speed and that
reference. Vertical speed and direction are kept. The first limit in a run
prints "Limited halfbeat acceleration (!allowhalfbeat)".

## Elevators

`server-gsc/opencj/elevate.gsc` with the engine gate in `PM_GroundTrace`.
Elevators are allowed when mode detection is inactive, the player enabled
`!ele` (`allowele`), the run already used one, or the next checkpoint allows
them. A blocked attempt prints "Elevator detected, but your run doesn't allow
them"; an allowed one marks the run as having used an elevator. Checkpoint
allowances: [checkpoint editor](../../../../docs/reference/checkpoints/editor.md).

## Bounce, RPG and measurement tools

- Bounce events (see [surfaces](surfaces.md)) feed the spectator FPS history
  (`!specfps`; `-` bounce, `/` bunny hop in Compact; parastrafe notation
  `332`), RPG timing and the height goal.
- `!measure`, `!gap` (`!mg`), `!height` (`!mb`): distances and height goals.
- `rpgtiming` and `rpgangle` settings: RPG timing relative to a bounce and
  the shot pitch.
- Demo playback can convert keys between Fullbeat, Halfbeat and Invert for
  viewing only ([demo viewing](../../../../docs/reference/demos/viewing.md)).

## Wall sticking

`OpenCJ_StickyWallRecovery` (engine `src/opencj_stickywalls.c`) is a
server-side precision fix in `PM_SlideMove`; see
[surfaces](surfaces.md).
