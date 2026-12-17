// Engine plugin test for the tutorial auto-FPS rule (server-ext/opencj_autofps.cpp).
// Runs inside an isolated server built with that file, because the rule uses the
// engine's own air acceleration. Calls the shipped selection function on
// synthetic player states; it does not send anything to a client.
// The module header declares the rule and brings in the engine types.
#include "../../server-ext/opencj_autofps.hpp"
#include "../../cod4x-server/plugins/plugin_declarations.h"
#include <string.h>
#include <limits.h>
#include <math.h>
#include <stdlib.h>
#include <initializer_list>

extern "C"
{
    void Plugin_Printf(const char *format, ...);
    int Plugin_Cvar_VariableIntegerValue(const char *name);
    void Pmove(pmove_t *movement);
}

static const int GROUND_ENTITY_NONE = 1023;
static const int GROUND_ENTITY_WORLD = 1022;
static const int PLAYER_SPEED = 190;
// Vertical speed of a normal jump, 371 ms from its peak at 333 FPS.
static const float JUMP_TAKEOFF_SPEED = 247.0f;
// Vertical speed just after a typical bounce.
static const float BOUNCE_CLIMB_SPEED = 900.0f;

static int checks;
static int failures;

static void check(bool passed, const char *label, int got)
{
    ++checks;
    if (passed)
    {
        Plugin_Printf("TUTORIAL AUTOFPS PASS: %s\n", label);
        return;
    }
    ++failures;
    Plugin_Printf("TUTORIAL AUTOFPS FAIL: %s (got %d)\n", label, got);
}

static playerState_t makePlayerState(int groundEntity, float verticalSpeed)
{
    playerState_t state;
    memset(&state, 0, sizeof(state));
    state.pm_type = 0;
    state.speed = PLAYER_SPEED;
    state.gravity = 800;
    state.groundEntityNum = groundEntity;
    state.velocity[0] = 250;
    state.velocity[1] = 100;
    state.velocity[2] = verticalSpeed;
    state.oldVelocity[0] = 250;
    state.oldVelocity[1] = 100;
    state.viewangles[1] = 30;
    return state;
}

static usercmd_t makeMovementCommand(int forwardMove, int rightMove)
{
    usercmd_t movementCommand;
    memset(&movementCommand, 0, sizeof(movementCommand));
    movementCommand.forwardmove = forwardMove;
    movementCommand.rightmove = rightMove;
    return movementCommand;
}

static bool isSupportedFrameRate(int frameRate)
{
    return frameRate == 333 || frameRate == 250 || frameRate == 125;
}

static void checkMovementChoices()
{
    usercmd_t strafe = makeMovementCommand(127, 127);
    usercmd_t noKeys = makeMovementCommand(0, 0);

    // Standing: 333, and standing ends any RPG push rise.
    AutoFpsPushRise pushRise = {true, false, false};
    playerState_t standing = makePlayerState(GROUND_ENTITY_WORLD, 0);
    int chosenFrameRate = opencj_autoFpsChooseFrameRate(&pushRise, &standing, &strafe);
    check(chosenFrameRate == 333, "standing gets 333", chosenFrameRate);
    check(!pushRise.active, "standing ends a push rise", pushRise.active);

    // A normal jump is not a push rise: the air choice is the fastest of all three.
    playerState_t rising = makePlayerState(GROUND_ENTITY_NONE, JUMP_TAKEOFF_SPEED);
    chosenFrameRate = opencj_autoFpsChooseFrameRate(&pushRise, &rising, &strafe);
    check(isSupportedFrameRate(chosenFrameRate), "a normal jump chooses a supported frame rate",
          chosenFrameRate);
    check(!pushRise.active, "a normal jump does not start a push rise", pushRise.active);

    // RPG push rise at speed: 333 while it climbs faster than 300 units/s.
    pushRise = AutoFpsPushRise{true, false, false};
    playerState_t fastRise = makePlayerState(GROUND_ENTITY_NONE, 301);
    fastRise.velocity[0] = 400;
    chosenFrameRate = opencj_autoFpsChooseFrameRate(&pushRise, &fastRise, &strafe);
    check(chosenFrameRate == 333, "push rise above 300 units/s keeps 333", chosenFrameRate);
    check(pushRise.active, "push rise continues", pushRise.active);
    playerState_t slowRise = makePlayerState(GROUND_ENTITY_NONE, 300);
    slowRise.velocity[0] = 400;
    chosenFrameRate = opencj_autoFpsChooseFrameRate(&pushRise, &slowRise, &strafe);
    check(isSupportedFrameRate(chosenFrameRate), "300 units/s ends the push rise",
          chosenFrameRate);
    check(!pushRise.active, "push rise ended", pushRise.active);

    // A slow push rise (a height jump) keeps 333 to its peak.
    pushRise = AutoFpsPushRise{true, false, false};
    playerState_t slowHeightRise = makePlayerState(GROUND_ENTITY_NONE, 100);
    slowHeightRise.velocity[0] = 259;
    slowHeightRise.velocity[1] = 0;
    chosenFrameRate = opencj_autoFpsChooseFrameRate(&pushRise, &slowHeightRise, &strafe);
    check(chosenFrameRate == 333 && pushRise.active, "a slow push rise keeps 333 below 300 units/s",
          chosenFrameRate);
    slowHeightRise.velocity[2] = 0;
    chosenFrameRate = opencj_autoFpsChooseFrameRate(&pushRise, &slowHeightRise, &strafe);
    check(!pushRise.active, "a slow push rise ends at its peak", pushRise.active);
    pushRise = AutoFpsPushRise{true, false, false};
    slowHeightRise.velocity[0] = 261;
    slowHeightRise.velocity[2] = 100;
    chosenFrameRate = opencj_autoFpsChooseFrameRate(&pushRise, &slowHeightRise, &strafe);
    check(!pushRise.active, "from 260 units/s across, a push rise ends at 300 units/s up",
          pushRise.active);
    // Judged on its first command: a slow push rise keeps 333 to its peak even
    // once the strafe has taken it past 260 units/s (demo meh, 2026-12-17).
    pushRise = AutoFpsPushRise{true, false, false};
    playerState_t speedingHeightRise = makePlayerState(GROUND_ENTITY_NONE, 600);
    speedingHeightRise.velocity[0] = 200;
    chosenFrameRate = opencj_autoFpsChooseFrameRate(&pushRise, &speedingHeightRise, &strafe);
    speedingHeightRise.velocity[0] = 380;
    speedingHeightRise.velocity[2] = 150;
    chosenFrameRate = opencj_autoFpsChooseFrameRate(&pushRise, &speedingHeightRise, &strafe);
    check(chosenFrameRate == 333 && pushRise.active,
          "a push rise that started slow keeps 333 to its peak after passing 260 units/s across",
          chosenFrameRate);

    // Falling without movement keys: nothing to compare, keep 250.
    playerState_t falling = makePlayerState(GROUND_ENTITY_NONE, -300);
    chosenFrameRate = opencj_autoFpsChooseFrameRate(&pushRise, &falling, &noKeys);
    check(chosenFrameRate == 250, "falling without keys gets 250", chosenFrameRate);

    // A strafe switch from a recorded mp_futile_fixed attempt (2026-11-22): W+A
    // just after switching from W+D. Replaying the player's own mouse through
    // the engine, 333 gained the most speed (and the player chose 333 there);
    // the earlier 240 ms held-view comparison picked 250.
    playerState_t strafeSwitch = makePlayerState(GROUND_ENTITY_NONE, -823);
    strafeSwitch.pm_flags = 16384;
    strafeSwitch.velocity[0] = 297;
    strafeSwitch.velocity[1] = -505;
    strafeSwitch.oldVelocity[0] = 245.0117f;
    strafeSwitch.oldVelocity[1] = -373.8143f;
    strafeSwitch.viewangles[1] = -28.3228f;
    usercmd_t forwardLeft = makeMovementCommand(127, -127);
    chosenFrameRate = opencj_autoFpsChooseFrameRate(&pushRise, &strafeSwitch, &forwardLeft);
    check(chosenFrameRate == 333, "recorded strafe switch gets 333", chosenFrameRate);

    // Landing returns to 333.
    chosenFrameRate = opencj_autoFpsChooseFrameRate(&pushRise, &standing, &strafe);
    check(chosenFrameRate == 333, "landing returns to 333", chosenFrameRate);

    // After a push the rule treats the climb as a new rise: 333 for height.
    pushRise = AutoFpsPushRise{true, false, false};
    playerState_t pushed = makePlayerState(GROUND_ENTITY_NONE, BOUNCE_CLIMB_SPEED);
    chosenFrameRate = opencj_autoFpsChooseFrameRate(&pushRise, &pushed, &strafe);
    check(chosenFrameRate == 333, "climb after a push gets 333", chosenFrameRate);
}

