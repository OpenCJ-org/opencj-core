// Engine plugin test for the strafe trainer (server-ext/opencj_strafetrainer.cpp). Runs inside an
// isolated server built with that file, because the trainer uses the engine's own air
// acceleration. Synthetic player states fly high above the map; every command runs the engine's
// full Pmove. Nothing is sent to a client, so this does not show how the lines look on screen.
//
// The expected ranges come from an independent sweep: for every wish angle a test player holds
// the angle with real key presses and view angles through full Pmove for 48 ms, and the angles
// gaining at least 90% of the best are good. The trainer computes its range from the acceleration
// and rounding steps alone, through the hook in a real movement command.
#include "../../server-ext/opencj_strafetrainer.hpp"
#include "../../cod4x-server/plugins/plugin_declarations.h"
#include <math.h>
#include <stdio.h>
#include <string.h>

extern "C"
{
    void Plugin_Printf(const char *format, ...);
    int Plugin_Cvar_VariableIntegerValue(const char *name);
    void Pmove(pmove_t *movement);
}

// The synthetic player uses slot 0; the server has no players, and the trainer's state for the
// slot is cleared afterwards.
static const int TEST_CLIENT_NUM = 0;
static const int GROUND_ENTITY_NONE = 1023;
static const int PLAYER_SPEED = 190;
static const int MOVE_FULL = 127;
// ClientThink_real's player collision mask.
static const int PLAYER_TRACE_MASK = 0x2810011;
static const float DEGREES_PER_RADIAN = float(180.0 / M_PI);

// The rule the trainer implements (opencj_strafetrainer.cpp), restated for the independent sweep.
static const int HORIZON_MS = 48;
static constexpr float SWEEP_STEP_DEGREES = 0.5f;
static constexpr float SWEEP_MAX_DEGREES = 150.0f;
static constexpr int SWEEP_COUNT = int(SWEEP_MAX_DEGREES / SWEEP_STEP_DEGREES) + 1;
static const float GOOD_GAIN_SHARE = 0.9f;
static const float MIN_GAIN_UPS_PER_SECOND = 10.0f;
// Command angles are whole 360/65536 steps and the sweep samples every half degree, so an edge
// can land one sample either way.
static const float EDGE_TOLERANCE_DEGREES = 1.0f;
// Cells whose best gain is this close to the minimum may fall either side of it.
static const float MIN_GAIN_MARGIN_SHARE = 0.25f;

struct KeyMode
{
    const char *name;
    int forwardMove;
    int rightMove;
    // Wish direction relative to the view; positive turns the velocity left.
    float wishFromViewDegrees;
    int side;
};

static const KeyMode KEY_MODES[] = {
    {"W+A", MOVE_FULL, -MOVE_FULL, 45.0f, STRAFE_TRAINER_LEFT},
    {"W+D", MOVE_FULL, MOVE_FULL, -45.0f, STRAFE_TRAINER_RIGHT},
    {"A", 0, -MOVE_FULL, 90.0f, STRAFE_TRAINER_LEFT},
    {"D", 0, MOVE_FULL, -90.0f, STRAFE_TRAINER_RIGHT},
};

static const int FRAME_TIMES_MS[] = {3, 4, 8};
static const float SPEEDS_UPS[] = {300.0f, 450.0f, 650.0f, 900.0f};

static int checks;
static int failures;
static int weaponIndex;

static void check(bool passed, const char *label, double got, double expected)
{
    ++checks;
    if (passed)
    {
        return;
    }
    ++failures;
    Plugin_Printf("STRAFE TRAINER FAIL: %s (got %.2f, expected %.2f)\n", label, got, expected);
}

static float wrapDegrees(float angleDegrees)
{
    return remainderf(angleDegrees, 360.0f);
}

static float velocityYawDegrees(const playerState_t &state)
{
    return atan2f(state.velocity[1], state.velocity[0]) * DEGREES_PER_RADIAN;
}

