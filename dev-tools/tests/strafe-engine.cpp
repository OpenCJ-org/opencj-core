// Isolated test plugin; never loaded into the production runtime.
#include "../../server-ext/opencj_movement.hpp"
#include "../../cod4x-server/src/opencj_main.hpp"
#include "../../server-ext/opencj_strafe_logic.hpp"
#include "../../cod4x-server/plugins/plugin_declarations.h"
#include <math.h>
#include <string.h>
extern "C" {
void Plugin_Printf(const char *format, ...);
client_t *Plugin_GetClientForClientNum(int clientNum);
int Plugin_Cvar_VariableIntegerValue(const char *name);
void OpenCJ_PM_Accelerate(playerState_t *playerState, const pml_t *movementFrame,
                          const float *wishDirection, float wishSpeed, float acceleration);
}
// Use a slot outside the two connected test clients. All state is reset after the run.
static constexpr int CORRECTION_CLIENT_NUM = MAX_CLIENTS - 1;
static constexpr int FULL_KEY_INPUT = 127;
static constexpr float PLAYER_WISH_SPEED = 190;
static constexpr bool CORRECTION_ENABLED = true;
static constexpr bool CORRECTION_DISABLED = false;

static int checks;
static int failures;
static void check(bool ok, const char *name) {
    ++checks;
    if (!ok) {
        ++failures;
    }
    Plugin_Printf("STRAFE NATIVE CHECK %d: %s\n", ok, name);
}

static bool sameVelocity(const float *velocityAngle, const float *b) {
    return fabsf(velocityAngle[0] - b[0]) < 0.0001f && fabsf(velocityAngle[1] - b[1]) < 0.0001f &&
           velocityAngle[2] == b[2];
}

static void prepareMovement(playerState_t &playerState, pmove_t &movementContext,
                            pml_t &movementFrame, float rotationDegrees, float speed,
                            float frameSeconds, int right = 1, int forward = 1) {
    memset(&playerState, 0, sizeof(playerState));
    memset(&movementContext, 0, sizeof(movementContext));
    memset(&movementFrame, 0, sizeof(movementFrame));
    playerState.clientNum = CORRECTION_CLIENT_NUM;
    playerState.speed = PLAYER_WISH_SPEED;
    playerState.groundEntityNum = ENTITYNUM_NONE;
    float velocityAngle = rotationDegrees * 0.01745329252f;
    float viewAngle = velocityAngle + (forward < 0 ? 3.14159265359f : 0) + forward * right * 0.2f;
    playerState.velocity[0] = speed * cosf(velocityAngle);
    playerState.velocity[1] = speed * sinf(velocityAngle);
    playerState.velocity[2] = 700;
    playerState.oldVelocity[0] = playerState.velocity[0];
    playerState.oldVelocity[1] = playerState.velocity[1];
    movementFrame.forward[0] = cosf(viewAngle);
    movementFrame.forward[1] = sinf(viewAngle);
    movementFrame.right[0] = sinf(viewAngle);
    movementFrame.right[1] = -cosf(viewAngle);
    movementFrame.frametime = frameSeconds;
    movementFrame.msec = int(frameSeconds * 1000);
    movementContext.ps = &playerState;
    movementContext.cmd.serverTime = 1004;
    movementContext.cmd.rightmove = right * FULL_KEY_INPUT;
}

static void seedPreviousDiagonal(playerState_t &playerState, pmove_t &movementContext, bool enabled,
                                 int anchorForward = 1, int anchorRight = -1) {
    opencj_initMovement(CORRECTION_CLIENT_NUM);
    opencj_setHalfbeatCorrection(CORRECTION_CLIENT_NUM, enabled);
    usercmd_t previous = movementContext.cmd;
    previous.serverTime = 1000;
    previous.forwardmove = FULL_KEY_INPUT * anchorForward;
    previous.rightmove = FULL_KEY_INPUT * anchorRight;
    opencj_observeMovement(&playerState, &previous);
}

