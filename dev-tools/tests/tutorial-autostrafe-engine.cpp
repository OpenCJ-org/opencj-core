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
// oracle finds, and never turn the velocity towards the other side. The one
// exception: close to an axis where no view gains, autostrafe keeps turning
// onto it instead of standing still, giving up at most the sideways part of
// the speed (see checkStrafeCrossesAxisAtSpeed).
static void checkBestAngleAgainstFullMovement()
{
    const float speeds[] = {250, 320, 450, 600, 900};
    const float headings[] = {0, 10, 25, 45, 60, 80, 89, 137, 223, 301};
    const int frameDurations[] = {3, 4, 5, 8};
    const int sides[] = {AUTOSTRAFE_LEFT, AUTOSTRAFE_RIGHT};
    int cells = 0;
    int belowOracle = 0;
    int crossings = 0;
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
                    float startSpeed = horizontalSpeed(start);
                    float sidewaysSpeed = startSpeed - fmaxf(fabsf(start.velocity[0]),
                                                             fabsf(start.velocity[1]));
                    bool crossingInstead = oracleSpeed <= startSpeed && turnTowardsSide > 0 &&
                                           oracleSpeed - autoSpeed <= sidewaysSpeed;
                    if (autoSpeed < oracleSpeed && crossingInstead)
                    {
                        ++crossings;
                    }
                    else if (autoSpeed < oracleSpeed)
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
    Plugin_Printf("TUTORIAL AUTOSTRAFE oracle cells=%d below=%d crossings=%d above=%d "
                  "largest_deficit=%.3f mean_gain=%.4f\n",
                  cells, belowOracle, crossings, aboveOracle, largestDeficit, totalGain / cells);
    check(collisions == 0, "oracle cells fly free of the map", collisions);
    check(belowOracle == 0,
          "every command gains at least the best sampled view, except turning onto a near axis "
          "where no view gains",
          belowOracle);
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
    // View turn against the held side, and when it last happened.
    float wrongWayDegrees;
    int lastWrongWayMs;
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
        float wholeStep = wrapDegrees(state.viewangles[1] - beforeCommand.viewangles[1]);
        if (wholeStep * side < 0)
        {
            run.wrongWayDegrees += -wholeStep * side;
            run.lastWrongWayMs = elapsedMs + frameMs;
        }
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

        Plugin_Printf("TUTORIAL AUTOSTRAFE switch frame=%d right_wrong_way=%.2f until=%d "
                      "left_wrong_way=%.2f until=%d\n",
                      frameMs, right.wrongWayDegrees, right.lastWrongWayMs, left.wrongWayDegrees,
                      left.lastWrongWayMs);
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
        // Switching W+A to W+D must never turn the view further towards W+A.
        float wrongWay = fmaxf(left.wrongWayDegrees, right.wrongWayDegrees);
        check(wrongWay < 0.5f, "the view never turns against the held keys", wrongWay);
        int settled = left.settledCommands + right.settledCommands;
        int matches = left.settledMatches + right.settledMatches;
        check(matches * 10 >= settled * 9,
              "once the view has turned, the client's own prediction matches 90% of commands",
              settled > 0 ? double(matches) / settled : 0);
    }
    opencj_initMovement(TEST_CLIENT_NUM);
}

// With client turning the server changes delta_angles only for a side
// switch's snap: within a strafe the client turns its own view, which arrives
// in the command angles.
// The largest change of a target's turn rate from one 50 ms snapshot interval
// to the next, given its yaw after every command of a held strafe.
static float largestSnapshotRateChange(const float *targetYaws, int count, int frameMs)
{
    int commandsPerSnapshot = SNAPSHOT_MS / frameMs;
    float largestChange = 0;
    float previousRate = 0;
    bool hasPreviousRate = false;
    for (int end = commandsPerSnapshot; end < count; end += commandsPerSnapshot)
    {
        int start = end - commandsPerSnapshot;
        float rate = wrapDegrees(targetYaws[end] - targetYaws[start]) /
                     (commandsPerSnapshot * frameMs * 0.001f);
        if (hasPreviousRate)
        {
            largestChange = fmaxf(largestChange, fabsf(rate - previousRate));
        }
        previousRate = rate;
        hasPreviousRate = true;
    }
    return largestChange;
}

// The client turns at one rate per snapshot interval, so its view can only be
// as even as the target it follows. In a held strafe the steering choice (the
// fastest rounded range) moves from command to command; the textbook angle
// moves with the velocity alone (demo "mismatch2": the view turned unevenly,
// stopped and went back).
static void checkClientTurnTargetIsSmooth()
{
    const int frameDurations[] = {3, 8};
    const int maxCommands = 400;
    for (int frameMs : frameDurations)
    {
        opencj_initMovement(TEST_CLIENT_NUM);
        opencj_autoStrafeSetEnabled(TEST_CLIENT_NUM, true);
        playerState_t state = makeFlyingState(320, 0, 0);
        usercmd_t previous = makeCommand(FULL_KEY_INPUT, -FULL_KEY_INPUT);
        previous.serverTime = state.commandTime;
        pml_t frame;
        memset(&frame, 0, sizeof(frame));
        frame.msec = frameMs;
        frame.frametime = frameMs * 0.001f;
        float steeringTargets[maxCommands];
        float textbookTargets[maxCommands];
        int count = 0;
        for (int elapsedMs = 0; elapsedMs < 1000 && count < maxCommands; elapsedMs += frameMs)
        {
            float wishDirection[3];
            float steeringDirection[3];
            float offset = 0;
            bool chosen = opencj_autoStrafeChooseWishDirection(
                &state, &frame, PLAYER_SPEED, AUTOSTRAFE_LEFT, NULL, wishDirection,
                steeringDirection);
            bool textbook = opencj_autoStrafeClientViewOffset(&state, &frame, PLAYER_SPEED, &offset);
            float headingBefore = velocityYawDegrees(state);
            runCommand(state, previous, FULL_KEY_INPUT, -FULL_KEY_INPUT, frameMs, 0);
            float headingAfter = velocityYawDegrees(state);
            if (!chosen || !textbook)
            {
                continue;
            }
            float headingTurn = wrapDegrees(headingAfter - headingBefore);
            steeringTargets[count] =
                atan2f(steeringDirection[1], steeringDirection[0]) * DEGREES_PER_RADIAN +
                headingTurn - 45.0f;
            textbookTargets[count] = headingAfter + offset * DEGREES_PER_RADIAN - 45.0f;
            ++count;
        }
        float steeringChange = largestSnapshotRateChange(steeringTargets, count, frameMs);
        float textbookChange = largestSnapshotRateChange(textbookTargets, count, frameMs);
        Plugin_Printf("TUTORIAL AUTOSTRAFE target frame=%d snapshot_rate_change steering=%.1f "
                      "textbook=%.1f\n",
                      frameMs, steeringChange, textbookChange);
        // 2026-12-04: steering 36 at 3 ms and 234 at 8 ms, textbook 2 and 9;
        // at 8 ms the rounded velocity alone moves the heading unevenly.
        check(textbookChange < 10.0f && textbookChange * 3 < steeringChange,
              "the client-turned view's target changes its turn rate by under 10 degrees per "
              "second between snapshots in a held strafe, a third of the steering choice's",
              textbookChange);
    }
    opencj_initMovement(TEST_CLIENT_NUM);
}

static void checkClientTurnKeepsDeltaAngles()
{
    opencj_initMovement(TEST_CLIENT_NUM);
    opencj_autoStrafeSetEnabled(TEST_CLIENT_NUM, true);
    opencj_autoStrafeSetClientTurn(TEST_CLIENT_NUM, true);
    check(opencj_autoStrafeIsClientTurn(TEST_CLIENT_NUM), "client turning can be switched on", 0);
    playerState_t state = makeFlyingState(400, 20, 20);
    usercmd_t previous = makeCommand(FULL_KEY_INPUT, -FULL_KEY_INPUT);
    previous.serverTime = state.commandTime;
    float largestDeltaChange = 0;
    int speedLosses = 0;
    float startSpeed = horizontalSpeed(state);
    for (int command = 0; command < 100; ++command)
    {
        float speedBefore = horizontalSpeed(state);
        float deltaBefore = state.delta_angles[1];
        runCommand(state, previous, FULL_KEY_INPUT, -FULL_KEY_INPUT, 4, 20);
        opencj_observeMovement(&state, &previous);
        largestDeltaChange = fmaxf(largestDeltaChange, fabsf(state.delta_angles[1] - deltaBefore));
        speedLosses += horizontalSpeed(state) < speedBefore;
    }
    check(largestDeltaChange == 0, "client turning leaves delta_angles alone", largestDeltaChange);
    check(speedLosses == 0 && horizontalSpeed(state) > startSpeed,
          "client turning keeps the server's best acceleration", horizontalSpeed(state) - startSpeed);
    opencj_autoStrafeSetEnabled(TEST_CLIENT_NUM, false);
    check(!opencj_autoStrafeIsClientTurn(TEST_CLIENT_NUM), "disabling autostrafe ends client turning",
          0);
    opencj_initMovement(TEST_CLIENT_NUM);
}

