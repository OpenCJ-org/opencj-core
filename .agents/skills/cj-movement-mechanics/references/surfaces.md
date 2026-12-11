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
  Higher requires something after the clamp, such as the RPG push, or more
  face above the contact (see "Tall faces: the cap leaks" below).
- Oblique approaches: only the horizontal speed into the face feeds the new
  vertical speed; speed along the face is scaled with the rest, by
  `|v| / |(vx, vy, newZ)|`. On a steep face `newZ` grows several times faster
  than the speed into the face, so extra speed into it shrinks the speed
  along it, while the vertical gain it buys is cut by the height cap. When
  speed along the face carries the route on, keep the speed into it low at
  contact and turn the strafe along the face at or after contact (engine
  replay, a 72-degree face: 550 units/s along the face against 420 after
  holding 333 toward a checkpoint beyond it). Moving almost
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

### Long bounces at standard FPS (125, 250 and 333)

General rules found while planning long bounces with only 125, 250 and 333
(engine `Pmove`, human-like turning):

- **Strafe FPS on long strafes**: at 500-950 u/s an approach strafe needs
  250 (above 216 u/s 333 cannot push along the axis already travelled and
  only grows the other component, see [strafing](strafing.md)); 125 belongs
  at the very end. Plans with every strafe at 333 arrive far slower.
- **Where on the face matters more than speed**: a bounce at the face's end
  toward the landing beats a faster bounce in its middle, because the
  bounce keeps the position along the face.
- **Switch keys just before the bounce** to the first after-bounce strafe,
  so the rise strafe is already turning when the bounce happens.
- **Speed into the face on long drops**: condition 4 above sets the
  minimum; falling about 1900 u/s onto a 72.3 degree face needs roughly
  600 u/s into it.
- **After a capped bounce** the horizontal speed is the speed along the
  face plus the up-slope share (about 30% of the speed on 72 degrees).
  Approach speed beyond what the cap needs only helps through the part
  along the face.
- **Turning after the bounce**: a 333 strafe right after the bounce mostly
  grows the component perpendicular to the travelled axis; later 250 and
  125 strafes turn the speed into the travel direction. While the velocity
  points well away from an axis, a strafe pushes that axis about every
  frame: about +330 u/s per second at 333 and +250 at 250.
- **Same-height landings**: a capped bounce rises back to the jump line,
  and 333 during the rise adds 20% of the room, so a landing at takeoff
  height is limited by distance, not height.
- **Side walls**: on a steep face along the direction of travel (a pit's
  side wall), the speed into the wall becomes height and the speed along it
  is kept, so the approach heads diagonally at the wall.
- **Landing up the slope**: a head-on bounce leaves with only the up-slope
  share, about 300-340 u/s on 72 degrees after a capped bounce whatever the
  approach speed. Meeting the face moving mostly along it keeps that speed,
  and one strafe after the bounce turns it toward the landing (the axis
  rule above), which carries much further.
- **Fixed plans are fragile on long falls**: with 0.5 degree aim and 8 ms
  timing errors, a plan run open loop rarely lands after a long fall (most
  errors lose the face), while a short, slow fall onto the face tolerates
  them. Players correct during the fall; a fixed input plan cannot.

### Oblique approaches (measured)

Falls onto a 68.8 and a 72.3 degree brush face, turned 0-80 degrees away
from straight up the face, 16 contact phases each, at 3, 4 and 8 ms frames:

- **Height is not lost while the cap applies.** The capped vertical speed
  stays within about 15 u/s from head-on to 60 degrees; only an uncapped
  bounce gives most height head-on (68.8 degrees, 450 across, falling 400:
  639 u/s up head-on, 536 at 60 degrees).
- **Horizontal speed after the bounce grows with the angle**, because the
  speed along the face is kept. 68.8 degrees, capped, horizontal speed out:

  | Approach (across, fall) | Head-on | 30 deg | 50 deg | 60 deg |
  | --- | --- | --- | --- | --- |
  | 450, 400 | 248 | 279 | 351 | 415 |
  | 600, 700 | 364 | 411 | 519 | no bounce |

