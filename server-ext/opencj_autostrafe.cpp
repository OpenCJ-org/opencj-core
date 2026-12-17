// The autostrafe assist: the server picks the air wish direction of W+A and W+D
// commands and turns the view to match.
//
// Air acceleration adds at most `frame seconds x max(stopspeed, wish speed)`
// along the wish direction, limited so that velocity . wishdir stays at or
// below the wish speed, and the engine rounds every velocity component to a
// whole number at the end of the command. Which wish direction gains the most
// therefore depends on rounding, not only on the textbook angle
// acos((wishspeed - step) / speed). The choice below scores a small set of
// candidate angles with the engine's own acceleration and rounding: one in each
// interval where the rounded result cannot change, plus samples where the speed
// limit shortens the step.
//
// Many angles usually give the same rounded result. When the direction the
// player's own view gives for the keys is one of them, the command uses exactly
// that direction: the client predicts its movement from the same view without
// autostrafe, so it then reaches the same velocity. Otherwise it uses the
// fastest angle closest to the textbook angle, which turns smoothly with the
// velocity, keeping a margin from the angles where the result changes.
//
// The view is steered towards that textbook-side choice either way, so it
// stays inside the fastest range instead of drifting to its edge. It leads the
// choice by the velocity's turn in this command, so that the next command's
// own direction lands where this choice lay relative to the velocity.
//
// With client turning the client turns its own view every frame: the client
// mod holds +left with the mouse's yaw off, and the server sets cl_yawspeed to
// the target's turn rate plus a correction, aimed at where the target will be
// when the change arrives a ping later. Each change leaves at once with its own
// snapshot, so it arrives about a ping after the command that caused it. The
// view then turns smoothly and the client's own prediction sees the same view
// as the server. Without it, the
// view is turned on the server through delta_angles, which reaches the client
// with each snapshot, so the client sees it in snapshot-sized steps.
// Following the target's smooth turn and limiting the correction rate keeps
// those steps small, including when the held side switches.
//
// With client turning a side switch does not swing: the server moves the
// view straight to the new side's target through delta_angles, sent in the
// same snapshot as the new side's turn rate, and the client turning carries
// on from there. A swing was a fast rate, a slower one and a stop sent a
// snapshot apart; when the slowing rate reached the client a snapshot late
// (network jitter), the view kept turning fast and overshot by 30 degrees and
// more, up to 80 in simulation (demo autostrafepls, 2026-12-08). A view set
// directly cannot overshoot.

#include "opencj_autostrafe.hpp"
#ifdef COD4

#include <math.h>
#include <string.h>

extern "C" void OpenCJ_PM_Accelerate(playerState_t *playerState, const pml_t *movementFrame,
                                     const float *wishDirection, float wishSpeed,
                                     float acceleration);
extern "C" void Sys_SnapVector(float *vector);

/**************************************************************************
 * Constants                                                              *
 **************************************************************************/

// PM_AirMove's acceleration factor.
static const float AIR_ACCELERATION = 1.0f;

// Below this horizontal speed the velocity has no reliable direction to strafe
// around; the player's own keys and view decide, as without autostrafe.
static const float MIN_STEERING_SPEED = 1.0f;

// Where the speed limit shortens the step, the rounded result changes with the
// step length as well as the angle. That band is under a degree wide at
// strafing speeds, so a few evenly spaced samples cover it.
static const int SHORTENED_STEP_SAMPLES = 8;

// Distance kept from angles where the rounded result changes. The view
// follows the choice with a lead of the velocity's turn, but that turn varies
// by about 0.1 degrees from
// command to command and the client's view differs from the server's by
// command-angle rounding (360/65536 degrees). A quarter degree keeps the next
// command's own direction on the chosen side.
static const float ROUNDING_MARGIN_RADIANS = float(0.25 * M_PI / 180.0);

// Rounding boundaries per axis: a step of at most 9.5 units (50 ms frames)
// crosses at most 20 half-unit boundaries, each giving two wish angles.
static const int MAX_ROUNDING_BOUNDARIES = 96;

// Every range one side of a frame can produce: the shortened-step samples plus
// one per gap between the full-step edge, the boundaries and the half turn.
static const int MAX_OFFSET_RANGES = SHORTENED_STEP_SAMPLES + MAX_ROUNDING_BOUNDARIES + 2;

// Directions tried for the best result when the player is nearly standing still.
static const int STANDSTILL_DIRECTIONS = 64;

// W+A and W+D point 45 degrees to the side of the view.
static const float WISH_OFFSET_FROM_VIEW_DEGREES = 45.0f;

// View correction: the remaining difference shrinks with this time constant,
// but never faster than the rate limit. A switch from W+A to W+D moves the
// target by 20-50 degrees; 150 degrees per second spreads that over several
// snapshots instead of one large jump. The short time constant settles the
// last degree within about 0.2 s, so the client's own prediction from the
// turned view soon matches the server again.
static const float VIEW_CORRECTION_TIME_CONSTANT_MS = 40.0f;
static const float MAX_VIEW_CORRECTION_DEGREES_PER_SECOND = 150.0f;

// Within one strafe the target turns smoothly with the velocity (up to about
// 60 degrees per second at 333 FPS) and with the textbook angle as speed grows.
// The view follows such turns at once. A faster change (the fastest rounded
// result moved to another angle, or a wall redirected the velocity) goes
// through the limited correction instead.
static const float MAX_FOLLOWED_TARGET_TURN_DEGREES_PER_SECOND = 90.0f;

// A view ahead of the target in the held direction (the mouse kept turning
// after takeoff until client turning locked it) waits for the target instead
// of turning back, when it is at most this far ahead. Turning it back made a
// visible jerk at every takeoff (demo tutorialmysticv3, 2026-12-06). Further
// ahead, it turns back at most this fast. The server-turned view still
// corrects leads up to MAX_CORRECTED_LEAD_DEGREES both ways: the steering
// choice moves by a degree or so from command to command, and following it
// keeps the client's own prediction in step with the server.
static const float MAX_WAITED_LEAD_DEGREES = 15.0f;
static const float MAX_CORRECTED_LEAD_DEGREES = 2.0f;
static const float MAX_BACK_TURN_DEGREES_PER_SECOND = 60.0f;

// Client turning. A rate leaves with a snapshot sent while the command that
// caused it is processed, and the client turns at it from some later command
// on: the first at or after the client's clock reaches the next snapshot time,
// since a client acts on server commands when it moves to a new snapshot (in
// demos "mismatch" and "mismatch2" every change of rate fell within the same
// few milliseconds of the 50 ms snapshot cycle). Times are in the client's command clock; the delay from a command to the
// one that shows its rate is about the client's ping, which it starts from, and
// is then learned from the commands. A rate left waiting for the next regular
// snapshot would arrive 0-50 ms later depending on where in the server frame
// it was chosen, or early when AutoFPS sends a snapshot for a frame rate
// change: at 400 degrees per second that spread overshot a side switch by
// about 12 degrees (demo "mismatch", mp_mystic_v3, 2026-12-04).
static const int INITIAL_APPLY_DELAY_MS = 50;
static const float MIN_APPLY_DELAY_MS = -200.0f;
static const float MAX_APPLY_DELAY_MS = 1000.0f;
static const float APPLY_DELAY_LEARNING_SHARE = 0.25f;
// Angles in commands have a resolution of 0.0055 degrees, so a rate read from
// the view change over one command interval may be off by this much over the
// interval.
static const float RATE_READ_TOLERANCE_DEGREES = 0.012f;
// How much earlier than expected a rate may show; network delivery varies by
// tens of milliseconds. A rate planned for a slot start shows there, or a
// slot earlier or later while the lead it needs is learned.
static const float APPLY_DELAY_SPREAD_MS = 50.0f;
// Rates take effect only at the client's snapshot times (slot starts). Their
// phase is learned from each change seen; the lead a rate needs to make a slot
// start is raised past every slot it missed, plus this margin, lowered when a
// rate made an earlier slot, and eased down by SLOT_LEAD_EASING_MS for every
// rate sent. A lead too large by most of a slot makes rates arrive a slot
// early; too small, a slot late; easing keeps misses to about one in 80.
static const float SLOT_PHASE_LEARNING_SHARE = 0.25f;
static const float SLOT_LEAD_MARGIN_MS = 8.0f;
static const float SLOT_LEAD_EASING_MS = 0.1f;
static const int DEFAULT_COMMAND_INTERVAL_MS = 8;
static const int MAX_OBSERVED_COMMAND_INTERVAL_MS = 20;
// A rate not seen this long after it was due means the client does not turn.
static const int UNRESPONSIVE_AFTER_MS = 500;
// The remaining difference is turned away with this time constant on top of
// the target's own turn rate. The controller accounts for every rate still on
// its way, so the delay does not make it overshoot. With 50 ms slots, 100 ms
// closes half the remaining difference per slot, so a rate that takes effect
// a slot later than planned still stops short of the target instead of
// turning past it and back.
static const float CLIENT_TURN_TIME_CONSTANT_SECONDS = 0.10f;
// A switch from W+A to W+D moves the target by 20-60 degrees. Beyond
// SWING_START_DEGREES (until within SWING_END_DEGREES; smaller differences
// within a strafe keep the gentle correction, so a late rate does not make
// the turn wobble) the view swings like a hand on a mouse: the turn rate
// grows by at most SWING_ACCELERATION and
// slows down in time to arrive, without the long easing-in tail of the time
// constant above (with it a 60 degree switch took 240-400 ms against a
// player's 145-190 ms at 550-710 degrees per second, demos tutorialmysticv3
// and mysticv3nontut, 2026-12-06). Rates change only at snapshot times, so
// the swing is planned in whole slots, and only once the client's slots are
// known. Its slowing down keeps SWING_LATE_SLOT_SHARE of a slot in reserve:
// planned to the degree, a slowing rate that took effect a slot late (the
// learned delay 20 ms off) overshot a switch by 13 degrees in the simulation.
// At 50 ms slots a 60 degree switch turns at about 400, 520 and 230 degrees
// per second, 150 ms in all.
static const float MAX_CLIENT_TURN_DEGREES_PER_SECOND = 750.0f;
static const float SWING_ACCELERATION_DEGREES_PER_SECOND_SQUARED = 8000.0f;
static const float SWING_START_DEGREES = 6.0f;
static const float SWING_END_DEGREES = 3.0f;
static const float SWING_LATE_SLOT_SHARE = 0.3f;
// The target's turn rate is the smoothed change between commands; a faster
// change is a jump (a side switch or a wall), which the correction handles
// instead. The velocity's direction is rounded with it every command, which
// moves the target by about 0.1 degrees from command to command: over 3 ms
// that alone reads as 30 degrees per second, so the rate is smoothed over
// three snapshot intervals. A strafe's own turn rate changes far slower.
static const float MAX_TRACKED_TARGET_RATE_DEGREES_PER_SECOND = 150.0f;
static const float TARGET_RATE_SMOOTHING_MS = 150.0f;
// On a side with no rate to start from, the first rate waits until the
// target's turn has been measured this long: sent at once, it would carry no
// turn, and until the client's snapshot phase is known the next rate waits
// for it to show (a ping and more).
static const float MIN_MEASURED_TARGET_RATE_MS = 24.0f;
// Within one strafe, a difference this small is left alone: correcting it
// would change the turn rate every snapshot for an offset nobody can see.
// Beyond it, a difference up to CLIENT_TURN_GENTLE_RANGE_DEGREES is turned
// away gently: a rate that lands a snapshot early or late (network jitter)
// then barely changes the turn, where the full time constant made the rate
// swing up and down by tens of degrees per second and sometimes turn back.
static const float CLIENT_TURN_DEAD_BAND_DEGREES = 0.5f;
static const float CLIENT_TURN_GENTLE_RANGE_DEGREES = 1.0f;
static const float CLIENT_TURN_GENTLE_TIME_CONSTANT_SECONDS = 0.30f;
// The client-turned view aims this much further from the velocity than the
// textbook angle with its rounding margin. Just inside the textbook angle the
// speed limit shortens the step and the engine's rounding leaves the velocity
// as it was: a client whose view sits there predicts no gain while the server,
// steering along its own choice, gains, and each snapshot then jumps the
// client's speed forward (demos "bestdirection" and "textbookangle",
// 2026-12-10: no gain predicted in 67-92% of the frames whose view was more
// than half a degree inside). The view is left up to the gentle range off its
// target, so the target keeps that much distance. In full Pmove at 250 and 333
// FPS with the view a degree off either way, the client then predicts no gain
// in 1% of commands instead of 25-36%. The server's speed does not depend on
// it; each further degree costs a few percent of the gain the client predicts.
static const float CLIENT_VIEW_EDGE_MARGIN_DEGREES = CLIENT_TURN_GENTLE_RANGE_DEGREES;
// The velocity's own turn rate changes at once when the frame rate does
// (rounding: at 250 FPS it can turn several times slower than at 333). The
// target's measured rate then counts only this much of its history, so it
// follows within a few commands instead of over the whole smoothing time;
// averaged over 150 ms, the view ran several degrees ahead after each AutoFPS
// change and stopped until the target caught up (demo tutorialmysticv3).
static const float FRAME_CHANGE_TARGET_RATE_WEIGHT_MS = 24.0f;
// Once a strafe's view has come within TRACKED_DEGREES of the target, a view
// ahead of it slows down to this share of the target's turn rate but does not
// stop: a stop and restart read as a jerk. Before that it stops, so the lead
// does not grow: slowing down there let a switch overshoot 25 degrees with
// rates arriving up to 40 ms late at random (simulation). A switch that
// overshot by more than SWING_START_DEGREES (a slowing rate that took effect a
// snapshot late) swings back instead: waiting left the view up to 30 degrees
// off for seconds when the target turned slowly at high speed (demo
// autostrafepls, 2026-12-08). Smaller leads and the takeoff handover still
// wait, so the view never turns back for an offset hardly anyone can see.
// The turn back is limited like the server-turned view's correction: at full
// swing speed a late rate overshot again and the view swung to and fro at
// high ping with network jitter (simulation).
static const float MIN_AHEAD_TURN_RATE_SHARE = 0.3f;
static const float MAX_OVERSHOOT_BACK_TURN_DEGREES_PER_SECOND = 150.0f;
static const float TRACKED_DEGREES = 5.0f;
// The takeoff handover ends once the view is this close to the target.
static const float HANDOVER_DONE_DEGREES = 2.0f;
// Players release one strafe key before pressing the other: in demo
// "overstrafe" (2026-12-10) every switch went through 75-100 ms of W alone.
// The other side within this long after the last one is still a switch (and
// snaps); started as a new takeoff it swung instead, and overshot 15 degrees.
static const int MAX_SWITCH_KEY_GAP_MS = 250;
// A wall or other contact can turn the velocity, and with it the target, by
// tens of degrees in one command. A jump of the target larger than this within
// one strafe swings the view there like a hand on a mouse (contactSwing), in
// either direction: turned back at the overshoot limit instead, the view crept
// after a bounce's wall at 150 degrees per second (demo autorpg_noheight,
// 2026-12-16: 47 degrees in one command), and snapped like a switch it changed
// in an instant, which read as robotic (demo viewangle_weird, 2026-12-17: 100
// degrees at once). Side switches in a flight that met a wall swing too (the
// turnaround off a wall); other switches still snap. A strafe's own target
// turns at most 150 degrees per second, under a degree per command even 50 ms
// apart.
static const float CONTACT_TARGET_JUMP_DEGREES = 15.0f;
// Until the client's snapshot phase is known, one rate (and snapshot) per
// 50 ms at most, so that each change can be seen on its own; none for
// differences too small to see.
static const int MIN_TURN_RATE_SEND_INTERVAL_MS = 50;
static const float MIN_TURN_RATE_CHANGE_DEGREES_PER_SECOND = 1.0f;

