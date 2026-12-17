// The Auto FPS assist compares the engine's rounded air acceleration over 48 ms.
// Before that comparison it advances the observed state through bounded delivery
// time using recent mouse turning and the observed frame rate. Weak returns to 333
// within one strafe must persist briefly. When every cap pushes along the same
// axis, a stronger 333 push can follow a braking turn before scalar speed rises.
// Leaving 333 is immediate when a lower cap supplies the better speed. The rise
// after an RPG push stays at 333 while it still climbs fast, or to the peak while
// the player moves slowly (a height jump).
//
// The choice uses no checkpoint or landing position. Until 2026-12-09 it also
// compared speed toward the next checkpoint and ground covered before falling to
// its height, forced 333 when a lower cap would arrive below it, and kept a
// jump's opening strafe off 333 once it had left it. Players found the version
// without those inputs slightly better (dev comparison with !autofpsinputs); the
// old version is on branch claude/autofps-checkpoint-inputs.
//
// This is free-flight prediction, not a collision or bounce-contact planner.
// Network delay, changing future inputs and contact geometry still limit a
// server-selected com_maxfps.

#include "opencj_autofps.hpp"
#ifdef COD4

#include "opencj_autostrafe.hpp"
#include <math.h>
#include <string.h>

extern "C" void OpenCJ_PM_Accelerate(playerState_t *playerState, const pml_t *pml,
                                     const float *wishDirection, float wishSpeed,
                                     float accelerationScale);
extern "C" void Sys_SnapVector(float *vector);

/**************************************************************************
 * Constants                                                              *
 **************************************************************************/

enum AutoFrameRate
{
    AUTO_FPS_NONE = 0,
    AUTO_FPS_125 = 125,
    AUTO_FPS_200 = 200,
    AUTO_FPS_250 = 250,
    AUTO_FPS_333 = 333,
};

// Engine value for "standing on nothing".
static const int GROUND_ENTITY_NONE = 1023;
static const int PM_TYPE_NORMAL = 0;

// Horizon for comparing 333, 250 and 125. 48 ms is a whole number of 3, 4 and
// 8 ms frames, so every candidate gets exactly the same time. On a recorded
// futile attempt (2026-11-22) a 48 ms horizon with the strafe angle kept picked
// the FPS that the engine, replaying the player's own mouse, found fastest for
// 93% of commands; the earlier 240 ms with a held view only 74%, and it missed
// 333 at strafe switches.
static const int SPEED_COMPARISON_HORIZON_MS = 48;

// Speed (units/s, after the horizon) by which 333 or 125 must beat 250 to be
// chosen. At a strafe angle around 90 degrees no FPS gains speed and 333 came out
// ahead by 0.1-0.4, which kept a player on 333 at the end of a climb where 250 was
// what they aimed for (recorded mp_futile_fixed attempt, 2026-11-22). A real
// strafe-switch advantage of 333 there was about 2.
static const double MIN_SPEED_ADVANTAGE = 0.5;

// Ping above this is treated as this.
static const int MAX_SWITCH_LEAD_MS = 300;

// After an RPG push, 333 is kept while the player still rises faster than this
// (units/s); then the speed choice takes over. 333's lower gravity buys the most
// air time while the rise is fast; nearer the peak a lower cap's speed gain is
// worth more. A player's landed bounce + RPG jump (2026-12-16, mp_blue2), replayed
// through Pmove with their view: 333 to the peak (the old rule) fell 8 units
// short of their landing, no hold 24 short; ending the hold at 250-350 units/s
// reached 1-7 units past it with 0 and 50 ms of delivery delay. The player
// themselves left 333 at about 400.
static const float PUSH_RISE_END_VERTICAL_SPEED = 300.0f;

// Below this horizontal speed (units/s) at the push, a push rise keeps 333 to
// its peak: the lower caps have little speed to gain there, and their stronger
// gravity costs height that a height jump needs. Judged on the rise's first
// command and kept: judged on every command, a bounce, wall and RPG jump on
// mp_blue2 (demo meh, 2026-12-17: 194 units/s at the push, more on the way up)
// went to 250 before its peak, and a Pmove replay of it hit the platform's side
// 4 units below the top where 333 to the peak landed. Recorded pushes: height
// jumps at 118-231 units/s, a bounce and RPG distance jump at 326-393; with
// 350 that jump was held at 333, where at some headings no direction gains
// after rounding, and stopped strafing for up to half a second (demo attempts).
static const float PUSH_RISE_SLOW_HORIZONTAL_SPEED = 260.0f;

// Mouse prediction is deliberately shorter than the RPG peak lead: steering can
// change substantially over a long ping. Twenty-four milliseconds smooths several
// client frames; fifteen degrees bounds a flick extrapolated towards delivery.
static const int MAX_PREDICTION_LEAD_MS = 100;
static const int TURN_RATE_WINDOW_MS = 24;
static const float MAX_PREDICTED_TURN_RADIANS = float(M_PI / 12.0);
static const float DISCONTINUOUS_TURN_RADIANS = float(M_PI / 4.0);

// A weak return to 333 within unchanged input must outlive a few client frames.
// Real phase changes and a clear speed advantage bypass this confirmation.
static const int RETURN_TO_333_CONFIRM_MS = 24;
static const double CLEAR_RETURN_TO_333_ADVANTAGE = 2.0;


// Reliable commands still unacknowledged by the client. Above this, changes
// wait, so a client that stops acknowledging cannot overflow its command queue.
static const int MAX_PENDING_RELIABLE_COMMANDS = 32;

// Server command for setting a client dvar, as used by GSC setClientDvar.
static const char CLIENT_DVAR_COMMAND = 'v';

// Upward speed gained over one movement command that may be a push. Gravity
// only removes speed, so a gain comes from a collision (bounce) or a push; the
// margin ignores small engine corrections.
static const float UPWARD_GAIN_MIN_SPEED = 50.0f;

// A gain counts as an RPG push when the player fired an RPG this long before or
// after it. Covers the rocket's flight to a nearby surface; the server learns
// about the shot in a script callback, possibly after the gain was observed.
static const int RPG_PUSH_WINDOW_MS = 500;

// An expected RPG push (opencj_autoFpsExpectPush): 333 is chosen the client's
// switch lead before the planned shot, so it takes effect at the shot; the push
// itself then starts the usual rise. The expectation ends this long after the
// planned shot when no push came.
static const int EXPECTED_PUSH_WAIT_MS = 300;

