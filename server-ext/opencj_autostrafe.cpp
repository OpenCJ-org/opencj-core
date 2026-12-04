// Tutorial autostrafe: the server picks the air wish direction of W+A and W+D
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
// limit shortens the step. See the cj-movement-mechanics skill
// (references/strafing.md) for the mechanics.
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
// when the change arrives a ping later. The view then turns smoothly and the
// client's own prediction sees the same view as the server. Without it, the
// view is turned on the server through delta_angles, which reaches the client
// with each snapshot, so the client sees it in snapshot-sized steps.
// Following the target's smooth turn and limiting the correction rate keeps
// those steps small, including when the held side switches.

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

// Client turning. A reliable command leaves with the next snapshot, one server
// frame (50 ms at sv_fps 20) after the frame now being processed, and the
// client turns at it from some later command on. That delay starts at one
// server frame and is then learned from the commands.
static const int SERVER_FRAME_MS = 50;
static const float MIN_APPLY_DELAY_MS = -200.0f;
static const float MAX_APPLY_DELAY_MS = 1000.0f;
static const float APPLY_DELAY_LEARNING_SHARE = 0.25f;
// A rate change shows only when the two rates differ by this much over one
// command interval; angles in commands have a resolution of 0.0055 degrees.
static const float MIN_VISIBLE_RATE_CHANGE_DEGREES = 0.1f;
static const int MAX_OBSERVED_COMMAND_INTERVAL_MS = 20;
// The share of the interval at the new rate from which it counts as applied.
static const float APPLIED_SHARE = 0.3f;
// A rate not seen this long after it was due means the client does not turn.
static const int UNRESPONSIVE_AFTER_MS = 500;
// The remaining difference is turned away with this time constant on top of
// the target's own turn rate. The controller accounts for every rate still on
// its way, so the delay does not make it overshoot; 60 ms settles a side switch
// within about a quarter second of the new rate arriving without jerking the
// view.
static const float CLIENT_TURN_TIME_CONSTANT_SECONDS = 0.06f;
// A switch from W+A to W+D moves the target by 20-50 degrees; at most this
// rate takes about a tenth of a second for it.
static const float MAX_CLIENT_TURN_DEGREES_PER_SECOND = 400.0f;
// The target's turn rate is the smoothed change between commands; a faster
// change is a jump (another rounding range, a side switch or a wall), which
// the correction handles instead.
static const float MAX_TRACKED_TARGET_RATE_DEGREES_PER_SECOND = 150.0f;
static const float TARGET_RATE_SMOOTHING_MS = 50.0f;
// One rate per server frame at most, since each change waits for a snapshot,
// and none for differences too small to see.
static const int MIN_TURN_RATE_SEND_INTERVAL_MS = 50;
static const float MIN_TURN_RATE_CHANGE_DEGREES_PER_SECOND = 1.0f;

static const float DEGREES_PER_RADIAN = float(180.0 / M_PI);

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
    // The previous command's view target while autostrafe keeps turning the view.
    bool hasViewTarget;
    int viewTargetSide;
    float viewTargetYawDegrees;
    // Client turning (see opencj_autoStrafeSetClientTurn).
    bool clientTurns;
    AutoStrafeTurnController turnController;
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

    // Offsets from the velocity towards the held side: below noGainOffset the
    // engine adds nothing; from fullStepOffset on it adds the whole step.
    float noGainRatio = fminf(1.0f, wishSpeed / horizontalSpeed);
    float noGainOffset = acosf(noGainRatio);
    float fullStepRatio = fmaxf(-1.0f, fminf(1.0f, (wishSpeed - stepLength) / horizontalSpeed));
    float fullStepOffset = acosf(fullStepRatio);

    OffsetRange ranges[SHORTENED_STEP_SAMPLES + MAX_ROUNDING_BOUNDARIES + 2];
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
        if (onHeldSide &&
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
    if (!opencj_autoStrafeChooseWishDirection(playerState, movementFrame, wishSpeed, side,
                                              viewWishDirection, wishDirection,
                                              steeringDirection))
    {
        return false;
    }
    float velocityYawBefore = atan2f(playerState->velocity[1], playerState->velocity[0]);
    OpenCJ_PM_Accelerate(playerState, movementFrame, wishDirection, wishSpeed, AIR_ACCELERATION);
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
    return followedDegrees + correctionDegrees;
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
    return true;
}

static void steerClientTurn(AutoStrafeClient &state, int clientNum, bool hasTarget,
                            float targetYawDegrees, float viewYawDegrees, int commandTime)
{
    float rate = 0;
    bool send = opencj_autoStrafeUpdateTurnRate(&state.turnController, hasTarget, state.chosenSide,
                                                targetYawDegrees, viewYawDegrees, commandTime,
                                                svs.time, &rate);
    if (state.turnController.unresponsive)
    {
        // The client mod's menus did not take effect: turn the view here.
        state.clientTurns = false;
        return;
    }
    if (send && sendClientTurnRate(clientNum, rate))
    {
        opencj_autoStrafeMarkTurnRateSent(&state.turnController, rate, svs.time);
    }
}

static float expectedApplyTime(const AutoStrafeTurnController *controller, int index)
{
    return controller->sentSendTimes[index] + controller->applyDelayMs;
}

// The client's view turn from fromTime to toTime under the rates sent; a rate
// overdue at fromTime is taken to apply from then on.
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
}