static void checkUpwardGainTiming()
{
    // Upward gains over one command (bounce or push). Values from the dev
    // server log: a bounce at -920 -> 942, an RPG while climbing 916 -> 975.
    check(opencj_autoFpsIsUpwardGain(-920, 942), "bounce is an upward gain", 1);
    check(opencj_autoFpsIsUpwardGain(916, 975), "RPG while climbing is an upward gain", 1);
    check(!opencj_autoFpsIsUpwardGain(-961, -701), "slowing a fall without rising is no gain", 0);
    check(!opencj_autoFpsIsUpwardGain(200, 230), "small upward change is ignored", 0);
    check(!opencj_autoFpsIsUpwardGain(300, 298), "gravity is no gain", 0);

    // A gain is an RPG push only near a shot, before or after it.
    check(opencj_autoFpsIsWithinRPGWindow(1000, 1300), "gain 300 ms after shot is linked", 1);
    check(opencj_autoFpsIsWithinRPGWindow(1300, 1000), "shot 300 ms after gain is linked", 1);
    check(opencj_autoFpsIsWithinRPGWindow(1000, 1500), "500 ms is still linked", 1);
    check(!opencj_autoFpsIsWithinRPGWindow(1000, 1501), "over 500 ms is not linked", 0);

    check(!opencj_autoFpsIsWithinRPGWindow(INT_MIN, 0), "distant times cannot overflow into a push",
          0);
    check(!opencj_autoFpsIsWithinRPGWindow(0, INT_MIN), "reversed distant times remain unrelated",
          0);
    check(!opencj_autoFpsIsWithinRPGWindow(INT_MIN, INT_MAX),
          "opposite integer limits remain unrelated", 0);
    check(opencj_autoFpsIsWithinRPGWindow(INT_MAX - 500, INT_MAX),
          "nearby upper-limit times still link", 1);
    check(opencj_autoFpsIsWithinRPGWindow(INT_MIN, INT_MIN + 500),
          "nearby lower-limit times still link", 1);
}

// A W+A command points 45 degrees left of the view. Choose the velocity and
// wish angle independently from the controller; rounded components match Pmove.
static playerState_t makeStrafeState(float speed, float headingDegrees, float wishOffsetDegrees)
{
    playerState_t state = makePlayerState(GROUND_ENTITY_NONE, -100);
    const float radiansPerDegree = float(M_PI / 180.0);
    state.origin[2] = 1000;
    state.velocity[0] = roundf(speed * cosf(headingDegrees * radiansPerDegree));
    state.velocity[1] = roundf(speed * sinf(headingDegrees * radiansPerDegree));
    state.oldVelocity[0] = state.velocity[0];
    state.oldVelocity[1] = state.velocity[1];
    state.viewangles[1] = headingDegrees + wishOffsetDegrees - 45;
    return state;
}

static int updateController(AutoFpsController &controller, playerState_t &state,
                            usercmd_t &command, int commandTime, int deliveryLeadMs,
                            AutoFpsRates rates = AUTO_FPS_RATES_STANDARD)
{
    state.commandTime = commandTime;
    command.serverTime = commandTime;
    return opencj_autoFpsUpdateController(&controller, &state, &command, deliveryLeadMs,
                                          AUTO_FPS_STEERING_VIEW, rates);
}

static void checkDirectionalChoices()
{
    // Independent engine measurements establish these broad standard-FPS bands
    // at 320 u/s, away from their rounding cutoffs.
    const float headings[] = {45, 70, 88};
    const int expectedFrameRates[] = {333, 250, 125};
    const char *labels[] = {
        "middle of a 320 u/s turn chooses 333",
        "approaching the axis at 320 u/s chooses 250",
        "near the axis at 320 u/s chooses 125",
    };
    usercmd_t command = makeMovementCommand(127, -127);
    for (int index = 0; index < 3; ++index)
    {
        AutoFpsController controller = {};
        playerState_t state = makeStrafeState(320, headings[index], 55);
        int chosen = updateController(controller, state, command, 1000, 0);
        check(chosen == expectedFrameRates[index], labels[index], chosen);
    }
}

// A checkpoint is no longer an input: a long rise keeps the 48 ms speed choice.
// Until 2026-12-09 a checkpoint 1500 units ahead made this rise prefer 333's
// longer air time.
static void checkRisingSpeedChoice()
{
    // 320 u/s at a 62 degree heading, W+A: 250 gains a little more speed than
    // 333 in 48 ms.
    usercmd_t command = makeMovementCommand(127, -127);
    AutoFpsController controller = {};
    playerState_t rising = makeStrafeState(320, 62, 55);
    rising.velocity[2] = BOUNCE_CLIMB_SPEED;
    int chosen = updateController(controller, rising, command, 1000, 0);
    check(chosen == 250, "a long rise keeps the 48 ms speed lead of 250", chosen);
}

static void checkImmediateTakeoffExit()
{
    AutoFpsController controller = {};
    usercmd_t command = makeMovementCommand(127, -127);
    playerState_t state = makeStrafeState(250, 90, 41);
    state.groundEntityNum = GROUND_ENTITY_WORLD;
    int chosen = updateController(controller, state, command, 1000, 50);
    check(chosen == 333, "takeoff preparation uses 333 on the ground", chosen);

    state.groundEntityNum = GROUND_ENTITY_NONE;
    state.velocity[2] = JUMP_TAKEOFF_SPEED;
    state.pm_flags |= 0x4000; // PMF_JUMPING: actual ordinary takeoff.
    state.jumpTime = 1003;
    chosen = updateController(controller, state, command, 1003, 50);
    check(chosen == 250, "first near-axis air command releases ground 333 immediately", chosen);
    check(!controller.pushRise.active, "ordinary takeoff creates no RPG hold", controller.pushRise.active);
}

// The rise after an RPG push keeps 333 through the full controller and ends
// once it climbs at 300 units/s or less, well before the peak.
static void checkPushRiseThroughController()
{
    AutoFpsController controller = {};
    usercmd_t noKeys = makeMovementCommand(0, 0);
    playerState_t state = makePlayerState(GROUND_ENTITY_NONE, 400);
    // Fast across, so the rise ends by its vertical speed (not a height jump).
    state.velocity[0] = 400;
    state.oldVelocity[0] = 400;
    state.origin[2] = 1000;
    int chosen = updateController(controller, state, noKeys, 1000, 0);
    check(chosen == 250, "a rise without an RPG push adds no 333 hold", chosen);

    opencj_autoFpsResetController(&controller);
    controller.pushRise = AutoFpsPushRise{true, false, false};
    chosen = updateController(controller, state, noKeys, 1000, 50);
    check(chosen == 333 && controller.pushRise.active, "a fast RPG rise keeps 333", chosen);
    state.velocity[2] = 300;
    chosen = updateController(controller, state, noKeys, 1004, 50);
    check(chosen == 250 && !controller.pushRise.active,
          "an RPG rise ends at 300 units/s, before its peak", chosen);
}