// The rise after a bounce, judged by its upward speed on its first command
// (units/s). A player's own FPS on recorded bounces (demos mp_blue2 and
// 250throughbounce, 2026-12-17, no assists): bounces up to 925 kept 333 to
// about their peak (five height jumps, among them a wall turn); bounces of
// 985-1208 kept 333 for 460-520 ms, then 250; a bounce of 1474 kept 250
// throughout. Up to BOUNCE_RISE_TO_PEAK_VERTICAL_SPEED the rise keeps 333 to its
// peak, up to BOUNCE_RISE_MAX_VERTICAL_SPEED for BOUNCE_RISE_HOLD_MS, faster
// ones not at all. Without a hold, AutoFPS's speed choice took 250 or 125 within
// 300 ms on four of those height jumps, and on an autostrafe attempt of the wall
// jump (demo tooslow) the rise peaked 37 units lower and missed the landing.
static const float BOUNCE_RISE_TO_PEAK_VERTICAL_SPEED = 955.0f;
static const float BOUNCE_RISE_MAX_VERTICAL_SPEED = 1340.0f;
static const int BOUNCE_RISE_HOLD_MS = 500;

// Looking ahead for a bounce while falling (expectsBounceSoon): the flight is
// traced in steps this long (a 50 ms chord of the fall bends at most 0.25
// units from the parabola), at most once per BOUNCE_LOOKAHEAD_INTERVAL_MS of
// command time per player, so a player costs at most about 300 hull traces a
// second while falling. A bounce reaches this share of the falling speed back
// upward (recorded bounces: 1.02-1.04 for full ones).
static const int BOUNCE_LOOKAHEAD_STEP_MS = 50;
static const int BOUNCE_LOOKAHEAD_INTERVAL_MS = 20;
static const float BOUNCE_RETURNED_VERTICAL_SHARE = 1.03f;
// The expectation ends this long after the predicted bounce when none came.
static const int EXPECTED_BOUNCE_WAIT_MS = 100;
// A face the player can bounce on: steeper than walkable ground, not a wall.
static const float BOUNCE_FACE_MIN_NORMAL_Z = 0.1f;
static const float WALKABLE_MIN_NORMAL_Z = 0.7f;
static const int PLAYER_MOVEMENT_CONTENTS = 42008593;
static const float PLAYER_MINS[3] = {-15, -15, 0};
static const float PLAYER_MAXS[3] = {15, 15, 70};

/**************************************************************************
 * Per-client state                                                       *
 **************************************************************************/

struct AutoFpsClient
{
    bool enabled;
    AutoFpsController controller;
    // Last com_maxfps sent to the client; AUTO_FPS_NONE forces the next send.
    int sentFrameRate;
    // Vertical speed when the previous movement command ended.
    bool hasPreviousEnd;
    float previousEndVerticalSpeed;
    // Server times (svs.time) of the last RPG shot and of the last airborne
    // upward gain not yet explained by an RPG shot.
    bool hasRPGFired;
    int lastRPGFiredTime;
    bool hasUnexplainedGain;
    int lastUnexplainedGainTime;
    // An RPG shot Auto RPG "full" planned at this command time.
    bool hasExpectedPush;
    int expectedPushCommandTime;
    // The last look-ahead for a bounce (expectsBounceSoon): when it ran, and
    // the bounce it found, at this command time, if its rise keeps 333.
    bool hasBounceLookahead;
    int bounceLookaheadCommandTime;
    bool hasExpectedBounce;
    int expectedBounceCommandTime;
    // Whether the choice may use hax 200, set by script from the allowhax setting.
    AutoFpsRates rates;
    // Server time (svs.time) of the last snapshot sent right after a change.
    bool hasImmediateSnapshot;
    int lastImmediateSnapshotTime;
};

static AutoFpsClient autoFpsClients[MAX_CLIENTS];

static bool isValidClientNum(int clientNum)
{
    return clientNum >= 0 && clientNum < MAX_CLIENTS;
}

/**************************************************************************
 * Frame-rate choice                                                      *
 **************************************************************************/

static int frameDurationMs(int frameRate)
{
    if (frameRate == AUTO_FPS_333)
    {
        return 3;
    }
    if (frameRate == AUTO_FPS_250)
    {
        return 4;
    }
    if (frameRate == AUTO_FPS_200)
    {
        return 5;
    }
    return 8;
}

// The wish direction of one predicted frame: autostrafe's choice for its keys,
// otherwise the keys relative to the given view yaw. False without movement keys.
static bool predictedWishDirection(playerState_t &candidate, const pml_t &frame,
                                   float yawRadians, int forwardMove, int rightMove,
                                   float wishSpeed, AutoFpsSteering steering,
                                   float *wishDirection)
{
    if (forwardMove == 0 && rightMove == 0)
    {
        return false;
    }
    wishDirection[0] = forwardMove * cosf(yawRadians) + rightMove * sinf(yawRadians);
    wishDirection[1] = forwardMove * sinf(yawRadians) - rightMove * cosf(yawRadians);
    wishDirection[2] = 0;
    float wishLength = hypotf(wishDirection[0], wishDirection[1]);
    wishDirection[0] /= wishLength;
    wishDirection[1] /= wishLength;
    if (steering == AUTO_FPS_STEERING_AUTOSTRAFE)
    {
        float viewWishDirection[3] = {wishDirection[0], wishDirection[1], 0};
        int side = opencj_autoStrafeSide(forwardMove, rightMove);
        opencj_autoStrafeChooseWishDirection(&candidate, &frame, wishSpeed, side,
                                             viewWishDirection, wishDirection, NULL);
    }
    return true;
}

// Apply the same acceleration and inertia update used by the comparison and
// delivery prediction. The caller integrates position, if needed, before snapping.
static void accelerateAirFrame(playerState_t &candidate, const pml_t &frame, float yawRadians,
                                int forwardMove, int rightMove, float wishSpeed,
                                AutoFpsSteering steering)
{
    float wishDirection[3];
    if (predictedWishDirection(candidate, frame, yawRadians, forwardMove, rightMove, wishSpeed,
                               steering, wishDirection))
    {
        OpenCJ_PM_Accelerate(&candidate, &frame, wishDirection, wishSpeed, 1);
    }
    for (int axis = 0; axis < 2; ++axis)
    {
        float velocityChange = candidate.velocity[axis] - candidate.oldVelocity[axis];
        candidate.oldVelocity[axis] += frame.frametime * velocityChange;
    }
}