struct TurnSimulation
{
    // Before the switch the controller still learns the client's delay.
    float firstSettledError;
    float settledError;
    int settledErrorTime;
    float overshoot;
    // How far the view is from the target at the end, about a second after
    // the switch.
    float finalError;
    // From the switch until the view first comes within 3 degrees of the
    // target, the delay before it starts included (-1: never).
    int switchMs;
    float largestRate;
    // Within the second strafe once settled (the first also learns the
    // client's delays): how far the client's rate went up and down beyond
    // its net change (0 when it only ever eases towards the target's rate),
    // and frames turned against the held side.
    float rateWobble;
    int reversedFrames;
    int sends;
    bool unresponsive;
    float applyDelayMs;
    // Side switch snaps: how many, and the largest in degrees.
    int snaps;
    float largestSnap;
    // In the first strafe: frames turned against the held side, the fastest
    // such turn, and frames without turning once the view had started to turn.
    int firstReversedFrames;
    float largestBackRate;
    int firstStoppedFrames;
    float errorBeforeSwitch;
    // Milliseconds of the first 400 in which the client's view stood still.
    int takeoffStoppedMs;
};

// A first strafe whose turn slows from 80 to 15 degrees per second when the
// frame rate changes (rounding at 250 FPS turns the velocity slower than at
// 333), as an AutoFPS change does; 0 keeps the plain 50 degrees per second.
static int s_targetRateDropMs = 0;

// A held W+A turning 50 degrees per second, then W+D from 40 degrees lower
// turning back at 40 per second. checkSwitchWithLateRate changes the rates and
// the switch with these.
static float s_leftRatePerMs = 0.05f;
static float s_rightRatePerMs = -0.04f;
static float s_switchJumpDegrees = 40.0f;
// The rate sent this many rates after the switch reaches the client one
// snapshot later than the others (0: none).
static int s_lateRateNumber = 0;
// The keys hold no side for this long before the switch (W alone between
// releasing one strafe key and pressing the other); 0: none.
static int s_keyGapMs = 0;
// The rate the client's turn starts at (its start commands' cl_yawspeed).
static float s_startTurnRate = 0;
// The second strafe keeps the first side (no key switch): a wall turned the
// velocity, and the target, by s_switchJumpDegrees at the switch time.
static bool s_contactKeepsSide = false;
// The flight met a wall: side switches swing instead of snapping
// (AutoStrafeTurnController::swingsSwitches).
static bool s_switchSwingsAtWall = false;

static float simulatedTarget(int timeMs, int *side)
{
    if (s_switchJumpDegrees != 40.0f || s_leftRatePerMs != 0.05f || s_rightRatePerMs != -0.04f)
    {
        if (timeMs < 1000)
        {
            *side = AUTOSTRAFE_LEFT;
            return 30.0f + s_leftRatePerMs * timeMs;
        }
        if (s_contactKeepsSide)
        {
            *side = AUTOSTRAFE_LEFT;
            return 30.0f + s_leftRatePerMs * timeMs - s_switchJumpDegrees;
        }
        *side = AUTOSTRAFE_RIGHT;
        return 30.0f + s_leftRatePerMs * 1000 - s_switchJumpDegrees +
               s_rightRatePerMs * (timeMs - 1000);
    }
    if (timeMs < 1000)
    {
        *side = AUTOSTRAFE_LEFT;
        if (s_targetRateDropMs > 0)
        {
            float before = 0.08f * fminf(float(timeMs), float(s_targetRateDropMs));
            return 30.0f + before + 0.015f * fmaxf(0.0f, float(timeMs - s_targetRateDropMs));
        }
        return 30.0f + 0.05f * timeMs;
    }
    *side = AUTOSTRAFE_RIGHT;
    return 40.0f - 0.04f * (timeMs - 1000);
}

// The view target moves with the velocity's direction, which the engine rounds
// with the velocity every command: up to about 0.1 degrees either way.
static float targetRoundingNoise(int commandTime)
{
    unsigned hash = unsigned(commandTime) * 2654435761u;
    return (float((hash >> 16) % 201) - 100.0f) * 0.001f;
}

