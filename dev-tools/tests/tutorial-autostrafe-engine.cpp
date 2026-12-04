// Engine plugin test for tutorial autostrafe (server-ext/opencj_autostrafe.cpp)
// and AutoFPS's use of it. Runs inside an isolated server built with that file,
// because both use the engine's own air movement. Synthetic player states fly
// high above the map; every command runs the engine's full Pmove. Nothing is
// sent to a client, so this does not show how the view looks in a real client.
#include "../../server-ext/opencj_autofps.hpp"
#include "../../server-ext/opencj_autostrafe.hpp"
#include "../../server-ext/opencj_movement.hpp"
#include "../../cod4x-server/plugins/plugin_declarations.h"
#include <math.h>
#include <string.h>
#include <time.h>

extern "C"
{
    void Plugin_Printf(const char *format, ...);
    int Plugin_Cvar_VariableIntegerValue(const char *name);
    void Pmove(pmove_t *movement);
}

// The synthetic player uses slot 0 like the AutoFPS test; the server has no
// players, and every autostrafe and movement state is cleared afterwards.
static const int TEST_CLIENT_NUM = 0;
// A second slot that never has autostrafe, for the client's own prediction.
static const int PREDICTION_CLIENT_NUM = 1;
static const int GROUND_ENTITY_NONE = 1023;
static const int PLAYER_SPEED = 190;
static const int FULL_KEY_INPUT = 127;
static const int PLAYER_COLLISION_MASK = 0x2810011; // ClientThink_real's mask.
static const float DEGREES_PER_RADIAN = float(180.0 / M_PI);

// The oracle samples wish angles this finely; command angles themselves are
// quantized to 360/65536 degrees.
static const float ORACLE_STEP_DEGREES = 0.05f;
// Autostrafe's view limits (opencj_autostrafe.cpp): a correction of at most
// 150 degrees per second on top of following the target's smooth turn of at
// most 90 degrees per second.
static const float MAX_VIEW_DEGREES_PER_SECOND = 150.0f + 90.0f;
// A client receives the view with each 50 ms snapshot.
static const int SNAPSHOT_MS = 50;

static int checks;
static int failures;
static int weaponIndex;

static void check(bool passed, const char *label, double got)
{
    ++checks;
    if (passed)
    {
        Plugin_Printf("TUTORIAL AUTOSTRAFE PASS: %s\n", label);
        return;
    }
    ++failures;
    Plugin_Printf("TUTORIAL AUTOSTRAFE FAIL: %s (got %.4f)\n", label, got);
}

static float horizontalSpeed(const playerState_t &state)
{
    return hypotf(state.velocity[0], state.velocity[1]);
}

static float velocityYawDegrees(const playerState_t &state)
{
    return atan2f(state.velocity[1], state.velocity[0]) * DEGREES_PER_RADIAN;
}

static float wrapDegrees(float angleDegrees)
{
    return remainderf(angleDegrees, 360.0f);
}

// An airborne player high above the map, moving horizontally at the given
// speed and heading with whole-number velocity components, as after a command.
static playerState_t makeFlyingState(float speed, float headingDegrees, float viewYawDegrees)
{
    playerState_t state;
    memset(&state, 0, sizeof(state));
    state.clientNum = TEST_CLIENT_NUM;
    state.commandTime = 100000;
    state.pm_type = 0;
    state.speed = PLAYER_SPEED;
    state.gravity = 800;
    state.groundEntityNum = GROUND_ENTITY_NONE;
    state.origin[0] = 10000;
    state.origin[1] = 10000;
    state.origin[2] = 10000;
    state.velocity[0] = roundf(speed * cosf(headingDegrees / DEGREES_PER_RADIAN));
    state.velocity[1] = roundf(speed * sinf(headingDegrees / DEGREES_PER_RADIAN));
    state.oldVelocity[0] = state.velocity[0];
    state.oldVelocity[1] = state.velocity[1];
    state.viewangles[1] = viewYawDegrees;
    state.weapon = weaponIndex;
    state.weapons[weaponIndex >> 5] |= 1u << (weaponIndex & 31);
    state.viewHeightTarget = 60;
    state.viewHeightCurrent = 60;
    state.viewHeightLerpTarget = 60;
    state.moveSpeedScaleMultiplier = 1;
    return state;
}