static const float DEGREES_PER_RADIAN = float(180.0 / M_PI);

// Wall turn (turnsAwayFromWall). A command that changes the horizontal velocity
// by at least this much (units/s) while the vertical speed only follows gravity
// met a wall. One air frame adds at most 1.5 units/s (8 ms at 190) and the
// end-of-command rounding moves each component by at most half a unit; the
// wall behind a bounce on mp_blue2 took 90-300 units/s (recordings of
// 2026-12-17). Every command counts, also those autostrafe does not steer:
// sliding up a bounce face into that wall, the face still counts as ground
// contact for the engine, so autostrafe does not choose those commands.
static const float MIN_WALL_REMOVED_SPEED = 5.0f;
// Commands further apart than this (lag, a load) are not compared.
static const int MAX_WALL_COMMAND_GAP_MS = 50;
// A vertical speed further than this from gravity's result means a slope, a
// bounce face, a step-up or a ceiling instead of a wall.
static const float MAX_WALL_VERTICAL_DIFFERENCE = 2.0f;
// The wall turn ends once the velocity points this far away from the wall's
// surface (degrees); the recorded turnarounds landed about 50 degrees away.
static const float WALL_TURN_END_DEGREES = 45.0f;
// A wall that kept at least this share of the horizontal speed was met at a
// glancing angle: the velocity still goes on forward along it, so turning away
// from it carries on past it rather than back, and the strafe held through it
// may start the turn. Recorded walls (2026-12-17): a landed jump on mp_blue2
// turned away with the same strafe after keeping 83% (demo mp_blue2), its
// autostrafe attempt kept 84% (tooslow); head-on walls kept 2-48%, where
// turning away means turning back: the same strafe there must not turn
// (thisonedoesntwork, 2-11%), the other one turns around (attempts, 34-48%).
static const float GLANCING_WALL_KEPT_SHARE = 0.6f;
// A wall that kept less than this share stopped the player dead: there is no
// way along it to turn from, and turning away only sends the player back. Such
// a wall starts no wall turn; the keys steer as without it. A bounce blocked by
// the face beside a small ramp on mp_blue2 kept 0-1% and the player switched
// strafe there to go on forward over it, and was turned back instead (demo
// weird, 2026-12-17); recorded turnarounds the player wanted kept 34-48%.
static const float STOPPED_WALL_KEPT_SHARE = 0.2f;
// A wall whose normal differs this much from the remembered one is another
// wall: the side held when meeting it is remembered afresh.
static const float OTHER_WALL_DEGREES = 30.0f;
// A wall turn's direction may lose this much speed per command at most: the
// rounding crumb of a turn along a map axis, as for a strafe crossing an axis.
static const float WALL_TURN_MAX_SPEED_LOSS = 0.01f;
static const int WALL_GROUND_ENTITY_NONE = 1023;

/**************************************************************************
 * Per-client state                                                       *
 **************************************************************************/

struct AutoStrafeClient
{
    bool enabled;
    // Written by the acceleration hook for the command being simulated and
    // consumed by the view turn after that command.
    bool hasChosenWish;
    int chosenCommandTime;
    int chosenFrameMs;
    int chosenSide;
    float steeringWishYawDegrees;
    float velocityYawBeforeDegrees;
    // The client-turned view's offset from the velocity
    // (opencj_autoStrafeClientViewOffset).
    bool hasClientViewOffset;
    float clientViewOffsetDegrees;
    // The previous command's view target while autostrafe keeps turning the view.
    bool hasViewTarget;
    int viewTargetSide;
    float viewTargetYawDegrees;
    // Client turning (see opencj_autoStrafeSetClientTurn). The controller starts
    // on the first command after client turning was switched on, in that
    // command's clock.
    bool clientTurns;
    bool turnControllerPending;
    AutoStrafeTurnController turnController;
    // The velocity's smoothed turn rate while autostrafe steers one side, and
    // the rate the client's start commands set (getAutoStrafeStartTurnRate):
    // the client's turn then starts turning with the strafe instead of
    // standing still until the first rate arrives (a ping and a snapshot).
    int velocityTurnSide;
    float velocityTurnRate;
    float velocityTurnWeightMs;
    float startTurnRate;
    // Wall turn: the velocity and command time at the end of the last command
    // in the air, the horizontal normal of the last wall that stopped part of
    // the velocity in this flight and the side held when meeting it, and
    // whether the strafe turned away from it in this command and at any time
    // in this flight. Landing clears them.
    bool hasFlightVelocity;
    float flightVelocity[3];
    int flightCommandTime;
    bool hasWall;
    float wallNormal[2];
    int wallContactSide;
    // The share of the horizontal speed this wall kept when it was met.
    float wallKeptShare;
    bool turningAwayFromWall;
    bool turnedAwayFromWall;
};

static AutoStrafeClient autoStrafeClients[MAX_CLIENTS];

static bool isValidClientNum(int clientNum)
{
    return clientNum >= 0 && clientNum < MAX_CLIENTS;
}

static float wrapDegrees(float angleDegrees)
{
    return remainderf(angleDegrees, 360.0f);
}

/**************************************************************************
 * Wish direction                                                         *
 **************************************************************************/

// Accelerates with the engine along yawRadians and returns how far the
// velocity's direction turns towards side (radians, negative: the other way)
// after the end-of-command rounding. The velocity is restored.
static float roundedTurnForWishYaw(playerState_t *playerState, const pml_t *movementFrame,
                                   float wishSpeed, float yawRadians, int side)
{
    float startVelocity[3] = {playerState->velocity[0], playerState->velocity[1],
                              playerState->velocity[2]};
    float wishDirection[3] = {cosf(yawRadians), sinf(yawRadians), 0};
    OpenCJ_PM_Accelerate(playerState, movementFrame, wishDirection, wishSpeed, AIR_ACCELERATION);
    float roundedVelocity[3] = {playerState->velocity[0], playerState->velocity[1],
                                playerState->velocity[2]};
    Sys_SnapVector(roundedVelocity);
    playerState->velocity[0] = startVelocity[0];
    playerState->velocity[1] = startVelocity[1];
    playerState->velocity[2] = startVelocity[2];
    float turn = atan2f(roundedVelocity[1], roundedVelocity[0]) - atan2f(startVelocity[1], startVelocity[0]);
    return side * remainderf(turn, float(2 * M_PI));
}

// Accelerates with the engine along yawRadians and returns the horizontal speed
// after the end-of-command rounding. The velocity is restored.
static float roundedSpeedForWishYaw(playerState_t *playerState, const pml_t *movementFrame,
                                    float wishSpeed, float yawRadians)
{
    float startVelocity[3] = {playerState->velocity[0], playerState->velocity[1],
                              playerState->velocity[2]};
    float wishDirection[3] = {cosf(yawRadians), sinf(yawRadians), 0};
    OpenCJ_PM_Accelerate(playerState, movementFrame, wishDirection, wishSpeed, AIR_ACCELERATION);

    float roundedVelocity[3] = {playerState->velocity[0], playerState->velocity[1],
                                playerState->velocity[2]};
    Sys_SnapVector(roundedVelocity);
    playerState->velocity[0] = startVelocity[0];
    playerState->velocity[1] = startVelocity[1];
    playerState->velocity[2] = startVelocity[2];
    return hypotf(roundedVelocity[0], roundedVelocity[1]);
}

