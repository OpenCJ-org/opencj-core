// Jump stats: gathers each jump's strafe and bounce numbers from the
// engine's own movement for players who turned them on; the rules that combine
// them are in opencj_jumpstats_logic.hpp. Everything here only reads movement.
//
// Order within one movement command of a jumping player:
// - opencj_jumpStatsTakeoff from Jump_Start starts the jump.
// - In free flight PM_AirMove accelerates once; around that the horizontal speed
//   before, the best the frame could reach and the free-flight result are noted.
// - PM_StepSlideMove may meet a bounce face: the projection along it and the
//   engine's upward speed cap are noted, and the bounce is held when the
//   stepped path is kept rising.
// - The ground trace's contact that ends the jump records the held bounce only
//   when it was a real bounce, not a weak hop (opencj_jumpStatsJumpEndingContact).
// - After the command the frame counts when the speed matches free flight (no
//   wall or face touched), and touching ground lands the hop. The jump ends
//   JUMPSTATS_BUNNY_HOP_MS later unless the player jumps again (a bunny hop).

#include "opencj_jumpstats.hpp"
#ifdef COD4
#include "opencj_jumpstats_logic.hpp"
#include "opencj_autostrafe.hpp"

#include <math.h>
#include <string.h>

extern "C" void Sys_SnapVector(float *vector);

/**************************************************************************
 * Constants                                                              *
 **************************************************************************/

static constexpr int PMF_JUMPING_FLAG = 0x4000;
static constexpr int NORMAL_MOVEMENT_TYPE = 0;
// Bounce faces: steeper than walkable but not steeper than the step-down gate.
static constexpr float MIN_BOUNCE_FACE_NORMAL_Z = 0.3f;
static constexpr float MIN_WALKABLE_NORMAL_Z = 0.7f;
// Longer simulation steps are the server splitting a late command, not a
// client frame; they are left out like the engine's other per-frame checks.
static constexpr float MAX_MEASURED_FRAME_SECONDS = 0.05f;
// After the command the horizontal speed equals the free-flight result unless
// the move touched something (wall, bounce face, step); such frames are left out.
static constexpr float FREE_FLIGHT_TOLERANCE = 0.01f;
// A jump in the air this long ended some other way (noclip, a fall out of the map).
static constexpr int MAX_JUMP_MS = 30000;

// Strafes listed in the panel row: six of the widest entries ("100", 14.4 units
// at 480p plus 10% margin = one 16-unit column each) and "(+12)" fit its
// 126-unit value column at every font size.
static constexpr int SHOWN_STRAFES = 6;
// Display limits: every reported number is clamped so no value can overflow its
// conversion or grow past the panel. A jump has at most 999 strafes listed in
// text; speeds beyond 9999 u/s are not reached by any movement.
static constexpr int MAX_DISPLAY_SPEED = 9999;
static constexpr int MAX_DISPLAY_COUNT = 999;
static constexpr int MAX_DISPLAY_ANGLE_DEGREES = 90;

/**************************************************************************
 * State                                                                  *
 **************************************************************************/

struct JumpStatsClient
{
    bool enabled;
    bool jumping;
    int takeoffCommandTime;
    // Landed, waiting whether a bunny hop continues the jump.
    bool landingPending;
    int landingCommandTime;
    JumpStatsJump jump;
    // The newest landed jump, until scripts take it.
    bool hasReport;
    JumpStatsJump report;
    // The current command's free-flight air frame, noted around its acceleration.
    bool hasAirFrame;
    bool airFrameAccelerated;
    int airFrameCommandTime;
    int airFrameSide;
    float airFrameSpeedBefore;
    float airFrameBestSpeed;
    float airFrameFreeFlightSpeed;
    // Bounce evidence within the current PM_StepSlideMove.
    bool hasRedirect;
    float redirectVelocity[3];
    float redirectNormal[3];
    bool hasCap;
    float capUpSpeed;
    float uncappedUpSpeed;
    // A bounce of the current command, until the contact that ends the jump.
    JumpStatsPendingBounce pendingBounce;
};

static JumpStatsClient jumpStatsClients[MAX_CLIENTS];

static bool isValidClientNum(int clientNum)
{
    return clientNum >= 0 && clientNum < MAX_CLIENTS;
}

static JumpStatsClient *enabledClient(int clientNum)
{
    if (!isValidClientNum(clientNum) || !jumpStatsClients[clientNum].enabled)
    {
        return nullptr;
    }
    return &jumpStatsClients[clientNum];
}

