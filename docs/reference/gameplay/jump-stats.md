# Jump stats (HUD setting `jumpstats`)

After each landing or load a small panel at the bottom right, just above the
lagometer, shows how close the jump came to what the movement code allowed.
Turn it on in the HUD settings menu or with `!jumpstats [on/off]`; the choice is
stored with the account's other settings (default off). `!help jumpstats`
explains every number. Spectators do not see the player's panel. Display only:
it never changes movement, runs or categories.

## What it shows

| Row | Meaning |
| --- | --- |
| Strafes | Number of strafes, then `(avg N% efficient)`: the strafes' combined efficiency, so a longer strafe counts more than a short tap; time without a strafe key (or with both) is not counted. Coloured like the strafes. |
| Strafe % | Each strafe's efficiency in its own column: green from 90, yellow from 75, orange from 60, red below; `-` when nothing could gain. The first six strafes, then `(+N)` for the rest. |
| Bounce | Horizontal approach speed and the angle into the face (90 degrees head-on, 0 along it); `-` without a bounce. |
| Height | The rise the bounce gave above the contact point, as a share of the most it can give. A bounce lifts the player at most to takeoff height plus jump height (39); `max, N u/s lost to cap` means the bounce reached that and the engine threw away N u/s of extra upward speed. `-` without a bounce. |

The panel keeps one size; rows without a value show `-`.

## How it is measured

All numbers come from the engine's own movement on the server
([`opencj_jumpstats.cpp`](../../../server-ext/opencj_jumpstats.cpp), rules in
[`opencj_jumpstats_logic.hpp`](../../../server-ext/opencj_jumpstats_logic.hpp)).

- **Strafe efficiency.** On every free-flight air frame of the jump the
  horizontal speed gained is compared with the highest speed that frame could
  reach from the same velocity: every wish direction on either side, and adding
  nothing, scored with the engine's `PM_Accelerate` and end-of-command rounding
  (the tutorial autostrafe search, `opencj_autoStrafeBestRoundedSpeed`). Because
  of the per-axis rounding the best angle depends on the frame rate and the
  heading, so this is the real optimum rather than a textbook angle.
  - A strafe is a run of frames with only the A side or only the D side held
    (W and S do not matter). Its share is gained divided by possible over its
    frames. The first 16 strafes are kept; later ones still count for the jump.
  - The jump's average is gained divided by possible over all strafe frames
    together. Frames without a strafe side are left out, so one strafe at 99%
    averages 99% whatever happened before or after it.
  - When the jump ends, a final strafe under 10% (or one where nothing could
    gain) is left out: it is usually cut short by a load right after it. It is
    not counted or listed and its frames come off the jump's share. Only the
    final strafe is checked.
  - The jump's share also counts frames with no strafe key or both keys; a frame
    without movement keys counts what a key would have allowed.
  - Frames that touch a wall, a bounce face or a step are left out, as are frames
    longer than 50 ms (server catch-up pieces). At 500 and 1000 FPS nothing can
    gain, so those frames add nothing either way.
  - Shares are rounded down and kept within 0-100%; a strafe that lost speed
    shows 0.
- **Bounce.** The approach is the velocity the step-up path projects along the
  bounce face; the angle uses the face's horizontal direction. The engine caps
  the upward speed after a bounce at `sqrt(2 x gravity x room)`, room being the
  height left below the jump line (takeoff height plus jump height), and reports
  that cap to the jump stats. The rise is proportional to the square of the
  upward speed, so the height share is `(up speed / cap)^2`; the frame rate during
  the rise changes the real peak somewhat ([bounces](../../../.agents/skills/cj-movement-mechanics/references/surfaces.md)).
  Only the first bounce of a jump counts (stock CoD4 has no second).

A jump ends at the first ground contact or at a load, which shows it as it was
before the load moved the player. A spawn, leaving normal movement or spectating
discards it. Resetting strafe tracking (the FPS history does that on every
ground change and bounce) does not end a jump.

An earlier test version also compared the takeoff speed with a simulated best
ground prestrafe; it read 99-100% for almost every jump and was removed.

## Limits and abuse

The report is display information from the player's own commands, so a modified
client can only change its own panel. Every reported number is clamped on the
server (speeds to 0-9999, angles to 0-90, counts to 0-999; not-a-number shows 0),
so no value can overflow its conversion or grow past the panel. The engine keeps
only the newest ended jump, and the script sends at most one panel update per
100 ms and none while the player's reliable command queue holds more than 16
commands, so landing or loading in quick succession cannot flood the client.

## Display

The panel is a HUD menu in [`hud.menu`](../../../client-mod/cod4/ui_mp/hud.menu)
(`OpenCJ jump stats`); the HUD settings row is in
[`opencj_hudsettings.menu`](../../../client-mod/cod4/ui_mp/scriptmenus/opencj_hudsettings.menu).
The server sends only numbers and short text through `opencj_js_*` client dvars
([`jumpstats.gsc`](../../../server-gsc/opencj/jumpstats.gsc)); the menu adds the
`%` signs and colours, because the network turns a sent `%` into a dot.
Parentheses travel as dvar text, so the menu needs none inside its own strings.
Each strafe sits in a fixed 16-unit column so it can have its own colour (CoD4
colour codes have no orange). It hides with the scoreboard, in menus and while
spectating.

Natives: `self setJumpStatsEnabled(enabled)`, `self takeJumpStatsReport()` and
`self endJumpStats(report)` (fields documented at `Gsc_JumpStats_TakeReport`).
Tests: `dev-tools/tests/jump-stats.cpp` (group `native-unit`) and
`dev-tools/tests/jump-stats.gsc` (group `focused-gsc`).
