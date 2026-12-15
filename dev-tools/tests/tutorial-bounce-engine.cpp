// Engine plugin test for the tutorial bounce assists (server-ext/opencj_bounce.cpp).
// Runs inside an isolated server on a map with bounce faces. It finds bounce
// faces with traces, then throws a synthetic jumping player straight at them
// with the engine's full Pmove, over a sweep of speeds into the face, fall
// speeds, frame times and start positions, and compares whole trajectories.
//
// What it proves: with both assists off the trajectories are identical, to the
// bit, to those of the same plugin on an engine without the assists (the runner
// compares the printed stock hash); bounce boost changes a trajectory only from
// the command after a stock bounce, where it scales that bounce's velocity;
// easier bounce leaves stock bounces alone, turns most failed bounces into
// bounces, below the jump line only, capped like a stock bounce and once per
// jump; neither assist touches a player who did not jump or another player.
// Every player's bounce report (opencj_bounceTakeRealBounce, which drives
// CodeCallback_PlayerBounced) comes once, in the command of each stock or added
// bounce, and never for a weak hop, a slide or a fall onto the face.
// What it does not prove: how a real client's prediction looks after the
// server-side change, oblique approaches, or human timing.
//
// On an engine without the assists (no opencj_bounceSetBoostScale symbol) only
// the stock sweep runs, so its hash can be compared.
#include "../../server-ext/opencj_movement.hpp"
#include "../../cod4x-server/plugins/plugin_declarations.h"
#include <dlfcn.h>
#include <math.h>
#include <string.h>

extern "C"
{
    void Plugin_Printf(const char *format, ...);
    int Plugin_Cvar_VariableIntegerValue(const char *name);
    void Pmove(pmove_t *movement);
}

typedef bool (*SetBoostScaleFunction)(int clientNum, float boostScale);
typedef bool (*SetEasierFunction)(int clientNum, bool enabled);
typedef bool (*TakeRealBounceFunction)(int clientNum);

static const int TEST_CLIENT_NUM = 0;
// A slot whose assist settings must never affect TEST_CLIENT_NUM.
static const int OTHER_CLIENT_NUM = 1;
static const int GROUND_ENTITY_NONE = 1023;
static const int PMF_JUMPING_FLAG = 0x4000;
static const int PLAYER_SPEED = 190;
static const int PLAYER_COLLISION_MASK = 0x2810011; // ClientThink_real's mask.
static const float GRAVITY = 800.0f;
static const float TUTORIAL_BOUNCE_BOOST = 1.15f;

// Bounce faces the scan accepts: inside the engine's band (normal z 0.3 to 0.7)
// with a margin, and wide enough around the sampled point.
static const float MIN_SCAN_NORMAL_Z = 0.35f;
static const float MAX_SCAN_NORMAL_Z = 0.66f;
static const float FACE_SAMPLE_RADIUS = 24.0f;
static const float SCAN_HALF_SIZE = 8192.0f;
static const float SCAN_STEP = 48.0f;
static const float MIN_FACE_SPACING = 256.0f;
static const int MAX_FACES = 8;

// Where a scenario starts relative to the face point, and the jump line above it.
static const float START_BACK_DISTANCE = 48.0f;
static const float START_HEIGHT = 40.0f;
static const float JUMP_LINE_HEIGHT = 100.0f;
static const int MAX_SCENARIO_MS = 700;
static const int MAX_COMMANDS = MAX_SCENARIO_MS / 3 + 1;
// Upward speed after a fall that can count as a bounce.
static const float MIN_BOUNCE_RISE = 20.0f;
// Pmove rounds velocities to whole units per second.
static const float ROUNDING_TOLERANCE = 1.01f;

static int checks;
static int failures;
static int weaponIndex;
static SetBoostScaleFunction setBoostScale;
static SetEasierFunction setEasier;
static TakeRealBounceFunction takeRealBounce;

static void check(bool passed, const char *label, double got)
{
    ++checks;
    if (passed)
    {
        Plugin_Printf("TUTORIAL BOUNCE PASS: %s\n", label);
        return;
    }
    ++failures;
    Plugin_Printf("TUTORIAL BOUNCE FAIL: %s (got %.4f)\n", label, got);
}

struct BounceFace
{
    float point[3];
    float normal[3];
};

struct Scenario
{
    int faceIndex;
    float speedIntoFace;
    float fallSpeed;
    int frameMs;
    float startShift;
    bool jumping;
    float jumpLineHeight;
};

// The player after each command.
struct TrajectoryStep
{
    float origin[3];
    float velocity[3];
    int flags;
    int groundEntityNum;
};

struct Trajectory
{
    bool started;
    int frameMs;
    float jumpLineZ;
    float startOrigin[3];
    float startVelocity[3];
    int stepCount;
    TrajectoryStep steps[MAX_COMMANDS];
    // The engine reported a real bounce after this command. Kept apart from the
    // steps, which must hash the same on an engine without bounce reports.
    bool reportedBounce[MAX_COMMANDS];
};

static BounceFace faces[MAX_FACES];
static int faceCount;

