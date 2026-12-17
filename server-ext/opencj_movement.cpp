#include "opencj_movement.hpp"
#ifdef COD4
#include "opencj_strafe_logic.hpp"
#include "opencj_autofps.hpp"
#include "opencj_autostrafe.hpp"
#include "opencj_bounce.hpp"
#include "opencj_jumpstats.hpp"
#include "opencj_strafetrainer.hpp"
static CJ_StrafeState strafeByClient[MAX_CLIENTS];
static bool correctionEnabledByClient[MAX_CLIENTS];
static unsigned correctionCountByClient[MAX_CLIENTS];
static float removedSpeedByClient[MAX_CLIENTS];
static unsigned limitedJumpCountByClient[MAX_CLIENTS];
// Whether W was held on the last command on the ground, whether the player was
// on the ground after the last command, and whether the current jump started
// without W (then the assists leave it alone until the landing).
static bool groundForwardByClient[MAX_CLIENTS];
static bool onGroundByClient[MAX_CLIENTS];
static bool jumpWithoutForwardByClient[MAX_CLIENTS];
// Match PM_AirMove's acceleration and reject unusually long simulation steps.
static constexpr int NORMAL_MOVEMENT_TYPE = 0;
static constexpr float AIR_ACCELERATION = 1.0f;
static constexpr float MAX_CORRECTION_FRAME_SECONDS = 0.05f;
static constexpr float MIN_REFERENCE_DIRECTION_LENGTH = 0.0001f;
// Removed horizontal speed (units per second) in one jump from which the limit
// counts as having changed that jump, so the player is told. A key overlap at a
// fullbeat switch removes about 0.05 to 0.2 per command at 333 FPS and up to
// 0.5 at 125 FPS. A real halfbeat phase at 320 to 500 u/s removes 0.2 to 0.9
// per command and passes this within a few commands. The limit itself still
// applies to any gain.
static constexpr float LIMITED_JUMP_MIN_REMOVED_SPEED = 0.5f;
// A single-key command is limited only when it accelerates like a strafe: at least
// this share of the most speed one air step can add at this speed and frame time.
// Holding A or D to steer towards a landing puts the key at a poor angle and gains far
// less, so the limit leaves it alone (owner's rule, 2026-12-15). A halfbeat played
// below this share gains less than half of what fullbeat gains, so it stays slower.
static constexpr float HALFBEAT_MIN_STRAFE_GAIN_SHARE = 0.5f;

extern "C" void OpenCJ_PM_Accelerate(playerState_t *playerState, const pml_t *movementFrame,
                                     const float *wishDirection, float wishSpeed,
                                     float acceleration);

extern "C" void opencj_resetMovement(int clientNum)
{
    if (clientNum < 0 || clientNum >= MAX_CLIENTS) {
        return;
    }
    CJ_ResetStrafe(strafeByClient[clientNum]);
    groundForwardByClient[clientNum] = false;
    onGroundByClient[clientNum] = false;
    jumpWithoutForwardByClient[clientNum] = false;
    opencj_autoStrafeResetView(clientNum);
    opencj_bounceResetClient(clientNum);
    opencj_strafeTrainerResetClient(clientNum);
}

// Start a new player session with correction disabled and empty statistics.
extern "C" void opencj_initMovement(int clientNum)
{
    if (clientNum < 0 || clientNum >= MAX_CLIENTS) {
        return;
    }
    opencj_resetMovement(clientNum);
    correctionEnabledByClient[clientNum] = false;
    opencj_autoFpsInitClient(clientNum);
    opencj_autoStrafeInitClient(clientNum);
    opencj_bounceInitClient(clientNum);
    opencj_jumpStatsInitClient(clientNum);
    opencj_strafeTrainerInitClient(clientNum);
    correctionCountByClient[clientNum] = 0;
    removedSpeedByClient[clientNum] = 0;
    limitedJumpCountByClient[clientNum] = 0;
}

