// Engine plugin that measures the FPS wheel strip's zones with the engine's own Pmove.
// For every strip column (one view yaw), key mode and speed range it runs 48 ms of air
// frames at 333, 250, 200 and 125 FPS, holding the strafe angle players hold, and prints
// which frame rate gained the most horizontal speed. run-fps-wheel-zones.py turns the
// output into client-mod/source/fps_wheel_zones.json, which build_fps_wheel.py draws.
// It runs inside an isolated server and sends nothing to a client.
#include "../../server-ext/opencj_autofps.hpp"
#include "../../cod4x-server/plugins/plugin_declarations.h"
#include <math.h>
#include <string.h>

extern "C"
{
    void Plugin_Printf(const char *format, ...);
    int Plugin_Cvar_VariableIntegerValue(const char *name);
    void Pmove(pmove_t *movement);
}

static const int GROUND_ENTITY_NONE = 1023;
static const int PLAYER_SPEED = 190;
static const int MOVE_FULL = 127;
// ClientThink_real's player collision mask.
static const int PLAYER_TRACE_MASK = 0x2810011;
// Strip texture width: one column per 360/8192 degrees (build_fps_wheel.STRIP_WIDTH_PX).
static const int STRIP_COLUMNS = 8192;
// World yaw shown at texture position 0 (build_fps_wheel.NORTH_YAW_DEGREES).
static const float NORTH_YAW_DEGREES = 90.0f;
// 48 ms is a whole number of 3, 4 and 8 ms frames; 200's ten 5 ms frames are scaled to it.
static const int COMPARISON_HORIZON_MS = 48;
static const int HAX_FRAMES = 10;
static const int HAX_FRAME_MS = 5;
// Players hold the wish direction about 2 degrees past the textbook angle
// acos((190 - 0.57) / speed) at 400-800 u/s and 0-2 degrees above (demo measurements,
// 2026-12-10); the zones barely move with this margin (engine sweep, same day).
static const float TEXTBOOK_FRAME_GAIN_UPS = 0.57f;
static const float STRAFE_ANGLE_MARGIN_DEGREES = 2.0f;

struct KeyMode
{
    const char *name;
    int forwardMove;
    int rightMove;
    // Wish direction relative to the view; positive turns the velocity left.
    float wishFromViewDegrees;
};

static const KeyMode KEY_MODES[] = {
    {"wa", MOVE_FULL, -MOVE_FULL, 45.0f},
    {"wd", MOVE_FULL, MOVE_FULL, -45.0f},
    {"a_", 0, -MOVE_FULL, 90.0f},
    {"d_", 0, MOVE_FULL, -90.0f},
};

struct SpeedRange
{
    const char *name;
    // Speed the strip is drawn for; the server picks the range by the player's speed.
    float drawSpeedUps;
};

// Engine sweep 2026-12-10: a map drawn at 450 u/s matches the engine's best rate within
// 0.1 u/s per second from 350 to 600 u/s; one drawn at 1000 within 0.2 from 800 to 1300.
static const SpeedRange SPEED_RANGES[] = {
    {"slow", 450.0f},
    {"fast", 1000.0f},
};

static const int FRAME_RATES[] = {333, 250, 200, 125};
static const int FRAME_RATE_COUNT = 4;
static const int HAX_ONLY_RATE = 200;

static usercmd_t makeCommand(const KeyMode &mode)
{
    usercmd_t command;
    memset(&command, 0, sizeof(command));
    command.forwardmove = mode.forwardMove;
    command.rightmove = mode.rightMove;
    return command;
}