static usercmd_t makeCommand(int forwardMove, int rightMove)
{
    usercmd_t command;
    memset(&command, 0, sizeof(command));
    command.forwardmove = forwardMove;
    command.rightmove = rightMove;
    return command;
}

// Runs one full engine command. The view is the command angle plus the state's
// delta_angles, as for a real client whose mouse rests at commandYawDegrees.
// Vertical speed is cleared first so no test ever reaches the ground. Returns
// false if the player touched anything.
static bool runCommand(playerState_t &state, usercmd_t &previous, int forwardMove,
                       int rightMove, int frameMs, float commandYawDegrees)
{
    state.velocity[2] = 0;
    pmove_t movement;
    memset(&movement, 0, sizeof(movement));
    movement.ps = &state;
    movement.handler = 1;
    movement.tracemask = PLAYER_COLLISION_MASK;
    movement.maxSprintTimeMultiplier = 1;
    movement.cmd = makeCommand(forwardMove, rightMove);
    movement.cmd.serverTime = state.commandTime + frameMs;
    movement.cmd.weapon = state.weapon;
    movement.cmd.angles[1] = int(lroundf(commandYawDegrees * 65536.0f / 360.0f)) & 65535;
    movement.oldcmd = previous;
    bgs_s *previousMovementGlobals = bgs;
    bgs = &level_bgs;
    Pmove(&movement);
    bgs = previousMovementGlobals;
    previous = movement.cmd;
    return movement.numtouch == 0 && state.groundEntityNum == GROUND_ENTITY_NONE;
}

// One command with the view at viewYawDegrees and no delta_angles.
static playerState_t commandResult(const playerState_t &start, int forwardMove, int rightMove,
                                   int frameMs, float viewYawDegrees, bool *collisionFree = NULL)
{
    playerState_t state = start;
    usercmd_t previous = makeCommand(forwardMove, rightMove);
    previous.serverTime = state.commandTime;
    bool clear = runCommand(state, previous, forwardMove, rightMove, frameMs, viewYawDegrees);
    if (collisionFree)
    {
        *collisionFree = clear;
    }
    return state;
}

static void checkKeySides()
{
    check(opencj_autoStrafeSide(FULL_KEY_INPUT, -FULL_KEY_INPUT) == AUTOSTRAFE_LEFT,
          "W+A strafes left", opencj_autoStrafeSide(FULL_KEY_INPUT, -FULL_KEY_INPUT));
    check(opencj_autoStrafeSide(FULL_KEY_INPUT, FULL_KEY_INPUT) == AUTOSTRAFE_RIGHT,
          "W+D strafes right", opencj_autoStrafeSide(FULL_KEY_INPUT, FULL_KEY_INPUT));
    check(opencj_autoStrafeSide(1, -1) == AUTOSTRAFE_LEFT, "partial W+A input still counts",
          opencj_autoStrafeSide(1, -1));
    check(opencj_autoStrafeSide(0, -FULL_KEY_INPUT) == AUTOSTRAFE_NONE, "A alone is not taken over",
          opencj_autoStrafeSide(0, -FULL_KEY_INPUT));
    check(opencj_autoStrafeSide(0, FULL_KEY_INPUT) == AUTOSTRAFE_NONE, "D alone is not taken over",
          opencj_autoStrafeSide(0, FULL_KEY_INPUT));
    check(opencj_autoStrafeSide(-FULL_KEY_INPUT, -FULL_KEY_INPUT) == AUTOSTRAFE_NONE,
          "S+A is not taken over", opencj_autoStrafeSide(-FULL_KEY_INPUT, -FULL_KEY_INPUT));
    check(opencj_autoStrafeSide(FULL_KEY_INPUT, 0) == AUTOSTRAFE_NONE, "W alone is not taken over",
          opencj_autoStrafeSide(FULL_KEY_INPUT, 0));
}

static void checkEnableState()
{
    opencj_initMovement(TEST_CLIENT_NUM);
    check(!opencj_autoStrafeIsEnabled(TEST_CLIENT_NUM), "autostrafe is off for a new player", 1);
    opencj_autoStrafeSetEnabled(TEST_CLIENT_NUM, true);
    check(opencj_autoStrafeIsEnabled(TEST_CLIENT_NUM), "autostrafe can be enabled", 0);
    opencj_initMovement(TEST_CLIENT_NUM);
    check(!opencj_autoStrafeIsEnabled(TEST_CLIENT_NUM),
          "a player connecting to the slot starts without autostrafe", 1);
    check(!opencj_autoStrafeIsEnabled(-1) && !opencj_autoStrafeIsEnabled(MAX_CLIENTS),
          "client numbers outside the slots are never enabled", 1);
}