// Length of the change the engine adds in this frame when the speed limit does
// not shorten it: directly against the velocity, velocity . wishdir is
// negative, so the whole step applies. The velocity is restored.
static float measureFullStep(playerState_t *playerState, const pml_t *movementFrame,
                             float wishSpeed, float velocityYawRadians)
{
    float startVelocity[3] = {playerState->velocity[0], playerState->velocity[1],
                              playerState->velocity[2]};
    float againstVelocity[3] = {-cosf(velocityYawRadians), -sinf(velocityYawRadians), 0};
    OpenCJ_PM_Accelerate(playerState, movementFrame, againstVelocity, wishSpeed,
                         AIR_ACCELERATION);
    float stepLength = hypotf(playerState->velocity[0] - startVelocity[0],
                              playerState->velocity[1] - startVelocity[1]);
    playerState->velocity[0] = startVelocity[0];
    playerState->velocity[1] = startVelocity[1];
    playerState->velocity[2] = startVelocity[2];
    return stepLength;
}

// A range of offsets from the velocity with one rounded result. A sample where
// the step is shortened is a range of zero width.
struct OffsetRange
{
    float lowerOffset;
    float upperOffset;
    float roundedSpeed;
};

// The offset in range closest to preferredOffset, keeping the rounding margin
// from both ends where the range is wide enough, otherwise its middle.
static float closestSafeOffset(const OffsetRange &range, float preferredOffset)
{
    float width = range.upperOffset - range.lowerOffset;
    float margin = fminf(ROUNDING_MARGIN_RADIANS, 0.5f * width);
    float lowest = range.lowerOffset + margin;
    float highest = range.upperOffset - margin;
    return fmaxf(lowest, fminf(highest, preferredOffset));
}

// Adds the absolute wish yaws at which a full step of stepLength changes the
// rounded value of one velocity component. round(component + change) changes
// where component + change = m + 0.5; the change is stepLength x cos(yaw) for
// the x axis and stepLength x sin(yaw) for the y axis. Returns the new count.
static int addRoundingBoundaries(float component, float stepLength, bool isXAxis,
                                 float *boundaryYaws, int boundaryCount)
{
    int lowestBoundary = int(ceilf(component - stepLength - 0.5f));
    int highestBoundary = int(floorf(component + stepLength - 0.5f));
    for (int boundary = lowestBoundary; boundary <= highestBoundary; ++boundary)
    {
        if (boundaryCount + 2 > MAX_ROUNDING_BOUNDARIES)
        {
            break;
        }
        float ratio = (float(boundary) + 0.5f - component) / stepLength;
        if (ratio < -1.0f || ratio > 1.0f)
        {
            continue;
        }
        if (isXAxis)
        {
            float yaw = acosf(ratio);
            boundaryYaws[boundaryCount++] = yaw;
            boundaryYaws[boundaryCount++] = -yaw;
        }
        else
        {
            float yaw = asinf(ratio);
            boundaryYaws[boundaryCount++] = yaw;
            boundaryYaws[boundaryCount++] = float(M_PI) - yaw;
        }
    }
    return boundaryCount;
}

static void sortAscending(float *values, int count)
{
    for (int index = 1; index < count; ++index)
    {
        float value = values[index];
        int position = index;
        while (position > 0 && values[position - 1] > value)
        {
            values[position] = values[position - 1];
            --position;
        }
        values[position] = value;
    }
}

extern "C" int opencj_autoStrafeSide(int forwardMove, int rightMove)
{
    if (forwardMove <= 0 || rightMove == 0)
    {
        return AUTOSTRAFE_NONE;
    }
    // The engine's rightmove is positive for D.
    return rightMove < 0 ? AUTOSTRAFE_LEFT : AUTOSTRAFE_RIGHT;
}

// The offset from the velocity from which a wish direction adds the whole
// step: the textbook angle acos((wishspeed - step) / speed).
static float fullStepOffsetFor(float horizontalSpeed, float wishSpeed, float stepLength)
{
    float fullStepRatio = fmaxf(-1.0f, fminf(1.0f, (wishSpeed - stepLength) / horizontalSpeed));
    return acosf(fullStepRatio);
}

extern "C" bool opencj_autoStrafeClientViewOffset(playerState_t *playerState,
                                                  const pml_t *movementFrame, float wishSpeed,
                                                  float *offsetRadians)
{
    if (!playerState || !movementFrame || !offsetRadians)
    {
        return false;
    }
    float horizontalSpeed = hypotf(playerState->velocity[0], playerState->velocity[1]);
    if (!isfinite(horizontalSpeed) || !isfinite(wishSpeed) || !(wishSpeed > 0) ||
        horizontalSpeed < MIN_STEERING_SPEED)
    {
        return false;
    }
    float velocityYaw = atan2f(playerState->velocity[1], playerState->velocity[0]);
    float stepLength = measureFullStep(playerState, movementFrame, wishSpeed, velocityYaw);
    if (!(stepLength > 0))
    {
        return false;
    }
    *offsetRadians = fullStepOffsetFor(horizontalSpeed, wishSpeed, stepLength) +
                     ROUNDING_MARGIN_RADIANS +
                     CLIENT_VIEW_EDGE_MARGIN_DEGREES / DEGREES_PER_RADIAN;
    return true;
}

// Scores every distinct rounded result of one air frame on the given side of
// the velocity: samples where the speed limit shortens the step (the first
// adds nothing), then one direction per range between rounding boundaries.
// Fills ranges (room for MAX_OFFSET_RANGES) and returns their count;
// fullStepOffsetOut receives the offset from which the whole step applies.
static int collectOffsetRanges(playerState_t *playerState, const pml_t *movementFrame,
                               float wishSpeed, int side, float velocityYaw,
                               float horizontalSpeed, float stepLength, OffsetRange *ranges,
                               float *fullStepOffsetOut)
{
    const float velocityX = playerState->velocity[0];
    const float velocityY = playerState->velocity[1];
    // Offsets from the velocity towards the held side: below noGainOffset the
    // engine adds nothing; from fullStepOffset on it adds the whole step.
    float noGainRatio = fminf(1.0f, wishSpeed / horizontalSpeed);
    float noGainOffset = acosf(noGainRatio);
    float fullStepOffset = fullStepOffsetFor(horizontalSpeed, wishSpeed, stepLength);
    *fullStepOffsetOut = fullStepOffset;

    int rangeCount = 0;
    // Sample 0 adds nothing, so no command loses speed when every step would
    // round to a loss.
    for (int sample = 0; sample < SHORTENED_STEP_SAMPLES; ++sample)
    {
        float offset = noGainOffset +
                       (fullStepOffset - noGainOffset) * float(sample) / SHORTENED_STEP_SAMPLES;
        OffsetRange &range = ranges[rangeCount++];
        range.lowerOffset = offset;
        range.upperOffset = offset;
        range.roundedSpeed = roundedSpeedForWishYaw(playerState, movementFrame, wishSpeed,
                                                    velocityYaw + side * offset);
    }

    // With a full step, the rounded result is constant between the angles where
    // a component crosses a rounding boundary.
    float boundaries[MAX_ROUNDING_BOUNDARIES];
    int boundaryCount = 0;
    boundaryCount = addRoundingBoundaries(velocityX, stepLength, true, boundaries, boundaryCount);
    boundaryCount = addRoundingBoundaries(velocityY, stepLength, false, boundaries, boundaryCount);
    float edges[MAX_ROUNDING_BOUNDARIES + 2];
    int edgeCount = 0;
    edges[edgeCount++] = fullStepOffset;
    edges[edgeCount++] = float(M_PI);
    for (int index = 0; index < boundaryCount; ++index)
    {
        float offset = remainderf(side * (boundaries[index] - velocityYaw), float(2 * M_PI));
        if (offset > fullStepOffset && offset < float(M_PI))
        {
            edges[edgeCount++] = offset;
        }
    }
    sortAscending(edges, edgeCount);
    for (int index = 0; index + 1 < edgeCount; ++index)
    {
        if (!(edges[index + 1] > edges[index]))
        {
            continue;
        }
        OffsetRange &range = ranges[rangeCount++];
        range.lowerOffset = edges[index];
        range.upperOffset = edges[index + 1];
        float middleOffset = 0.5f * (range.lowerOffset + range.upperOffset);
        range.roundedSpeed = roundedSpeedForWishYaw(playerState, movementFrame, wishSpeed,
                                                    velocityYaw + side * middleOffset);
    }
    return rangeCount;
}

extern "C" float opencj_autoStrafeBestRoundedSpeed(playerState_t *playerState,
                                                   const pml_t *movementFrame, float wishSpeed)
{
    if (!playerState || !movementFrame)
    {
        return 0;
    }
    // Adding nothing leaves the velocity to the end-of-command rounding alone.
    float unchanged[3] = {playerState->velocity[0], playerState->velocity[1],
                          playerState->velocity[2]};
    Sys_SnapVector(unchanged);
    float bestSpeed = hypotf(unchanged[0], unchanged[1]);
    float horizontalSpeed = hypotf(playerState->velocity[0], playerState->velocity[1]);
    bool validInput = isfinite(horizontalSpeed) && isfinite(wishSpeed) && wishSpeed > 0;
    if (!validInput)
    {
        return bestSpeed;
    }
    if (horizontalSpeed < MIN_STEERING_SPEED)
    {
        // Nearly standing still there is no velocity direction to search
        // around; evenly spaced directions find the best rounding.
        for (int direction = 0; direction < STANDSTILL_DIRECTIONS; ++direction)
        {
            float yaw = float(2 * M_PI) * float(direction) / STANDSTILL_DIRECTIONS;
            bestSpeed = fmaxf(bestSpeed,
                              roundedSpeedForWishYaw(playerState, movementFrame, wishSpeed, yaw));
        }
        return bestSpeed;
    }
    float velocityYaw = atan2f(playerState->velocity[1], playerState->velocity[0]);
    float stepLength = measureFullStep(playerState, movementFrame, wishSpeed, velocityYaw);
    if (!(stepLength > 0))
    {
        return bestSpeed;
    }
    const int sides[] = {AUTOSTRAFE_LEFT, AUTOSTRAFE_RIGHT};
    for (int side : sides)
    {
        OffsetRange ranges[MAX_OFFSET_RANGES];
        float fullStepOffset = 0;
        int rangeCount = collectOffsetRanges(playerState, movementFrame, wishSpeed, side,
                                             velocityYaw, horizontalSpeed, stepLength, ranges,
                                             &fullStepOffset);
        for (int index = 0; index < rangeCount; ++index)
        {
            bestSpeed = fmaxf(bestSpeed, ranges[index].roundedSpeed);
        }
    }
    return bestSpeed;
}

