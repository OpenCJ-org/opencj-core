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
every assist on, which makes the current and all new runs tutorial runs, and
opens the tutorial menu so the player sees each assist and can switch some off.
Pending state is the saved `tutorialintro` setting: new accounts get it on,
answering switches it off, and closing a popup with Escape asks again on the
next connection. `!tutorialintro` shows the introduction again on the next spawn.
Both popups dim the whole screen, also on widescreen displays.

Tutorial runs show a green graduation-cap "Tutorial" badge
(`opencj_icon_fps_tutorial`, built by `client-mod/source/build_mode_icons.py`)
in place of the FPS badge in the run HUD, the scoreboard and the runs board,
because the server picks their FPS. It needs a client build that includes the
material.

## Player behavior

`!tutorial` opens the tutorial menu (`opencj_tutorial`), which is also the
Tutorial button below Game options in the Escape menu. It lists the five assists
with a one-line explanation and an Off/On control each, and a line about the
current and next run. `!tutorial on` and `!tutorial off` switch every assist;
each assist is also its own saved setting (`!autofps [on/off]` and so on).

New runs are tutorial runs while any assist is on. A run's mode is fixed when
the run is created:

- Turning an assist on during a normal run that has not started changes the
  run to a tutorial run in place.
- Otherwise it saves the current run (without a label), then starts a new
  tutorial run. If the save fails, the run stays as it is and the assists apply
  to the next run. A run without any saves cannot be restored or listed, so it
  is archived like `!reset` instead.
- During a tutorial run each assist works while its setting is on; a change
  applies at once. Turning every assist off keeps the current tutorial run and
  makes the next run (`!reset`) a normal one. A chat line says so once: when the
  menu is closed (if every assist is still off), or at once for a chat command.
- Players who had the old `tutorial` setting on keep tutorial mode: migration
  038 gives every assist their stored value.
- The runs menu shows the tutorial badge in the FPS column of tutorial runs and
  a cyan `[Tutorial]` prefix on their names. Only the Any FPS filter lists them;
  their FPS is chosen by the server, so Classic and Standard exclude them.
- Loading a save, including restoring a saved run, takes that run's mode from
  the save (save flag 512).