static void testStrafeTransitions() {
    check(CJ_StrafeTransition(1, -1, 1, 1) == 1, "WA to WD is fullbeat");
    check(CJ_StrafeTransition(1, -1, 0, 1) == 3, "WA to D is halfbeat");
    check(CJ_StrafeTransition(1, 1, 0, -1) == 3, "WD to A is halfbeat");
    check(CJ_StrafeTransition(-1, -1, 0, 1) == 7, "backward halfbeat retains S counterpart");
    check(CJ_StrafeTransition(1, -1, 0, -1) == 0, "WA to A is a landing adjustment");
    check(CJ_StrafeTransition(1, 1, 0, 1) == 0, "WD to D is a landing adjustment");
    check(CJ_StrafeTransition(1, -1, 1, 0) == 0, "release to W is not a switch");
    check(CJ_StrafeTransition(0, 0, 1, 1) == 0, "neutral to input is not a switch");
    check(CJ_StrafeTransition(1, 0, -1, 0) == 1, "W to S phase change");
    CJ_StrafeState state = {};
    CJ_UpdateStrafe(state, 1, -1, true, 100);
    CJ_UpdateStrafe(state, 1, 0, true, 103);
    CJ_UpdateStrafe(state, 1, 1, true, 106);
    CJ_UpdateStrafe(state, 0, -1, true, 109);
    check(state.halfbeatForward == 1, "W+D -> A is a halfbeat phase");
    CJ_UpdateStrafe(state, 1, -1, true, 110);
    CJ_UpdateStrafe(state, 0, 1, true, 111);
    check(state.halfbeatForward == 1,
          "mixed style returns to diagonal then recognizes opposite halfbeat");
    CJ_UpdateStrafe(state, 0, -1, false, 112);
    check(state.halfbeatForward == 0, "landing clears halfbeat phase");
    CJ_UpdateStrafe(state, 1, -1, true, 120);
    CJ_UpdateStrafe(state, 0, 1, true, 124);
    CJ_UpdateStrafe(state, 0, 1, true, 500);
    check(state.halfbeatForward == 0, "stale command gap clears correction");
}

// One movement command of a key sequence. Airborne false stands for a command
// on the ground, such as a prestrafe or a landing.
struct TimedInput {
    int serverTimeMs;
    int forward;
    int right;
    bool airborne;
};

enum ExpectedLimit { LIMITED, UNLIMITED };

// Feed every command but the last through the engine's per-command tracking,
// then run the engine's air acceleration for the last one (a single key) and
// compare the result with the unchanged engine acceleration.
static void checkKeySequence(const TimedInput *inputs, int inputCount, ExpectedLimit expected,
                             const char *name) {
    playerState_t playerState;
    pmove_t movementContext;
    pml_t movementFrame;
    const TimedInput &last = inputs[inputCount - 1];
    prepareMovement(playerState, movementContext, movementFrame, 0, 500, 0.003f, last.right, 1);
    playerState_t unlimited = playerState;
    float direction[3] = {last.right * movementFrame.right[0], last.right * movementFrame.right[1],
                          0};
    OpenCJ_PM_Accelerate(&unlimited, &movementFrame, direction, PLAYER_WISH_SPEED, 1);

    opencj_initMovement(CORRECTION_CLIENT_NUM);
    opencj_setHalfbeatCorrection(CORRECTION_CLIENT_NUM, CORRECTION_ENABLED);
    for (int inputIndex = 0; inputIndex < inputCount - 1; ++inputIndex) {
        usercmd_t command = movementContext.cmd;
        command.serverTime = inputs[inputIndex].serverTimeMs;
        command.forwardmove = inputs[inputIndex].forward * FULL_KEY_INPUT;
        command.rightmove = inputs[inputIndex].right * FULL_KEY_INPUT;
        playerState.groundEntityNum = inputs[inputIndex].airborne ? ENTITYNUM_NONE : 0;
        opencj_observeMovement(&playerState, &command);
    }
    playerState.groundEntityNum = ENTITYNUM_NONE;
    movementContext.cmd.serverTime = last.serverTimeMs;
    movementContext.cmd.forwardmove = 0;
    movementContext.cmd.rightmove = last.right * FULL_KEY_INPUT;
    opencj_airAccelerate(&movementContext, &movementFrame, direction, PLAYER_WISH_SPEED);

    const float unlimitedSpeed = hypotf(unlimited.velocity[0], unlimited.velocity[1]);
    const float actualSpeed = hypotf(playerState.velocity[0], playerState.velocity[1]);
    const bool limited = unlimitedSpeed - actualSpeed > 0.001f;
    check(limited == (expected == LIMITED), name);
    if (limited != (expected == LIMITED)) {
        Plugin_Printf("STRAFE NATIVE DETAIL %s: unlimited %.4f actual %.4f\n", name,
                      unlimitedSpeed, actualSpeed);
    }
}

