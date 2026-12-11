# Measuring movement with the engine's own code

Analytic models are useful but the rounding, step and clip code make CJ
outcomes easy to get wrong. When a claim matters, run the engine's `Pmove`.

## Method

Load a small CoD4x plugin into an isolated, throwaway dedicated server (own
container, no published ports, no database, no players, LAN only), with the
script callbacks emptied so nothing reaches accounts. On a server frame the
plugin builds a `playerState_t` and a `pmove_t` as `ClientThink_real` does,
calls the exported `Pmove` once per synthetic command and prints results.
Frame time is just the difference between consecutive `serverTime` values,
so any FPS can be simulated exactly.

- Air tests: reset the origin to a point in open air before every command
  (velocity untouched) so long runs never meet geometry; reset vertical
  speed too when only horizontal acceleration matters.
- Ground tests: reset only x and y on a flat floor.
- Surface tests: scan a map with point traces for planes in the wanted band,
  keep every hit point per plane, and try several until a start position is
  clear; sweep the start position in small steps to measure how often a
  contact phase succeeds.
- Compare candidates over a whole number of frames for every frame time and
  normalise by the time actually simulated.
- Timing tests: generate command times from a pattern (fixed frame time,
  +/-1 ms nudges every N ms, server-frame-sized commands, a single long
  command) instead of a fixed frame time, and pass them as `serverTime`.
- Real command times: OpenCJ's recorded per-command traces (server time,
  command time, frame time) show what clients actually send; analyse frame
  time histograms, neighbours and spacing of odd frames.
- Client behaviour: the CoD4X client source (public, `CoD4x_Client_pub`)
  replaces only part of the stock client; the rest (for example
  `CL_SetCGameTime` at 0x45C440 and `CL_AdjustTimeDelta` at 0x45C0E0, and the
  listen-server `snaps`/`rate` parsing) can be read by disassembling the
  installed 1.7 `iw3mp.exe` privately. Describe behaviour; do not copy code.
- Timing simulation: a client and server timing model built from that code
  (frame pacing, clock adjust, packet sending, snapshot schedule, network
  latency, jitter and loss, server and client hitches) produces command-time
  sequences; validate it against recorded traces before using it, then run
  its sequences through `Pmove`.
- Timing effects on jumps: judge them by distribution, not average. Start
  many jumps (300 here) at different points of one long simulated sequence
  and count how many reach thresholds just under the clean peak; the mean
  hides most of the difference.

## Pitfalls found while building it

- `cvar_t::string` is only valid for string dvars; print values with
  `Cvar_DisplayableValue`.
- `jump_slowdownEnable` and the `bg_fallDamage*` heights are re-registered by
  the engine; a command-line `+set` does not stick. Set them from the plugin
  (`Cvar_Set`) before testing. The measurements here set the slowdown only;
  the landing and bunny-hop figures stay far below the engine fall-damage
  height of 128, while failed-bounce trials with very fast falls became
  fall-damage landings and are used only as "no bounce".
- Weapons must be precached during game-type start (put `precacheItem` in
  the throwaway copy of `CodeCallback_StartGameType`), give the player the
  weapon bit in `ps->weapons`, and set `ps->weapon`.
- A zeroed player state cannot walk: set `moveSpeedScaleMultiplier = 1` and
  the standing view height (60). Air movement works without them, which
  hides the problem.
- `Jump_Start` calls OpenCJ's start-jump script callback on the client
  entity; remove that callback in the throwaway scripts when no real client
  exists.
- Track the previous command yourself (`oldcmd`): passing the same command
  as old and new makes every jump a held jump, which `Jump_Check` refuses.
- `jumpOriginZ` is reset to 0 when the jump state clears; record the
  takeoff value before the event you measure.
- ADS needs a fully raised weapon state; setting the ADS button on a
  synthetic state did not enter ADS. Lean can be forced through `leanf`.
- A bounce detector must require a fall turning into a rise with the speed
  kept; any slope contact also raises vertical speed a little.

- Other work may rebuild the shared engine binary while a lab runs; a
  throwaway script copy that calls a native the binary lacks then fails to
  compile. Stub such calls in the throwaway copy only.
- A face point from a slope scan may sit where the falls start inside other
  geometry; search along and down the same plane for a point where straight
  and oblique falls start in open air.

## What is measured and what is not

Measured with this method (OpenCJ settings, Desert Eagle, standing hull):
jump heights and air times for 1-33 ms frames, effective gravity, ground
speeds and friction, landing loss, bunny hop friction, the 500 ms jump
cooldown, air acceleration by frame time, speed and heading (and the
rounding model's agreement with it), lean, bounce redirection, cap, FPS
overshoot and contact reliability on a 68.8 and a 72.3 degree face, fall
and rise FPS schedules around bounces, running into steep faces, 1000 FPS
on 46 degree terrain, ground and air wallspeed, the 1 ms rest quirk,
standing and landing at axis-aligned platform edges, edge slides (ledge catches) by
contact depth and rise or fall speed (placed states), mesh (capsule) platform
edges (normals, standing, landings, ledge catches), oblique bounces, keys on
the bounce contact frame, crouching in the air (hull, bounces, landing and
bunny hop), sliding on
mp_mystic_v3's last hard-route bounce by speed, fall and drift, and
jumps, strafes and bounces under nudged, server-frame-sized and lagged
command times, sprint long jumps with ideal strafing per frame time, and
jumps, long jumps, bounces and full-height jump rates under simulated
command times for `sv_fps`, `snaps`, `rate`, `cl_maxpackets`,
`cl_packetdup`, loss and hitches. From real traces: client clock nudges and
command lag on the default `sv_fps` 20 server.

Code-derived, not measured: elevator climb rate, sliding down steep faces, slick surfaces,
ladders, mantling, ADS in the air, ground prestrafing, jump
plus RPG in the same command, client-side prediction differences (speed
mode, OpenCJ's server-only wall fix), a real client playing on servers with
other `sv_fps` values (covered by the validated simulation instead), and
stock 1.7 servers beyond their `snaps`/`rate` parsing. Human input (mouse
precision, real frame-time jitter) is outside the method entirely.
