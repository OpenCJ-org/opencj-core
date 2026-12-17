// The strafe trainer: measures the range of good view angles in an air strafe
// for the HUD (huds/hudstrafetrainer.gsc). See opencj_strafetrainer.hpp.

#include "opencj_strafetrainer.hpp"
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

static const int NORMAL_MOVEMENT_TYPE = 0;
// PM_AirMove's acceleration factor.
static const float AIR_ACCELERATION = 1.0f;
// Longer simulation steps are the server splitting a late command, not a
// client frame; they are left out like the engine's other per-frame checks.
static const float MAX_MEASURED_FRAME_SECONDS = 0.05f;
// Below this horizontal speed the velocity has no direction to strafe around.
static const float MIN_STRAFE_SPEED = 1.0f;

// The HUD moves once per 50 ms server frame, so measuring more often is wasted.
static const int STRAFE_TRAINER_INTERVAL_MS = 50;
// How long each angle is held: a whole number of 3, 4, 6 and 8 ms frames, the
// horizon the FPS wheel's zones use. Single frames mislead, because a frame's
// rounding can favour an angle the next frames do not.
static const int STRAFE_TRAINER_HORIZON_MS = 48;
// Angles tried, from the velocity towards the strafe side. Past 150 degrees
// the wish direction points backwards and every angle loses speed.
static constexpr float OFFSET_STEP_DEGREES = 0.5f;
static constexpr float MAX_OFFSET_DEGREES = 150.0f;
static constexpr int OFFSET_COUNT = int(MAX_OFFSET_DEGREES / OFFSET_STEP_DEGREES) + 1;
// Good: at least this share of the most any angle gains. Inside the range the
// engine's gain is flat in most strafes (every angle adds the same rounded
// steps); the share keeps the uneven 125 FPS ranges together.
static const float STRAFE_TRAINER_GOOD_GAIN_SHARE = 0.9f;
// Below this gain no angle helps at this FPS (for example 333 FPS turning
// close to the next world axis); the trainer shows nothing then.
static const float STRAFE_TRAINER_MIN_GAIN_UPS_PER_SECOND = 10.0f;
// The range is moved on by the velocity's turn until the client shows it.
// Measured turns stay under about 60 degrees per second at 333 FPS; faster
// changes are a wall or a strafe switch, which the lead must not amplify.
static const float MAX_LEAD_TURN_DEGREES_PER_SECOND = 90.0f;
static const float MAX_LEAD_SECONDS = 0.3f;
// A turn rate from evaluations further apart than this is out of date.
static const int MAX_TURN_RATE_GAP_MS = 200;

static const float DEGREES_PER_RADIAN = float(180.0 / M_PI);

/**************************************************************************
 * State                                                                  *
 **************************************************************************/

struct StrafeTrainerClient
{
    bool enabled;
    bool hasRange;
    int measuredCommandTime;
    int newestAirCommandTime;
    int side;
    float velocityYawDegrees;
    // Wish direction minus view yaw for the keys held when measured.
    float wishFromViewDegrees;
    float nearOffsetDegrees;
    float farOffsetDegrees;
    bool hasTurnRate;
    float turnDegreesPerSecond;
};

static StrafeTrainerClient strafeTrainerClients[MAX_CLIENTS];

static bool isValidClientNum(int clientNum)
{
    return clientNum >= 0 && clientNum < MAX_CLIENTS;
}

static float wrapDegrees(float angleDegrees)
{
    return remainderf(angleDegrees, 360.0f);
}

/**************************************************************************
 * Measurement                                                            *
 **************************************************************************/

extern "C" float opencj_strafeTrainerHeldGain(playerState_t *playerState,
                                            const pml_t *movementFrame, float wishSpeed,
                                            int side, float offsetDegrees, int frameCount)
{
    float startVelocity[3] = {playerState->velocity[0], playerState->velocity[1],
                              playerState->velocity[2]};
    float startSpeed = hypotf(startVelocity[0], startVelocity[1]);
    for (int frame = 0; frame < frameCount; ++frame)
    {
        float velocityYaw = atan2f(playerState->velocity[1], playerState->velocity[0]);
        float wishYaw = velocityYaw + side * offsetDegrees / DEGREES_PER_RADIAN;
        float wishDirection[3] = {cosf(wishYaw), sinf(wishYaw), 0};
        OpenCJ_PM_Accelerate(playerState, movementFrame, wishDirection, wishSpeed,
                             AIR_ACCELERATION);
        // The engine rounds every component at the end of each command;
        // the vertical one does not take part in air acceleration.
        Sys_SnapVector(playerState->velocity);
        playerState->velocity[2] = startVelocity[2];
    }
    float endSpeed = hypotf(playerState->velocity[0], playerState->velocity[1]);
    playerState->velocity[0] = startVelocity[0];
    playerState->velocity[1] = startVelocity[1];
    playerState->velocity[2] = startVelocity[2];
    return endSpeed - startSpeed;
}