// Without autostrafe, and with it for keys it does not take over, a command
// must move exactly as the engine always has.
static void checkUnchangedMovement()
{
    struct KeyCase
    {
        const char *label;
        int forwardMove;
        int rightMove;
        bool enabled;
    };
    // Each case compares a run without autostrafe with the same run with it.
    const KeyCase keyCases[] = {
        {"enabled W alone moves like the stock engine", FULL_KEY_INPUT, 0, true},
        {"enabled A alone moves like the stock engine", 0, -FULL_KEY_INPUT, true},
        {"enabled S+D moves like the stock engine", -FULL_KEY_INPUT, FULL_KEY_INPUT, true},
        {"enabled no keys moves like the stock engine", 0, 0, true},
    };
    playerState_t start = makeFlyingState(320, 20, 50);
    for (const KeyCase &keyCase : keyCases)
    {
        opencj_initMovement(TEST_CLIENT_NUM);
        playerState_t stock = commandResult(start, keyCase.forwardMove, keyCase.rightMove, 8, 50);
        opencj_autoStrafeSetEnabled(TEST_CLIENT_NUM, keyCase.enabled);
        playerState_t tested = commandResult(start, keyCase.forwardMove, keyCase.rightMove, 8, 50);
        float difference = hypotf(tested.velocity[0] - stock.velocity[0],
                                  tested.velocity[1] - stock.velocity[1]);
        check(difference == 0, keyCase.label, difference);
    }

    // A vertical jump has no horizontal direction to strafe around.
    opencj_initMovement(TEST_CLIENT_NUM);
    playerState_t still = makeFlyingState(0, 0, 30);
    playerState_t stock = commandResult(still, FULL_KEY_INPUT, -FULL_KEY_INPUT, 8, 30);
    opencj_autoStrafeSetEnabled(TEST_CLIENT_NUM, true);
    playerState_t tested = commandResult(still, FULL_KEY_INPUT, -FULL_KEY_INPUT, 8, 30);
    float difference = hypotf(tested.velocity[0] - stock.velocity[0],
                              tested.velocity[1] - stock.velocity[1]);
    check(difference == 0, "without horizontal speed W+A follows the view", difference);
    opencj_initMovement(TEST_CLIENT_NUM);
}

// Highest horizontal speed any view gives one W+A or W+D command, sampling wish
// directions on the held side of the velocity. Runs full Pmove for each sample
// and shares no code with autostrafe's own candidate choice.
static float bestSpeedFromAnyView(const playerState_t &start, int side, int frameMs)
{
    float headingDegrees = velocityYawDegrees(start);
    float best = 0;
    for (float offsetDegrees = 0; offsetDegrees <= 180.0f; offsetDegrees += ORACLE_STEP_DEGREES)
    {
        float wishYawDegrees = headingDegrees + side * offsetDegrees;
        float viewYawDegrees = wishYawDegrees - side * 45.0f;
        playerState_t result = commandResult(start, FULL_KEY_INPUT, -side * FULL_KEY_INPUT,
                                             frameMs, viewYawDegrees);
        best = fmaxf(best, horizontalSpeed(result));
    }
    return best;
}