While a tutorial run is being played (started, playing, not in a demo or the
checkpoint editor), the server chooses the FPS (with Auto FPS on) and strafes
for the player (with Auto strafe on, see [Autostrafe](#autostrafe)). When auto
FPS stops, the player's own `com_maxfps` from before is given back. The standard/hax FPS settings never
load a tutorial run back, because the server changes the FPS on purpose.

## FPS rule

Implemented in `server-ext/opencj_autofps.cpp`:

- On the ground: 333. An ordinary jump may leave 333 as soon as the movement
  comparison favors 250 or 125. Otherwise, the opening phase ends at the arc's
  predicted apex: vertical speed at delivery is zero or downward. Prediction
  uses the current vertical speed, gravity, observed frame duration and per-frame
  rounding, advancing through up to 100 ms of ping. No elapsed-time cutoff or
  fixed fraction of the rise decides the switch. Different jump impulses and
  gravity therefore produce different switching times.
- After that opening releases 333, it compares only 250 and 125 for the rest of
  the same strafe. This is a tutorial assistance policy: horizontal acceleration
  alone can still favor 333 after the apex. Enabling control during a jump uses
  its existing arc, including an arc already falling, without starting a new hold.
- In the air, compare 333, 250 and 125 over 48 ms using the engine's acceleration
  and per-axis velocity rounding. After 24 ms of continuous input history, all
  candidates use the same predicted mouse turn, measured from recent yaw changes.
  Before that history is available, the comparison keeps the current strafe
  angle relative to velocity. A stationary mouse is distinguished from a mouse
  following the turning velocity. Near-ties use a 0.5 units/s advantage threshold;
  without movement keys the choice is 250.
- With a next checkpoint more than 32 units away that free flight could reach
  (the 333 flight to its height, gaining speed at up to 400 units/s per
  second, covers the horizontal distance), each candidate's speed is
  measured toward its nearest point instead of in any direction. A checkpoint
  only a bounce or another surface reaches leaves the plain speed comparison:
  before the bounce into `mp_mystic_v3`'s hard route, comparing speed toward
  it held 333 for 1.2 s, which added speed into the bounce face that the
  height cap discards and left the bounce with about 420 units/s along the
  face instead of 550 (engine replay of demo `tutorialmysticv3`, 2026-12-06). While the
  flight still reaches that point's height, the candidates compare the ground
  they cover before falling back to it: the speed after 48 ms held for the
  flight, plus the best candidate's gain kept up for it. 333's weaker gravity
  lengthens the flight, so it can win where 250 or 125 gains a little more speed
  in 48 ms, most often early in a long rise. Measured with an engine-exact
  movement search on the mp_mystic_v3 bounce (2026-12-04): with AutoFPS
  choosing every rate, the plain 48 ms comparison left 333 at strafe starts and in the rise after the bounce,
  and the best search missed by 82 units; with this comparison it landed
  (margin 24; with the search's own rates, 29).
- A turn can initially reduce horizontal speed while redirecting movement.
  When all three candidates push along the same world axis, 333 can supply the
  strongest steering. That steering advantage can request 333 during the turn
  instead of waiting for the velocity to cross the axis and gain speed again.
  Holding that angle retains 333 while its same-direction push remains stronger.
  This does not bypass the ordinary opening restriction or invent a new timer;
  when the candidates push in different directions, their speed comparison still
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
  phase, so a legitimate new strafe may use 333 immediately. During an ordinary
  opening, only an opposite movement direction, a bounce or a mouse backturn of
  at least two degrees ends its lower-cap restriction; small jitter and changing
  between adjacent movement keys do not. Small opposite mouse samples preserve
  qualified steering history. A positive command-time gap discards stale steering
  prediction but preserves the same jump's opening restriction. Landings, control
  resets and backward command time also reset that restriction.
- Scripts report the nearest point of the nearest next checkpoint every server
  frame. Height can override the speed choice when 333 reaches a landing that
  the selected lower cap would miss. The arrival calculation includes that
  candidate's own horizontal speed gain. A rising trajectory's peak is used
  only when its lower-cap peak is actually below the target, rather than
  requiring an additional 48 units above it. Two units of predicted arrival
  clearance release height assistance; the old 32-unit clearance is not required.
  Without a next checkpoint there is no checkpoint-height override. Necessary
  height takes priority over the ordinary opening restriction.
- During a rise started by an RPG push, 333 protects height until shortly before
  the peak, or until the next landing has enough clearance. The peak lead uses
  ping up to 300 ms. A push is an airborne upward gain of at least 50 units/s
  over one command with an RPG fired within 500 ms before or after it. An
  ordinary bounce without an RPG does not create this hold. RPG height protection
  also takes priority over the ordinary opening restriction.

The frame rate affects both horizontal acceleration and height: per-frame
rounding gives effective gravity of 2000/3 units/s^2 at 333 FPS and 750 at 250
and 125 FPS. Horizontal gain depends on speed, world heading and wish direction,
so a particular sequence such as `32-21` is not a universal rule for a jump.

A changed request is sent with an extra snapshot immediately, at most once per
player per server frame (`opencj_autofps_immediate`, default on). While AutoFPS
is on, `cl_maxpackets` is raised to 100 for clients that report their value,
then restored afterwards.

Limits: this predicts free flight with recent input, not future key changes,
collision contacts or bounce timing. Before a bounce it does not know where the
bounce face is, so it compares plain speed there and cannot favour speed along
the face over speed into it. Checkpoint arrival still approximates a
straight approach. Prediction is bounded and cannot remove arbitrary network
jitter or long latency. Synthetic controller and full-engine checks do not prove
that a real client applies every switch at the intended moment.

## Autostrafe

Implemented in `server-ext/opencj_autostrafe.cpp`; always on while the server
chooses the FPS, with no setting of its own.

- Only W+A and W+D in free flight. W alone, A or D alone, S, no keys, the
  ground, ladders and contacts keep the engine's own movement.
- Every command takes the wish direction that gives the most horizontal speed
  after the engine's per-axis velocity rounding, on the held side (W+A turns
  left, W+D right). Candidates are scored with the engine's own acceleration
  and rounding: one per interval where the rounded result cannot change, plus
  samples where the speed limit shortens the step, including the angle that
  adds nothing, so a command never loses speed. Many angles usually give the
  same result; then the command uses the player's own view direction if that
  is one of them, otherwise the one closest to the textbook angle
  `acos((wishspeed - step) / speed)` with a quarter-degree margin from the
  angles where the result changes.
- The server-turned view turns with it: 45 degrees beside the chosen
  direction, led by the velocity's turn in that command. The client-turned
  view instead follows the textbook angle from the velocity after the
  command, which changes smoothly; the chosen direction can lie a degree or
  more to either side and moves from command to command. Speed does not
  depend on which: the server accelerates along its own choice whenever the
  view's direction is not among the fastest.
- From takeoff to landing the client turns its own view (client turning).
  `tutorial.gsc` runs console commands through the client command menu: they
  save the player's `m_yaw` and `cl_yawspeed` in archived dvars, set `m_yaw 0`
  (the mouse no longer turns left or right; looking up and down still works)
  and hold `+left`. The server then sets `cl_yawspeed` to the target's own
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
  most 750 degrees per second). A difference over 6 degrees (a side switch)
  instead swings like a hand on a mouse: the rate grows by at most 400
  degrees per second per 50 ms snapshot and slows down in time to arrive
  within 3 degrees, keeping 0.3 of a
  snapshot in reserve for a rate that lands late, so a 60 degree switch
  turns at about 400, 520 and 230 degrees per second (150 ms). Before it
  the view eased into a switch with the 100 ms time constant, which took
  240-400 ms against a player's 145-190 ms at 550-710 degrees per second
  (demos `tutorialmysticv3` and `mysticv3nontut`, 2026-12-06). The view
  never turns back against the held keys. Once a strafe's view has come
  within 5 degrees of the target, a view ahead slows down to 30% of the
  target's rate instead of stopping, since a stop and restart reads as a
  jerk; before that (a switch that overshot) it stops until the target
  catches up. At takeoff the mouse keeps turning the view until client
  turning starts: a view up to 15 degrees ahead waits for the target there,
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
2 in 3 runs do as well; 6 in 40 overshoot a switch by over 12 degrees (a
fast swing rate landing a snapshot late), the worst by 29. Until 2026-12-08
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

A stock bounce (see the `cj-movement-mechanics` skill, `surfaces.md`) is the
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

Tutorial runs follow a route, because the height check aims at the next
checkpoint. Triggering a checkpoint that would start any% (a skipped
checkpoint or a route change) does not count: the player is loaded back to
their last save, or the run starts over when it has no saves. Saving is
refused (`Cannot save here: tutorial runs follow the route`) while such a load
is pending or while touching such a checkpoint.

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
movement states: immediate takeoff switches, heading bands, short and sustained
returns to 333, new strafes, height clearance, command-clock resets and observed
frame rates. A synthetic delivery queue checks requested and applied switch
times. Complete free-flight trajectories check the opening transition against
the maximum height measured by full `Pmove`, at zero and 50 ms delivery delay.
Short hops, higher jumps and different gravity settings must follow their own
apices; a control without takeoff metadata keeps 333 for more than a second.
Late activation, renewed strafes, bounces and height exceptions are also covered.
Independent full `Pmove` comparisons cover standard FPS across speed,
world heading, wish angle and held or turning mouse input. These isolate air
acceleration; they do not replay a player's jump or test collisions.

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