extern "C" bool opencj_strafeTrainerGoodOffsets(playerState_t *playerState,
                                              const pml_t *movementFrame, float wishSpeed,
                                              int side, float *nearOffsetDegrees,
                                              float *farOffsetDegrees)
{
    if (!playerState || !movementFrame || !nearOffsetDegrees || !farOffsetDegrees)
    {
        return false;
    }
    if (side != STRAFE_TRAINER_LEFT && side != STRAFE_TRAINER_RIGHT)
    {
        return false;
    }
    const float frameSeconds = movementFrame->frametime;
    const float horizontalSpeed = hypotf(playerState->velocity[0], playerState->velocity[1]);
    const bool usableInput = frameSeconds > 0 && frameSeconds <= MAX_MEASURED_FRAME_SECONDS &&
                             isfinite(horizontalSpeed) && horizontalSpeed >= MIN_STRAFE_SPEED &&
                             isfinite(wishSpeed) && wishSpeed > 0;
    if (!usableInput)
    {
        return false;
    }
    int frameCount = int(lroundf(STRAFE_TRAINER_HORIZON_MS / (1000.0f * frameSeconds)));
    if (frameCount < 1)
    {
        frameCount = 1;
    }

    float gains[OFFSET_COUNT];
    int bestIndex = 0;
    for (int index = 0; index < OFFSET_COUNT; ++index)
    {
        gains[index] = opencj_strafeTrainerHeldGain(playerState, movementFrame, wishSpeed, side,
                                                  index * OFFSET_STEP_DEGREES, frameCount);
        // Strictly greater keeps the first best angle, nearest the velocity.
        if (gains[index] > gains[bestIndex])
        {
            bestIndex = index;
        }
    }
    const float bestGain = gains[bestIndex];
    const float minGain = STRAFE_TRAINER_MIN_GAIN_UPS_PER_SECOND * frameCount * frameSeconds;
    if (!(bestGain >= minGain))
    {
        return false;
    }
    const float goodGain = STRAFE_TRAINER_GOOD_GAIN_SHARE * bestGain;
    int nearIndex = bestIndex;
    while (nearIndex > 0 && gains[nearIndex - 1] >= goodGain)
    {
        --nearIndex;
    }
    int farIndex = bestIndex;
    while (farIndex + 1 < OFFSET_COUNT && gains[farIndex + 1] >= goodGain)
    {
        ++farIndex;
    }
    *nearOffsetDegrees = nearIndex * OFFSET_STEP_DEGREES;
    *farOffsetDegrees = farIndex * OFFSET_STEP_DEGREES;
    return true;
}

// The keys' side: A (rightmove < 0) turns left, D turns right, whatever W or S.
static int sideFromRightMove(int rightMove)
{
    if (rightMove < 0)
    {
        return STRAFE_TRAINER_LEFT;
    }
    if (rightMove > 0)
    {
        return STRAFE_TRAINER_RIGHT;
    }
    return STRAFE_TRAINER_NONE;
}

// Notes the velocity's turn since the last measurement of the same side, for
// the lead. A side switch or a long gap leaves no rate.
static void updateTurnRate(StrafeTrainerClient &client, int side, float velocityYawDegrees,
                           int commandTime)
{
    const int gapMs = commandTime - client.measuredCommandTime;
    const bool comparable = client.hasRange && client.side == side && gapMs > 0 &&
                            gapMs <= MAX_TURN_RATE_GAP_MS;
    client.hasTurnRate = false;
    if (!comparable)
    {
        return;
    }
    float turnDegrees = wrapDegrees(velocityYawDegrees - client.velocityYawDegrees);
    float rate = 1000.0f * turnDegrees / gapMs;
    if (fabsf(rate) > MAX_LEAD_TURN_DEGREES_PER_SECOND)
    {
        return;
    }
    client.hasTurnRate = true;
    client.turnDegreesPerSecond = rate;
}

