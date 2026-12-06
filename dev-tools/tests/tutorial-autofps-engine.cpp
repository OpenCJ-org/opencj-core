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
    bool inPushRise = true;
    playerState_t standing = makePlayerState(GROUND_ENTITY_WORLD, 0);
    int chosenFrameRate = opencj_autoFpsChooseFrameRate(&inPushRise, &standing, &strafe, 0);
    check(chosenFrameRate == 333, "standing gets 333", chosenFrameRate);
    check(!inPushRise, "standing ends a push rise", inPushRise);

    // A normal jump is not a push rise: the air choice is the fastest of all three.
    playerState_t rising = makePlayerState(GROUND_ENTITY_NONE, JUMP_TAKEOFF_SPEED);
    chosenFrameRate = opencj_autoFpsChooseFrameRate(&inPushRise, &rising, &strafe, 50);
    check(isSupportedFrameRate(chosenFrameRate), "a normal jump chooses a supported frame rate",
          chosenFrameRate);
    check(!inPushRise, "a normal jump does not start a push rise", inPushRise);

    // RPG push rise: 333 while the peak is beyond the lead, then it ends.
    inPushRise = true;
    chosenFrameRate = opencj_autoFpsChooseFrameRate(&inPushRise, &rising, &strafe, 50);
    check(chosenFrameRate == 333, "push rise with peak beyond lead keeps 333", chosenFrameRate);
    check(inPushRise, "push rise continues", inPushRise);
    chosenFrameRate = opencj_autoFpsChooseFrameRate(&inPushRise, &rising, &strafe, 400);
    check(isSupportedFrameRate(chosenFrameRate), "lead past the peak ends the push rise",
          chosenFrameRate);
    check(!inPushRise, "push rise ended", inPushRise);

    // Falling without movement keys: nothing to compare, keep 250.
    playerState_t falling = makePlayerState(GROUND_ENTITY_NONE, -300);
    chosenFrameRate = opencj_autoFpsChooseFrameRate(&inPushRise, &falling, &noKeys, 0);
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
    chosenFrameRate = opencj_autoFpsChooseFrameRate(&inPushRise, &strafeSwitch, &forwardLeft, 0);
    check(chosenFrameRate == 333, "recorded strafe switch gets 333", chosenFrameRate);

    // Landing returns to 333.
    chosenFrameRate = opencj_autoFpsChooseFrameRate(&inPushRise, &standing, &strafe, 0);
    check(chosenFrameRate == 333, "landing returns to 333", chosenFrameRate);

    // After a push the rule treats the climb as a new rise: 333 for height.
    inPushRise = true;
    playerState_t pushed = makePlayerState(GROUND_ENTITY_NONE, BOUNCE_CLIMB_SPEED);
    chosenFrameRate = opencj_autoFpsChooseFrameRate(&inPushRise, &pushed, &strafe, 50);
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

static void checkArrivalHeights()
{
    // Arrival height at 400 units/s along +x, climbing at 300 from z 1000.
    // After 340 units (0.85 s): z 984 at 250/125 (gravity 750), z 1014 at 333 (666).
    // After 200 units (0.5 s): above 1000 either way. After 800 units (2 s): far
    // below either way, so the FPS cannot make the difference.
    playerState_t flying = makePlayerState(GROUND_ENTITY_NONE, 300);
    flying.origin[2] = 1000;
    flying.velocity[0] = 400;
    flying.velocity[1] = 0;
    const float decidingTarget[3] = {340, 0, 1000};
    const float nearTarget[3] = {200, 0, 1000};
    const float farTarget[3] = {800, 0, 1000};
    const float behindTarget[3] = {-340, 0, 1000};
    const float overheadTarget[3] = {10, 0, 1200};
    check(opencj_autoFpsNeedsHeight(&flying, decidingTarget),
          "333 needed when only 333 arrives high enough", 1);
    check(!opencj_autoFpsNeedsHeight(&flying, nearTarget),
          "not needed when 250 arrives high enough", 0);
    check(!opencj_autoFpsNeedsHeight(&flying, farTarget), "not needed when even 333 falls short",
          0);
    check(!opencj_autoFpsNeedsHeight(&flying, behindTarget), "a checkpoint behind gives no answer",
          0);
    check(!opencj_autoFpsNeedsHeight(&flying, overheadTarget),
          "a checkpoint already reached gives no answer", 0);
    // Falling counts too: after 200 units (0.5 s) z 856 at 250/125, z 867 at 333.
    playerState_t descending = makePlayerState(GROUND_ENTITY_NONE, -100);
    descending.origin[2] = 1000;
    descending.velocity[0] = 400;
    descending.velocity[1] = 0;
    const float lowerTarget[3] = {200, 0, 860};
    check(opencj_autoFpsNeedsHeight(&descending, lowerTarget),
          "falling: 333 hang time reaches a lower checkpoint", 1);
    playerState_t standingNear = makePlayerState(GROUND_ENTITY_WORLD, 0);
    check(!opencj_autoFpsNeedsHeight(&standingNear, farTarget),
          "a standing player never needs height", 0);
}