// A client that turns its view by cl_yawspeed every millisecond, in the clock
// of its command times; each command is one frame, turned at the rate set
// when the frame starts. The server reads a command half a ping after it was
// made; a rate chosen for it leaves at once with its own snapshot and reaches
// the client half a ping later, a ping after the command, or lateApplyMs after
// that for a client that acts on it later. jitterMs adds 0..jitterMs more,
// varying from rate to rate, as network jitter does. The client acts on it
// only when its clock reaches the next snapshot time, every 50 ms at a fixed
// phase (demos "mismatch" and "mismatch2").
// A side switch's snap changes delta_angles: the server reads every later
// command with it at once, and the client's view jumps by it when the snapshot
// that carries it (with the new rate) takes effect.
// startViewOffset starts the view that far from the target (positive: ahead
// in the held direction, as when the mouse kept turning after takeoff).
// frameChangeMs switches the client's frame time (3 <-> 4 ms) then, together
// with the target's slower turn (s_targetRateDropMs).
static TurnSimulation simulateClientTurn(int pingMs, int frameMs, int lateApplyMs,
                                         int jitterMs = 0, float startViewOffset = 0,
                                         int frameChangeMs = 0)
{
    s_targetRateDropMs = frameChangeMs;
    int changedFrameMs = frameMs == 3 ? 4 : 3;
    const int durationMs = 2000;
    const int maxDeliveries = 256;
    const int maxCommands = 1024;
    AutoStrafeTurnController controller;
    opencj_autoStrafeStartTurnRate(&controller, s_startTurnRate, 0);
    controller.swingsSwitches = s_switchSwingsAtWall;
    controller.applyDelayMs = float(pingMs);
    controller.slotLeadMs = pingMs + 8.0f;
    // The client acts on a rate at its next snapshot time, at some phase of
    // the 50 ms cycle in its clock.
    int slotPhaseMs = (pingMs * 3 + frameMs * 7 + lateApplyMs + 200) % SNAPSHOT_MS;
    unsigned jitterState = 12345;
    int deliveryTimes[maxDeliveries];
    float deliveryRates[maxDeliveries];
    float deliverySnaps[maxDeliveries];
    int deliveryCount = 0;
    // delta_angles as the server uses it and as the client's view shows it.
    float serverDelta = 0;
    float clientDelta = 0;
    int nextDelivery = 0;
    int commandTimes[maxCommands];
    float commandViews[maxCommands];
    int commandCount = 0;
    int nextCommand = 0;
    int ratesAfterSwitch = 0;
    float clientRate = s_startTurnRate;
    float view = 30.0f + startViewOffset;
    int frameStart = 0;
    int frameEnd = frameMs;
    bool firstTurnStarted = false;
    bool hasSettledRate = false;
    float firstSettledRate = 0;
    float lastSettledRate = 0;
    float rateVariation = 0;
    // A view that overshot a switch by more than 6 degrees turns back; that
    // turn, until the client stops turning back (about a ping after the server
    // stopped it), is not a reversal within a strafe.
    bool turningBack = false;
    TurnSimulation result = {};
    result.switchMs = -1;
    for (int timeMs = 1; timeMs < durationMs + pingMs + 2 * SNAPSHOT_MS; ++timeMs)
    {
        // A client frame turns at the rate set when it starts; each command is one frame.
        bool frameStarts = timeMs - 1 == frameStart;
        while (frameStarts && nextDelivery < deliveryCount && deliveryTimes[nextDelivery] <= timeMs)
        {
            clientRate = deliveryRates[nextDelivery];
            clientDelta += deliverySnaps[nextDelivery];
            ++nextDelivery;
        }
        view += clientRate * 0.001f;
        if (timeMs == frameEnd)
        {
            if (timeMs < durationMs && commandCount < maxCommands)
            {
                commandTimes[commandCount] = timeMs;
                // Commands carry angles in 65536ths of a turn.
                commandViews[commandCount] = roundf(view * 65536.0f / 360.0f) * 360.0f / 65536.0f;
                ++commandCount;
            }
            frameStart = timeMs;
            frameEnd = timeMs + (frameChangeMs > 0 && timeMs >= frameChangeMs ? changedFrameMs
                                                                              : frameMs);
        }
        // The server reads a command when its own clock is a ping past the
        // command's time, which is half a ping past the client's clock.
        while (nextCommand < commandCount && commandTimes[nextCommand] + pingMs / 2 <= timeMs)
        {
            int commandTime = commandTimes[nextCommand];
            int side = 0;
            float target = simulatedTarget(commandTime, &side) + targetRoundingNoise(commandTime);
            float rate = 0;
            bool hasTarget = !(s_keyGapMs > 0 && commandTime >= 1000 - s_keyGapMs && commandTime < 1000);
            bool sent = opencj_autoStrafeUpdateTurnRate(&controller, hasTarget, side, target,
                                                        commandViews[nextCommand] + serverDelta,
                                                        commandTime, commandTime, &rate);
            float snap = opencj_autoStrafeTakeSnap(&controller);
            serverDelta += snap;
            result.largestSnap = fmaxf(result.largestSnap, fabsf(snap));
            result.snaps += snap != 0;
            if (sent && deliveryCount < maxDeliveries)
            {
                int jitter = 0;
                if (jitterMs > 0)
                {
                    jitterState = jitterState * 1103515245u + 12345u;
                    jitter = int((jitterState >> 16) % unsigned(jitterMs + 1));
                }
                // Reliable commands keep their order.
                int delivery = commandTime + pingMs + lateApplyMs + jitter;
                if (commandTime >= 1000 && ++ratesAfterSwitch == s_lateRateNumber)
                {
                    delivery += SNAPSHOT_MS;
                }
                delivery += (slotPhaseMs - delivery % SNAPSHOT_MS + SNAPSHOT_MS) % SNAPSHOT_MS;
                if (deliveryCount > 0 && delivery < deliveryTimes[deliveryCount - 1])
                {
                    delivery = deliveryTimes[deliveryCount - 1];
                }
                deliveryTimes[deliveryCount] = delivery;
                deliveryRates[deliveryCount] = rate;
                deliverySnaps[deliveryCount] = snap;
                ++deliveryCount;
                opencj_autoStrafeMarkTurnRateSent(&controller, rate, commandTime);
                result.largestRate = fmaxf(result.largestRate, fabsf(rate));
                ++result.sends;
            }
            ++nextCommand;
        }
        if (timeMs >= durationMs)
        {
            continue;
        }
        int side = 0;
        float error = wrapDegrees(view + clientDelta - simulatedTarget(timeMs, &side));
        if (timeMs < 1000)
        {
            if (clientRate * side < 0)
            {
                ++result.firstReversedFrames;
                result.largestBackRate = fmaxf(result.largestBackRate, fabsf(clientRate));
            }
            firstTurnStarted = firstTurnStarted || clientRate * side > 0;
            result.firstStoppedFrames += firstTurnStarted && clientRate == 0;
            result.errorBeforeSwitch = fabsf(error);
        }
        result.takeoffStoppedMs += timeMs < 400 && clientRate == 0;
        // No turn can start before a change has gone to the server and back.
        int settleMs = pingMs + (lateApplyMs > 0 ? lateApplyMs : 0) + 300;
        bool settled = (timeMs >= settleMs && timeMs < 1000) || timeMs >= 1000 + settleMs;
        // A switch swings like a hand on a mouse, its rate up and then down:
        // the wobble counts only once it is over, which at high ping can be
        // after settleMs.
        bool switchOver = result.switchMs >= 0 && timeMs >= 1000 + result.switchMs + 100;
        if (settled && timeMs >= 1000 && switchOver)
        {
            if (!hasSettledRate)
            {
                hasSettledRate = true;
                firstSettledRate = clientRate;
                lastSettledRate = clientRate;
            }
            rateVariation += fabsf(clientRate - lastSettledRate);
            lastSettledRate = clientRate;
            result.rateWobble = rateVariation - fabsf(lastSettledRate - firstSettledRate);
            const float overshootTurnedBackDegrees = 6.0f;
            float leadDegrees = error * side;
            if (leadDegrees > overshootTurnedBackDegrees)
            {
                turningBack = true;
            }
            else if (clientRate * side >= 0)
            {
                turningBack = false;
            }
            result.reversedFrames += clientRate * side < 0 && !turningBack;
        }
        if (settled && timeMs < 1000)
        {
            result.firstSettledError = fmaxf(result.firstSettledError, fabsf(error));
        }
        else if (settled && fabsf(error) > result.settledError)
        {
            result.settledError = fabsf(error);
            result.settledErrorTime = timeMs;
        }
        if (timeMs >= 1000 && timeMs < 1000 + settleMs)
        {
            // After the switch the view turns down towards the target; going
            // below it is overshoot.
            result.overshoot = fmaxf(result.overshoot, -error);
        }
        if (timeMs >= 1000 && result.switchMs < 0 && fabsf(error) < 3.0f)
        {
            result.switchMs = timeMs - 1000;
        }
        result.finalError = fabsf(error);
    }
    result.unresponsive = controller.unresponsive;
    result.applyDelayMs = controller.applyDelayMs;
    s_targetRateDropMs = 0;
    return result;
}

// The user's complaint (demo autostrafepls, 2026-12-08): now and then a
// switch overshot very far. A swing's slowing rate that reached the client a
// snapshot late kept it turning fast, and with the sides turning at different
// speeds (80 and 20 degrees per second here) the swing also aimed too far: 78
// degrees in this case (simulation, 2026-12-10). A switch now sets the view
// directly, so a late rate only shifts when the new side's turn starts.
static void checkSwitchWithLateRate()
{
    s_leftRatePerMs = 0.08f;
    s_rightRatePerMs = -0.02f;
    s_switchJumpDegrees = 60.0f;
    float largestOvershoot = 0;
    const int lateRateNumbers[] = {1, 2, 3};
    for (int lateRateNumber : lateRateNumbers)
    {
        s_lateRateNumber = lateRateNumber;
        TurnSimulation run = simulateClientTurn(100, 4, -40, 60);
        Plugin_Printf("TUTORIAL AUTOSTRAFE late rate %d: overshoot=%.2f final=%.2f switch_ms=%d "
                      "snaps=%d snap=%.1f\n",
                      lateRateNumber, run.overshoot, run.finalError, run.switchMs, run.snaps,
                      run.largestSnap);
        largestOvershoot = fmaxf(largestOvershoot, run.overshoot);
    }
    s_leftRatePerMs = 0.05f;
    s_rightRatePerMs = -0.04f;
    s_switchJumpDegrees = 40.0f;
    s_lateRateNumber = 0;
    check(largestOvershoot < 10.0f,
          "a switch whose rates reach the client a snapshot late overshoots by under 10 degrees",
          largestOvershoot);
}