// A strafe turning away from a wall keeps 333 (the caller sets
// wallTurnHolds333 from opencj_autoStrafeHoldsHeight for every command), also
// on the first command of a flight, whose history reset clears the controller.
static void checkWallTurnHolds333()
{
    // 320 u/s at a 62 degree heading, W+A: the speed choice alone takes 250.
    usercmd_t command = makeMovementCommand(127, -127);
    AutoFpsController controller = {};
    playerState_t rising = makeStrafeState(320, 62, 55);
    rising.velocity[2] = BOUNCE_CLIMB_SPEED;
    int chosen = updateController(controller, rising, command, 1000, 0);
    check(chosen == 250, "this rise takes 250 without a wall turn", chosen);

    opencj_autoFpsResetController(&controller);
    controller.wallTurnHolds333 = true;
    chosen = updateController(controller, rising, command, 1000, 0);
    check(chosen == 333, "a wall turn keeps 333 where the speed choice takes 250", chosen);

    // An expected Auto RPG push keeps 333 the same way (opencj_autoFpsExpectPush).
    opencj_autoFpsResetController(&controller);
    controller.pushExpected = true;
    chosen = updateController(controller, rising, command, 1000, 0);
    check(chosen == 333, "an expected RPG push keeps 333 where the speed choice takes 250", chosen);
}

// The rise after a bounce (an upward gain in the air without an RPG push) keeps
// 333 by its upward speed: to its peak up to 955 units/s, for 500 ms up to
// 1340, not at all above (a player's own FPS on recorded bounces, 2026-12-17).
static int runBounce(AutoFpsController &controller, float verticalSpeed, int *commandTime)
{
    usercmd_t command = makeMovementCommand(127, -127);
    playerState_t falling = makeStrafeState(320, 62, 55);
    falling.velocity[2] = -verticalSpeed;
    *commandTime = 1000;
    updateController(controller, falling, command, *commandTime, 0);
    playerState_t rising = makeStrafeState(320, 62, 55);
    rising.velocity[2] = verticalSpeed;
    *commandTime += 4;
    return updateController(controller, rising, command, *commandTime, 0);
}

// Continues a bounce's rise in 48 ms commands until elapsedMs after the bounce
// command, ending at verticalSpeed.
static int continueRise(AutoFpsController &controller, int bounceTime, int elapsedMs, float verticalSpeed)
{
    usercmd_t command = makeMovementCommand(127, -127);
    playerState_t rising = makeStrafeState(320, 62, 55);
    int chosen = 0;
    for (int commandTime = bounceTime + 48; commandTime <= bounceTime + elapsedMs; commandTime += 48)
    {
        rising.velocity[2] = verticalSpeed;
        chosen = updateController(controller, rising, command, commandTime, 0);
    }
    rising.velocity[2] = verticalSpeed;
    return updateController(controller, rising, command, bounceTime + elapsedMs, 0);
}

static void checkBounceRise()
{
    // 320 u/s at a 62 degree heading, W+A: the speed choice alone takes 250.
    AutoFpsController controller = {};
    int bounceTime = 0;
    int chosen = runBounce(controller, 900, &bounceTime);
    check(chosen == 333 && controller.bounceRise.active, "a bounce up at 900 units/s takes 333", chosen);
    chosen = continueRise(controller, bounceTime, 1100, 20);
    check(chosen == 333, "a bounce up at 900 units/s keeps 333 to its peak", chosen);
    chosen = continueRise(controller, bounceTime + 1104, 4, -2);
    check(chosen == 250 && !controller.bounceRise.active, "past its peak the speed choice decides", chosen);

    controller = {};
    chosen = runBounce(controller, 1100, &bounceTime);
    check(chosen == 333, "a bounce up at 1100 units/s takes 333", chosen);
    chosen = continueRise(controller, bounceTime, 496, 770);
    check(chosen == 333, "a bounce up at 1100 units/s keeps 333 for 500 ms", chosen);
    chosen = continueRise(controller, bounceTime + 496, 8, 765);
    check(chosen == 250 && !controller.bounceRise.active,
          "after 500 ms the speed choice decides a bounce up at 1100 units/s", chosen);

    controller = {};
    chosen = runBounce(controller, 1450, &bounceTime);
    check(chosen == 250 && !controller.bounceRise.active,
          "a bounce up at 1450 units/s keeps the speed choice", chosen);

    // A bounce due within the switch lead (the caller's look-ahead) holds 333
    // before it, so 333 is in effect at the bounce.
    controller = {};
    usercmd_t command = makeMovementCommand(127, -127);
    playerState_t falling = makeStrafeState(320, 62, 55);
    falling.velocity[2] = -900;
    chosen = updateController(controller, falling, command, 1000, 0);
    check(chosen == 250, "this fall takes 250 by speed", chosen);
    controller.bounceExpected = true;
    chosen = updateController(controller, falling, command, 1004, 0);
    check(chosen == 333, "an expected bounce takes 333 before it", chosen);
}

static void checkWeak333Return()
{
    AutoFpsController controller = {};
    usercmd_t command = makeMovementCommand(127, -127);
    playerState_t state = makeStrafeState(450, 10, 65);
    int chosen = updateController(controller, state, command, 1000, 0);
    check(chosen == 250, "narrow wish angle establishes a 250 phase", chosen);

    state = makeStrafeState(450, 10, 70);
    chosen = updateController(controller, state, command, 1004, 0);
    check(chosen == 250, "one weak 333 opportunity does not restart 333", chosen);
    state = makeStrafeState(450, 10, 65);
    chosen = updateController(controller, state, command, 1008, 0);
    check(chosen == 250, "ending the weak opportunity preserves 250", chosen);

    // A real sustained opportunity may still choose 333; this is not a
    // monotonic 333 -> 250 -> 125 lock for the entire jump.
    state = makeStrafeState(450, 10, 70);
    for (int commandTime = 1012; commandTime <= 1060; commandTime += 4)
    {
        chosen = updateController(controller, state, command, commandTime, 0);
    }
    check(chosen == 333, "sustained same-strafe advantage can return to 333", chosen);
}

static void checkNewStrafeAndReset()
{
    AutoFpsController controller = {};
    usercmd_t command = makeMovementCommand(127, -127);
    playerState_t state = makeStrafeState(450, 80, 45);
    int chosen = updateController(controller, state, command, 1000, 0);
    check(chosen == 250, "narrow left strafe starts at 250", chosen);

    // Mirror the weak 333 heading band, now turning right with W+D.
    command = makeMovementCommand(127, 127);
    state.viewangles[1] = 55;
    chosen = updateController(controller, state, command, 1004, 0);
    check(chosen == 333, "a genuine opposite strafe can use 333 immediately", chosen);
    check(!controller.pending333, "new strafe discards old 333 confirmation", controller.pending333);

    controller.pushRise = AutoFpsPushRise{true, false, false};
    state.groundEntityNum = GROUND_ENTITY_WORLD;
    chosen = updateController(controller, state, command, 1008, 50);
    check(chosen == 333, "landing restores ground FPS", chosen);
    check(!controller.pushRise.active, "landing clears a pending RPG rise", controller.pushRise.active);

    opencj_autoFpsResetController(&controller);
    check(!controller.hasMovementHistory && !controller.pending333 && !controller.pushRise.active,
          "disabling or re-enabling control starts without old jump state", controller.lastChoice);
    check(controller.lastChoice == 0, "reset forgets the previous request", controller.lastChoice);
}