// Compare equal amounts of time with the same predicted mouse motion. When no
// recent steering history is available, retain the established strafe-angle
// fallback. With history, do not invent a different mouse turn for each FPS.
static double horizontalSpeedAfterHorizon(const playerState_t *playerState, float yawRadians,
                                          int forwardMove, int rightMove, float wishSpeed,
                                          int frameRate, AutoFpsSteering steering,
                                          const float *measuredTurnRate = NULL,
                                          float *velocityChange = NULL)
{
    playerState_t candidate = *playerState;
    pml_t frame;
    memset(&frame, 0, sizeof(frame));
    frame.msec = frameDurationMs(frameRate);
    frame.frametime = frame.msec * 0.001f;
    float startVelocityYawRadians = atan2f(playerState->velocity[1], playerState->velocity[0]);
    int simulatedMs = 0;
    while (simulatedMs < SPEED_COMPARISON_HORIZON_MS)
    {
        float velocityYawRadians = atan2f(candidate.velocity[1], candidate.velocity[0]);
        float frameYawRadians = yawRadians + velocityYawRadians - startVelocityYawRadians;
        if (measuredTurnRate)
        {
            frameYawRadians = yawRadians + *measuredTurnRate * (simulatedMs + frame.msec);
        }
        accelerateAirFrame(candidate, frame, frameYawRadians, forwardMove, rightMove, wishSpeed,
                           steering);
        Sys_SnapVector(candidate.velocity);
        simulatedMs += frame.msec;
    }
    // 200's 5 ms frames do not divide the horizon: its ten frames take 50 ms, so
    // its change is scaled to the 48 ms the other rates get. The other rates
    // divide it exactly and keep their unscaled results.
    double timeScale = double(SPEED_COMPARISON_HORIZON_MS) / simulatedMs;
    if (velocityChange)
    {
        velocityChange[0] = float((candidate.velocity[0] - playerState->velocity[0]) * timeScale);
        velocityChange[1] = float((candidate.velocity[1] - playerState->velocity[1]) * timeScale);
    }
    double endSpeed = hypot(double(candidate.velocity[0]), double(candidate.velocity[1]));
    if (simulatedMs == SPEED_COMPARISON_HORIZON_MS)
    {
        return endSpeed;
    }
    double startSpeed = hypot(double(playerState->velocity[0]), double(playerState->velocity[1]));
    return startSpeed + (endSpeed - startSpeed) * timeScale;
}

// A stronger push along the same axis follows the player's steering even while
// it initially reduces speed. A speed-only score otherwise favors the weaker
// turn until the velocity has crossed the axis. Require identical push directions
// for every candidate; different directions remain a speed comparison.
// changeAt200 is NULL when 200 is not a candidate.
static double sameAxisSteeringAdvantage(const float *changeAt333, const float *changeAt250,
                                        const float *changeAt125, const float *changeAt200)
{
    const float *lowerChanges[3] = {changeAt250, changeAt125, changeAt200};
    int lowerCount = 2;
    if (changeAt200)
    {
        lowerCount = 3;
    }
    for (int axis = 0; axis < 2; ++axis)
    {
        int otherAxis = 1 - axis;
        bool sameAxis = changeAt333[otherAxis] == 0;
        bool sameDirection = true;
        double lowerPush = 0;
        for (int index = 0; index < lowerCount; ++index)
        {
            const float *change = lowerChanges[index];
            sameAxis = sameAxis && change[otherAxis] == 0;
            sameDirection = sameDirection && changeAt333[axis] * change[axis] >= 0;
            lowerPush = fmax(lowerPush, fabs(change[axis]));
        }
        if (!sameAxis || !sameDirection)
        {
            continue;
        }
        return fabs(changeAt333[axis]) - lowerPush;
    }
    return 0;
}

struct SpeedComparison
{
    double initialSpeed;
    double speedAt333;
    double speedAt250;
    double speedAt125;
    // Only with AUTO_FPS_RATES_WITH_200.
    bool includes200;
    double speedAt200;
    double steeringAdvantageAt333;
    bool hasMovement;
};

static SpeedComparison compareFrameRates(const playerState_t *playerState,
                                          const usercmd_t *movementCommand,
                                          AutoFpsSteering steering,
                                          const float *measuredTurnRate = NULL,
                                          AutoFpsRates rates = AUTO_FPS_RATES_STANDARD)
{
    SpeedComparison comparison = {};
    comparison.hasMovement = movementCommand->forwardmove != 0 || movementCommand->rightmove != 0;
    bool validState = isfinite(playerState->velocity[0]) &&
                      isfinite(playerState->velocity[1]) &&
                      isfinite(playerState->viewangles[1]) && playerState->speed > 0;
    if (!comparison.hasMovement || !validState)
    {
        comparison.hasMovement = false;
        return comparison;
    }
    comparison.initialSpeed = hypot(double(playerState->velocity[0]), double(playerState->velocity[1]));
    float yawRadians = playerState->viewangles[1] * float(M_PI / 180.0);
    float wishSpeed = float(playerState->speed);
    float changeAt333[2];
    float changeAt250[2];
    float changeAt125[2];
    comparison.speedAt250 = horizontalSpeedAfterHorizon(
        playerState, yawRadians, movementCommand->forwardmove, movementCommand->rightmove,
        wishSpeed, AUTO_FPS_250, steering, measuredTurnRate, changeAt250);
    comparison.speedAt125 = horizontalSpeedAfterHorizon(
        playerState, yawRadians, movementCommand->forwardmove, movementCommand->rightmove,
        wishSpeed, AUTO_FPS_125, steering, measuredTurnRate, changeAt125);
    comparison.speedAt333 = horizontalSpeedAfterHorizon(
        playerState, yawRadians, movementCommand->forwardmove, movementCommand->rightmove,
        wishSpeed, AUTO_FPS_333, steering, measuredTurnRate, changeAt333);
    float changeAt200[2];
    const float *changeAt200IfIncluded = NULL;
    if (rates == AUTO_FPS_RATES_WITH_200)
    {
        comparison.includes200 = true;
        comparison.speedAt200 = horizontalSpeedAfterHorizon(
            playerState, yawRadians, movementCommand->forwardmove, movementCommand->rightmove,
            wishSpeed, AUTO_FPS_200, steering, measuredTurnRate, changeAt200);
        changeAt200IfIncluded = changeAt200;
    }
    comparison.steeringAdvantageAt333 = sameAxisSteeringAdvantage(
        changeAt333, changeAt250, changeAt125, changeAt200IfIncluded);
    return comparison;
}

// Horizontal speed after the horizon at frameRate.
static double horizonSpeed(const SpeedComparison &comparison, int frameRate)
{
    if (frameRate == AUTO_FPS_333)
    {
        return comparison.speedAt333;
    }
    if (frameRate == AUTO_FPS_125)
    {
        return comparison.speedAt125;
    }
    if (frameRate == AUTO_FPS_200)
    {
        return comparison.speedAt200;
    }
    return comparison.speedAt250;
}

// Keep 250 as the neutral choice when no candidate gains a meaningful advantage.
static int fastestFrameRate(const SpeedComparison &comparison)
{
    int bestFrameRate = AUTO_FPS_250;
    double bestSpeed = horizonSpeed(comparison, AUTO_FPS_250);
    if (horizonSpeed(comparison, AUTO_FPS_333) > bestSpeed + MIN_SPEED_ADVANTAGE)
    {
        bestFrameRate = AUTO_FPS_333;
        bestSpeed = horizonSpeed(comparison, AUTO_FPS_333);
    }
    if (horizonSpeed(comparison, AUTO_FPS_125) > bestSpeed + MIN_SPEED_ADVANTAGE)
    {
        bestFrameRate = AUTO_FPS_125;
        bestSpeed = horizonSpeed(comparison, AUTO_FPS_125);
    }
    if (comparison.includes200 &&
        horizonSpeed(comparison, AUTO_FPS_200) > bestSpeed + MIN_SPEED_ADVANTAGE)
    {
        bestFrameRate = AUTO_FPS_200;
    }
    return bestFrameRate;
}