static void hashBytes(unsigned &hash, const void *bytes, size_t size)
{
    const unsigned char *data = static_cast<const unsigned char *>(bytes);
    for (size_t i = 0; i < size; ++i)
    {
        hash ^= data[i];
        hash *= 16777619u;
    }
}

static bool traceDown(float x, float y, float startZ, float endZ, trace_t *trace, float *hitPoint)
{
    float start[3] = {x, y, startZ};
    float end[3] = {x, y, endZ};
    float pointSize[3] = {0, 0, 0};
    G_TraceCapsule(trace, start, pointSize, pointSize, end, GROUND_ENTITY_NONE,
                   PLAYER_COLLISION_MASK);
    if (trace->startsolid || trace->fraction >= 1.0f)
    {
        return false;
    }
    hitPoint[0] = x;
    hitPoint[1] = y;
    hitPoint[2] = start[2] + (end[2] - start[2]) * trace->fraction;
    return true;
}

static bool sameNormal(const float *first, const float *second)
{
    const float tolerance = 0.001f;
    return fabsf(first[0] - second[0]) < tolerance && fabsf(first[1] - second[1]) < tolerance &&
           fabsf(first[2] - second[2]) < tolerance;
}

// A face is usable when points beside the sample lie on the same plane, so a
// player hull meets one face and not its edge: wide along the face's contour,
// and a little way up and down the slope (steep bounce faces are often strips).
static bool isWideFace(const float *point, const float *normal)
{
    float horizontalLength = hypotf(normal[0], normal[1]);
    float downSlope[2] = {normal[0] / horizontalLength, normal[1] / horizontalLength};
    float alongContour[2] = {-downSlope[1], downSlope[0]};
    const float slopeSampleDistance = 4.0f;
    const float offsets[4][2] = {
        {alongContour[0] * FACE_SAMPLE_RADIUS, alongContour[1] * FACE_SAMPLE_RADIUS},
        {-alongContour[0] * FACE_SAMPLE_RADIUS, -alongContour[1] * FACE_SAMPLE_RADIUS},
        {downSlope[0] * slopeSampleDistance, downSlope[1] * slopeSampleDistance},
        {-downSlope[0] * slopeSampleDistance, -downSlope[1] * slopeSampleDistance},
    };
    for (int i = 0; i < 4; ++i)
    {
        trace_t trace;
        float hitPoint[3];
        float x = point[0] + offsets[i][0];
        float y = point[1] + offsets[i][1];
        // Over a sample radius a face rises or falls by less than its run.
        float startZ = point[2] + 2 * FACE_SAMPLE_RADIUS;
        float endZ = point[2] - 2 * FACE_SAMPLE_RADIUS;
        if (!traceDown(x, y, startZ, endZ, &trace, hitPoint) || !sameNormal(trace.normal, normal))
        {
            return false;
        }
    }
    return true;
}

static bool isFarFromKnownFaces(const float *point)
{
    for (int i = 0; i < faceCount; ++i)
    {
        float dx = faces[i].point[0] - point[0];
        float dy = faces[i].point[1] - point[1];
        if (dx * dx + dy * dy < MIN_FACE_SPACING * MIN_FACE_SPACING)
        {
            return false;
        }
    }
    return true;
}

static bool isPointInSolid(float x, float y, float z)
{
    trace_t trace;
    float point[3] = {x, y, z};
    float pointSize[3] = {0, 0, 0};
    G_TraceCapsule(&trace, point, pointSize, pointSize, point, GROUND_ENTITY_NONE,
                   PLAYER_COLLISION_MASK);
    return trace.startsolid != 0;
}

static void addFaceIfUsable(const float *point, const float *normal)
{
    bool inBand = normal[2] >= MIN_SCAN_NORMAL_Z && normal[2] <= MAX_SCAN_NORMAL_Z;
    if (!inBand || !isFarFromKnownFaces(point) || !isWideFace(point, normal))
    {
        return;
    }
    BounceFace &face = faces[faceCount++];
    memcpy(face.point, point, sizeof(face.point));
    memcpy(face.normal, normal, sizeof(face.normal));
    Plugin_Printf("TUTORIAL BOUNCE face %d at (%.0f %.0f %.0f) normal z %.3f\n", faceCount - 1,
                  point[0], point[1], point[2], normal[2]);
}

// Every upward-facing surface of one column, top to bottom: after each hit the
// trace continues below the brush it hit (the sky box's roof comes first).
static void scanColumn(float x, float y)
{
    const float solidStep = 8.0f;
    const int maxSurfacesPerColumn = 64;
    float startZ = SCAN_HALF_SIZE;
    for (int surface = 0; surface < maxSurfacesPerColumn && faceCount < MAX_FACES; ++surface)
    {
        while (startZ > -SCAN_HALF_SIZE && isPointInSolid(x, y, startZ))
        {
            startZ -= solidStep;
        }
        trace_t trace;
        float point[3];
        if (startZ <= -SCAN_HALF_SIZE || !traceDown(x, y, startZ, -SCAN_HALF_SIZE, &trace, point))
        {
            return;
        }
        addFaceIfUsable(point, trace.normal);
        startZ = point[2] - 1.0f;
    }
}