// Demo autorpg_noheight (2026-12-16): a wall behind a bounce turned the
// velocity 47 degrees against the held side in one command, and the view crept
// after the new target at the overshoot limit. It must snap as for a switch.
// A wall's jump of the target and a side switch in a flight that met a wall
// swing the view there like a hand on a mouse: no instant change, at most 750
// degrees per second, done within a ping and a few snapshots, ending close to
// the target. 47 degrees against the held side: demo autorpg_noheight; 100:
// demo viewangle_weird (2026-12-17), which a snap changed in an instant.
static void checkWallContactSwings()
{
    const float jumps[] = {47.0f, 100.0f};
    const int pings[] = {0, 50, 100};
    int snaps = 0;
    int slowestMs = 0;
    float largestOvershoot = 0;
    float largestRate = 0;
    float largestFinalError = 0;
    s_contactKeepsSide = true;
    for (float jumpDegrees : jumps)
    {
        s_switchJumpDegrees = jumpDegrees;
        for (int pingMs : pings)
        {
            TurnSimulation run = simulateClientTurn(pingMs, 3, 0, 20);
            Plugin_Printf("TUTORIAL AUTOSTRAFE wall %.0f ping=%d: snaps=%d overshoot=%.2f "
                          "switch_ms=%d rate=%.0f final=%.2f\n",
                          jumpDegrees, pingMs, run.snaps, run.overshoot, run.switchMs,
                          run.largestRate, run.finalError);
            snaps += run.snaps;
            slowestMs = run.switchMs < 0 ? 10000 : (run.switchMs > slowestMs ? run.switchMs : slowestMs);
            largestOvershoot = fmaxf(largestOvershoot, run.overshoot);
            largestRate = fmaxf(largestRate, run.largestRate);
            largestFinalError = fmaxf(largestFinalError, fabsf(run.finalError));
        }
    }
    s_contactKeepsSide = false;
    s_switchJumpDegrees = 40.0f;
    s_switchSwingsAtWall = true;
    for (int pingMs : pings)
    {
        TurnSimulation run = simulateClientTurn(pingMs, 3, 0, 20);
        Plugin_Printf("TUTORIAL AUTOSTRAFE wall switch ping=%d: snaps=%d overshoot=%.2f "
                      "switch_ms=%d rate=%.0f final=%.2f\n",
                      pingMs, run.snaps, run.overshoot, run.switchMs, run.largestRate,
                      run.finalError);
        snaps += run.snaps;
        slowestMs = run.switchMs < 0 ? 10000 : (run.switchMs > slowestMs ? run.switchMs : slowestMs);
        largestOvershoot = fmaxf(largestOvershoot, run.overshoot);
        largestRate = fmaxf(largestRate, run.largestRate);
        largestFinalError = fmaxf(largestFinalError, fabsf(run.finalError));
    }
    s_switchSwingsAtWall = false;
    check(snaps == 0, "a wall's turn of the target swings the view instead of snapping it", snaps);
    check(slowestMs <= 400,
          "the wall swing comes within 3 degrees of the target within 400 ms, ping included",
          slowestMs);
    check(largestOvershoot <= 6.0f && largestFinalError <= 2.0f,
          "the wall swing overshoots at most 6 degrees and settles on the target",
          fmaxf(largestOvershoot, largestFinalError));
    check(largestRate <= 750.0f, "the wall swing turns at most 750 degrees per second", largestRate);
}

// Demo "overstrafe" (2026-12-10): every switch went through 75-100 ms of W
// alone, and the controller took the new side for a new takeoff: no snap, a
// swing, and one switch overshot 15 degrees.
static void checkSwitchAfterKeyGap()
{
    s_keyGapMs = 100;
    const int pings[] = {0, 50, 100};
    int switchesWithoutSnap = 0;
    float largestOvershoot = 0;
    for (int pingMs : pings)
    {
        TurnSimulation run = simulateClientTurn(pingMs, 3, 0, 20);
        Plugin_Printf("TUTORIAL AUTOSTRAFE key gap ping=%d: snaps=%d snap=%.1f overshoot=%.2f "
                      "switch_ms=%d\n",
                      pingMs, run.snaps, run.largestSnap, run.overshoot, run.switchMs);
        switchesWithoutSnap += run.snaps == 0;
        largestOvershoot = fmaxf(largestOvershoot, run.overshoot);
    }
    s_keyGapMs = 0;
    check(switchesWithoutSnap == 0 && largestOvershoot < 3.0f,
          "a switch through 100 ms of W alone still snaps and overshoots by under 3 degrees",
          largestOvershoot + 100.0f * switchesWithoutSnap);
}

// Demo "overstrafe" (2026-12-10): at every takeoff the mouse had turned the
// view a few degrees past the target, and the client-turned view then stood
// still for 75-180 ms. Started at the strafe's own rate, it must keep turning
// (slower, until the target catches up) and never turn back.
static void checkTakeoffKeepsTurning()
{
    s_startTurnRate = 50.0f;
    const int pings[] = {0, 50, 100};
    int largestStoppedMs = 0;
    int reversedFrames = 0;
    for (int pingMs : pings)
    {
        TurnSimulation run = simulateClientTurn(pingMs, 3, 0, 0, 8);
        Plugin_Printf("TUTORIAL AUTOSTRAFE takeoff 8 ahead ping=%d: stopped_ms=%d reversed=%d "
                      "settled_error=%.2f\n",
                      pingMs, run.takeoffStoppedMs, run.firstReversedFrames, run.firstSettledError);
        largestStoppedMs = largestStoppedMs > run.takeoffStoppedMs ? largestStoppedMs
                                                                   : run.takeoffStoppedMs;
        reversedFrames += run.firstReversedFrames;
    }
    s_startTurnRate = 0;
    check(largestStoppedMs == 0 && reversedFrames == 0,
          "a takeoff with the view 8 degrees ahead keeps turning without stopping or turning back",
          largestStoppedMs + reversedFrames);
}

static int frameMsForFrameRate(int frameRate)
{
    if (frameRate == 125)
    {
        return 8;
    }
    if (frameRate == 200)
    {
        return 5;
    }
    if (frameRate == 250)
    {
        return 4;
    }
    return 3;
}

// A friend's report (2026-12-10): with AutoFPS on 125 the strafe stopped
// curving and never went on to 333. Running along a map axis at speed no
// direction gains anything, and autostrafe kept the direction that changed
// nothing. It must still turn towards the held side, losing no more than a
// rounding crumb.
// The client-turned view is left up to a degree off its target. From there
// the client's own direction must still gain whenever the server's does: just
// inside the textbook angle the step is shortened and rounds away, so the
// client predicts no gain and each snapshot jumps its speed forward (demos
// "bestdirection" and "textbookangle", 2026-12-10). 125 FPS is left out: its
// coarse rounding stalls a share of commands at any view.
static void checkClientViewStaysOffTheEdge()
{
    const int frameRates[] = {250, 333};
    const float viewErrors[] = {-1.0f, -0.5f, 0.5f, 1.0f};
    int samples = 0;
    int stalls = 0;
    opencj_initMovement(TEST_CLIENT_NUM);
    for (int frameRate : frameRates)
    {
        int frameMs = frameMsForFrameRate(frameRate);
        pml_t frame;
        memset(&frame, 0, sizeof(frame));
        frame.msec = frameMs;
        frame.frametime = frameMs * 0.001f;
        for (float speed = 350; speed <= 1300; speed += 50)
        {
            for (float heading = 1.3f; heading < 360; heading += 12.2f)
            {
                for (int side = -1; side <= 1; side += 2)
                {
                    playerState_t start = makeFlyingState(speed, heading, 0);
                    float offset = 0;
                    if (!opencj_autoStrafeClientViewOffset(&start, &frame, PLAYER_SPEED, &offset))
                    {
                        continue;
                    }
                    float startSpeed = horizontalSpeed(start);
                    float target = velocityYawDegrees(start) +
                                   side * (offset * DEGREES_PER_RADIAN - 45.0f);
                    for (float error : viewErrors)
                    {
                        opencj_autoStrafeSetEnabled(TEST_CLIENT_NUM, false);
                        float predicted = horizontalSpeed(commandResult(
                            start, FULL_KEY_INPUT, -side * FULL_KEY_INPUT, frameMs, target + error));
                        opencj_autoStrafeSetEnabled(TEST_CLIENT_NUM, true);
                        float server = horizontalSpeed(commandResult(
                            start, FULL_KEY_INPUT, -side * FULL_KEY_INPUT, frameMs, target + error));
                        ++samples;
                        stalls += predicted <= startSpeed && server > startSpeed;
                    }
                }
            }
        }
    }
    opencj_initMovement(TEST_CLIENT_NUM);
    float stallShare = samples > 0 ? float(stalls) / samples : 1.0f;
    Plugin_Printf("TUTORIAL AUTOSTRAFE client view off target: %d of %d commands predict no gain\n",
                  stalls, samples);
    // 2026-12-10: 1% with the edge margin, 25-36% with the view's target a
    // quarter degree from the edge.
    check(samples > 0 && stallShare < 0.03f,
          "a client view up to a degree off its target predicts a gain whenever the server gains "
          "(under 3% of commands at 250 and 333 FPS)",
          stallShare);
}

