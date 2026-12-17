# Assists

Assists play inputs for the player, to show how strafing and FPS changes work.
Each is switched on or off by the player:

| Assist | Setting | Effect |
| --- | --- | --- |
| Auto FPS | `autofps` | The server sets `com_maxfps` during jumps ([FPS rule](#fps-rule)). |
| Auto strafe | `autostrafe` | W+A and W+D in the air strafe and turn the view ([Autostrafe](#autostrafe)). |
| Auto RPG | `autorpg` | 1 assisted: the RPG fires straight down, or level when facing away from the motion, and the view follows; 2 full: it also clicks fire for the player, timed to each predicted bounce ([Auto RPG](#auto-rpg)). |

The server playing inputs is what [TAS](tas.md) means, so runs with an assist on
are TAS runs: they show the TAS badge, have their own records and never reach
Discord. The assists change no physics: movement, jumps, bounces and the RPG
push stay stock. Auto RPG chooses where the player's shot is aimed and can click
fire for them; the push it gives is the stock one.

Status: CoD4.

## Player behavior

`!assists` opens the assists menu (`opencj_assists`), as does the red Assists
button in the right column of the Escape menu, under the Tutorial button. The
[tutorial](tutorial-mode.md) does not offer the assists. It lists the assists with a one-line
explanation and an Off/On control each (Off/Assisted/Full for Auto RPG), and a
line about the current run. Every assist command is a form of `!assists`:

| Command | Effect |
| --- | --- |
| `!assists` | Opens the assists menu. |
| `!assists on`, `!assists off` | Switches every assist; on gives Auto RPG assisted. |
| `!assists <assist>` | Says whether that assist is on, what it does and how to change it. |
| `!assists <assist> <value>` | Sets that assist. |

An assist is named by its setting (`autofps`, `autostrafe`, `autorpg`) or its
short name (`fps`, `strafe`, `rpg`), in any case. Auto FPS and Auto strafe take
on or off (also true/false, yes/no, 1/0); Auto RPG takes `off` or `0`,
`assisted`, `assist`, `on` or `1`, and `full` or `2`, so `!assists rpg full`
switches it to full. A word that names no assist or no value for it changes
nothing and gets the usage. Each assist stays its own saved setting under its
setting name, so a player's choices are kept, but the settings have no commands
of their own: until 2026-12-17 `!autofps`, `!autostrafe` and `!autorpg` set them.

- **Any assist on marks runs TAS**, like [TAS auto](tas.md#tas-auto): switching
  one on marks the current run at once (a finished run keeps its category), and
  while one is on every new, loaded and restored run is marked too. A stored
  assist marks the run when the settings are applied after login.
- **Switching every assist off** keeps the current run's mark: `!reset` starts a
  normal run, and loading a save from before the mark removes it, as for any TAS
  run. `!tas off` turns only TAS auto off and says when an assist still marks runs.
- **The assists work only in a run marked TAS** that has started, so no path can
  assist an unmarked run, or **without a run** (after `!saverun`, or in the jump
  workshop): there they work where the player is and nothing is recorded, saves
  made there carry the TAS save flag, and the scoreboard shows the TAS badge.
  They do not work while watching a demo, editing checkpoints, or with noclip or
  UFO.
- **FPS mode**: while Auto FPS sets the FPS, the run takes the FPS mode of the
  rates it chooses (standard, or hax with `!hax`), and the standard and hax
  settings never load the player back. When Auto FPS stops, the player's own
  `com_maxfps` from before is given back.
- **Clips** are not available while an assist is on; a running clip recording
  stops. Assisted runs are recorded as TAS demos (demo mode bit 8).

Until 2026-12-17 the assists made runs tutorial runs, and three more assists
changed physics: RPG boost (85 instead of 64 units/s), bounce boost (15% faster
bounces) and easier bounce. They were removed because TAS records must stay
comparable with stock physics; migration 042 removed their settings. Migration
043 deleted the tutorial runs ([tutorial mode](tutorial-mode.md#tutorial-runs-removed)).

## FPS rule

Implemented in `server-ext/opencj_autofps.cpp`:

- On the ground: 333.
- In the air, compare 333, 250 and 125 over 48 ms using the engine's acceleration
  and per-axis velocity rounding, and choose the highest horizontal speed. After
  24 ms of continuous input history, all candidates use the same predicted mouse
  turn, measured from recent yaw changes. Before that history is available, the
  comparison keeps the current strafe angle relative to velocity. A stationary
  mouse is distinguished from a mouse following the turning velocity. Near-ties
  use a 0.5 units/s advantage threshold, with 250 as the neutral choice; without
  movement keys the choice is 250. An ordinary jump is no exception: it leaves
  333 as soon as a lower cap is faster and may return to 333 later in the same
  strafe.
- With the `allowhax` setting on (`!hax`), hax 200 also competes. Its 5 ms
  frames do not divide 48 ms, so its ten frames (50 ms) are scaled to the same
  48 ms. A 5 ms command then counts as 200 rather than a jittered 250 frame when
  the controller infers the applied cap. Changing the setting applies within a
  server frame.
- A turn can initially reduce horizontal speed while redirecting movement.
  When all three candidates push along the same world axis, 333 can supply the
  strongest steering. That steering advantage can request 333 during the turn
  instead of waiting for the velocity to cross the axis and gain speed again.
  Holding that angle retains 333 while its same-direction push remains stronger.
  When the candidates push in different directions, their speed comparison
  decides. Ordinary weak speed gains keep their existing confirmation.
- Before comparing, advance the observed movement state towards the time the
  FPS request should reach the client, using ping up to 100 ms. This uses the
  frame rate observed in incoming commands, rather than assuming the last request
  already took effect. Two matching frame durations establish a changed cap, so
  one clock-adjustment frame does not change it. Mouse turns are smoothed over
  24 ms and each prediction is limited to 15 degrees.
- Leaving 333 is immediate when the comparison favors a lower cap. Returning
  to 333 within the same strafe requires its advantage to persist for 24 ms,
  unless it exceeds 2 units/s over the comparison horizon. A new key phase,
  sustained reversal of the smoothed mouse turn or bounce starts a new decision
  phase, so a legitimate new strafe may use 333 immediately. Small opposite mouse
  samples preserve qualified steering history. A command-time gap, landing or
  control reset discards stale steering prediction.
- During a rise started by an RPG push, 333 is kept while the player still
  rises faster than 300 units/s; then the speed choice takes over, well before
  the peak. Below 260 units/s of horizontal speed at the push (a height jump)
  333 is kept to the peak instead: the lower caps have little speed to gain
  there and cost height. The speed is judged at the push and kept: on the way
  up the strafe takes it faster, and judged anew every command a bounce, wall
  and RPG jump on mp_blue2 went to 250 before its peak and reached the
  platform's side 4 units below the top (demo `meh`, replayed through the
  engine). Recorded pushes were at 118-231 units/s in height jumps and 326-393
  in a bounce and RPG distance jump; with the line at 350 that jump was held
  at 333, where at some headings nothing gains after rounding, and stopped
  strafing for up to half a second (demo `attempts`). 333's lower gravity buys the most air time while the rise is fast,
  and a lower cap's speed gain is worth more near the peak: on a recorded bounce
  and RPG jump, replayed through the engine, holding 333 to the peak (the rule
  until 2026-12-16) fell short where ending it at 250-350 units/s landed. A
  push is an airborne upward
  gain of at least 50 units/s over one command with an RPG fired within 500 ms
  before or after it. An ordinary bounce without an RPG does not create this
  hold; it gets its own:
- The rise after a bounce (any other upward gain after a command in the air)
  keeps 333 by its upward speed on its first command: to its peak up to 955
  units/s, for its first 500 ms up to 1340, not at all above that. This
  follows a player's own FPS on recorded bounces without assists (demos
  `mp_blue2` and `250throughbounce`, 2026-12-17): bounces up to 925 kept 333
  to about their peak (five height jumps, among them a wall turn), bounces of
  985-1208 kept 333 for 460-520 ms and then 250, a bounce of 1474 kept 250
  throughout. Without a hold the speed choice took 250 or 125 within 300 ms
  on four of those height jumps; on an autostrafe attempt of the wall jump
  (demo `tooslow`) it took 250, then 125, and the rise peaked 37 units lower
  and missed the landing. While falling, AutoFPS looks ahead the client's
  switch lead (its ping, at most 300 ms) for a bounce face, tracing the fall
  in 50 ms steps at most every 20 ms of command time; a bounce whose rise
  keeps 333 (its upward speed taken as 1.03 times the falling speed, as on
  recorded full bounces) gets 333 that lead before it, so 333 takes effect at
  the bounce instead of a ping after it. The expectation ends with the
  rise, the landing or 100 ms after the predicted bounce.
- While autostrafe turns away from a wall ([Autostrafe](#autostrafe)), and
  after such a turn for as long as the player still rises, 333 is kept:
  turning around off a wall means a landing close by, where height counts. The
  wall jump behind a bounce on mp_blue2 peaked 12 units above its landing at
  333, and each 100 ms of 250 early in that rise costs about 8 units. Height
  jumps without a wall rely on the RPG and bounce rise holds above.
- When Auto RPG full sends its click, it reports the planned shot time and
  333 is kept from the client's switch lead before it, so 333 takes effect at
  the shot instead of a ping after the push was seen; the push then starts
  the RPG rise hold. The expectation ends with the push, the landing or 300 ms
  after the planned shot.

The choice uses no checkpoint or landing position. Until 2026-12-09 it also
compared speed toward the next checkpoint and the ground covered before falling
to its height, forced 333 when a lower cap would arrive below the checkpoint,
ended an RPG hold once the checkpoint was reachable, and kept an ordinary
jump's opening strafe off 333 after it had left it. Comparing them in game on
the development server, players found the version without those inputs
slightly better; that version is kept on branch
`claude/autofps-checkpoint-inputs`.

The frame rate affects both horizontal acceleration and height: per-frame
rounding gives effective gravity of 2000/3 units/s^2 at 333 FPS and 750 at 250
and 125 FPS. AutoFPS compares horizontal speed only, so 333's longer air time
is not part of its choice. Horizontal gain depends on speed, world heading and
wish direction, so a particular sequence such as `32-21` is not a universal
rule for a jump.

A changed request is sent with an extra snapshot immediately, at most once per
player per server frame (`opencj_autofps_immediate`, default on). While AutoFPS
is on, `cl_maxpackets` is raised to 100 for clients that report their value,
then restored afterwards.

Limits: this predicts free flight with recent input, not future key changes,
collision contacts or bounce timing. Before a bounce it does not know where the
bounce face is, so it compares plain speed there and cannot favour speed along
the face over speed into it. Prediction is bounded and cannot remove arbitrary
network jitter or long latency. Synthetic controller and full-engine checks do
not prove that a real client applies every switch at the intended moment.

## Autostrafe

Implemented in `server-ext/opencj_autostrafe.cpp`; always on while the server
chooses the FPS, with no setting of its own.

- Only W+A and W+D in free flight. W alone, A or D alone, S, no keys, the
  ground, ladders and contacts keep the engine's own movement.
- Only in a jump that started with W held, on the last command on the
  ground or on the jump's own command. A player who jumps and only then
  presses movement keys keeps the engine's own movement, their own frame
  rate (AutoFPS sends nothing) and a free mouse until the landing.
- Every command takes the wish direction that gives the most horizontal speed
  after the engine's per-axis velocity rounding, on the held side (W+A turns
  left, W+D right). Candidates are scored with the engine's own acceleration
  and rounding: one per interval where the rounded result cannot change, plus
  samples where the speed limit shortens the step, including the angle that
  adds nothing, so a command never loses speed. Many angles usually give the
  same result; then the command uses the player's own view direction if that
  is one of them, otherwise the one closest to the textbook angle
  `acos((wishspeed - step) / speed)` with a quarter-degree margin from the
  angles where the result changes. Where no direction gains (along a map axis
  at speed every push rounds away), an equally fast direction that turns the
  velocity towards the held side is taken instead, with losses under 0.01
  units/s counted as equal; otherwise the player stopped curving for good.
  Close to an axis even that can be missing: at 750 units/s two degrees before
  it every turning direction takes a unit off the sideways velocity (0.03-0.07
  units/s per command). Then the least costly turning direction is taken, up
  to 0.5 units/s per command, while the sideways part of the speed is at most
  3 units/s (about five degrees off the axis at 750 units/s): crossing gives up
  only that part, and speed rises again past the axis. Further from an axis a
  no-gain command keeps its speed; AutoFPS gains there with another frame rate.
- Wall turn: a command that changes the horizontal velocity by at least 5
  units/s from the last one while the vertical speed only follows gravity met
  a wall; the change gives the wall's normal (a bounce face's redirect, with
  its upward speed, is no wall). Every command in the air counts: sliding up
  a bounce face into the wall behind it, the engine still counts the face as
  ground contact and autostrafe does not steer those commands. After that,
  until the landing, a side that turns the velocity away from the wall takes
  the direction that turns it the most without losing speed (0.01 units/s
  counted as none), until the velocity points 45 degrees away from the wall's
  surface, when the player switched to it since the wall (or held no strafe
  there) or the wall was glancing: it kept at least 60% of the horizontal
  speed. Past a glancing wall the velocity still goes on forward along it, so
  turning away carries on past it: a player's own landed jump on mp_blue2
  turned away with the strafe held at the wall after keeping 83% (demo
  `mp_blue2`, 2026-12-17), and autostrafe's attempt of it, which kept 84% and
  did not turn, peaked 37 units lower and missed (demo `tooslow`; replayed
  with the turn and its 333 it lands). After a head-on wall (2-48% kept on
  recorded walls) turning away means turning back: the strafe held when
  meeting it keeps the fastest strafe, whichever way it turns, going on
  elsewhere (demo `thisonedoesntwork`), and a switch to the other one turns
  around (demo `attempts`). A side that turns into the wall presses along it. A wall whose normal
  differs by more than 30 degrees is another wall, met with the side held
  then. Just
  after a wall the player is slow, often along a map axis, where the fastest
  strafe first speeds up almost straight along the wall: 0-1 degrees in the
  first 200 ms on recorded wall jumps, about 24 for the wall turn from
  150 units/s at 333 in the engine. The client-turned view shows the turn's
  own angle. AutoFPS keeps 333 meanwhile (see the FPS rule).
- The server-turned view turns with it: 45 degrees beside the chosen
  direction, led by the velocity's turn in that command. The client-turned
  view instead follows the textbook angle from the velocity after the
  command, which changes smoothly; the chosen direction can lie a degree or
  more to either side and moves from command to command. It aims a degree
  further out than the quarter-degree margin: the view is left up to a degree
  off its target, and just inside the textbook angle the step is shortened
  and rounds away, so the client would predict no gain while the server
  gains, and each snapshot would jump its speed forward. Speed does not
  depend on any of this: the server accelerates along its own choice
  whenever the view's direction is not among the fastest.
- From the first command in a jump with W+A or W+D held until the landing,
  the client turns its own view (client turning). A jump without those keys
  keeps the mouse free; changing keys in the air keeps it locked until the
  landing.
  `assists.gsc` runs console commands through the client command menu: they
  save the player's `m_yaw` and `cl_yawspeed` in archived dvars, set `m_yaw 0`
  (the mouse no longer turns left or right; looking up and down still works),
  start `cl_yawspeed` at the strafe's measured turn rate (`opencj_turn_rate`,
  set before each start request) so the view keeps turning once the mouse is
  locked, and hold `+left`. The server then sets `cl_yawspeed` to the target's own
  turn rate plus a correction, aimed at where the target will be when the
  change takes effect. The target's rate is measured from the target,
  averaged over up to 150 ms because the rounded velocity moves it by about
  0.1 degrees per command; a new side starts from the last side's rate,
  mirrored, and a side with nothing to start from sends its first rate only
  after 24 ms of measured turn. When the client's frame time changes (an
  AutoFPS change), the velocity's turn rate changes at once, by several
  times between 333 and 250 through rounding, so the measured rate then
  counts only the last 24 ms of history. Within one strafe a
  difference under half a degree is left alone, a larger one is turned away
  with a 300 ms time constant, and from about two degrees on with 100 ms (at
  most 750 degrees per second). A side switch over 6 degrees does not swing:
  the server moves the view straight to the new side's target through
  `delta_angles`, aimed at where the target will be when its snapshot takes
  effect and sent with the last command that still makes that snapshot,
  together with the new side's turn rate. The other strafe key pressed within
  250 ms of releasing one still counts as a switch: players hold W alone for
  75-100 ms in between (demo `overstrafe`), which otherwise read as a new
  takeoff and swung. The new side starts without a turn
  and measures its own within a few commands. A contact that turns the
  velocity, and so the target, by more than 15 degrees in one command (a wall
  behind a bounce) swings the view there instead, like a hand on a mouse:
  the rate rises by up to 400 degrees per second each snapshot, to at most
  750, and comes down in time to stop at the target, in either direction
  (simulation: 47 degrees within 210-300 ms and 100 within 280-390 ms,
  ping 0-100 included, no overshoot). A side switch in a flight that met a
  wall swings the same way (the turnaround off a wall). Until 2026-12-17 the
  view crept after a wall at 150 degrees per second, and then for a while
  snapped to the new target in an instant, which read as robotic (demo
  `viewangle_weird`: 100 degrees at once). A view set directly cannot
  overshoot; it can only land a little behind a target that turns. Until
  2026-12-10 a switch swung like a hand on a mouse (about 400, 520 and 230
  degrees per second for 60 degrees), aimed with the last side's turn rate
  mirrored: when its slowing rate reached the client a snapshot late, the
  view kept turning fast, 30 degrees past the target and up to 78 when the
  two sides turned at different speeds (demo `autostrafepls`, simulation).
  With the snap a switch takes about 150 ms including the ping and lands
  within 1 degree in the simulation; with a rate a snapshot late, 60 ms of
  jitter and sides at 80 and 20 degrees per second, within 3.5. The view
  never turns back against the held keys. Once a strafe's view has come
  within 5 degrees of the target, a view ahead slows down to 30% of the
  target's rate instead of stopping, since a stop and restart reads as a
  jerk; before that (a switch that overshot) it stops until the target
  catches up. At takeoff the mouse keeps turning the view until client
  turning starts: a view up to 15 degrees ahead slows down to 30% of the
  target's rate until the target catches up instead of standing still,
  and one further ahead turns back at most 60 degrees per second. A client acts on a new `cl_yawspeed` only when its clock
  reaches the next snapshot time, so rates take effect every 50 ms at a fixed
  phase (every change in the demos `mismatch` and `mismatch2` did). The
  server learns that phase and how long before a snapshot time a rate must be
  sent from the commands, where the view's change between two commands is the
  client's turn rate, then plans one rate per snapshot time, sent with the last
  command that still reaches it in its own snapshot. It finds which sent rate
  a command shows by its value, in the order sent, and learns timing only from
  rates that differ clearly from the others; until the phase is known it sends
  one clearly different rate at a time. What it learned is kept for later
  jumps. On landing
  the server sends `cl_yawspeed 0` and the stop commands give the player's own
  values back. Every connection runs the restore once, which repairs a game
  closed in the air. The client reports its state in userinfo `opencj_turn`
  (2 turning, 1 not); requests are repeated until the report matches.
  Opening the client command menu closes a chat line the player is typing,
  so while the player's chat, console or a menu is open
  (`isChatOrMenuOpen()`) no command is sent: a landing still stops the turn
  at once through `cl_yawspeed 0`, the player's own values come back once the
  chat is closed, and a start waits with the server-turned view meanwhile.
- Without client turning (a client that never answers five start requests, or
  whose view does not follow the rates for half a second), the server turns
  the view through `delta_angles`: it follows the strafe's smooth turn and
  corrects the rest with a 40 ms time constant, at most 150 degrees per
  second, so switching sides turns the camera over a few snapshots. It
  corrects leads of up to 2 degrees both ways, which keeps the client's
  prediction in step; a view further ahead in the held direction waits as
  above, and beyond 15 degrees turns back at most 60 degrees per second. There the
  mouse still adds to the view.
- AutoFPS predicts autostrafe's choice for W+A and W+D, so the FPS it picks
  fits the strafe that actually happens.
- Switching the assist off, a new or loaded run that is not marked TAS, and a
  run that has not started turn autostrafe off at once, in the same call, not
  at the next 50 ms check. It never applies to a run that is not marked TAS.
- Noclip and UFO turn the assists off, autostrafe and client
  turning included, and hide the FPS wheel until the next takeoff after
  leaving them.

Limits: the server learns of a key switch half a ping late, and a new turn rate
reaches the client half a ping after that and takes effect at its next
snapshot time, so after W+A to W+D the view keeps its old turn for about a
ping plus up to 50 ms before it swings. Until 2026-12-04 the server assumed a
rate took effect a fixed delay after it was sent; since it really takes effect
only at the client's next snapshot time, the view overshot side switches,
stopped and turned back (demos `mismatch` and `mismatch2`, `mp_mystic_v3`;
25-30 degrees in the simulation of that controller). After that fix the view
still turned unevenly within a strafe, stopped and went back (`mismatch2`:
the velocity turned smoothly at 15-22 degrees per second while the view
turned at 15-38): it chased the steering choice, whose turn rate changes by
tens of degrees per second from one snapshot to the next (engine test), with
a correction strong enough to swing the rate up and down by about 55 degrees
per second whenever a rate landed a snapshot early or late (55 degrees per
second in the simulation of that controller). The server's own
choice never turns the view against the held keys (engine test). In the
engine simulation (rates taking effect at 50 ms snapshot times, pings up to
150 ms, clients acting on a rate 40 ms early to 60 ms late, the target moved
up to 0.1 degrees per command by rounding) the view never turns back within a
strafe; with up to 20 ms of network jitter every run settles within 7
degrees of the target, a switch does not overshoot, and the rate changes by
under 10 degrees per second beyond easing towards the target's. The very
first strafe after joining also learns the client's delays and can be up to
about 11 degrees off. At 40 ms of jitter, close to a whole snapshot interval,
2 in 3 runs did as well with the swing; 6 in 40 overshot a switch by over 12
degrees (a fast swing rate landing a snapshot late), the worst by 29. Until 2026-12-08
such a view then waited for the target, which at high speed turns slowly, and
stayed up to 28 degrees off for seconds (demo `autostrafepls`); now a switch
that overshoots by more than 6 degrees turns back at up to 150 degrees per
second, and every run is back within 2 degrees a second after the switch. The handover at takeoff (the
server turns the view through `delta_angles` until the client reports
`opencj_turn` 2, about 100-200 ms) still shows snapshot steps. Before
2026-12-06 that handover turned the view back to the target, a visible jerk
at every takeoff, and the view stopped mid-strafe after each AutoFPS change
while the 150 ms rate average caught up (demo `tutorialmysticv3`). Client turning
also lets the client's own prediction see the server's view. Opening the
client command menu in the air and `+left` from the console are not yet
checked with a real client. The server-turned fallback moves the camera in
snapshot steps (under 10 degrees per snapshot in the tests); its client
prediction matched the server for 100% of 333 FPS commands and 91-98% at 250
and 125 in the engine test.

## Auto RPG

A number setting where the other assists are on/off: 0 off, 1 assisted,
2 full (`!assists rpg off`, `assisted` or `full`); the menu row offers Off,
Assisted and Full, and `!assists on` gives assisted. The shot is in the engine (`Ext_AimRPGShot`
in `cod4x-server/src/opencj_main.cpp`, called from `FireWeapon` just before
`Weapon_RocketLauncher_Fire`); the view is `server-gsc/opencj/rpgaim.gsc`.
Native methods: `setRPGAim(enabled)`, `isRPGAim()`, `getRPGAimPitch()`,
`setAutoRPG(enabled)` and `isAutoRPG()`; off when a player connects to the
slot, and `assists.gsc` sets them with the other assists, so an unmarked run
never aims or fires.

Assisted and full:

- The rocket and its push leave at pitch 85 (straight down as far as the game
  allows) along the view's yaw, whatever the view's pitch. While the view faces
  more than 90 degrees away from a horizontal velocity of at least 100 units/s
  (the player turned around), they leave level instead: the push then speeds
  the player up along the motion. The weapon's spread still applies around the
  aim. Only the server knows the aim, like the push itself; the client's view
  does not decide where the shot goes.
- The RPG fires only once the player is fully aimed down the sight, up to
  0.5 s after the click (`adsTransInTime`), also after a click let go at once.
  From the click (the sight rising with the RPG in hand, the aim key not held)
  the client turns its
  own view towards the aim's pitch at a rate that arrives as the sight does
  (recomputed every server frame from `playerADS()`, at most 720 degrees per
  second), then back to the pitch from before the click: the remaining
  difference shrinks with a 150 ms time constant, at least 20 degrees per
  second, so it starts quickly and slows down. A sight that goes back down
  before the shot turns back as well. A click while already aimed down the sight
  fires at once: the shot is aimed, the view does not move.
- The client holds `+lookdown` for as long as the assist works (sent once
  through the client command menu, with the player's `cl_pitchspeed` saved in
  an archived dvar and given back when it stops); the server only changes
  `cl_pitchspeed`, negative to turn up. Nothing goes through the client
  command menu around a shot. The mouse keeps working.

Full also presses the fire key for the player: a click, exactly as if they had
clicked, so the sight, the shot, its animation and the movement are their own.
A held aim key (`+speed_throw`, the version before 2026-12-17) froze air
acceleration for the whole sight where a click's sight does not (demo
`rpg_ads_diff`). Every server frame while the RPG is in hand and the player in
the air, `rpgaim.gsc` asks for the shot 45 ms after the predicted bounce;
within 150 ms of the bounce the plan stands.

`predictBounceMs()` traces the player's hull every 10 ms up to 1.5 s ahead, to
the first face with a normal z from 0.1 to 0.7. The fall keeps the speed gain
of the last 150 ms of the flight, the acceleration along the velocity (none in
its first 50 ms, or when the acceleration is above 1200 units/s per second,
which only a wall, a bounce or a load gives): the player keeps strafing into
the bounce. Not the turn, which a strafe switch before the bounce reverses
(demo `weirdflick`: the old side's turn missed the face until too late);
within 400 ms after a strafe switch, though, the whole acceleration measured
since the switch (at least 40 ms of it), turn included, since the new side's
turn is then known (demos `misses` and `attempts`: a switch about 600 ms
before the bounce sent the speed gain alone past the face's end). When that
finds no bounce, the fall is tried again carrying the curve since the last
strafe switch (at most 800 ms, at least 40 ms of it): the turn of the
velocity and the speed gain. Measured over 150 ms at 333 the turn reads about
nothing, because rounding holds one velocity component still for stretches.
A player curving one way the whole fall into a 16-unit ramp beside a block
(demo `no_rpg_fired`) was predicted 30 units off the ramp, into the block's
side, until 15 ms before the bounce; the curve finds it, and 29 of 33
recorded bounces are found in time (28 before), with one more click on a
landing just short of a face (9 of 11 recorded misses, 8 before). The curve
first, or whenever one strafe was held so far, found only 19-20 of 33: most
players switch after the shot is planned. A
landing on walkable ground within 15 units in front of a bounce face counts as
reaching that face, since a bounce at the foot of a face is decided by a few
units. A landing a few units short of the face still looks like a bounce half
a second ahead, so Full clicks for it and the RPG fires after the landing
(all 6 recorded, whatever the allowance). On 21 recorded approaches to three bounces, 540-640 ms before them (when the
click is planned), this found 20 within -45 to +18 ms (5th to 95th
percentile); half the whole acceleration found 18, the free fall without
acceleration 6 of the first 13. The 45 ms delay keeps nearly all shots at or
after the bounce.

`setAutoRPGShot(ms)` (-1 cancels) plans the
click the sight's remaining time (`adsTransInTime`) and the measured click
delay earlier: from the click's send to the first command with the fire key
down, 80 ms until measured, later measurements followed with weight 0.3. When
that moment passed more than 100 ms ago, there is no click (it returns -1): a
bounce found far too late would get a shot long after it; one found a little
late still gets its shot, at most about 145 ms after the bounce. Otherwise the
engine sends it with the command that reaches that moment, in a snapshot of its
own, through `onAutoRPGClick` (`+attack` through the client command menu), and
the script lets go of the key as soon as the server has seen it down (the
sight keeps rising to the shot after a short click). One click per second at
most; a click of the player's own cancels the plan. A shot in the bounce
command meets the face again in the next one, which turns part of the push
into speed along it (a frame later gives 3-9 units more height on a capped
bounce); later shots lose about 0.064 units per millisecond.

## Route

Assisted runs may skip checkpoints and change route like any other run: that
marks the run any%, and it stays a TAS run. Since AutoFPS no longer uses
checkpoints (2026-12-09), nothing needs the route; until then a skipped
checkpoint loaded the player back.

The server sends `com_maxfps` like GSC `setClientDvar`, only when the value
changes, and waits while 32 or more reliable commands are unacknowledged.

## Storage

Migration 043 adds the `autorpg` setting (0 off, 1 assisted, 2 full). Assisted
runs are stored like any TAS run ([run category](tas.md#run-category)):
`playerRuns.hardTAS` and `checkpointStatistics.hardTAS`, save flag 256, and demo
and challenge mode bit 8.

## Tests

The `assists` catalogue group checks the composed controller on synthetic
movement states: immediate takeoff switches, heading bands, a long rise that
keeps the 48 ms speed choice, hax 200 choices against the full-`Pmove` best rate, the RPG rise hold, short and sustained returns to
333, new strafes, command-clock resets and observed frame rates. A synthetic
delivery queue checks requested and applied switch times. A complete
free-flight jump must keep 333 past the apex measured by full `Pmove` while
speed favors it, like the same flight without takeoff metadata. Independent
full `Pmove` comparisons cover standard FPS across speed, world heading, wish
angle and held or turning mouse input. These isolate air acceleration; they do
not replay a player's jump or test collisions.

The autostrafe suite (`run-tutorial-autofps.py --suite autostrafe`) runs full
`Pmove` commands: every W+A/W+D command at least matches the best view found by
sweeping the view in 0.05-degree steps, across speeds, headings and 333/250/200/125;
other keys are unchanged. Held W+A then W+D strafes check that no command loses
speed, the turn direction, the view rate, `delta_angles`, snapshot steps and
the client's own prediction from the turned view. It also checks that AutoFPS
predicts with autostrafe and the cost of both.

The GSC fixture (`run-assists-tas.py`) checks that switching an assist on marks
the current run TAS before it steers, that new, loaded and restored runs are
marked while one is on and not once all are off, that a finished run keeps its
category, that an unmarked, unstarted or noclip run never strafes whatever the
settings, that Auto RPG aims at 1 and also fires at 2 only in a marked run and
is off for a player connecting to the slot, play without a run, that Auto FPS keeps the run's FPS mode, old
tutorial saves, the assists menu ignoring malformed and removed-assist
responses, the `!assists` command forms through the command dispatcher (setting
and short names, every value word, reports, every assist at once, no standalone
assist commands, a run marked TAS by the command, and malformed words that change
nothing), client turning with an open chat, and that a test client firing the
real RPG with every other assist on is pushed the stock 64 units/s, and with
Auto RPG assisted gets that stock push along its aim (64 times cos 85 across). Test clients keep
a level view, so this covers the horizontal push. Neither fixture observes a
real client applying `com_maxfps`.
