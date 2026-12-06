// Tutorial AutoFPS compares the engine's rounded air acceleration over 48 ms.
// Before that comparison it advances the observed state through bounded delivery
// time using recent mouse turning and the observed frame rate. Checkpoint height
// can override speed only when 333 supplies needed clearance. Weak returns to 333
// within one strafe must persist briefly. When every cap pushes along the same
// axis, a stronger 333 push can follow a braking turn before scalar speed rises.
// Leaving 333 is immediate when a lower cap supplies the better speed/direction.
// An ordinary jump's opening strafe leaves 333 at its predicted apex, with
// earlier speed exits retained. RPG pushes and necessary height are exceptions.
// With a target, candidates compare their speed toward it and the ground they
// cover before falling to its height, so 333's longer flight counts.
//
// This is free-flight prediction, not a collision or bounce-contact planner.
// Unknown targets retain the conservative RPG rise rule. Network delay, changing
// future inputs and contact geometry still limit a server-selected com_maxfps.

#include "opencj_autofps.hpp"
#ifdef COD4

#include "opencj_autostrafe.hpp"
#include "opencj_strafe_logic.hpp"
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
    AUTO_FPS_250 = 250,
    AUTO_FPS_333 = 333,
};

// Engine value for "standing on nothing".
static const int GROUND_ENTITY_NONE = 1023;
static const int PM_TYPE_NORMAL = 0;
static const int PM_FLAG_JUMPING = 0x4000;

// A two-degree retreat from the opening strafe's established turn filters
// mouse jitter before reopening 333.
static const float OPENING_TURN_REVERSAL_RADIANS = float(M_PI / 90.0);

// Vertical speed lost per second at 333 FPS after per-frame rounding (2 per 3 ms),
// and at 250/125 FPS (3 per 4 ms, 6 per 8 ms).
static const float EFFECTIVE_GRAVITY_AT_333 = 2000.0f / 3.0f;
static const float EFFECTIVE_GRAVITY_AT_250 = 750.0f;

// The height check needs the player to be on the way to the checkpoint: closer
// than this, they are already over it; slower than this towards it, the arrival
// time is meaningless.
static const float TARGET_REACHED_DISTANCE_UNITS = 32.0f;
static const float MIN_APPROACH_SPEED = 50.0f;

// Free-flight arrival uses a continuous gravity approximation. Two units cover
// its small frame-integration error without demanding an extra jump's height.
static const float ARRIVAL_MARGIN_UNITS = 2.0f;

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

// Ping above this is treated as this, so a bad connection cannot make the
// first rise end immediately after takeoff.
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
    // Position of the player's next checkpoint, set by script; see opencj_autoFpsNeedsHeight.
    bool hasTarget;
    float target[3];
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
    for (int elapsedMs = 0; elapsedMs < SPEED_COMPARISON_HORIZON_MS; elapsedMs += frame.msec)
    {
        float velocityYawRadians = atan2f(candidate.velocity[1], candidate.velocity[0]);
        float frameYawRadians = yawRadians + velocityYawRadians - startVelocityYawRadians;
        if (measuredTurnRate)
        {
            frameYawRadians = yawRadians + *measuredTurnRate * (elapsedMs + frame.msec);
        }
        accelerateAirFrame(candidate, frame, frameYawRadians, forwardMove, rightMove, wishSpeed,
                           steering);
        Sys_SnapVector(candidate.velocity);
    }
    if (velocityChange)
    {
        velocityChange[0] = candidate.velocity[0] - playerState->velocity[0];
        velocityChange[1] = candidate.velocity[1] - playerState->velocity[1];
    }
    return hypot(double(candidate.velocity[0]), double(candidate.velocity[1]));
}