// Key sequences at a 500 u/s view where D alone gains and W+D at the same view
// does not. 100 ms is the link break time in opencj_strafe_logic.hpp.
static void testHalfbeatKeySequences() {
    const TimedInput overlapAtSwitch[] = {
        {1000, 1, -1, true}, {1200, 1, -1, true}, {1203, 1, 1, true}, {1206, 0, 1, true}};
    checkKeySequence(overlapAtSwitch, 4, LIMITED,
                     "W+A -> brief W+D overlap -> D is still a halfbeat phase");
    const TimedInput briefRelease[] = {
        {1000, 1, -1, true}, {1003, 0, 1, true}, {1006, 0, 0, true}, {1009, 0, 1, true}};
    checkKeySequence(briefRelease, 4, LIMITED,
                     "briefly releasing D keeps the halfbeat phase");
    const TimedInput prestrafeIntoHalfbeat[] = {
        {1000, 1, -1, false}, {1110, 1, -1, false}, {1113, 0, 1, true}};
    checkKeySequence(prestrafeIntoHalfbeat, 3, LIMITED,
                     "W+A prestrafe -> D at takeoff is a halfbeat phase");
    const TimedInput shortOppositeDiagonal[] = {
        {1000, 1, 1, true}, {1003, 1, -1, true}, {1006, 0, 1, true}};
    checkKeySequence(shortOppositeDiagonal, 3, LIMITED,
                     "a short W+A phase still links to the following D");
    const TimedInput forwardBetween[] = {
        {1000, 1, -1, true}, {1003, 1, 0, true}, {1200, 1, 0, true}, {1400, 1, 0, true},
        {1403, 0, 1, true}};
    checkKeySequence(forwardBetween, 5, LIMITED,
                     "holding W between W+A and D does not end the halfbeat link");
    const TimedInput briefSameSideKey[] = {
        {1000, 1, -1, true}, {1003, 0, -1, true}, {1006, 0, 1, true}};
    checkKeySequence(briefSameSideKey, 3, LIMITED, "W+A -> brief A -> D is a halfbeat phase");

    const TimedInput fullbeatAdjustment[] = {
        {1000, 1, -1, true}, {1003, 1, 1, true}, {1110, 1, 1, true}, {1113, 0, 1, true}};
    checkKeySequence(fullbeatAdjustment, 4, UNLIMITED,
                     "W+A -> held W+D -> D is a fullbeat landing adjustment");
    const TimedInput invertAfterDiagonal[] = {
        {1000, 1, -1, true}, {1003, 0, -1, true}, {1110, 0, -1, true}, {1113, 0, 1, true}};
    checkKeySequence(invertAfterDiagonal, 4, UNLIMITED,
                     "W+A -> held A -> D is invert, not halfbeat");
    const TimedInput glideThenCorrect[] = {
        {1000, 1, -1, true}, {1003, 0, 0, true}, {1110, 0, 0, true}, {1113, 0, 1, true}};
    checkKeySequence(glideThenCorrect, 4, UNLIMITED,
                     "W+A -> no keys for 100 ms -> D tap is not halfbeat");
    const TimedInput landingBetween[] = {
        {1000, 1, -1, true}, {1003, 0, 1, false}, {1006, 0, 1, true}};
    checkKeySequence(landingBetween, 3, UNLIMITED, "a landing ends the halfbeat link");
    const TimedInput staleGap[] = {{1000, 1, -1, true}, {1300, 0, 1, true}};
    checkKeySequence(staleGap, 2, UNLIMITED, "a stale command gap ends the halfbeat link");
}

// Run one halfbeat command after a W+A command with the view rotated from the
// velocity by viewOffsetDegrees (positive turns the view left, away from D).
static void accelerateHalfbeatCommand(playerState_t &playerState, int serverTimeMs,
                                      float viewOffsetDegrees) {
    pmove_t movementContext;
    pml_t movementFrame;
    playerState_t savedState = playerState;
    prepareMovement(playerState, movementContext, movementFrame, 0, 320, 0.003f);
    playerState = savedState;
    const float velocityAngle = atan2f(playerState.velocity[1], playerState.velocity[0]);
    const float viewAngle = velocityAngle + viewOffsetDegrees * 0.01745329252f;
    movementFrame.forward[0] = cosf(viewAngle);
    movementFrame.forward[1] = sinf(viewAngle);
    movementFrame.right[0] = sinf(viewAngle);
    movementFrame.right[1] = -cosf(viewAngle);
    movementContext.ps = &playerState;
    movementContext.cmd.serverTime = serverTimeMs;
    movementContext.cmd.forwardmove = 0;
    movementContext.cmd.rightmove = FULL_KEY_INPUT;
    float direction[3] = {movementFrame.right[0], movementFrame.right[1], 0};
    opencj_airAccelerate(&movementContext, &movementFrame, direction, PLAYER_WISH_SPEED);
}