static int chooseSpeedFrameRate(const playerState_t *playerState, const usercmd_t *movementCommand)
{
    return fastestFrameRate(compareFrameRates(playerState, movementCommand,
                                              AUTO_FPS_STEERING_VIEW));
}

// The client's ping, limited to MAX_SWITCH_LEAD_MS.
static int clientSwitchLeadMs(int clientNum)
{
    int pingMs = svs.clients[clientNum].ping;
    if (pingMs < 0)
    {
        return 0;
    }
    if (pingMs > MAX_SWITCH_LEAD_MS)
    {
        return MAX_SWITCH_LEAD_MS;
    }
    return pingMs;
}

// True while a push rise keeps 333: to its peak when the player moved slower than
// PUSH_RISE_SLOW_HORIZONTAL_SPEED on its first command (judged then and kept in
// *pushRise), otherwise while it climbs faster than PUSH_RISE_END_VERTICAL_SPEED.
static bool pushRiseKeeps333(AutoFpsPushRise *pushRise, const playerState_t *playerState)
{
    if (!pushRise->judged)
    {
        float horizontalSpeed = hypotf(playerState->velocity[0], playerState->velocity[1]);
        pushRise->judged = true;
        pushRise->holdsToPeak = horizontalSpeed < PUSH_RISE_SLOW_HORIZONTAL_SPEED;
    }
    float verticalSpeed = playerState->velocity[2];
    if (pushRise->holdsToPeak)
    {
        return verticalSpeed > 0;
    }
    return verticalSpeed > PUSH_RISE_END_VERTICAL_SPEED;
}

extern "C" bool opencj_autoFpsBounceRiseHolds333(float verticalSpeed)
{
    return verticalSpeed <= BOUNCE_RISE_MAX_VERTICAL_SPEED;
}

// Starts the rise after a bounce at this command (BOUNCE_RISE_* above).
static void startBounceRise(AutoFpsController &controller, const playerState_t *playerState)
{
    memset(&controller.bounceRise, 0, sizeof(controller.bounceRise));
    float verticalSpeed = playerState->velocity[2];
    if (!opencj_autoFpsBounceRiseHolds333(verticalSpeed))
    {
        return;
    }
    controller.bounceRise.active = true;
    controller.bounceRise.holdsToPeak = verticalSpeed <= BOUNCE_RISE_TO_PEAK_VERTICAL_SPEED;
    controller.bounceRise.startCommandTime = playerState->commandTime;
}

// Ends a push rise: the next one is judged afresh.
static void endPushRise(AutoFpsPushRise *pushRise)
{
    memset(pushRise, 0, sizeof(*pushRise));
}

// Applies the speed and RPG parts of the rule at the top of this file and updates
// *pushRise. Pure apart from *pushRise, so offline replays run the shipped rule.
extern "C" int opencj_autoFpsChooseFrameRate(AutoFpsPushRise *pushRise, const playerState_t *playerState,
                                             const usercmd_t *movementCommand)
{
    bool isStanding = playerState->groundEntityNum != GROUND_ENTITY_NONE;
    if (isStanding)
    {
        endPushRise(pushRise);
        return AUTO_FPS_333;
    }

    if (pushRise->active)
    {
        if (pushRiseKeeps333(pushRise, playerState))
        {
            return AUTO_FPS_333;
        }
        endPushRise(pushRise);
    }
    return chooseSpeedFrameRate(playerState, movementCommand);
}

// True when a command ended rising, with at least UPWARD_GAIN_MIN_SPEED more
// upward speed than the previous command ended with.
extern "C" bool opencj_autoFpsIsUpwardGain(float previousEndVerticalSpeed, float endVerticalSpeed)
{
    bool isRising = endVerticalSpeed > 0;
    bool gainedEnough = endVerticalSpeed - previousEndVerticalSpeed >= UPWARD_GAIN_MIN_SPEED;
    return isRising && gainedEnough;
}

// True when two server times are at most RPG_PUSH_WINDOW_MS apart.
extern "C" bool opencj_autoFpsIsWithinRPGWindow(int firstTime, int secondTime)
{
    // Widen before subtraction so distant times cannot look like a recent shot.
    long long distanceMs = static_cast<long long>(secondTime) - firstTime;
    if (distanceMs < 0)
    {
        distanceMs = -distanceMs;
    }
    return distanceMs <= RPG_PUSH_WINDOW_MS;
}

// An RPG push starts a new rise: 333 while it climbs fast (pushRiseKeeps333).
static void startPushRise(AutoFpsClient &state)
{
    state.hasExpectedPush = false;
    memset(&state.controller.bounceRise, 0, sizeof(state.controller.bounceRise));
    endPushRise(&state.controller.pushRise);
    state.controller.pushRise.active = true;
    state.hasUnexplainedGain = false;
}

/**************************************************************************
 * Sending                                                                *
 **************************************************************************/

static bool hasRoomForReliableCommand(int clientNum)
{
    const client_t *client = &svs.clients[clientNum];
    int pendingCommands = client->reliableSequence - client->reliableAcknowledge;
    return pendingCommands < MAX_PENDING_RELIABLE_COMMANDS;
}

// Server setting: deliver changes with an extra snapshot right away (default on).
static cvar_t *immediateDeliveryCvar = NULL;

static bool isImmediateDeliveryEnabled()
{
    if (!immediateDeliveryCvar)
    {
        immediateDeliveryCvar = Cvar_RegisterBool(
            "opencj_autofps_immediate", qtrue, 0,
            "Auto FPS assist: send a com_maxfps change with an extra snapshot right away "
            "instead of with the next server frame (up to 50 ms later)");
    }
    return immediateDeliveryCvar->boolean;
}

// Sends com_maxfps like GSC setClientDvar does. Returns false when it must wait.
// A reliable command normally leaves with the next server frame's snapshot (up to
// 50 ms later); when enabled, the first change in a server frame is sent with an
// extra snapshot right away, so a player gets at most one extra snapshot per frame.
static bool sendClientFrameRate(int clientNum, int frameRate)
{
    if (!hasRoomForReliableCommand(clientNum))
    {
        return false;
    }
    SV_GameSendServerCommand(clientNum, 1,
                             va("%c com_maxfps \"%d\"", CLIENT_DVAR_COMMAND, frameRate));

    AutoFpsClient &state = autoFpsClients[clientNum];
    bool alreadySentThisFrame =
        state.hasImmediateSnapshot && state.lastImmediateSnapshotTime == svs.time;
    if (isImmediateDeliveryEnabled() && !alreadySentThisFrame)
    {
        SV_SendClientSnapshotNow(&svs.clients[clientNum]);
        state.hasImmediateSnapshot = true;
        state.lastImmediateSnapshotTime = svs.time;
    }
    return true;
}