// Each autostrafe command must gain at least as much as the best view the
// oracle finds, and never turn the velocity towards the other side.
static void checkBestAngleAgainstFullMovement()
{
    const float speeds[] = {250, 320, 450, 600, 900};
    const float headings[] = {0, 10, 25, 45, 60, 80, 89, 137, 223, 301};
    const int frameDurations[] = {3, 4, 5, 8};
    const int sides[] = {AUTOSTRAFE_LEFT, AUTOSTRAFE_RIGHT};
    int cells = 0;
    int belowOracle = 0;
    int aboveOracle = 0;
    int wrongTurns = 0;
    int collisions = 0;
    float largestDeficit = 0;
    float totalGain = 0;
    for (float speed : speeds)
    {
        for (float heading : headings)
        {
            for (int frameMs : frameDurations)
            {
                for (int side : sides)
                {
                    playerState_t start = makeFlyingState(speed, heading, heading + 90);
                    opencj_initMovement(TEST_CLIENT_NUM);
                    float oracleSpeed = bestSpeedFromAnyView(start, side, frameMs);
                    opencj_autoStrafeSetEnabled(TEST_CLIENT_NUM, true);
                    bool collisionFree = true;
                    // A view pointing far from the velocity: autostrafe ignores it.
                    playerState_t result = commandResult(start, FULL_KEY_INPUT,
                                                         -side * FULL_KEY_INPUT, frameMs,
                                                         heading + 90, &collisionFree);
                    float autoSpeed = horizontalSpeed(result);
                    float turnTowardsSide = side * (start.velocity[0] * result.velocity[1] -
                                                    start.velocity[1] * result.velocity[0]);
                    ++cells;
                    collisions += !collisionFree;
                    wrongTurns += turnTowardsSide < 0;
                    totalGain += autoSpeed - horizontalSpeed(start);
                    if (autoSpeed < oracleSpeed)
                    {
                        ++belowOracle;
                        largestDeficit = fmaxf(largestDeficit, oracleSpeed - autoSpeed);
                        Plugin_Printf("TUTORIAL AUTOSTRAFE oracle deficit speed=%.0f heading=%.0f "
                                      "frame=%d side=%d auto=%.3f oracle=%.3f\n",
                                      speed, heading, frameMs, side, autoSpeed, oracleSpeed);
                    }
                    aboveOracle += autoSpeed > oracleSpeed;
                }
            }
        }
    }
    opencj_initMovement(TEST_CLIENT_NUM);
    Plugin_Printf("TUTORIAL AUTOSTRAFE oracle cells=%d below=%d above=%d largest_deficit=%.3f "
                  "mean_gain=%.4f\n",
                  cells, belowOracle, aboveOracle, largestDeficit, totalGain / cells);
    check(collisions == 0, "oracle cells fly free of the map", collisions);
    check(belowOracle == 0, "every command gains at least the best sampled view", belowOracle);
    check(wrongTurns == 0, "no command turns the velocity towards the other side", wrongTurns);
}

struct StrafeRun
{
    float startSpeed;
    float endSpeed;
    float headingChangeDegrees;
    int speedLosses;
    int collisions;
    float largestViewRate;
    float largestDeltaMismatch;
    int settledCommands;
    int settledMatches;
    float largestSnapshotViewStep;
};

// Holds one key pair for durationMs with a still mouse, running each command
// through the engine and then the movement observer, which turns the view like
// the server does after every client command. Settled commands (after 300 ms)
// also check that the client's own view-based prediction, made from the turned
// view without autostrafe, reaches the same velocity.
static void holdKeys(playerState_t &state, usercmd_t &previous, int side, int frameMs,
                     int durationMs, StrafeRun &run)
{
    const int settleMs = 300;
    float snapshotStartView = state.viewangles[1];
    int snapshotElapsedMs = 0;
    float headingBefore = velocityYawDegrees(state);
    for (int elapsedMs = 0; elapsedMs < durationMs; elapsedMs += frameMs)
    {
        float speedBefore = horizontalSpeed(state);
        playerState_t beforeCommand = state;
        bool clear = runCommand(state, previous, FULL_KEY_INPUT, -side * FULL_KEY_INPUT, frameMs,
                                0);
        run.collisions += !clear;
        run.speedLosses += horizontalSpeed(state) < speedBefore;

        if (elapsedMs >= settleMs)
        {
            // The client predicts from the same view, without autostrafe.
            playerState_t clientStart = beforeCommand;
            clientStart.clientNum = PREDICTION_CLIENT_NUM;
            clientStart.delta_angles[1] = 0;
            playerState_t predicted = commandResult(clientStart, FULL_KEY_INPUT,
                                                    -side * FULL_KEY_INPUT, frameMs,
                                                    beforeCommand.viewangles[1]);
            ++run.settledCommands;
            bool sameVelocity = predicted.velocity[0] == state.velocity[0] &&
                                predicted.velocity[1] == state.velocity[1];
            run.settledMatches += sameVelocity;
            // The first few differences show what the client would predict.
            if (!sameVelocity && run.settledCommands - run.settledMatches <= 3)
            {
                Plugin_Printf("TUTORIAL AUTOSTRAFE client differs frame=%d side=%d view=%.3f "
                              "velocity=(%.0f,%.0f) server=(%.0f,%.0f) client=(%.0f,%.0f)\n",
                              frameMs, side, beforeCommand.viewangles[1],
                              beforeCommand.velocity[0], beforeCommand.velocity[1],
                              state.velocity[0], state.velocity[1], predicted.velocity[0],
                              predicted.velocity[1]);
            }
        }

        float viewAfterCommand = state.viewangles[1];
        float deltaBefore = state.delta_angles[1];
        opencj_observeMovement(&state, &previous);
        float viewStep = wrapDegrees(state.viewangles[1] - viewAfterCommand);
        float deltaStep = wrapDegrees(state.delta_angles[1] - deltaBefore);
        float allowedStep = MAX_VIEW_DEGREES_PER_SECOND * frameMs * 0.001f + 0.001f;
        if (fabsf(viewStep) > allowedStep)
        {
            run.largestViewRate = fmaxf(run.largestViewRate, fabsf(viewStep) / frameMs * 1000.0f);
        }
        run.largestDeltaMismatch = fmaxf(run.largestDeltaMismatch, fabsf(deltaStep - viewStep));

        snapshotElapsedMs += frameMs;
        if (snapshotElapsedMs >= SNAPSHOT_MS)
        {
            float snapshotStep = fabsf(wrapDegrees(state.viewangles[1] - snapshotStartView));
            run.largestSnapshotViewStep = fmaxf(run.largestSnapshotViewStep, snapshotStep);
            snapshotStartView = state.viewangles[1];
            snapshotElapsedMs = 0;
        }
    }
    run.headingChangeDegrees = wrapDegrees(velocityYawDegrees(state) - headingBefore);
}

