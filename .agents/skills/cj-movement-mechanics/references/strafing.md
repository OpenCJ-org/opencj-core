# Air strafing

## What the engine does

Each air frame `PM_Accelerate` adds up to `a = 190 x frame seconds` along the
wish direction, but only as much as keeps `velocity . wishdir <= 190`
([engine-frame](engine-frame.md)). The keys only choose the wish direction
relative to the view (W along it, W+A 45 degrees left, A 90 degrees left);
the wish speed is 190 for every combination. Measured: W, W+A and A give
identical gains at every speed, heading and FPS once the view offset is
shifted by 45 or 90 degrees. Without keys nothing is added; W alone does
nothing once the speed along the view exceeds 190.

**Without rounding** (reference only) the best wish direction is
`theta* = acos((190 - a) / speed)` from the velocity, and speed grows by
about `190^2 / speed` per second: 41 degrees and 144 u/s per second at
250 u/s, 54 and 113 at 320, 65 and 80 at 450, 72 and 60 at 600. Narrower
than `theta*` the gain collapses quickly (too little is added); wider costs
little. A held view loses the angle as the velocity turns, so players turn
the mouse with the strafe.

## Rounding decides the gain

Velocity components are whole numbers after every frame, so each frame the
velocity changes by `(round(ax), round(ay))`, where `(ax, ay)` is the true
acceleration. Below 125 FPS `a` is under 1.5, so each axis changes by -1, 0
or +1 per frame (at 8 ms a 2 is only possible almost exactly on an axis).

| Frame ms (FPS) | a per frame | Axis window `acos(0.5/a)` | Pushes along an axis up to |
| --- | --- | --- | --- |
| 1, 2 (1000, 500) | 0.19, 0.38 | none | never: **no air acceleration at all** |
| 3 (333) | 0.57 | 28.7 degrees | 216 u/s |
| 4 (250) | 0.76 | 48.9 | 288 |
| 5 (200) | 0.95 | 58.2 | 359 |
| 6 (166) | 1.14 | 64.0 | 431 |
| 7 (142) | 1.33 | 67.9 | 502 |
| 8 (125) | 1.52 | 70.8 | 573 |

A +1 on an axis needs both:

1. the wish direction within the **axis window** of that axis (otherwise its
   share of `a` is under 0.5 and rounds away), and
2. the wish direction at least `theta*` from the velocity (otherwise the
   `velocity . wishdir <= 190` limit cuts `a` and the share rounds away).

Each successful +1 adds about `cos(angle between that axis and the
velocity)` to the speed, so the ceiling is roughly one unit per frame: 333
can gain up to about 330 u/s per second, 125 about 125 per axis (it can step
both axes at once, about 177 at 45 degrees).

Consequences, all visible in the measurements below:

- 500 and 1000 FPS cannot strafe at all; neither can any FPS of 250 or
  higher while ADS or leaning (air acceleration then uses 100 instead of
  190, giving `a` of 0.4 or less at 4 ms). Measured with a forced lean at
  320 u/s: 141 -> 0 at 250, 141 -> 67 at 125.
- Moving along a world axis, the useful step is on that axis, which needs a
  narrow wish angle; it is possible only below the speeds in the table.
  Above them, only the perpendicular axis steps, and its gain grows with how
  far the velocity has already turned (about `sin(heading)` per frame).
- Turning towards the next axis, the perpendicular step stops once the
  heading passes about `90 + window - theta*`: 333 stops about 25 degrees
  before the next axis at 320 u/s and 35-43 degrees before it at 450-600;
  250 stops about 5 degrees before it at 320 and 15-25 at 450-600.
- An independent model of only these two rules (`PM_Accelerate` plus
  per-axis rounding) reproduces 453 of the 456 engine cells below to within
  1 u/s per second. Nothing else in the engine affects air acceleration.

## Rounding-aware best angle

Within one command the rounded result is constant between the wish angles
where a component crosses a rounding boundary: with a full step `a`, where
`component + a cos(yaw) = m + 0.5` (x) or `component + a sin(yaw) = m + 0.5`
(y). Between the no-gain angle `acos(wishspeed / speed)` and `theta*` the
`velocity . wishdir <= wishspeed` limit shortens the step, so the result there
depends on the step length as well; that band is under a degree wide at
strafing speeds and a few samples cover it. Scoring one angle per full-step
interval plus those samples with the engine's own `PM_Accelerate` and
`Sys_SnapVector` finds the best rounded speed of the command exactly, in about
2 microseconds (tutorial autostrafe, `server-ext/opencj_autostrafe.cpp`).
Measured with full `Pmove` over 400 cells (speeds 250-900, ten headings,
333/250/200/125, both sides): never below the best view found by a 0.05-degree
sweep, above it in 9 cells whose winning window is narrower than the sweep.