static void checkCommandClockAndObservedCap()
{
    AutoFpsController controller = {};
    usercmd_t command = makeMovementCommand(127, -127);
    playerState_t state = makeStrafeState(320, 45, 55);
    updateController(controller, state, command, 2000, 0);
    updateController(controller, state, command, 2003, 0);
    updateController(controller, state, command, 2006, 0);
    check(controller.observedFrameRate == 333, "repeated 3 ms commands establish applied 333",
          controller.observedFrameRate);
    updateController(controller, state, command, 2010, 0);
    check(controller.observedFrameRate == 333, "one clock-nudged 4 ms frame preserves applied 333",
          controller.observedFrameRate);
    updateController(controller, state, command, 2013, 0);
    updateController(controller, state, command, 2017, 0);
    updateController(controller, state, command, 2021, 0);
    check(controller.observedFrameRate == 250, "repeated 4 ms commands establish applied 250",
          controller.observedFrameRate);

    state.viewangles[1] += 1;
    updateController(controller, state, command, 2025, 50);
    check(fabsf(controller.yawRateRadiansPerMs) > 0,
          "successive mouse samples establish a turn prediction", 1);
    updateController(controller, state, command, 1900, 50);
    check(controller.yawRateRadiansPerMs == 0 && !controller.pending333,
          "reversed command time discards stale prediction and confirmation", controller.lastChoice);
    state.viewangles[1] += 1;
    updateController(controller, state, command, 1904, 50);
    updateController(controller, state, command, 2100, 50);
    check(controller.yawRateRadiansPerMs == 0 && !controller.pending333,
          "a long command gap discards stale prediction and confirmation", controller.lastChoice);
}

static void checkMouseJitterAndReversal()
{
    AutoFpsController controller = {};
    usercmd_t command = makeMovementCommand(127, -127);
    playerState_t state = makeStrafeState(450, 10, 65);
    updateController(controller, state, command, 1000, 0);
    bool qualifiedThroughJitter = true;
    int commandTime = 1000;
    for (int sample = 1; sample <= 24; ++sample)
    {
        commandTime += 4;
        if (sample % 3 == 0)
        {
            state.viewangles[1] -= 0.02f;
        }
        else
        {
            state.viewangles[1] += 1;
        }
        updateController(controller, state, command, commandTime, 0);
        if (sample >= 6 && (controller.turnHistoryMs < 24 || controller.yawRateRadiansPerMs <= 0))
        {
            qualifiedThroughJitter = false;
        }
    }
    check(qualifiedThroughJitter,
          "small opposite mouse quanta do not starve qualified forward-turn history",
          controller.turnHistoryMs);

    // Begin with an existing weak 333 return waiting while 250 remains selected.
    // This is controller state, not a reconstruction of its smoothing formula.
    controller.lastChoice = 250;
    controller.pending333 = true;
    controller.pending333StartTime = commandTime;
    bool reversed = false;
    for (int sample = 0; sample < 16; ++sample)
    {
        commandTime += 4;
        state.viewangles[1] -= 1;
        updateController(controller, state, command, commandTime, 0);
        if (controller.yawRateRadiansPerMs < 0)
        {
            reversed = true;
            break;
        }
    }
    check(reversed && controller.turnHistoryMs >= 24,
          "sustained mouse reversal changes direction without losing qualified history",
          controller.turnHistoryMs);
    check(reversed && !controller.pending333,
          "confirmed mouse reversal discards the old 333 confirmation", controller.pending333);
}

static void prepareOraclePlayer(playerState_t &state, int weapon)
{
    state.commandTime = 100000;
    state.weapon = weapon;
    state.weapons[weapon >> 5] |= 1u << (weapon & 31);
    state.viewHeightTarget = 60;
    state.viewHeightCurrent = 60;
    state.viewHeightLerpTarget = 60;
    state.moveSpeedScaleMultiplier = 1;
}

static bool stepOraclePlayer(playerState_t &state, usercmd_t &previous,
                              int frameMs, float yawDegrees, bool preserveFlight = false,
                              int rightMove = -127)
{
    if (!preserveFlight)
    {
        state.origin[0] = 10000;
        state.origin[1] = 10000;
        state.origin[2] = 10000;
        state.velocity[2] = 0;
        state.groundEntityNum = GROUND_ENTITY_NONE;
    }
    pmove_t movement = {};
    movement.ps = &state;
    movement.handler = 1;
    movement.tracemask = 0x2810011; // ClientThink_real's player collision mask.
    movement.maxSprintTimeMultiplier = 1;
    movement.cmd = makeMovementCommand(127, rightMove);
    movement.cmd.serverTime = state.commandTime + frameMs;
    movement.cmd.weapon = state.weapon;
    movement.cmd.angles[1] = int(lroundf(yawDegrees * 65536.0f / 360.0f)) & 65535;
    movement.oldcmd = previous;
    bgs_s *previousMovementGlobals = bgs;
    bgs = &level_bgs;
    Pmove(&movement);
    bgs = previousMovementGlobals;
    previous = movement.cmd;
    return movement.numtouch == 0 && state.groundEntityNum == GROUND_ENTITY_NONE;
}


// When every cap pushes along the same axis, 333 turns faster even before that
// axis change starts adding scalar speed. Exercise both turn directions on every
// world axis, including the moment the velocity crosses the axis.
static void checkSameKeyBrakingTurns()
{
    int weapon = G_GetWeaponIndexForName("deserteagle_mp");
    check(weapon > 0, "braking-turn oracle has its precached weapon", weapon);
    if (weapon <= 0)
    {
        return;
    }
    for (int quadrant = 0; quadrant < 4; ++quadrant)
    {
        for (int turnDirection : {-1, 1})
        {
            float rotation = quadrant * float(M_PI / 2);
            playerState_t initial = makePlayerState(GROUND_ENTITY_NONE, 0);
            initial.velocity[0] = roundf(100 * cosf(rotation) - turnDirection * 590 * sinf(rotation));
            initial.velocity[1] = roundf(100 * sinf(rotation) + turnDirection * 590 * cosf(rotation));
            initial.oldVelocity[0] = initial.velocity[0];
            initial.oldVelocity[1] = initial.velocity[1];
            float previousYaw = turnDirection * 110.0f + quadrant * 90;
            float turnedYaw = turnDirection * 135.0f + quadrant * 90;
            initial.viewangles[1] = previousYaw;
            prepareOraclePlayer(initial, weapon);
            int rightMove = -turnDirection * 127;
            usercmd_t command = makeMovementCommand(127, rightMove);
            command.weapon = weapon;
            AutoFpsController controller = {};
            int chosen = 0;
            for (int elapsedMs = 0; elapsedMs <= 32; elapsedMs += 8)
            {
                chosen = updateController(controller, initial, command, 100000 + elapsedMs, 0);
            }
            check(chosen == 125, "same-key turn starts in a useful 125 angle", chosen);
            initial.viewangles[1] = turnedYaw;
            chosen = updateController(controller, initial, command, 100040, 0);
            check(chosen == 333, "same keys and a braking mouse turn promptly request 333", chosen);

            playerState_t at333 = initial;
            playerState_t at250 = initial;
            playerState_t at125 = initial;
            usercmd_t previous333 = command;
            usercmd_t previous250 = command;
            usercmd_t previous125 = command;
            bool collisionFree = true;
            for (int elapsedMs = 0; elapsedMs < 48; elapsedMs += 3)
            {
                collisionFree = stepOraclePlayer(at333, previous333, 3, turnedYaw, false,
                                                   rightMove) && collisionFree;
            }
            for (int elapsedMs = 0; elapsedMs < 48; elapsedMs += 4)
            {
                collisionFree = stepOraclePlayer(at250, previous250, 4, turnedYaw, false,
                                                   rightMove) && collisionFree;
            }
            for (int elapsedMs = 0; elapsedMs < 48; elapsedMs += 8)
            {
                collisionFree = stepOraclePlayer(at125, previous125, 8, turnedYaw, false,
                                                   rightMove) && collisionFree;
            }
            float change333 = hypotf(at333.velocity[0] - initial.velocity[0],
                                     at333.velocity[1] - initial.velocity[1]);
            float change250 = hypotf(at250.velocity[0] - initial.velocity[0],
                                     at250.velocity[1] - initial.velocity[1]);
            float change125 = hypotf(at125.velocity[0] - initial.velocity[0],
                                     at125.velocity[1] - initial.velocity[1]);
            check(change333 > change250 && change333 > change125,
                  "full Pmove gives 333 the stronger requested turn", int(change333));
            float speed333 = hypotf(at333.velocity[0], at333.velocity[1]);
            float speed250 = hypotf(at250.velocity[0], at250.velocity[1]);
            float speed125 = hypotf(at125.velocity[0], at125.velocity[1]);
            check(speed333 < speed250 && speed333 < speed125,
                  "full Pmove confirms the turn temporarily costs scalar speed", int(speed333));

            playerState_t turning = initial;
            usercmd_t previous = command;
            bool kept333 = true;
            for (int elapsedMs = 0; elapsedMs < 600; elapsedMs += 3)
            {
                collisionFree = stepOraclePlayer(turning, previous, 3, turnedYaw, false,
                                                   rightMove) && collisionFree;
                chosen = opencj_autoFpsUpdateController(&controller, &turning, &previous, 0,
                                                        AUTO_FPS_STEERING_VIEW,
                                                        AUTO_FPS_RATES_STANDARD);
                kept333 = kept333 && chosen == 333;
            }
            check(kept333, "held steering stays on 333 while crossing the velocity axis", int(kept333));
            check(collisionFree, "braking-turn Pmove trajectories remain collision-free", 1);
        }
    }
}