static void findBounceFaces()
{
    for (float x = -SCAN_HALF_SIZE; x <= SCAN_HALF_SIZE && faceCount < MAX_FACES; x += SCAN_STEP)
    {
        for (float y = -SCAN_HALF_SIZE; y <= SCAN_HALF_SIZE && faceCount < MAX_FACES;
             y += SCAN_STEP)
        {
            scanColumn(x, y);
        }
    }
}

static bool isHullClear(const float *origin)
{
    trace_t trace;
    G_TraceCapsule(&trace, origin, playerMins, playerMaxs, origin, GROUND_ENTITY_NONE,
                   PLAYER_COLLISION_MASK);
    return !trace.startsolid && !trace.allsolid;
}

// A player in the air beside the face, moving straight into it and falling.
static playerState_t makeScenarioState(const Scenario &scenario, const BounceFace &face)
{
    float horizontalLength = hypotf(face.normal[0], face.normal[1]);
    float intoFace[2] = {-face.normal[0] / horizontalLength, -face.normal[1] / horizontalLength};

    playerState_t state;
    memset(&state, 0, sizeof(state));
    state.clientNum = TEST_CLIENT_NUM;
    state.commandTime = 100000;
    state.pm_type = 0;
    state.speed = PLAYER_SPEED;
    state.gravity = int(GRAVITY);
    state.groundEntityNum = GROUND_ENTITY_NONE;
    float backDistance = START_BACK_DISTANCE - scenario.startShift;
    state.origin[0] = face.point[0] - intoFace[0] * backDistance;
    state.origin[1] = face.point[1] - intoFace[1] * backDistance;
    state.origin[2] = face.point[2] + START_HEIGHT;
    state.velocity[0] = roundf(intoFace[0] * scenario.speedIntoFace);
    state.velocity[1] = roundf(intoFace[1] * scenario.speedIntoFace);
    state.velocity[2] = -scenario.fallSpeed;
    state.weapon = weaponIndex;
    state.weapons[weaponIndex >> 5] |= 1u << (weaponIndex & 31);
    state.viewHeightTarget = 60;
    state.viewHeightCurrent = 60;
    state.viewHeightLerpTarget = 60;
    state.moveSpeedScaleMultiplier = 1;
    if (scenario.jumping)
    {
        state.pm_flags |= PMF_JUMPING_FLAG;
        state.jumpTime = state.commandTime - 300;
        state.jumpOriginZ = face.point[2] + scenario.jumpLineHeight - Jump_GetHeight(&state);
    }
    return state;
}

static void runCommand(playerState_t &state, usercmd_t &previous, int frameMs)
{
    pmove_t movement;
    memset(&movement, 0, sizeof(movement));
    movement.ps = &state;
    movement.handler = 1;
    movement.tracemask = PLAYER_COLLISION_MASK;
    movement.maxSprintTimeMultiplier = 1;
    movement.cmd.serverTime = state.commandTime + frameMs;
    movement.cmd.weapon = state.weapon;
    movement.oldcmd = previous;
    bgs_s *previousMovementGlobals = bgs;
    bgs = &level_bgs;
    Pmove(&movement);
    bgs = previousMovementGlobals;
    previous = movement.cmd;
}

// Runs the scenario without keys until the player lands or time runs out. Each
// scenario starts like a spawn: no movement left over from the one before.
static void runScenario(const Scenario &scenario, Trajectory &trajectory)
{
    const BounceFace &face = faces[scenario.faceIndex];
    playerState_t state = makeScenarioState(scenario, face);
    trajectory.started = isHullClear(state.origin);
    trajectory.frameMs = scenario.frameMs;
    trajectory.jumpLineZ = face.point[2] + scenario.jumpLineHeight;
    memcpy(trajectory.startOrigin, state.origin, sizeof(state.origin));
    memcpy(trajectory.startVelocity, state.velocity, sizeof(state.velocity));
    trajectory.stepCount = 0;
    if (!trajectory.started)
    {
        return;
    }
    opencj_resetMovement(TEST_CLIENT_NUM);
    usercmd_t previous;
    memset(&previous, 0, sizeof(previous));
    previous.serverTime = state.commandTime;
    for (int elapsedMs = 0; elapsedMs < MAX_SCENARIO_MS; elapsedMs += scenario.frameMs)
    {
        runCommand(state, previous, scenario.frameMs);
        // Read after every command, as opencj_onClientMoveCommand does.
        trajectory.reportedBounce[trajectory.stepCount] =
            takeRealBounce && takeRealBounce(TEST_CLIENT_NUM);
        TrajectoryStep &step = trajectory.steps[trajectory.stepCount++];
        memcpy(step.origin, state.origin, sizeof(step.origin));
        memcpy(step.velocity, state.velocity, sizeof(step.velocity));
        step.flags = state.pm_flags;
        step.groundEntityNum = state.groundEntityNum;
        if (state.groundEntityNum != GROUND_ENTITY_NONE)
        {
            break;
        }
    }
}

static unsigned trajectoryHash(const Trajectory &trajectory)
{
    unsigned hash = 2166136261u;
    hashBytes(hash, &trajectory.stepCount, sizeof(trajectory.stepCount));
    for (int i = 0; i < trajectory.stepCount; ++i)
    {
        hashBytes(hash, &trajectory.steps[i], sizeof(TrajectoryStep));
    }
    return hash;
}

