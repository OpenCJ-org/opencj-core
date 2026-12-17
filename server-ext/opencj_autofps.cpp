// The Auto FPS assist compares the engine's rounded air acceleration over 48 ms.
// Before that comparison it advances the observed state through bounded delivery
// time using recent mouse turning and the observed frame rate. Weak returns to 333
// within one strafe must persist briefly. When every cap pushes along the same
// axis, a stronger 333 push can follow a braking turn before scalar speed rises.
// Leaving 333 is immediate when a lower cap supplies the better speed. The rise
// after an RPG push stays at 333 for height.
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

// Vertical speed lost per second at 333 FPS after per-frame rounding (2 per 3 ms).
static const float EFFECTIVE_GRAVITY_AT_333 = 2000.0f / 3.0f;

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

// Ping above this is treated as this, so a bad connection cannot make an RPG
// push's rise end immediately after the push.
static const int MAX_SWITCH_LEAD_MS = 300;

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

// Applies the speed and RPG parts of the rule at the top of this file and updates
// *inPushRise. Pure apart from *inPushRise, so offline replays run the shipped rule.
extern "C" int opencj_autoFpsChooseFrameRate(bool *inPushRise, const playerState_t *playerState,
                                             const usercmd_t *movementCommand, int switchLeadMs)
{
    bool isStanding = playerState->groundEntityNum != GROUND_ENTITY_NONE;
    if (isStanding)
    {
        *inPushRise = false;
        return AUTO_FPS_333;
    }

    if (*inPushRise)
    {
        float verticalSpeed = playerState->velocity[2];
        float timeUntilPeakMs = verticalSpeed / EFFECTIVE_GRAVITY_AT_333 * 1000.0f;
        bool peakIsBeyondLead = verticalSpeed > 0 && timeUntilPeakMs > switchLeadMs;
        if (peakIsBeyondLead)
        {
            return AUTO_FPS_333;
        }
        *inPushRise = false;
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

// An RPG push starts a new rise: 333 for height until shortly before its peak.
static void startPushRise(AutoFpsClient &state)
{
    state.controller.inPushRise = true;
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
        bool freshPushRise = !hadHistory && controller.inPushRise;
        opencj_autoFpsResetController(&controller);
        controller.inPushRise = freshPushRise;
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

// The rise after an RPG push stays at 333 for height until the peak is closer
// than the switch lead (ping, at most MAX_SWITCH_LEAD_MS). An ordinary bounce
// adds no hold.
static int applyPushRise(AutoFpsController &controller, const playerState_t *observed,
                         int speedChoice, int switchLeadMs)
{
    if (!controller.inPushRise)
    {
        return speedChoice;
    }
    int peakLeadMs = switchLeadMs;
    if (peakLeadMs < 0)
    {
        peakLeadMs = 0;
    }
    if (peakLeadMs > MAX_SWITCH_LEAD_MS)
    {
        peakLeadMs = MAX_SWITCH_LEAD_MS;
    }
    float verticalSpeed = observed->velocity[2];
    float timeUntilPeakMs = verticalSpeed / EFFECTIVE_GRAVITY_AT_333 * 1000.0f;
    if (verticalSpeed > 0 && timeUntilPeakMs > peakLeadMs)
    {
        return AUTO_FPS_333;
    }
    controller.inPushRise = false;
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

    bool autoStrafeSteers =
        steering == AUTO_FPS_STEERING_AUTOSTRAFE &&
        opencj_autoStrafeSide(movementCommand->forwardmove, movementCommand->rightmove) !=
            AUTOSTRAFE_NONE;
    bool changedPhase = updateMovementHistory(*controller, playerState, movementCommand,
                                              !autoStrafeSteers, rates);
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
    frameRate = applyPushRise(*controller, playerState, frameRate, switchLeadMs);
    if (frameRate == AUTO_FPS_333)
    {
        controller->pending333 = false;
    }
    controller->lastChoice = frameRate;
    return frameRate;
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