// Autostrafe and AutoFPS assist only a jump that started with W held,
// on the last command on the ground or on the jump's own command: a player who
// jumps and only then presses movement keys keeps the engine's own movement and
// their own frame rate until the landing (user request, 2026-12-11).
static void updateJumpStart(int clientNum, const playerState_t *playerState,
                            const usercmd_t *command)
{
    const bool onGround = playerState->groundEntityNum != ENTITYNUM_NONE;
    const bool forward = command->forwardmove > 0;
    if (onGround) {
        groundForwardByClient[clientNum] = forward;
        jumpWithoutForwardByClient[clientNum] = false;
    } else if (onGroundByClient[clientNum]) {
        jumpWithoutForwardByClient[clientNum] = !groundForwardByClient[clientNum] && !forward;
    }
    onGroundByClient[clientNum] = onGround;
}

extern "C" bool opencj_jumpStartedWithoutForward(int clientNum)
{
    return clientNum >= 0 && clientNum < MAX_CLIENTS && jumpWithoutForwardByClient[clientNum];
}

extern "C" void opencj_observeMovement(playerState_t *playerState, const usercmd_t *command)
{
    if (!playerState || !command || playerState->clientNum < 0 ||
        playerState->clientNum >= MAX_CLIENTS) {
        return;
    }
    const int clientNum = playerState->clientNum;
    updateJumpStart(clientNum, playerState, command);
    // Runs after this command moved the player, so the state is current. The
    // autostrafe view turn applies to the commands that follow this one.
    opencj_autoStrafeTurnView(playerState, command);
    if (!jumpWithoutForwardByClient[clientNum]) {
        opencj_autoFpsObserve(playerState, command);
    }
    CJ_UpdateStrafe(strafeByClient[playerState->clientNum], command->forwardmove,
                    command->rightmove,
                    playerState->pm_type == NORMAL_MOVEMENT_TYPE &&
                        playerState->groundEntityNum == ENTITYNUM_NONE,
                    command->serverTime);
}

// Add speed the halfbeat limit removed to the player's totals and count the
// current jump once when its removed speed reaches LIMITED_JUMP_MIN_REMOVED_SPEED.
static void opencj_recordHalfbeatCorrection(int clientNum, float removedSpeed)
{
    ++correctionCountByClient[clientNum];
    removedSpeedByClient[clientNum] += removedSpeed;
    CJ_StrafeState &strafe = strafeByClient[clientNum];
    const bool jumpAlreadyLimited = strafe.removedSpeedThisFlight >= LIMITED_JUMP_MIN_REMOVED_SPEED;
    strafe.removedSpeedThisFlight += removedSpeed;
    if (!jumpAlreadyLimited && strafe.removedSpeedThisFlight >= LIMITED_JUMP_MIN_REMOVED_SPEED) {
        ++limitedJumpCountByClient[clientNum];
    }
}

// The most horizontal speed one air acceleration step could add at this speed, frame
// time and wish speed, for a wish direction on the same side as wishDirection. The
// engine adds min(acceleration x wish speed x frame time, wish speed - velocity . wish
// direction), so the best direction is the one whose velocity component just leaves
// room for the full step. Measured with the engine's own acceleration routine.
static float bestStrafeGain(const playerState_t *playerState, const pml_t *movementFrame,
                            const float *wishDirection, float wishSpeed)
{
    const float speed = hypotf(playerState->velocity[0], playerState->velocity[1]);
    const float fullStep = AIR_ACCELERATION * wishSpeed * movementFrame->frametime;
    if (speed < MIN_REFERENCE_DIRECTION_LENGTH) {
        playerState_t straightState = *playerState;
        OpenCJ_PM_Accelerate(&straightState, movementFrame, wishDirection, wishSpeed,
                             AIR_ACCELERATION);
        return hypotf(straightState.velocity[0], straightState.velocity[1]) - speed;
    }
    const float velocityX = playerState->velocity[0] / speed;
    const float velocityY = playerState->velocity[1] / speed;
    // Turn towards the side the player steers to; +1 turns counter-clockwise.
    const float steeringCross = velocityX * wishDirection[1] - velocityY * wishDirection[0];
    const float turnSide = steeringCross < 0 ? -1.0f : 1.0f;
    const float angleCosine = fminf(1.0f, fmaxf(-1.0f, (wishSpeed - fullStep) / speed));
    const float angleSine = turnSide * sqrtf(1.0f - angleCosine * angleCosine);
    const float bestDirection[3] = {velocityX * angleCosine - velocityY * angleSine,
                                    velocityY * angleCosine + velocityX * angleSine, 0};
    playerState_t bestState = *playerState;
    OpenCJ_PM_Accelerate(&bestState, movementFrame, bestDirection, wishSpeed, AIR_ACCELERATION);
    return hypotf(bestState.velocity[0], bestState.velocity[1]) - speed;
}