extern "C" void opencj_strafeTrainerBeforeAirAccelerate(pmove_t *movementContext,
                                                      pml_t *movementFrame,
                                                      const float *wishDirection,
                                                      float wishSpeed)
{
    if (!movementContext || !movementContext->ps || !movementFrame || !wishDirection)
    {
        return;
    }
    playerState_t *playerState = movementContext->ps;
    const int clientNum = playerState->clientNum;
    if (!isValidClientNum(clientNum) || !strafeTrainerClients[clientNum].enabled)
    {
        return;
    }
    StrafeTrainerClient &client = strafeTrainerClients[clientNum];
    const int commandTime = movementContext->cmd.serverTime;
    const bool freeFlight = playerState->pm_type == NORMAL_MOVEMENT_TYPE &&
                            playerState->groundEntityNum == ENTITYNUM_NONE &&
                            !movementFrame->groundPlane && !movementFrame->walking;
    if (!freeFlight)
    {
        client.hasRange = false;
        return;
    }
    client.newestAirCommandTime = commandTime;
    const int side = sideFromRightMove(movementContext->cmd.rightmove);
    const bool sideChanged = side != client.side;
    const bool due = commandTime - client.measuredCommandTime >= STRAFE_TRAINER_INTERVAL_MS;
    if (!client.hasRange || sideChanged || due)
    {
        float nearOffset = 0;
        float farOffset = 0;
        bool measured = opencj_strafeTrainerGoodOffsets(playerState, movementFrame, wishSpeed,
                                                      side, &nearOffset, &farOffset);
        if (!measured)
        {
            client.hasRange = false;
            client.side = side;
            client.measuredCommandTime = commandTime;
            return;
        }
        float velocityYaw =
            atan2f(playerState->velocity[1], playerState->velocity[0]) * DEGREES_PER_RADIAN;
        updateTurnRate(client, side, velocityYaw, commandTime);
        float wishYaw = atan2f(wishDirection[1], wishDirection[0]) * DEGREES_PER_RADIAN;
        client.hasRange = true;
        client.side = side;
        client.measuredCommandTime = commandTime;
        client.velocityYawDegrees = velocityYaw;
        client.wishFromViewDegrees = wrapDegrees(wishYaw - playerState->viewangles[1]);
        client.nearOffsetDegrees = nearOffset;
        client.farOffsetDegrees = farOffset;
    }
}

/**************************************************************************
 * Client lifecycle and script interface                                  *
 **************************************************************************/

extern "C" void opencj_strafeTrainerInitClient(int clientNum)
{
    if (isValidClientNum(clientNum))
    {
        memset(&strafeTrainerClients[clientNum], 0, sizeof(strafeTrainerClients[clientNum]));
    }
}

extern "C" void opencj_strafeTrainerResetClient(int clientNum)
{
    if (isValidClientNum(clientNum))
    {
        strafeTrainerClients[clientNum].hasRange = false;
        strafeTrainerClients[clientNum].hasTurnRate = false;
    }
}

extern "C" void opencj_strafeTrainerSetEnabled(int clientNum, bool enabled)
{
    if (isValidClientNum(clientNum))
    {
        opencj_strafeTrainerInitClient(clientNum);
        strafeTrainerClients[clientNum].enabled = enabled;
    }
}

extern "C" bool opencj_strafeTrainerGetRange(int clientNum, int leadMs, float *nearYawDegrees,
                                           float *farYawDegrees, int *side)
{
    if (!isValidClientNum(clientNum) || !nearYawDegrees || !farYawDegrees || !side ||
        !strafeTrainerClients[clientNum].hasRange)
    {
        return false;
    }
    const StrafeTrainerClient &client = strafeTrainerClients[clientNum];
    const int ageMs = client.newestAirCommandTime - client.measuredCommandTime;
    float leadSeconds = (leadMs + ageMs) / 1000.0f;
    leadSeconds = fmaxf(0.0f, fminf(MAX_LEAD_SECONDS, leadSeconds));
    float velocityYaw = client.velocityYawDegrees;
    if (client.hasTurnRate)
    {
        velocityYaw += client.turnDegreesPerSecond * leadSeconds;
    }
    // The views that put the held keys' wish direction on each edge.
    const float viewFromVelocity = velocityYaw - client.wishFromViewDegrees;
    *nearYawDegrees = wrapDegrees(viewFromVelocity + client.side * client.nearOffsetDegrees);
    *farYawDegrees = wrapDegrees(viewFromVelocity + client.side * client.farOffsetDegrees);
    *side = client.side;
    return true;
}

extern "C" void Gsc_StrafeTrainer_SetEnabled(int clientNum)
{
    int enabled = 0;
    if (!stackGetParams("i", &enabled))
    {
        stackError("setStrafeTrainerEnabled(enabled) argument is undefined or has a wrong type");
        stackPushUndefined();
        return;
    }
    if (!isValidClientNum(clientNum))
    {
        stackPushBool(qfalse);
        return;
    }
    opencj_strafeTrainerSetEnabled(clientNum, enabled != 0);
    stackPushBool(qtrue);
}

extern "C" void Gsc_StrafeTrainer_GetRange(int clientNum)
{
    int leadMs = 0;
    if (!stackGetParams("i", &leadMs))
    {
        stackError("getStrafeTrainerRange(leadMs) argument is undefined or has a wrong type");
        stackPushUndefined();
        return;
    }
    float nearYaw = 0;
    float farYaw = 0;
    int side = STRAFE_TRAINER_NONE;
    if (!opencj_strafeTrainerGetRange(clientNum, leadMs, &nearYaw, &farYaw, &side))
    {
        stackPushUndefined();
        return;
    }
    stackMakeArray();
    stackPushFloat(nearYaw);
    stackPushArrayNext();
    stackPushFloat(farYaw);
    stackPushArrayNext();
    stackPushInt(side);
    stackPushArrayNext();
}

#endif