// A held W+A then W+D strafe with a still mouse, as a player new to strafing
// would do it, at the standard frame rates.
static void checkHeldStrafes()
{
    const int frameDurations[] = {3, 4, 8};
    for (int frameMs : frameDurations)
    {
        opencj_initMovement(TEST_CLIENT_NUM);
        opencj_autoStrafeSetEnabled(TEST_CLIENT_NUM, true);
        // The mouse stays at yaw 0; the view starts along the velocity.
        playerState_t state = makeFlyingState(320, 0, 0);
        usercmd_t previous = makeCommand(FULL_KEY_INPUT, -FULL_KEY_INPUT);
        previous.serverTime = state.commandTime;

        StrafeRun left = {};
        left.startSpeed = horizontalSpeed(state);
        holdKeys(state, previous, AUTOSTRAFE_LEFT, frameMs, 1000, left);
        left.endSpeed = horizontalSpeed(state);

        StrafeRun right = {};
        right.startSpeed = horizontalSpeed(state);
        holdKeys(state, previous, AUTOSTRAFE_RIGHT, frameMs, 1000, right);
        right.endSpeed = horizontalSpeed(state);

        Plugin_Printf("TUTORIAL AUTOSTRAFE held frame=%d left %.0f->%.0f turn=%.1f snapshot_step=%.2f "
                      "client_match=%d/%d; right %.0f->%.0f turn=%.1f snapshot_step=%.2f "
                      "client_match=%d/%d\n",
                      frameMs, left.startSpeed, left.endSpeed, left.headingChangeDegrees,
                      left.largestSnapshotViewStep, left.settledMatches, left.settledCommands,
                      right.startSpeed, right.endSpeed, right.headingChangeDegrees,
                      right.largestSnapshotViewStep, right.settledMatches, right.settledCommands);
        check(left.collisions + right.collisions == 0, "held strafes fly free of the map",
              left.collisions + right.collisions);
        check(left.speedLosses + right.speedLosses == 0, "no autostrafe command loses speed",
              left.speedLosses + right.speedLosses);
        check(left.endSpeed > left.startSpeed && right.endSpeed > right.startSpeed,
              "holding a key pair gains speed", left.endSpeed - left.startSpeed);
        check(left.headingChangeDegrees > 0, "holding W+A turns the movement left",
              left.headingChangeDegrees);
        check(right.headingChangeDegrees < 0, "holding W+D turns the movement right",
              right.headingChangeDegrees);
        float largestRate = fmaxf(left.largestViewRate, right.largestViewRate);
        check(largestRate == 0, "no command turns the view faster than 240 degrees per second",
              largestRate);
        float deltaMismatch = fmaxf(left.largestDeltaMismatch, right.largestDeltaMismatch);
        check(deltaMismatch < 0.001f, "delta_angles changes with the view", deltaMismatch);
        // A switch is corrected at 150 degrees per second (7.5 per snapshot)
        // while the target itself keeps turning with the strafe.
        float largestSnapshotStep = fmaxf(left.largestSnapshotViewStep, right.largestSnapshotViewStep);
        check(largestSnapshotStep < 10.0f, "no snapshot moves the view 10 degrees or more",
              largestSnapshotStep);
        int settled = left.settledCommands + right.settledCommands;
        int matches = left.settledMatches + right.settledMatches;
        check(matches * 10 >= settled * 9,
              "once the view has turned, the client's own prediction matches 90% of commands",
              settled > 0 ? double(matches) / settled : 0);
    }
    opencj_initMovement(TEST_CLIENT_NUM);
}