static void startJumpWithDiagonal(playerState_t &playerState, int serverTimeMs) {
    pmove_t movementContext;
    pml_t movementFrame;
    prepareMovement(playerState, movementContext, movementFrame, 0, 320, 0.003f);
    usercmd_t command = movementContext.cmd;
    command.serverTime = serverTimeMs;
    command.forwardmove = FULL_KEY_INPUT;
    command.rightmove = -FULL_KEY_INPUT;
    opencj_observeMovement(&playerState, &command);
}

static void land(playerState_t &playerState, int serverTimeMs) {
    usercmd_t command = {};
    command.serverTime = serverTimeMs;
    playerState.groundEntityNum = 0;
    opencj_observeMovement(&playerState, &command);
    playerState.groundEntityNum = ENTITYNUM_NONE;
}

static opencj_halfbeatStats_t readHalfbeatStats() {
    opencj_halfbeatStats_t stats = {};
    check(opencj_getHalfbeatStats(CORRECTION_CLIENT_NUM, &stats), "halfbeat stats readable");
    return stats;
}

// The limit applies to every gain, but the player is only told about jumps in
// which it removed at least 0.5 u/s (LIMITED_JUMP_MIN_REMOVED_SPEED).
static void testLimitedJumpReporting() {
    playerState_t playerState;
    opencj_initMovement(CORRECTION_CLIENT_NUM);
    opencj_setHalfbeatCorrection(CORRECTION_CLIENT_NUM, CORRECTION_ENABLED);

    startJumpWithDiagonal(playerState, 1000);
    // A view 30 degrees left of the velocity puts D 60 degrees right of it, close to
    // the best halfbeat angle at 320 u/s (54 degrees).
    accelerateHalfbeatCommand(playerState, 1003, 30);
    opencj_halfbeatStats_t afterOverlap = readHalfbeatStats();
    check(afterOverlap.correctionCount == 1 && afterOverlap.removedSpeed > 0 &&
              afterOverlap.removedSpeed < 0.5f,
          "one D command at a switch is limited by a small amount");
    check(afterOverlap.limitedJumpCount == 0, "a small limit in a jump is not reported");
    land(playerState, 1006);

    startJumpWithDiagonal(playerState, 1009);
    const int halfbeatCommandCount = 30;
    for (int commandIndex = 1; commandIndex <= halfbeatCommandCount; ++commandIndex) {
        accelerateHalfbeatCommand(playerState, 1009 + 3 * commandIndex, 30);
    }
    opencj_halfbeatStats_t afterHalfbeat = readHalfbeatStats();
    check(afterHalfbeat.removedSpeed - afterOverlap.removedSpeed >= 0.5f,
          "a halfbeat phase removes at least the reporting threshold");
    check(afterHalfbeat.limitedJumpCount == 1, "a halfbeat jump is reported once");
    land(playerState, 1200);

    startJumpWithDiagonal(playerState, 1203);
    for (int commandIndex = 1; commandIndex <= halfbeatCommandCount; ++commandIndex) {
        accelerateHalfbeatCommand(playerState, 1203 + 3 * commandIndex, 30);
    }
    check(readHalfbeatStats().limitedJumpCount == 2, "the next halfbeat jump is reported again");
    opencj_initMovement(CORRECTION_CLIENT_NUM);
}

// Hold D for 300 ms after a W+A jump with the view a fixed angle left of the velocity
// and return the speed the limit removed.
static float removedWhileHoldingD(float viewOffsetDegrees) {
    playerState_t playerState;
    opencj_initMovement(CORRECTION_CLIENT_NUM);
    opencj_setHalfbeatCorrection(CORRECTION_CLIENT_NUM, CORRECTION_ENABLED);
    startJumpWithDiagonal(playerState, 1000);
    const int heldCommandCount = 100;
    for (int commandIndex = 1; commandIndex <= heldCommandCount; ++commandIndex) {
        accelerateHalfbeatCommand(playerState, 1000 + 3 * commandIndex, viewOffsetDegrees);
    }
    opencj_halfbeatStats_t stats = readHalfbeatStats();
    opencj_initMovement(CORRECTION_CLIENT_NUM);
    return stats.removedSpeed;
}

