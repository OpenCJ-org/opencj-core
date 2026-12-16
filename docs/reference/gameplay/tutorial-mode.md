# Tutorial mode

Tutorial mode is a separate run mode for new players with five assists, each
switched on or off by the player:

| Assist | Setting | Effect in a tutorial run |
| --- | --- | --- |
| Auto FPS | `autofps` | The server sets `com_maxfps` during jumps ([FPS rule](#fps-rule)). |
| Auto strafe | `autostrafe` | W+A and W+D in the air strafe and turn the view ([Autostrafe](#autostrafe)). |
| RPG boost | `rpgboost` | The RPG pushes at 85 instead of 64 units/s ([RPG push](#rpg-push)). |
| Bounce boost | `bounceboost` | A bounce leaves 15% faster ([Bounce assists](#bounce-assists)). |
| Easier bounce | `easierbounce` | Most failed bounces still bounce ([Bounce assists](#bounce-assists)). |

Tutorial runs never count for leaderboards, record notices, finish sounds or
challenges, and are never recorded as demos or clips.

Status: CoD4.

## First-connect introduction

A new account is asked "Are you familiar with the gameplay mechanics of CoD4
CodJumper?" on its first spawn (`opencj_tutorial_intro` menu). "No" leads to
the offer (`opencj_tutorial_offer`): the mechanics are complex and the learning
curve steep, so tutorial mode is strongly recommended. "Yes" there switches
every assist on, which makes the current and all new runs tutorial runs; the
[player guide](../ui/guide.md) then shows its lessons on the basics and opens the
tutorial menu, so the player sees each assist and can switch some off. After
either answer the guide shows its overview of OpenCJ to a new account.
Pending state is the saved `tutorialintro` setting: new accounts get it on,
answering switches it off, and closing a popup with Escape asks again on the
next connection (the overview waits until then). `!tutorialintro` shows the
introduction again on the next spawn.
Both popups dim the whole screen, also on widescreen displays.

Tutorial runs show a green graduation-cap "Tutorial" badge
(`opencj_icon_fps_tutorial`, built by `client-mod/source/build_mode_icons.py`)
in place of the FPS badge in the run HUD, the scoreboard and the runs board,
because the server picks their FPS. It needs a client build that includes the
material.

## Player behavior

`!tutorial` shows the [player guide](../ui/guide.md)'s lessons and then the
tutorial menu (`opencj_tutorial`). The Tutorial button below Game options in the
Escape menu opens the tutorial menu alone. It lists the five assists
with a one-line explanation and an Off/On control each, and a line about the
current and next run. `!tutorial on` and `!tutorial off` switch every assist;
each assist is also its own saved setting (`!autofps [on/off]` and so on).

New runs are tutorial runs while any assist is on. A run's mode is fixed when
the run is created:

- Turning an assist on during a normal run that has not started changes the
  run to a tutorial run in place.
- Otherwise it saves the current run (without a label) and stops it without
  moving the player, who then practises where they are (below). `!reset` starts
  a fresh tutorial run, `!rp` continues the saved run. If the save fails, the
  run stays a normal run and the assists are switched off again. A run without
  any saves cannot be restored or listed, so it is archived like `!reset`
  instead.
- **Practice without a run.** Without a run (after `!saverun`, after the switch
  above, or in the jump workshop) every assist that is on works at once where the
  player is, and the tutorial badge shows. Nothing is recorded without a run:
  no checkpoints, finishes, demos or clips. Saves made there carry the tutorial
  save flag; loading any save keeps practising. Turning every assist off ends
  practice; `!reset` then starts a normal run.
- A normal run never keeps assists on: loading a normal save into a run or
  restoring a normal run (`!rp`) switches every assist setting off, says so in
  chat, and the menu shows them off. Before 2026-12-14 the settings stayed on
  in the menu while doing nothing in the restored run.
- During a tutorial run each assist works while its setting is on; a change
  applies at once. Turning every assist off keeps the current tutorial run and
  makes the next run (`!reset`) a normal one. A chat line says so once: when the
  menu is closed (if every assist is still off), or at once for a chat command.
- Players who had the old `tutorial` setting on keep tutorial mode: migration
  038 gives every assist their stored value.
- The runs menu shows the tutorial badge in the FPS column of tutorial runs and
  a cyan `[Tutorial]` prefix on their names. Only the Any FPS filter lists them;
  their FPS is chosen by the server, so Classic and Standard exclude them.
- Loading a save into a run, including restoring a saved run, takes that run's
  mode from the save (save flag 512).

While a tutorial run is being played (started, playing, not in a demo or the
checkpoint editor), or during practice without a run, the server chooses the FPS (with Auto FPS on) and strafes
for the player (with Auto strafe on, see [Autostrafe](#autostrafe)). When auto
FPS stops, the player's own `com_maxfps` from before is given back. The standard/hax FPS settings never
load a tutorial run back, because the server changes the FPS on purpose.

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
- During a rise started by an RPG push, 333 protects height until shortly before
  the peak. The peak lead uses ping up to 300 ms. A push is an airborne upward
  gain of at least 50 units/s over one command with an RPG fired within 500 ms
  before or after it. An ordinary bounce without an RPG does not create this
  hold.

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
  `tutorial.gsc` runs console commands through the client command menu: they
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
  and measures its own within a few commands. A view set directly cannot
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
- A normal run turns autostrafe off at once, in the same call that sets the
  run mode, not at the next 50 ms check. It never applies outside tutorial runs.
- Noclip and UFO turn the tutorial's assists off, autostrafe and client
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

## RPG push

Firing a rocket launcher pushes the shooter against the aim direction. The
stock engine used a fixed 64 units/s for everyone; the engine now keeps one
speed per player, set by the native script method `setRPGPushSpeed(speed)`
(0 to 1000 units/s; other values are refused and return false) and read by
`getRPGPushSpeed()`. It returns to 64 when a player connects to the slot.

Tutorial runs with RPG boost on use 85 units/s, other runs 64. The script sets
the speed whenever the run mode or the assist changes (new run, in-place switch,
loading a save), so a normal run never fires with the tutorial push. Like the
stock push, it is applied on the server only and reaches the client with the
next snapshot.

## Bounce assists

Implemented in `server-ext/opencj_bounce.cpp`, with hooks in the engine's
`PM_StepSlideMove` and `PM_GroundTrace`; set per player by the native methods
`setBounceBoost(scale)` (1 to 2, stock 1; `getBounceBoost()`) and
`setEasierBounce(enabled)` (`isEasierBounce()`). Both return to stock when a
player connects to the slot, and the script sets them with every run mode or
assist change. With both off, movement is identical to the stock engine.

A stock bounce is the
step-up path of a jump finding a bounce face below the jump line (takeoff
height plus 39) and projecting the velocity along it, capped so the rise
reaches about the jump line. At the end of every command Pmove also replaces
the velocity with the distance actually moved when that is less than half of
it; a player stopped by the face has hardly moved, so such a bounce leaves as a
weak hop. Weak hops and falls too fast for the projection are how most bounces
fail.

- **Bounce boost** (tutorial runs: 1.15) multiplies the whole velocity of a
  stock bounce that rises along the face, after the height cap, so it rises
  about a third higher above the contact and leaves 15% faster. Slides (still
  falling along the face) and weak hops are not boosted.
- **Easier bounce** makes a bounce where the ground trace is about to end a
  jump on a bounce face below the jump line without a full bounce: a weak hop
  keeps its bounce's velocity, and a jump that was not redirected gets the
  projection of the fastest fall stock still redirects (stock only redirects a
  fall when that lowers the speed, so fall speed beyond that is dropped rather
  than turned into horizontal speed). Both are capped at the jump line like a
  stock bounce, never leave faster than the jump arrived, and end the jump, so
  it bounces once.
- Both start their velocity with the next command's move (a few milliseconds
  later) instead of the command that found the bounce, so the end-of-command
  rule cannot cut them. A spawn, load or teleport drops a waiting bounce.

Like the RPG push this runs on the server only: the client predicts the stock
bounce and is corrected by the next snapshot.

## Route

Tutorial runs may skip checkpoints and change route like any other run: that
marks the run any%, and it stays a tutorial run. Since AutoFPS no longer uses
checkpoints (2026-12-09), nothing needs the route; until then a skipped
checkpoint loaded the player back.

The server sends `com_maxfps` like GSC `setClientDvar`, only when the value
changes, and waits while 32 or more reliable commands are unacknowledged.

## Storage

Before a tutorial finish is recorded, the run is marked with
`playerRuns.tutorial = 1` (migration 027). If that cannot be confirmed, the
finish is not recorded. Ranking queries require `tutorial = 0`.

Tutorial runs start no run recording, so they never become published demos or
appear in live history viewing. `!record` is refused during a tutorial run, and
a clip recording already running stops when a tutorial run is played.

## Tests

The `tutorial-mode` catalogue group checks the composed controller on synthetic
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

The bounce suite (`run-tutorial-autofps.py --suite bounce`, map
`mp_bouncer_training`) finds bounce faces by tracing the map and runs 864 jumps
straight into them with full `Pmove`, over speeds into the face, fall speeds,
frame times and start positions, comparing whole trajectories. With
`--stock-binary` it requires identical stock trajectories on an engine without
the assists. It checks that bounce boost scales every stock bounce from the next
command on and changes nothing else; that easier bounce leaves stock bounces
alone, turns at least half of the failed ones into bounces (257 of 338 when
added), never rises higher above the jump line than stock bounces, never leaves
faster horizontally than the jump arrived and ends the jump; that bounce boost also scales an added bounce; and that neither assist
affects a player who did not jump, a contact above the jump line, or another
player. It does not cover oblique approaches or the client's prediction.

The paired GSC fixture checks the save flag and script API, including
autostrafe being off by default, following its own assist and stopping at once
for a normal run, a new normal run and a new player in the slot; the bounce
assists following their settings and the run mode; and the tutorial menu
ignoring malformed responses. It measures the RPG
push of a test client firing the real RPG (64 and 85 units/s), refused speeds,
the reset on connect and the push following run mode changes and the RPG boost
assist. Test clients keep
a level view, so this covers the horizontal push. Neither fixture observes a
real client applying `com_maxfps`.