static const float *originBefore(const Trajectory &trajectory, int stepIndex)
{
    return stepIndex == 0 ? trajectory.startOrigin : trajectory.steps[stepIndex - 1].origin;
}

static const float *velocityBefore(const Trajectory &trajectory, int stepIndex)
{
    return stepIndex == 0 ? trajectory.startVelocity : trajectory.steps[stepIndex - 1].velocity;
}

// When a blocked player moved less than half of the velocity, Pmove replaces the
// velocity with the distance moved in that command divided by its time.
static bool isVelocityFromDistanceMoved(const Trajectory &trajectory, int stepIndex)
{
    const TrajectoryStep &step = trajectory.steps[stepIndex];
    const float *before = originBefore(trajectory, stepIndex);
    for (int axis = 0; axis < 3; ++axis)
    {
        float movedSpeed = (step.origin[axis] - before[axis]) * 1000.0f / trajectory.frameMs;
        if (fabsf(step.velocity[axis] - movedSpeed) > ROUNDING_TOLERANCE)
        {
            return false;
        }
    }
    return true;
}

static bool wasJumpingBefore(const Trajectory &trajectory, const Scenario &scenario, int stepIndex)
{
    if (stepIndex == 0)
    {
        return scenario.jumping;
    }
    return (trajectory.steps[stepIndex - 1].flags & PMF_JUMPING_FLAG) != 0;
}

// A stock bounce turns the fall of a jump into a rise in one command
// (cj-movement-mechanics, measuring.md). A failed bounce can also leave the face
// rising: as a weak hop, whose velocity is the distance moved, which a bounce's
// never is, or by sliding up the face after the jump has ended.
static bool isStockBounceAt(const Trajectory &trajectory, const Scenario &scenario, int stepIndex)
{
    bool wasFalling = velocityBefore(trajectory, stepIndex)[2] <= 0;
    bool rises = trajectory.steps[stepIndex].velocity[2] > MIN_BOUNCE_RISE;
    return wasJumpingBefore(trajectory, scenario, stepIndex) && wasFalling && rises &&
           !isVelocityFromDistanceMoved(trajectory, stepIndex);
}

static int firstStockBounce(const Trajectory &trajectory, const Scenario &scenario)
{
    for (int i = 0; i < trajectory.stepCount; ++i)
    {
        if (isStockBounceAt(trajectory, scenario, i))
        {
            return i;
        }
    }
    return -1;
}

// The first command after which two trajectories differ, or -1.
static int firstDifference(const Trajectory &first, const Trajectory &second)
{
    int commonCount = first.stepCount < second.stepCount ? first.stepCount : second.stepCount;
    for (int i = 0; i < commonCount; ++i)
    {
        if (memcmp(&first.steps[i], &second.steps[i], sizeof(TrajectoryStep)) != 0)
        {
            return i;
        }
    }
    return first.stepCount == second.stepCount ? -1 : commonCount;
}

static bool isNearVelocity(const float *velocity, const float *expected, float tolerance)
{
    for (int axis = 0; axis < 3; ++axis)
    {
        if (fabsf(velocity[axis] - expected[axis]) > tolerance)
        {
            return false;
        }
    }
    return true;
}

// The sweep every comparison uses.
static const float SPEEDS_INTO_FACE[] = {150, 300, 450};
static const float FALL_SPEEDS[] = {0, 250, 550, 900};
static const int FRAME_TIMES_MS[] = {3, 4, 8};
static const float START_SHIFTS[] = {0, 5, 11};

template <typename Visit> static void forEachScenario(bool jumping, float jumpLineHeight, Visit visit)
{
    for (int faceIndex = 0; faceIndex < faceCount; ++faceIndex)
    {
        for (float speed : SPEEDS_INTO_FACE)
        {
            for (float fallSpeed : FALL_SPEEDS)
            {
                for (int frameMs : FRAME_TIMES_MS)
                {
                    for (float shift : START_SHIFTS)
                    {
                        Scenario scenario = {faceIndex, speed,   fallSpeed,     frameMs,
                                             shift,     jumping, jumpLineHeight};
                        visit(scenario);
                    }
                }
            }
        }
    }
}

static void setAssists(int clientNum, float boostScale, bool easier)
{
    setBoostScale(clientNum, boostScale);
    setEasier(clientNum, easier);
}

// Trajectories are large; the checks below reuse these.
static Trajectory stockTrajectory;
static Trajectory boostedTrajectory;
static Trajectory easierTrajectory;
static Trajectory bothTrajectory;

struct SweepSummary
{
    unsigned hash;
    int started;
    int bounced;
};

static SweepSummary runSweep(bool jumping, float jumpLineHeight)
{
    SweepSummary summary = {2166136261u, 0, 0};
    forEachScenario(jumping, jumpLineHeight, [&](const Scenario &scenario) {
        runScenario(scenario, stockTrajectory);
        unsigned hash = trajectoryHash(stockTrajectory);
        hashBytes(summary.hash, &hash, sizeof(hash));
        if (stockTrajectory.started)
        {
            ++summary.started;
        }
        if (firstStockBounce(stockTrajectory, scenario) >= 0)
        {
            ++summary.bounced;
        }
    });
    return summary;
}

