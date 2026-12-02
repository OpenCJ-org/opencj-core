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
mode loads them back to their last save instead of changing the run.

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

## Fast-frame rules

The engine measures the frame time it actually simulated for each command of a
playing client, after its own limit on commands that claim to be from the future.
A client capped at 125 never runs a frame shorter than 8 ms; a weak PC only makes
frames longer. An honest client may still make a single odd short frame when it
corrects its clock after lag, so every rule needs several frames.

- **125 runs:** 3 frames shorter than 8 ms, less than 0.1 s apart. If any of those
  three is a 250/333 frame (4 or 3 ms), the run becomes mix, because a weak PC that
  switched to 250/333 can dip to 5-7 ms. Otherwise it becomes hax. A client
  alternating 125 and hax frames is caught this way too.
- **Mix runs** (and 125 runs), hax when either:
  - 3 frames of 2 ms or less (500/1000 FPS), less than 0.1 s apart; or
  - a clean step: at least 5 of the previous 8 frames exactly 3, 4 or 8 ms (one
    of these values), then 3 frames in a row of 5-7 ms (142/167/200).
- **Hax runs:** nothing more to prove.
- **Tutorial runs** are excluded; tutorial changes the player's FPS on purpose and
  its runs never rank. The other two ways still apply there.

Changes go through the same path as the other two ways, so the `!standard`/`!hax`
settings, load-back and the no-downgrade rule apply unchanged. The engine reports
each finding once; a load, a run start, a spawn or a resumed run re-arms it.

### What is not caught

- In a mix run, 142/167/200 frames that do not follow a steady cap, or that are not
  3 in a row (for example a modified client alternating 333 and 200 frames, or one
  that fakes irregular frames before switching). Timing cannot tell these apart from
  a weak PC capped at 250/333, which the owner chose not to punish.
- Fewer than 3 fast frames, or fast frames spread over 0.1 s or more.
- A save made in the few milliseconds between the first fast frame and the finding
  keeps the earlier mode.

### What this can cost honest players

- A PC that holds 333 well but stutters, and then runs exactly 5-7 ms for 3 frames
  in a row, makes a mix run hax.
- A PC that switches from 125 to 250/333 but can only render 142-200 for its first
  frames makes a 125 run hax, as the average already does when that lasts 0.2 s.
- The tolerance for honest clock corrections (isolated short frames) is assumed from
  the Quake 3 engine family. It was not measured with CoD4 clients and needs an
  in-game check.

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