- **The limit is condition 4 above** with only the speed into the face:
  falling slower than `speed x cos(angle) x tan(face angle)`. Near that limit
  the contact phase decides (some phases bounce, some do not).
- **Short faces punish angles.** On a short 72.3 degree face the share of
  phases that bounced fell from 13/16 head-on to 8/16 at 50 degrees and 4/16
  at 60 (450 across, falling 400, 4 ms); on the large 68.8 degree face it
  stayed at 14-16/16 up to 60 degrees.

### Keys on the contact frame (measured)

Holding a key on the contact frame (or the two frames before it as well),
compared with the same fall without input, both faces:

- **Towards the face: no effect at all.** Air acceleration only adds speed
  while the velocity along the wish direction is under the wish speed (190),
  and a player meeting a bounce is faster than that into it.
- **Along the face:** +1 to +6 u/s along it (the acceleration itself).
- **Away from the face: only harmful.** Over three frames it lost far more
  bounces than it gained (58 against 16 in the sweep) and cost up to 190
  units of height on falls near the limit.

### Crouching in the air (measured)

- Crouch works in the air: the hull top drops from 70 to 50 at once; the
  feet stay where they are (no leg lift).
- Bounces are identical crouched and standing (success, vertical and
  horizontal speed, peak) on both faces. Only a bounce under a low ceiling
  could differ, because the step-up needs 18 units above the hull (not
  measured: no such geometry found).
- Landing crouched keeps the same 0.67 cut (350 -> 234), and a jump pressed
  on the first ground frame while still crouched is refused (no bunny hop).
  Releasing crouch two frames before the landing hops normally.

### Tall faces: the cap leaks (measured)

The cap only limits the vertical speed of the bounce command. After a
capped bounce the velocity still points partly into the face, and the jump
flag is cleared, so if the face continues above the contact the hull keeps
meeting it on the way up and each contact clips more speed into height,
uncapped (the clipping in the next section).

Falls onto a 68.8, a 70.0 and a 72.3 degree face with 60 units of face above
the contact, 8 ms frames, 8 contact phases each (all bounced and all touched
the face again): peak above the jump line, against about +2 to +5 normally
(the FPS bonus):

| Approach (across, fall) | 68.8 deg | 70.0 deg | 72.3 deg |
| --- | --- | --- | --- |
| 300, 150 | +9 to +10 | +8 to +10 | +5 to +6 |
| 300, 400 | +18 to +21 | +17 to +20 | +11 to +12 |
| 450, 150 | +14 to +18 | +13 to +17 | +9 to +10 |
| 450, 400 | +22 to +27 | +21 to +25 | +14 to +16 |
| 600, 150 | +20 to +26 | +17 to +25 | +12 to +16 |
| 600, 400 | +28 to +34 | +26 to +32 | +18 to +21 |

The range is over 20-60 units of room at the start. 3 and 4 ms frames give
similar extras. A contact near the top of the face gets only the normal
peak (the earlier cap measurements), so on a tall bounce a lower contact
gains twice: more room under the jump line and more face above.

### Steep faces without a bounce: uncapped clipping (measured)

When no bounce can fire, a steep face still turns speed into height through
ordinary wall clipping (`PM_ClipVelocity`), which keeps no total speed but
has no height cap. No bounce fires after a bounce (the jump flag is
cleared), when the contact is above the jump line (identical results in all
576 paired trials), or on faces steeper than about 72.5 degrees (normal z
under 0.3, rejected by the step-down) even straight from a jump.

Extra height over the same flight without the face, rising 250 u/s at
contact (just after a jump), 8 ms frames, 17 faces on five maps:

| Face | 300 u/s into it | 450 | 600 |
| --- | --- | --- | --- |
| 69 deg (after a bounce or above the line) | +24 | +45 | +70 |
| 72 deg (after a bounce or above the line) | +20 | +37 | +56 |
| 75 deg (always) | +18 | +32 | +48 |
| 80 deg (always) | +13 | +22 | +32 |
| 85 deg (always) | +7 | +11 | +15 |