// An airborne player high above the map, moving horizontally at the given speed and heading
// with whole-number velocity components, as after a command.
static playerState_t makeAirState(float speedUps, float headingDegrees)
{
    playerState_t state;
    memset(&state, 0, sizeof(state));
    state.clientNum = TEST_CLIENT_NUM;
    state.speed = PLAYER_SPEED;
    state.gravity = 800;
    state.groundEntityNum = GROUND_ENTITY_NONE;
    state.commandTime = 100000;
    state.weapon = weaponIndex;
    state.weapons[weaponIndex >> 5] |= 1u << (weaponIndex & 31);
    state.viewHeightTarget = 60;
    state.viewHeightCurrent = 60;
    state.viewHeightLerpTarget = 60;
    state.moveSpeedScaleMultiplier = 1;
    state.velocity[0] = roundf(speedUps * cosf(headingDegrees / DEGREES_PER_RADIAN));
    state.velocity[1] = roundf(speedUps * sinf(headingDegrees / DEGREES_PER_RADIAN));
    return state;
}

// One movement command through the engine's full Pmove, far from any geometry.
static void stepAir(playerState_t &state, usercmd_t &previous, const KeyMode &mode, int frameMs,
                    float viewYawDegrees)
{
    state.origin[0] = 10000;
    state.origin[1] = 10000;
    state.origin[2] = 10000;
    state.velocity[2] = 0;
    state.groundEntityNum = GROUND_ENTITY_NONE;
    pmove_t movement = {};
    movement.ps = &state;
    movement.handler = 1;
    movement.tracemask = PLAYER_TRACE_MASK;
    movement.maxSprintTimeMultiplier = 1;
    memset(&movement.cmd, 0, sizeof(movement.cmd));
    movement.cmd.forwardmove = mode.forwardMove;
    movement.cmd.rightmove = mode.rightMove;
    movement.cmd.serverTime = state.commandTime + frameMs;
    movement.cmd.weapon = state.weapon;
    movement.cmd.angles[1] = int(lroundf(viewYawDegrees * 65536.0f / 360.0f)) & 65535;
    movement.oldcmd = previous;
    bgs_s *previousGlobals = bgs;
    bgs = &level_bgs;
    Pmove(&movement);
    bgs = previousGlobals;
    previous = movement.cmd;
}

static usercmd_t startCommand(const playerState_t &state)
{
    usercmd_t previous;
    memset(&previous, 0, sizeof(previous));
    previous.serverTime = state.commandTime;
    previous.weapon = state.weapon;
    return previous;
}

// Speed gained (units) over the horizon, the keys held and the view kept so that the wish
// direction leads the velocity by offsetDegrees towards the keys' side.
static float sweptGain(const KeyMode &mode, float speedUps, float headingDegrees,
                       float offsetDegrees, int frameMs)
{
    playerState_t state = makeAirState(speedUps, headingDegrees);
    usercmd_t previous = startCommand(state);
    float startSpeed = hypotf(state.velocity[0], state.velocity[1]);
    for (int frame = 0; frame < HORIZON_MS / frameMs; ++frame)
    {
        float viewYaw = velocityYawDegrees(state) + mode.side * offsetDegrees -
                        mode.wishFromViewDegrees;
        stepAir(state, previous, mode, frameMs, viewYaw);
    }
    return hypotf(state.velocity[0], state.velocity[1]) - startSpeed;
}

struct SweptRange
{
    bool exists;
    float bestGain;
    float nearOffset;
    float farOffset;
};