// Reads the client's turn rate from the view change since its previous command.
// Once the first rate still on its way shows, it becomes the current one; a
// change seen partway through an interval dates it, which teaches the
// controller this client's apply delay.
static void observeClientTurn(AutoStrafeTurnController *controller, float viewYawDegrees,
                              int commandTime)
{
    bool hasInterval = controller->hasLastCommand && commandTime > controller->lastCommandTime;
    int intervalMs = commandTime - controller->lastCommandTime;
    float viewTurnDegrees = wrapDegrees(viewYawDegrees - controller->lastViewYawDegrees);
    controller->hasLastCommand = true;
    controller->lastCommandTime = commandTime;
    controller->lastViewYawDegrees = viewYawDegrees;
    if (controller->sentCount < 2)
    {
        return;
    }
    float expectedTime = expectedApplyTime(controller, 1);
    float oldRate = controller->sentRates[0];
    float newRate = controller->sentRates[1];
    bool visible = hasInterval && intervalMs <= MAX_OBSERVED_COMMAND_INTERVAL_MS &&
                   fabsf(newRate - oldRate) * intervalMs * 0.001f >= MIN_VISIBLE_RATE_CHANGE_DEGREES;
    if (!visible)
    {
        // The change cannot be seen in this interval; trust the expected time.
        if (commandTime >= expectedTime)
        {
            dropFirstRate(controller);
        }
        return;
    }
    float observedRate = viewTurnDegrees / (intervalMs * 0.001f);
    float newShare = (observedRate - oldRate) / (newRate - oldRate);
    if (newShare < APPLIED_SHARE)
    {
        if (commandTime - expectedTime > UNRESPONSIVE_AFTER_MS)
        {
            controller->unresponsive = true;
        }
        return;
    }
    float appliedTime = commandTime - fminf(1.0f, newShare) * intervalMs;
    float delayMs = appliedTime - controller->sentSendTimes[1];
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
    dropFirstRate(controller);
}

extern "C" void opencj_autoStrafeStartTurnRate(AutoStrafeTurnController *controller, float rate,
                                               int nowMs)
{
    memset(controller, 0, sizeof(*controller));
    controller->sentCount = 1;
    controller->sentSendTimes[0] = nowMs;
    controller->sentRates[0] = rate;
    controller->applyDelayMs = SERVER_FRAME_MS;
    controller->lastSendTime = nowMs;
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
            float elapsedMs = float(commandTime - controller->targetCommandTime);
            float targetRate = wrapDegrees(targetYawDegrees - controller->targetYawDegrees) /
                               (elapsedMs * 0.001f);
            if (fabsf(targetRate) <= MAX_TRACKED_TARGET_RATE_DEGREES_PER_SECOND)
            {
                float share = fminf(1.0f, elapsedMs / TARGET_RATE_SMOOTHING_MS);
                controller->targetRateDegreesPerSecond +=
                    (targetRate - controller->targetRateDegreesPerSecond) * share;
            }
        }
        else
        {
            controller->targetRateDegreesPerSecond = 0;
        }
        controller->hasTarget = true;
        controller->targetSide = side;
        controller->targetYawDegrees = targetYawDegrees;
        controller->targetCommandTime = commandTime;

        // Where view and target will be when a rate sent now takes effect.
        float arrivalTime = nowMs + controller->applyDelayMs;
        float leadMs = fmaxf(0.0f, arrivalTime - commandTime);
        float viewAtArrival = viewYawDegrees + sentTurnDegrees(controller, float(commandTime),
                                                               commandTime + leadMs);
        float targetAtArrival =
            targetYawDegrees + controller->targetRateDegreesPerSecond * leadMs * 0.001f;
        float remainingDegrees = wrapDegrees(targetAtArrival - viewAtArrival);
        desiredRate = controller->targetRateDegreesPerSecond +
                      remainingDegrees / CLIENT_TURN_TIME_CONSTANT_SECONDS;
        desiredRate = fmaxf(-MAX_CLIENT_TURN_DEGREES_PER_SECOND,
                            fminf(MAX_CLIENT_TURN_DEGREES_PER_SECOND, desiredRate));
    }
    else
    {
        controller->hasTarget = false;
        controller->targetRateDegreesPerSecond = 0;
    }
    // cl_yawspeed is sent with one decimal.
    desiredRate = roundf(desiredRate * 10.0f) * 0.1f;

    float change = fabsf(desiredRate - sentRate);
    bool stopping = desiredRate == 0 && sentRate != 0;
    if (change < MIN_TURN_RATE_CHANGE_DEGREES_PER_SECOND && !stopping)
    {
        return false;
    }
    if (nowMs - controller->lastSendTime < MIN_TURN_RATE_SEND_INTERVAL_MS)
    {
        return false;
    }
    *rateToSend = desiredRate;
    return true;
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
    ++controller->sentCount;
    controller->lastSendTime = nowMs;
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
    bool hasTarget = state.enabled && choseThisCommand && isfinite(playerState->viewangles[1]);
    if (state.enabled && state.clientTurns)
    {
        // The client turns its own view; delta_angles stays as it is.
        float targetYawDegrees = hasTarget ? viewTargetYawDegrees(state, playerState) : 0;
        steerClientTurn(state, playerState->clientNum, hasTarget, targetYawDegrees,
                        playerState->viewangles[1], movementCommand->serverTime);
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
    // A client's apply delay barely changes between jumps, so a delay learned
    // in an earlier jump is kept.
    float learnedDelayMs = state.turnController.applyDelayMs;
    int learnedSamples = state.turnController.applyDelaySamples;
    // The client mod's start menu sets cl_yawspeed to 0.
    opencj_autoStrafeStartTurnRate(&state.turnController, 0, svs.time);
    if (learnedSamples > 0)
    {
        state.turnController.applyDelayMs = learnedDelayMs;
        state.turnController.applyDelaySamples = learnedSamples;
    }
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

#endif