// Called only at the original PM_AirMove acceleration site, before collision/
// bounce resolution. The engine owns these pointers for the duration of the call.
// The reference uses the same engine function, player state, wish speed, view
// basis, frame duration and inertia settings; only W/S is added to A/D.
static void accelerateAirFrame(pmove_t *movementContext, pml_t *movementFrame,
                               const float *wishDirection, float wishSpeed)
{
    playerState_t *playerState = movementContext->ps;
    const int clientNum = playerState->clientNum;
    if (clientNum < 0 || clientNum >= MAX_CLIENTS) {
        OpenCJ_PM_Accelerate(playerState, movementFrame, wishDirection, wishSpeed,
                             AIR_ACCELERATION);
        return;
    }
    CJ_UpdateStrafe(strafeByClient[clientNum], movementContext->cmd.forwardmove,
                    movementContext->cmd.rightmove,
                    playerState->pm_type == NORMAL_MOVEMENT_TYPE &&
                        playerState->groundEntityNum == ENTITYNUM_NONE,
                    movementContext->cmd.serverTime);
    const int forward = strafeByClient[clientNum].halfbeatForward;
    const bool airborne = playerState->pm_type == NORMAL_MOVEMENT_TYPE &&
                          playerState->groundEntityNum == ENTITYNUM_NONE &&
                          !movementFrame->groundPlane && !movementFrame->walking;
    const bool boundedFrame =
        movementFrame->frametime > 0 && movementFrame->frametime <= MAX_CORRECTION_FRAME_SECONDS;
    // Autostrafe chooses the W+A and W+D wish direction in free flight.
    // The halfbeat cap below only concerns single-key phases, which it never takes.
    if (airborne && boundedFrame && !jumpWithoutForwardByClient[clientNum] &&
        opencj_autoStrafeAccelerate(movementContext, movementFrame, wishDirection, wishSpeed)) {
        return;
    }
    const bool singleKeyPhase =
        forward && movementContext->cmd.forwardmove == 0 && movementContext->cmd.rightmove != 0;
    const bool eligible =
        correctionEnabledByClient[clientNum] && airborne && boundedFrame && singleKeyPhase;
    if (!eligible) {
        OpenCJ_PM_Accelerate(playerState, movementFrame, wishDirection, wishSpeed,
                             AIR_ACCELERATION);
        return;
    }

    playerState_t referenceState = *playerState;
    float priorVelocity[3] = {playerState->velocity[0], playerState->velocity[1],
                              playerState->velocity[2]};
    float referenceDirection[3] = {
        forward * movementFrame->forward[0] +
            CJ_InputSign(movementContext->cmd.rightmove) * movementFrame->right[0],
        forward * movementFrame->forward[1] +
            CJ_InputSign(movementContext->cmd.rightmove) * movementFrame->right[1],
        0};
    const float referenceLength = hypotf(referenceDirection[0], referenceDirection[1]);
    const float bestGain = bestStrafeGain(playerState, movementFrame, wishDirection, wishSpeed);
    OpenCJ_PM_Accelerate(playerState, movementFrame, wishDirection, wishSpeed, AIR_ACCELERATION);
    if (referenceLength < MIN_REFERENCE_DIRECTION_LENGTH) {
        return;
    }
    const float actualGain = hypotf(playerState->velocity[0], playerState->velocity[1]) -
                             hypotf(priorVelocity[0], priorVelocity[1]);
    const bool steeringOnly =
        bestGain > 0 && actualGain < HALFBEAT_MIN_STRAFE_GAIN_SHARE * bestGain;
    if (steeringOnly) {
        return;
    }
    referenceDirection[0] /= referenceLength;
    referenceDirection[1] /= referenceLength;
    OpenCJ_PM_Accelerate(&referenceState, movementFrame, referenceDirection, wishSpeed,
                         AIR_ACCELERATION);
    float removedSpeed =
        CJ_CapHalfbeatGain(priorVelocity, referenceState.velocity, playerState->velocity);
    if (removedSpeed > 0) {
        opencj_recordHalfbeatCorrection(clientNum, removedSpeed);
    }
}