- The textbook `theta*` is the lower edge of the full-step range, not a safe
  aim: just below it the step is shortened and rounds differently after a
  tiny turn. Many angles above it usually tie. Prefer a point a margin (a
  quarter degree) above the edge: a zero-width sample just below `theta*`
  otherwise wins a closest-to-`theta*` tie-break, and the next command, made
  from a view that turned with it, falls into the shortened band.
- The angle that adds nothing is a valid candidate: when every real step
  rounds to a loss, no step is best.
- A view just inside `theta*` is a prediction cliff at 250 and 333: the
  shortened step rounds away, so a client predicting from that view gains
  nothing while a server steering along a better direction gains, and the
  client's speed stands still between snapshots and jumps with each. Aim a
  view that can be off by up to x degrees at least x beyond `theta*`.
- The velocity turns by about 0.17 degrees per command at 250 and 320 u/s, so
  a view that should give the next command the same angle relative to the
  velocity must lead the choice by that turn.
- Held W+A from 320 u/s along an axis for 1 s, best angle every command:
  463 u/s at 333, 428 at 125 and 406 at 250 (250 starts above its 288 u/s
  axis limit, so only the perpendicular axis steps at first).

## Measured gain by FPS, speed and heading

Engine `Pmove`, 60 ms horizon, best constant view offset, view turning with
the velocity, W+A left strafe. Heading is measured from the world axis the
velocity is turning away from (0) towards the next axis (90). A right strafe
at heading `h` equals a left strafe at `90 - h`. Values in u/s gained per
second; bold is the best of all frame times, including hax ones.

**250 u/s**

| Heading | 333 | 250 | 200 | 166 | 142 | 125 |
| --- | --- | --- | --- | --- | --- | --- |
| 0 | 13 | **257** | 205 | 170 | 145 | 127 |
| 10 | 70 | 50 | **234** | 195 | 167 | 146 |
| 20 | 126 | 92 | 73 | 150 | **184** | 161 |
| 30 | **176** | 130 | 103 | 86 | 73 | 131 |
| 40 | **222** | 165 | 131 | 109 | 93 | 165 |
| 50 | **261** | 194 | 155 | 129 | 110 | 195 |
| 60 | **292** | 218 | 174 | 145 | 124 | 109 |
| 70 | **314** | 236 | 188 | 157 | 94 | 82 |
| 80 | 0 | **246** | 169 | 140 | 120 | 106 |
| 85 | 0 | **249** | 187 | 155 | 133 | 116 |

**320 u/s**

| Heading | 333 | 250 | 200 | 166 | 142 | 125 |
| --- | --- | --- | --- | --- | --- | --- |
| 0 | 10 | 6 | **204** | 169 | 145 | 126 |
| 10 | 68 | 49 | 39 | 32 | **167** | 146 |
| 20 | **122** | 90 | 71 | 59 | 50 | 90 |
| 30 | **174** | 129 | 103 | 85 | 73 | 130 |
| 40 | **220** | 164 | 131 | 109 | 93 | 164 |
| 50 | **259** | 194 | 155 | 129 | 110 | 96 |
| 60 | **291** | 218 | 174 | 145 | 56 | 51 |
| 70 | 0 | **236** | 126 | 104 | 89 | 78 |
| 80 | 0 | **210** | 167 | 138 | 118 | 103 |
| 85 | 0 | 0 | **186** | 154 | 132 | 115 |

**450 u/s**

| Heading | 333 | 250 | 200 | 166 | 142 | 125 |
| --- | --- | --- | --- | --- | --- | --- |
| 0 | 7 | 4 | 3 | 2 | **144** | 126 |
| 10 | **65** | 47 | 37 | 31 | 26 | 48 |
| 20 | **120** | 89 | 71 | 59 | 50 | 89 |
| 30 | **172** | 128 | 102 | 85 | 72 | 128 |
| 40 | **218** | 163 | 130 | 108 | 93 | 81 |
| 50 | **258** | 193 | 154 | 87 | 30 | 18 |
| 60 | 0 | **218** | 78 | 64 | 55 | 48 |
| 70 | 0 | **156** | 124 | 103 | 88 | 76 |
| 80 | 0 | 0 | **166** | 138 | 118 | 103 |
| 85 | 0 | 0 | 0 | **154** | 132 | 115 |

**600 u/s**

| Heading | 333 | 250 | 200 | 166 | 142 | 125 |
| --- | --- | --- | --- | --- | --- | --- |
| 0 | **6** | 3 | 2 | 1 | 1 | 3 |
| 10 | **63** | 46 | 37 | 30 | 26 | 46 |
| 20 | **119** | 88 | 70 | 58 | 50 | 88 |
| 30 | **171** | 127 | 101 | 84 | 72 | 63 |
| 40 | **218** | 162 | 130 | 108 | 72 | 0 |
| 50 | 0 | **193** | 39 | 23 | 20 | 17 |
| 60 | 0 | **97** | 77 | 64 | 54 | 47 |
| 70 | 0 | 0 | **123** | 102 | 87 | 76 |
| 80 | 0 | 0 | 0 | **137** | 117 | 103 |
| 85 | 0 | 0 | 0 | 0 | **131** | 115 |

