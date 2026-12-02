# FPS, gravity, jump height, landings and pushes

## Frame time is the real variable

Physics uses each command's duration in whole milliseconds; the client's
frame time is `1000 / com_maxfps` with integer division. A per-FPS
comparison and usage guide is in [fps-choice](fps-choice.md). The FPS names
players use map to frame times: 1000 FPS = 1 ms, 500 = 2, 333 = 3, 250 = 4,
200 = 5, 166/167 = 6, 142 = 7, 125 = 8, 111 = 9, 100 = 10. What matters is
the millisecond value the client actually produces; a PC that cannot hold its
cap produces longer frames. OpenCJ's FPS categories are in
[opencj-systems](opencj-systems.md).

## Gravity after rounding

Vertical speed is an integer after every frame, so each frame changes it by
`round(800 x frame seconds)` whole units: 0.8 x ms rounded. The effective
gravity is that step divided by the frame time:

| Frame ms (FPS) | Step per frame | Effective gravity |
| --- | --- | --- |
| 1 (1000) | 1 | 1000 |
| 2 (500) | 2 | 1000 |
| 3 (333) | 2 | 667 |
| 4 (250) | 3 | 750 |
| 5 (200) | 4 | 800 |
| 6 (166) | 5 | 833 |
| 7 (142) | 6 | 857 |
| 8 (125) | 6 | 750 |
| 9 (111) | 7 | 778 |
| 10 (100) | 8 | 800 |
| 13 (77) | 10 | 769 |

Measured: free fall for 2 s matches these values exactly.

Quirk at 1 ms: a player whose velocity is exactly (0, 0, 0) or (0, 0, +1)
keeps vertical speed 0 frame after frame (measured over 500 ms). It is not a
float in play: with any horizontal speed the player falls normally (-1, -2,
-3 ... per frame), and the apex of a real jump passes 2, 1, 0, -1 and falls.
Where it matters is on faces just steeper than walkable, where 1000 FPS
keeps the slide from starting (see [surfaces](surfaces.md)).

Position uses the unrounded average speed within the frame, so the rounding
acts on velocity only.

## Standing jump (measured)

Flat floor, `jump_height` 39 (takeoff 249.8 u/s), OpenCJ settings:

| Frame ms (FPS) | Peak height | Air time to the same floor |
| --- | --- | --- |
| 1 (1000) | 31.28 | 500 ms |
| 2 (500) | 31.30 | 502 ms |
| 3 (333) | 46.43 | 747 ms |
| 4 (250) | 41.63 | 668 ms |
| 5 (200) | 39.06 | 630 ms |
| 6 (166) | 37.53 | 606 ms |
| 7 (142) | 36.51 | 588 ms |
| 8 (125) | 41.27 | 672 ms |
| 9 (111) | 40.14 | 648 ms |
| 10 (100) | 39.06 | 630 ms |
| 11 (91) | 38.22 | 616 ms |
| 12 (83) | 37.56 | 600 ms |
| 13 (77) | 40.25 | 650 ms |
| 16 (62) | 38.48 | 624 ms |
| 20 (50) | 39.04 | 660 ms |

Consequences:

- 333 is the height FPS (46.4) and gives the longest air time (+79 ms over
  250, about 24 more units of distance at 300 u/s on a flat gap).
- 250 and 125 share the same effective gravity; 250 is 0.36 higher.
- 142, 166 and 200 are lower and shorter than 125; 500 and 1000 are much
  lower. For a standing jump none of them helps height or distance; their
  stronger gravity is useful while falling onto a bounce
  ([surfaces](surfaces.md)), and 1000 on faces just steeper than walkable.
- The values follow from integrating with the rounding rule above; a
  three-line model with `v = round(v - 800 dt)` reproduces the table.

## Ledge reach and step-ups

During a jump, hitting a wall runs the step-up path. It may lift the player
by at most 18 units per step, and never above the **jump line**
`jumpOriginZ + jump_height` (takeoff origin plus 39). So:

- Any ledge up to the jump line (39 above the takeoff floor) can be mounted
  at any FPS whose arc brings the feet within 18 units of its top, which is
  every FPS. Community wall tests report 39.5 for these FPS values: contact
  tolerances add about half a unit.
- Above the jump line the feet must really clear the edge: about 46.4 at
  333, 41.6 at 250, 41.3 at 125 (community tests: 46, 42, 41 using 0.5-unit
  steps).
- Without the jump flag (walked off an edge, flag cleared by a bounce or a
  steep surface) there is no air step-up; the ground step of 18 still works
  when walking.

## Jump rules

- Jump must be pressed in the command (held from the previous command does
  not count: bunny hopping needs a fresh press, usually a scroll-wheel bind).
- At least 500 ms between jumps (`jumpTime`), measured: 450 ms refused,
  500 ms accepted. A flat jump lasts 588-747 ms, so this only blocks quick
  re-jumps after short hops or landings on higher ground.
