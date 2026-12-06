# Choosing an FPS, including the hax values

All values measured with the engine's `Pmove` (see [measuring](measuring.md)).
The client's frame time is `1000 / com_maxfps` in whole milliseconds, so
143-166 all give 6 ms and 167-199 give 5 ms; what matters is the
millisecond value. In OpenCJ any frame time other than 3, 4 and 8 ms makes
the run hax ([opencj-systems](opencj-systems.md)).

## What each frame time does

| FPS (ms) | Effective gravity | Standing jump | Air time | Air strafe window | Pushes along an axis up to | Sprint long jump, axis / 30 deg | Fall into a bounce |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1000 (1) | 1000 | 31.3 | 500 ms | none: no air acceleration | - | 142 / 142 | best (+21 on a 60 drop) |
| 500 (2) | 1000 | 31.3 | 502 ms | none: no air acceleration | - | 142 / 142 | best (+21), but loses long drops |
| 333 (3) | 667 | 46.4 | 747 ms | 28.7 deg | 216 u/s | 232 / 269 | worst (+14) |
| 250 (4) | 750 | 41.6 | 668 ms | 48.9 deg | 288 u/s | 198 / 223 | +16 |
| 200 (5) | 800 | 39.1 | 630 ms | 58.2 deg | 359 u/s | 197 / 200 | +17 |
| 166 (6) | 833 | 37.5 | 606 ms | 64.0 deg | 431 u/s | 194 / 187 | +17.6 |
| 142 (7) | 857 | 36.5 | 588 ms | 67.9 deg | 502 u/s | 191 / 180 | +18.1 |
| 125 (8) | 750 | 41.3 | 672 ms | 70.8 deg | 573 u/s | 217 / 217 | +16 |

- Sprint long jump: takeoff at 285 u/s, ideal strafing every frame, distance
  until back at takeoff height. Heading is measured from a world axis.
- Fall into a bounce: peak above the jump line after falling 60 units onto a
  69 degree face at 250 u/s with that frame time, rising at 333 (the
  250-throughout baseline is +7.6). See [surfaces](surfaces.md) for longer
  drops and the 72 degree face.

## 142, 166, 200, 500 and 1000 compared

- **500 and 1000** have the strongest gravity (1000) and no air acceleration
  at all (the per-frame gain rounds away). Used only for short moments:
  falling into a bounce (the biggest bounce gain), catching small bounce
  faces (contact found in 37-45 of 64 phases against 0-11 at 3-8 ms on a
  short 72 degree face), and, for 1000, holding or climbing faces just
  steeper than walkable. Falling at them over a long drop makes the fall too
  steep and the bounce is lost (0 of 16 on 150-300 unit drops), so switch in
  for the last part only. 1000 has no advantage over 500 for bounces and
  rises worse; it also never starts falling from exact rest (not a float in
  play).
- **142** (7 ms) is the heaviest of the middle values (857): the largest
  bounce gain that still never loses the bounce on long drops (+18.1 short,
  +40.7 on a 150 drop at 350 u/s). Its strafe window reaches the widest
  (67.9 degrees) of the hax values, so near an axis it still pushes up to
  about 500 u/s where 250 and 333 have stopped (wall strafing at 450 u/s:
  143 u/s per second against 54 without the wall).
- **166** (6 ms, also 143-166 caps) sits between: gravity 833, bounce gain
  +17.6 short and the most consistent on long drops onto the 72 degree face
  (14 of 16 bounced with +41.5 on a 300 drop), strafe window 64 degrees.
- **200** (5 ms) has exactly 800 gravity: no rounding bonus or loss on the
  rise or fall. It strafes best on an axis at about 290-360 u/s and a few
  degrees off it below that, between 250's and 125's bands.

## When to use which

| Situation | Best frame time | Why |
| --- | --- | --- |
| Takeoff and rise of a height jump | 333 | lowest gravity: +4.8 over 250, longest air time |
| Rise after a bounce | 333 | the bounce cap assumes 800 gravity; 333 adds 20% of the room |
| Mid-turn strafing (20-60 deg from the axis you leave) | 333 | gains up to about 330 u/s per second |
| Leaving an axis, below about 288 u/s | 250 | axis push still available |
| Leaving an axis, 290-360 u/s | 200 (hax), else 125 | 200 still pushes on the axis |
| Leaving an axis, faster | 125; 142/166 near 360-500 (hax) | widest windows |
| Approaching the next axis | 250, then 125 (or 166/142, hax) | 333 stops first |
| Flat sprint long jump, free to turn | 333 | 232 from an axis, 269 from 30 deg (125: 217, 250: 198/223) |
| Long jump that must stay on an axis | 125 | steady 125 u/s per second on the axis |
| Falling onto a bounce, short drop | 500 or 1000 (hax), else 125/250 | more speed and a lower contact |
| Falling onto a bounce, long drop | 142/166 throughout, or 500 for the last 40 units (hax) | keeps the bounce |
| Small or short bounce face | 500/1000 at contact (hax) | finer contact sampling |
| Face just steeper than walkable | 1000 (hax) | slide does not start |
| Any air acceleration needed | never 500/1000 | no gain at all |

Speed against air time: over a long flight 333's weaker gravity is worth more
than a small speed lead of 250 or 125. Compare the ground covered before falling
to the landing's height, not the speed after a few frames. Solved bounce
jumps (engine-exact search, mp_mystic_v3, 2026-12-04) play 333 for about
420-540 ms after each strafe start and about 690 ms into the rise after the bounce, 250 after that and
125 only late in the fall. Replacing those 333 stretches with 250 after the
bounce cost 50-180 units of landing distance, before the bounce it lost the
bounce; 125 instead of 250 cost 50-100.

Strafe gains per heading and speed: [strafing](strafing.md). On a normal
server the chosen frame time is not exact: once per snapshot (about 20 times
a second) one command runs 1 ms longer or shorter, which keeps most jumps
just under the heights above. 1000 FPS needs `cl_maxpackets` 32 or more and
500 FPS 16 or more, or commands are lost and merged. Both are explained in
[server-timing](server-timing.md).