struct SweepResult
{
    int first250RequestMs;
    int first125RequestMs;
    int first250AppliedMs;
    int first125AppliedMs;
    int returnsTo333;
    bool requestQueueOverflow;
    bool collisionFree;
};

struct PendingFrameRate
{
    int appliesAtMs;
    int frameRate;
};

// Evolve a collision-free Pmove trajectory with a prescribed mouse turn.
// Queued requests take deliveryMs to reach a synthetic client, whose following
// frame duration uses that cap. This does not measure a real network/client.
static SweepResult runTurningSweep(int predictionLeadMs, int deliveryMs)
{
    SweepResult result = {-1, -1, -1, -1, 0, false, true};
    AutoFpsController controller = {};
    usercmd_t command = makeMovementCommand(127, -127);
    int weapon = G_GetWeaponIndexForName("deserteagle_mp");
    if (weapon <= 0)
    {
        result.collisionFree = false;
        return result;
    }
    playerState_t state = makeStrafeState(320, 45, 55);
    prepareOraclePlayer(state, weapon);
    usercmd_t previous = command;
    previous.weapon = weapon;
    previous.serverTime = state.commandTime;
    const float mouseDegreesPerMs = 0.06f;
    const float initialYaw = state.viewangles[1];
    // Establish measured mouse history before assessing delivery compensation.
    // The trajectory, including speed gain, comes entirely from real Pmove.
    for (int warmupMs = 3; warmupMs <= 96; warmupMs += 3)
    {
        bool clear = stepOraclePlayer(state, previous, 3, initialYaw + mouseDegreesPerMs * warmupMs);
        result.collisionFree = result.collisionFree && clear;
        updateController(controller, state, command, state.commandTime, 0);
    }
    PendingFrameRate requests[128];
    int requestCount = 0;
    int nextRequest = 0;
    int sentFrameRate = 333;
    int appliedFrameRate = 333;
    bool left333 = false;
    for (int elapsedMs = 0; elapsedMs <= 850;)
    {
        while (nextRequest < requestCount && requests[nextRequest].appliesAtMs <= elapsedMs)
        {
            appliedFrameRate = requests[nextRequest].frameRate;
            if (appliedFrameRate == 250 && result.first250AppliedMs < 0)
            {
                result.first250AppliedMs = elapsedMs;
            }
            if (appliedFrameRate == 125 && result.first125AppliedMs < 0)
            {
                result.first125AppliedMs = elapsedMs;
            }
            ++nextRequest;
        }
        int frameMs = 8;
        if (appliedFrameRate == 333)
        {
            frameMs = 3;
        }
        else if (appliedFrameRate == 250)
        {
            frameMs = 4;
        }
        elapsedMs += frameMs;
        float yawDegrees = initialYaw + mouseDegreesPerMs * (96 + elapsedMs);
        bool clear = stepOraclePlayer(state, previous, frameMs, yawDegrees);
        result.collisionFree = result.collisionFree && clear;
        int chosen = updateController(controller, state, command, state.commandTime, predictionLeadMs);
        if (chosen != sentFrameRate)
        {
            if (chosen == 333 && left333)
            {
                ++result.returnsTo333;
            }
            if (chosen != 333)
            {
                left333 = true;
            }
            if (chosen == 250 && result.first250RequestMs < 0)
            {
                result.first250RequestMs = elapsedMs;
            }
            if (chosen == 125 && result.first125RequestMs < 0)
            {
                result.first125RequestMs = elapsedMs;
            }
            if (requestCount == 128)
            {
                result.requestQueueOverflow = true;
                return result;
            }
            requests[requestCount].appliesAtMs = elapsedMs + deliveryMs;
            requests[requestCount].frameRate = chosen;
            ++requestCount;
            sentFrameRate = chosen;
        }
    }
    return result;
}

static void checkDeliveryPrediction()
{
    SweepResult immediate = runTurningSweep(0, 0);
    SweepResult delayed = runTurningSweep(50, 50);
    Plugin_Printf("TUTORIAL AUTOFPS timing immediate requests=%d,%d applied=%d,%d; "
                 "50 ms requests=%d,%d applied=%d,%d\n",
                 immediate.first250RequestMs, immediate.first125RequestMs,
                 immediate.first250AppliedMs, immediate.first125AppliedMs,
                 delayed.first250RequestMs, delayed.first125RequestMs,
                 delayed.first250AppliedMs, delayed.first125AppliedMs);
    check(!immediate.requestQueueOverflow && !delayed.requestQueueOverflow,
          "smooth-turn replay bounds pending FPS requests", delayed.returnsTo333);
    check(immediate.collisionFree && delayed.collisionFree,
          "timed Pmove trajectories remain collision-free", 1);
    check(immediate.first250RequestMs >= 0 && immediate.first125RequestMs > immediate.first250RequestMs,
          "smooth turn reaches the independent 333,250,125 heading bands",
          immediate.first125RequestMs);
    check(delayed.first250RequestMs < immediate.first250RequestMs,
          "delivery prediction requests 250 before the unled boundary", delayed.first250RequestMs);
    check(delayed.first125RequestMs < immediate.first125RequestMs,
          "delivery prediction requests 125 before the unled boundary", delayed.first125RequestMs);
    check(delayed.first250AppliedMs >= delayed.first250RequestMs + 50 &&
              delayed.first250AppliedMs <= delayed.first250RequestMs + 58,
          "synthetic client applies 250 on the first frame after delivery",
          delayed.first250AppliedMs - delayed.first250RequestMs);
    check(delayed.first125AppliedMs >= delayed.first125RequestMs + 50 &&
              delayed.first125AppliedMs <= delayed.first125RequestMs + 58,
          "synthetic client applies 125 on the first frame after delivery",
          delayed.first125AppliedMs - delayed.first125RequestMs);
    check(immediate.returnsTo333 == 0 && delayed.returnsTo333 == 0,
          "smooth no-target no-RPG turn has no unnecessary 333 return", delayed.returnsTo333);
}