// PM_AirMove's acceleration site. Jump stats read the speed before and after
// and the strafe trainer measures from the speed before; neither changes the
// acceleration.
extern "C" void __attribute__((force_align_arg_pointer))
opencj_airAccelerate(pmove_t *movementContext, pml_t *movementFrame, const float *wishDirection,
                     float wishSpeed)
{
    opencj_jumpStatsBeforeAirAccelerate(movementContext, movementFrame, wishSpeed);
    opencj_strafeTrainerBeforeAirAccelerate(movementContext, movementFrame, wishDirection, wishSpeed);
    accelerateAirFrame(movementContext, movementFrame, wishDirection, wishSpeed);
    opencj_jumpStatsAfterAirAccelerate(movementContext);
}

extern "C" void opencj_setHalfbeatCorrection(int clientNum, bool enabled)
{
    if (clientNum < 0 || clientNum >= MAX_CLIENTS) {
        return;
    }
    if (correctionEnabledByClient[clientNum] != enabled) {
        opencj_resetMovement(clientNum);
    }
    correctionEnabledByClient[clientNum] = enabled;
}

extern "C" void Gsc_Movement_SetHalfbeatCorrection(int clientNum)
{
    if (clientNum < 0 || clientNum >= MAX_CLIENTS) {
        stackPushUndefined();
        return;
    }
    int enabled = 0;
    if (!stackGetParams("i", &enabled)) {
        stackError("setHalfbeatCorrection(enabled)");
        return;
    }
    opencj_setHalfbeatCorrection(clientNum, enabled != 0);
    stackPushBool(true);
}

extern "C" void Gsc_Movement_Reset(int clientNum)
{
    opencj_resetMovement(clientNum);
    opencj_invalidateMovementInput(clientNum);
    stackPushBool(true);
}

extern "C" bool opencj_getHalfbeatStats(int clientNum, opencj_halfbeatStats_t *stats)
{
    if (clientNum < 0 || clientNum >= MAX_CLIENTS || !stats) {
        return false;
    }
    stats->correctionCount = correctionCountByClient[clientNum];
    stats->removedSpeed = removedSpeedByClient[clientNum];
    stats->halfbeatForward = strafeByClient[clientNum].halfbeatForward;
    stats->limitedJumpCount = limitedJumpCountByClient[clientNum];
    return true;
}

// GSC result order: correction count, removed horizontal speed, forward
// counterpart, limited jump count.
extern "C" void Gsc_Movement_GetHalfbeatStats(int clientNum)
{
    opencj_halfbeatStats_t stats;
    if (!opencj_getHalfbeatStats(clientNum, &stats)) {
        stackPushUndefined();
        return;
    }
    stackMakeArray();
    stackPushInt(stats.correctionCount);
    stackPushArrayNext();
    stackPushFloat(stats.removedSpeed);
    stackPushArrayNext();
    stackPushInt(stats.halfbeatForward);
    stackPushArrayNext();
    stackPushInt(stats.limitedJumpCount);
    stackPushArrayNext();
}

extern "C" void Gsc_Movement_JumpStartedWithoutForward(int clientNum)
{
    stackPushBool(opencj_jumpStartedWithoutForward(clientNum) ? qtrue : qfalse);
}

extern "C" void Gsc_Movement_StrafeTransition()
{
    int anchorForward;
    int anchorRight;
    int forward;
    int right;
    if (!stackGetParams("iiii", &anchorForward, &anchorRight, &forward, &right)) {
        stackError("strafeTransition(anchorForward,anchorRight,forward,right)");
        return;
    }
    stackPushInt(CJ_StrafeTransition(anchorForward, anchorRight, forward, right));
}
#endif
