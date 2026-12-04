# Bounces, sliding, elevators and other surface effects

## Bounces

### Mechanism (code)

During a jump, when the air slide move bumps into something,
`PM_StepSlideMove` tries the step-up path: raise the hull by
`min(18, jump line - start z)`, slide again with the original velocity, then
trace down by the same amount. The **jump line** is `jumpOriginZ +
jump_height` (takeoff origin plus 39). If the down trace hits a plane that is
walkable or has normal z of at least 0.3, the hull is placed on it and
`PM_ProjectVelocity` redirects the velocity along that plane, keeping the
total speed. If the stepped path got further horizontally than the plain
slide, it is kept, and `Jump_ClampVelocity` limits the upward speed to
`sqrt(2 x 800 x (jump line - z))`. The next ground trace finds the steep
plane, sets "not on ground" and clears the jump flag, so the same jump cannot
bounce again (stock CoD4 has no double bounce; xoxor4d's "CoD4 double
bounce" research shows that patching out this clear allows it).

### Conditions (measured on 68.8 and 72.3 degree faces)

1. **The jump flag is set**: the player jumped and has not touched ground or
   a steep plane since. Walking off an edge never bounces (measured on both
   faces); neither does a second contact after a bounce.
2. **Contact below the jump line**: contact 60 units above it never
   bounced; contact just below it bounced with a tiny capped speed.
3. **Steep face**: normal z from 0.3 to under 0.7 (about 45.6 to 72.5
   degrees). Flatter is ground (a landing); steeper is rejected by the
   step-down gate.
4. **Falling slowly enough for the approach**: the redirect applies only
   when the vertical speed at contact is smaller than the horizontal speed
   into the face times `tan(angle)` (`PM_ProjectVelocity`'s condition; 2.6x
   for 68.8 degrees, 3.1x for 72.3). Measured: falling 805 u/s at 300 u/s
   into a 68.8 degree face did not bounce; 511 at 300 bounced.
5. **Hitting the face in the right frame**: the step-up path must find the
   face within one frame's movement. On a large 68.8 degree face 56-63 of 64
   contact phases bounced at every frame time from 2 to 8 ms. On a short 72.3
   degree face approached fast and flat (400 across, 150 down), 1-2 ms frames
   bounced in 37-45 of 64 phases but 3-8 ms only in 0-11; with a steeper fall
   (350 down) all frame times bounced in 36-62. This is why players switch to
   500 or 1000 FPS for small bounce faces, which OpenCJ counts as hax.

### Result

- **Speed kept, direction along the face**: head-on, vertical `|v| sin(angle)`
  and horizontal `|v| cos(angle)`. Measured: 434 -> 437 u/s leaving as
  (158 across, 407 up) on 68.8 degrees; 509 -> 511 leaving at 72.2 degrees on
  72.3 degrees. Steep faces turn most speed upward (72 degrees keeps about 30%
  horizontally, 56 degrees about 55%).
- **Height cap**: vertical speed at most `sqrt(1600 x (jump line - z))`;
  measured within 0.5 u/s on both faces (for example 244.2 -> 244, 351.6 ->
  352). The horizontal part is not raised to compensate; the excess is lost.
- **Peak after a capped bounce**: the cap assumes gravity 800, so the peak is
  `jump line + room x (800 / effective gravity - 1)`, where room is the line
  minus the contact height: +6.7% of the room at 250 and 125 (measured +12.5
  for a 186-unit room at 250), +20% at 333, 0 at 200, -4% and -7% at 166 and
  142, -20% at 500 and 1000. Uncapped, the peak is the contact height plus the
  usual rise for that vertical speed.
- So a bounce takes a player back to about **takeoff height + 39** at most,
  plus the FPS bonus; 333 during the rise after a capped bounce adds the most.
  Higher requires something after the clamp, such as the RPG push.
- Oblique approaches: only the horizontal speed into the face feeds the new
  vertical speed; speed along the face is scaled with the rest. Moving almost
  parallel to the face turns the redirect into a horizontal boost: sliding,
  below.

### Sliding (measured)

Players call it sliding: fall fast onto a bounce while moving along it
(parallel to its top edge), typically after hitting a wall that the bounce
leans against, and leave it much faster horizontally. It is the bounce
redirect at a grazing angle:

- Same path as a bounce: the jump flag must be set, the step-up finds the
  face, `PM_ProjectVelocity` redirects the velocity along it keeping the
  total speed, and the jump flag clears (one slide per jump; no slide
  without the flag, measured).
- Moving parallel to the face, the redirect has almost no speed into the
  face to turn upward, so the whole speed, fall speed included, comes out
  along the face: `(vx, vy, newZ) x |v| / |(vx, vy, newZ)|` with a small
  `newZ`. Measured in one 8 ms frame: (-498, -44, -936) -> (-1025, -91, -283),
  total speed 1061 -> 1067, the hull lifted about 8 units.
- It needs a slight drift **down the face** (away from its top edge). Exactly
  parallel or drifting towards the top it does not fire (the redirect is
  only applied when the projected vertical speed is negative, or the speed
  shrinks, or the player rises; a fall straight along the contour meets
  none of these).
- The window is narrow and depends on the ratio of fall speed to horizontal
  speed: the faster the fall relative to horizontal speed, the more drift is
  needed, and with too little horizontal speed nothing fires. This is why
  players say it needs 400+ u/s.

Measured on mp_mystic_v3 (hard route's last jump: a 72.3 degree bounce whose
top meets a vertical wall), 8 ms frames, horizontal speed after the slide
(best start position and direction; start speed in brackets):

| Horizontal speed, fall speed | Drift 20 deg | 10 | 5 | 2 | 0.5 | 0 or towards the top |
| --- | --- | --- | --- | --- | --- | --- |
| 300, 500 | 460 | 582 | 629 | 369 | no boost | no boost |
| 300, 900 | no | no | no | no | no | no |
| 400, 700 | 598 | 766 | 829 | 477 | no | no |
| 500, 700 | no | 801 | 874 | 899 | 902 | about 560 |
| 500, 900 | 742 | 950 | 1035 | 587 | no | no |
| 600, 900 | 773 | 990 | 1083 | 1108 | 1114 | about 670 |

- Drifts as small as 0.1-0.25 degrees fired at 500 u/s falling 700
  (-> 897); 0.01-0.05 did not.
- Starting 15-35 units from the wall, lower on the face, also slid (500 ->
  about 870), so the code does not need the wall. The wall's job is to line
  the player up parallel to the face (it removes the speed towards it) above
  the face's top. Hitting the wall in the air first and then dropping onto
  the face slid in 1 of 27 tested combinations (400 u/s at 20 degrees into
  the wall, falling 400 -> 601); air strafing towards the drift side is how a
  player sets the drift in practice (not measured).
- 3 ms frames gave the same boosts as 8 ms (for example 500, 900, 5 degrees:
  1030).
- Results depend on where in a frame the contact happens, like bounce
  contact; the table is the best of 10 start positions and both directions.

### FPS before and after the bounce (measured)

Falls from the apex of a 250 jump onto the face, 16 contact phases each, peak
relative to the jump line. Rise always at 333 unless stated.

| Fall FPS | 69 deg, drop 60, 250 u/s | 69 deg, drop 150, 350 u/s | 72 deg, drop 150, 350 u/s |
| --- | --- | --- | --- |
| 250 | +16.0 | +35.7 | +23.0 |
| 333 | +14.4 | +31.8 | no bounce |
| 125 | +16.0 | +35.8 | +34.6 |
| 200 | +17.0 | +37.9 | +36.5 |
| 166 | +17.6 | +39.6 | +37.9 |
| 142 | +18.1 | +40.7 | +38.9 |
| 500 or 1000 | +21.4 | no bounce | +45.5 |
| 250, last 40 units at 500 | +18.1 | +37.3 | +35.6 |
| 250, rising at 250 too | +7.6 | +15.6 | +4.1 |

Why: a frame time with stronger effective gravity (500/1000: 1000, 142:
857, 166: 833, 200: 800, against 750) gives more speed to redirect and,
falling more steeply, meets the face lower, which leaves more room under the
jump line and so a higher cap. Limits:

- Falling at 500/1000 throughout fails on longer drops (0 of 16 at 150 and
  300 units on the 69 degree face): the fall becomes too steep for the
  bounce condition. Switching for only the last part of the fall keeps the
  bounce (for example +38.6 instead of +19.7 on a 300 drop at 350 u/s).
- 142, 166 and 200 before the bounce gain less but rarely lose the bounce.
- Over the first 60 ms after the bounce, 500 or 1000 does not help (their
  gravity is stronger); the rise wants 333 (+20% of the room against 250).

Community practice matches: 500 (or 142/166) while falling onto or sliding
into the bounce, 333 for the rise. In OpenCJ these values make the run hax.

### A long standard-FPS bounce (measured, mp_mystic_v3 hard route)

Engine `Pmove` runs with the most-gaining aim each command, only 125, 250
and 333, no RPG (`jump_slowdownEnable 0` on this map). From the 2000
platform at (-2506, -34742) down about 715 units onto the 72.3 degree face
that faces -y (contact at z 1285, the bottom of the face), then about 1640
units east onto the 1880 platform (its west edge at x 0; the 1824 ledge
below it is a separate, easier target). Players write such plans as keys
plus FPS codes per strafe (1 = 125, 2 = 250, 3 = 333; "(3)" a brief 333
at the end), for example `WA32 WD2 | bounce | WA32 WD21(3)`.

- With the view snapping command by command (a jitter no player can do),
  plans reached the 1880 platform with a W+D prestrafe of about 0.43 s,
  then `WA32 WD32 WA2(3)` or `WA32 WD32 WA32(3)` through the 1.7 s fall
  (690-700 u/s at contact); after the bounce one long 333 strafe of about
  0.7 s for the rise, then 250 strafes and a 125 or short 333 ending
  (`WD32 WA3 WD321`, `WA3 WD2(3)`). Best landing margins: 21 and 8 units.
- With human turning (strafe switches swung at most 1500 deg/s and 30000
  deg/s², the median player's switch, see [strafing](strafing.md)) plans
  land too, and like Yocairo's own closest try (demo `mysticv3lol`,
  2026-12-04) they share these traits:
  - **Start spot**: about 70-90 units in from the platform's west end
    (-2436..-2450, -34737..-34747), looking about 55 degrees right
    (yaw -53..-57); a 333 W+A prestrafe of about 0.5 s turns the view
    105 degrees left (view only 0-10 degrees from the velocity, see
    [strafing](strafing.md)) and jumps at the platform's east edge with
    347-351 u/s. Starting at the west end and jumping early lost about
    100 units.
  - **Reach the end of the face**: the bounce must hit the face's east end
    (origin x -1598..-1605, the box overlapping the face up to x -1601),
    not its middle. 675-680 u/s at contact is enough there; 700 u/s at
    x -1640 still missed by 25. Where on the face matters more than speed.
  - **Switch keys just before the bounce** to the first after-bounce
    strafe (Yocairo 70 ms before, the solver 20 ms), so the rise strafe is
    already turning when the bounce happens.
  - **Few FPS changes**: the landing plans ran the whole approach at 333 and
    `2321` after the bounce (`WA run, WD3 WA3 WD32 | bounce | WA3 WD321`:
    WD 250 for about 1 s through the bounce, WA 333 0.54 s, WD 250 0.8 s
    then 125). Yocairo played `WA32 WD32 (WA2) | bounce | WA3 WD32` with
    the 333 carried over the last switch, landing 15 units short on the
    1824 ledge. Best human-turning margins: 29 and 1 unit; under 0.5 degree
    and 8 ms errors the best lands 7 times in 40.
- The same search with every strafe at 333 (125 still allowed at the end)
  reached only 550-560 u/s at contact and missed by about 570 units: above
  216 u/s 333 cannot push along the axis already travelled and only grows
  the other component (the [strafing](strafing.md) rounding rule), so the
  long strafes at 500-950 u/s need 250, and 125 at the end.
- After the bounce the vertical speed is at the cap (1076-1099 =
  `sqrt(1600 x (2039 - 1285))`) and the horizontal speed is 660-690: the
  speed along the face (+x, 570-600) plus about 345 u/s of the up-slope
  direction in +y. Approach speed beyond what the cap needs only helps
  through the part along the face.
- The 333 strafe right after the bounce mostly grows the sideways (+y)
  component (330 -> 520 u/s in 0.7 s, +x nearly flat); the later 250 and
  125 strafes turn it into the travel direction (+x 594 -> 848). Peak about
  2150; 333 through the whole rise would be about 40 units higher but gains
  too little speed at this speed, and every good plan left it after 0.7 s.
- The plan has almost no slack: run open loop (fixed phase lengths and aim
  offsets), random errors of 0.5 degrees of aim and 8 ms per phase land
  only 1 time in 40; in the search, changing the start yaw by a few degrees
  or a fall phase by tens of milliseconds usually lost the face altogether.
  Consistent landings therefore probably need corrections after the bounce
  for the bounce actually reached, as players make, not a fixed plan.

### A long drop onto a small face (solver, mp_mystic_v3 window jump)

The jump from the ring platform (top -6568) drops about 2550 units onto a
72.3 degree face (normal z 0.305) only 156 units wide and 100 tall (z -9143
to -9044), rises through a window whose sill is 184 units above the ring,
and lands about 3800 units further on. The private solver found a landing
(margin 15.5) without technique advice on 2026-12-04; a player has not
confirmed it yet.

- **Speed into the face**: falling about 1900 u/s at contact, the redirect
  needs roughly 600 u/s into the face (condition 4, 3.1x for 72.3 degrees).
  The landing plan spent the 2.7 s fall on five strafes
  (`WD3 WA32 WD2 WA2`) and met the face at 859 u/s horizontally, leaving
  with (577, 632, 1976).
- **Where on the face**: unprompted it hit the face's end toward the window
  and landing (origin x 17101 on a face ending at x 17086), like the hard
  route's bounce.
- **Rise at 333**: after the bounce it held 333 for 1.7 s (the window is
  only reachable with 333's higher peak, see Result above), then 250 for
  1.1 s and 125 only at the very end (Yocairo: distance bounces use 125
  only at the end), all one W+D strafe.
- **Fragile as a fixed plan**: with 0.5 degree aim and 8 ms timing errors it
  lands 0 times in 40; most errors lose the face itself after the long fall.
  Players correct during the fall; a fixed input plan cannot.

### A pit bounce between level platforms (solver, mp_mystic_v3 hard route)

The hard route starts on a 2256 platform facing another 2256 platform across
a pit about 730 units wide (floor 2064). Nothing in the gap can be stood on;
the only bounceable surfaces are 72.3 degree slopes along the bottom of the
pit's two side walls (normal (0, +-0.952, 0.305), z 2066-2114), parallel to
the direction of travel. The jump drops into the pit diagonally, bounces off
a side wall and rises back out onto the far platform. The private solver
found it without technique advice on 2026-12-04 in about 80 s; a player has
not confirmed the plan yet.

- **Same-height landings are a question of distance only**: a capped bounce
  (vertical speed `sqrt(1600 x room)`) rises back to the jump line, and at
  333 another 20% of the room. Contact at 2087 (room 208) left with vertical
  speed 578, exactly the cap, and peaked at 2338: 42 above the jump line,
  82 above the far platform's top.
- **A side wall turns sideways speed into height**: the speed into the wall
  (here +y) is redirected upward, the speed along it (+x, toward the far
  platform) is kept. So the approach heads diagonally at the wall:
  (153, 252) at the jump, (383, 190, 578) after the bounce.
- **Plan** (`WA run, WD2 | bounce | WA3 WD3 WA3`): start about 115 units from
  the platform's edge, a 0.35 s W+A prestrafe (294 u/s at the jump), one W+D
  strafe at 250 for the 1.08 s fall (468 u/s at contact), and three 333
  strafes through the 1.37 s after the bounce.
- **End of the face again**: the bounce hits the face's end toward the
  landing (origin x -7850 on a face ending at -7856), as on the hard route's
  long bounce and the window jump.
- **Forgiving for a bounce**: with 0.5 degree aim and 8 ms timing errors the
  fixed plan lands 30 times in 40. The fall is short and slow, so errors
  have little time to grow, unlike the long drops above (1 and 0 in 40).
- The two side walls mirror each other; either works.

### RPG on a bounce

The RPG push is added after the movement of the command that fires, so in
the bounce command it comes after the clamp and is not capped. Fired earlier,
it is part of the redirected, capped speed and can be lost; fired later, it
adds less height because vertical speed has dropped (see the RPG table in
[fps-height-landing](fps-height-landing.md)). OpenCJ's `rpgtiming` setting
reports early, perfect (same server time as the bounce) or late shots within
500 ms, and `rpgangle` calls pitch 85 (straight down as far as the game
allows) perfect.

### OpenCJ bounce detection

After each command `opencj_onClientMoveCommand` reports a bounce when the
jump flag has just cleared and vertical speed went up (and is not exactly
0): `CodeCallback_PlayerBounced` drives the FPS history marker, RPG timing and
height-goal measurement.

## Edge slides (ledge catches)

Players describe **edge sliding**: jumping onto the very edge of a platform
gives a large boost, like a slide. The engine path that produces a boost
there is the sliding redirect on a flat top (very likely the community move;
not confirmed against a recorded edge slide):

- During a jump (jump flag set), the hull hits the platform's side with the
  feet at most 18 units below its top and the top not above the jump line
  (takeoff + 39). The step-up path lifts the hull onto the top, right at the
  edge, and `PM_ProjectVelocity` redirects the velocity along the flat top.
- **Rising** at contact: the whole speed is kept and turned horizontal,
  `sqrt(h^2 + vz^2)`. Measured at 300 u/s: rising 100 -> 315, 160 -> 339,
  200 -> 359; at 200 u/s rising 200 -> 281; at 450 rising 200 -> 491. The
  same at 3, 4 and 8 ms frames.
- **Falling** at contact: the velocity is unchanged (no conversion), but the
  landing is soft more often than on flat ground.
- **The landing cut** still applies when the impact speed
  `sqrt(vz^2 - 1600 x rise)` is 139 or more, where rise is how far the step
  lifted the hull: catching deep below the top is soft, catching just under
  it is not. Measured with a 6-unit lift the cut starts at a rise speed of
  about 180 (300 -> 233 instead of 348), with a 14-unit lift at about 220;
  falling at 150 onto a ledge 4-16 units up kept the full speed, flat ground
  cut it to 201.
- Example from the formula (333, takeoff 250 u/s, effective gravity 667): a
  platform 36 units above the takeoff floor is caught with an impact under
  139 at every contact depth, and a sprint at 285 leaves the edge at about
  310-345 u/s (deeper catches give more), while landing on top normally keeps only the 285. On a 30-unit
  platform only catches 12-18 units below the top stay under the cut.
- Without the jump flag (walked off, or after a bounce or steep contact)
  there is no air step-up and the player hits the side and falls.
- Jumping on the first ground frame afterwards keeps the boosted speed, as in
  a soft-landing bunny hop.

Axis-aligned brush edges are hard corners for the player hull: standing or
landing with the hull centre up to 15 units past the edge is an ordinary flat
landing (measured; no slope, no slide). The engine traces the player as a
rounded capsule only against mesh collision (patches, terrain, models;
`CM_TraceSphereThroughEdge`), where an edge can present a slanted normal;
none of the 300 straight platform edges scanned on mp_mystic_v3 did.

The edge slide was measured from placed states (hull just outside the face,
given speeds), not from a full jump run up to a ledge.

## Steep faces

Not to be confused with sliding (above), which players use for the boost.

- **Steep faces** (normal z under 0.7): the ground trace reports "not on
  ground" with a ground plane, so the player is in air movement: no friction,
  velocity clipped along the plane, gravity pulling along it. Speed is kept
  and grows downhill; there is no landing slowdown while on it. Touching one
  clears the jump flag (no bounce later in that jump) and jumping is not
  possible from it (code-derived).
- **Leaving a steep face** onto walkable ground is a landing: if the vertical part
  of the impact is 139 u/s or more, the 0.67 landing cut applies.
- **Slick surfaces** (`slick` surface flag): walkable but without ground
  friction; the player keeps speed while walking and can jump normally.
- Sliding down a steep face was not measured in the lab; its behaviour
  follows from the ground trace, friction and air move code.

### Running into a steep face

Walking or sprinting from flat ground into a steep face throws the player up
it: the walking step-down projects the horizontal speed along the face,
then gravity takes over and the player slides back. Measured rise on a 72.3
degree face (mp_mystic_v3): walking 17-30 units, sprinting 37-64; on a 46
degree terrain face (mp_meadow): walking 26-36, sprinting 59-78 at 2-8 ms
frames. Some runs end resting on the face. A 69.4 degree face on
mp_mountain_jump gave nothing from its foot.

### 1000 FPS on faces just past walkable

On terrain faces of 45.6-46.1 degrees (normal z 0.694-0.700, just under the
walkable 0.7) on mp_meadow, holding W uphill for 2 s:

| Frame time | Walking | Sprinting |
| --- | --- | --- |
| 1 ms (1000 FPS) | held position or climbed: +40 to +91 units | +17 to +72 |
| 2-8 ms | slid down 22-72 units | slid down 18-72 units |

Running in from the foot, 1 ms reached 97 units up the face against 26-78
for the other frame times. The 1 ms rounding (see the rest quirk in
[fps-height-landing](fps-height-landing.md)) keeps the downhill slide from
starting, so contact with the steep triangles does not pull the player
back while walking triangles carry them up. Measured only on this terrain;
on 69-72 degree faces no frame time climbs.

## Walls (wallspeed)

**On the ground**: running into an axis-aligned wall with the view turned
into it raises the speed along the wall. The wall removes the into-wall
part of the velocity while ground acceleration keeps adding up to the wish
speed along the wish direction, so the along-wall speed settles near
`wish speed / cos(angle)` against friction. Measured along a wall on
mp_killhouse, 2 s:

| View into the wall | 0 | 15 | 30 | 35-40 (best) | 45 | 60 | 75 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Walking (u/s) | 190 | 196 | 218 | 225-229 | 190-209 | 126-145 | 4-7 |
| Sprinting | 285 | 295 | 324-327 | 344-346 | 300-319 | 203-222 | 9-110 |

Frame time barely matters (3, 4 and 8 ms within a few units). Jumping out of
a wall run starts the jump with that speed.

**In the air** an axis wall keeps the velocity on its axis, so every frame
can add +1: see [strafing](strafing.md).

## Elevators

`PM_GroundTrace` traces the hull 0.25 units down. If that trace is all-solid
(the hull overlaps solid at both ends), the stock correction tries 26 small
offsets in order (`CorrectSolidDeltas`: first 1 unit up, then 1 up with 1
sideways, then sideways and down combinations), moves to the first free one
and traces 1.25 units down to settle. When only the upward offsets are free,
as when the hull is wedged into a corner, slot or brush seam, the player ends
up to 1 unit higher each command while the overlap keeps recurring: an
elevator. The climb rate per second therefore scales with commands per
second (code-derived, not measured).

OpenCJ gates the correction per player (`Ext_IsPlayerAllowedToEle`): when
elevators are not allowed the correction is skipped and the player stays
stuck instead of rising, and scripts get one `CodeCallback_OnElevate` per
attempt. See [opencj-systems](opencj-systems.md) for the allowance rules.
Mappers prevent accidental elevators by closing gaps narrower than the hull
near routes.

## Edges, steps and walls

- Walking steps up to 18 units automatically (10 prone); in a jump the air
  step-up stops at the jump line ([fps-height-landing](fps-height-landing.md)).
- The hull is an axis-aligned 30x30 box: it can stand with any part over an
  edge, and diagonal routes meet edges with a hull corner first.
- Walls: OpenCJ's server adds a small push away from a wall hit twice in one
  move so players do not stick at large coordinates (`OpenCJ_StickyWallRecovery`).

## Ladders

Jumping off a ladder keeps 75% of the jump's vertical speed and sets the
horizontal speed to 128 away from the ladder (reflected when looking into
it). Ladder climbing speed and ladder-to-bounce combinations were not
measured.

## Mantling

`mantle_enable` is 1 and `Pmove` runs `Mantle_Check`; OpenCJ does not turn
it off. Mantling can move a player onto a ledge that a jump alone would not
reach. Its height range and CJ uses were not analysed here.