// A jump started without W gets no autostrafe: a player who jumps and only
// then presses movement keys keeps the engine's own air movement until the
// landing. W held on the last command on the ground, or on the jump's own
// command, keeps it (user request, 2026-12-11).
static void checkJumpWithoutForwardIsNotAssisted()
{
    const int frameMs = 3;
    const int worldEntity = GROUND_ENTITY_NONE - 1;
    struct TakeoffCase
    {
        int groundForward;
        int takeoffForward;
        bool assisted;
    };
    const TakeoffCase cases[] = {{0, 0, false},
                                 {FULL_KEY_INPUT, 0, true},
                                 {0, FULL_KEY_INPUT, true},
                                 {FULL_KEY_INPUT, FULL_KEY_INPUT, true}};
    int wrongCases = 0;
    for (const TakeoffCase &takeoff : cases)
    {
        opencj_initMovement(TEST_CLIENT_NUM);
        opencj_autoStrafeSetEnabled(TEST_CLIENT_NUM, true);
        playerState_t ground = makeFlyingState(320, 30, 60);
        ground.groundEntityNum = worldEntity;
        usercmd_t command = makeCommand(takeoff.groundForward, 0);
        command.serverTime = ground.commandTime;
        opencj_observeMovement(&ground, &command);
        playerState_t air = makeFlyingState(320, 30, 60);
        air.commandTime += frameMs;
        command = makeCommand(takeoff.takeoffForward, 0);
        command.serverTime = air.commandTime;
        opencj_observeMovement(&air, &command);
        // W+D with the wish 15 degrees off the velocity: autostrafe gains more.
        float withAutostrafe =
            horizontalSpeed(commandResult(air, FULL_KEY_INPUT, FULL_KEY_INPUT, frameMs, 60.0f));
        bool withoutForward = opencj_jumpStartedWithoutForward(TEST_CLIENT_NUM);
        opencj_autoStrafeSetEnabled(TEST_CLIENT_NUM, false);
        float plain =
            horizontalSpeed(commandResult(air, FULL_KEY_INPUT, FULL_KEY_INPUT, frameMs, 60.0f));
        bool assisted = withAutostrafe > plain;
        Plugin_Printf("TUTORIAL AUTOSTRAFE takeoff ground_w=%d jump_w=%d: speed %.2f plain %.2f "
                      "without_forward=%d\n",
                      takeoff.groundForward != 0, takeoff.takeoffForward != 0, withAutostrafe,
                      plain, withoutForward);
        wrongCases += assisted != takeoff.assisted || withoutForward == takeoff.assisted;
    }
    opencj_initMovement(TEST_CLIENT_NUM);
    check(wrongCases == 0,
          "a jump started without W gets no autostrafe; W on the ground or on the jump keeps it",
          wrongCases);
}

static void checkStrafeTurnsPastAxis()
{
    const int frameRates[] = {125, 250, 333};
    int stuckRates = 0;
    for (int frameRate : frameRates)
    {
        playerState_t state = makeFlyingState(576, 0, 0);
        state.velocity[0] = 576;
        state.velocity[1] = 1;
        opencj_initMovement(TEST_CLIENT_NUM);
        opencj_autoStrafeSetEnabled(TEST_CLIENT_NUM, true);
        usercmd_t previous;
        memset(&previous, 0, sizeof(previous));
        previous.serverTime = state.commandTime;
        float speedBefore = horizontalSpeed(state);
        // W+D turns right (towards negative y); the view points along the axis.
        runCommand(state, previous, FULL_KEY_INPUT, FULL_KEY_INPUT, frameMsForFrameRate(frameRate), 0.0f);
        bool turned = state.velocity[1] < 1.0f;
        // At most a rounding crumb (0.0009 units/s at 250 and 333).
        bool keptSpeed = horizontalSpeed(state) >= speedBefore - 0.01f;
        Plugin_Printf("TUTORIAL AUTOSTRAFE along axis at %d: v=(%.0f %.0f)\n", frameRate,
                      state.velocity[0], state.velocity[1]);
        stuckRates += !(turned && keptSpeed);
    }
    check(stuckRates == 0,
          "along a map axis where nothing gains, W+D still turns the velocity at 125, 250 and 333",
          stuckRates);

    // The whole strafe with AutoFPS choosing the frame rate: from 20 degrees it
    // used to stop on the axis after about 20 degrees of turn.
    playerState_t state = makeFlyingState(450, 20, 20);
    opencj_initMovement(TEST_CLIENT_NUM);
    opencj_autoStrafeSetEnabled(TEST_CLIENT_NUM, true);
    AutoFpsController controller;
    memset(&controller, 0, sizeof(controller));
    usercmd_t previous;
    memset(&previous, 0, sizeof(previous));
    previous.serverTime = state.commandTime;
    int frameRate = 333;
    float turned = 0;
    float lastYaw = velocityYawDegrees(state);
    for (int elapsedMs = 0; elapsedMs < 2500;)
    {
        int frameMs = frameMsForFrameRate(frameRate);
        runCommand(state, previous, FULL_KEY_INPUT, FULL_KEY_INPUT, frameMs, 0.0f);
        elapsedMs += frameMs;
        float yaw = velocityYawDegrees(state);
        turned -= wrapDegrees(yaw - lastYaw);
        lastYaw = yaw;
        int next = opencj_autoFpsUpdateController(&controller, &state, &previous, 0,
                                                  AUTO_FPS_STEERING_AUTOSTRAFE,
                                                  AUTO_FPS_RATES_STANDARD);
        frameRate = next > 0 ? next : 333;
    }
    opencj_initMovement(TEST_CLIENT_NUM);
    Plugin_Printf("TUTORIAL AUTOSTRAFE held W+D from 20 degrees with AutoFPS turned %.1f degrees\n",
                  turned);
    check(turned > 30.0f,
          "a held W+D strafe with AutoFPS keeps curving past the map axis", turned);
}

// The user's demo "fpswheelstuck" (2026-12-10): at about 750 units/s with W+A
// the velocity reached 2 degrees before the +y axis (21, 756). There every
// direction that keeps turning takes one unit off the x component, a loss of
// 0.03-0.07 units/s per command, so none counted as equal to the direction
// that changed nothing; autostrafe kept that one and the strafe stopped for
// good, with the mouse locked by client turning. It must keep turning past the
// axis, where speed rises again. Crossing gives up the sideways part of the
// velocity (51 to 0 at 744: 745.75 to 744 units/s), but no more.
static void checkStrafeCrossesAxisAtSpeed()
{
    struct DemoState
    {
        float velocityX;
        float velocityY;
        float viewYawDegrees;
    };
    // Velocity and view from the demo, 0.4 s apart.
    const DemoState demoStates[] = {{51, 744, 118.6f}, {21, 756, 120.8f}};
    const int frameRates[] = {125, 250, 333};
    const int MAX_CROSSING_MS = 1000;
    // Rounding can cost a little more than the sideways part on the way.
    const float CROSSING_LOSS_MARGIN = 0.5f;
    int stuck = 0;
    for (const DemoState &demo : demoStates)
    {
        for (int frameRate : frameRates)
        {
            int frameMs = frameMsForFrameRate(frameRate);
            playerState_t state = makeFlyingState(0, 0, demo.viewYawDegrees);
            state.velocity[0] = demo.velocityX;
            state.velocity[1] = demo.velocityY;
            opencj_initMovement(TEST_CLIENT_NUM);
            opencj_autoStrafeSetEnabled(TEST_CLIENT_NUM, true);
            usercmd_t previous;
            memset(&previous, 0, sizeof(previous));
            previous.serverTime = state.commandTime;
            float speedBefore = horizontalSpeed(state);
            float lowestSpeed = speedBefore;
            int crossedAtMs = -1;
            for (int elapsedMs = 0; elapsedMs < MAX_CROSSING_MS && crossedAtMs < 0;)
            {
                runCommand(state, previous, FULL_KEY_INPUT, -FULL_KEY_INPUT, frameMs,
                           demo.viewYawDegrees);
                elapsedMs += frameMs;
                lowestSpeed = fminf(lowestSpeed, horizontalSpeed(state));
                if (state.velocity[0] < 0)
                {
                    crossedAtMs = elapsedMs;
                }
            }
            Plugin_Printf("TUTORIAL AUTOSTRAFE W+A from (%.0f %.0f) at %d: crossed the axis after "
                          "%d ms, lowest speed %.2f of %.2f\n",
                          demo.velocityX, demo.velocityY, frameRate, crossedAtMs, lowestSpeed,
                          speedBefore);
            bool crossed = crossedAtMs >= 0;
            bool smallLoss = lowestSpeed >= fabsf(demo.velocityY) - CROSSING_LOSS_MARGIN;
            stuck += !(crossed && smallLoss);
        }
    }
    opencj_initMovement(TEST_CLIENT_NUM);
    check(stuck == 0,
          "at 750 units/s, 2-4 degrees before a map axis where nothing gains, W+A keeps turning "
          "past the axis at 125, 250 and 333, giving up no more than its sideways speed",
          stuck);

    // The rest of that strafe with AutoFPS choosing the frame rate: it must
    // curve on and gain speed again.
    playerState_t state = makeFlyingState(0, 0, 118.6f);
    state.velocity[0] = 51;
    state.velocity[1] = 744;
    opencj_initMovement(TEST_CLIENT_NUM);
    opencj_autoStrafeSetEnabled(TEST_CLIENT_NUM, true);
    AutoFpsController controller;
    memset(&controller, 0, sizeof(controller));
    usercmd_t previous;
    memset(&previous, 0, sizeof(previous));
    previous.serverTime = state.commandTime;
    float speedBefore = horizontalSpeed(state);
    int frameRate = 125;
    float turned = 0;
    float lastYaw = velocityYawDegrees(state);
    for (int elapsedMs = 0; elapsedMs < 2000;)
    {
        int frameMs = frameMsForFrameRate(frameRate);
        runCommand(state, previous, FULL_KEY_INPUT, -FULL_KEY_INPUT, frameMs, 118.6f);
        elapsedMs += frameMs;
        float yaw = velocityYawDegrees(state);
        turned += wrapDegrees(yaw - lastYaw);
        lastYaw = yaw;
        int next = opencj_autoFpsUpdateController(&controller, &state, &previous, 0,
                                                  AUTO_FPS_STEERING_AUTOSTRAFE,
                                                  AUTO_FPS_RATES_STANDARD);
        frameRate = next > 0 ? next : 125;
    }
    opencj_initMovement(TEST_CLIENT_NUM);
    float gained = horizontalSpeed(state) - speedBefore;
    Plugin_Printf("TUTORIAL AUTOSTRAFE held W+A from 744 units/s with AutoFPS turned %.1f degrees, "
                  "speed %+.1f\n",
                  turned, gained);
    check(turned > 10.0f && gained > 0,
          "a held W+A strafe at 750 units/s with AutoFPS curves past the axis and gains speed again",
          turned);
}

