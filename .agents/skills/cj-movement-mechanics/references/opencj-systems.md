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
| `setRPGPushSpeed(s)` | RPG push, 0-1000, stock 64 | tutorial runs with RPG boost, 85 ([tutorial mode](../../../../docs/reference/gameplay/tutorial-mode.md)) |
| `setBounceBoost(s)` | velocity factor after a stock bounce, 1-2, stock 1 | tutorial runs with bounce boost, 1.15 ([bounce assists](../../../../docs/reference/gameplay/tutorial-mode.md#bounce-assists)) |
| `setEasierBounce(b)` | bounce where stock gives a weak hop or no redirect | tutorial runs with easier bounce |
| `setg_speed(s)` | `moveSpeedScaleMultiplier = s / g_speed` | `!speedmode` (marks the run as cheating on CoD4) |
| `allowElevate(b)` | whether the all-solid correction runs | elevator allowance |
| `setHalfbeatCorrection(b)` | air acceleration cap | halfbeat policy |

`setg_speed` changes ground speed only on the server: `PM_AirMove` uses
`ps->speed`, which the server sets from the global `g_speed` every command
(code-derived). Speed mode also sends the client a `g_speed` value for its
own prediction.

## Noclip and UFO travel

`server-gsc/opencj/noclip.gsc` moves a linked script origin every 50 ms; this is
scripted travel, not ordinary `Pmove` acceleration. `!noclip [speed]` and
`!ufo [speed]` keep their existing base speeds and 10-120 command limit. Crouch input
scales that speed to 10%; Sprint input scales it to 8x; Crouch wins if both are
active. Aim has no speed effect. Releasing directional input stops displacement
on the next update, without added acceleration or inertia.

`isCrouching()` reads the native usercmd crouch bit, and `sprintButtonPressed()`
reads its sprint bit; these do not require a successful grounded stance/sprint
transition while the player is linked. A toggle-crouch bind still sends crouch
until toggled off; hold-crouch gives hold-to-slow behavior. The mod
does not change bindings. Enabling noclip still marks assisted travel and pauses
normal scoring; changing or releasing modifiers never resumes a run. See the
[checkpoint editor](../../../../docs/reference/checkpoints/editor.md) for CPC travel.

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

The scoreboard's FPS stability (share of the last ten seconds in frames at most
1 ms over the `com_maxfps` cap, time-weighted) uses the same command times but
is display only; see
[FPS modes](../../../../docs/reference/gameplay/fps-modes.md#fps-stability-on-the-scoreboard).

Jump stats (`!jumpstats`) compare each air frame's gain with the best rounded
result the frame allowed (`opencj_autoStrafeBestRoundedSpeed`) and a bounce's
upward speed with the engine's cap; display only, see
[jump stats](../../../../docs/reference/gameplay/jump-stats.md).

## Tutorial autostrafe

`server-ext/opencj_autostrafe.cpp`, called from the `PM_AirMove` acceleration
hook (`opencj_airAccelerate`) in tutorial runs only, picks the W+A/W+D wish
direction with the most rounded horizontal speed in each air command (see
[strafing](strafing.md#rounding-aware-best-angle)) and turns the view after the
command (`opencj_observeMovement`). During a jump the client turns its own view:
`tutorial.gsc` `_syncClientTurn` runs console commands (save `m_yaw` and
`cl_yawspeed`, `m_yaw 0`, `+left`) and the native side steers `cl_yawspeed`
(negative turns right), learning from the commands when a sent rate takes
effect. Otherwise it turns the view through `delta_angles`, which reaches the
client only in 50 ms snapshot steps. Script API: `setAutoStrafeEnabled(bool)`,
`isAutoStrafeEnabled()`, `setAutoStrafeClientTurn(bool)`; `tutorial.gsc` turns
autostrafe on and off with auto FPS and off at once in `_setRunMode` for a
normal run. The console commands go through the client command menu, which
closes a chat line being typed, so they wait while `isChatOrMenuOpen()`.
AutoFPS predictions use the same choice (`AUTO_FPS_STEERING_AUTOSTRAFE`).
Behavior and limits: [tutorial mode reference](../../../../docs/reference/gameplay/tutorial-mode.md#autostrafe).

## Tutorial auto FPS

`server-ext/opencj_autofps.cpp` sends `com_maxfps` per command in tutorial
runs: 333 on the ground, then the highest horizontal speed after a 48 ms
comparison using the engine's acceleration and rounding (250 on near-ties and
without movement keys). With the `allowhax` setting on, hax 200 competes too, its
50 ms of frames scaled to 48 ms. Ordinary jumps follow the same comparison; there is no
opening-strafe restriction, and no checkpoint or landing position is used, so
333's longer air time is not part of the choice (removed 2026-12-09 after an
in-game comparison; old version on branch `claude/autofps-checkpoint-inputs`).
An RPG push's rise keeps 333 until shortly before its peak. With 24 ms of
continuous input history it uses the same measured mouse-turn prediction for
every candidate; before that, it keeps the current strafe angle. The observed
state is advanced through up to 100 ms of delivery time using the cap inferred
from command durations. Weak same-strafe returns to 333 need 24 ms of
persistence, while exits from 333 and real new strafe phases are immediate.
Small mouse jitter preserves qualified history; a sustained smoothed-turn
reversal clears the old confirmation.

A braking turn may initially lose scalar speed. If all three predictions push
along the same world axis, the controller recognizes a stronger 333 push as
steering benefit instead of waiting for speed gain after crossing that axis.
The held angle retains 333 while its push remains stronger. Different push
directions still use the speed comparison; ordinary weak speed gains retain
their confirmation.

This is free-flight prediction, not a bounce-contact planner. See the maintained
[tutorial mode reference](../../../../docs/reference/gameplay/tutorial-mode.md)
for the exact rules and validation limits. Effective gravity is 2000/3 at 333
and 750 at 250/125; see [fps-height-landing](fps-height-landing.md). Tutorial
runs never rank.

## Halfbeat correction

Maintained reference: [FPS history and halfbeat correction](../../../../docs/reference/ui/fps-history.md).
`opencj_airAccelerate` runs at the stock acceleration call. When the run is
scored, mode detection is active and `!allowhalfbeat` is off, a single-key
phase that follows the opposite diagonal (WA -> D, WD -> A, and the S
variants) is limited: the engine accelerates the real input and, from a copy
of the same state, the same input with W (or S) added at the same view; the
horizontal speed may not exceed the larger of the previous speed and that
reference. Vertical speed and direction are kept. At that view W+D gains
nothing, so a limited halfbeat phase keeps its speed but gains none; a
fullbeat-level limit would be no limit, because W+D at a view 45 degrees
further gives exactly the same acceleration as D.

The diagonal stays linked to the opposite key through brief overlaps and
releases and through W or S alone; 100 ms of no keys, the same-side single key
(invert) or the other diagonal (fullbeat) breaks it, each costing acceleration.
A prestrafe diagonal links into the jump; landings reset. The first jump in a
run whose limit removed at least 0.5 u/s prints "Limited halfbeat acceleration
(!allowhalfbeat)"; smaller corrections (key overlaps at fullbeat switches) are
applied silently.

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
- `fpswheel` setting (HUD settings, default off; called a wheel after other
  CJ tools, drawn as a strip): in the air a band across the screen shows, per
  direction, the rate among 333/250/125 (and 200 while the `allowhax` setting
  is on, whatever FPS the run has used)
  that gains the most speed in a held strafe, measured with the engine's own
  movement code, for the held keys (W+A, W+D, A alone, D alone), with separate
  strips below and above 700 u/s; directions where no rate gains are dark. 250 shows as 250+ (orange) and
  250- (light orange), where 250 also takes speed off the axis the velocity is
  leaving. The compass ticker tape
  scrolls it on the client and its span follows the player's real horizontal
  field of view (cg_fov reported in userinfo, the FOV setting's cg_fovScale and
  the reported screen shape), so sectors sit
  over their directions, each zone labelled; a centre line marks the aim and the player's own FPS is
  shown above it in its colour. Display only: runs with it on are normal runs.
- Demo playback can convert keys between Fullbeat, Halfbeat and Invert for
  viewing only ([demo viewing](../../../../docs/reference/demos/viewing.md)).

## Wall sticking

`OpenCJ_StickyWallRecovery` (engine `src/opencj_stickywalls.c`) is a
server-side precision fix in `PM_SlideMove`; see
[surfaces](surfaces.md).