static float fullMovementSpeed(const playerState_t &start, int side, int frameRate,
                               bool autostrafe)
{
    int frameMs = frameRate == 333 ? 3 : (frameRate == 250 ? 4 : 8);
    opencj_initMovement(TEST_CLIENT_NUM);
    opencj_autoStrafeSetEnabled(TEST_CLIENT_NUM, autostrafe);
    playerState_t state = start;
    usercmd_t previous = makeCommand(FULL_KEY_INPUT, -side * FULL_KEY_INPUT);
    previous.serverTime = state.commandTime;
    for (int elapsedMs = 0; elapsedMs < 48; elapsedMs += frameMs)
    {
        runCommand(state, previous, FULL_KEY_INPUT, -side * FULL_KEY_INPUT, frameMs,
                   start.viewangles[1]);
    }
    opencj_initMovement(TEST_CLIENT_NUM);
    return horizontalSpeed(state);
}

// With autostrafe steering, AutoFPS must pick the frame rate that gains most
// when autostrafe flies the next 48 ms, measured with full Pmove.
static void checkAutoFpsUsesAutostrafe()
{
    const float speeds[] = {250, 320, 450, 600};
    const int sides[] = {AUTOSTRAFE_LEFT, AUTOSTRAFE_RIGHT};
    const int frameRates[] = {333, 250, 125};
    int cells = 0;
    int excessiveLoss = 0;
    int differsFromView = 0;
    float largestLoss = 0;
    for (float speed : speeds)
    {
        for (int heading = 0; heading < 90; heading += 5)
        {
            for (int side : sides)
            {
                // The still view points far from any good strafe angle.
                playerState_t start = makeFlyingState(speed, float(heading), float(heading - 60));
                float frameRateSpeeds[3];
                float best = 0;
                for (int index = 0; index < 3; ++index)
                {
                    frameRateSpeeds[index] = fullMovementSpeed(start, side, frameRates[index], true);
                    best = fmaxf(best, frameRateSpeeds[index]);
                }
                usercmd_t command = makeCommand(FULL_KEY_INPUT, -side * FULL_KEY_INPUT);
                command.serverTime = start.commandTime;
                AutoFpsController controller = {};
                int chosen = opencj_autoFpsUpdateController(&controller, &start, &command, 0, NULL,
                                                            AUTO_FPS_STEERING_AUTOSTRAFE);
                AutoFpsController viewController = {};
                int viewChoice = opencj_autoFpsUpdateController(&viewController, &start, &command,
                                                                0, NULL, AUTO_FPS_STEERING_VIEW);
                float chosenSpeed = 0;
                for (int index = 0; index < 3; ++index)
                {
                    if (frameRates[index] == chosen)
                    {
                        chosenSpeed = frameRateSpeeds[index];
                    }
                }
                float loss = best - chosenSpeed;
                ++cells;
                differsFromView += chosen != viewChoice;
                largestLoss = fmaxf(largestLoss, loss);
                // AutoFPS keeps 250 unless another cap is 0.5 units/s faster.
                if (loss > 1.0f)
                {
                    ++excessiveLoss;
                    Plugin_Printf("TUTORIAL AUTOSTRAFE autofps loss speed=%.0f heading=%d side=%d "
                                  "chosen=%d 333=%.1f 250=%.1f 125=%.1f\n",
                                  speed, heading, side, chosen, frameRateSpeeds[0],
                                  frameRateSpeeds[1], frameRateSpeeds[2]);
                }
            }
        }
    }
    Plugin_Printf("TUTORIAL AUTOSTRAFE autofps cells=%d excessive=%d largest_loss=%.3f "
                  "differs_from_view=%d\n",
                  cells, excessiveLoss, largestLoss, differsFromView);
    check(excessiveLoss == 0, "AutoFPS picks the frame rate autostrafe gains most with",
          excessiveLoss);
    check(differsFromView > 0, "autostrafe steering changes some AutoFPS choices", differsFromView);
}

