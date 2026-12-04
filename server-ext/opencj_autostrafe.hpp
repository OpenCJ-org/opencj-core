#ifndef OPENCJ_AUTOSTRAFE_HPP
#define OPENCJ_AUTOSTRAFE_HPP
#ifdef COD4
#include "shared.hpp"

// Tutorial autostrafe. While enabled for a client, an airborne W+A or W+D
// command accelerates along the wish direction on the held side that leaves the
// most horizontal speed after the engine's per-axis velocity rounding, whatever
// the view. The server then turns the player's view towards the angle a player
// would hold for that wish direction, at a bounded rate. Disabled by default;
// tutorial.gsc enables it only while a tutorial run is played.

// Which side an autostrafe command turns to, seen from above.
enum AutoStrafeSide
{
    AUTOSTRAFE_NONE = 0,
    AUTOSTRAFE_LEFT = 1,   // W+A: counterclockwise, increasing yaw
    AUTOSTRAFE_RIGHT = -1, // W+D: clockwise, decreasing yaw
};

extern "C"
{
    // Clears a client slot: disabled, no view turning in progress.
    void opencj_autoStrafeInitClient(int clientNum);

    void opencj_autoStrafeSetEnabled(int clientNum, bool enabled);
    bool opencj_autoStrafeIsEnabled(int clientNum);

    // Forgets the view smoothing, for example after a load moved the player.
    void opencj_autoStrafeResetView(int clientNum);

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

    // Called from the PM_AirMove acceleration hook for a free-flight frame.
    // Applies the chosen acceleration and returns true when autostrafe is
    // enabled for this client and the command is W+A or W+D; otherwise changes
    // nothing and returns false, so the caller accelerates normally.
    bool opencj_autoStrafeAccelerate(pmove_t *movementContext, pml_t *movementFrame,
                                     const float *viewWishDirection, float wishSpeed);

    // Called after a command has moved the player. When autostrafe chose this
    // command's wish direction, turns the view (delta_angles and viewangles)
    // towards the angle that gives that wish direction for the held keys.
    void opencj_autoStrafeTurnView(playerState_t *playerState, const usercmd_t *movementCommand);

    // GSC: self setAutoStrafeEnabled(enabled), self isAutoStrafeEnabled().
    void Gsc_AutoStrafe_SetEnabled(int clientNum);
    void Gsc_AutoStrafe_IsEnabled(int clientNum);
}

#endif
#endif