// A client without the client mod never turns: the controller must notice
// within a second, so the server turns the view instead.
static void checkUnresponsiveClient()
{
    AutoStrafeTurnController controller;
    opencj_autoStrafeStartTurnRate(&controller, 0, 0);
    int sends = 0;
    int noticedAt = -1;
    for (int commandTime = 1; commandTime < 2000; commandTime += 4)
    {
        float rate = 0;
        if (opencj_autoStrafeUpdateTurnRate(&controller, true, AUTOSTRAFE_LEFT, 30.0f, 0.0f,
                                            commandTime, commandTime, &rate))
        {
            opencj_autoStrafeMarkTurnRateSent(&controller, rate, commandTime);
            ++sends;
        }
        if (controller.unresponsive && noticedAt < 0)
        {
            noticedAt = commandTime;
        }
    }
    check(sends > 0 && noticedAt > 0 && noticedAt < 1000,
          "a client that does not turn is noticed within a second", noticedAt);
}

// The client turns smoothly at the rate the server sets; the view must settle
// on a turning target and swing to the other side without overshooting, for
// pings up to 150 ms. A switch reaches the server half a ping late and the new
// rate the client half a ping after that and at the next snapshot time, so
// settling is measured from a ping plus 300 ms after each change. Network
// jitter delays each rate by a varying amount and so can move it to the next
// snapshot. Before rates were planned per snapshot, this simulation overshot
// side switches by 25-30 degrees, as the view did in play (demo "mismatch2").
static void checkClientTurnTracking()
{
    const int pings[] = {0, 50, 100, 150};
    const int frameDurations[] = {3, 8};
    // The client's clock trails the server's by its interpolation time, and
    // it may act on a rate when the snapshot arrives or when it reaches it.
    const int lateApplications[] = {-40, -10, 0, 20, 60};
    const int jitters[] = {0, 20, 40};
    const int jitterCount = sizeof(jitters) / sizeof(jitters[0]);
    float largestSettledError[jitterCount] = {};
    float largestFirstError[jitterCount] = {};
    float largestOvershoot[jitterCount] = {};
    float largestFinalError = 0;
    // Runs that settle closely, without overshoot or wobble; a run can miss
    // this when its first rates leave the lead a snapshot too long until the
    // first side switch corrects it.
    int closeRuns[jitterCount] = {};
    int runs[jitterCount] = {};
    int reversedFrames = 0;
    float largestRate = 0;
    int mostSends = 0;
    bool anyUnresponsive = false;
    for (int pingMs : pings)
    {
        for (int frameMs : frameDurations)
        {
            for (int lateApplyMs : lateApplications)
            for (int jitterIndex = 0; jitterIndex < jitterCount; ++jitterIndex)
            {
                int jitterMs = jitters[jitterIndex];
                TurnSimulation run = simulateClientTurn(pingMs, frameMs, lateApplyMs, jitterMs);
                Plugin_Printf("TUTORIAL AUTOSTRAFE client turn ping=%d frame=%d late=%d jitter=%d "
                              "first_error=%.2f settled_error=%.2f at=%d overshoot=%.2f final=%.2f "
                              "switch_ms=%d "
                              "largest_rate=%.0f rate_wobble=%.1f reversed=%d sends=%d "
                              "delay=%.1f\n",
                              pingMs, frameMs, lateApplyMs, jitterMs, run.firstSettledError,
                              run.settledError,
                              run.settledErrorTime,
                              run.overshoot, run.finalError, run.switchMs, run.largestRate,
                              run.rateWobble,
                              run.reversedFrames, run.sends, run.applyDelayMs);
                anyUnresponsive = anyUnresponsive || run.unresponsive;
                largestSettledError[jitterIndex] =
                    fmaxf(largestSettledError[jitterIndex], run.settledError);
                largestFirstError[jitterIndex] =
                    fmaxf(largestFirstError[jitterIndex], run.firstSettledError);
                largestOvershoot[jitterIndex] = fmaxf(largestOvershoot[jitterIndex], run.overshoot);
                largestFinalError = fmaxf(largestFinalError, run.finalError);
                reversedFrames += run.reversedFrames;
                ++runs[jitterIndex];
                closeRuns[jitterIndex] += run.settledError < 7.0f && run.overshoot < 3.0f &&
                                          run.rateWobble < 15.0f;
                largestRate = fmaxf(largestRate, run.largestRate);
                mostSends = mostSends > run.sends ? mostSends : run.sends;
            }
        }
    }
    // The user's complaint (demo "mismatch2"): within a strafe the view turned
    // unevenly, stopped and went back. Once settled it turns steadily with
    // the target, whose direction is rounded every command.
    check(closeRuns[0] * 10 >= runs[0] * 9 && closeRuns[1] * 10 >= runs[1] * 9,
          "with up to 20 ms of jitter, 9 in 10 client-turned views settle within 7 degrees of "
          "the target, overshoot a switch by under 3 and wobble under 15 degrees per second",
          double(closeRuns[0] + closeRuns[1]) / (runs[0] + runs[1]));
    // The snap is aimed at where the target will be at its snapshot; the new
    // side's own turn rate is measured from there, so the view can run up to
    // a degree or two ahead before it is.
    check(largestOvershoot[0] < 2.0f,
          "without jitter a side switch lands within 2 degrees of the target",
          largestOvershoot[0]);
    // The very first strafe also learns the client's delays; a delay 100 ms
    // over the ping (late=60 at ping 150) leaves it up to 12 degrees off.
    check(largestSettledError[1] < 20.0f && largestFirstError[1] < 15.0f &&
              largestOvershoot[1] < 12.0f,
          "with 20 ms of jitter every client-turned view stays in reach of the target",
          fmaxf(fmaxf(largestSettledError[1], largestFirstError[1]), largestOvershoot[1]));
    // At 40 ms of jitter, close to a whole snapshot interval, a rate often
    // lands a snapshot off; one run in 40 settles 28 degrees off (2026-12-04).
    // A switch rate landing a whole snapshot late keeps the swing fast for
    // 50 ms too long: since switches swing like a player's (2026-12-06, on
    // request) 6 runs in 40 overshoot by over 12 degrees, the worst by 29.
    check(largestOvershoot[2] < 30.0f && largestSettledError[2] < 30.0f,
          "with 40 ms of jitter a client-turned view stays in reach of the target",
          fmaxf(largestSettledError[2], largestOvershoot[2]));
    // The user's complaint (demo autostrafepls, 2026-12-08): a switch overshot
    // by about 30 degrees and the view then waited for a slowly turning target
    // for seconds. A view that overshoots turns back, so whatever the jitter
    // every view is back within 7 degrees about a second after the switch.
    check(largestFinalError < 7.0f,
          "after any switch, every client-turned view is back within 7 degrees a second later",
          largestFinalError);
    check(reversedFrames == 0,
          "within a strafe the client view only turns back from an overshot switch",
          reversedFrames);
    check(largestRate <= 750.0f, "client turning never asks for more than 750 degrees per second",
          largestRate);
    check(mostSends <= 2 * 40 + 2, "client turning sends at most one rate per 25 ms", mostSends);
    check(!anyUnresponsive, "a turning client is never taken for one that does not turn", 0);
}