static SweptRange sweepRange(const KeyMode &mode, float speedUps, float headingDegrees,
                             int frameMs)
{
    static float gains[SWEEP_COUNT];
    int bestIndex = 0;
    for (int index = 0; index < SWEEP_COUNT; ++index)
    {
        gains[index] = sweptGain(mode, speedUps, headingDegrees, index * SWEEP_STEP_DEGREES,
                                 frameMs);
        if (gains[index] > gains[bestIndex])
        {
            bestIndex = index;
        }
    }
    SweptRange range;
    range.bestGain = gains[bestIndex];
    range.exists = range.bestGain >= MIN_GAIN_UPS_PER_SECOND * HORIZON_MS / 1000.0f;
    int nearIndex = bestIndex;
    while (nearIndex > 0 && gains[nearIndex - 1] >= GOOD_GAIN_SHARE * range.bestGain)
    {
        --nearIndex;
    }
    int farIndex = bestIndex;
    while (farIndex + 1 < SWEEP_COUNT && gains[farIndex + 1] >= GOOD_GAIN_SHARE * range.bestGain)
    {
        ++farIndex;
    }
    range.nearOffset = nearIndex * SWEEP_STEP_DEGREES;
    range.farOffset = farIndex * SWEEP_STEP_DEGREES;
    return range;
}

// The trainer's range after one real command with the keys held: as offsets of the wish
// direction from the starting velocity, converted with the keys' known wish-to-view angle.
static bool trainerRange(const KeyMode &mode, float speedUps, float headingDegrees, int frameMs,
                       float *nearOffset, float *farOffset)
{
    opencj_strafeTrainerSetEnabled(TEST_CLIENT_NUM, true);
    playerState_t state = makeAirState(speedUps, headingDegrees);
    usercmd_t previous = startCommand(state);
    const float startVelocityYaw = velocityYawDegrees(state);
    // Any view works: the trainer measures from the velocity, not from where the player looks.
    stepAir(state, previous, mode, frameMs, startVelocityYaw + mode.side * 30.0f);
    float nearYaw = 0;
    float farYaw = 0;
    int side = STRAFE_TRAINER_NONE;
    bool measured = opencj_strafeTrainerGetRange(TEST_CLIENT_NUM, 0, &nearYaw, &farYaw, &side);
    opencj_strafeTrainerSetEnabled(TEST_CLIENT_NUM, false);
    if (!measured)
    {
        return false;
    }
    check(side == mode.side, "the range names the keys' side", side, mode.side);
    *nearOffset = mode.side * wrapDegrees(nearYaw + mode.wishFromViewDegrees - startVelocityYaw);
    *farOffset = mode.side * wrapDegrees(farYaw + mode.wishFromViewDegrees - startVelocityYaw);
    return true;
}