/**************************************************************************
 * API                                                                    *
 **************************************************************************/

extern "C" void opencj_autoFpsInitClient(int clientNum)
{
    if (!isValidClientNum(clientNum))
    {
        return;
    }
    memset(&autoFpsClients[clientNum], 0, sizeof(autoFpsClients[clientNum]));
}

// A gain can arrive before or after the script's RPG notification.
static void observeAutoFpsGain(AutoFpsClient &state, const playerState_t *playerState,
                               bool hadPreviousEnd, float previousEndVerticalSpeed)
{
    bool isAirborne = playerState->groundEntityNum == GROUND_ENTITY_NONE;
    bool gainedUpwardSpeed = hadPreviousEnd && opencj_autoFpsIsUpwardGain(previousEndVerticalSpeed,
                                                                          playerState->velocity[2]);
    if (isAirborne && gainedUpwardSpeed)
    {
        bool rpgFiredRecently =
            state.hasRPGFired && opencj_autoFpsIsWithinRPGWindow(state.lastRPGFiredTime, svs.time);
        if (rpgFiredRecently)
        {
            startPushRise(state);
        }
        else
        {
            // Probably a bounce, unless the shot is reported shortly after.
            state.hasUnexplainedGain = true;
            state.lastUnexplainedGainTime = svs.time;
        }
    }
}

extern "C" void opencj_autoFpsResetController(AutoFpsController *controller)
{
    memset(controller, 0, sizeof(*controller));
}

// Two matching durations distinguish a cap switch from one clock-correction
// frame. Rounded neighbouring durations cover normal snapshot jitter; a 5 ms
// frame means 200 when 200 is a candidate, otherwise a jittered 250 frame.
static void observeFrameRate(AutoFpsController &controller, int frameMs, AutoFpsRates rates)
{
    int observed = AUTO_FPS_NONE;
    if (frameMs == 2 || frameMs == 3)
    {
        observed = AUTO_FPS_333;
    }
    else if (frameMs == 5 && rates == AUTO_FPS_RATES_WITH_200)
    {
        observed = AUTO_FPS_200;
    }
    else if (frameMs == 4 || frameMs == 5)
    {
        observed = AUTO_FPS_250;
    }
    else if (frameMs >= 7 && frameMs <= 9)
    {
        observed = AUTO_FPS_125;
    }
    if (observed == AUTO_FPS_NONE)
    {
        controller.observedFrameCount = 0;
        return;
    }
    if (observed != controller.pendingObservedFrameRate)
    {
        controller.pendingObservedFrameRate = observed;
        controller.observedFrameCount = 1;
        return;
    }
    if (controller.observedFrameCount < 2)
    {
        ++controller.observedFrameCount;
    }
    if (controller.observedFrameCount == 2)
    {
        controller.observedFrameRate = observed;
    }
}

static void rememberMovement(AutoFpsController &controller, const playerState_t *playerState,
                              const usercmd_t *movementCommand)
{
    controller.hasMovementHistory = true;
    controller.lastCommandTime = playerState->commandTime;
    controller.lastYawRadians = playerState->viewangles[1] * float(M_PI / 180.0);
    controller.lastForwardMove = movementCommand->forwardmove;
    controller.lastRightMove = movementCommand->rightmove;
    controller.lastVerticalSpeed = playerState->velocity[2];
    controller.lastInAir = playerState->groundEntityNum == GROUND_ENTITY_NONE;
}

// Returns true for a new phase, where old turn prediction and 333 confirmation
// cannot describe the player's new input. The supplied time is simulated time.
static bool updateMovementHistory(AutoFpsController &controller, const playerState_t *playerState,
                                   const usercmd_t *movementCommand, bool viewSteers,
                                   AutoFpsRates rates)
{
    float yawRadians = playerState->viewangles[1] * float(M_PI / 180.0);
    long long elapsedMs = static_cast<long long>(playerState->commandTime) -
                          controller.lastCommandTime;
    bool hadHistory = controller.hasMovementHistory;
    bool discontinuousTime = hadHistory && (elapsedMs <= 0 || elapsedMs > MAX_PREDICTION_LEAD_MS);
    if (!hadHistory || discontinuousTime)
    {
        AutoFpsPushRise keptPushRise = controller.pushRise;
        bool freshPushRise = !hadHistory && keptPushRise.active;
        opencj_autoFpsResetController(&controller);
        if (freshPushRise)
        {
            controller.pushRise = keptPushRise;
        }
        controller.observedFrameRate = AUTO_FPS_333;
        rememberMovement(controller, playerState, movementCommand);
        return true;
    }

    observeFrameRate(controller, int(elapsedMs), rates);
    float yawChange = remainderf(yawRadians - controller.lastYawRadians, float(2 * M_PI));
    bool changedKeys = controller.lastForwardMove != movementCommand->forwardmove ||
                       controller.lastRightMove != movementCommand->rightmove;
    bool upwardGain = opencj_autoFpsIsUpwardGain(controller.lastVerticalSpeed,
                                                playerState->velocity[2]);
    bool changedPhase = changedKeys || upwardGain ||
                        !isfinite(yawChange) || fabsf(yawChange) > DISCONTINUOUS_TURN_RADIANS;
    if (changedPhase)
    {
        controller.yawRateRadiansPerMs = 0;
        controller.turnHistoryMs = 0;
        controller.pending333 = false;
    }
    else if (!viewSteers)
    {
        // Autostrafe turns this view: its turn is neither the player's steering
        // nor a prediction input, so no mouse history is kept.
        controller.yawRateRadiansPerMs = 0;
        controller.turnHistoryMs = 0;
    }
    else
    {
        float observedTurnRate = yawChange / float(elapsedMs);
        float previousTurnRate = controller.yawRateRadiansPerMs;
        bool firstTurnSample = controller.turnHistoryMs == 0;
        controller.turnHistoryMs += int(elapsedMs);
        if (controller.turnHistoryMs > TURN_RATE_WINDOW_MS)
        {
            controller.turnHistoryMs = TURN_RATE_WINDOW_MS;
        }
        if (firstTurnSample)
        {
            controller.yawRateRadiansPerMs = observedTurnRate;
        }
        else
        {
            float blend = float(elapsedMs) / (TURN_RATE_WINDOW_MS + float(elapsedMs));
            controller.yawRateRadiansPerMs +=
                blend * (observedTurnRate - controller.yawRateRadiansPerMs);
        }
        if (previousTurnRate * controller.yawRateRadiansPerMs < 0)
        {
            // A smoothed reversal starts a new turn. Keep valid mouse history:
            // one opposite quantized sample must not restart its qualification.
            controller.pending333 = false;
            changedPhase = true;
        }
    }
    rememberMovement(controller, playerState, movementCommand);
    return changedPhase;
}