static void checkBounceHeight()
{
    // Just after the bounce of a recorded no-RPG attempt on mp_futile_fixed
    // (2026-11-22), 2780 units from the next checkpoint (z -3705). At the current
    // horizontal speed even 333 would arrive too low, but the player speeds up;
    // the peak decides: at 250 it is z -3815, below the checkpoint, at 333 z -3608.
    playerState_t bounced = makePlayerState(GROUND_ENTITY_NONE, 1572);
    bounced.origin[0] = 11063;
    bounced.origin[1] = -9814;
    bounced.origin[2] = -5463;
    bounced.velocity[0] = 460;
    bounced.velocity[1] = -573;
    const float nextCheckpoint[3] = {13158, -11635, -3705};
    const float unreachableCheckpoint[3] = {13158, -11635, -3500};
    const float lowCheckpoint[3] = {13158, -11635, -3870};
    check(opencj_autoFpsNeedsHeight(&bounced, nextCheckpoint),
          "recorded bounce: 333 when only its peak reaches the checkpoint", 1);
    check(!opencj_autoFpsNeedsHeight(&bounced, unreachableCheckpoint),
          "no 333 when even its peak stays below", 0);
    check(!opencj_autoFpsNeedsHeight(&bounced, lowCheckpoint),
          "no 333 when the 250 peak clears the landing", 0);
}

static void checkAcceleratedArrival()
{
    // RPG climb of a recorded attempt that landed (mp_futile_fixed, 2026-11-22),
    // 3.8 s in: z -3999 climbing at 807, 769 units/s towards the landing edge
    // 1436 units away at z -3706. Gaining 171 units/s^2 at 250 it arrives about
    // 1.59 s later at z -3663 (43 above), so 333 is no longer needed; without
    // that gain it would arrive at z -3799, too low.
    playerState_t rpgClimb = makePlayerState(GROUND_ENTITY_NONE, 807);
    rpgClimb.origin[0] = 0;
    rpgClimb.origin[1] = 0;
    rpgClimb.origin[2] = -3999;
    rpgClimb.velocity[0] = 769;
    rpgClimb.velocity[1] = 0;
    const float landingEdge[3] = {1436, 0, -3706};
    const float edgeBehind[3] = {-1436, 0, -3706};
    check(opencj_autoFpsArrivesHighEnoughAt250(&rpgClimb, landingEdge, 171),
          "RPG climb: 250 with its speed gain reaches the edge", 1);
    check(!opencj_autoFpsArrivesHighEnoughAt250(&rpgClimb, landingEdge, 0),
          "RPG climb: without a speed gain 250 is too low", 0);
    check(!opencj_autoFpsArrivesHighEnoughAt250(&rpgClimb, edgeBehind, 171),
          "an edge behind gives no answer", 0);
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
                            const float *target = NULL)
{
    state.commandTime = commandTime;
    command.serverTime = commandTime;
    return opencj_autoFpsUpdateController(&controller, &state, &command, deliveryLeadMs, target,
                                          AUTO_FPS_STEERING_VIEW);
}