static void stepAir(playerState_t &state, usercmd_t &previous, const KeyMode &mode, int frameMs,
                    float viewYawDegrees)
{
    // Far from any geometry, with no vertical speed carried: only horizontal movement counts.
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
    movement.cmd = makeCommand(mode);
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

static playerState_t makeAirState(int weapon, float speedUps, float headingDegrees)
{
    const float radiansPerDegree = float(M_PI / 180.0);
    playerState_t state;
    memset(&state, 0, sizeof(state));
    state.speed = PLAYER_SPEED;
    state.gravity = 800;
    state.groundEntityNum = GROUND_ENTITY_NONE;
    state.commandTime = 100000;
    state.weapon = weapon;
    state.weapons[weapon >> 5] |= 1u << (weapon & 31);
    state.viewHeightTarget = 60;
    state.viewHeightCurrent = 60;
    state.viewHeightLerpTarget = 60;
    state.moveSpeedScaleMultiplier = 1;
    // The engine keeps whole-unit velocity components between frames.
    state.velocity[0] = roundf(speedUps * cosf(headingDegrees * radiansPerDegree));
    state.velocity[1] = roundf(speedUps * sinf(headingDegrees * radiansPerDegree));
    return state;
}

// Horizontal speed gained over the comparison horizon, holding the strafe angle: each
// frame the view is set so the wish direction leads the current velocity by leadDegrees.
static float speedGainUps(int weapon, const KeyMode &mode, float speedUps, float viewYawDegrees,
                          float leadDegrees, int frameRate)
{
    const float degreesPerRadian = float(180.0 / M_PI);
    float wishDegrees = viewYawDegrees + mode.wishFromViewDegrees;
    playerState_t state = makeAirState(weapon, speedUps, wishDegrees - leadDegrees);
    usercmd_t previous = makeCommand(mode);
    previous.serverTime = state.commandTime;
    previous.weapon = weapon;
    float startSpeed = hypotf(state.velocity[0], state.velocity[1]);
    int frameMs = 1000 / frameRate;
    int frames = COMPARISON_HORIZON_MS / frameMs;
    if (frameRate == HAX_ONLY_RATE)
    {
        frameMs = HAX_FRAME_MS;
        frames = HAX_FRAMES;
    }
    for (int frame = 0; frame < frames; ++frame)
    {
        float headingDegrees = atan2f(state.velocity[1], state.velocity[0]) * degreesPerRadian;
        float frameViewYaw = headingDegrees + leadDegrees - mode.wishFromViewDegrees;
        stepAir(state, previous, mode, frameMs, frameViewYaw);
    }
    float gain = hypotf(state.velocity[0], state.velocity[1]) - startSpeed;
    if (frameRate == HAX_ONLY_RATE)
    {
        return gain * COMPARISON_HORIZON_MS / float(frames * frameMs);
    }
    return gain;
}

// Printed where no rate gains speed over the horizon: above about 600 u/s, roughly 26-35
// degrees past an axis, every rate loses a little and only turning on reaches 333's zone.
// Showing the rate that loses least there told players to stop turning (2026-12-10 demo).
static const int NO_GAIN = 0;

// The rate that ends the horizon fastest (ties keep the earlier rate), or NO_GAIN.
static int fastestRate(const float *gains, bool includeHax)
{
    int best = NO_GAIN;
    float bestGain = 0.0f;
    for (int index = 0; index < FRAME_RATE_COUNT; ++index)
    {
        if (FRAME_RATES[index] == HAX_ONLY_RATE && !includeHax)
        {
            continue;
        }
        if (gains[index] > bestGain)
        {
            bestGain = gains[index];
            best = FRAME_RATES[index];
        }
    }
    return best;
}

static void measureStrip(int weapon, const KeyMode &mode, const SpeedRange &range)
{
    const float degreesPerRadian = float(180.0 / M_PI);
    float textbookDegrees =
        acosf((PLAYER_SPEED - TEXTBOOK_FRAME_GAIN_UPS) / range.drawSpeedUps) * degreesPerRadian;
    float leadDegrees = textbookDegrees + STRAFE_ANGLE_MARGIN_DEGREES;
    if (mode.wishFromViewDegrees < 0)
    {
        leadDegrees = -leadDegrees;
    }
    int previousStandard = -1;
    int previousHax = -1;
    for (int column = 0; column < STRIP_COLUMNS; ++column)
    {
        float viewYawDegrees = NORTH_YAW_DEGREES - 360.0f * (column + 0.5f) / STRIP_COLUMNS;
        float gains[FRAME_RATE_COUNT];
        for (int index = 0; index < FRAME_RATE_COUNT; ++index)
        {
            gains[index] = speedGainUps(weapon, mode, range.drawSpeedUps, viewYawDegrees,
                                        leadDegrees, FRAME_RATES[index]);
        }
        int standard = fastestRate(gains, false);
        int hax = fastestRate(gains, true);
        if (standard != previousStandard)
        {
            Plugin_Printf("FPSWHEEL ZONES RUN %s s %s %d %d\n", mode.name, range.name, column,
                          standard);
            previousStandard = standard;
        }
        if (hax != previousHax)
        {
            Plugin_Printf("FPSWHEEL ZONES RUN %s h %s %d %d\n", mode.name, range.name, column, hax);
            previousHax = hax;
        }
    }
}

static void measureAllStrips()
{
    int weapon = G_GetWeaponIndexForName("deserteagle_mp");
    if (weapon <= 0)
    {
        Plugin_Printf("FPSWHEEL ZONES COMPLETE failures=1 (deserteagle_mp is not precached)\n");
        return;
    }
    for (const KeyMode &mode : KEY_MODES)
    {
        for (const SpeedRange &range : SPEED_RANGES)
        {
            measureStrip(weapon, mode, range);
        }
    }
    Plugin_Printf("FPSWHEEL ZONES COMPLETE failures=0\n");
}

extern "C" int OnInit()
{
    return 0;
}

extern "C" void OnInfoRequest(pluginInfo_t *info)
{
    memset(info, 0, sizeof(*info));
    info->handlerVersion.major = PLUGIN_HANDLER_VERSION_MAJOR;
    strcpy(info->fullName, "OpenCJ FPS wheel zone measurement");
    info->pluginVersion.major = 1;
}

// Waits until the map runs so the engine's movement tables are initialized.
extern "C" void OnFrame()
{
    static int framesRunning = 0;
    static bool measured = false;
    if (measured || Plugin_Cvar_VariableIntegerValue("sv_running") == 0)
    {
        return;
    }
    ++framesRunning;
    if (framesRunning < 20)
    {
        return;
    }
    measured = true;
    measureAllStrips();
}
