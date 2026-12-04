---
name: cj-movement-mechanics
description: Explain, predict, measure or design around CoD4 (IW3) CoDJumper movement in OpenCJ, from the engine's own code - frame time (FPS) physics for 125, 250, 333 and hax FPS, velocity rounding, jump height and gravity, ground speed, sprint and landing loss, air strafing and optimal strafe angles per FPS and heading, fullbeat, halfbeat, invert and the halfbeat correction, bunny hops, wallspeed, step-ups, bounces with their height cap and FPS tricks, sliding and edge slides, steep slopes, elevators, ladders and RPG pushes, server frame rate (sv_fps), snapshots, rate, maxpackets and lag, plus how OpenCJ detects or limits each. Use for gameplay questions, tutorial or practice design, FPS classification, map and route checks and movement code changes. Also use opencj-coding-guidelines for code.
---

# CoDJumper movement mechanics

CoD4 movement is Quake 3 player movement (`Pmove`) with Infinity Ward changes,
run identically by the server and the predicting client for every user
command. Almost everything CJ players exploit follows from four engine facts:

1. **One command per rendered frame.** Physics runs once per client frame with
   that frame's duration (whole milliseconds), so `com_maxfps` is a physics
   setting, not just a display one.
2. **Velocity is rounded to whole units after every frame** (`Sys_SnapVector`,
   round to nearest, per axis). Gravity and air acceleration are smaller than
   one unit per frame at high FPS, so the rounding decides how much of them
   survives. This single fact creates the 125/250/333 jump heights, the
   heading- and FPS-dependent strafe speed, and the useless 500/1000 FPS air
   control.
3. **Air acceleration is weak and key-independent.** The air wish speed is
   always `g_speed` (190) whatever keys are held; the keys only choose the
   wish direction relative to the view. Gain needs the wish direction at a
   wide angle to the velocity.
4. **Step and slide code bends velocity along steep faces.** A jump's step-up
   path projects velocity along a steep slope (a bounce), capped at the
   takeoff height plus `jump_height`, and the same path on a flat ledge top
   turns rising speed into horizontal speed (edge slides); at a grazing angle
   on a bounce it turns fall speed into horizontal speed (sliding); steep
   faces have no friction;
   stuck-in-solid correction lifts the player (elevators); walls clip the
   velocity so running into one at an angle is faster (wallspeed).

Server timing reaches movement only through the times on the client's
commands. The client corrects its clock by 1 ms on every snapshot, so one
command per snapshot runs at a hax frame time and costs height; fewer
snapshots (low `snaps`, `rate` or `sv_fps`) or a LAN server whose frame
divides the client's frame (`sv_fps` 1000) make full-height jumps
consistent. That is why such servers make jumps easier; it is not an
allowed mechanic ([server-timing](references/server-timing.md)).

Measured values in the references come from the engine's own `Pmove`, run on
synthetic player states in an isolated server (see
[references/measuring.md](references/measuring.md)). They are exact for that
code path with OpenCJ's settings; in-game feel, network delay and client
frame-time jitter are not covered. Community numbers are quoted only where
they agree or where a difference is explained.

## References

- [references/engine-frame.md](references/engine-frame.md): the per-command
  pipeline, constants and dvar values, flags, ground and air formulas, code
  locations. Read first for any code change or exact calculation.
- [references/fps-height-landing.md](references/fps-height-landing.md): frame
  time per FPS value, gravity, jump height and air time tables, step-up reach,
  jump rules and cooldown, landing loss, bunny hops, sprint, RPG height maths.
- [references/strafing.md](references/strafing.md): air acceleration, the
  rounding step model, the rounding-aware best angle of one command (tutorial
  autostrafe), measured gain by FPS, speed and heading, best FPS per
  situation, strafe styles and why halfbeat helps.
- [references/surfaces.md](references/surfaces.md): bounces (conditions,
  redirection, height cap, FPS before and after, RPG timing), sliding, edge
  slides and platform edges, steep faces, running
  into steep faces, 1000 FPS on slopes, wallspeed, elevators, ladders, edges
  and mantling.
- [references/fps-choice.md](references/fps-choice.md): every frame time
  side by side (gravity, jump, strafe window, long jump, bounce fall), how
  142, 166, 200, 500 and 1000 differ, and which FPS to use in each situation.
- [references/server-timing.md](references/server-timing.md): how `snaps`,
  `rate`, `sv_fps`, `cl_maxpackets`, `cl_packetdup`, packet loss and lag
  change movement: the client clock's per-snapshot 1 ms nudge, measured
  full-height jump rates per setting, merged commands and long frames. Not
  an allowed mechanic.
- [references/opencj-systems.md](references/opencj-systems.md): what OpenCJ
  changes or detects - settings, FPS modes and fast-frame detection, halfbeat
  correction, elevator permission, bounce detection, per-player jump height
  and RPG push, tutorial auto FPS, measurement commands.
- [references/measuring.md](references/measuring.md): how to verify a claim
  with the engine's `Pmove`, setup pitfalls, and what remains unmeasured.

## Rules for answers and changes

- Separate measured engine behaviour, code-derived behaviour and community
  lore, and say which is which. The references mark unmeasured parts.
- State the frame time, speed, heading and surface a number applies to. CJ
  results are rarely universal: the same input gives different results at
  3, 4 and 8 ms frames and at different headings.
- Movement code is shared prediction code (`bg_*`). A server-only change
  makes clients mispredict; a change must ship in both or be server-side by
  design (as the RPG push is). Gameplay changes fall under R14: they must not
  make easier modes count as normal runs or leak between run modes.
- Before claiming a technique is impossible or an exploit, check the
  relevant engine path in the reference and, if it matters, measure it.
- For map geometry limits (bounce bands, step heights, rails) also read the
  `create-codjumper-map` skill's movement geometry reference.