// The client, only while it has a jump in progress.
static JumpStatsClient *jumpingClient(const playerState_t *playerState)
{
    if (!playerState)
    {
        return nullptr;
    }
    JumpStatsClient *client = enabledClient(playerState->clientNum);
    if (!client || !client->jumping)
    {
        return nullptr;
    }
    return client;
}

static void forgetMoveEvidence(JumpStatsClient &client)
{
    client.hasAirFrame = false;
    client.airFrameAccelerated = false;
    client.hasRedirect = false;
    client.hasCap = false;
    client.pendingBounce.held = false;
}

static float roundedHorizontalSpeed(const float *velocity)
{
    float rounded[3] = {velocity[0], velocity[1], velocity[2]};
    Sys_SnapVector(rounded);
    return hypotf(rounded[0], rounded[1]);
}

/**************************************************************************
 * Client lifecycle                                                       *
 **************************************************************************/

extern "C" void opencj_jumpStatsInitClient(int clientNum)
{
    if (isValidClientNum(clientNum))
    {
        memset(&jumpStatsClients[clientNum], 0, sizeof(jumpStatsClients[clientNum]));
    }
}

// Make the jump in progress the newest report and end it.
static void reportJump(JumpStatsClient &client)
{
    JumpStats_DropWeakFinalStrafe(client.jump);
    client.report = client.jump;
    client.hasReport = true;
    client.jumping = false;
    client.landingPending = false;
}

extern "C" void opencj_jumpStatsEndJump(int clientNum, bool reportIt)
{
    JumpStatsClient *client = enabledClient(clientNum);
    if (!client || (!client->jumping && !client->landingPending))
    {
        return;
    }
    if (reportIt)
    {
        reportJump(*client);
    }
    opencj_jumpStatsResetClient(clientNum);
}

extern "C" void opencj_jumpStatsResetClient(int clientNum)
{
    if (!isValidClientNum(clientNum))
    {
        return;
    }
    JumpStatsClient &client = jumpStatsClients[clientNum];
    client.jumping = false;
    client.landingPending = false;
    forgetMoveEvidence(client);
}

/**************************************************************************
 * Engine hooks                                                           *
 **************************************************************************/

extern "C" void opencj_jumpStatsTakeoff(pmove_t *movementContext)
{
    if (!movementContext || !movementContext->ps)
    {
        return;
    }
    JumpStatsClient *client = enabledClient(movementContext->ps->clientNum);
    if (!client)
    {
        return;
    }
    const int takeoffTime = movementContext->cmd.serverTime;
    if (client->landingPending && JumpStats_IsBunnyHop(client->landingCommandTime, takeoffTime))
    {
        JumpStats_ContinueChain(client->jump);
    }
    else
    {
        if (client->landingPending)
        {
            reportJump(*client);
        }
        JumpStats_Begin(client->jump);
    }
    client->landingPending = false;
    client->jumping = true;
    client->takeoffCommandTime = takeoffTime;
    forgetMoveEvidence(*client);
}

extern "C" void opencj_jumpStatsBeforeAirAccelerate(pmove_t *movementContext,
                                                    pml_t *movementFrame, float wishSpeed)
{
    playerState_t *playerState = movementContext->ps;
    JumpStatsClient *client = jumpingClient(playerState);
    if (!client)
    {
        return;
    }
    client->hasAirFrame = false;
    const bool freeFlight = playerState->pm_type == NORMAL_MOVEMENT_TYPE &&
                            playerState->groundEntityNum == ENTITYNUM_NONE &&
                            !movementFrame->groundPlane && !movementFrame->walking;
    const bool measuredFrame =
        movementFrame->frametime > 0 && movementFrame->frametime <= MAX_MEASURED_FRAME_SECONDS;
    if (!freeFlight || !measuredFrame)
    {
        return;
    }
    // Without movement keys the frame wishes for nothing, but a key would have
    // wished for the player's base speed: that is what the frame could have used.
    float bestWishSpeed = wishSpeed;
    if (!(bestWishSpeed > 0))
    {
        bestWishSpeed = float(playerState->speed);
    }
    client->hasAirFrame = true;
    client->airFrameAccelerated = false;
    client->airFrameCommandTime = movementContext->cmd.serverTime;
    client->airFrameSide = JumpStats_SideFromRightMove(movementContext->cmd.rightmove);
    client->airFrameSpeedBefore = hypotf(playerState->velocity[0], playerState->velocity[1]);
    client->airFrameBestSpeed =
        opencj_autoStrafeBestRoundedSpeed(playerState, movementFrame, bestWishSpeed);
}

