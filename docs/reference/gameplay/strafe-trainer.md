# Strafe trainer (setting `strafetrainer`)

While strafing in the air, a strip under the crosshair shows whether you turn
the mouse too slowly, right or too fast. Turn it on in the HUD settings menu
(Visual helper: Strafe trainer) or with `!strafetrainer on` (stored with the
account's other settings, default off). It helps a new player
go from watching the autostrafe assist to strafing on their own. Display only:
it never changes movement, inputs, FPS, runs or categories, so runs with it on
stay normal runs.

## What it shows

The white line in the middle is your aim. The strip slides as you move the
mouse, like the FPS wheel strip, and is coloured by what aiming there does:

- **Orange**: you turn the mouse too slowly. Your path curves into your aim,
  the game cuts the push short and its rounding throws it away; you gain
  nothing.
- **Green**: aiming there gains (almost) the most this strafe can gain right
  now.
- **Red**: you turn too fast. The push leaves the range where the game's
  rounding keeps it, so you gain nothing or lose speed.

Turning left (A held) the red side is left of the green, turning right it is
right. Above the aim line one steady word says the same: **TURN FASTER**
(orange), **GOOD** (green) or **TURN SLOWER** (red). The strip itself carries
no text, because it slides with every mouse movement. The word comes from the
server, so it changes about a ping after the colours, and it stays at least
0.3 seconds so an aim on an edge does not flicker. No strip: no A or D key is held, you
are on the ground, or no direction gains at the current frame rate (for example
333 FPS turning close to the next map axis, where the FPS wheel shows a better
rate). After a spawn or load the strip waits for a jump, like the FPS wheel. It
describes the held keys: W+A and A (left) or W+D and D (right), also without W.

The FPS wheel and the strafe trainer use the same screen strip, so only one can be
on: turning one on turns the other off. The HUD settings menu therefore has one
row for both, Visual helper: Off, FPS wheel or Strafe trainer. The compass map is hidden while the
strip shows; the checkpoint pointers on the compass stay.

## How it is measured

The server measures the good range from the player's own speed, frame rate and
keys, every 50 ms while they strafe in the air
([`opencj_strafetrainer.cpp`](../../../server-ext/opencj_strafetrainer.cpp)). It
tries every push direction from the velocity in half-degree steps, holds each
for 48 ms while the velocity turns (as a player holding the angle would), with
the engine's own air acceleration (`PM_Accelerate`) and its rounding of the
velocity to whole units after every frame. Directions gaining at least 90% of
the best are good. Inside the range the gain is flat in most strafes: every
direction adds the same rounded steps.

## How it is drawn

The client's compass ticker tape draws the strip and scrolls it by the view on
every frame, so it follows the mouse without delay
([HUD module](../../../server-gsc/opencj/huds/hudstrafetrainer.gsc), strips from
`client-mod/source/build_strafe_trainer.py`). The tape centres the texture
position `(north - view yaw) / 360`; the server sends this player a compass
north yaw (configstring 822) that puts the strip's green centre on the middle of
the good range, moved on by the velocity's turn over the player's ping plus one
server frame. North only changes as the path curves, at most once per server
frame. The word compares the view of the player's newest command with the range
measured for it. The green part comes in six widths (3, 6, 10, 16, 25 and 40 degrees);
the strip shown is the widest that fits inside the measured range, centred on
it, so green never covers a direction outside the range.

## Tested against the engine

[`strafe-trainer-engine.cpp`](../../../dev-tools/tests/strafe-trainer-engine.cpp)
(`strafe-trainer` test group) compares the trainer's range, taken through a real
movement command, with an independent sweep: a test player holds each direction
with real W/A/S/D presses and view angles through the engine's full movement
code. It covers 125, 250 and 333 FPS, 300, 450, 650 and 900 u/s, directions
from on a map axis to 80 degrees past it, and W+A, W+D, A and D. In every cell
the trainer shows a range exactly when some direction gains, both edges match the
sweep within a degree, aiming in the middle of the range gains at least 90% of
the best, and aiming 2 degrees outside either edge gains less. It also checks
that the trainer leaves movement unchanged and that the lead follows the
velocity's turn.

Measured with that sweep, the near edge is just past the textbook angle
`acos((190 - step) / speed)` at every speed and frame rate (about 52 degrees from
the velocity at 300 u/s, 66 at 450, 74 at 650, 78 at 900). The far edge depends
on the direction: it is where the push leaves the rounding window of the axis it
adds to, so the range narrows as the strafe turns towards the next map axis and
vanishes where that frame rate stops gaining.

## Not covered

How the strip looks and follows in game has been checked only by playing. The
lead uses an estimate of one server frame on top of the ping. The halfbeat limit
(`!allowhalfbeat` off) can cut the gain of an A or D phase below what the strip
promises. Spectators do not see a player's strip.