static void checkStockSweep()
{
    SweepSummary stock = runSweep(true, JUMP_LINE_HEIGHT);
    Plugin_Printf("TUTORIAL BOUNCE STOCK HASH %08x scenarios=%d bounces=%d\n", stock.hash,
                  stock.started, stock.bounced);
    check(stock.started > 100, "the sweep starts enough scenarios clear of geometry",
          stock.started);
    check(stock.bounced > 0 && stock.bounced < stock.started,
          "the stock sweep has both bounces and failed bounces", stock.bounced);
}

static void checkOtherClientSettingsDoNotLeak()
{
    SweepSummary stock = runSweep(true, JUMP_LINE_HEIGHT);
    setAssists(OTHER_CLIENT_NUM, TUTORIAL_BOUNCE_BOOST, true);
    SweepSummary withOtherAssisted = runSweep(true, JUMP_LINE_HEIGHT);
    setAssists(OTHER_CLIENT_NUM, 1.0f, false);
    check(withOtherAssisted.hash == stock.hash,
          "another player's assists leave this player's movement stock", withOtherAssisted.hash);
}

// Bounce boost starts with the command after a stock bounce: the velocity after
// it is the stock bounce velocity times the boost, less one command of gravity.
static bool isBoostedAfter(const Trajectory &boosted, const Trajectory &stock, int bounceIndex)
{
    const float *bounceVelocity = stock.steps[bounceIndex].velocity;
    float expected[3] = {bounceVelocity[0] * TUTORIAL_BOUNCE_BOOST,
                         bounceVelocity[1] * TUTORIAL_BOUNCE_BOOST,
                         bounceVelocity[2] * TUTORIAL_BOUNCE_BOOST -
                             GRAVITY * stock.frameMs / 1000.0f};
    const float gravityRoundingTolerance = 2.01f;
    return isNearVelocity(boosted.steps[bounceIndex + 1].velocity, expected,
                          gravityRoundingTolerance);
}

static void checkBounceBoost()
{
    int stockBounces = 0;
    int boostedBounces = 0;
    int stockFails = 0;
    int unchangedFails = 0;
    forEachScenario(true, JUMP_LINE_HEIGHT, [&](const Scenario &scenario) {
        runScenario(scenario, stockTrajectory);
        setAssists(TEST_CLIENT_NUM, TUTORIAL_BOUNCE_BOOST, false);
        runScenario(scenario, boostedTrajectory);
        setAssists(TEST_CLIENT_NUM, 1.0f, false);
        if (!stockTrajectory.started)
        {
            return;
        }
        int bounceIndex = firstStockBounce(stockTrajectory, scenario);
        int differenceIndex = firstDifference(stockTrajectory, boostedTrajectory);
        if (bounceIndex < 0)
        {
            ++stockFails;
            if (differenceIndex < 0)
            {
                ++unchangedFails;
            }
            return;
        }
        ++stockBounces;
        bool startsAfterBounce = differenceIndex == bounceIndex + 1 &&
                                 differenceIndex < boostedTrajectory.stepCount;
        if (startsAfterBounce && isBoostedAfter(boostedTrajectory, stockTrajectory, bounceIndex))
        {
            ++boostedBounces;
        }
    });
    Plugin_Printf("TUTORIAL BOUNCE boost: %d of %d stock bounces boosted, %d of %d failed "
                  "bounces unchanged\n",
                  boostedBounces, stockBounces, unchangedFails, stockFails);
    check(stockBounces > 0 && boostedBounces == stockBounces,
          "bounce boost scales every stock bounce, from the next command on",
          stockBounces - boostedBounces);
    check(unchangedFails == stockFails, "bounce boost leaves jumps that did not bounce unchanged",
          stockFails - unchangedFails);
}

static const int FRAME_TIME_COUNT = sizeof(FRAME_TIMES_MS) / sizeof(FRAME_TIMES_MS[0]);

struct EasierSummary
{
    int stockBounces;
    int unchangedBounces;
    int stockFails;
    int addedBounces;
    int jumpsAfterAdded;
    int boostedAdded;
    int fasterThanArrival;
    // Highest peak above the jump line per frame time, of stock and added bounces.
    float stockPeakAboveJumpLine[FRAME_TIME_COUNT];
    float addedPeakAboveJumpLine[FRAME_TIME_COUNT];
};

static int frameTimeIndex(int frameMs)
{
    for (int i = 0; i < FRAME_TIME_COUNT; ++i)
    {
        if (FRAME_TIMES_MS[i] == frameMs)
        {
            return i;
        }
    }
    return 0;
}

static float peakAboveJumpLine(const Trajectory &trajectory, int fromIndex)
{
    float peak = -GRAVITY;
    for (int i = fromIndex; i < trajectory.stepCount; ++i)
    {
        peak = fmaxf(peak, trajectory.steps[i].origin[2] - trajectory.jumpLineZ);
    }
    return peak;
}

// The jump has ended once the bounce starts, so it cannot bounce again.
static bool hasEndedJump(const Trajectory &trajectory, int addedIndex)
{
    for (int i = addedIndex; i < trajectory.stepCount; ++i)
    {
        if (trajectory.steps[i].flags & PMF_JUMPING_FLAG)
        {
            return false;
        }
    }
    return true;
}