extern "C" void opencj_jumpStatsAfterAirAccelerate(pmove_t *movementContext)
{
    JumpStatsClient *client = jumpingClient(movementContext->ps);
    if (!client || !client->hasAirFrame)
    {
        return;
    }
    client->airFrameFreeFlightSpeed = roundedHorizontalSpeed(movementContext->ps->velocity);
    client->airFrameAccelerated = true;
}

extern "C" void opencj_jumpStatsStepSlideMoveStart(pmove_t *movementContext)
{
    JumpStatsClient *client = jumpingClient(movementContext->ps);
    if (!client)
    {
        return;
    }
    client->hasRedirect = false;
    client->hasCap = false;
}

extern "C" void opencj_jumpStatsBounceRedirect(pmove_t *movementContext, const float *velocityIn,
                                               const float *faceNormal)
{
    playerState_t *playerState = movementContext->ps;
    JumpStatsClient *client = jumpingClient(playerState);
    if (!client || !(playerState->pm_flags & PMF_JUMPING_FLAG))
    {
        return;
    }
    const bool bounceFace =
        faceNormal[2] >= MIN_BOUNCE_FACE_NORMAL_Z && faceNormal[2] < MIN_WALKABLE_NORMAL_Z;
    if (!bounceFace)
    {
        return;
    }
    client->hasRedirect = true;
    memcpy(client->redirectVelocity, velocityIn, sizeof(client->redirectVelocity));
    memcpy(client->redirectNormal, faceNormal, sizeof(client->redirectNormal));
}

extern "C" void opencj_jumpStatsCapUpSpeed(int clientNum, float capUpSpeed, float uncappedUpSpeed)
{
    JumpStatsClient *client = enabledClient(clientNum);
    if (!client || !client->jumping)
    {
        return;
    }
    client->hasCap = true;
    client->capUpSpeed = capUpSpeed;
    client->uncappedUpSpeed = uncappedUpSpeed;
}

extern "C" void opencj_jumpStatsSteppedJumpKept(pmove_t *movementContext)
{
    playerState_t *playerState = movementContext->ps;
    JumpStatsClient *client = jumpingClient(playerState);
    if (!client)
    {
        return;
    }
    const bool rises = playerState->velocity[2] > 0;
    if (client->hasRedirect && rises)
    {
        JumpStats_HoldBounce(client->pendingBounce, movementContext->cmd.serverTime,
                             client->redirectVelocity, client->redirectNormal,
                             playerState->velocity[2], client->hasCap, client->capUpSpeed,
                             client->uncappedUpSpeed);
    }
    client->hasRedirect = false;
    client->hasCap = false;
}

extern "C" void opencj_jumpStatsJumpEndingContact(const pmove_t *movementContext,
                                                  bool realBounce)
{
    JumpStatsClient *client = jumpingClient(movementContext->ps);
    if (!client)
    {
        return;
    }
    JumpStats_SettleBounce(client->jump, client->pendingBounce, movementContext->cmd.serverTime,
                           realBounce);
}

extern "C" void opencj_jumpStatsAfterCommand(int clientNum, const playerState_t *playerState,
                                             const usercmd_t *movementCommand)
{
    JumpStatsClient *client = enabledClient(clientNum);
    if (!client || !playerState || !movementCommand)
    {
        return;
    }
    if (client->landingPending &&
        JumpStats_HasLandingEnded(client->landingCommandTime, movementCommand->serverTime))
    {
        reportJump(*client);
    }
    if (!client->jumping)
    {
        return;
    }
    const int jumpMs = movementCommand->serverTime - client->takeoffCommandTime;
    if (playerState->pm_type != NORMAL_MOVEMENT_TYPE || jumpMs < 0 || jumpMs > MAX_JUMP_MS)
    {
        opencj_jumpStatsResetClient(clientNum);
        return;
    }
    const bool frameOfThisCommand = client->hasAirFrame && client->airFrameAccelerated &&
                                    client->airFrameCommandTime == movementCommand->serverTime;
    if (frameOfThisCommand)
    {
        const float speedAfter = hypotf(playerState->velocity[0], playerState->velocity[1]);
        if (fabsf(speedAfter - client->airFrameFreeFlightSpeed) <= FREE_FLIGHT_TOLERANCE)
        {
            JumpStats_AddAirFrame(client->jump, client->airFrameSide, client->airFrameSpeedBefore,
                                  client->airFrameBestSpeed, speedAfter);
        }
    }
    forgetMoveEvidence(*client);

    const bool landed = playerState->groundEntityNum != ENTITYNUM_NONE && jumpMs > 0;
    if (landed)
    {
        client->jumping = false;
        client->landingPending = true;
        client->landingCommandTime = movementCommand->serverTime;
    }
}