extern "C" bool opencj_autoStrafeChooseWishDirection(playerState_t *playerState,
                                                     const pml_t *movementFrame, float wishSpeed,
                                                     int side, const float *viewWishDirection,
                                                     float *wishDirection,
                                                     float *steeringDirection)
{
    if (!playerState || !movementFrame || !wishDirection)
    {
        return false;
    }
    if (side != AUTOSTRAFE_LEFT && side != AUTOSTRAFE_RIGHT)
    {
        return false;
    }
    float velocityX = playerState->velocity[0];
    float velocityY = playerState->velocity[1];
    float horizontalSpeed = hypotf(velocityX, velocityY);
    bool validInput = isfinite(horizontalSpeed) && isfinite(wishSpeed) && wishSpeed > 0;
    if (!validInput || horizontalSpeed < MIN_STEERING_SPEED)
    {
        return false;
    }

    float velocityYaw = atan2f(velocityY, velocityX);
    float stepLength = measureFullStep(playerState, movementFrame, wishSpeed, velocityYaw);
    if (!(stepLength > 0))
    {
        return false;
    }

    OffsetRange ranges[MAX_OFFSET_RANGES];
    float fullStepOffset = 0;
    int rangeCount = collectOffsetRanges(playerState, movementFrame, wishSpeed, side, velocityYaw,
                                         horizontalSpeed, stepLength, ranges, &fullStepOffset);

    float bestSpeed = ranges[0].roundedSpeed;
    for (int index = 1; index < rangeCount; ++index)
    {
        bestSpeed = fmaxf(bestSpeed, ranges[index].roundedSpeed);
    }

    // Among the fastest ranges, the safe offset closest to the textbook angle,
    // the full-step edge, which gives the most speed before rounding. The
    // preference sits a margin above that edge: just below it the step is
    // shortened and its rounded result changes with every small turn, so a
    // sample there wins only when no full-step range nearby is as fast.
    const float preferredOffset = fullStepOffset + ROUNDING_MARGIN_RADIANS;
    int chosenRange = -1;
    float chosenOffset = 0;
    for (int index = 0; index < rangeCount; ++index)
    {
        if (ranges[index].roundedSpeed != bestSpeed)
        {
            continue;
        }
        float offset = closestSafeOffset(ranges[index], preferredOffset);
        if (chosenRange < 0 || fabsf(offset - preferredOffset) < fabsf(chosenOffset - preferredOffset))
        {
            chosenRange = index;
            chosenOffset = offset;
        }
    }
    // Interval edges come from float trigonometry; if the chosen offset still
    // rounds differently, the range's measured middle is known to be right.
    float chosenSpeed = roundedSpeedForWishYaw(playerState, movementFrame, wishSpeed,
                                               velocityYaw + side * chosenOffset);
    if (chosenSpeed != bestSpeed)
    {
        chosenOffset = 0.5f * (ranges[chosenRange].lowerOffset + ranges[chosenRange].upperOffset);
    }

    // When no direction gains speed, the textbook-side choice can leave the
    // velocity exactly as it is: running along a map axis at speed, every push
    // rounds away, and the player stopped curving for good while AutoFPS had
    // nothing to choose between (a friend's report, 2026-12-10; 576 units/s
    // along the x axis stayed there at every frame rate). An equally fast range
    // that turns the velocity towards the held side is taken instead, past the
    // axis, where it gains again. At 250 and 333 that turn costs a rounding
    // crumb (576 and 1 to 576 and 0: 0.0009 units/s), so losses this small
    // count as equal here; elsewhere the fastest result still wins.
    //
    // Near an axis at higher speed even that crumb is not enough: at 750 units/s
    // two degrees before the axis every turning direction takes a whole unit off
    // the sideways component, 0.03-0.07 units/s per command, and the strafe
    // stopped for good with the mouse locked by client turning (the user's demo
    // fpswheelstuck, 2026-12-10). When no direction gains, the velocity would
    // stay exactly as it is, command after command; turning on gives up only
    // the sideways part of the speed, and past the axis speed rises again, so
    // the least costly turning direction is taken, up to MAX_TURNING_LOSS per
    // command. Only close to an axis: further away the sideways part is large
    // (21 degrees off at 557 units/s it is 38 units/s), and AutoFPS, which
    // autostrafe always runs with, gains there with another frame rate. A
    // choice that still gains does not stall and keeps its speed.
    float chosenTurn = roundedTurnForWishYaw(playerState, movementFrame, wishSpeed,
                                             velocityYaw + side * chosenOffset, side);
    bool needsTurn = !(chosenTurn > 0);
    if (needsTurn)
    {
        const float NEGLIGIBLE_SPEED_LOSS = 0.01f;
        // A unit off one component changes the speed by at most a unit; half of
        // that keeps to steps mostly across the velocity.
        const float MAX_TURNING_LOSS = 0.5f;
        // The speed given up to reach the axis: 1.75 units/s four degrees off at
        // 744 units/s (the demo), 3 is about five degrees there.
        const float MAX_CROSSING_LOSS = 3.0f;
        float bestTurn = chosenTurn;
        float costlyOffset = chosenOffset;
        float costlyTurnSpeed = -1;
        for (int index = 0; index < rangeCount; ++index)
        {
            if (ranges[index].roundedSpeed < bestSpeed - MAX_TURNING_LOSS)
            {
                continue;
            }
            float middleOffset = 0.5f * (ranges[index].lowerOffset + ranges[index].upperOffset);
            float turn = roundedTurnForWishYaw(playerState, movementFrame, wishSpeed,
                                               velocityYaw + side * middleOffset, side);
            if (!(turn > 0))
            {
                continue;
            }
            float speed = roundedSpeedForWishYaw(playerState, movementFrame, wishSpeed,
                                                 velocityYaw + side * middleOffset);
            bool sameSpeed = speed >= bestSpeed - NEGLIGIBLE_SPEED_LOSS;
            if (sameSpeed && turn > bestTurn)
            {
                bestTurn = turn;
                chosenOffset = middleOffset;
            }
            if (speed >= bestSpeed - MAX_TURNING_LOSS && speed > costlyTurnSpeed)
            {
                costlyTurnSpeed = speed;
                costlyOffset = middleOffset;
            }
        }
        bool nothingGains = !(bestSpeed > horizontalSpeed);
        float crossingLoss = horizontalSpeed - fmaxf(fabsf(velocityX), fabsf(velocityY));
        bool nearAxis = crossingLoss <= MAX_CROSSING_LOSS;
        if (nothingGains && nearAxis && !(bestTurn > 0) && costlyTurnSpeed >= 0)
        {
            chosenOffset = costlyOffset;
        }
    }

    float chosenYaw = velocityYaw + side * chosenOffset;
    if (steeringDirection)
    {
        steeringDirection[0] = cosf(chosenYaw);
        steeringDirection[1] = sinf(chosenYaw);
        steeringDirection[2] = 0;
    }

    // The view's own direction, exactly as the engine computed it, when it is
    // among the fastest and on the held side (an equal result turning the other
    // way would undo the strafe).
    bool hasViewDirection = viewWishDirection && isfinite(viewWishDirection[0]) &&
                            isfinite(viewWishDirection[1]) &&
                            (viewWishDirection[0] != 0 || viewWishDirection[1] != 0);
    if (hasViewDirection)
    {
        float viewYaw = atan2f(viewWishDirection[1], viewWishDirection[0]);
        float viewOffset = remainderf(side * (viewYaw - velocityYaw), float(2 * M_PI));
        bool onHeldSide = viewOffset > 0;
        // Where nothing gains, the view's direction must also turn, or it
        // would undo the turn chosen above.
        bool turnsIfNeeded =
            !needsTurn ||
            roundedTurnForWishYaw(playerState, movementFrame, wishSpeed, viewYaw, side) > 0;
        if (onHeldSide && turnsIfNeeded &&
            roundedSpeedForWishYaw(playerState, movementFrame, wishSpeed, viewYaw) == bestSpeed)
        {
            wishDirection[0] = viewWishDirection[0];
            wishDirection[1] = viewWishDirection[1];
            wishDirection[2] = 0;
            return true;
        }
    }
    wishDirection[0] = cosf(chosenYaw);
    wishDirection[1] = sinf(chosenYaw);
    wishDirection[2] = 0;
    return true;
}

/**************************************************************************
 * Engine hooks                                                           *
 **************************************************************************/

// True when this flight met a wall, that side turns the velocity away from the
// wall and the velocity still points less than WALL_TURN_END_DEGREES away from
// the wall's surface, and either the player switched to the other strafe since
// meeting it (or held none then) or the wall was glancing
// (GLANCING_WALL_KEPT_SHARE). A wall that stopped the player dead
// (STOPPED_WALL_KEPT_SHARE) turns nothing. After a head-on wall the strafe held through the
// bounce and the wall means going on elsewhere, not turning back (the user's
// rule; demo thisonedoesntwork, 2026-12-17: W+A held through a bounce blocked
// by a wall was turned around); a side turning into the wall keeps pressing
// along it.
static bool turnsAwayFromWall(const AutoStrafeClient &state, const float *velocity, int side)
{
    if (!state.hasWall || state.wallKeptShare < STOPPED_WALL_KEPT_SHARE)
    {
        return false;
    }
    bool switchedSide = side != state.wallContactSide;
    bool glancingWall = state.wallKeptShare >= GLANCING_WALL_KEPT_SHARE;
    if (!switchedSide && !glancingWall)
    {
        return false;
    }
    float horizontalSpeed = hypotf(velocity[0], velocity[1]);
    if (!(horizontalSpeed >= MIN_STEERING_SPEED))
    {
        return false;
    }
    float awayFromWall = (velocity[0] * state.wallNormal[0] + velocity[1] * state.wallNormal[1]) /
                         horizontalSpeed;
    if (awayFromWall >= sinf(WALL_TURN_END_DEGREES / DEGREES_PER_RADIAN))
    {
        return false;
    }
    // Turning counterclockwise moves the velocity towards (-vy, vx).
    float counterclockwiseTowardsNormal =
        -velocity[1] * state.wallNormal[0] + velocity[0] * state.wallNormal[1];
    return side * counterclockwiseTowardsNormal > 0;
}

extern "C" bool opencj_autoStrafeChooseWallTurnDirection(playerState_t *playerState,
                                                         const pml_t *movementFrame,
                                                         float wishSpeed, int side,
                                                         float *wishDirection,
                                                         float *offsetRadians)
{
    if (!playerState || !movementFrame || !wishDirection || !offsetRadians)
    {
        return false;
    }
    if (side != AUTOSTRAFE_LEFT && side != AUTOSTRAFE_RIGHT)
    {
        return false;
    }
    float horizontalSpeed = hypotf(playerState->velocity[0], playerState->velocity[1]);
    bool validInput = isfinite(horizontalSpeed) && isfinite(wishSpeed) && wishSpeed > 0;
    if (!validInput || horizontalSpeed < MIN_STEERING_SPEED)
    {
        return false;
    }
    float velocityYaw = atan2f(playerState->velocity[1], playerState->velocity[0]);
    float stepLength = measureFullStep(playerState, movementFrame, wishSpeed, velocityYaw);
    if (!(stepLength > 0))
    {
        return false;
    }
    OffsetRange ranges[MAX_OFFSET_RANGES];
    float fullStepOffset = 0;
    int rangeCount = collectOffsetRanges(playerState, movementFrame, wishSpeed, side, velocityYaw,
                                         horizontalSpeed, stepLength, ranges, &fullStepOffset);
    float bestTurn = 0;
    bool found = false;
    for (int index = 0; index < rangeCount; ++index)
    {
        if (ranges[index].roundedSpeed < horizontalSpeed - WALL_TURN_MAX_SPEED_LOSS)
        {
            continue;
        }
        float middleOffset = 0.5f * (ranges[index].lowerOffset + ranges[index].upperOffset);
        float turn = roundedTurnForWishYaw(playerState, movementFrame, wishSpeed,
                                           velocityYaw + side * middleOffset, side);
        if (turn > bestTurn)
        {
            bestTurn = turn;
            *offsetRadians = middleOffset;
            found = true;
        }
    }
    if (!found)
    {
        return false;
    }
    float chosenYaw = velocityYaw + side * *offsetRadians;
    wishDirection[0] = cosf(chosenYaw);
    wishDirection[1] = sinf(chosenYaw);
    wishDirection[2] = 0;
    return true;
}