static void checkDirectionalChoices()
{
    // Independent engine measurements in the movement skill establish these
    // broad standard-FPS bands at 320 u/s, away from their rounding cutoffs.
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

// A checkpoint straight ahead along a state's horizontal velocity, distance
// units away and height units above it.
static void targetAhead(const playerState_t &state, float distance, float height, float *target)
{
    float speed = hypotf(state.velocity[0], state.velocity[1]);
    target[0] = state.origin[0] + state.velocity[0] / speed * distance;
    target[1] = state.origin[1] + state.velocity[1] / speed * distance;
    target[2] = state.origin[2] + height;
}

static void checkFlightDistanceChoices()
{
    // 320 u/s at a 62 degree heading, W+A: 250 gains a little more speed than
    // 333 in 48 ms. Rising at 900 u/s toward a checkpoint 3000 units ahead at
    // the same height, the flight lasts about 2.4 s, and 333's weaker gravity
    // covers more ground in it than 250's speed lead.
    usercmd_t command = makeMovementCommand(127, -127);
    AutoFpsController controller = {};
    playerState_t rising = makeStrafeState(320, 62, 55);
    rising.velocity[2] = BOUNCE_CLIMB_SPEED;
    int chosen = updateController(controller, rising, command, 1000, 0);
    check(chosen == 250, "without a checkpoint the 48 ms speed lead of 250 decides", chosen);

    float target[3];
    targetAhead(rising, 1500, 0, target);
    controller = AutoFpsController();
    chosen = updateController(controller, rising, command, 1000, 0, target);
    check(chosen == 333, "a long flight to the checkpoint's height prefers 333's air time", chosen);

    // 3000 units away the 2.4 s flight cannot get there even strafing at 400
    // units/s per second: only a bounce or another surface can, and speed
    // toward the checkpoint is no goal (it fed speed into the bounce face
    // before the jump into mp_mystic_v3's hard route, demo tutorialmysticv3).
    targetAhead(rising, 3000, 0, target);
    controller = AutoFpsController();
    chosen = updateController(controller, rising, command, 1000, 0, target);
    check(chosen == 250, "a checkpoint out of reach in free flight leaves the speed choice", chosen);

    // A checkpoint above even 333's peak gives no flight to compare: the
    // speed lead decides, as before a bounce whose landing is out of reach.
    targetAhead(rising, 3000, 1000, target);
    controller = AutoFpsController();
    chosen = updateController(controller, rising, command, 1000, 0, target);
    check(chosen == 250, "an unreachable checkpoint height leaves the speed choice", chosen);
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
    check(!controller.inPushRise, "ordinary takeoff creates no RPG hold", controller.inPushRise);
}

static void checkComposedHeightChoices()
{
    AutoFpsController controller = {};
    usercmd_t noKeys = makeMovementCommand(0, 0);
    playerState_t state = makePlayerState(GROUND_ENTITY_NONE, 300);
    state.origin[2] = 1000;
    state.velocity[0] = 400;
    state.velocity[1] = 0;
    state.oldVelocity[0] = 400;
    state.oldVelocity[1] = 0;

    // At 0.5 s the 250 trajectory is z=1056.25: 6.25 units over this
    // landing. The old 48-unit peak and 32-unit arrival margins held 333.
    const float reachableLanding[] = {200, 0, 1050};
    int chosen = updateController(controller, state, noKeys, 1000, 0, reachableLanding);
    check(chosen == 250, "reachable landing needs no 32-unit clearance", chosen);
    check(opencj_autoFpsArrivesHighEnoughAt250(&state, reachableLanding, 0),
          "6.25 units of arrival clearance releases height assistance", 6);

    // At 0.85 s, 250 reaches z=984.06 and 333 reaches z=1014.41.
    opencj_autoFpsResetController(&controller);
    const float heightDependentLanding[] = {340, 0, 1000};
    chosen = updateController(controller, state, noKeys, 1000, 0, heightDependentLanding);
    check(chosen == 333, "composed decision keeps genuinely required height", chosen);

    opencj_autoFpsResetController(&controller);
    chosen = updateController(controller, state, noKeys, 1000, 0);
    check(chosen == 250, "no checkpoint target adds no height hold", chosen);

    opencj_autoFpsResetController(&controller);
    controller.inPushRise = true;
    chosen = updateController(controller, state, noKeys, 1000, 0, reachableLanding);
    check(chosen == 250, "reachable landing releases an RPG rise too", chosen);
    check(!controller.inPushRise, "released RPG height hold stays cleared", controller.inPushRise);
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

    controller.inPushRise = true;
    state.groundEntityNum = GROUND_ENTITY_WORLD;
    chosen = updateController(controller, state, command, 1008, 50);
    check(chosen == 333, "landing restores ground FPS", chosen);
    check(!controller.inPushRise, "landing clears a pending RPG rise", controller.inPushRise);

    opencj_autoFpsResetController(&controller);
    check(!controller.hasMovementHistory && !controller.pending333 && !controller.inPushRise,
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
                chosen = opencj_autoFpsUpdateController(&controller, &turning, &previous, 0, NULL,
                                                        AUTO_FPS_STEERING_VIEW);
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
// the requested transition. The metadata-free control demonstrates that fact.
static OpeningFlightResult runOpeningFlight(const OpeningArc &arc, int deliveryMs,
                                             bool ordinaryTakeoff, int enableAfterMs = 0)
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
        if (enableAfterMs == 0)
        {
            updateController(result.controller, state, command, state.commandTime, deliveryMs);
        }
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
        if (elapsedMs < enableAfterMs)
        {
            continue;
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

static void checkOpeningFlightPolicy()
{
    OpeningFlightResult immediate = runOpeningFlight(NORMAL_OPENING_ARC, 0, true);
    OpeningFlightResult delayed = runOpeningFlight(NORMAL_OPENING_ARC, 50, true);
    OpeningFlightResult horizontalOnly = runOpeningFlight(NORMAL_OPENING_ARC, 0, false);
    OpeningFlightResult delayedEnable = runOpeningFlight(NORMAL_OPENING_ARC, 50, true, 48);
    Plugin_Printf("TUTORIAL AUTOFPS opening immediate request=%d applied=%d; "
                 "50 ms request=%d applied=%d; horizontal_only first_lower=%d\n",
                 immediate.first250RequestMs, immediate.first250AppliedMs,
                 delayed.first250RequestMs, delayed.first250AppliedMs,
                 horizontalOnly.firstLowerRequestMs);
    check(immediate.collisionFree && delayed.collisionFree && horizontalOnly.collisionFree,
          "opening-flight trajectories retain full Pmove without contact", 1);
    check(!immediate.queueOverflow && !delayed.queueOverflow && !horizontalOnly.queueOverflow,
          "opening-flight delivery queues stay bounded", delayed.queueOverflow);
    check(horizontalOnly.firstLowerRequestMs < 0 || horizontalOnly.firstLowerRequestMs > 1000,
          "horizontal scoring alone keeps this opening at 333 beyond one second",
          horizontalOnly.firstLowerRequestMs);
    check(immediate.first250AppliedMs >= immediate.peakTimeMs - 3 &&
              immediate.first250AppliedMs <= immediate.peakTimeMs + 8,
          "ordinary opening applies 250 at the measured arc peak despite continued 333 gain",
          immediate.first250AppliedMs - immediate.peakTimeMs);
    check(delayed.first250AppliedMs >= delayed.peakTimeMs - 3 &&
              delayed.first250AppliedMs <= delayed.peakTimeMs + 8,
          "50 ms delivery still applies the opening transition at the measured peak",
          delayed.first250AppliedMs - delayed.peakTimeMs);
    check(delayed.first250RequestMs <= delayed.peakTimeMs - 40 &&
              delayed.first250AppliedMs >= delayed.first250RequestMs + 50,
          "opening transition anticipates delivery to reach the arc peak",
          delayed.first250RequestMs);
    check(immediate.returnsTo333 == 0 && delayed.returnsTo333 == 0,
          "the same opening strafe never returns to 333 after release", delayed.returnsTo333);
    check(delayedEnable.collisionFree && !delayedEnable.queueOverflow &&
              abs(delayedEnable.first250AppliedMs - delayedEnable.peakTimeMs) <= 8,
          "enabling tutorial 48 ms after takeoff still follows the physical arc",
          delayedEnable.first250AppliedMs - delayedEnable.peakTimeMs);

    AutoFpsController controller = immediate.controller;
    playerState_t state = makeStrafeState(320, 45, 55);
    state.velocity[2] = immediate.state.velocity[2];
    state.viewangles[1] += 90; // W+D has the same wish direction as the old W+A cell.
    usercmd_t opposite = makeMovementCommand(127, 127);
    int nextTime = immediate.state.commandTime + 4;
    int chosen = updateController(controller, state, opposite, nextTime, 0);
    check(chosen == 333, "opposite strafe ends the opening restriction", chosen);

    controller = immediate.controller;
    state = makeStrafeState(320, 45, 55);
    state.velocity[2] = BOUNCE_CLIMB_SPEED;
    usercmd_t sameKeys = makeMovementCommand(127, -127);
    chosen = updateController(controller, state, sameKeys, nextTime, 0);
    check(chosen == 333, "a later bounce can begin a genuine 333 phase", chosen);
    check(!controller.inPushRise, "ordinary bounce still creates no RPG hold", controller.inPushRise);

    controller = immediate.controller;
    state = makeStrafeState(320, 45, 55);
    state.groundEntityNum = GROUND_ENTITY_WORLD;
    chosen = updateController(controller, state, sameKeys, nextTime, 0);
    check(chosen == 333, "landing restores 333 after the opening restriction", chosen);
}


// Measure each trajectory's maximum height in full Pmove. Expected switches
// follow that measured peak, not an elapsed-time formula copied from AutoFPS.
// Both earlier and later peaks reject a fixed takeoff timer or a fixed 800-gravity estimate.
static void checkOpeningArcVariation()
{
    const OpeningArc arcs[] = {
        {"short hop", 10, 800},
        {"higher jump", 64, 800},
        {"lower gravity", 39, 400},
        {"higher gravity", 39, 1600},
    };
    for (const OpeningArc &arc : arcs)
    {
        OpeningFlightResult immediate = runOpeningFlight(arc, 0, true);
        OpeningFlightResult delayed = runOpeningFlight(arc, 50, true);
        Plugin_Printf("TUTORIAL AUTOFPS arc %s: peak=%d applied=%d; "
                     "50 ms peak=%d request=%d applied=%d\n",
                     arc.label, immediate.peakTimeMs, immediate.first250AppliedMs,
                     delayed.peakTimeMs, delayed.first250RequestMs, delayed.first250AppliedMs);
        check(immediate.collisionFree && delayed.collisionFree &&
                  !immediate.queueOverflow && !delayed.queueOverflow,
              "variable arcs use complete collision-free Pmove trajectories", 1);
        check(immediate.first250AppliedMs >= immediate.peakTimeMs - 3 &&
                  immediate.first250AppliedMs <= immediate.peakTimeMs + 8,
              "zero-delay transition follows the variable arc's measured apex",
              immediate.first250AppliedMs - immediate.peakTimeMs);
        check(delayed.first250AppliedMs >= delayed.peakTimeMs - 3 &&
                  delayed.first250AppliedMs <= delayed.peakTimeMs + 8,
              "delayed transition follows the variable arc's measured apex",
              delayed.first250AppliedMs - delayed.peakTimeMs);
        check(immediate.returnsTo333 == 0 && delayed.returnsTo333 == 0,
              "variable arcs preserve the same-strafe restriction after their apex",
              delayed.returnsTo333);
    }

    OpeningFlightResult lateEnable = runOpeningFlight(NORMAL_OPENING_ARC, 50, true, 300);
    check(lateEnable.collisionFree && !lateEnable.queueOverflow &&
              abs(lateEnable.first250AppliedMs - lateEnable.peakTimeMs) <= 8,
          "enabling late in ascent still follows the remaining rise",
          lateEnable.first250AppliedMs - lateEnable.peakTimeMs);
    OpeningFlightResult fallingEnable = runOpeningFlight(NORMAL_OPENING_ARC, 0, true, 450);
    check(fallingEnable.first250AppliedMs >= 450 && fallingEnable.first250AppliedMs <= 453,
          "enabling during the fall does not start a fresh timed 333 hold",
          fallingEnable.first250AppliedMs);
}

static void checkOpeningHeightPriority()
{
    AutoFpsController controller = {};
    usercmd_t noKeys = makeMovementCommand(0, 0);
    playerState_t state = makePlayerState(GROUND_ENTITY_WORLD, 0);
    state.origin[2] = 1000;
    state.velocity[0] = 400;
    state.velocity[1] = 0;
    state.oldVelocity[0] = 400;
    state.oldVelocity[1] = 0;
    updateController(controller, state, noKeys, 1000, 0);
    state.groundEntityNum = GROUND_ENTITY_NONE;
    state.pm_flags |= 0x4000;
    state.velocity[2] = 300;
    state.jumpTime = 1003;
    int chosen = updateController(controller, state, noKeys, 1003, 0);
    check(chosen == 250, "angles can release opening 333 before the apex", chosen);
    AutoFpsController releasedOpening = controller;
    const float necessaryLanding[] = {340, 0, 1000};
    chosen = updateController(controller, state, noKeys, 1007, 0, necessaryLanding);
    check(chosen == 333, "necessary checkpoint height overrides an opening already released",
          chosen);
    controller = releasedOpening;
    controller.inPushRise = true;
    chosen = updateController(controller, state, noKeys, 1007, 0);
    check(chosen == 333 && controller.inPushRise,
          "RPG rise protection overrides an opening already released", chosen);
}


static void checkOpeningInputContinuity()
{
    AutoFpsController controller = {};
    playerState_t state = makeStrafeState(600, 10, 76);
    usercmd_t command = makeMovementCommand(127, -127);
    state.groundEntityNum = GROUND_ENTITY_WORLD;
    updateController(controller, state, command, 1000, 0);
    state.groundEntityNum = GROUND_ENTITY_NONE;
    state.pm_flags |= 0x4000;
    state.jumpTime = 1003;
    state.velocity[2] = JUMP_TAKEOFF_SPEED;
    updateController(controller, state, command, 1003, 0);
    state.velocity[2] = 210;
    updateController(controller, state, command, 1050, 0);
    state.velocity[2] = 100;
    updateController(controller, state, command, 1200, 0);
    state.velocity[2] = 70;
    int chosen = updateController(controller, state, command, 1255, 0);
    check(chosen == 333, "an arc still rising after a command gap has no fixed deadline", chosen);
    state.velocity[2] = 0;
    chosen = updateController(controller, state, command, 1400, 0);
    check(chosen == 250, "a later positive gap still releases the opening at its apex", chosen);
    state.velocity[2] = -100;
    chosen = updateController(controller, state, command, 1550, 0);
    check(chosen != 333, "a positive gap preserves an already released opening", chosen);
    command.forwardmove = 126;
    command.rightmove = -126;
    chosen = updateController(controller, state, command, 1554, 0);
    check(chosen != 333, "equivalent key magnitudes preserve the opening restriction", chosen);
    command.forwardmove = 0;
    chosen = updateController(controller, state, command, 1558, 0);
    check(chosen != 333, "releasing one adjacent movement key preserves the opening restriction", chosen);
    command.forwardmove = 127;
    command.rightmove = -127;
    chosen = updateController(controller, state, command, 1562, 0);
    check(chosen != 333, "repressing the same movement direction preserves the restriction", chosen);
}


static void checkOpeningTakeoffAfterGap()
{
    AutoFpsController controller = {};
    playerState_t state = makeStrafeState(600, 10, 76);
    usercmd_t command = makeMovementCommand(127, -127);
    state.groundEntityNum = GROUND_ENTITY_WORLD;
    updateController(controller, state, command, 1000, 0);
    state.groundEntityNum = GROUND_ENTITY_NONE;
    state.pm_flags |= 0x4000;
    state.jumpTime = 1150;
    state.velocity[2] = JUMP_TAKEOFF_SPEED;
    int chosen = updateController(controller, state, command, 1150, 0);
    check(chosen == 333, "a fresh takeoff after a command gap starts its opening", chosen);
    for (int elapsedMs = 50; elapsedMs <= 250; elapsedMs += 50)
    {
        state.velocity[2] = JUMP_TAKEOFF_SPEED - elapsedMs * (2.0f / 3.0f);
        chosen = updateController(controller, state, command, 1150 + elapsedMs, 0);
    }
    check(chosen == 333, "a takeoff gap does not impose a time limit on the remaining rise", chosen);
    state.velocity[2] = 0;
    chosen = updateController(controller, state, command, 1525, 0);
    check(chosen == 250, "a gap on takeoff still allows release at the actual apex", chosen);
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
    bool inPushRise = false;
    usercmd_t command = makeMovementCommand(127, -127);
    int legacyChoice = opencj_autoFpsChooseFrameRate(&inPushRise, &state, &command, 0);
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

static void runTests()
{
    checkMovementChoices();
    checkUpwardGainTiming();
    checkArrivalHeights();
    checkBounceHeight();
    checkAcceleratedArrival();
    checkDirectionalChoices();
    checkFlightDistanceChoices();
    checkImmediateTakeoffExit();
    checkComposedHeightChoices();
    checkWeak333Return();
    checkNewStrafeAndReset();
    checkCommandClockAndObservedCap();
    checkMouseJitterAndReversal();
    checkDeliveryPrediction();
    checkOpeningFlightPolicy();
    checkOpeningArcVariation();
    checkOpeningHeightPriority();
    checkOpeningInputContinuity();
    checkOpeningTakeoffAfterGap();
    checkSameKeyBrakingTurns();
    checkFullMovementOracle();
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
