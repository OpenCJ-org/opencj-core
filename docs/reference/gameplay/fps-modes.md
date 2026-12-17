# FPS modes and fast-frame detection

In CoD4 the frame time of each movement command changes the jump physics. Every run
has an FPS mode, and leaderboards keep the modes apart. Players see the mix
category as *standard*; the database, scripts and the rest of this page call it mix.

| Mode | Frame rates | Frame time per command |
| --- | --- | --- |
| 125 | 125 only | 8 ms |
| standard (stored as `mix`) | 250 or 333 at some point | 4 or 3 ms |
| hax | anything else, typically 142, 167, 200, 500, 1000 | 7, 6, 5, 2, 1 ms |

A run starts as 125 and can only move up (125 → mix → hax). A load restores the
mode stored with the save. When a player has `!standard` (also `!mix`) or `!hax` off, detecting that
mode loads them back to their last save instead of changing the run. Without a
save yet, the run restarts instead (the same run ID when nothing of it has been
stored). Only while the saves are still being read does the mode apply, and loading
an earlier save undoes it.

## What decides a run's FPS mode

Only the frames the player moved with. The engine checks the frame time of every
movement command it simulates (the [rules](#fast-frame-rules) below), so FPS used
for only a few frames, for example while gliding up a bounce, is caught.

The FPS a client reports (`com_maxfps`) and the engine's average of the last 20
command times are shown to players (overlay, spectators, FPS history) but never
change a run. A reported value can be stale (the server's flood protection drops
quick repeated updates) or false (a modified client), and an average turns a
stutter, an alt-tab or a map change into a fake FPS: at a steady 333 one stutter
reads as 200, and alt-tabbing reads as an FPS below 125. A run start, a spawn or a
load therefore only sets the mode (125, or the save's mode); the next frames decide
the rest. CoD2 has no frame rules and still uses the reported FPS.

## When an FPS counts

An FPS only changes a run where it can change movement, so standing around never
does. The engine decides per command:

- **In the air** at the start or the end of the command: every air frame, the
  takeoff and the landing, bunny hop contacts, and steep faces, so bounces and
  slides count.
- **On slick ground** (no friction, strafed like air).
- **Other walkable ground:** only 500 and 1000 FPS, and only while moving (movement
  keys or any horizontal speed).

A frame that does not count neither adds to nor breaks a run of frames below. So
switching to hax on the ground just before a jump is still caught in the air, and a
load is no special moment: a player who still plays at a faster FPS is caught on
their first jump after it.

## FPS overlay delivery

The OpenCJ FPS overlay uses the current reported FPS, with the stable measured
average as its fallback. Changed values are sent reliably to the player and
their spectators. Optional commands can be discarded under queue pressure while
the HUD still caches their text, leaving an old value on screen. Reliable
configstring delivery retains the latest value and coalesces unsent changes.
Rapid reported changes add no script delay; identical text is still deduplicated. This does not change run classification, fast-frame
detection, FPS history, or the measured fallback's 0.2-second stability check.

## FPS stability on the scoreboard

The scoreboard shows, next to each player's ping, how much of their last ten
seconds ran at their FPS cap. It is display information only: it never changes
a run's FPS mode, the fast-frame rules or the overlay.

- The engine measures every movement command of every real player, playing or
  spectating. The frame time is the command's time minus the previous one.
- The cap's frame time is `1000 / com_maxfps`, rounded down as the client's
  frame limiter does (333 = 3 ms, 250 = 4 ms, 125 = 8 ms), from the client's
  reported `com_maxfps`. A frame up to 1 ms longer is on time, because of the
  per-snapshot clock nudge described below; anything longer is a stutter.
- The share is weighted by time: a 20 ms stutter costs 20 ms, not one frame.
- For 250 ms after a reported FPS change, frames that suit the previous cap are
  on time too, since frames made before the change can arrive after it.
- Gaps over 500 ms (loading, `vid_restart`, a stalled connection) are not
  counted. Bots, players with no usable `com_maxfps` (0 means unlimited) and
  players with under 2 s measured show `-`.
- The value is rounded down, so 100% means no frame missed the cap. The board
  colours it like ping: normal from 95%, orange from 80%, red below.

What lowers it besides a slow PC: very high mouse polling rates (old engines
process every mouse message), overlays, a minimised or background game window,
and upstream packet loss without `cl_packetdup`, which merges lost commands into
one long command. A modified client can report any value; it gains nothing.

Rules: `server-ext/opencj_fps_stability.hpp`; per-client state in
`server-ext/opencj_fps.cpp`; native `getFPSStability` in
`server-ext/gsc_custom_player.cpp`; tests `dev-tools/tests/fps-stability.cpp`
(group `native-unit`).

## Fast-frame rules

The engine measures the frame time it actually simulated for each command of a
playing client, after its own limit on commands that claim to be from the future.
A client capped at 125 never runs a frame shorter than 8 ms; a weak PC only makes
frames longer. But on every snapshot, about 20 times a second, an honest client
nudges its clock by 1 ms (2 ms after extrapolating), so one isolated frame runs 1-2
ms shorter or longer than its cap: 7 ms at 125, 2 ms at 250, 2 or 1 ms at 333.
Nudges never come in consecutive commands, so every rule needs fast frames in a row.

Every frame time other than 8, 4 and 3 ms is hax, in every run and whatever the
client did before: the physics of a frame depends only on its length. Lag only
makes single odd frames, so the rules need several in a row:

- **Faster than 125:** 3 frames in a row shorter than 8 ms make a 125 run mix.
- **Hax frames:** 3 frames in a row shorter than 8 ms that are not 3 or 4 ms (1000,
  500, 200, 167 or 142 FPS) make the run hax.
- **Below 125:** 3 frames in a row of 9-50 ms (20-111 FPS), within 1 ms of each
  other, make the run hax. A cap repeats its length up to rounding (60 FPS gives 17,
  17, 16 ms); lag and stutters make longer frames of varying length. Frames longer
  than the server's 50 ms are a stalled game.
- **Too many odd frames:** frames shorter than 8 ms (in a 125 run: mix) or hax
  frames (in a mix run: hax), more often within 100 ms than clock nudges explain.
  Nudges come at most once per snapshot, so the allowance is the snapshots the
  server sends in 100 ms plus 2: 4 at the default `sv_fps` 20.
- **Hax runs:** nothing more to prove.
- **Old tutorial runs** are excluded; their FPS was chosen by the server and they
  never rank. In a run where the [Auto FPS assist](assists.md) sets the FPS, fast
  frames still raise the FPS mode, but the standard and hax settings never load
  the player back. The FPS wheel and AutoFPS offer or use hax rates only when the
  player's own `!hax` setting allows them.

Findings go through `openCJ\fps::setFPSMode`, so the `!standard`/`!hax` settings,
load-back or restart and the no-downgrade rule apply. The engine reports each
finding once; a load, a run start, a spawn or a resumed run re-arms it.

### What this can cost honest players

- A PC that cannot hold its 250/333 cap in the air and makes 5-7 ms frames (3 in a
  row, or more often than nudges explain) is playing with 142-200 physics, so the run
  becomes hax. Capping at a rate the PC holds avoids it.
- A PC that renders a steady 20-111 FPS in the air makes the run hax.
- Clock nudges were first assumed rare. Counting 3 fast frames within 0.1 s then
  made honest 333 players hax in game (about 14 times a minute in a simulation of
  OpenCJ's timing), so the rules now need frames in a row. Simulated 125, 250 and
  333 clients under lag, loss, jitter, hitches and server frame rates from 10 to
  1000 prove nothing beyond their cap under these rules, every frame counted as an
  air frame; a real client trace has not been checked.

## Implementation

- Rules: `server-ext/opencj_fps_evidence.hpp`; per-client state and native API in
  `server-ext/opencj_fps.cpp`; `resetFastFrameReports` method in
  `server-ext/gsc_custom_player.cpp`.
- CoD4x: `reportFastFrames` in `src/opencj_main.cpp` runs after each simulated
  command and calls `CodeCallback_FastFrames(modeFor125Run, haxForMixRun)`. It
  passes the player's ground and movement state and `sv_fps`, and traces for slick
  ground only for a frame on the ground that could add evidence and would not
  count otherwise.
- Scripts: `openCJ\events\fpsChange::onFastFrames` and
  `openCJ\fps::getFPSModeForFastFrames`. `openCJ\fps::reportedFPSDecidesMode` keeps
  the reported FPS deciding only on CoD2.

Tests: `native-unit` (`fps-fast-frames.cpp` for the rules, `engine-input.cpp` for the
callback) and the focused `fps-fast-frames.gsc` fixture. See
[testing](../../development/testing.md#fps-fast-frames).