// After a command moved the player: a wall that stopped part of the velocity
// since the last command is remembered for the wall turn. Landing, or
// autostrafe being off, forgets it.
static void observeWallContact(AutoStrafeClient &state, const playerState_t *playerState,
                               const usercmd_t *movementCommand)
{
    int commandTime = movementCommand->serverTime;
    bool inFlight = state.enabled && playerState->groundEntityNum == WALL_GROUND_ENTITY_NONE;
    if (!inFlight)
    {
        state.hasFlightVelocity = false;
        state.hasWall = false;
        state.turningAwayFromWall = false;
        state.turnedAwayFromWall = false;
        return;
    }
    int elapsedMs = commandTime - state.flightCommandTime;
    bool isNextCommand = state.hasFlightVelocity && elapsedMs > 0 &&
                         elapsedMs <= MAX_WALL_COMMAND_GAP_MS;
    if (isNextCommand)
    {
        float removedX = playerState->velocity[0] - state.flightVelocity[0];
        float removedY = playerState->velocity[1] - state.flightVelocity[1];
        float removedSpeed = hypotf(removedX, removedY);
        float gravityVerticalSpeed =
            state.flightVelocity[2] - playerState->gravity * elapsedMs * 0.001f;
        bool followsGravity =
            fabsf(playerState->velocity[2] - gravityVerticalSpeed) <= MAX_WALL_VERTICAL_DIFFERENCE;
        if (removedSpeed >= MIN_WALL_REMOVED_SPEED && followsGravity)
        {
            // The engine clips off the part of the velocity going into the
            // wall, so what changed points out of the wall, along its normal.
            float normalX = removedX / removedSpeed;
            float normalY = removedY / removedSpeed;
            bool isOtherWall = !state.hasWall ||
                               normalX * state.wallNormal[0] + normalY * state.wallNormal[1] <
                                   cosf(OTHER_WALL_DEGREES / DEGREES_PER_RADIAN);
            if (isOtherWall)
            {
                // Sliding on, the same wall stops a little more velocity in
                // later commands; only a new wall takes the side held now.
                state.wallContactSide = opencj_autoStrafeSide(movementCommand->forwardmove,
                                                              movementCommand->rightmove);
                float speedBefore = hypotf(state.flightVelocity[0], state.flightVelocity[1]);
                float speedAfter = hypotf(playerState->velocity[0], playerState->velocity[1]);
                state.wallKeptShare = speedBefore > 0 ? speedAfter / speedBefore : 0;
            }
            state.hasWall = true;
            state.wallNormal[0] = normalX;
            state.wallNormal[1] = normalY;
        }
    }
    state.hasFlightVelocity = true;
    state.flightCommandTime = commandTime;
    for (int axis = 0; axis < 3; ++axis)
    {
        state.flightVelocity[axis] = playerState->velocity[axis];
    }
}

extern "C" bool opencj_autoStrafeHoldsHeight(int clientNum, const playerState_t *playerState)
{
    if (!isValidClientNum(clientNum) || !playerState)
    {
        return false;
    }
    const AutoStrafeClient &state = autoStrafeClients[clientNum];
    if (!state.enabled)
    {
        return false;
    }
    bool risingAfterWallTurn = state.turnedAwayFromWall && playerState->velocity[2] > 0;
    return state.turningAwayFromWall || risingAfterWallTurn;
}

extern "C" bool opencj_autoStrafeAccelerate(pmove_t *movementContext, pml_t *movementFrame,
                                            const float *viewWishDirection, float wishSpeed)
{
    playerState_t *playerState = movementContext->ps;
    if (!isValidClientNum(playerState->clientNum))
    {
        return false;
    }
    AutoStrafeClient &state = autoStrafeClients[playerState->clientNum];
    if (!state.enabled)
    {
        return false;
    }
    int side = opencj_autoStrafeSide(movementContext->cmd.forwardmove,
                                     movementContext->cmd.rightmove);
    float wishDirection[3];
    float steeringDirection[3];
    // Turning away from a wall takes the direction that turns most without
    // losing speed: just after a wall the player is slow, where turning is
    // cheap, and the fastest strafe would first speed up almost straight
    // along the wall (recordings of 2026-12-17: 0-1 degrees in the first
    // 200 ms). Otherwise, and when no direction turns, the fastest strafe.
    float wallTurnOffset = 0;
    bool turningAway = turnsAwayFromWall(state, playerState->velocity, side);
    bool wallTurn = turningAway &&
                    opencj_autoStrafeChooseWallTurnDirection(playerState, movementFrame, wishSpeed,
                                                             side, wishDirection, &wallTurnOffset);
    if (wallTurn)
    {
        steeringDirection[0] = wishDirection[0];
        steeringDirection[1] = wishDirection[1];
        steeringDirection[2] = 0;
    }
    else if (!opencj_autoStrafeChooseWishDirection(playerState, movementFrame, wishSpeed, side,
                                                   viewWishDirection, wishDirection,
                                                   steeringDirection))
    {
        return false;
    }
    float velocityYawBefore = atan2f(playerState->velocity[1], playerState->velocity[0]);
    float clientViewOffset = 0;
    state.hasClientViewOffset =
        state.clientTurns &&
        opencj_autoStrafeClientViewOffset(playerState, movementFrame, wishSpeed, &clientViewOffset);
    if (wallTurn)
    {
        // The client's view shows the turn's own angle, so its prediction
        // turns with the server.
        clientViewOffset = wallTurnOffset;
    }
    state.clientViewOffsetDegrees = clientViewOffset * DEGREES_PER_RADIAN;
    OpenCJ_PM_Accelerate(playerState, movementFrame, wishDirection, wishSpeed, AIR_ACCELERATION);
    // The turn lasts while the side turns away from the wall, also in a command
    // where no direction turns without losing speed (then the fastest strafe).
    state.turningAwayFromWall = turningAway;
    if (turningAway)
    {
        state.turnedAwayFromWall = true;
    }
    state.hasChosenWish = true;
    state.chosenCommandTime = movementContext->cmd.serverTime;
    state.chosenFrameMs = movementFrame->msec;
    state.chosenSide = side;
    state.steeringWishYawDegrees =
        atan2f(steeringDirection[1], steeringDirection[0]) * DEGREES_PER_RADIAN;
    state.velocityYawBeforeDegrees = velocityYawBefore * DEGREES_PER_RADIAN;
    return true;
}

// Degrees to turn the view in this command: follow the target's smooth turn
// within one strafe, then correct the rest at a limited rate.
static float viewTurnDegrees(const AutoStrafeClient &state, int side, float targetYawDegrees,
                             float viewYawDegrees, int frameMs)
{
    float followedDegrees = 0;
    if (state.hasViewTarget && state.viewTargetSide == side)
    {
        float targetTurn = wrapDegrees(targetYawDegrees - state.viewTargetYawDegrees);
        float maxFollowedDegrees = MAX_FOLLOWED_TARGET_TURN_DEGREES_PER_SECOND * frameMs * 0.001f;
        followedDegrees = fmaxf(-maxFollowedDegrees, fminf(maxFollowedDegrees, targetTurn));
    }
    float remainingDegrees = wrapDegrees(targetYawDegrees - (viewYawDegrees + followedDegrees));
    float correctionShare = fminf(1.0f, float(frameMs) / VIEW_CORRECTION_TIME_CONSTANT_MS);
    float correctionDegrees = remainingDegrees * correctionShare;
    float maxCorrectionDegrees = MAX_VIEW_CORRECTION_DEGREES_PER_SECOND * frameMs * 0.001f;
    correctionDegrees = fmaxf(-maxCorrectionDegrees, fminf(maxCorrectionDegrees, correctionDegrees));
    float turnDegrees = followedDegrees + correctionDegrees;
    float leadDegrees = -wrapDegrees(targetYawDegrees - viewYawDegrees) * side;
    if (turnDegrees * side < 0 && leadDegrees > MAX_CORRECTED_LEAD_DEGREES)
    {
        float maxBackDegrees = leadDegrees > MAX_WAITED_LEAD_DEGREES
                                   ? MAX_BACK_TURN_DEGREES_PER_SECOND * frameMs * 0.001f
                                   : 0.0f;
        turnDegrees = copysignf(fminf(fabsf(turnDegrees), maxBackDegrees), turnDegrees);
    }
    return turnDegrees;
}

// The view yaw for the keys to point along the steering choice, after the
// command that made it.
static float viewTargetYawDegrees(const AutoStrafeClient &state, const playerState_t *playerState)
{
    // W+A points the wish direction 45 degrees left of the view, W+D 45 right.
    // The fastest angle moves with the velocity, so the view leads the choice by
    // this command's velocity turn: the next command's own direction then lies
    // where this one's choice lay relative to the velocity.
    float velocityYawAfterDegrees =
        atan2f(playerState->velocity[1], playerState->velocity[0]) * DEGREES_PER_RADIAN;
    float velocityTurnDegrees = wrapDegrees(velocityYawAfterDegrees - state.velocityYawBeforeDegrees);
    return wrapDegrees(state.steeringWishYawDegrees + velocityTurnDegrees -
                       state.chosenSide * WISH_OFFSET_FROM_VIEW_DEGREES);
}

// The view yaw for the keys to point along the textbook angle, plus the edge
// margin (opencj_autoStrafeClientViewOffset), from the velocity after the
// command. The client turns its view at one rate per
// snapshot interval, so it follows this smooth angle rather than the
// steering choice: the fastest rounded range can lie a degree or more to
// either side and changes from command to command, and chasing it turned the
// view unevenly, stopping and going back (demo "mismatch2", 2026-12-04).
// Speed does not depend on it: the server accelerates along its own choice
// whenever the view's direction is not among the fastest.
static float clientViewTargetYawDegrees(const AutoStrafeClient &state,
                                        const playerState_t *playerState)
{
    float velocityYawAfterDegrees =
        atan2f(playerState->velocity[1], playerState->velocity[0]) * DEGREES_PER_RADIAN;
    return wrapDegrees(velocityYawAfterDegrees +
                       state.chosenSide *
                           (state.clientViewOffsetDegrees - WISH_OFFSET_FROM_VIEW_DEGREES));
}

// Sends cl_yawspeed like GSC setClientDvar. False when it must wait or the
// client cannot receive it (not connected, a bot).
static bool sendClientTurnRate(int clientNum, float rate)
{
    const int MAX_PENDING_RELIABLE_COMMANDS = 32;
    client_t *client = &svs.clients[clientNum];
    if (client->state != CS_ACTIVE || client->netchan.remoteAddress.type == NA_BOT)
    {
        return false;
    }
    if (client->reliableSequence - client->reliableAcknowledge >= MAX_PENDING_RELIABLE_COMMANDS)
    {
        return false;
    }
    SV_GameSendServerCommand(clientNum, 1, va("v cl_yawspeed \"%.1f\"", rate));
    SV_SendClientSnapshotNow(client);
    return true;
}