static double elapsedMicroseconds(const timespec &start, const timespec &end)
{
    return (end.tv_sec - start.tv_sec) * 1e6 + (end.tv_nsec - start.tv_nsec) / 1e3;
}

// Autostrafe runs in every air command of a tutorial player, and AutoFPS runs
// it for every predicted frame. Report the cost and keep it bounded.
static void checkCost()
{
    const int choiceCalls = 20000;
    const int controllerCalls = 2000;
    playerState_t state = makeFlyingState(450, 30, 0);
    pml_t frame;
    memset(&frame, 0, sizeof(frame));
    frame.msec = 8;
    frame.frametime = 0.008f;
    float wishDirection[3];
    timespec start;
    timespec end;
    clock_gettime(CLOCK_MONOTONIC, &start);
    for (int call = 0; call < choiceCalls; ++call)
    {
        state.velocity[0] = float(300 + call % 300);
        opencj_autoStrafeChooseWishDirection(&state, &frame, PLAYER_SPEED, AUTOSTRAFE_LEFT, NULL,
                                             wishDirection, NULL);
    }
    clock_gettime(CLOCK_MONOTONIC, &end);
    double choiceMicroseconds = elapsedMicroseconds(start, end) / choiceCalls;

    usercmd_t command = makeCommand(FULL_KEY_INPUT, -FULL_KEY_INPUT);
    AutoFpsController controller = {};
    clock_gettime(CLOCK_MONOTONIC, &start);
    for (int call = 0; call < controllerCalls; ++call)
    {
        state.commandTime += 3;
        command.serverTime = state.commandTime;
        state.velocity[0] = float(300 + call % 300);
        opencj_autoFpsUpdateController(&controller, &state, &command, 100, NULL,
                                       AUTO_FPS_STEERING_AUTOSTRAFE);
    }
    clock_gettime(CLOCK_MONOTONIC, &end);
    double controllerMicroseconds = elapsedMicroseconds(start, end) / controllerCalls;
    Plugin_Printf("TUTORIAL AUTOSTRAFE cost choice=%.2fus autofps_update=%.1fus\n",
                  choiceMicroseconds, controllerMicroseconds);
    // At 333 commands per second, 300 us per command would be a tenth of a core.
    check(choiceMicroseconds < 20, "one wish-direction choice costs under 20 us",
          choiceMicroseconds);
    check(controllerMicroseconds < 300, "one AutoFPS update with autostrafe costs under 300 us",
          controllerMicroseconds);
}

static void runTests()
{
    weaponIndex = G_GetWeaponIndexForName("deserteagle_mp");
    check(weaponIndex > 0, "full-Pmove tests have their precached weapon", weaponIndex);
    if (weaponIndex > 0)
    {
        checkKeySides();
        checkEnableState();
        checkUnchangedMovement();
        checkBestAngleAgainstFullMovement();
        checkHeldStrafes();
        checkAutoFpsUsesAutostrafe();
        checkCost();
    }
    opencj_initMovement(TEST_CLIENT_NUM);
    opencj_initMovement(PREDICTION_CLIENT_NUM);
    Plugin_Printf("TUTORIAL AUTOSTRAFE COMPLETE failures=%d checks=%d\n", failures, checks);
}

extern "C" int OnInit()
{
    return 0;
}

extern "C" void OnInfoRequest(pluginInfo_t *info)
{
    memset(info, 0, sizeof(*info));
    info->handlerVersion.major = PLUGIN_HANDLER_VERSION_MAJOR;
    strcpy(info->fullName, "OpenCJ tutorial autostrafe test");
    info->pluginVersion.major = 1;
}

// Waits until the map runs so the engine's movement tables are initialized.
extern "C" void OnFrame()
{
    static int framesRunning = 0;
    static bool testsDone = false;
    if (testsDone || Plugin_Cvar_VariableIntegerValue("sv_running") == 0)
    {
        return;
    }
    ++framesRunning;
    if (framesRunning < 20)
    {
        return;
    }
    testsDone = true;
    runTests();
}