static void checkCell(const KeyMode &mode, float speedUps, float headingDegrees, int frameMs)
{
    char label[160];
    SweptRange expected = sweepRange(mode, speedUps, headingDegrees, frameMs);
    float nearOffset = 0;
    float farOffset = 0;
    bool measured = trainerRange(mode, speedUps, headingDegrees, frameMs, &nearOffset, &farOffset);
    float minGain = MIN_GAIN_UPS_PER_SECOND * HORIZON_MS / 1000.0f;
    bool nearThreshold = fabsf(expected.bestGain - minGain) < MIN_GAIN_MARGIN_SHARE * minGain;
    snprintf(label, sizeof(label), "%s %d FPS %.0f u/s heading %.0f: a range exactly when some "
             "angle gains", mode.name, 1000 / frameMs, speedUps, headingDegrees);
    if (!nearThreshold)
    {
        check(measured == expected.exists, label, measured, expected.exists);
    }
    if (!measured || !expected.exists)
    {
        return;
    }
    snprintf(label, sizeof(label), "%s %d FPS %.0f u/s heading %.0f: near edge (turn faster)",
             mode.name, 1000 / frameMs, speedUps, headingDegrees);
    check(fabsf(nearOffset - expected.nearOffset) <= EDGE_TOLERANCE_DEGREES, label, nearOffset,
          expected.nearOffset);
    snprintf(label, sizeof(label), "%s %d FPS %.0f u/s heading %.0f: far edge (turn slower)",
             mode.name, 1000 / frameMs, speedUps, headingDegrees);
    check(fabsf(farOffset - expected.farOffset) <= EDGE_TOLERANCE_DEGREES, label, farOffset,
          expected.farOffset);

    // The player's view of it: inside the lines gains (almost) the most, just outside does not.
    float middleGain = sweptGain(mode, speedUps, headingDegrees, 0.5f * (nearOffset + farOffset),
                                 frameMs);
    snprintf(label, sizeof(label), "%s %d FPS %.0f u/s heading %.0f: between the edges gains",
             mode.name, 1000 / frameMs, speedUps, headingDegrees);
    check(middleGain >= GOOD_GAIN_SHARE * expected.bestGain, label, middleGain,
          expected.bestGain);
    const float outsideDegrees = 2.0f;
    if (nearOffset >= outsideDegrees)
    {
        float tooSlowGain = sweptGain(mode, speedUps, headingDegrees, nearOffset - outsideDegrees,
                                      frameMs);
        snprintf(label, sizeof(label), "%s %d FPS %.0f u/s heading %.0f: 2 degrees short of the "
                 "near line gains less", mode.name, 1000 / frameMs, speedUps, headingDegrees);
        check(tooSlowGain < GOOD_GAIN_SHARE * expected.bestGain, label, tooSlowGain,
              expected.bestGain);
    }
    if (farOffset + outsideDegrees <= SWEEP_MAX_DEGREES)
    {
        float tooFastGain = sweptGain(mode, speedUps, headingDegrees, farOffset + outsideDegrees,
                                      frameMs);
        snprintf(label, sizeof(label), "%s %d FPS %.0f u/s heading %.0f: 2 degrees past the far "
                 "line gains less", mode.name, 1000 / frameMs, speedUps, headingDegrees);
        check(tooFastGain < GOOD_GAIN_SHARE * expected.bestGain, label, tooFastGain,
              expected.bestGain);
    }
}

// Display only: the same commands move the player identically with the trainer on and off.
static void checkMovementUnchanged()
{
    playerState_t results[2];
    for (int enabled = 0; enabled < 2; ++enabled)
    {
        opencj_strafeTrainerSetEnabled(TEST_CLIENT_NUM, enabled != 0);
        playerState_t state = makeAirState(450.0f, 20.0f);
        usercmd_t previous = startCommand(state);
        for (int command = 0; command < 60; ++command)
        {
            const KeyMode &mode = KEY_MODES[(command / 15) % 4];
            stepAir(state, previous, mode, 3, velocityYawDegrees(state) + mode.side * 25.0f);
        }
        results[enabled] = state;
    }
    opencj_strafeTrainerSetEnabled(TEST_CLIENT_NUM, false);
    bool same = memcmp(results[0].velocity, results[1].velocity, sizeof(results[0].velocity)) == 0 &&
                results[0].commandTime == results[1].commandTime;
    check(same, "the trainer leaves movement unchanged", results[1].velocity[0],
          results[0].velocity[0]);
}

// No strafe key, no range: W alone or no keys show nothing.
static void checkNoStrafeKeys()
{
    const KeyMode keyModes[] = {
        {"W", MOVE_FULL, 0, 0.0f, STRAFE_TRAINER_NONE},
        {"none", 0, 0, 0.0f, STRAFE_TRAINER_NONE},
    };
    for (const KeyMode &mode : keyModes)
    {
        opencj_strafeTrainerSetEnabled(TEST_CLIENT_NUM, true);
        playerState_t state = makeAirState(450.0f, 20.0f);
        usercmd_t previous = startCommand(state);
        stepAir(state, previous, mode, 3, velocityYawDegrees(state));
        float nearYaw = 0;
        float farYaw = 0;
        int side = STRAFE_TRAINER_NONE;
        bool measured = opencj_strafeTrainerGetRange(TEST_CLIENT_NUM, 0, &nearYaw, &farYaw, &side);
        check(!measured, mode.forwardMove ? "W alone shows no range" : "no keys show no range",
              measured, 0);
    }
    opencj_strafeTrainerSetEnabled(TEST_CLIENT_NUM, false);
}