static float boundedTurnRate(const AutoFpsController &controller, int durationMs)
{
    float turn = controller.yawRateRadiansPerMs * durationMs;
    if (turn > MAX_PREDICTED_TURN_RADIANS)
    {
        turn = MAX_PREDICTED_TURN_RADIANS;
    }
    if (turn < -MAX_PREDICTED_TURN_RADIANS)
    {
        turn = -MAX_PREDICTED_TURN_RADIANS;
    }
    return turn / durationMs;
}

// Advance only until the request could take effect, keeping the cap observed in
// incoming commands. No collision queries or shared movement state are changed.
static playerState_t predictAtDelivery(const AutoFpsController &controller,
                                       const playerState_t *playerState,
                                       const usercmd_t *movementCommand, int switchLeadMs,
                                       AutoFpsSteering steering)
{
    playerState_t predicted = *playerState;
    int predictionMs = switchLeadMs;
    if (predictionMs < 0)
    {
        predictionMs = 0;
    }
    if (predictionMs > MAX_PREDICTION_LEAD_MS)
    {
        predictionMs = MAX_PREDICTION_LEAD_MS;
    }
    bool validState = isfinite(predicted.viewangles[1]) && isfinite(predicted.velocity[0]) &&
                      isfinite(predicted.velocity[1]) && isfinite(predicted.velocity[2]);
    if (predictionMs == 0 || !validState)
    {
        return predicted;
    }

    float turnRate = boundedTurnRate(controller, predictionMs);
    bool hasMeasuredTurn = controller.turnHistoryMs >= TURN_RATE_WINDOW_MS;
    float startYaw = predicted.viewangles[1] * float(M_PI / 180.0);
    float startVelocityYaw = atan2f(predicted.velocity[1], predicted.velocity[0]);
    pml_t frame;
    memset(&frame, 0, sizeof(frame));
    frame.msec = frameDurationMs(controller.observedFrameRate);
    frame.frametime = frame.msec * 0.001f;
    int elapsedMs = 0;
    while (elapsedMs + frame.msec <= predictionMs)
    {
        elapsedMs += frame.msec;
        float yawRadians = startYaw + turnRate * elapsedMs;
        if (!hasMeasuredTurn)
        {
            yawRadians = startYaw + atan2f(predicted.velocity[1], predicted.velocity[0]) -
                         startVelocityYaw;
        }
        predicted.viewangles[1] = yawRadians * float(180.0 / M_PI);
        accelerateAirFrame(predicted, frame, yawRadians, movementCommand->forwardmove,
                           movementCommand->rightmove, float(predicted.speed), steering);
        predicted.origin[0] += predicted.velocity[0] * frame.frametime;
        predicted.origin[1] += predicted.velocity[1] * frame.frametime;
        float gravityStep = predicted.gravity * frame.frametime;
        predicted.origin[2] += (predicted.velocity[2] - 0.5f * gravityStep) * frame.frametime;
        predicted.velocity[2] -= gravityStep;
        Sys_SnapVector(predicted.velocity);
    }
    return predicted;
}

static int stableSpeedChoice(AutoFpsController &controller, const SpeedComparison &comparison,
                              int commandTime, bool changedPhase)
{
    int best = fastestFrameRate(comparison);
    int incumbent = controller.lastChoice;
    if (!comparison.hasMovement)
    {
        controller.pending333 = false;
        return AUTO_FPS_250;
    }
    if (comparison.steeringAdvantageAt333 > MIN_SPEED_ADVANTAGE)
    {
        best = AUTO_FPS_333;
    }
    double advantage = horizonSpeed(comparison, best) - horizonSpeed(comparison, incumbent);
    // During a braking turn, stronger steering is a benefit even though scalar
    // speed drops. Ordinary weak speed gains still need their usual confirmation.
    if (best == AUTO_FPS_333 && comparison.speedAt333 < comparison.initialSpeed)
    {
        advantage = fmax(advantage, comparison.steeringAdvantageAt333);
    }
    bool lowerIncumbent = incumbent == AUTO_FPS_250 || incumbent == AUTO_FPS_125 ||
                          incumbent == AUTO_FPS_200;
    if (lowerIncumbent && best != incumbent && advantage <= MIN_SPEED_ADVANTAGE)
    {
        best = incumbent;
    }
    if (best != AUTO_FPS_333 || !lowerIncumbent || changedPhase)
    {
        controller.pending333 = false;
        return best;
    }
    if (advantage > CLEAR_RETURN_TO_333_ADVANTAGE)
    {
        controller.pending333 = false;
        return AUTO_FPS_333;
    }
    if (!controller.pending333)
    {
        controller.pending333 = true;
        controller.pending333StartTime = commandTime;
    }
    long long sustainedMs = static_cast<long long>(commandTime) - controller.pending333StartTime;
    if (sustainedMs >= RETURN_TO_333_CONFIRM_MS)
    {
        controller.pending333 = false;
        return AUTO_FPS_333;
    }
    return incumbent;
}

// True while 333 gains no speed at all where the speed choice does: from
// (nearly) a standstill, a diagonal wish adds under half a unit per 333 frame
// to each axis and the rounding takes it away. A rise's 333 hold yields then.
// A bounce and RPG stopped dead by a wall on mp_blue2 (demo weird, 2026-12-17)
// did not move at all until its peak while held at 333, replayed through the
// engine.
static bool isStalledAt333(const SpeedComparison &comparison, int speedChoice)
{
    return comparison.hasMovement && speedChoice != AUTO_FPS_333 &&
           comparison.speedAt333 <= comparison.initialSpeed &&
           horizonSpeed(comparison, speedChoice) > comparison.initialSpeed + MIN_SPEED_ADVANTAGE;
}

// The rise after an RPG push stays at 333 as pushRiseKeeps333 says, judged on the
// observed state: the 0 and 50 ms delivery replays ended best at the same speeds.
// While 333 is stalled (isStalledAt333) the speed choice decides.
static int applyPushRise(AutoFpsController &controller, const playerState_t *observed,
                         int speedChoice, const SpeedComparison &comparison)
{
    if (!controller.pushRise.active)
    {
        return speedChoice;
    }
    if (pushRiseKeeps333(&controller.pushRise, observed))
    {
        return isStalledAt333(comparison, speedChoice) ? speedChoice : AUTO_FPS_333;
    }
    endPushRise(&controller.pushRise);
    return speedChoice;
}