struct OpeningArc
{
    const char *label;
    float jumpHeight;
    int gravity;
};

static const OpeningArc NORMAL_OPENING_ARC = {"normal", 39, 800};

struct OpeningFlightResult
{
    int first250RequestMs;
    int first250AppliedMs;
    int firstLowerRequestMs;
    int returnsTo333;
    bool collisionFree;
    bool queueOverflow;
    int peakTimeMs;
    float peakHeight;
    AutoFpsController controller;
    playerState_t state;
    usercmd_t command;
};

// Seed the first ordinary jump impulse at a high open point, then retain every
// Pmove position/velocity update. The prescribed steering follows an explicit
// wish angle; it never replaces the simulated velocity or copies selector code.
// This high-speed opening keeps horizontal scoring interested in 333 well past
// the apex. Without ordinaryTakeoff the engine's jump flag and time are not set.
static OpeningFlightResult runOpeningFlight(const OpeningArc &arc, int deliveryMs,
                                             bool ordinaryTakeoff)
{
    OpeningFlightResult result = {};
    result.first250RequestMs = -1;
    result.first250AppliedMs = -1;
    result.firstLowerRequestMs = -1;
    result.collisionFree = true;
    int weapon = G_GetWeaponIndexForName("deserteagle_mp");
    playerState_t &state = result.state;
    usercmd_t &command = result.command;
    state = makeStrafeState(600, 10, 76);
    prepareOraclePlayer(state, weapon);
    state.gravity = arc.gravity;
    state.origin[0] = 10000;
    state.origin[1] = 10000;
    state.origin[2] = 10000;
    command = makeMovementCommand(127, -127);
    if (ordinaryTakeoff)
    {
        state.groundEntityNum = GROUND_ENTITY_WORLD;
        updateController(result.controller, state, command, state.commandTime, deliveryMs);
        state.pm_flags |= 0x4000; // PMF_JUMPING, set by the engine's normal jump.
        state.jumpTime = state.commandTime + 3;
        state.jumpOriginZ = state.origin[2];
    }
    state.groundEntityNum = GROUND_ENTITY_NONE;
    state.velocity[2] = sqrtf(2 * arc.gravity * arc.jumpHeight);
    result.peakHeight = state.origin[2];
    usercmd_t previous = command;
    previous.serverTime = state.commandTime;
    previous.weapon = weapon;
    PendingFrameRate requests[128];
    int requestCount = 0;
    int nextRequest = 0;
    int appliedCap = 333;
    int sentCap = 333;
    bool left333 = false;
    for (int elapsedMs = 0; elapsedMs <= 1200;)
    {
        while (nextRequest < requestCount && requests[nextRequest].appliesAtMs <= elapsedMs)
        {
            appliedCap = requests[nextRequest].frameRate;
            if (appliedCap == 250 && result.first250AppliedMs < 0)
            {
                result.first250AppliedMs = elapsedMs;
            }
            ++nextRequest;
        }
        int frameMs = appliedCap == 333 ? 3 : 4;
        if (appliedCap == 125)
        {
            frameMs = 8;
        }
        elapsedMs += frameMs;
        float speed = hypotf(state.velocity[0], state.velocity[1]);
        float heading = atan2f(state.velocity[1], state.velocity[0]) * float(180.0 / M_PI);
        float wishOffset = acosf((190 - 0.76f) / speed) * float(180.0 / M_PI) + 4;
        float viewYaw = heading + wishOffset - 45;
        bool clear = stepOraclePlayer(state, previous, frameMs, viewYaw, true);
        result.collisionFree = result.collisionFree && clear;
        if (state.origin[2] > result.peakHeight)
        {
            result.peakHeight = state.origin[2];
            result.peakTimeMs = elapsedMs;
        }
        int chosen = updateController(result.controller, state, command, state.commandTime, deliveryMs);
        if (chosen == sentCap)
        {
            continue;
        }
        if (chosen == 333 && left333)
        {
            ++result.returnsTo333;
        }
        if (chosen != 333)
        {
            left333 = true;
            if (result.firstLowerRequestMs < 0)
            {
                result.firstLowerRequestMs = elapsedMs;
            }
        }
        if (chosen == 250 && result.first250RequestMs < 0)
        {
            result.first250RequestMs = elapsedMs;
        }
        if (requestCount == 128)
        {
            result.queueOverflow = true;
            break;
        }
        requests[requestCount].appliesAtMs = elapsedMs + deliveryMs;
        requests[requestCount].frameRate = chosen;
        ++requestCount;
        sentCap = chosen;
    }
    return result;
}

// Without the opening rule, an ordinary jump keeps 333 past its apex while
// speed favors it, like the same flight without the engine's jump flag.
static void checkOrdinaryJumpFollowsSpeed()
{
    OpeningFlightResult jump = runOpeningFlight(NORMAL_OPENING_ARC, 50, true);
    OpeningFlightResult flight = runOpeningFlight(NORMAL_OPENING_ARC, 50, false);
    Plugin_Printf("TUTORIAL AUTOFPS ordinary jump first_lower=%d peak=%d; "
                 "without jump flag first_lower=%d\n",
                 jump.firstLowerRequestMs, jump.peakTimeMs, flight.firstLowerRequestMs);
    check(jump.collisionFree && flight.collisionFree && !jump.queueOverflow &&
              !flight.queueOverflow,
          "ordinary-jump trajectories retain full Pmove without contact", 1);
    check(flight.firstLowerRequestMs < 0 || flight.firstLowerRequestMs > 1000,
          "speed alone keeps this high-speed flight at 333 beyond one second",
          flight.firstLowerRequestMs);
    check(jump.firstLowerRequestMs < 0 || jump.firstLowerRequestMs > jump.peakTimeMs + 300,
          "an ordinary jump keeps 333 well past its apex while speed favors it",
          jump.firstLowerRequestMs);
}


struct OracleResult
{
    float speed;
    bool collisionFree;
};

// The oracle executes full Pmove, including its command-angle quantization,
// movement setup and velocity snap. It does not reuse AutoFPS acceleration code.
// A high open point and a reset before each command remove map geometry from
// this horizontal-acceleration comparison; any actual contact fails the case.
static OracleResult fullMovementSpeed(const playerState_t &start, int weapon,
                                      int frameRate, bool keepStrafeAngle,
                                      float yawDegreesPerSecond)
{
    playerState_t state = start;
    prepareOraclePlayer(state, weapon);
    usercmd_t previous = makeMovementCommand(127, -127);
    previous.serverTime = state.commandTime;
    previous.weapon = weapon;
    const float degreesPerRadian = float(180.0 / M_PI);
    float initialVelocityYaw = atan2f(state.velocity[1], state.velocity[0]) * degreesPerRadian;
    int frameMs = 8;
    if (frameRate == 333)
    {
        frameMs = 3;
    }
    else if (frameRate == 250)
    {
        frameMs = 4;
    }
    else if (frameRate == 200)
    {
        frameMs = 5;
    }
    bool collisionFree = true;
    for (int elapsedMs = 0; elapsedMs < 48; elapsedMs += frameMs)
    {
        float yawDegrees = start.viewangles[1] + yawDegreesPerSecond * (elapsedMs + frameMs) * 0.001f;
        if (keepStrafeAngle)
        {
            float velocityYaw = atan2f(state.velocity[1], state.velocity[0]) * degreesPerRadian;
            yawDegrees = start.viewangles[1] + velocityYaw - initialVelocityYaw;
        }
        bool clear = stepOraclePlayer(state, previous, frameMs, yawDegrees);
        collisionFree = collisionFree && clear;
    }
    OracleResult result = {hypotf(state.velocity[0], state.velocity[1]), collisionFree};
    return result;
}