static void compareEasierScenario(const Scenario &scenario, EasierSummary &summary)
{
    int bounceIndex = firstStockBounce(stockTrajectory, scenario);
    int differenceIndex = firstDifference(stockTrajectory, easierTrajectory);
    int frameIndex = frameTimeIndex(scenario.frameMs);
    if (bounceIndex >= 0)
    {
        ++summary.stockBounces;
        if (differenceIndex < 0)
        {
            ++summary.unchangedBounces;
        }
        summary.stockPeakAboveJumpLine[frameIndex] =
            fmaxf(summary.stockPeakAboveJumpLine[frameIndex],
                  peakAboveJumpLine(stockTrajectory, bounceIndex));
        return;
    }
    ++summary.stockFails;
    if (differenceIndex < 0 || differenceIndex >= easierTrajectory.stepCount)
    {
        return;
    }
    const float *addedVelocity = easierTrajectory.steps[differenceIndex].velocity;
    if (addedVelocity[2] <= MIN_BOUNCE_RISE)
    {
        return;
    }
    ++summary.addedBounces;
    // A stock bounce from a fall never leaves faster than the jump arrived: the
    // projection only redirects a fall when that lowers the speed.
    if (differenceIndex >= 1)
    {
        const float *arrival = velocityBefore(easierTrajectory, differenceIndex - 1);
        float arrivalSpeed = hypotf(arrival[0], arrival[1]);
        float leavingSpeed = hypotf(addedVelocity[0], addedVelocity[1]);
        if (leavingSpeed > arrivalSpeed + ROUNDING_TOLERANCE)
        {
            ++summary.fasterThanArrival;
        }
    }
    summary.addedPeakAboveJumpLine[frameIndex] =
        fmaxf(summary.addedPeakAboveJumpLine[frameIndex],
              peakAboveJumpLine(easierTrajectory, differenceIndex));
    if (!hasEndedJump(easierTrajectory, differenceIndex))
    {
        ++summary.jumpsAfterAdded;
    }
    // With both assists the added bounce starts boosted; gravity in that command
    // is not boosted, so allow it too.
    float expected[3] = {addedVelocity[0] * TUTORIAL_BOUNCE_BOOST,
                         addedVelocity[1] * TUTORIAL_BOUNCE_BOOST,
                         addedVelocity[2] * TUTORIAL_BOUNCE_BOOST};
    float tolerance = ROUNDING_TOLERANCE * 2 +
                      (TUTORIAL_BOUNCE_BOOST - 1) * GRAVITY * scenario.frameMs / 1000.0f;
    bool bothDiffersThere = firstDifference(stockTrajectory, bothTrajectory) == differenceIndex;
    if (bothDiffersThere && differenceIndex < bothTrajectory.stepCount &&
        isNearVelocity(bothTrajectory.steps[differenceIndex].velocity, expected, tolerance))
    {
        ++summary.boostedAdded;
    }
}

static void checkEasierBounce()
{
    EasierSummary summary;
    memset(&summary, 0, sizeof(summary));
    for (int i = 0; i < FRAME_TIME_COUNT; ++i)
    {
        summary.stockPeakAboveJumpLine[i] = -GRAVITY;
        summary.addedPeakAboveJumpLine[i] = -GRAVITY;
    }
    forEachScenario(true, JUMP_LINE_HEIGHT, [&](const Scenario &scenario) {
        runScenario(scenario, stockTrajectory);
        setAssists(TEST_CLIENT_NUM, 1.0f, true);
        runScenario(scenario, easierTrajectory);
        setAssists(TEST_CLIENT_NUM, TUTORIAL_BOUNCE_BOOST, true);
        runScenario(scenario, bothTrajectory);
        setAssists(TEST_CLIENT_NUM, 1.0f, false);
        if (stockTrajectory.started)
        {
            compareEasierScenario(scenario, summary);
        }
    });
    Plugin_Printf("TUTORIAL BOUNCE easier: %d of %d failed bounces now bounce, %d of %d stock "
                  "bounces unchanged, still jumping %d, boosted %d\n",
                  summary.addedBounces, summary.stockFails, summary.unchangedBounces,
                  summary.stockBounces, summary.jumpsAfterAdded, summary.boostedAdded);
    // Stock bounces too rise a little above the jump line: the cap assumes plain
    // gravity, and the next contact clip turns some speed into the face upward.
    const float peakTolerance = 1.0f;
    int framesHigherThanStock = 0;
    for (int i = 0; i < FRAME_TIME_COUNT; ++i)
    {
        Plugin_Printf("TUTORIAL BOUNCE peak above jump line at %d ms: stock %.2f, added %.2f\n",
                      FRAME_TIMES_MS[i], summary.stockPeakAboveJumpLine[i],
                      summary.addedPeakAboveJumpLine[i]);
        if (summary.addedPeakAboveJumpLine[i] >
            summary.stockPeakAboveJumpLine[i] + peakTolerance)
        {
            ++framesHigherThanStock;
        }
    }
    check(summary.unchangedBounces == summary.stockBounces,
          "easier bounce leaves stock bounces unchanged",
          summary.stockBounces - summary.unchangedBounces);
    check(summary.stockFails > 0 && summary.addedBounces * 2 >= summary.stockFails,
          "easier bounce turns at least half of the failed bounces into bounces",
          summary.addedBounces);
    check(framesHigherThanStock == 0,
          "an added bounce rises no higher above the jump line than stock bounces do",
          framesHigherThanStock);
    Plugin_Printf("TUTORIAL BOUNCE added bounces faster than their arrival: %d\n",
                  summary.fasterThanArrival);
    check(summary.fasterThanArrival == 0,
          "an added bounce never leaves faster horizontally than the jump arrived",
          summary.fasterThanArrival);
    check(summary.jumpsAfterAdded == 0, "an added bounce ends the jump, so it happens once",
          summary.jumpsAfterAdded);
    check(summary.boostedAdded == summary.addedBounces, "bounce boost also scales an added bounce",
          summary.addedBounces - summary.boostedAdded);
}