// The rise after a bounce keeps 333 to its peak or for its first
// BOUNCE_RISE_HOLD_MS, judged when it started (startBounceRise), except while
// 333 is stalled (isStalledAt333).
static int applyBounceRise(AutoFpsController &controller, const playerState_t *observed,
                           int speedChoice, const SpeedComparison &comparison)
{
    if (!controller.bounceRise.active)
    {
        return speedChoice;
    }
    bool stalledAt333 = isStalledAt333(comparison, speedChoice);
    const AutoFpsBounceRise &rise = controller.bounceRise;
    long long sinceStartMs = static_cast<long long>(observed->commandTime) - rise.startCommandTime;
    bool keeps333 = rise.holdsToPeak ? observed->velocity[2] > 0 : sinceStartMs < BOUNCE_RISE_HOLD_MS;
    if (keeps333)
    {
        return stalledAt333 ? speedChoice : AUTO_FPS_333;
    }
    memset(&controller.bounceRise, 0, sizeof(controller.bounceRise));
    return speedChoice;
}

extern "C" int opencj_autoFpsUpdateController(AutoFpsController *controller,
                                              const playerState_t *playerState,
                                              const usercmd_t *movementCommand,
                                              int switchLeadMs, AutoFpsSteering steering,
                                              AutoFpsRates rates)
{
    if (playerState->groundEntityNum != GROUND_ENTITY_NONE)
    {
        opencj_autoFpsResetController(controller);
        controller->observedFrameRate = AUTO_FPS_333;
        controller->lastChoice = AUTO_FPS_333;
        rememberMovement(*controller, playerState, movementCommand);
        return AUTO_FPS_333;
    }
    // Read before the history update, which can reset the controller.
    bool wallTurnHolds333 = controller->wallTurnHolds333;
    bool pushExpected = controller->pushExpected;
    bool bounceExpected = controller->bounceExpected;
    // An upward gain after a command in the air that is not an RPG push (the
    // observer starts those first) is a bounce; a jump starts from the ground.
    bool bounced = controller->hasMovementHistory && controller->lastInAir &&
                   !controller->pushRise.active &&
                   opencj_autoFpsIsUpwardGain(controller->lastVerticalSpeed, playerState->velocity[2]);

    bool autoStrafeSteers =
        steering == AUTO_FPS_STEERING_AUTOSTRAFE &&
        opencj_autoStrafeSide(movementCommand->forwardmove, movementCommand->rightmove) !=
            AUTOSTRAFE_NONE;
    bool changedPhase = updateMovementHistory(*controller, playerState, movementCommand,
                                              !autoStrafeSteers, rates);
    if (bounced)
    {
        startBounceRise(*controller, playerState);
    }
    playerState_t predicted = predictAtDelivery(*controller, playerState, movementCommand,
                                                switchLeadMs, steering);
    float turnRate = boundedTurnRate(*controller, SPEED_COMPARISON_HORIZON_MS);
    const float *measuredTurnRate = NULL;
    if (controller->turnHistoryMs >= TURN_RATE_WINDOW_MS)
    {
        measuredTurnRate = &turnRate;
    }
    SpeedComparison comparison = compareFrameRates(&predicted, movementCommand, steering,
                                                   measuredTurnRate, rates);
    int frameRate = stableSpeedChoice(*controller, comparison, playerState->commandTime, changedPhase);
    frameRate = applyPushRise(*controller, playerState, frameRate, comparison);
    frameRate = applyBounceRise(*controller, playerState, frameRate, comparison);
    // Turning around off a wall means a landing close by, where height counts:
    // the wall jump on mp_blue2 (2026-12-17) peaked 12 units above its landing
    // at 333, and each 100 ms of 250 early in the rise costs about 8 units.
    if (wallTurnHolds333 || pushExpected || bounceExpected)
    {
        frameRate = AUTO_FPS_333;
    }
    if (frameRate == AUTO_FPS_333)
    {
        controller->pending333 = false;
    }
    controller->lastChoice = frameRate;
    return frameRate;
}

// True from the client's switch lead before an expected RPG push; forgets the
// expectation on landing or EXPECTED_PUSH_WAIT_MS after the planned shot.
static bool expectsPushSoon(AutoFpsClient &state, const playerState_t *playerState)
{
    if (!state.hasExpectedPush)
    {
        return false;
    }
    int untilShotMs = state.expectedPushCommandTime - playerState->commandTime;
    bool isStanding = playerState->groundEntityNum != GROUND_ENTITY_NONE;
    if (isStanding || untilShotMs < -EXPECTED_PUSH_WAIT_MS)
    {
        state.hasExpectedPush = false;
        return false;
    }
    return untilShotMs <= clientSwitchLeadMs(playerState->clientNum);
}

// Command time at which the falling player first touches a face steep enough to
// bounce on within lookaheadMs, tracing the fall in BOUNCE_LOOKAHEAD_STEP_MS
// chords without steering; false when it touches other ground, a wall or
// nothing. *bounceVerticalSpeed is the upward speed the bounce would give.
static bool findBounceAhead(const playerState_t *playerState, int lookaheadMs, int *bounceCommandTime,
                            float *bounceVerticalSpeed)
{
    vec3_t position = {playerState->origin[0], playerState->origin[1], playerState->origin[2]};
    float verticalSpeed = playerState->velocity[2];
    float stepSeconds = BOUNCE_LOOKAHEAD_STEP_MS * 0.001f;
    float gravity = float(playerState->gravity);
    for (int elapsedMs = 0; elapsedMs < lookaheadMs; elapsedMs += BOUNCE_LOOKAHEAD_STEP_MS)
    {
        vec3_t next = {position[0] + playerState->velocity[0] * stepSeconds,
                       position[1] + playerState->velocity[1] * stepSeconds,
                       position[2] + (verticalSpeed - 0.5f * gravity * stepSeconds) * stepSeconds};
        trace_t hit;
        G_TraceCapsule(&hit, position, PLAYER_MINS, PLAYER_MAXS, next, playerState->clientNum,
                       PLAYER_MOVEMENT_CONTENTS);
        if (hit.startsolid || hit.allsolid)
        {
            return false;
        }
        if (hit.fraction < 1.0f)
        {
            bool isBounceFace = hit.normal[2] >= BOUNCE_FACE_MIN_NORMAL_Z &&
                                hit.normal[2] < WALKABLE_MIN_NORMAL_Z;
            if (!isBounceFace)
            {
                return false;
            }
            float hitSeconds = hit.fraction * stepSeconds;
            *bounceCommandTime = playerState->commandTime + elapsedMs + int(hitSeconds * 1000.0f);
            *bounceVerticalSpeed = -(verticalSpeed - gravity * hitSeconds) * BOUNCE_RETURNED_VERTICAL_SHARE;
            return true;
        }
        position[0] = next[0];
        position[1] = next[1];
        position[2] = next[2];
        verticalSpeed -= gravity * stepSeconds;
    }
    return false;
}

