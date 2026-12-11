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

## Three ways the server notices FPS

1. **Reported `com_maxfps`.** A normal client tells the server its FPS setting when
   it changes. This is applied immediately, but the server's flood protection can
   drop quick repeated updates, and a modified client can report anything.
2. **Average frame time.** The engine averages the last 20 command times and reports
   a new rounded average; scripts apply it once it has held for 0.2 s. This catches
   sustained FPS, including a PC capped at 250/333 that only renders around 200.
3. **Fast frames.** The engine checks every command, so FPS used for only a few
   frames (for example while gliding up a bounce) is caught. This is described below.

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

- **125 runs:** 3 frames in a row shorter than 8 ms. If any of those three is a
  250/333 frame (4 or 3 ms), the run becomes mix, because a weak PC that switched to
  250/333 can dip to 5-7 ms. Otherwise it becomes hax.
- **Mix runs** (and 125 runs), hax when either:
  - 3 frames in a row of 2 ms or less (500/1000 FPS); or
  - a clean step: at least 5 of the previous 8 frames exactly 3, 4 or 8 ms (one
    of these values), then 3 frames in a row of 5-7 ms (142/167/200).
- **Hax runs:** nothing more to prove.
- **Tutorial runs** are excluded; tutorial changes the player's FPS on purpose and
  its runs never rank. The other two ways still apply there.

Changes go through the same path as the other two ways, so the `!standard`/`!hax`
settings, load-back or restart and the no-downgrade rule apply unchanged. The engine reports
each finding once; a load, a run start, a spawn or a resumed run re-arms it.

### What is not caught

- In a mix run, 142/167/200 frames that do not follow a steady cap, or that are not
  3 in a row (for example a modified client alternating 333 and 200 frames, or one
  that fakes irregular frames before switching). Timing cannot tell these apart from
  a weak PC capped at 250/333, which the owner chose not to punish.
- Fewer than 3 fast frames in a row. A modified client that alternates hax and
  normal frames (for example 1, 8, 1, 8 ms) looks like clock nudges and is not
  caught here.
- A save made in the few milliseconds between the first fast frame and the finding
  keeps the earlier mode.

### What this can cost honest players

- A PC that holds 333 well but stutters, and then runs exactly 5-7 ms for 3 frames
  in a row, makes a mix run hax.
- A PC that switches from 125 to 250/333 but can only render 142-200 for its first
  frames makes a 125 run hax, as the average already does when that lasts 0.2 s.
- Clock nudges were first assumed rare. Counting 3 fast frames within 0.1 s then
  made honest 333 players hax in game (about 14 times a minute in a simulation of
  OpenCJ's timing), so the rules now need frames in a row. Simulated 125, 250 and
  333 clients under lag, loss, jitter and hitches prove nothing under these rules;
  a real client trace has not been checked.

## Implementation

- Rules: `server-ext/opencj_fps_evidence.hpp`; per-client state and native API in
  `server-ext/opencj_fps.cpp`; `resetFastFrameReports` method in
  `server-ext/gsc_custom_player.cpp`.
- CoD4x: `reportFastFrames` in `src/opencj_main.cpp` runs after each simulated
  command and calls `CodeCallback_FastFrames(modeFor125Run, haxForMixRun)`.
- Scripts: `openCJ\events\fpsChange::onFastFrames` and
  `openCJ\fps::getFPSModeForFastFrames`.

Tests: `native-unit` (`fps-fast-frames.cpp` for the rules, `engine-input.cpp` for the
callback) and the focused `fps-fast-frames.gsc` fixture. See
[testing](../../development/testing.md#fps-fast-frames).