- 3 ms frames give about 10% more; rising 150 gives about two thirds;
  contact while level or falling gives nothing.
- It costs nearly all horizontal speed: the player peaks almost still,
  against or over the face. Every contact phase tested worked.

### RPG on a bounce

The RPG push is added after the movement of the command that fires, so in
the bounce command it comes after the clamp and is not capped. Fired earlier,
it is part of the redirected, capped speed and can be lost; fired later, it
adds less height because vertical speed has dropped (see the RPG table in
[fps-height-landing](fps-height-landing.md)).

Measured with `Pmove` (straight approaches without keys, push 64 at pitch 85,
faces of 68.8 and 72.3 degrees, 3, 4 and 8 ms frames):

- Early by any amount, even one frame, loses 88-107 units of peak height on
  an uncapped bounce and 31-35 on a capped one (60 units of room), plus 11-23
  u/s of horizontal speed; a few early shots lose the bounce.
- Late loses height in proportion to time, the same at every FPS: about
  0.064 units per ms (push x time; 1 unit at 16 ms, 4 at 64), plus about 0.25
  u/s of horizontal speed per ms on an uncapped bounce. One late frame costs
  2.7 times more at 125 FPS than at 333.
- On a capped bounce the shot in the bounce command adds upward speed that
  the face contact of the next command partly turns into horizontal speed:
  one frame late gives 3-9 units more height but about 25 u/s less horizontal
  speed. Perfect gives the most speed, slightly late the most height.

OpenCJ's `rpgtiming` setting reports early, perfect (same command time as the
bounce) or late shots within 500 ms, late ones coloured by milliseconds
(16/32/64), and `rpgangle` calls pitch 85 (straight down as far as the game
allows) perfect; jump stats show both after a bounce jump.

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
landing (measured; no slope, no slide). Mesh edges differ (next section).

### Edges of patches, terrain and models (measured)

The engine traces the player as a capsule of radius 15.125 against mesh
collision (patches, terrain, models; `CM_TraceSphereThroughEdge`). Past a
mesh edge the hull meets a slanted normal, `nz = sqrt(r^2 - d^2) / r` for a
hull centre `d` units past the edge (measured to four decimals, for example
0.6087 at 12 units). Some ordinary-looking platforms are mesh: a scan of 34
popular maps found most brush maps with none, but two maps with a few
hundred such platform edges each.

- **The slanted part counts as walkable.** Landing or standing there is a
  landing, not steep contact (the mesh trace passes the triangle's walkable
  flag to edge hits). A player stays standing up to about 15 units past the
  edge, sunk up to about 13 units as the rounded bottom rolls over it.
- **Never a bounce**: a jump meeting the rounded edge from the side lands
  on it instead.
- **Deeper ledge catches.** During a jump (jump flag set), the hull still
  gets onto the top from much lower than at a brush edge, where the 18-unit
  step-up limits it to 17-19 units below the top:

  | Approach (8 ms unless stated) | Onto the top within 60 ms | Ends standing on the edge, sunk |
  | --- | --- | --- |
  | 450 inward, rising 0-150 | up to 24-28 below | up to 32 |
  | 450 inward, falling 150 | up to 22 | up to 31 |
  | 300 inward, falling 150, 3 ms | up to 27 | up to 32 |
  | 450 inward, falling 300-700 | - | up to 26-30 |

  The catch costs speed: about 270-285 u/s 60 ms later against 330 at a
  brush edge (450 inward, 8 ms), and almost nothing from the deepest catches.
- **From the sunk position** a jump peaks about 28 units above the top
  (41 from the top itself); walking inward climbs only slowly (still 6 units
  below the top after 0.4 s).
- **Landing moving outward misses the edge**: falling at 300 with 250 u/s
  outward, the capsule passes a mesh edge from 7 units past it without
  touching it, while a brush edge still catches the hull up to 12.5 units.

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