// Holding D to steer towards a landing puts it at a poor angle; only D that gains at
// least half of the best strafe gain is limited (HALFBEAT_MIN_STRAFE_GAIN_SHARE). At
// 320 u/s and 333 FPS the share is one half with D about 73 degrees from the velocity.
static void testSteeringIsNotLimited() {
    check(removedWhileHoldingD(0) == 0, "D across the velocity (steering) is not limited");
    check(removedWhileHoldingD(10) == 0, "D 80 degrees from the velocity gains 29% and is not limited");
    check(removedWhileHoldingD(14) == 0, "D 76 degrees from the velocity gains 41% and is not limited");
    check(removedWhileHoldingD(22) >= 0.5f,
          "D 68 degrees from the velocity gains 63% and is limited");
    check(removedWhileHoldingD(36) >= 0.5f, "D at the best strafe angle is limited");
}

static void testConstantSpeedTurn() {
    float before[3] = {300, 400, 20};
    float reference[3] = {340, sqrtf(500 * 500 - 340 * 340), 20};
    float actual[3];
    memcpy(actual, reference, sizeof(actual));
    check(CJ_CapHalfbeatGain(before, reference, actual) == 0,
          "constant-speed turn does not trigger a penalty");
}

// Compare the real engine's diagonal and single-key results for one movement frame.
static void testCorrection(float rotationDegrees, float frameSeconds, int forward, int right) {
    playerState_t playerState;
    pmove_t movementContext;
    pml_t movementFrame;
    prepareMovement(playerState, movementContext, movementFrame, rotationDegrees, 500, frameSeconds,
                    right, forward);
    playerState_t original = playerState;
    playerState_t fullbeat = playerState;
    float direction[3] = {right * movementFrame.right[0], right * movementFrame.right[1], 0};
    float diagonalDirection[3] = {
        forward * movementFrame.forward[0] + right * movementFrame.right[0],
        forward * movementFrame.forward[1] + right * movementFrame.right[1], 0};
    float directionLength = hypotf(diagonalDirection[0], diagonalDirection[1]);
    diagonalDirection[0] /= directionLength;
    diagonalDirection[1] /= directionLength;
    OpenCJ_PM_Accelerate(&original, &movementFrame, direction, PLAYER_WISH_SPEED, 1);
    OpenCJ_PM_Accelerate(&fullbeat, &movementFrame, diagonalDirection, PLAYER_WISH_SPEED, 1);
    check(hypotf(original.velocity[0], original.velocity[1]) > 500.001f,
          "fixture exercises positive halfbeat gain");
    seedPreviousDiagonal(playerState, movementContext, CORRECTION_DISABLED, forward, -right);
    opencj_airAccelerate(&movementContext, &movementFrame, direction, PLAYER_WISH_SPEED);
    check(sameVelocity(playerState.velocity, original.velocity),
          "allowed halfbeat matches original engine exactly");
    prepareMovement(playerState, movementContext, movementFrame, rotationDegrees, 500, frameSeconds,
                    right, forward);
    seedPreviousDiagonal(playerState, movementContext, CORRECTION_ENABLED, forward, -right);
    opencj_airAccelerate(&movementContext, &movementFrame, direction, PLAYER_WISH_SPEED);
    float speed = hypotf(playerState.velocity[0], playerState.velocity[1]);
    check(speed >= 499.999f &&
              speed <= fmaxf(500, hypotf(fullbeat.velocity[0], fullbeat.velocity[1])) + 0.001f,
          "disallowed halfbeat bounded by engine fullbeat without removing momentum");
    check(hypotf(original.velocity[0], original.velocity[1]) - speed > 0.001f,
          "disallowed correction actually removes excess gain");
    check(playerState.velocity[2] == 700, "vertical rocket/bounce momentum preserved");
    check(fabsf(playerState.velocity[0] * original.velocity[1] -
                playerState.velocity[1] * original.velocity[0]) < 0.1f,
          "actual steering direction preserved");
}