A longer 240 ms horizon (the velocity turns about 20 degrees) gives the same
picture averaged over the turn; for example at 320 u/s starting on an axis:
333 41, 250 23, 200 73, 166 155, 142 153, 125 130; starting at 45 degrees:
333 253, 250 187, 125 91.

## Choosing FPS while strafing

Among the standard values 125, 250 and 333:

- **Leaving an axis**: exactly on the axis, 250 below about 288 u/s and 125
  above it; then 125 for the first 10-20 degrees at 250-320 u/s. At 450 u/s
  and faster the 125 band shrinks to the axis itself and 333 takes over
  from about 10 degrees.
- **Middle of the turn** (about 20-60 degrees): 333, by a wide margin, up to
  high speed. This is also the height FPS, so a 333 strafe costs nothing
  vertically.
- **Approaching the next axis**: 333 stops first (earlier at higher speed),
  then 250 is best until its own cut-off, then 125.
- **Very high speed** (600+): only narrow heading bands still gain; 333 to
  about 45 degrees, 250 to about 60. Over a long jump at 500-950 u/s,
  strafes that switch from 333 to 250 (`32` in players' notation) gain far
  more than 333 alone (690-700 against 550-560 u/s after a 1.7 s fall,
  [surfaces](surfaces.md)); 333 there mostly grows the sideways component,
  which a later 250 or 125 strafe turns into the travel direction.

The intermediate frame times fill the gaps between these windows. Their
axis windows lie between 250's (48.9 degrees) and 125's (70.8), so on and
just off an axis they are best at speeds where 250 has stopped but 125 is
slower: 200 on the axis at about 290-360 u/s (204 against 126 for 125 at
320 u/s) and at 5-10 degrees from it below that, 166 and 142 a little
further out (for example 142 at 10 degrees,
320 u/s: 167). Players use 200 briefly between their 250 and 125 phases for
this; OpenCJ classifies these values as hax.

Because every strafe turns the velocity and each strafe switch flips the
turning direction relative to the nearest axis, the best FPS changes within
one strafe and at each switch. That is why players bind FPS switches and why
OpenCJ's tutorial auto FPS re-evaluates every command (sequences such as
333-250-333-250-125). The hax values 142-200 win specific bands (for example
200 on an axis at 250-360 u/s); see [opencj-systems](opencj-systems.md) for
how OpenCJ classifies them. Community advice ("125 for straight axis jumps,
250 when 10-40 degrees off") matches the leaving-an-axis rows at moderate
speed but misses how strong 333 is mid-turn.

Best rate by view direction (the FPS wheel's zones, measured with the engine's
own `Pmove` by `dev-tools/tests/run-fps-wheel-zones.py`): a player holds one
strafe angle and only switches the frame rate, so compare the rates at the same
strafe, not each at its own best angle, which overstates the rates whose best
angle the player is not holding. Exactly at the textbook angle `theta*` the step
is cut short and comparisons mislead; players hold 0-4 degrees outside it (demos,
less at higher speed). Measured over 48 ms with the strafe held 0.5, 2, 4 and 7
degrees outside `theta*`, for W+A in view degrees past the map axis just turned
past:

| Edge | 350-450 u/s | 600 u/s | 800 u/s | 1000 u/s | 1300 u/s |
| --- | --- | --- | --- | --- | --- |
| 250 to 125 | 2.5-3 | 3 | 3 | 3.5 | 3.5 |
| 125 to 333 | 26 | 26-32.5 | 31-36 | 34-36 | 36, then 250 to 36.5-43 |
| 333 to 250 | 73 | 73 | 73.5 | 73.5 | 73.5 |

Edges set by the rounding of the push itself depend on the view alone. The 125
to 333 edge depends on how much each rounded step adds to speed, which depends on
the velocity's direction relative to the view; that angle grows with speed
(`theta*` is 57 degrees at 350 u/s and 79 at 1000), so the edge moves about 10
degrees and, at 600-1000 u/s, a few degrees with the strafe angle as well.
Between about 26 and 35 degrees at 800-1000 u/s no rate gains: every rate loses
a little (125 least) and the speed only rises again once the turn reaches 333's
zone, so a strafe must keep turning through it; holding the view still there
stalls at every rate. The FPS wheel draws that range dark rather than as 125,
and tutorial autostrafe keeps turning onto a near axis there
([tutorial mode](../../../../docs/reference/gameplay/tutorial-mode.md)). A zone map measured at 450 u/s matches the engine's best rate
within 0.1 u/s per second from 350 to 600 u/s and one measured at 1000 u/s within
0.2 from 800 to 1300 u/s; a single map for all speeds loses 2-4 u/s per second
above 800 u/s. A per-axis rounding model in Python reproduces the engine up to
about 600 u/s but agrees with it on only 86-89% of directions above that, so the
strip is drawn from engine measurements.

The two 250 zones, 250+ and 250- (other CJ tools call them 250 and 251): at 250 FPS each frame adds
0.76 u/s, and each world axis only changes when its share rounds to a whole step
(half a unit or more). While the wish direction is more than 48.9 degrees from the
axis the velocity is leaving, only the axis it is turning towards steps: all new
speed (250+, the speed-gain zone). Within about 4 degrees of 45 degrees from both
axes, both step: the new axis gains and the old one loses a unit (250-, the
transfer zone); speed still rises, less, and the velocity turns faster. Past that
only the old axis steps and 250 loses speed. The zones depend on the wish
direction alone, so on view angle and keys, not on speed: for W+A the transfer
zone is 86.5-92.5 degrees of view yaw in each quarter turn (Dorobot's table:
86.9-94.5). In runs that allow hax FPS, 200 wins the next 10 degrees (92-102).

## Strafing along a wall (air wallspeed)

Against an axis-aligned wall the perpendicular step is clipped away, so the
velocity stays on the axis and every frame can add +1 along it: the gain is
exactly the frame rate in u/s per second, up to the axis limit in the
window table (measured: 142.9 at 142 FPS up to 450 u/s and beyond, 125 at
125 FPS, 166.7 at 166, 200 at 200 FPS while under 359 u/s; 333 and 250 get
nothing above 216 and 288). It helps 142-200 at speeds where their free
strafe has collapsed (142 at 450 u/s: 143 against 54 without the wall); at
125 it equals free strafing. Ground wallspeed is a separate, larger effect
([surfaces](surfaces.md)).

## How fast players switch strafes (measured)

From 533 strafe switches in 88 client demos (mp_sb10 collection, many
players, per-frame archives): the view swings a median 56 degrees in 79 ms
(p90 75 degrees, 103 ms), peaking at a median 1304 deg/s (p90 1809, p98
2609). Easing in and out over that time is about 30000-40000 deg/s². A
search that may snap the view every command gains a few u/s per strafe from
the rounding (204-215 instead of 180-197 u/s per second at 450-700 u/s) and
plans no player can play; model human switches instead.

## Ground prestrafe at 333 (measured)

Holding W+A (or W+D) from rest and turning the view with the strafe reaches
about 350 u/s in 0.5 s; the best view stays only 0-10 degrees from the
velocity, so the wish direction is 35-45 degrees to the side and the view
turns about 105 degrees in that time. The
mirror (wish direction on the far side of the velocity, view turning away)
gains as much but ends looking sideways. Running with W alone stops at the
sprint speed, 285-290 u/s. A narrow platform limits the curve, so the start
spot is part of the technique.

How the mouse moves in that prestrafe (measured from a player's demo,
three nearly identical tries): one way only, never back; the turn rate grows
almost evenly from rest to about 330 deg/s over 0.4 s and then stays there
until the jump. The view starts 35-40 degrees from the velocity and ends
5-10 degrees past it. Picking the best angle every command instead wobbles
back and forth at low speed, which looks robotic.

The view pitch does not change movement: Pmove flattens the forward and
side directions before using them, so the same inputs with another pitch
move exactly alike. Players look down while jumping (about 45 degrees down
in the prestrafe, the bounce kept in the lower part of the view during the
fall, then the landing).

## Strafe styles

Air physics cannot tell the styles apart: only the wish direction relative
to the velocity counts. They differ in the view and mouse movement needed to
hold the wide angle:

- **Fullbeat**: W+A and W+D phases; wish direction 45 degrees from the view,
  so the view stays between the velocity and the wish direction.
- **Halfbeat**: a diagonal phase, then the opposite single strafe key without
  W (WA -> D -> WA, or WD -> A -> WD, also with S). With A or D alone the
  wish direction is 90 degrees from the view, so the same acceleration needs
  the view 45 degrees further towards the other side. OpenCJ treats halfbeat
  as an easier mode: unless `!allowhalfbeat`, the single-key phase may gain
  no more than W+D (or W+A) would at the same view angle
  ([opencj-systems](opencj-systems.md)).
- **Invert**: A and D only, alternating.
- **Parastrafe**: OpenCJ's FPS history notation `332` for an opening 333
  strafe kept across the first switch before going to 250.

## Not measured here

Ground strafing (prestrafe) above 190 or 285, the client's own frame-time
jitter, and human mouse precision. Strafe tables assume an exact constant
offset per command; a human approximates it.