static void steerClientTurn(AutoStrafeClient &state, playerState_t *playerState, bool hasTarget,
                            float targetYawDegrees, int commandTime)
{
    int clientNum = playerState->clientNum;
    float viewYawDegrees = playerState->viewangles[1];
    if (state.turnControllerPending)
    {
        // A client's delays and snapshot phase barely change between jumps,
        // so those learned in an earlier jump are kept (and keep being
        // learned); the first jump starts from the ping.
        AutoStrafeTurnController learned = state.turnController;
        // The client mod's start commands set cl_yawspeed to this rate.
        opencj_autoStrafeStartTurnRate(&state.turnController, state.startTurnRate, commandTime);
        state.turnController.slotMs = sv.frameusec >= 1000 ? sv.frameusec / 1000 : 50;
        if (learned.applyDelaySamples > 0)
        {
            state.turnController.applyDelayMs = learned.applyDelayMs;
            state.turnController.applyDelaySamples = learned.applyDelaySamples;
        }
        if (learned.hasSlotPhase && learned.slotMs == state.turnController.slotMs)
        {
            state.turnController.hasSlotPhase = true;
            state.turnController.slotPhaseMs = learned.slotPhaseMs;
            state.turnController.slotLeadMs = learned.slotLeadMs;
        }
        else if (svs.clients[clientNum].ping > 0)
        {
            state.turnController.applyDelayMs = float(svs.clients[clientNum].ping);
            state.turnController.slotLeadMs = float(svs.clients[clientNum].ping) + SLOT_LEAD_MARGIN_MS;
        }
        state.turnControllerPending = false;
    }
    float rate = 0;
    state.turnController.swingsSwitches = state.hasWall;
    // The rate leaves with this command's snapshot, so it is timed by the command.
    bool send = opencj_autoStrafeUpdateTurnRate(&state.turnController, hasTarget, state.chosenSide,
                                                targetYawDegrees, viewYawDegrees, commandTime,
                                                commandTime, &rate);
    if (state.turnController.unresponsive)
    {
        // The client mod's menus did not take effect: turn the view here.
        state.clientTurns = false;
        return;
    }
    float snapDegrees = opencj_autoStrafeTakeSnap(&state.turnController);
    if (snapDegrees != 0)
    {
        // Before the snapshot below is sent, so it carries the snap with the
        // new rate. The engine computes each command's view as its command
        // angles plus delta_angles, so both change together.
        playerState->delta_angles[1] = wrapDegrees(playerState->delta_angles[1] + snapDegrees);
        playerState->viewangles[1] = wrapDegrees(playerState->viewangles[1] + snapDegrees);
    }
    if (send && sendClientTurnRate(clientNum, rate))
    {
        opencj_autoStrafeMarkTurnRateSent(&state.turnController, rate, commandTime);
    }
}

static float expectedApplyTime(const AutoStrafeTurnController *controller, int index)
{
    if (controller->sentOnSlot[index])
    {
        return float(controller->sentSlotStarts[index]);
    }
    return controller->sentSendTimes[index] + controller->applyDelayMs;
}

// The first slot start at or after time (command clock). Times are kept in
// double: command times exceed float's whole-millisecond range after hours.
static int slotStartAtOrAfter(const AutoStrafeTurnController *controller, double time)
{
    // A time within a thousandth of a millisecond of a slot start is on it.
    double slots = ceil((time - controller->slotPhaseMs) / controller->slotMs - 1e-6);
    return int(llround(controller->slotPhaseMs + slots * controller->slotMs));
}

// Whether sent rate index differs, over one command interval, by three times
// the reading tolerance from every other rate that could show now: only then
// does seeing it date its own arrival. Rates in a steady turn often differ by
// a degree per second or two, which one command cannot tell apart.
static bool isDistinctRate(const AutoStrafeTurnController *controller, int index, int dueCount,
                           float intervalSeconds)
{
    for (int other = 0; other < dueCount; ++other)
    {
        if (other != index &&
            fabsf(controller->sentRates[other] - controller->sentRates[index]) * intervalSeconds <
                3 * RATE_READ_TOLERANCE_DEGREES)
        {
            return false;
        }
    }
    return true;
}

// A change to sent rate index was seen to take effect at appliedTime.
static void learnSlot(AutoStrafeTurnController *controller, int index, double appliedTime)
{
    double slotMs = controller->slotMs;
    double phase = appliedTime - floor(appliedTime / slotMs) * slotMs;
    if (!controller->hasSlotPhase)
    {
        // The rate made this slot start, so this lead is enough; a lead too
        // large is lowered when a rate makes an earlier slot start.
        controller->slotPhaseMs = float(phase);
        controller->hasSlotPhase = true;
        controller->slotLeadMs =
            float(appliedTime - controller->sentSendTimes[index]);
        return;
    }
    else
    {
        double difference = phase - controller->slotPhaseMs;
        difference -= slotMs * floor(difference / slotMs + 0.5);
        double learned = controller->slotPhaseMs + difference * SLOT_PHASE_LEARNING_SHARE;
        controller->slotPhaseMs = float(learned - floor(learned / slotMs) * slotMs);
    }
    if (!controller->sentOnSlot[index])
    {
        return;
    }
    float plannedLeadMs = float(controller->sentSlotStarts[index] - controller->sentSendTimes[index]);
    if (appliedTime > controller->sentSlotStarts[index] + 0.5 * slotMs)
    {
        // Missed its slot: a rate needs more than that lead.
        controller->slotLeadMs = fmaxf(controller->slotLeadMs, plannedLeadMs + SLOT_LEAD_MARGIN_MS);
    }
    else if (appliedTime < controller->sentSlotStarts[index] - 0.5 * slotMs)
    {
        // Made an earlier slot start: the lead was larger than needed, and a
        // rate sent with it can take effect a slot before it was planned for.
        // By at most half a slot at a time.
        float madeLeadMs = float(appliedTime - controller->sentSendTimes[index]);
        controller->slotLeadMs = fmaxf(controller->slotLeadMs - 0.5f * float(slotMs),
                                       fminf(controller->slotLeadMs, madeLeadMs));
    }
}

// Whether this is the last command before the next one would plan for a
// later slot start: a rate (or snap) sent with it makes the slot with the most
// recent view and target. Before the slots are known, any command is.
static bool isLastCommandForSlot(const AutoStrafeTurnController *controller, int commandTime)
{
    if (!controller->hasSlotPhase)
    {
        return true;
    }
    int slotStart = slotStartAtOrAfter(controller, double(commandTime) + controller->slotLeadMs);
    int nextCommandTime = commandTime + controller->commandIntervalMs;
    return slotStartAtOrAfter(controller, double(nextCommandTime) + controller->slotLeadMs) != slotStart;
}

// The client's view turn from fromTime to toTime under the rates sent; a rate
// overdue at fromTime is taken to apply from then on.
// The fastest turn rate, relative to the target, for the next slot of
// slotSeconds from which the view can still stop within distanceDegrees when
// each later slot's rate is stepDegreesPerSecond lower, even if it is kept
// SWING_LATE_SLOT_SHARE of a slot longer.
static float swingStoppingRate(float distanceDegrees, float stepDegreesPerSecond, float slotSeconds)
{
    float slotsDistance = distanceDegrees / slotSeconds;
    for (int slots = 1; slots < 64; ++slots)
    {
        // Covering the distance in this many slots, the last at a positive rate.
        float rate = (slotsDistance + stepDegreesPerSecond * slots * (slots - 1) * 0.5f) /
                     (slots + SWING_LATE_SLOT_SHARE);
        if (rate < stepDegreesPerSecond * slots)
        {
            return rate;
        }
    }
    return slotsDistance;
}

static float sentTurnDegrees(const AutoStrafeTurnController *controller, float fromTime,
                             float toTime)
{
    float turnDegrees = 0;
    float start = fromTime;
    for (int index = 0; index < controller->sentCount && start < toTime; ++index)
    {
        float end = toTime;
        if (index + 1 < controller->sentCount)
        {
            end = fminf(toTime, fmaxf(start, expectedApplyTime(controller, index + 1)));
        }
        turnDegrees += controller->sentRates[index] * (end - start) * 0.001f;
        start = end;
    }
    return turnDegrees;
}

static void dropFirstRate(AutoStrafeTurnController *controller)
{
    --controller->sentCount;
    memmove(controller->sentSendTimes, controller->sentSendTimes + 1,
            controller->sentCount * sizeof(controller->sentSendTimes[0]));
    memmove(controller->sentRates, controller->sentRates + 1,
            controller->sentCount * sizeof(controller->sentRates[0]));
    memmove(controller->sentOnSlot, controller->sentOnSlot + 1,
            controller->sentCount * sizeof(controller->sentOnSlot[0]));
    memmove(controller->sentSlotStarts, controller->sentSlotStarts + 1,
            controller->sentCount * sizeof(controller->sentSlotStarts[0]));
}

// Whether sent rate index can show in a command made at commandTime.
static bool canShow(const AutoStrafeTurnController *controller, int index, int commandTime)
{
    float spreadMs = controller->sentOnSlot[index] ? 1.25f * controller->slotMs : APPLY_DELAY_SPREAD_MS;
    return commandTime >= expectedApplyTime(controller, index) - spreadMs;
}

static void learnApplyDelay(AutoStrafeTurnController *controller, float delayMs)
{
    delayMs = fmaxf(MIN_APPLY_DELAY_MS, fminf(MAX_APPLY_DELAY_MS, delayMs));
    if (controller->applyDelaySamples == 0)
    {
        controller->applyDelayMs = delayMs;
    }
    else
    {
        controller->applyDelayMs += (delayMs - controller->applyDelayMs) * APPLY_DELAY_LEARNING_SHARE;
    }
    ++controller->applyDelaySamples;
}

// Makes sent rate index the one the client turns at now.
static void dropRatesBefore(AutoStrafeTurnController *controller, int index)
{
    for (int dropped = 0; dropped < index; ++dropped)
    {
        dropFirstRate(controller);
    }
}

// Reads the client's turn rate from the view change since its previous command
// and finds the sent rate it shows: rates arrive a varying time after they were
// sent, so the observed rate is matched against every rate still on its way
// rather than expected at a given time. Rates before the one that shows are
// then over. A change seen right after a command that still showed the current
// rate is dated by how much of the interval it took up, which teaches the
// controller this client's apply delay.
static void observeClientTurn(AutoStrafeTurnController *controller, float viewYawDegrees,
                              int commandTime)
{
    bool hasInterval = controller->hasLastCommand && commandTime > controller->lastCommandTime;
    int intervalMs = commandTime - controller->lastCommandTime;
    float viewTurnDegrees = wrapDegrees(viewYawDegrees - controller->lastViewYawDegrees);
    bool showedCurrentRate = controller->showedCurrentRate;
    controller->hasLastCommand = true;
    controller->lastCommandTime = commandTime;
    controller->lastViewYawDegrees = viewYawDegrees;
    controller->showedCurrentRate = false;
    if (!hasInterval || intervalMs > MAX_OBSERVED_COMMAND_INTERVAL_MS)
    {
        // Several rates may have shown in a long interval; the next one tells.
        return;
    }
    controller->commandIntervalMs = intervalMs;
    float intervalSeconds = intervalMs * 0.001f;
    float observedRate = viewTurnDegrees / intervalSeconds;
    float tolerance = RATE_READ_TOLERANCE_DEGREES / intervalSeconds;

    // Rates that cannot be told from the one before them are over once due.
    while (controller->sentCount > 1 &&
           fabsf(controller->sentRates[1] - controller->sentRates[0]) <= tolerance &&
           commandTime >= expectedApplyTime(controller, 1))
    {
        dropFirstRate(controller);
    }

    // Still the current rate.
    if (fabsf(observedRate - controller->sentRates[0]) <= tolerance)
    {
        controller->showedCurrentRate = true;
        if (controller->sentCount > 1 &&
            commandTime - expectedApplyTime(controller, 1) > UNRESPONSIVE_AFTER_MS)
        {
            controller->unresponsive = true;
        }
        return;
    }
    // Rates on their way are considered in the order sent and only once they
    // can be due, so that a turn that merely lies between two rates is not
    // taken for one that cannot have arrived yet. Several rates can take
    // effect at the same snapshot, the last one winning, so a rate may be
    // skipped. First a whole interval at one of them.
    int dueCount = 1;
    while (dueCount < controller->sentCount && canShow(controller, dueCount, commandTime))
    {
        ++dueCount;
    }
    for (int index = 1; index < dueCount; ++index)
    {
        if (fabsf(observedRate - controller->sentRates[index]) > tolerance)
        {
            continue;
        }
        if (showedCurrentRate && isDistinctRate(controller, index, dueCount, intervalSeconds))
        {
            // The new rate applied from the previous command on.
            double appliedTime = commandTime - intervalMs;
            learnApplyDelay(controller, float(appliedTime - controller->sentSendTimes[index]));
            learnSlot(controller, index, appliedTime);
        }
        dropRatesBefore(controller, index);
        controller->showedCurrentRate = true;
        return;
    }
    // Then a change partway through the interval, from the rate the previous
    // interval showed wholly (a client frame turns at one rate, so this is
    // rare: a command that spans frames). Turns that could be either rate
    // are left to the next interval.
    if (!showedCurrentRate ||
        fabsf(observedRate - controller->sentRates[0]) <= 2 * tolerance)
    {
        return;
    }
    float currentRate = controller->sentRates[0];
    for (int index = 1; index < dueCount; ++index)
    {
        float newRate = controller->sentRates[index];
        if (observedRate < fminf(currentRate, newRate) - tolerance ||
            observedRate > fmaxf(currentRate, newRate) + tolerance ||
            fabsf(observedRate - newRate) <= 2 * tolerance)
        {
            continue;
        }
        if (isDistinctRate(controller, index, dueCount, intervalSeconds))
        {
            float newShare = (observedRate - currentRate) / (newRate - currentRate);
            double appliedTime = commandTime - fmaxf(0.0f, fminf(1.0f, newShare)) * intervalMs;
            learnApplyDelay(controller, float(appliedTime - controller->sentSendTimes[index]));
            learnSlot(controller, index, appliedTime);
        }
        dropRatesBefore(controller, index);
        return;
    }
}

