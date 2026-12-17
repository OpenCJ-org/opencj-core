#ifndef OPENCJ_AUTOSTRAFE_HPP
#define OPENCJ_AUTOSTRAFE_HPP
#ifdef COD4
#include "shared.hpp"

// The autostrafe assist. While enabled for a client, an airborne W+A or W+D
// command accelerates along the wish direction on the held side that leaves the
// most horizontal speed after the engine's per-axis velocity rounding, whatever
// the view. The view is then turned towards the angle a player would hold for
// that wish direction: by the client itself while client turning is on (the
// client mod holds +left and the server sets cl_yawspeed), otherwise by the
// server through delta_angles at a bounded rate. Disabled by default;
// assists.gsc enables it only while a TAS run or play without a run goes on.

// Which side an autostrafe command turns to, seen from above.
enum AutoStrafeSide
{
    AUTOSTRAFE_NONE = 0,
    AUTOSTRAFE_LEFT = 1,   // W+A: counterclockwise, increasing yaw
    AUTOSTRAFE_RIGHT = -1, // W+D: clockwise, decreasing yaw
};

// Client turning: the client turns its own view every frame at cl_yawspeed
// degrees per second (negative turns right) while the client mod holds +left.
// A rate leaves at once with its own snapshot, sent while the command that
// caused it is processed; it shows in the client's commands some time later,
// about a ping, which is learned from the commands themselves: with the
// mouse's yaw off, the view change between two commands is the client's turn
// rate. All times are command times (the client's clock).
static const int AUTOSTRAFE_TURN_HISTORY = 16;
struct AutoStrafeTurnController
{
    // Rates in the order sent. The first is the one the client's commands show
    // now; the others are still on their way.
    int sentCount;
    int sentSendTimes[AUTOSTRAFE_TURN_HISTORY];
    float sentRates[AUTOSTRAFE_TURN_HISTORY];
    int lastSendTime;
    // From the command time a rate was sent at to the command time from which
    // the client turns at it.
    float applyDelayMs;
    int applyDelaySamples;
    // A sent rate never showed in the commands: the client does not turn.
    bool unresponsive;
    bool hasLastCommand;
    int lastCommandTime;
    float lastViewYawDegrees;
    // The interval up to the last command was turned wholly at sentRates[0].
    bool showedCurrentRate;
    bool hasTarget;
    int targetSide;
    float targetYawDegrees;
    int targetCommandTime;
    float targetRateDegreesPerSecond;
    // How much measured turn (ms) the target's rate stands for, up to the
    // smoothing time: a fresh rate is the plain average of what was measured.
    float targetRateWeightMs;
    // The interval between the last two commands: the client's frame time.
    int targetIntervalMs;
    // From the first target of a side with no earlier one (takeoff) until the
    // view first comes close to it.
    bool handover;
    // Whether the view has come close to this side's target yet.
    bool tracked;
    // Whether a large difference (a switch) is being swung away.
    bool swinging;
    // A client acts on a new rate only when its clock reaches the next
    // snapshot's time, so rates take effect at slot starts: every slotMs (one
    // server frame) at slotPhaseMs, learned from the commands. Once the phase
    // is known, each rate is planned for one slot start (sentSlotStarts) and
    // sent with the last command made at least slotLeadMs before it.
    int slotMs;
    bool hasSlotPhase;
    float slotPhaseMs;
    float slotLeadMs;
    bool sentOnSlot[AUTOSTRAFE_TURN_HISTORY];
    int sentSlotStarts[AUTOSTRAFE_TURN_HISTORY];
    bool hasPlannedSlot;
    int plannedSlotStart;
    bool hasLastSlotStart;
    int lastSlotStart;
    int commandIntervalMs;
    // A side switch's view change, for the caller to add to delta_angles now
    // (opencj_autoStrafeTakeSnap); it reaches the client with the new rate.
    float pendingSnapDegrees;
    // A side switch waits to snap until the command whose snapshot is the
    // last to make the client's next snapshot time, like a planned rate.
    bool snapWaiting;
    // A contact's jump of the target, or a side switch in a flight that met a
    // wall, is being swung to like a hand on a mouse instead of snapped, either
    // way, until the view comes within 5 degrees of the target.
    bool contactSwing;
    // Set by the caller for each command: the flight met a wall, so side
    // switches swing instead of snapping.
    bool swingsSwitches;
};