/**************************************************************************
 * Script interface                                                       *
 **************************************************************************/

extern "C" void Gsc_JumpStats_SetEnabled(int clientNum)
{
    int enabled = 0;
    if (!stackGetParams("i", &enabled))
    {
        stackError("setJumpStatsEnabled(enabled) argument is undefined or has a wrong type");
        stackPushUndefined();
        return;
    }
    if (!isValidClientNum(clientNum))
    {
        stackPushBool(qfalse);
        return;
    }
    opencj_jumpStatsInitClient(clientNum);
    jumpStatsClients[clientNum].enabled = enabled != 0;
    stackPushBool(qtrue);
}

// GSC: self endJumpStats(report). Ends the jump in progress, or one landed and
// waiting for a bunny hop: as the newest report when report is true (a load),
// discarded otherwise (a spawn).
extern "C" void Gsc_JumpStats_EndJump(int clientNum)
{
    int reportIt = 0;
    if (!stackGetParams("i", &reportIt))
    {
        stackError("endJumpStats(report) argument is undefined or has a wrong type");
        stackPushUndefined();
        return;
    }
    opencj_jumpStatsEndJump(clientNum, reportIt != 0);
    stackPushBool(isValidClientNum(clientNum) ? qtrue : qfalse);
}

// Report fields, in order (all whole numbers, clamped for display):
//  0 strafes in the jump            1 jump efficiency percent (-1 nothing could gain)
//  2..7 the first SHOWN_STRAFES strafes' efficiency percent (-1 nothing could gain,
//       -2 no strafe in that slot)
//  8 strafes not shown              9 bounce (1) or not (0)
// 10 bounce approach speed (u/s)   11 bounce angle into the face (degrees)
// 12 bounce height percent (-1)    13 upward speed over the bounce cap (u/s)
extern "C" void Gsc_JumpStats_TakeReport(int clientNum)
{
    if (!isValidClientNum(clientNum) || !jumpStatsClients[clientNum].hasReport)
    {
        stackPushUndefined();
        return;
    }
    JumpStatsClient &client = jumpStatsClients[clientNum];
    client.hasReport = false;
    const JumpStatsJump &jump = client.report;
    int notShownCount = jump.totalStrafeCount - SHOWN_STRAFES;
    if (notShownCount < 0)
    {
        notShownCount = 0;
    }

    stackMakeArray();
    stackPushInt(JumpStats_DisplayValue(float(jump.totalStrafeCount), MAX_DISPLAY_COUNT));
    stackPushArrayNext();
    stackPushInt(JumpStats_EfficiencyPercent(jump.gainedSpeed, jump.possibleGain));
    stackPushArrayNext();
    for (int strafeIndex = 0; strafeIndex < SHOWN_STRAFES; ++strafeIndex)
    {
        stackPushInt(JumpStats_StrafePercent(jump, strafeIndex));
        stackPushArrayNext();
    }
    stackPushInt(JumpStats_DisplayValue(float(notShownCount), MAX_DISPLAY_COUNT));
    stackPushArrayNext();
    stackPushInt(jump.bounce.happened ? 1 : 0);
    stackPushArrayNext();
    stackPushInt(JumpStats_DisplayValue(jump.bounce.approachSpeed, MAX_DISPLAY_SPEED));
    stackPushArrayNext();
    stackPushInt(JumpStats_DisplayValue(jump.bounce.approachAngleDegrees, MAX_DISPLAY_ANGLE_DEGREES));
    stackPushArrayNext();
    stackPushInt(JumpStats_BounceHeightPercent(jump.bounce));
    stackPushArrayNext();
    stackPushInt(JumpStats_DisplayValue(JumpStats_BounceSpeedOverCap(jump.bounce), MAX_DISPLAY_SPEED));
    stackPushArrayNext();
}

#endif