// The user's complaints (demo tutorialmysticv3, 2026-12-06): the view jerked
// at takeoff and stopped for a moment after AutoFPS changes. At takeoff the
// mouse has often turned the view past the target before client turning
// locks it; within a strafe the target's turn rate drops when the frame rate
// changes.
static void checkClientTurnTransitions()
{
    const int pings[] = {0, 50, 100, 150};
    const int lateApplications[] = {-40, 0, 60};
    const int jitters[] = {0, 20};
    int stoppedFrames = 0;
    int smallLeadReversals = 0;
    float largestBackRate = 0;
    float largestLeadError = 0;
    int runs = 0;
    for (int pingMs : pings)
    {
        for (int lateApplyMs : lateApplications)
        {
            for (int jitterMs : jitters)
            {
                TurnSimulation change = simulateClientTurn(pingMs, 3, lateApplyMs, jitterMs, 0, 500);
                TurnSimulation ahead = simulateClientTurn(pingMs, 3, lateApplyMs, jitterMs, 8);
                TurnSimulation farAhead = simulateClientTurn(pingMs, 3, lateApplyMs, jitterMs, 25);
                Plugin_Printf("TUTORIAL AUTOSTRAFE transition ping=%d late=%d jitter=%d "
                              "frame_change_stops=%d ahead8_back=%d ahead25_back_rate=%.0f "
                              "ahead25_error=%.1f change_error=%.1f\n",
                              pingMs, lateApplyMs, jitterMs, change.firstStoppedFrames,
                              ahead.firstReversedFrames, farAhead.largestBackRate,
                              farAhead.errorBeforeSwitch, change.errorBeforeSwitch);
                stoppedFrames += change.firstStoppedFrames;
                smallLeadReversals += ahead.firstReversedFrames;
                largestBackRate = fmaxf(largestBackRate, farAhead.largestBackRate);
                largestLeadError = fmaxf(largestLeadError, farAhead.errorBeforeSwitch);
                ++runs;
            }
        }
    }
    check(stoppedFrames == 0,
          "after a frame-rate change slows the target, the view slows down without stopping",
          stoppedFrames);
    check(smallLeadReversals == 0,
          "a view up to 15 degrees ahead at takeoff waits for the target instead of turning back",
          smallLeadReversals);
    check(largestBackRate <= 60.0f && largestLeadError < 5.0f,
          "a view 25 degrees ahead at takeoff turns back at most 60 degrees per second and "
          "reaches the target within the strafe",
          fmaxf(largestBackRate, largestLeadError));
}

// How a wall-turn run starts (runAfterContact).
enum ContactKind
{
    // The slide move's clip at a wall: the velocity going into the wall is taken
    // away and the vertical speed only follows gravity.
    WALL_CONTACT,
    // The same horizontal change with extra upward speed, as a bounce face's
    // redirect gives: not a wall.
    BOUNCE_CONTACT,
};

struct WallTurnRun
{
    float turnedDegrees;
    float finalSpeed;
    float finalVelocity[2];
    int speedLosses;
    bool heldHeightWhileTurning;
    // Degrees between the velocity and the wall's surface when the turn ended
    // (-1 if it did not end).
    float endDegrees;
    bool heldHeightRisingAfterTurn;
};

// One command with gravity kept, unlike runCommand: the wall detection compares
// each command's vertical speed with gravity's result. The player starts high
// above the map, so a few seconds of falling touch nothing.
static void runFallingCommand(playerState_t &state, usercmd_t &previous, int rightMove, int frameMs)
{
    float verticalSpeed = state.velocity[2];
    runCommand(state, previous, FULL_KEY_INPUT, rightMove, frameMs, 0);
    // runCommand flew level from 0; continue from the real vertical speed.
    state.velocity[2] = verticalSpeed - state.gravity * frameMs * 0.001f;
    state.velocity[2] = roundf(state.velocity[2]);
}

// Whether the wall turn holds 333 for this player while falling: only during
// the turn itself (opencj_autoStrafeHoldsHeight).
static bool holdsHeightFalling(const playerState_t &state)
{
    playerState_t falling = state;
    falling.velocity[2] = -100;
    return opencj_autoStrafeHoldsHeight(TEST_CLIENT_NUM, &falling);
}

// How the player meets the wall in runAfterContact: at a glancing angle, keeping
// 98% of the speed, or head-on, keeping 34%. Both leave about 150 units/s along
// the wall.
enum WallApproach
{
    GLANCING_WALL,
    HEAD_ON_WALL,
    // Straight into the wall at 2000 units/s (88.5 degrees), keeping 3%: the
    // wall stops the player dead, leaving about 52 units/s along it.
    STOPPING_WALL,
};

// Flies the side held at the contact (contactSide, 1 W+A, -1 W+D) into a
// contact, then side (the same or the other) at 333 for durationMs. The player
// starts rising at 153 units/s heading 11.3 degrees towards -y (glancing) or
// at 439 heading 70 degrees towards -y (head-on), so the contact leaves about
// 150 units/s along +x; the wall is the plane y = const with its normal
// pointing +y. W+A turns away from the wall, W+D into it. The test emulates
// the contact, because the synthetic player flies above the map: it takes the
// -y velocity away after the command's move, as PM_StepSlideMove's clip at
// that wall would.
static WallTurnRun runAfterContact(ContactKind contact, int contactSide, int side, int durationMs,
                                   WallApproach approach = GLANCING_WALL)
{
    WallTurnRun run = {};
    run.endDegrees = -1;
    opencj_initMovement(TEST_CLIENT_NUM);
    opencj_autoStrafeSetEnabled(TEST_CLIENT_NUM, true);
    float approachSpeed = approach == GLANCING_WALL ? 153.0f : (approach == HEAD_ON_WALL ? 439.0f : 2000.0f);
    float approachDegrees = approach == GLANCING_WALL ? -11.3f : (approach == HEAD_ON_WALL ? -70.0f : -88.5f);
    playerState_t state = makeFlyingState(approachSpeed, approachDegrees, approachDegrees);
    state.velocity[2] = 300;
    int contactRightMove = -contactSide * FULL_KEY_INPUT;
    usercmd_t previous = makeCommand(FULL_KEY_INPUT, contactRightMove);
    previous.serverTime = state.commandTime;
    const int frameMs = 3;
    runFallingCommand(state, previous, contactRightMove, frameMs);
    opencj_observeMovement(&state, &previous);
    runFallingCommand(state, previous, contactRightMove, frameMs);
    state.velocity[1] = 0;
    if (contact == BOUNCE_CONTACT)
    {
        state.velocity[2] += 300;
    }
    opencj_observeMovement(&state, &previous);
    float startYawDegrees = velocityYawDegrees(state);
    int rightMove = -side * FULL_KEY_INPUT;
    for (int elapsedMs = frameMs; elapsedMs <= durationMs; elapsedMs += frameMs)
    {
        float speedBefore = horizontalSpeed(state);
        runFallingCommand(state, previous, rightMove, frameMs);
        opencj_observeMovement(&state, &previous);
        run.speedLosses += horizontalSpeed(state) < speedBefore - 0.01f;
        bool turning = holdsHeightFalling(state);
        if (elapsedMs == frameMs)
        {
            run.heldHeightWhileTurning = turning;
        }
        if (!turning && run.endDegrees < 0 && elapsedMs > frameMs)
        {
            run.endDegrees = side * wrapDegrees(velocityYawDegrees(state));
            playerState_t rising = state;
            rising.velocity[2] = 100;
            run.heldHeightRisingAfterTurn = opencj_autoStrafeHoldsHeight(TEST_CLIENT_NUM, &rising);
        }
    }
    run.turnedDegrees = side * wrapDegrees(velocityYawDegrees(state) - startYawDegrees);
    run.finalSpeed = horizontalSpeed(state);
    run.finalVelocity[0] = state.velocity[0];
    run.finalVelocity[1] = state.velocity[1];
    opencj_initMovement(TEST_CLIENT_NUM);
    return run;
}