static void checkAssistsNeedJumpBelowJumpLine()
{
    // The jump line far below the face: a scenario cannot fall to it.
    const float lowJumpLineHeight = -3000.0f;
    setAssists(TEST_CLIENT_NUM, TUTORIAL_BOUNCE_BOOST, true);
    SweepSummary withoutJump = runSweep(false, JUMP_LINE_HEIGHT);
    SweepSummary aboveJumpLine = runSweep(true, lowJumpLineHeight);
    setAssists(TEST_CLIENT_NUM, 1.0f, false);
    SweepSummary stockWithoutJump = runSweep(false, JUMP_LINE_HEIGHT);
    SweepSummary stockAboveJumpLine = runSweep(true, lowJumpLineHeight);
    check(withoutJump.hash == stockWithoutJump.hash,
          "the assists never bounce a player who did not jump", withoutJump.bounced);
    check(aboveJumpLine.hash == stockAboveJumpLine.hash,
          "the assists never bounce above the jump line", aboveJumpLine.bounced);
}

struct ReportSummary
{
    int stockBounces;
    int reportedOnTime;
    int unexpectedReports;
    int smallRiseReports;
    int repeatedReports;
    // Contacts the old rule (jump flag cleared, vertical speed went up) reported.
    int oldRuleFailedBounces;
};

static int reportCount(const Trajectory &trajectory)
{
    int count = 0;
    for (int i = 0; i < trajectory.stepCount; ++i)
    {
        if (trajectory.reportedBounce[i])
        {
            ++count;
        }
    }
    return count;
}

// The detection this change replaced: the jump flag has just cleared and the
// vertical speed went up, and is not exactly 0.
static bool oldRuleReportsAt(const Trajectory &trajectory, const Scenario &scenario, int stepIndex)
{
    const TrajectoryStep &step = trajectory.steps[stepIndex];
    bool flagCleared = wasJumpingBefore(trajectory, scenario, stepIndex) &&
                       (step.flags & PMF_JUMPING_FLAG) == 0;
    bool speedWentUp = step.velocity[2] > velocityBefore(trajectory, stepIndex)[2];
    return flagCleared && speedWentUp && step.velocity[2] != 0;
}

// A rising redirect below this test's own bounce threshold: the trajectory
// cannot tell it from a hop, but it is not a weak hop or a slide.
static bool isSmallRiseAt(const Trajectory &trajectory, const Scenario &scenario, int stepIndex)
{
    float upSpeed = trajectory.steps[stepIndex].velocity[2];
    return wasJumpingBefore(trajectory, scenario, stepIndex) && upSpeed > 0 &&
           upSpeed <= MIN_BOUNCE_RISE && !isVelocityFromDistanceMoved(trajectory, stepIndex);
}

static void countReports(const Scenario &scenario, ReportSummary &summary)
{
    int bounceIndex = firstStockBounce(stockTrajectory, scenario);
    if (reportCount(stockTrajectory) > 1)
    {
        ++summary.repeatedReports;
    }
    if (bounceIndex >= 0)
    {
        ++summary.stockBounces;
        if (stockTrajectory.reportedBounce[bounceIndex])
        {
            ++summary.reportedOnTime;
        }
    }
    for (int i = 0; i < stockTrajectory.stepCount; ++i)
    {
        bool reported = stockTrajectory.reportedBounce[i];
        if (bounceIndex < 0 && oldRuleReportsAt(stockTrajectory, scenario, i) && !reported)
        {
            ++summary.oldRuleFailedBounces;
        }
        if (!reported || i == bounceIndex)
        {
            continue;
        }
        if (isSmallRiseAt(stockTrajectory, scenario, i))
        {
            ++summary.smallRiseReports;
        }
        else
        {
            ++summary.unexpectedReports;
        }
    }
}