static int frameRateIndex(int frameRate)
{
    if (frameRate == 333)
    {
        return 0;
    }
    if (frameRate == 250)
    {
        return 1;
    }
    return 2;
}

struct OracleSummary
{
    int cases;
    int invalidCases;
    int excessiveLossCases;
    float maximumLoss;
    float totalLoss;
    float legacyTotalLoss;
    bool printed333To250;
    bool printed250To125;
};

static void recordOracleCase(OracleSummary &summary, const playerState_t &state,
                              int weapon, bool keepStrafeAngle, float yawDegreesPerSecond)
{
    const int frameRates[] = {333, 250, 125};
    float speeds[3];
    float bestSpeed = 0;
    bool collisionFree = true;
    for (int index = 0; index < 3; ++index)
    {
        OracleResult oracle = fullMovementSpeed(state, weapon, frameRates[index],
                                                keepStrafeAngle, yawDegreesPerSecond);
        speeds[index] = oracle.speed;
        bestSpeed = fmaxf(bestSpeed, oracle.speed);
        collisionFree = collisionFree && oracle.collisionFree && isfinite(oracle.speed);
    }
    AutoFpsPushRise pushRise = {};
    usercmd_t command = makeMovementCommand(127, -127);
    int legacyChoice = opencj_autoFpsChooseFrameRate(&pushRise, &state, &command);
    int chosen = legacyChoice;
    if (!keepStrafeAngle)
    {
        AutoFpsController controller = {};
        // Supply the same observed constant mouse turn over a completed 96 ms
        // history window. Only yaw changes; this isolates the steering forecast.
        for (int elapsedMs = -96; elapsedMs <= 0; elapsedMs += 4)
        {
            playerState_t observed = state;
            observed.viewangles[1] += yawDegreesPerSecond * elapsedMs * 0.001f;
            chosen = updateController(controller, observed, command, 1000 + elapsedMs, 0);
        }
    }
    ++summary.cases;
    if (!collisionFree || !isSupportedFrameRate(chosen))
    {
        ++summary.invalidCases;
        return;
    }
    float loss = bestSpeed - speeds[frameRateIndex(chosen)];
    summary.maximumLoss = fmaxf(summary.maximumLoss, loss);
    summary.totalLoss += loss;
    summary.legacyTotalLoss += bestSpeed - speeds[frameRateIndex(legacyChoice)];
    bool openingCorrection = legacyChoice == 333 && chosen == 250 && !summary.printed333To250;
    bool lateCorrection = legacyChoice == 250 && chosen == 125 && !summary.printed250To125;
    float oldLoss = bestSpeed - speeds[frameRateIndex(legacyChoice)];
    if (!keepStrafeAngle && (openingCorrection || lateCorrection) && loss < 0.1f && oldLoss > 0.5f)
    {
        float heading = atan2f(state.velocity[1], state.velocity[0]) * float(180.0 / M_PI);
        Plugin_Printf("TUTORIAL AUTOFPS oracle correction old=%d new=%d speed=%.3f heading=%.3f "
                     "wish_offset=%.3f yaw_rate=%.1f speeds=%.3f,%.3f,%.3f old_loss=%.3f\n",
                     legacyChoice, chosen, hypotf(state.velocity[0], state.velocity[1]), heading,
                     state.viewangles[1] + 45 - heading, yawDegreesPerSecond,
                     speeds[0], speeds[1], speeds[2], oldLoss);
        summary.printed333To250 = summary.printed333To250 || openingCorrection;
        summary.printed250To125 = summary.printed250To125 || lateCorrection;
    }
    // The basic selector permits a 0.5 u/s near-tie. The composed controller
    // additionally waits on a same-phase 333 return unless its advantage is >2.
    float allowedLoss = keepStrafeAngle ? 0.55f : 2.05f;
    if (loss > allowedLoss)
    {
        ++summary.excessiveLossCases;
        Plugin_Printf("TUTORIAL AUTOFPS oracle mismatch angle_model=%d yaw_rate=%.1f "
                     "velocity=%.0f,%.0f yaw=%.3f chosen=%d speeds=%.3f,%.3f,%.3f loss=%.3f\n",
                     keepStrafeAngle, yawDegreesPerSecond, state.velocity[0], state.velocity[1],
                     state.viewangles[1], chosen, speeds[0], speeds[1], speeds[2], loss);
    }
}

static void checkDeliveryAgainstFullMovement(int weapon)
{
    const int appliedCaps[] = {333, 250};
    const float headings[] = {60, 80};
    const int deliveryTimesMs[] = {48, 96};
    const int frameRates[] = {333, 250, 125};
    const float yawDegreesPerSecond = 60;
    int cases = 0;
    int invalidCases = 0;
    int excessiveLossCases = 0;
    float maximumLoss = 0;
    for (int stateIndex = 0; stateIndex < 2; ++stateIndex)
    {
        int frameMs = stateIndex == 0 ? 3 : 4;
        for (int deliveryMs : deliveryTimesMs)
        {
            playerState_t state = makeStrafeState(320, headings[stateIndex], 55);
            usercmd_t command = makeMovementCommand(127, -127);
            AutoFpsController controller = {};
            for (int pastMs = -96; pastMs < 0; pastMs += frameMs)
            {
                playerState_t observed = state;
                observed.viewangles[1] += yawDegreesPerSecond * pastMs * 0.001f;
                updateController(controller, observed, command, 1000 + pastMs, 0);
            }
            int chosen = updateController(controller, state, command, 1000, deliveryMs);
            playerState_t atDelivery = state;
            prepareOraclePlayer(atDelivery, weapon);
            usercmd_t previous = command;
            previous.serverTime = atDelivery.commandTime;
            previous.weapon = weapon;
            bool collisionFree = true;
            for (int elapsedMs = frameMs; elapsedMs <= deliveryMs; elapsedMs += frameMs)
            {
                float yaw = state.viewangles[1] + yawDegreesPerSecond * elapsedMs * 0.001f;
                bool clear = stepOraclePlayer(atDelivery, previous, frameMs, yaw);
                collisionFree = collisionFree && clear;
            }
            float speeds[3];
            float bestSpeed = 0;
            for (int index = 0; index < 3; ++index)
            {
                OracleResult oracle = fullMovementSpeed(atDelivery, weapon, frameRates[index],
                                                        false, yawDegreesPerSecond);
                speeds[index] = oracle.speed;
                bestSpeed = fmaxf(bestSpeed, oracle.speed);
                collisionFree = collisionFree && oracle.collisionFree;
            }
            ++cases;
            if (!collisionFree || !isSupportedFrameRate(chosen))
            {
                ++invalidCases;
                continue;
            }
            float loss = bestSpeed - speeds[frameRateIndex(chosen)];
            maximumLoss = fmaxf(maximumLoss, loss);
            if (loss > 2.05f)
            {
                ++excessiveLossCases;
            }
            Plugin_Printf("TUTORIAL AUTOFPS delivery_oracle applied=%d lead=%d chosen=%d "
                         "speeds=%.3f,%.3f,%.3f loss=%.3f\n", appliedCaps[stateIndex], deliveryMs,
                         chosen, speeds[0], speeds[1], speeds[2], loss);
        }
    }
    check(cases == 4 && invalidCases == 0,
          "delivery oracle covers both observed caps and bounded lead times", cases);
    check(excessiveLossCases == 0,
          "delivery forecasts agree with independent future Pmove choices",
          int(maximumLoss * 1000));
}