static bool sameMovement(const WallTurnRun &first, const WallTurnRun &second)
{
    return first.finalVelocity[0] == second.finalVelocity[0] &&
           first.finalVelocity[1] == second.finalVelocity[1];
}

// After a wall, a switch to the strafe that turns away from it turns most
// without losing speed until the velocity points 45 degrees away; after a
// glancing wall the strafe held when meeting it does too (demo mp_blue2). After
// a head-on wall the strafe held when meeting it keeps the fastest strafe even
// where it turns away (going on elsewhere, demo thisonedoesntwork), and a
// switch into the wall always does; a bounce face's redirect is no wall. Measured with full Pmove from
// 150 units/s along a map axis, as just after the wall behind a bounce: the
// fastest strafe turns under a degree in 200 ms there (2026-12-17 turn
// simulation: 0.3), the most-turning one about 24.
static void checkWallTurn()
{
    const int AWAY = AUTOSTRAFE_LEFT;
    const int INTO = AUTOSTRAFE_RIGHT;
    WallTurnRun switchedAway = runAfterContact(WALL_CONTACT, INTO, AWAY, 200);
    WallTurnRun switchedWithoutWall = runAfterContact(BOUNCE_CONTACT, INTO, AWAY, 200);
    Plugin_Printf("TUTORIAL AUTOSTRAFE wall turn 200 ms: switched away %.1f deg %.0f u/s, "
                  "without wall %.1f deg %.0f u/s\n",
                  switchedAway.turnedDegrees, switchedAway.finalSpeed,
                  switchedWithoutWall.turnedDegrees, switchedWithoutWall.finalSpeed);
    check(switchedAway.turnedDegrees >= 15.0f &&
              switchedAway.turnedDegrees >= switchedWithoutWall.turnedDegrees + 10.0f,
          "a switch to the strafe away from a wall turns at least 15 degrees in 200 ms, 10 more "
          "than without the wall",
          switchedAway.turnedDegrees - switchedWithoutWall.turnedDegrees);
    check(switchedAway.speedLosses == 0, "the wall turn never loses speed", switchedAway.speedLosses);
    check(switchedAway.heldHeightWhileTurning, "the wall turn holds 333's height while it turns", 0);
    check(!switchedWithoutWall.heldHeightWhileTurning,
          "a bounce face's upward redirect is not a wall", 1);

    WallTurnRun keptAway = runAfterContact(WALL_CONTACT, AWAY, AWAY, 200);
    WallTurnRun keptWithoutWall = runAfterContact(BOUNCE_CONTACT, AWAY, AWAY, 200);
    check(keptAway.turnedDegrees >= 15.0f &&
              keptAway.turnedDegrees >= keptWithoutWall.turnedDegrees + 10.0f &&
              keptAway.heldHeightWhileTurning,
          "after a glancing wall the strafe held when meeting it turns away like a switch",
          keptAway.turnedDegrees - keptWithoutWall.turnedDegrees);

    WallTurnRun headOnKept = runAfterContact(WALL_CONTACT, AWAY, AWAY, 200, HEAD_ON_WALL);
    WallTurnRun headOnWithoutWall = runAfterContact(BOUNCE_CONTACT, AWAY, AWAY, 200, HEAD_ON_WALL);
    check(sameMovement(headOnKept, headOnWithoutWall) && !headOnKept.heldHeightWhileTurning,
          "after a head-on wall the strafe held when meeting it keeps the fastest strafe",
          headOnKept.turnedDegrees - headOnWithoutWall.turnedDegrees);
    WallTurnRun headOnSwitched = runAfterContact(WALL_CONTACT, INTO, AWAY, 200, HEAD_ON_WALL);
    check(headOnSwitched.heldHeightWhileTurning && headOnSwitched.turnedDegrees >= 15.0f,
          "after a head-on wall a switch to the strafe away from it turns",
          headOnSwitched.turnedDegrees);
    WallTurnRun stoppedSwitched = runAfterContact(WALL_CONTACT, INTO, AWAY, 200, STOPPING_WALL);
    WallTurnRun stoppedWithoutWall = runAfterContact(BOUNCE_CONTACT, INTO, AWAY, 200, STOPPING_WALL);
    check(sameMovement(stoppedSwitched, stoppedWithoutWall) && !stoppedSwitched.heldHeightWhileTurning,
          "a wall that stopped the player dead turns nothing, also after a switch (demo weird)",
          stoppedSwitched.turnedDegrees - stoppedWithoutWall.turnedDegrees);

    WallTurnRun switchedInto = runAfterContact(WALL_CONTACT, AWAY, INTO, 200);
    WallTurnRun intoWithoutWall = runAfterContact(BOUNCE_CONTACT, AWAY, INTO, 200);
    check(sameMovement(switchedInto, intoWithoutWall) && !switchedInto.heldHeightWhileTurning,
          "a switch into the wall keeps the fastest strafe",
          switchedInto.finalSpeed - intoWithoutWall.finalSpeed);

    WallTurnRun whole = runAfterContact(WALL_CONTACT, INTO, AWAY, 2000);
    Plugin_Printf("TUTORIAL AUTOSTRAFE wall turn end: %.1f deg from the wall\n", whole.endDegrees);
    // The wall's normal comes from the velocity change, which includes the
    // contact command's own acceleration: about 1 of the 30 units/s this wall
    // takes, so the normal, and the turn's end, can lie a degree or two off.
    check(whole.endDegrees >= 42.0f && whole.endDegrees < 50.0f,
          "the wall turn ends once the velocity points about 45 degrees away from the wall",
          whole.endDegrees);
    check(whole.heldHeightRisingAfterTurn,
          "after the wall turn 333 is still held while the player rises", 0);

    // Landing forgets the wall and the turn.
    opencj_initMovement(TEST_CLIENT_NUM);
    opencj_autoStrafeSetEnabled(TEST_CLIENT_NUM, true);
    playerState_t state = makeFlyingState(153, -11.3f, -11.3f);
    state.velocity[2] = 300;
    usercmd_t previous = makeCommand(FULL_KEY_INPUT, -INTO * FULL_KEY_INPUT);
    previous.serverTime = state.commandTime;
    runFallingCommand(state, previous, -INTO * FULL_KEY_INPUT, 3);
    opencj_observeMovement(&state, &previous);
    runFallingCommand(state, previous, -INTO * FULL_KEY_INPUT, 3);
    state.velocity[1] = 0;
    opencj_observeMovement(&state, &previous);
    runFallingCommand(state, previous, -AWAY * FULL_KEY_INPUT, 3);
    opencj_observeMovement(&state, &previous);
    bool heldBeforeLanding = holdsHeightFalling(state);
    const int GROUND_ENTITY_WORLD = 1022;
    state.groundEntityNum = GROUND_ENTITY_WORLD;
    opencj_observeMovement(&state, &previous);
    playerState_t risingAgain = state;
    risingAgain.groundEntityNum = GROUND_ENTITY_NONE;
    risingAgain.velocity[2] = 100;
    check(heldBeforeLanding && !opencj_autoStrafeHoldsHeight(TEST_CLIENT_NUM, &risingAgain),
          "landing ends the wall turn and its height hold", heldBeforeLanding);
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
                int chosen = opencj_autoFpsUpdateController(&controller, &start, &command, 0,
                                                            AUTO_FPS_STEERING_AUTOSTRAFE,
                                                            AUTO_FPS_RATES_STANDARD);
                AutoFpsController viewController = {};
                int viewChoice = opencj_autoFpsUpdateController(&viewController, &start, &command,
                                                                0, AUTO_FPS_STEERING_VIEW,
                                                                AUTO_FPS_RATES_STANDARD);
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
        opencj_autoFpsUpdateController(&controller, &state, &command, 100,
                                       AUTO_FPS_STEERING_AUTOSTRAFE, AUTO_FPS_RATES_STANDARD);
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
        checkClientTurnKeepsDeltaAngles();
        checkClientTurnTargetIsSmooth();
        checkClientViewStaysOffTheEdge();
        checkJumpWithoutForwardIsNotAssisted();
        checkStrafeTurnsPastAxis();
        checkStrafeCrossesAxisAtSpeed();
        checkClientTurnTracking();
        checkSwitchWithLateRate();
        checkSwitchAfterKeyGap();
        checkWallContactSwings();
        checkWallTurn();
        checkTakeoffKeepsTurning();
        checkClientTurnTransitions();
        checkUnresponsiveClient();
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