static void testCorrectionAcrossDirections() {
    const float rotationAngles[] = {0, 45, 90, 135, 230};
    const float frameDurations[] = {0.002f, 0.003f, 0.004f, 0.008f, 0.016f, 0.05f};
    for (int forward = -1; forward <= 1; forward += 2) {
        for (int right = -1; right <= 1; right += 2) {
            for (float rotationDegrees : rotationAngles) {
                for (float frameSeconds : frameDurations) {
                    testCorrection(rotationDegrees, frameSeconds, forward, right);
                }
            }
        }
    }
}

enum CorrectionExclusion { SLOPE, NOCLIP, LARGE_FRAME, LANDING_ADJUSTMENT, RESET_HISTORY };

static void testExcludedMovement() {
    const CorrectionExclusion exclusions[] = {SLOPE, NOCLIP, LARGE_FRAME, LANDING_ADJUSTMENT,
                                              RESET_HISTORY};
    for (CorrectionExclusion exclusion : exclusions) {
        playerState_t playerState;
        pmove_t movementContext;
        pml_t movementFrame;
        prepareMovement(playerState, movementContext, movementFrame, 0, 900, 0.004f);
        if (exclusion == SLOPE) {
            movementFrame.groundPlane = 1;
        }
        if (exclusion == NOCLIP) {
            playerState.pm_type = 2;
        }
        if (exclusion == LARGE_FRAME) {
            movementFrame.frametime = 0.1f;
        }
        playerState_t original = playerState;
        float direction[3] = {movementFrame.right[0], movementFrame.right[1], 0};
        OpenCJ_PM_Accelerate(&original, &movementFrame, direction, PLAYER_WISH_SPEED, 1);
        seedPreviousDiagonal(playerState, movementContext, CORRECTION_ENABLED, 1,
                             exclusion == LANDING_ADJUSTMENT ? 1 : -1);
        if (exclusion == RESET_HISTORY) {
            opencj_resetMovement(CORRECTION_CLIENT_NUM);
        }
        opencj_airAccelerate(&movementContext, &movementFrame, direction, PLAYER_WISH_SPEED);
        check(sameVelocity(playerState.velocity, original.velocity),
              "slope/noclip/large-step/landing-adjustment/reset exclusions preserve engine result");
    }
}

static void run() {
    testStrafeTransitions();
    testConstantSpeedTurn();
    testCorrectionAcrossDirections();
    testExcludedMovement();
    testHalfbeatKeySequences();
    testLimitedJumpReporting();
    testSteeringIsNotLimited();
    opencj_initMovement(CORRECTION_CLIENT_NUM);
    Plugin_Printf("STRAFE NATIVE COMPLETE failures=%d checks=%d\n", failures, checks);
}

extern "C" int OnInit() {
    return 0;
}

extern "C" void OnInfoRequest(pluginInfo_t *info) {
    memset(info, 0, sizeof(*info));
    info->handlerVersion.major = PLUGIN_HANDLER_VERSION_MAJOR;
    strcpy(info->fullName, "OpenCJ isolated strafe verification");
    info->pluginVersion.major = 1;
}

extern "C" void OnFrame() {
    static bool done = false;
    static bool callbackDone = false;
    if (!callbackDone && Plugin_Cvar_VariableIntegerValue("opencj_test_movement") == 2) {
        callbackDone = true;
        client_t *client = Plugin_GetClientForClientNum(0);
        if (client && client->gentity && client->gentity->client) {
            playerState_t &playerState = client->gentity->client->ps;
            int savedGroundEntity = playerState.groundEntityNum;
            playerState.groundEntityNum = ENTITYNUM_NONE;
            usercmd_t command = {};
            command.serverTime = client->lastUsercmd.serverTime + 10;
            command.forwardmove = FULL_KEY_INPUT;
            command.rightmove = -FULL_KEY_INPUT;
            opencj_invalidateMovementInput(0);
            opencj_onClientMoveCommand(client, &command);
            command.serverTime += 3;
            command.rightmove = FULL_KEY_INPUT;
            opencj_onClientMoveCommand(client, &command);
            command.serverTime += 3;
            command.forwardmove = 0;
            opencj_onClientMoveCommand(client, &command);
            playerState.groundEntityNum = savedGroundEntity;
        }
    }
    if (!done && Plugin_Cvar_VariableIntegerValue("opencj_test_movement")) {
        done = true;
        run();
    }
}