static void checkStockBounceReports()
{
    ReportSummary summary;
    memset(&summary, 0, sizeof(summary));
    forEachScenario(true, JUMP_LINE_HEIGHT, [&](const Scenario &scenario) {
        runScenario(scenario, stockTrajectory);
        if (stockTrajectory.started)
        {
            countReports(scenario, summary);
        }
    });
    Plugin_Printf("TUTORIAL BOUNCE reports: %d of %d stock bounces reported in their command, "
                  "%d unexpected, %d small rises, %d repeated, %d failed bounces the old rule "
                  "reported\n",
                  summary.reportedOnTime, summary.stockBounces, summary.unexpectedReports,
                  summary.smallRiseReports, summary.repeatedReports,
                  summary.oldRuleFailedBounces);
    check(summary.stockBounces > 0 && summary.reportedOnTime == summary.stockBounces,
          "every stock bounce is reported in the command of the bounce",
          summary.stockBounces - summary.reportedOnTime);
    check(summary.unexpectedReports == 0,
          "a weak hop, a slide or a fall onto the face is never reported",
          summary.unexpectedReports);
    check(summary.repeatedReports == 0, "a jump is reported at most once",
          summary.repeatedReports);
    check(summary.oldRuleFailedBounces > 0,
          "the sweep has failed bounces the old rule reported, so the difference is tested",
          summary.oldRuleFailedBounces);
    int startedWithoutJump = 0;
    int reportsWithoutJump = 0;
    forEachScenario(false, JUMP_LINE_HEIGHT, [&](const Scenario &scenario) {
        runScenario(scenario, stockTrajectory);
        if (stockTrajectory.started)
        {
            ++startedWithoutJump;
        }
        reportsWithoutJump += reportCount(stockTrajectory);
    });
    check(startedWithoutJump > 0 && reportsWithoutJump == 0,
          "a player who did not jump is never reported", reportsWithoutJump);
}

// An added bounce is reported in its contact command: the command before the
// added velocity starts, where the trajectories still agree.
static void checkAddedBounceReports()
{
    int addedBounces = 0;
    int reportedAdded = 0;
    forEachScenario(true, JUMP_LINE_HEIGHT, [&](const Scenario &scenario) {
        runScenario(scenario, stockTrajectory);
        setAssists(TEST_CLIENT_NUM, 1.0f, true);
        runScenario(scenario, easierTrajectory);
        setAssists(TEST_CLIENT_NUM, 1.0f, false);
        bool stockBounced = firstStockBounce(stockTrajectory, scenario) >= 0;
        int differenceIndex = firstDifference(stockTrajectory, easierTrajectory);
        if (!stockTrajectory.started || stockBounced || differenceIndex < 1 ||
            differenceIndex >= easierTrajectory.stepCount)
        {
            return;
        }
        if (easierTrajectory.steps[differenceIndex].velocity[2] <= MIN_BOUNCE_RISE)
        {
            return;
        }
        ++addedBounces;
        if (easierTrajectory.reportedBounce[differenceIndex - 1] &&
            reportCount(easierTrajectory) == 1)
        {
            ++reportedAdded;
        }
    });
    Plugin_Printf("TUTORIAL BOUNCE added bounce reports: %d of %d\n", reportedAdded,
                  addedBounces);
    check(addedBounces > 0 && reportedAdded == addedBounces,
          "an easier-bounce bounce is reported once, in its contact command",
          addedBounces - reportedAdded);
}

static void runTests()
{
    weaponIndex = G_GetWeaponIndexForName("deserteagle_mp");
    check(weaponIndex > 0, "full-Pmove tests have their precached weapon", weaponIndex);
    findBounceFaces();
    check(faceCount >= 2, "the map has wide bounce faces to test on", faceCount);
    setBoostScale = (SetBoostScaleFunction)dlsym(RTLD_DEFAULT, "opencj_bounceSetBoostScale");
    setEasier = (SetEasierFunction)dlsym(RTLD_DEFAULT, "opencj_bounceSetEasier");
    takeRealBounce =
        (TakeRealBounceFunction)dlsym(RTLD_DEFAULT, "opencj_bounceTakeRealBounce");
    if (weaponIndex > 0 && faceCount > 0)
    {
        checkStockSweep();
        if (setBoostScale && setEasier)
        {
            check(!setBoostScale(TEST_CLIENT_NUM, 0.5f) && !setBoostScale(TEST_CLIENT_NUM, 2.5f),
                  "boost scales outside 1..2 are refused", 0);
            checkOtherClientSettingsDoNotLeak();
            checkBounceBoost();
            checkEasierBounce();
            checkAssistsNeedJumpBelowJumpLine();
        }
        else
        {
            Plugin_Printf("TUTORIAL BOUNCE engine without bounce assists: stock sweep only\n");
        }
        if (takeRealBounce)
        {
            checkStockBounceReports();
            if (setBoostScale && setEasier)
            {
                checkAddedBounceReports();
            }
        }
        else
        {
            Plugin_Printf("TUTORIAL BOUNCE engine without bounce reports: report checks skipped\n");
        }
    }
    opencj_initMovement(TEST_CLIENT_NUM);
    opencj_initMovement(OTHER_CLIENT_NUM);
    Plugin_Printf("TUTORIAL BOUNCE COMPLETE failures=%d checks=%d\n", failures, checks);
}

extern "C" int OnInit()
{
    return 0;
}

extern "C" void OnInfoRequest(pluginInfo_t *info)
{
    memset(info, 0, sizeof(*info));
    info->handlerVersion.major = PLUGIN_HANDLER_VERSION_MAJOR;
    strcpy(info->fullName, "OpenCJ tutorial bounce test");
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