extern "C"
{
    // Clears a client slot: disabled, no view turning in progress.
    void opencj_autoStrafeInitClient(int clientNum);

    void opencj_autoStrafeSetEnabled(int clientNum, bool enabled);
    bool opencj_autoStrafeIsEnabled(int clientNum);

    // Forgets the view smoothing, for example after a load moved the player.
    void opencj_autoStrafeResetView(int clientNum);

    // The view change a side switch asked for since the last call, in degrees
    // (0 for none). The caller must add it to delta_angles and the view yaw in
    // the same command, before the snapshot carrying the new rate is sent.
    float opencj_autoStrafeTakeSnap(AutoStrafeTurnController *controller);

    // W+A gives AUTOSTRAFE_LEFT, W+D AUTOSTRAFE_RIGHT; every other key
    // combination, including A or D without W, gives AUTOSTRAFE_NONE.
    int opencj_autoStrafeSide(int forwardMove, int rightMove);

    // Chooses the horizontal unit wish direction on the given side of the
    // velocity that gains the most horizontal speed in this air frame, rounding
    // included. Among directions with that rounded result, steeringDirection
    // (may be NULL) gets the one closest to the textbook angle
    // acos((wishspeed - step) / speed), a quarter degree away from any direction
    // that rounds differently where possible; the view is steered towards it.
    // wishDirection, the direction to accelerate along, is viewWishDirection
    // (the direction the engine computed from the view and keys) unchanged when
    // that has the same rounded result, so the client's own prediction agrees,
    // and steeringDirection otherwise. viewWishDirection may be NULL and must
    // not alias wishDirection.
    // Candidates are scored with the engine's own PM_Accelerate on playerState,
    // whose velocity is restored before returning. Returns false, leaving wishDirection
    // unchanged, when the side is AUTOSTRAFE_NONE, the horizontal speed is
    // under 1 unit/s or the frame adds nothing.
    bool opencj_autoStrafeChooseWishDirection(playerState_t *playerState, const pml_t *movementFrame,
                                              float wishSpeed, int side,
                                              const float *viewWishDirection,
                                              float *wishDirection, float *steeringDirection);

    // The highest horizontal speed one air frame can reach from the current
    // velocity, rounding included, over every wish direction on either side and
    // adding nothing. Scored like opencj_autoStrafeChooseWishDirection, with the
    // velocity restored. Jump stats compare each frame's result with it.
    float opencj_autoStrafeBestRoundedSpeed(playerState_t *playerState, const pml_t *movementFrame,
                                            float wishSpeed);

    // The client-turned view's wish offset from the velocity towards the held
    // side, in radians: the textbook angle acos((wishspeed - step) / speed),
    // the direction that adds the whole step with the least loss of angle,
    // plus the quarter-degree rounding margin and the edge margin that keeps a
    // view left slightly off it from predicting no gain. Unlike the steering
    // choice it changes smoothly with speed and frame time. Returns false
    // under the same conditions as opencj_autoStrafeChooseWishDirection (side
    // aside).
    bool opencj_autoStrafeClientViewOffset(playerState_t *playerState, const pml_t *movementFrame,
                                           float wishSpeed, float *offsetRadians);

    // Wall turn: the horizontal unit wish direction on the given side that turns
    // the velocity the most towards that side in this air frame without losing
    // speed (rounding included, scored like opencj_autoStrafeChooseWishDirection,
    // velocity restored). *offsetRadians gets its angle from the velocity.
    // Returns false, changing neither output, when no such direction turns or
    // under the same conditions as opencj_autoStrafeChooseWishDirection.
    bool opencj_autoStrafeChooseWallTurnDirection(playerState_t *playerState,
                                                  const pml_t *movementFrame, float wishSpeed,
                                                  int side, float *wishDirection,
                                                  float *offsetRadians);

    // True while a strafe turning away from a wall needs 333's height: while
    // the turn lasts, and after one in this flight while the player still
    // rises. AutoFPS then keeps 333.
    bool opencj_autoStrafeHoldsHeight(int clientNum, const playerState_t *playerState);

    // Called from the PM_AirMove acceleration hook for a free-flight frame.
    // Applies the chosen acceleration and returns true when autostrafe is
    // enabled for this client and the command is W+A or W+D; otherwise changes
    // nothing and returns false, so the caller accelerates normally. After a
    // wall in this flight, a switch to the other side, when that side turns
    // away from the wall, takes opencj_autoStrafeChooseWallTurnDirection until
    // the velocity points 45 degrees away from the wall; the side held when
    // meeting the wall keeps the fastest strafe.
    bool opencj_autoStrafeAccelerate(pmove_t *movementContext, pml_t *movementFrame,
                                     const float *viewWishDirection, float wishSpeed);

    // Called after a command has moved the player. When autostrafe chose this
    // command's wish direction, turns the view towards the angle that gives
    // that wish direction for the held keys: with client turning by steering
    // cl_yawspeed, otherwise through delta_angles and viewangles. Also notes a
    // wall that stopped part of the velocity (for the wall turn).
    void opencj_autoStrafeTurnView(playerState_t *playerState, const usercmd_t *movementCommand);

    // Client turning is on while the client mod holds +left with cl_yawspeed 0
    // (assists.gsc opens its start menu first). The server then never changes
    // delta_angles. Turning it off sends nothing; the stop menu restores the
    // player's own settings. A client whose view does not follow the rates sent
    // falls back to the server-turned view, and IsClientTurn reports false.
    void opencj_autoStrafeSetClientTurn(int clientNum, bool clientTurns);
    bool opencj_autoStrafeIsClientTurn(int clientNum);

    // Starts a controller for a client whose cl_yawspeed is rate, at command time
    // nowMs, with 50 ms slots. The first new rate may be sent at once. The caller
    // may then set slotMs to its server frame and slotLeadMs and applyDelayMs
    // from what it knows of the client.
    void opencj_autoStrafeStartTurnRate(AutoStrafeTurnController *controller, float rate, int nowMs);

    // The cl_yawspeed for the view to follow the target. hasTarget false asks
    // for no turning. viewYawDegrees is the view of the command made at
    // commandTime. Returns true with *rateToSend when a
    // new rate should be sent; after sending it, call
    // opencj_autoStrafeMarkTurnRateSent. Sets controller->unresponsive when the
    // client's view does not follow. nowMs is the command time the rate would
    // be sent at (each rate leaves with its own snapshot). Pure apart from
    // *controller.
    bool opencj_autoStrafeUpdateTurnRate(AutoStrafeTurnController *controller, bool hasTarget,
                                         int side, float targetYawDegrees, float viewYawDegrees,
                                         int commandTime, int nowMs, float *rateToSend);
    void opencj_autoStrafeMarkTurnRateSent(AutoStrafeTurnController *controller, float rate,
                                           int nowMs);

    // GSC: self setAutoStrafeEnabled(enabled), self isAutoStrafeEnabled().
    void Gsc_AutoStrafe_SetEnabled(int clientNum);
    void Gsc_AutoStrafe_SetClientTurn(int clientNum);
    void Gsc_AutoStrafe_IsEnabled(int clientNum);
    // GSC: self getAutoStrafeStartTurnRate(), the cl_yawspeed a client turn starts at.
    void Gsc_AutoStrafe_GetStartTurnRate(int clientNum);
}

#endif
#endif