extern "C" void opencj_autoStrafeStartTurnRate(AutoStrafeTurnController *controller, float rate,
                                               int nowMs)
{
    memset(controller, 0, sizeof(*controller));
    controller->sentCount = 1;
    controller->sentSendTimes[0] = nowMs;
    controller->sentRates[0] = rate;
    controller->applyDelayMs = INITIAL_APPLY_DELAY_MS;
    controller->slotMs = 50;
    controller->slotLeadMs = INITIAL_APPLY_DELAY_MS;
    controller->commandIntervalMs = DEFAULT_COMMAND_INTERVAL_MS;
    // The first new rate may go at once: the start menu was an earlier
    // reliable command, which a later one cannot overtake.
    controller->lastSendTime = nowMs - MIN_TURN_RATE_SEND_INTERVAL_MS;
}

extern "C" bool opencj_autoStrafeUpdateTurnRate(AutoStrafeTurnController *controller,
                                                bool hasTarget, int side, float targetYawDegrees,
                                                float viewYawDegrees, int commandTime, int nowMs,
                                                float *rateToSend)
{
    if (controller->sentCount == 0)
    {
        return false;
    }
    float sentRate = controller->sentRates[controller->sentCount - 1];
    float desiredRate = 0;
    bool measuringTarget = false;
    bool switchedSide = false;
    bool snapping = false;
    bool validInput = isfinite(targetYawDegrees) && isfinite(viewYawDegrees);
    if (isfinite(viewYawDegrees))
    {
        observeClientTurn(controller, viewYawDegrees, commandTime);
    }
    if (hasTarget && validInput)
    {
        bool continues = controller->hasTarget && controller->targetSide == side &&
                         commandTime > controller->targetCommandTime;
        if (continues)
        {
            int intervalMs = commandTime - controller->targetCommandTime;
            if (controller->targetIntervalMs > 0 && intervalMs != controller->targetIntervalMs &&
                intervalMs <= MAX_OBSERVED_COMMAND_INTERVAL_MS &&
                controller->targetIntervalMs <= MAX_OBSERVED_COMMAND_INTERVAL_MS)
            {
                // A new frame rate: the target's turn rate changes with it.
                controller->targetRateWeightMs =
                    fminf(controller->targetRateWeightMs, FRAME_CHANGE_TARGET_RATE_WEIGHT_MS);
            }
            controller->targetIntervalMs = intervalMs;
            float targetJumpDegrees =
                wrapDegrees(targetYawDegrees - controller->targetYawDegrees);
            if (fabsf(targetJumpDegrees) > CONTACT_TARGET_JUMP_DEGREES)
            {
                // A contact turned the velocity: swing to the new target and
                // approach it afresh.
                controller->contactSwing = true;
                controller->handover = false;
                controller->tracked = false;
            }
            float elapsedMs = float(intervalMs);
            float targetRate = wrapDegrees(targetYawDegrees - controller->targetYawDegrees) /
                               (elapsedMs * 0.001f);
            if (fabsf(targetRate) <= MAX_TRACKED_TARGET_RATE_DEGREES_PER_SECOND)
            {
                controller->targetRateWeightMs =
                    fminf(TARGET_RATE_SMOOTHING_MS, controller->targetRateWeightMs + elapsedMs);
                float share = fminf(1.0f, elapsedMs / controller->targetRateWeightMs);
                controller->targetRateDegreesPerSecond +=
                    (targetRate - controller->targetRateDegreesPerSecond) * share;
            }
        }
        else if (controller->targetSide == -side &&
                 (controller->hasTarget ||
                  commandTime - controller->targetCommandTime <= MAX_SWITCH_KEY_GAP_MS))
        {
            switchedSide = true;
            // The new side starts from no turn and measures its own. The
            // switch's snap is aimed with this rate, and so was the swing it
            // replaced: the last side's rate, mirrored, aimed it past the
            // target when the sides turned at different speeds (80 and 20
            // degrees per second: a 60 degree switch snapped 80, simulation
            // 2026-12-10). Without a turn the snap can only land behind the
            // target, never past it. Counted as just enough history to send at
            // once, the measured turn takes over within a few commands.
            controller->targetRateDegreesPerSecond = 0;
            controller->targetRateWeightMs = MIN_MEASURED_TARGET_RATE_MS;
            controller->targetIntervalMs = 0;
            controller->handover = false;
            controller->tracked = false;
            controller->contactSwing = controller->swingsSwitches;
        }
        else
        {
            controller->targetRateDegreesPerSecond = 0;
            controller->targetRateWeightMs = 0;
            controller->targetIntervalMs = 0;
            controller->handover = true;
            controller->tracked = false;
        }
        measuringTarget = controller->targetRateWeightMs < MIN_MEASURED_TARGET_RATE_MS;
        controller->hasTarget = true;
        controller->targetSide = side;
        controller->targetYawDegrees = targetYawDegrees;
        controller->targetCommandTime = commandTime;

        // Where view and target will be when a rate sent now takes effect.
        float arrivalTime = nowMs + controller->applyDelayMs;
        if (controller->hasSlotPhase)
        {
            arrivalTime = float(slotStartAtOrAfter(controller, double(commandTime) +
                                                               controller->slotLeadMs));
        }
        float leadMs = fmaxf(0.0f, arrivalTime - commandTime);
        float viewAtArrival = viewYawDegrees + sentTurnDegrees(controller, float(commandTime),
                                                               commandTime + leadMs);
        float targetAtArrival =
            targetYawDegrees + controller->targetRateDegreesPerSecond * leadMs * 0.001f;
        float remainingDegrees = wrapDegrees(targetAtArrival - viewAtArrival);
        float correctionRate = remainingDegrees / CLIENT_TURN_TIME_CONSTANT_SECONDS;
        if (continues)
        {
            float beyondDeadBand = fmaxf(0.0f, fabsf(remainingDegrees) - CLIENT_TURN_DEAD_BAND_DEGREES);
            float gentleRate = beyondDeadBand / CLIENT_TURN_GENTLE_TIME_CONSTANT_SECONDS;
            float fastRate = (beyondDeadBand - CLIENT_TURN_GENTLE_RANGE_DEGREES) /
                             CLIENT_TURN_TIME_CONSTANT_SECONDS;
            correctionRate = copysignf(fmaxf(gentleRate, fastRate), remainingDegrees);
        }
        bool snapsSwitch = switchedSide && !controller->contactSwing;
        bool wantsSnap = (snapsSwitch || controller->snapWaiting) &&
                         fabsf(remainingDegrees) > SWING_START_DEGREES;
        if (wantsSnap && !isLastCommandForSlot(controller, commandTime))
        {
            // Aimed at the slot a rate sent now would be planned for, the snap
            // must leave with the last command that still makes it, as such a
            // rate does. Sent at once, it reached the client a slot before the
            // learned lead assumed and landed 5-8 degrees past the target
            // (simulation).
            controller->snapWaiting = true;
            return false;
        }
        controller->snapWaiting = false;
        if (wantsSnap)
        {
            // Set the view where the new side's target will be when this
            // snapshot takes effect. The server's view changes now, so the
            // next command's view already includes the snap and is not a turn.
            snapping = true;
            controller->pendingSnapDegrees += remainingDegrees;
            controller->lastViewYawDegrees =
                wrapDegrees(controller->lastViewYawDegrees + remainingDegrees);
            remainingDegrees = 0;
            correctionRate = 0;
            controller->swinging = false;
            controller->tracked = true;
        }
        else if (fabsf(remainingDegrees) > SWING_START_DEGREES)
        {
            controller->swinging = true;
        }
        else if (fabsf(remainingDegrees) < SWING_END_DEGREES)
        {
            controller->swinging = false;
        }
        // Only the first approach after a side switch swings; once the view
        // has reached the target, a later difference (an overshoot turned
        // back too far) is closed by the correction above, or the swing went
        // to and fro at high ping with network jitter (simulation).
        if (controller->hasSlotPhase && controller->swinging && !controller->tracked)
        {
            float slotSeconds = controller->slotMs * 0.001f;
            float step = SWING_ACCELERATION_DEGREES_PER_SECOND_SQUARED * slotSeconds;
            float direction = copysignf(1.0f, remainingDegrees);
            float previousRate = (sentRate - controller->targetRateDegreesPerSecond) * direction;
            float swingRate = fminf(fmaxf(previousRate, 0.0f) + step,
                                    swingStoppingRate(fabsf(remainingDegrees), step, slotSeconds));
            correctionRate = direction * swingRate;
        }
        desiredRate = controller->targetRateDegreesPerSecond + correctionRate;
        desiredRate = fmaxf(-MAX_CLIENT_TURN_DEGREES_PER_SECOND,
                            fminf(MAX_CLIENT_TURN_DEGREES_PER_SECOND, desiredRate));
        if (continues && controller->contactSwing)
        {
            // The swing goes either way, faster than the overshoot limit
            // below; it ends once the view is close.
            if (fabsf(remainingDegrees) < TRACKED_DEGREES)
            {
                controller->contactSwing = false;
                controller->tracked = true;
            }
        }
        else if (continues)
        {
            // A held strafe turns one way: a view ahead slows down for the
            // target instead of stopping or turning back.
            float leadDegrees = -remainingDegrees * side;
            float slowestRate = MIN_AHEAD_TURN_RATE_SHARE * controller->targetRateDegreesPerSecond;
            // The takeoff handover slows down too: the mouse usually turned
            // the view a few degrees past the target before client turning
            // locked it, and stopping there for the target (75-180 ms in demo
            // "overstrafe") read as a jerk at every takeoff.
            if (slowestRate * side < 0 || (!controller->tracked && !controller->handover))
            {
                slowestRate = 0;
            }
            bool overshotSwitch = !controller->handover && leadDegrees > SWING_START_DEGREES;
            if (overshotSwitch)
            {
                float backRate = fminf(MAX_OVERSHOOT_BACK_TURN_DEGREES_PER_SECOND,
                                       leadDegrees / CLIENT_TURN_TIME_CONSTANT_SECONDS);
                desiredRate = controller->targetRateDegreesPerSecond - side * backRate;
            }
            else if (desiredRate * side < slowestRate * side)
            {
                desiredRate = slowestRate;
            }
            if (controller->handover && leadDegrees > MAX_WAITED_LEAD_DEGREES)
            {
                // Far ahead at takeoff: turn back, gently.
                desiredRate = -side * MAX_BACK_TURN_DEGREES_PER_SECOND;
            }
            if (fabsf(remainingDegrees) < HANDOVER_DONE_DEGREES)
            {
                controller->handover = false;
            }
            if (fabsf(remainingDegrees) < TRACKED_DEGREES)
            {
                controller->tracked = true;
            }
        }
    }
    else
    {
        controller->hasTarget = false;
        controller->targetRateDegreesPerSecond = 0;
        controller->snapWaiting = false;
        controller->contactSwing = false;
    }
    // cl_yawspeed is sent with one decimal.
    desiredRate = roundf(desiredRate * 10.0f) * 0.1f;

    if (snapping)
    {
        // The new side's rate leaves at once, in the snapshot that carries
        // the snap, so both take effect at the same client snapshot.
        if (controller->hasSlotPhase)
        {
            controller->hasPlannedSlot = true;
            controller->plannedSlotStart =
                slotStartAtOrAfter(controller, double(commandTime) + controller->slotLeadMs);
        }
        *rateToSend = desiredRate;
        return true;
    }
    if (measuringTarget)
    {
        return false;
    }
    float change = fabsf(desiredRate - sentRate);
    bool stopping = desiredRate == 0 && sentRate != 0;
    if (change < MIN_TURN_RATE_CHANGE_DEGREES_PER_SECOND && !stopping)
    {
        return false;
    }
    if (controller->hasSlotPhase)
    {
        // One rate per slot, sent with the last command that still reaches
        // the slot start, so it uses the latest view and target.
        int slotStart = slotStartAtOrAfter(controller, double(commandTime) + controller->slotLeadMs);
        if (controller->hasLastSlotStart && slotStart <= controller->lastSlotStart)
        {
            return false;
        }
        int nextCommandTime = commandTime + controller->commandIntervalMs;
        if (slotStartAtOrAfter(controller, double(nextCommandTime) + controller->slotLeadMs) == slotStart)
        {
            return false;
        }
        controller->hasPlannedSlot = true;
        controller->plannedSlotStart = slotStart;
    }
    else
    {
        // Until the slots are known, a rate waits until the one before it has
        // shown, so that each change is seen on its own and dates itself; a
        // rate too close to the current one to be seen is not waited for.
        float pendingChange = fabsf(controller->sentRates[controller->sentCount - 1] -
                                    controller->sentRates[0]);
        bool pendingVisible = pendingChange * controller->commandIntervalMs * 0.001f >=
                              3 * RATE_READ_TOLERANCE_DEGREES;
        if ((controller->sentCount > 1 && pendingVisible) ||
            nowMs - controller->lastSendTime < MIN_TURN_RATE_SEND_INTERVAL_MS)
        {
            return false;
        }
    }
    *rateToSend = desiredRate;
    return true;
}