// A stronger push along the same axis follows the player's steering even while
// it initially reduces speed. A speed-only score otherwise favors the weaker
// turn until the velocity has crossed the axis. Require identical push directions
// for every candidate; different directions remain a speed comparison.
static double sameAxisSteeringAdvantage(const float *changeAt333,
                                        const float *changeAt250, const float *changeAt125)
{
    for (int axis = 0; axis < 2; ++axis)
    {
        int otherAxis = 1 - axis;
        bool sameAxis = changeAt333[otherAxis] == 0 && changeAt250[otherAxis] == 0 &&
                        changeAt125[otherAxis] == 0;
        bool sameDirection = changeAt333[axis] * changeAt250[axis] >= 0 &&
                             changeAt333[axis] * changeAt125[axis] >= 0;
        if (!sameAxis || !sameDirection)
        {
            continue;
        }
        double lowerPush = fmax(fabs(changeAt250[axis]), fabs(changeAt125[axis]));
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
    double steeringAdvantageAt333;
    // Seconds until the player falls back to the target's height with 333 or
    // with 250 (and 125) over the horizon; 0 without a reachable target.
    double flightTimeAt333;
    double flightTimeAt250;
    // The compared speed before the horizon, to measure each candidate's gain.
    double initialCompared;
    // With a target ahead: each candidate's horizon velocity along the
    // horizontal direction to the target, which is what the choice compares.
    bool comparesTowardTarget;
    double towardTargetAt333;
    double towardTargetAt250;
    double towardTargetAt125;
    bool hasMovement;
};

// Seconds from playerState until it falls back to the target's height when it
// flies the comparison horizon under effectiveGravity and the rest under 250's,
// or a negative value when it never reaches that height.
static double flightTimeToTargetHeight(const playerState_t *playerState, const float *target,
                                       float effectiveGravity)
{
    double horizon = SPEED_COMPARISON_HORIZON_MS / 1000.0;
    double verticalSpeed = playerState->velocity[2] - effectiveGravity * horizon;
    double height = playerState->origin[2] + playerState->velocity[2] * horizon -
                    0.5 * effectiveGravity * horizon * horizon;
    double discriminant = verticalSpeed * verticalSpeed +
                          2.0 * EFFECTIVE_GRAVITY_AT_250 * (height - target[2]);
    if (discriminant < 0)
    {
        return -1;
    }
    double remaining = (verticalSpeed + sqrt(discriminant)) / EFFECTIVE_GRAVITY_AT_250;
    if (remaining < 0)
    {
        return -1;
    }
    return horizon + remaining;
}

// Horizontal acceleration a strafe can plausibly keep up (333 gains up to about
// 330 units/s per second), for the reachability bound below.
static const double MAX_STRAFE_ACCELERATION = 400.0;

// True when the player could reach the target horizontally before falling
// below its height, flying the longer 333 flight and gaining speed as fast as
// strafing can. Otherwise only a bounce or another surface gets there, and
// speed toward the target is the wrong goal: before the bounce into
// mp_mystic_v3's hard route it held 333 for 1.2 s, adding speed into the
// bounce face that the height cap discards, and left the bounce with 420
// units/s along the face where comparing plain speed left 550 (engine
// replay of demo tutorialmysticv3, 2026-12-06).
static bool canReachTargetInFlight(const playerState_t *playerState, const float *target,
                                   double flightTimeAt333)
{
    double distance = hypot(double(target[0] - playerState->origin[0]),
                            double(target[1] - playerState->origin[1]));
    if (distance < TARGET_REACHED_DISTANCE_UNITS)
    {
        return true;
    }
    double speed = hypot(double(playerState->velocity[0]), double(playerState->velocity[1]));
    double reach = speed * flightTimeAt333 +
                   0.5 * MAX_STRAFE_ACCELERATION * flightTimeAt333 * flightTimeAt333;
    return reach >= distance;
}

static SpeedComparison compareFrameRates(const playerState_t *playerState,
                                          const usercmd_t *movementCommand,
                                          AutoFpsSteering steering,
                                          const float *measuredTurnRate = NULL,
                                          const float *target = NULL)
{
    SpeedComparison comparison = {};
    if (target && playerState->groundEntityNum == GROUND_ENTITY_NONE)
    {
        comparison.flightTimeAt333 =
            fmax(0.0, flightTimeToTargetHeight(playerState, target, EFFECTIVE_GRAVITY_AT_333));
        comparison.flightTimeAt250 =
            fmax(0.0, flightTimeToTargetHeight(playerState, target, EFFECTIVE_GRAVITY_AT_250));
        if (!canReachTargetInFlight(playerState, target, comparison.flightTimeAt333))
        {
            target = NULL;
            comparison.flightTimeAt333 = 0;
            comparison.flightTimeAt250 = 0;
        }
    }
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
    comparison.initialCompared = comparison.initialSpeed;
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
    comparison.steeringAdvantageAt333 = sameAxisSteeringAdvantage(
        changeAt333, changeAt250, changeAt125);
    if (target)
    {
        double toTargetX = target[0] - playerState->origin[0];
        double toTargetY = target[1] - playerState->origin[1];
        double distance = hypot(toTargetX, toTargetY);
        if (distance >= TARGET_REACHED_DISTANCE_UNITS)
        {
            double directionX = toTargetX / distance;
            double directionY = toTargetY / distance;
            double toward = playerState->velocity[0] * directionX +
                            playerState->velocity[1] * directionY;
            comparison.comparesTowardTarget = true;
            comparison.initialCompared = toward;
            comparison.towardTargetAt333 =
                toward + changeAt333[0] * directionX + changeAt333[1] * directionY;
            comparison.towardTargetAt250 =
                toward + changeAt250[0] * directionX + changeAt250[1] * directionY;
            comparison.towardTargetAt125 =
                toward + changeAt125[0] * directionX + changeAt125[1] * directionY;
        }
    }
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
    return comparison.speedAt250;
}

// A candidate's speed after the horizon: toward the target when there is one
// farther away than TARGET_REACHED_DISTANCE_UNITS, otherwise its scalar speed.
static double baseComparedSpeed(const SpeedComparison &comparison, int frameRate)
{
    if (comparison.comparesTowardTarget)
    {
        if (frameRate == AUTO_FPS_333)
        {
            return comparison.towardTargetAt333;
        }
        if (frameRate == AUTO_FPS_125)
        {
            return comparison.towardTargetAt125;
        }
        return comparison.towardTargetAt250;
    }
    return horizonSpeed(comparison, frameRate);
}

// Ground covered until the fall back to the target's height, as a speed over
// 250's flight time: the horizon speed held for the flight plus the best
// candidate's gain kept up for it. 333's longer flight is worth the speed the
// player has by the end of it, not the speed now. Against solved bounce jumps
// (engine-exact search, mp_mystic_v3, 2026-12-04) the plain 48 ms comparison left
// 333 at strafe starts and in the rise after the bounce and missed by 82 units;
// with this comparison a search with AutoFPS choosing every rate landed.
static double distanceComparedSpeed(const SpeedComparison &comparison, int frameRate)
{
    double horizon = SPEED_COMPARISON_HORIZON_MS / 1000.0;
    double bestGain = fmax(baseComparedSpeed(comparison, AUTO_FPS_333),
                           fmax(baseComparedSpeed(comparison, AUTO_FPS_250),
                                baseComparedSpeed(comparison, AUTO_FPS_125))) -
                      comparison.initialCompared;
    double acceleration = fmax(0.0, bestGain / horizon);
    double flightTime = comparison.flightTimeAt250;
    if (frameRate == AUTO_FPS_333)
    {
        flightTime = comparison.flightTimeAt333;
    }
    double distance = baseComparedSpeed(comparison, frameRate) * flightTime +
                      0.5 * acceleration * flightTime * flightTime;
    return distance / comparison.flightTimeAt250;
}

// The value candidates are chosen by: the ground they cover while the target's
// height is still ahead in the flight, otherwise their horizon speed.
static double comparedSpeed(const SpeedComparison &comparison, int frameRate)
{
    if (comparison.flightTimeAt250 > 0 && comparison.flightTimeAt333 > 0)
    {
        return distanceComparedSpeed(comparison, frameRate);
    }
    return baseComparedSpeed(comparison, frameRate);
}

// Keep 250 as the neutral choice when no candidate gains a meaningful advantage.
static int fastestFrameRate(const SpeedComparison &comparison)
{
    int bestFrameRate = AUTO_FPS_250;
    double bestSpeed = comparedSpeed(comparison, AUTO_FPS_250);
    if (comparedSpeed(comparison, AUTO_FPS_333) > bestSpeed + MIN_SPEED_ADVANTAGE)
    {
        bestFrameRate = AUTO_FPS_333;
        bestSpeed = comparedSpeed(comparison, AUTO_FPS_333);
    }
    if (comparedSpeed(comparison, AUTO_FPS_125) > bestSpeed + MIN_SPEED_ADVANTAGE)
    {
        bestFrameRate = AUTO_FPS_125;
    }
    return bestFrameRate;
}

static int chooseSpeedFrameRate(const playerState_t *playerState, const usercmd_t *movementCommand)
{
    return fastestFrameRate(compareFrameRates(playerState, movementCommand,
                                              AUTO_FPS_STEERING_VIEW));
}

static float horizontalAcceleration(const playerState_t *playerState,
                                     const SpeedComparison &comparison, int frameRate)
{
    if (!comparison.hasMovement)
    {
        return 0;
    }
    double currentSpeed = hypot(double(playerState->velocity[0]), double(playerState->velocity[1]));
    double gain = horizonSpeed(comparison, frameRate) - currentSpeed;
    if (gain <= 0)
    {
        return 0;
    }
    return float(gain * 1000.0 / SPEED_COMPARISON_HORIZON_MS);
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

// Height of a player after secondsAhead of free flight under effectiveGravity.
static float heightAfter(const playerState_t *playerState, float secondsAhead,
                         float effectiveGravity)
{
    return playerState->origin[2] + playerState->velocity[2] * secondsAhead -
           0.5f * effectiveGravity * secondsAhead * secondsAhead;
}

// True when the airborne player is on the way to the target: not over it yet
// and moving towards it fast enough for an arrival time to mean something.
// Gives the horizontal distance and the speed towards it.
static bool isApproachingTarget(const playerState_t *playerState, const float *target,
                                float *horizontalDistance, float *speedTowardsTarget)
{
    if (playerState->groundEntityNum != GROUND_ENTITY_NONE)
    {
        return false;
    }
    float toTargetX = target[0] - playerState->origin[0];
    float toTargetY = target[1] - playerState->origin[1];
    *horizontalDistance = hypotf(toTargetX, toTargetY);
    if (*horizontalDistance < TARGET_REACHED_DISTANCE_UNITS)
    {
        return false;
    }
    *speedTowardsTarget =
        (playerState->velocity[0] * toTargetX + playerState->velocity[1] * toTargetY) /
        *horizontalDistance;
    return *speedTowardsTarget >= MIN_APPROACH_SPEED;
}

// Highest point of the current climb at 250/125 FPS; the current height when
// not climbing.
static float peakHeightAt250(const playerState_t *playerState)
{
    float verticalSpeed = playerState->velocity[2];
    if (verticalSpeed <= 0)
    {
        return playerState->origin[2];
    }
    return playerState->origin[2] + verticalSpeed * verticalSpeed / (2 * EFFECTIVE_GRAVITY_AT_250);
}

// Estimate arrival using each candidate's own horizontal gain. The path remains
// straight; this is a clearance check rather than a prediction of future steering.
static bool arrivalHeight(const playerState_t *playerState, const float *target,
                           float acceleration, float effectiveGravity, float *height)
{
    float horizontalDistance;
    float speedTowardsTarget;
    if (!isApproachingTarget(playerState, target, &horizontalDistance, &speedTowardsTarget))
    {
        return false;
    }
    float horizontalSpeed = hypotf(playerState->velocity[0], playerState->velocity[1]);
    float accelerationTowardsTarget = 0;
    if (acceleration > 0 && horizontalSpeed > 0)
    {
        accelerationTowardsTarget = acceleration * speedTowardsTarget / horizontalSpeed;
    }
    float secondsToArrival = horizontalDistance / speedTowardsTarget;
    if (accelerationTowardsTarget > 0)
    {
        float arrivalSpeed = sqrtf(speedTowardsTarget * speedTowardsTarget +
                                  2 * accelerationTowardsTarget * horizontalDistance);
        // This form avoids cancellation when the acceleration is very small.
        secondsToArrival = 2 * horizontalDistance / (arrivalSpeed + speedTowardsTarget);
    }
    *height = heightAfter(playerState, secondsToArrival, effectiveGravity);
    return true;
}

extern "C" bool opencj_autoFpsArrivesHighEnoughAt250(const playerState_t *playerState,
                                                     const float *target,
                                                     float acceleration)
{
    float height;
    return arrivalHeight(playerState, target, acceleration, EFFECTIVE_GRAVITY_AT_250, &height) &&
           height >= target[2] + ARRIVAL_MARGIN_UNITS;
}

static bool candidateNeedsHeight(const playerState_t *playerState, const float *target,
                                  float candidateAcceleration, float accelerationAt333)
{
    float candidateHeight;
    float heightAt333;
    if (!arrivalHeight(playerState, target, candidateAcceleration,
                       EFFECTIVE_GRAVITY_AT_250, &candidateHeight) ||
        !arrivalHeight(playerState, target, accelerationAt333,
                       EFFECTIVE_GRAVITY_AT_333, &heightAt333))
    {
        return false;
    }
    if (candidateHeight >= target[2] + ARRIVAL_MARGIN_UNITS)
    {
        return false;
    }
    if (heightAt333 >= target[2] + ARRIVAL_MARGIN_UNITS)
    {
        return true;
    }

    // Early after a bounce the straight arrival estimate can miss the later speed
    // gain. Retain the necessary-height test, without adding a 48-unit margin:
    // a candidate whose peak already clears the target does not need this rescue.
    float verticalSpeed = playerState->velocity[2];
    if (verticalSpeed <= 0)
    {
        return false;
    }
    float peakAt333 = playerState->origin[2] +
                      verticalSpeed * verticalSpeed / (2 * EFFECTIVE_GRAVITY_AT_333);
    return peakHeightAt250(playerState) < target[2] && peakAt333 >= target[2];
}

extern "C" bool opencj_autoFpsNeedsHeight(const playerState_t *playerState, const float *target)
{
    return candidateNeedsHeight(playerState, target, 0, 0);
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
            "Tutorial auto-FPS: send a com_maxfps change with an extra snapshot right away "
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
// frame. Rounded neighbouring durations cover normal snapshot jitter.
static void observeFrameRate(AutoFpsController &controller, int frameMs)
{
    int observed = AUTO_FPS_NONE;
    if (frameMs == 2 || frameMs == 3)
    {
        observed = AUTO_FPS_333;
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
    controller.wasGrounded = playerState->groundEntityNum != GROUND_ENTITY_NONE;
    controller.lastJumpTime = playerState->jumpTime;
    controller.lastYawRadians = playerState->viewangles[1] * float(M_PI / 180.0);
    controller.lastForwardMove = movementCommand->forwardmove;
    controller.lastRightMove = movementCommand->rightmove;
    controller.lastVerticalSpeed = playerState->velocity[2];
}

// Observe the opening separately from noisy steering-history resets. Enabling
// control during a jump recovers its current arc from engine jump metadata,
// without a time-since-takeoff window. Walking off a ledge has no jump flag.
static void observeOpeningPhase(AutoFpsController &controller, const playerState_t *playerState,
                                  const usercmd_t *movementCommand, bool viewSteers)
{
    AutoFpsOpeningPhase &opening = controller.opening;
    bool hasJumpArc = (playerState->pm_flags & PM_FLAG_JUMPING) &&
                      playerState->jumpTime <= playerState->commandTime;
    bool observedTakeoff = controller.hasMovementHistory && controller.wasGrounded &&
                           playerState->jumpTime != controller.lastJumpTime &&
                           playerState->jumpTime >= controller.lastCommandTime;
    float yawRadians = playerState->viewangles[1] * float(M_PI / 180.0);
    int forwardDirection = CJ_InputSign(movementCommand->forwardmove);
    int rightDirection = CJ_InputSign(movementCommand->rightmove);
    if (hasJumpArc && (observedTakeoff || !controller.hasMovementHistory))
    {
        memset(&opening, 0, sizeof(opening));
        opening.active = true;
        opening.takeoffTime = playerState->jumpTime;
        opening.forwardDirection = forwardDirection;
        opening.rightDirection = rightDirection;
        opening.turnExtremeYawRadians = yawRadians;
        return;
    }
    if (!opening.active)
    {
        return;
    }

    bool oppositeKeys = opening.forwardDirection * forwardDirection < 0 ||
                        opening.rightDirection * rightDirection < 0;
    bool upwardGain = controller.hasMovementHistory && !controller.wasGrounded &&
                      opencj_autoFpsIsUpwardGain(controller.lastVerticalSpeed,
                                                playerState->velocity[2]);
    if (oppositeKeys || upwardGain || playerState->jumpTime != opening.takeoffTime)
    {
        opening.active = false;
        return;
    }
    // A neutral release and re-press keeps the last direction. Input magnitude
    // changes (for example 127 to 126) do not start a new strafe.
    if (forwardDirection)
    {
        opening.forwardDirection = forwardDirection;
    }
    if (rightDirection)
    {
        opening.rightDirection = rightDirection;
    }
    if (!viewSteers)
    {
        // Autostrafe turns this view; measure mouse reversals from where it
        // leaves the view, not across its turn.
        opening.turnDirection = 0;
        opening.turnExtremeYawRadians = yawRadians;
        return;
    }
    float turnFromExtreme = remainderf(yawRadians - opening.turnExtremeYawRadians,
                                       float(2 * M_PI));
    if (!isfinite(turnFromExtreme))
    {
        return;
    }
    if (!opening.turnDirection)
    {
        if (fabsf(turnFromExtreme) >= OPENING_TURN_REVERSAL_RADIANS)
        {
            opening.turnDirection = turnFromExtreme > 0 ? 1 : -1;
            opening.turnExtremeYawRadians = yawRadians;
        }
    }
    else if (turnFromExtreme * opening.turnDirection >= 0)
    {
        opening.turnExtremeYawRadians = yawRadians;
    }
    else if (fabsf(turnFromExtreme) >= OPENING_TURN_REVERSAL_RADIANS)
    {
        opening.active = false;
    }
}

// End the opening when upward motion will have ended at delivery. The caller
// predicts vertical speed using current gravity, observed frame duration and
// engine rounding; elapsed time since takeoff does not decide the transition.
// Apply explicit height exceptions afterwards without rearming this phase.
static int constrainOpeningChoice(AutoFpsOpeningPhase &opening, const SpeedComparison &comparison,
                                    int frameRate, float verticalSpeedAtDelivery)
{
    if (!opening.active)
    {
        return frameRate;
    }
    if (frameRate != AUTO_FPS_333 || verticalSpeedAtDelivery <= 0)
    {
        opening.blocked333 = true;
    }
    if (opening.blocked333 && frameRate == AUTO_FPS_333)
    {
        return comparedSpeed(comparison, AUTO_FPS_125) > comparedSpeed(comparison, AUTO_FPS_250) + MIN_SPEED_ADVANTAGE ?
               AUTO_FPS_125 : AUTO_FPS_250;
    }
    return frameRate;
}

// Returns true for a new phase, where old turn prediction and 333 confirmation
// cannot describe the player's new input. The supplied time is simulated time.
static bool updateMovementHistory(AutoFpsController &controller, const playerState_t *playerState,
                                   const usercmd_t *movementCommand, bool viewSteers)
{
    float yawRadians = playerState->viewangles[1] * float(M_PI / 180.0);
    long long elapsedMs = static_cast<long long>(playerState->commandTime) -
                          controller.lastCommandTime;
    bool hadHistory = controller.hasMovementHistory;
    bool discontinuousTime = hadHistory && (elapsedMs <= 0 || elapsedMs > MAX_PREDICTION_LEAD_MS);
    if (!hadHistory || discontinuousTime)
    {
        bool freshPushRise = !hadHistory && controller.inPushRise;
        AutoFpsOpeningPhase opening = controller.opening;
        bool preserveOpening = !hadHistory ||
                               (elapsedMs > 0 && playerState->jumpTime == opening.takeoffTime);
        opencj_autoFpsResetController(&controller);
        controller.inPushRise = freshPushRise;
        if (preserveOpening)
        {
            controller.opening = opening;
        }
        controller.observedFrameRate = AUTO_FPS_333;
        rememberMovement(controller, playerState, movementCommand);
        return true;
    }

    observeFrameRate(controller, int(elapsedMs));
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
    double advantage = comparedSpeed(comparison, best) - comparedSpeed(comparison, incumbent);
    // During a braking turn, stronger steering is a benefit even though scalar
    // speed drops. Ordinary weak speed gains still need their usual confirmation.
    if (best == AUTO_FPS_333 && comparison.speedAt333 < comparison.initialSpeed)
    {
        advantage = fmax(advantage, comparison.steeringAdvantageAt333);
    }
    bool lowerIncumbent = incumbent == AUTO_FPS_250 || incumbent == AUTO_FPS_125;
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

static bool targetAlreadyCleared(const playerState_t *playerState, const float *target)
{
    float distance = hypotf(target[0] - playerState->origin[0], target[1] - playerState->origin[1]);
    return distance < TARGET_REACHED_DISTANCE_UNITS &&
           playerState->origin[2] >= target[2] + ARRIVAL_MARGIN_UNITS;
}

// Apply height to the selected candidate, including its own speed gain. No-target
// RPG rises retain their existing peak protection; an ordinary bounce adds none.
static int applyHeightRequirement(AutoFpsController &controller, const playerState_t *observed,
                                  const playerState_t *predicted, const SpeedComparison &comparison,
                                  int speedChoice, int switchLeadMs, const float *target)
{
    int lowerCandidate = speedChoice;
    if (lowerCandidate == AUTO_FPS_333)
    {
        lowerCandidate = AUTO_FPS_250;
        if (comparedSpeed(comparison, AUTO_FPS_125) > comparedSpeed(comparison, AUTO_FPS_250) + MIN_SPEED_ADVANTAGE)
        {
            lowerCandidate = AUTO_FPS_125;
        }
    }
    float candidateAcceleration = horizontalAcceleration(predicted, comparison, lowerCandidate);
    bool heightEnough = target &&
        (targetAlreadyCleared(predicted, target) ||
         opencj_autoFpsArrivesHighEnoughAt250(predicted, target, candidateAcceleration));
    if (heightEnough)
    {
        controller.inPushRise = false;
    }
    if (controller.inPushRise)
    {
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
    }
    if (target && !heightEnough && speedChoice != AUTO_FPS_333 &&
        candidateNeedsHeight(predicted, target, candidateAcceleration,
                             horizontalAcceleration(predicted, comparison, AUTO_FPS_333)))
    {
        return AUTO_FPS_333;
    }
    return speedChoice;
}

extern "C" int opencj_autoFpsUpdateController(AutoFpsController *controller,
                                              const playerState_t *playerState,
                                              const usercmd_t *movementCommand,
                                              int switchLeadMs, const float *target,
                                              AutoFpsSteering steering)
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
    observeOpeningPhase(*controller, playerState, movementCommand, !autoStrafeSteers);
    bool changedPhase = updateMovementHistory(*controller, playerState, movementCommand,
                                              !autoStrafeSteers);
    playerState_t predicted = predictAtDelivery(*controller, playerState, movementCommand,
                                                switchLeadMs, steering);
    float turnRate = boundedTurnRate(*controller, SPEED_COMPARISON_HORIZON_MS);
    const float *measuredTurnRate = NULL;
    if (controller->turnHistoryMs >= TURN_RATE_WINDOW_MS)
    {
        measuredTurnRate = &turnRate;
    }
    SpeedComparison comparison = compareFrameRates(&predicted, movementCommand, steering,
                                                   measuredTurnRate, target);
    int frameRate = stableSpeedChoice(*controller, comparison, playerState->commandTime, changedPhase);
    frameRate = constrainOpeningChoice(controller->opening, comparison, frameRate,
                                       predicted.velocity[2]);
    frameRate = applyHeightRequirement(*controller, playerState, &predicted, comparison,
                                       frameRate, switchLeadMs, target);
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
    const float *target = NULL;
    if (state.hasTarget)
    {
        target = state.target;
    }
    AutoFpsSteering steering = AUTO_FPS_STEERING_VIEW;
    if (opencj_autoStrafeIsEnabled(playerState->clientNum))
    {
        steering = AUTO_FPS_STEERING_AUTOSTRAFE;
    }
    const int frameRate = opencj_autoFpsUpdateController(
        &state.controller, playerState, movementCommand,
        clientSwitchLeadMs(playerState->clientNum), target, steering);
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

extern "C" void Gsc_AutoFps_SetTarget(int clientNum)
{
    float target[3] = {0, 0, 0};
    if (!stackGetParams("fff", &target[0], &target[1], &target[2]))
    {
        stackError("setAutoFPSTarget(x, y, z) argument is undefined or has a wrong type");
        stackPushUndefined();
        return;
    }
    bool isFinite = isfinite(target[0]) && isfinite(target[1]) && isfinite(target[2]);
    if (!isValidClientNum(clientNum) || !isFinite)
    {
        stackPushBool(qfalse);
        return;
    }
    AutoFpsClient &state = autoFpsClients[clientNum];
    state.hasTarget = true;
    memcpy(state.target, target, sizeof(state.target));
    stackPushBool(qtrue);
}

extern "C" void Gsc_AutoFps_ClearTarget(int clientNum)
{
    if (!isValidClientNum(clientNum))
    {
        stackPushBool(qfalse);
        return;
    }
    autoFpsClients[clientNum].hasTarget = false;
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