// True from the client's switch lead before a bounce whose rise keeps 333
// (opencj_autoFpsBounceRiseHolds333), so 333 takes effect at the bounce
// instead of a ping after it. Looks ahead while falling, at most once per
// BOUNCE_LOOKAHEAD_INTERVAL_MS; forgets the expectation on landing, when rising
// (the bounce happened, and its rise takes over) or EXPECTED_BOUNCE_WAIT_MS
// after the predicted bounce.
static bool expectsBounceSoon(AutoFpsClient &state, const playerState_t *playerState)
{
    bool isFalling = playerState->groundEntityNum == GROUND_ENTITY_NONE && playerState->velocity[2] < 0;
    if (!isFalling)
    {
        state.hasBounceLookahead = false;
        state.hasExpectedBounce = false;
        return false;
    }
    int leadMs = clientSwitchLeadMs(playerState->clientNum);
    long long sinceLookaheadMs =
        static_cast<long long>(playerState->commandTime) - state.bounceLookaheadCommandTime;
    bool looksAgain = !state.hasBounceLookahead || sinceLookaheadMs < 0 ||
                      sinceLookaheadMs >= BOUNCE_LOOKAHEAD_INTERVAL_MS;
    if (looksAgain)
    {
        state.hasBounceLookahead = true;
        state.bounceLookaheadCommandTime = playerState->commandTime;
        int bounceCommandTime = 0;
        float bounceVerticalSpeed = 0;
        bool found = findBounceAhead(playerState, leadMs + BOUNCE_LOOKAHEAD_STEP_MS,
                                     &bounceCommandTime, &bounceVerticalSpeed);
        // A later look-ahead may miss a bounce an earlier one found (a step
        // ending exactly on the face): the found one stays until it expires.
        if (found && opencj_autoFpsBounceRiseHolds333(bounceVerticalSpeed))
        {
            state.hasExpectedBounce = true;
            state.expectedBounceCommandTime = bounceCommandTime;
        }
    }
    if (!state.hasExpectedBounce)
    {
        return false;
    }
    int untilBounceMs = state.expectedBounceCommandTime - playerState->commandTime;
    if (untilBounceMs < -EXPECTED_BOUNCE_WAIT_MS)
    {
        state.hasExpectedBounce = false;
        return false;
    }
    return untilBounceMs <= leadMs;
}

// Observe one movement result, update push tracking, and send only changed choices.
extern "C" void opencj_autoFpsObserve(const playerState_t *playerState,
                                      const usercmd_t *movementCommand)
{
    if (!playerState || !movementCommand || !isValidClientNum(playerState->clientNum))
    {
        return;
    }
    AutoFpsClient &state = autoFpsClients[playerState->clientNum];
    if (!state.enabled)
    {
        return;
    }

    bool hadPreviousEnd = state.hasPreviousEnd;
    float previousEndVerticalSpeed = state.previousEndVerticalSpeed;
    state.hasPreviousEnd = true;
    state.previousEndVerticalSpeed = playerState->velocity[2];
    if (playerState->pm_type != PM_TYPE_NORMAL)
    {
        opencj_autoFpsResetController(&state.controller);
        state.hasPreviousEnd = false;
        state.hasRPGFired = false;
        state.hasUnexplainedGain = false;
        return;
    }

    observeAutoFpsGain(state, playerState, hadPreviousEnd, previousEndVerticalSpeed);
    AutoFpsSteering steering = AUTO_FPS_STEERING_VIEW;
    if (opencj_autoStrafeIsEnabled(playerState->clientNum))
    {
        steering = AUTO_FPS_STEERING_AUTOSTRAFE;
    }
    state.controller.wallTurnHolds333 =
        opencj_autoStrafeHoldsHeight(playerState->clientNum, playerState);
    state.controller.pushExpected = expectsPushSoon(state, playerState);
    state.controller.bounceExpected = expectsBounceSoon(state, playerState);
    const int frameRate = opencj_autoFpsUpdateController(
        &state.controller, playerState, movementCommand,
        clientSwitchLeadMs(playerState->clientNum), steering, state.rates);
    if (frameRate == state.sentFrameRate)
    {
        return;
    }
    if (sendClientFrameRate(playerState->clientNum, frameRate))
    {
        state.sentFrameRate = frameRate;
    }
}

extern "C" void opencj_autoFpsExpectPush(int clientNum, int shotCommandTime)
{
    if (!isValidClientNum(clientNum) || !autoFpsClients[clientNum].enabled)
    {
        return;
    }
    AutoFpsClient &state = autoFpsClients[clientNum];
    state.hasExpectedPush = true;
    state.expectedPushCommandTime = shotCommandTime;
}

extern "C" void Gsc_AutoFps_NotifyRPGFired(int clientNum)
{
    if (!isValidClientNum(clientNum))
    {
        stackPushBool(qfalse);
        return;
    }
    AutoFpsClient &state = autoFpsClients[clientNum];
    state.hasRPGFired = true;
    state.lastRPGFiredTime = svs.time;

    // The push may already have been observed in this or a recent command.
    bool gainJustBefore = state.hasUnexplainedGain &&
                          opencj_autoFpsIsWithinRPGWindow(state.lastUnexplainedGainTime, svs.time);
    if (state.enabled && gainJustBefore)
    {
        startPushRise(state);
    }
    stackPushBool(qtrue);
}

extern "C" void Gsc_AutoFps_SetEnabled(int clientNum)
{
    int enabled = 0;
    if (!stackGetParams("i", &enabled))
    {
        stackError("setAutoFPSEnabled(enabled) argument is undefined or has a wrong type");
        stackPushUndefined();
        return;
    }
    if (!isValidClientNum(clientNum))
    {
        stackPushBool(qfalse);
        return;
    }

    AutoFpsClient &state = autoFpsClients[clientNum];
    state.enabled = enabled != 0;
    // Re-enabling must send again even if the value is unchanged: the player or
    // other scripts may have changed com_maxfps in between.
    state.sentFrameRate = AUTO_FPS_NONE;
    opencj_autoFpsResetController(&state.controller);
    state.hasPreviousEnd = false;
    state.hasRPGFired = false;
    state.hasUnexplainedGain = false;
    stackPushBool(qtrue);
}

extern "C" void Gsc_AutoFps_SetHaxRates(int clientNum)
{
    int enabled = 0;
    if (!stackGetParams("i", &enabled))
    {
        stackError("setAutoFPSHaxRates(enabled) argument is undefined or has a wrong type");
        stackPushUndefined();
        return;
    }
    if (!isValidClientNum(clientNum))
    {
        stackPushBool(qfalse);
        return;
    }
    AutoFpsRates rates = AUTO_FPS_RATES_STANDARD;
    if (enabled)
    {
        rates = AUTO_FPS_RATES_WITH_200;
    }
    autoFpsClients[clientNum].rates = rates;
    stackPushBool(qtrue);
}

extern "C" void Gsc_AutoFps_GetCurrent(int clientNum)
{
    if (!isValidClientNum(clientNum) || !autoFpsClients[clientNum].enabled)
    {
        stackPushInt(AUTO_FPS_NONE);
        return;
    }
    stackPushInt(autoFpsClients[clientNum].sentFrameRate);
}

#endif