static void checkFullMovementOracle()
{
    int weapon = G_GetWeaponIndexForName("deserteagle_mp");
    check(weapon > 0, "full-Pmove oracle has its precached weapon", weapon);
    if (weapon <= 0)
    {
        return;
    }
    checkDeliveryAgainstFullMovement(weapon);
    const float speeds[] = {250, 320, 450, 600};
    const float headings[] = {0, 10, 30, 45, 60, 70, 80, 85, 90};
    const float extraAngles[] = {0.5f, 4, 10};
    const float yawRates[] = {-60, 0, 60};
    OracleSummary angleSummary = {};
    OracleSummary mouseSummary = {};
    for (float speed : speeds)
    {
        float accelerationAngle = acosf((190 - 0.76f) / speed) * float(180.0 / M_PI);
        for (float heading : headings)
        {
            for (float extraAngle : extraAngles)
            {
                playerState_t state = makeStrafeState(speed, heading, accelerationAngle + extraAngle);
                recordOracleCase(angleSummary, state, weapon, true, 0);
                for (float yawRate : yawRates)
                {
                    recordOracleCase(mouseSummary, state, weapon, false, yawRate);
                }
            }
        }
    }
    Plugin_Printf("TUTORIAL AUTOFPS oracle constant_angle cases=%d invalid=%d excessive=%d "
                 "max_loss=%.3f mean_loss=%.3f\n", angleSummary.cases, angleSummary.invalidCases,
                 angleSummary.excessiveLossCases, angleSummary.maximumLoss,
                 angleSummary.totalLoss / angleSummary.cases);
    Plugin_Printf("TUTORIAL AUTOFPS oracle observed_mouse cases=%d invalid=%d excessive=%d "
                 "max_loss=%.3f mean_loss=%.3f constant_angle_mean_loss=%.3f\n",
                 mouseSummary.cases, mouseSummary.invalidCases, mouseSummary.excessiveLossCases,
                 mouseSummary.maximumLoss, mouseSummary.totalLoss / mouseSummary.cases,
                 mouseSummary.legacyTotalLoss / mouseSummary.cases);
    check(angleSummary.invalidCases == 0 && mouseSummary.invalidCases == 0,
          "all full-Pmove oracle cases remain collision-free", mouseSummary.invalidCases);
    check(angleSummary.excessiveLossCases == 0,
          "standard FPS scoring agrees with full Pmove across speed and heading",
          angleSummary.excessiveLossCases);
    check(mouseSummary.excessiveLossCases == 0,
          "observed-mouse decisions stay within the controller's full-Pmove loss bound",
          mouseSummary.excessiveLossCases);
    check(mouseSummary.totalLoss <= mouseSummary.legacyTotalLoss,
          "observed mouse prediction improves aggregate scoring over assumed constant angle",
          int(mouseSummary.totalLoss - mouseSummary.legacyTotalLoss));
}

// Full Pmove speed gain per millisecond over the 48 ms horizon, holding the strafe
// angle. 200's 5 ms frames run ten frames (50 ms), so gains compare per time.
static float oracleGainPerMs(const playerState_t &start, int weapon, int frameRate,
                             bool *collisionFree)
{
    int frameMs = 1000 / frameRate;
    int simulatedMs = (48 + frameMs - 1) / frameMs * frameMs;
    OracleResult oracle = fullMovementSpeed(start, weapon, frameRate, true, 0);
    *collisionFree = *collisionFree && oracle.collisionFree;
    float startSpeed = hypotf(start.velocity[0], start.velocity[1]);
    return (oracle.speed - startSpeed) / simulatedMs;
}

// With hax rates the choice includes 200 and matches the full-Pmove best rate
// wherever that best is clear; with standard rates it never chooses 200.
static void checkHaxRateChoices()
{
    int weapon = G_GetWeaponIndexForName("deserteagle_mp");
    const int frameRates[] = {333, 250, 200, 125};
    const float speeds[] = {300, 450, 700};
    // A clear best gains 1 u/s more than the runner-up over 48 ms.
    const float clearMarginPerMs = 1.0f / 48;
    int clearCases = 0;
    int clearAgreements = 0;
    int chosen200 = 0;
    int standard200 = 0;
    bool collisionFree = true;
    usercmd_t command = makeMovementCommand(127, -127);
    for (float speed : speeds)
    {
        // Held strafe: textbook angle plus the 7 degrees players lead it by.
        float wishOffset = acosf((190 - 0.57f) / speed) * float(180.0 / M_PI) + 7;
        for (int heading = 0; heading < 90; ++heading)
        {
            playerState_t state = makeStrafeState(speed, float(heading), wishOffset);
            float gains[4];
            int bestIndex = 0;
            for (int index = 0; index < 4; ++index)
            {
                gains[index] = oracleGainPerMs(state, weapon, frameRates[index], &collisionFree);
                if (gains[index] > gains[bestIndex])
                {
                    bestIndex = index;
                }
            }
            float runnerUp = -1e9f;
            for (int index = 0; index < 4; ++index)
            {
                if (index != bestIndex)
                {
                    runnerUp = fmaxf(runnerUp, gains[index]);
                }
            }
            AutoFpsController haxController = {};
            int haxChoice = updateController(haxController, state, command, 1000, 0,
                                             AUTO_FPS_RATES_WITH_200);
            AutoFpsController standardController = {};
            int standardChoice = updateController(standardController, state, command, 1000, 0);
            if (standardChoice == 200)
            {
                ++standard200;
            }
            if (gains[bestIndex] - runnerUp < clearMarginPerMs)
            {
                continue;
            }
            ++clearCases;
            if (haxChoice == frameRates[bestIndex])
            {
                ++clearAgreements;
            }
            if (haxChoice == 200)
            {
                ++chosen200;
            }
        }
    }
    Plugin_Printf("TUTORIAL AUTOFPS hax rates: clear cases %d, agreed %d, chose 200 %d\n",
                  clearCases, clearAgreements, chosen200);
    check(collisionFree, "hax-rate oracle trajectories stay collision-free", 1);
    check(standard200 == 0, "standard rates never choose 200", standard200);
    check(chosen200 > 0, "hax rates choose 200 where full Pmove finds it clearly best", chosen200);
    check(clearCases > 0 && clearAgreements * 100 >= clearCases * 95,
          "hax-rate choices match the clear full-Pmove best in at least 95% of cases",
          clearAgreements);
}

static void runTests()
{
    checkMovementChoices();
    checkUpwardGainTiming();
    checkDirectionalChoices();
    checkRisingSpeedChoice();
    checkImmediateTakeoffExit();
    checkPushRiseThroughController();
    checkWallTurnHolds333();
    checkBounceRise();
    checkWeak333Return();
    checkNewStrafeAndReset();
    checkCommandClockAndObservedCap();
    checkMouseJitterAndReversal();
    checkDeliveryPrediction();
    checkOrdinaryJumpFollowsSpeed();
    checkSameKeyBrakingTurns();
    checkFullMovementOracle();
    checkHaxRateChoices();
    Plugin_Printf("TUTORIAL AUTOFPS COMPLETE failures=%d checks=%d\n", failures, checks);
}

extern "C" int OnInit()
{
    return 0;
}

extern "C" void OnInfoRequest(pluginInfo_t *info)
{
    memset(info, 0, sizeof(*info));
    info->handlerVersion.major = PLUGIN_HANDLER_VERSION_MAJOR;
    strcpy(info->fullName, "OpenCJ tutorial auto-FPS rule test");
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