// The lines move on with the velocity's turn: a held W+A strafe turns left, so the range
// shown a ping later lies further left by about the turn in that time.
static void checkLead()
{
    const KeyMode &mode = KEY_MODES[0];
    opencj_strafeTrainerSetEnabled(TEST_CLIENT_NUM, true);
    playerState_t state = makeAirState(450.0f, 30.0f);
    usercmd_t previous = startCommand(state);
    const float startYaw = velocityYawDegrees(state);
    for (int command = 0; command < 40; ++command)
    {
        stepAir(state, previous, mode, 3, velocityYawDegrees(state) + 25.0f);
    }
    // 120 ms of turning, measured at 0 and every 50 ms after.
    const float turnRate = 1000.0f * wrapDegrees(velocityYawDegrees(state) - startYaw) / 120.0f;
    float nearNow = 0;
    float farNow = 0;
    float nearLater = 0;
    float farLater = 0;
    int side = STRAFE_TRAINER_NONE;
    bool measuredNow = opencj_strafeTrainerGetRange(TEST_CLIENT_NUM, 0, &nearNow, &farNow, &side);
    bool measuredLater =
        opencj_strafeTrainerGetRange(TEST_CLIENT_NUM, 100, &nearLater, &farLater, &side);
    opencj_strafeTrainerSetEnabled(TEST_CLIENT_NUM, false);
    check(measuredNow && measuredLater, "a held strafe has a range", measuredNow, 1);
    float shift = wrapDegrees(nearLater - nearNow);
    float expectedShift = 0.1f * turnRate;
    check(fabsf(shift - expectedShift) <= 0.5f + 0.2f * fabsf(expectedShift),
          "100 ms of lead moves the lines by the velocity's turn", shift, expectedShift);
}

static void runChecks()
{
    weaponIndex = G_GetWeaponIndexForName("deserteagle_mp");
    if (weaponIndex <= 0)
    {
        Plugin_Printf("STRAFE TRAINER COMPLETE failures=1 (deserteagle_mp is not precached)\n");
        return;
    }
    checkMovementUnchanged();
    checkNoStrafeKeys();
    checkLead();
    int rangesCompared = 0;
    for (int frameMs : FRAME_TIMES_MS)
    {
        for (float speedUps : SPEEDS_UPS)
        {
            for (int heading = 0; heading <= 80; heading += 10)
            {
                for (const KeyMode &mode : KEY_MODES)
                {
                    // A right strafe turns towards the lower axis: mirror the heading.
                    float headingDegrees = float(heading);
                    if (mode.side == STRAFE_TRAINER_RIGHT)
                    {
                        headingDegrees = 90.0f - heading;
                    }
                    checkCell(mode, speedUps, headingDegrees, frameMs);
                    ++rangesCompared;
                }
            }
        }
    }
    opencj_strafeTrainerInitClient(TEST_CLIENT_NUM);
    Plugin_Printf("STRAFE TRAINER %d cells, %d checks\n", rangesCompared, checks);
    Plugin_Printf("STRAFE TRAINER COMPLETE failures=%d\n", failures);
}

extern "C" int OnInit()
{
    return 0;
}

extern "C" void OnInfoRequest(pluginInfo_t *info)
{
    memset(info, 0, sizeof(*info));
    info->handlerVersion.major = PLUGIN_HANDLER_VERSION_MAJOR;
    strcpy(info->fullName, "OpenCJ strafe trainer test");
    info->pluginVersion.major = 1;
}

// Waits until the map runs so the engine's movement tables are initialized.
extern "C" void OnFrame()
{
    static int framesRunning = 0;
    static bool tested = false;
    if (tested || Plugin_Cvar_VariableIntegerValue("sv_running") == 0)
    {
        return;
    }
    ++framesRunning;
    if (framesRunning < 20)
    {
        return;
    }
    tested = true;
    runChecks();
}