extern "C" float opencj_autoStrafeTakeSnap(AutoStrafeTurnController *controller)
{
    float snapDegrees = controller->pendingSnapDegrees;
    controller->pendingSnapDegrees = 0;
    return snapDegrees;
}

extern "C" void opencj_autoStrafeMarkTurnRateSent(AutoStrafeTurnController *controller,
                                                  float rate, int nowMs)
{
    if (controller->sentCount == AUTOSTRAFE_TURN_HISTORY)
    {
        // So many rates unseen: the oldest no longer matters.
        dropFirstRate(controller);
    }
    controller->sentSendTimes[controller->sentCount] = nowMs;
    controller->sentRates[controller->sentCount] = rate;
    controller->sentOnSlot[controller->sentCount] = controller->hasPlannedSlot;
    controller->sentSlotStarts[controller->sentCount] = controller->plannedSlotStart;
    if (controller->hasPlannedSlot)
    {
        controller->hasLastSlotStart = true;
        controller->lastSlotStart = controller->plannedSlotStart;
        controller->slotLeadMs = fmaxf(0.0f, controller->slotLeadMs - SLOT_LEAD_EASING_MS);
    }
    controller->hasPlannedSlot = false;
    ++controller->sentCount;
    controller->lastSendTime = nowMs;
}

// The velocity's turn rate while one side is held, smoothed like the turn
// controller's target rate; the view's target turns with it.
static void updateVelocityTurnRate(AutoStrafeClient &state, const playerState_t *playerState,
                                   bool hasTarget)
{
    if (!hasTarget || state.chosenFrameMs <= 0 || state.velocityTurnSide != state.chosenSide)
    {
        state.velocityTurnSide = hasTarget ? state.chosenSide : 0;
        state.velocityTurnRate = 0;
        state.velocityTurnWeightMs = 0;
        if (!hasTarget || state.chosenFrameMs <= 0)
        {
            return;
        }
    }
    float velocityYawAfterDegrees =
        atan2f(playerState->velocity[1], playerState->velocity[0]) * DEGREES_PER_RADIAN;
    float elapsedMs = float(state.chosenFrameMs);
    float rate = wrapDegrees(velocityYawAfterDegrees - state.velocityYawBeforeDegrees) /
                 (elapsedMs * 0.001f);
    if (fabsf(rate) > MAX_TRACKED_TARGET_RATE_DEGREES_PER_SECOND)
    {
        return;
    }
    state.velocityTurnWeightMs = fminf(TARGET_RATE_SMOOTHING_MS, state.velocityTurnWeightMs + elapsedMs);
    float share = fminf(1.0f, elapsedMs / state.velocityTurnWeightMs);
    state.velocityTurnRate += (rate - state.velocityTurnRate) * share;
}

extern "C" void opencj_autoStrafeTurnView(playerState_t *playerState,
                                          const usercmd_t *movementCommand)
{
    if (!playerState || !movementCommand || !isValidClientNum(playerState->clientNum))
    {
        return;
    }
    AutoStrafeClient &state = autoStrafeClients[playerState->clientNum];
    bool choseThisCommand = state.hasChosenWish &&
                            state.chosenCommandTime == movementCommand->serverTime;
    state.hasChosenWish = false;
    observeWallContact(state, playerState, movementCommand);
    if (!choseThisCommand)
    {
        state.turningAwayFromWall = false;
    }
    bool hasTarget = state.enabled && choseThisCommand && isfinite(playerState->viewangles[1]);
    updateVelocityTurnRate(state, playerState, hasTarget);
    if (state.enabled && state.clientTurns)
    {
        // The client turns its own view; delta_angles changes only for a
        // side switch's snap.
        hasTarget = hasTarget && state.hasClientViewOffset;
        float targetYawDegrees = hasTarget ? clientViewTargetYawDegrees(state, playerState) : 0;
        steerClientTurn(state, playerState, hasTarget, targetYawDegrees,
                        movementCommand->serverTime);
        state.hasViewTarget = false;
        return;
    }
    if (!hasTarget)
    {
        state.hasViewTarget = false;
        return;
    }

    float targetYawDegrees = viewTargetYawDegrees(state, playerState);
    // The acceleration hook only runs for air frames of at most 50 ms.
    float turnDegrees = viewTurnDegrees(state, state.chosenSide, targetYawDegrees,
                                        playerState->viewangles[1], state.chosenFrameMs);
    // The engine computes each command's view as its command angles plus
    // delta_angles, so changing both keeps this view and later commands in step.
    playerState->delta_angles[1] = wrapDegrees(playerState->delta_angles[1] + turnDegrees);
    playerState->viewangles[1] = wrapDegrees(playerState->viewangles[1] + turnDegrees);
    state.hasViewTarget = true;
    state.viewTargetSide = state.chosenSide;
    state.viewTargetYawDegrees = targetYawDegrees;
}

/**************************************************************************
 * Client state and script API                                            *
 **************************************************************************/

extern "C" void opencj_autoStrafeInitClient(int clientNum)
{
    if (!isValidClientNum(clientNum))
    {
        return;
    }
    memset(&autoStrafeClients[clientNum], 0, sizeof(autoStrafeClients[clientNum]));
}

extern "C" void opencj_autoStrafeResetView(int clientNum)
{
    if (!isValidClientNum(clientNum))
    {
        return;
    }
    AutoStrafeClient &state = autoStrafeClients[clientNum];
    state.hasChosenWish = false;
    state.hasViewTarget = false;
    state.turnController.hasTarget = false;
    state.turnController.targetRateDegreesPerSecond = 0;
    state.hasFlightVelocity = false;
    state.hasWall = false;
    state.turningAwayFromWall = false;
    state.turnedAwayFromWall = false;
}

extern "C" void opencj_autoStrafeSetEnabled(int clientNum, bool enabled)
{
    if (!isValidClientNum(clientNum))
    {
        return;
    }
    opencj_autoStrafeResetView(clientNum);
    AutoStrafeClient &state = autoStrafeClients[clientNum];
    state.enabled = enabled;
    if (!enabled)
    {
        state.clientTurns = false;
    }
}

extern "C" void opencj_autoStrafeSetClientTurn(int clientNum, bool clientTurns)
{
    if (!isValidClientNum(clientNum))
    {
        return;
    }
    opencj_autoStrafeResetView(clientNum);
    AutoStrafeClient &state = autoStrafeClients[clientNum];
    state.clientTurns = clientTurns;
    if (!clientTurns)
    {
        state.startTurnRate = 0;
    }
    // Started by the next command, in its clock (steerClientTurn).
    state.turnControllerPending = clientTurns;
    state.turnController.unresponsive = false;
}

extern "C" bool opencj_autoStrafeIsClientTurn(int clientNum)
{
    return isValidClientNum(clientNum) && autoStrafeClients[clientNum].clientTurns;
}

extern "C" bool opencj_autoStrafeIsEnabled(int clientNum)
{
    return isValidClientNum(clientNum) && autoStrafeClients[clientNum].enabled;
}

extern "C" void Gsc_AutoStrafe_SetEnabled(int clientNum)
{
    int enabled = 0;
    if (!stackGetParams("i", &enabled))
    {
        stackError("setAutoStrafeEnabled(enabled) argument is undefined or has a wrong type");
        stackPushUndefined();
        return;
    }
    if (!isValidClientNum(clientNum))
    {
        stackPushBool(qfalse);
        return;
    }
    opencj_autoStrafeSetEnabled(clientNum, enabled != 0);
    stackPushBool(qtrue);
}

extern "C" void Gsc_AutoStrafe_SetClientTurn(int clientNum)
{
    int clientTurns = 0;
    if (!stackGetParams("i", &clientTurns))
    {
        stackError("setAutoStrafeClientTurn(clientTurns) argument is undefined or has a wrong type");
        stackPushUndefined();
        return;
    }
    if (!isValidClientNum(clientNum))
    {
        stackPushBool(qfalse);
        return;
    }
    opencj_autoStrafeSetClientTurn(clientNum, clientTurns != 0);
    stackPushBool(qtrue);
}

extern "C" void Gsc_AutoStrafe_IsEnabled(int clientNum)
{
    stackPushBool(opencj_autoStrafeIsEnabled(clientNum) ? qtrue : qfalse);
}

// The cl_yawspeed for the client's start commands: the strafe's current turn
// rate, once measured, else 0. The next client turn starts from it.
extern "C" void Gsc_AutoStrafe_GetStartTurnRate(int clientNum)
{
    if (!isValidClientNum(clientNum))
    {
        stackPushFloat(0);
        return;
    }
    AutoStrafeClient &state = autoStrafeClients[clientNum];
    float rate = 0;
    if (state.enabled && state.velocityTurnWeightMs >= MIN_MEASURED_TARGET_RATE_MS)
    {
        // cl_yawspeed is sent with one decimal.
        rate = roundf(state.velocityTurnRate * 10.0f) * 0.1f;
    }
    state.startTurnRate = rate;
    stackPushFloat(rate);
}

#endif