- No jump in crouch or prone on the ground, while mantling, or with the
  no-jump flag.
- Jump height comes from the player's `setJumpHeight` value when set
  (OpenCJ old school 64), otherwise `jump_height`.
- No jump from a steep face: steep ground is air movement, and the
  jump check runs in the walk move (from code, not measured).

## Landing

`PM_GroundTrace` converts the impact speed into an equivalent fall height,
`impact^2 / (2 x 800)`:

| Equivalent height | Effect |
| --- | --- |
| up to 4 | nothing |
| 4 to 8, 8 to 12 | landing sound and animation only |
| 12 or more (impact >= about 139 u/s) | **whole velocity x 0.67** |
| fall damage range | stronger slowdown and hard-landing flag (never in OpenCJ) |

The impact speed is not simply the vertical speed: it is the speed the
player would have after falling from the previous position to the new one,
about `sqrt(vz^2 - 1600 x rise)` when the frame lifted the player by `rise`
(a step-up onto a ledge). A ledge caught well below its top therefore lands
softly even at a fall or rise speed that would cut a flat landing (see the
edge slide in [surfaces](surfaces.md)).

This is independent of `jump_slowdownEnable`. Measured: a flat jump at
400 u/s lands with 268 u/s. Every normal jump landing (impact about
245 u/s) loses a third of the speed; landing on something less than about
13 units (250/125) or 14 units (333) below the peak, impact under 139 u/s,
keeps it. Bounces (sliding included) and steep contacts are not landings.

With the engine default `jump_slowdownEnable 1` (off in OpenCJ) a landing
additionally scales speed by 0.65 (0.5 when landing at least 18 above the
takeoff), lowers the next jump (vertical speed squared divided by up to 2.5)
and raises friction for 1.2-1.8 s.

## Bunny hops

Measured (landing at 268 u/s after the 0.67 cut, jump pressed again):

| Ground frames before the jump | 333 | 250 | 125 |
| --- | --- | --- | --- |
| 0 (jump on the first ground frame) | 268 | 268 | 268 |
| 1 | 264 | 262 | 256 |
| 2 | 260 | 256 | 245 |
| 5 | 248 | 239 | 214 |

A perfect hop loses nothing to friction, but the hard-landing cut applies
first, so bunny hopping in CoD4 slows the player down unless the landings
are soft. What makes a hop keep speed:

- **Soft landing** (players call these **kie hops**, after a player):
  touch down less than about 13-14 units below the peak (impact under
  139 u/s), for example onto a platform near the top of the arc, or onto a
  down-slope that the hull meets with little vertical speed. Catching a
  ledge's edge with the step-up also lands softly and can add speed
  ([surfaces](surfaces.md)).
- **Jump on the first ground frame**: a fresh jump press (scroll wheel),
  so no friction frame; the jump also needs 500 ms since the previous one.
- **Re-accelerate on the ground first**: sprint (285) or run into a wall at
  an angle ([surfaces](surfaces.md), wallspeed, about 345 sprinting) before
  the jump; any ground time costs friction but restores speed up to these
  ground limits.

OpenCJ's FPS history marks a bunny hop when ground contact between two
airborne phases lasts less than 250 ms.

## Ground speed and sprint

Top speeds: 190 forward or diagonal, 152 strafe-only, 133 backward, 285
sprinting (forward key needed). The air has no speed limit, so sprinting
into a jump starts it at 285. Sprint never runs out on OpenCJ: the engine
(opencj_onClientThink) moves a running sprint's start time up to each
command. Weapon `sprintDurationScale` cannot do this, because
BG_GetMaxSprintTime caps a sprint at 16383 ms, the 14-bit network width
of `sprintStartMaxLength`. The start time is sent in every snapshot, so the
client predicts the same full sprint. Bots cannot sprint in this engine, so
isolated fixtures cannot measure it.

## RPG push

OpenCJ applies `-push x aim direction` to the shooter's velocity after the
firing command's movement (64 u/s stock, 85 in tutorial runs; see
[opencj-systems](opencj-systems.md)). Looking down at pitch `p` (85 at most)
the upward part is `push x sin(p)` (63.8 at 85).

An upward push `u` applied while rising at `vz` adds
`(2 x vz x u + u^2) / (2 x effective gravity)` to the peak:

| Moment of the push (250 FPS) | Extra peak height, push 64 | push 85 |
| --- | --- | --- |
| At the apex (vz 0) | 2.7 | 4.8 |
| Just after takeoff (vz 247) | 23.7 | 32.7 |
| Just after a 550 u/s bounce | 49.5 | 66.9 |

So the push is worth most when vertical speed is highest. Firing in the
same command as the jump keeps both (the jump sets vz, the push is added
after the movement); a push applied on the ground a frame earlier is
overwritten by the jump's takeoff speed (from code). Fired backward-down, the
horizontal part `push x cos(p)` adds speed instead. The RPG fires from ADS,
which cuts air acceleration (see [strafing](strafing.md)).
