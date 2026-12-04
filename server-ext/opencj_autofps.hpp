#ifndef OPENCJ_AUTOFPS_HPP
#define OPENCJ_AUTOFPS_HPP
#ifdef COD4
#include "shared.hpp"

// Ordinary takeoff support ends at the predicted apex, or an earlier speed exit.
// Its latch belongs to the opening strafe, independently of steering history.
struct AutoFpsOpeningPhase
{
    bool active;
    bool blocked333;
    int takeoffTime;
    int forwardDirection;
    int rightDirection;
    int turnDirection;
    float turnExtremeYawRadians;
};

// How predictions find the wish direction of a command's movement keys.
enum AutoFpsSteering
{
    // The keys relative to the player's view and its recent turning.
    AUTO_FPS_STEERING_VIEW = 0,
    // Tutorial autostrafe's choice for W+A and W+D in every predicted frame
    // (opencj_autostrafe.hpp); other keys still follow the view.
    AUTO_FPS_STEERING_AUTOSTRAFE = 1,
};

// Pure controller state, independent of client slots and network delivery. Zero
// initialization is valid; reset it whenever tutorial control starts or stops.
struct AutoFpsController
{
    bool inPushRise;
    bool hasMovementHistory;
    int lastCommandTime;
    bool wasGrounded;
    int lastJumpTime;
    AutoFpsOpeningPhase opening;
    float lastYawRadians;
    int lastForwardMove;
    int lastRightMove;
    float lastVerticalSpeed;
    float yawRateRadiansPerMs;
    int turnHistoryMs;
    int observedFrameRate;
    int pendingObservedFrameRate;
    int observedFrameCount;
    int lastChoice;
    bool pending333;
    int pending333StartTime;
};

// Tutorial-mode automatic FPS. While enabled for a client, each movement command
// may send that client a new com_maxfps (333, 250 or 125). Disabled by default.
extern "C"
{
    // Clears a client slot: disabled, nothing sent. Call on connect and init.
    void opencj_autoFpsInitClient(int clientNum);

    // Called after the engine has moved the player for this command.
    void opencj_autoFpsObserve(const playerState_t *playerState, const usercmd_t *movementCommand);

    void opencj_autoFpsResetController(AutoFpsController *controller);

    // Complete production decision, without sending commands. Inputs are the
    // post-movement state and its command; commandTime is the simulated time.
    // target is NULL when no checkpoint is known. Delivery prediction is capped
    // at 100 ms. After 24 ms of consistent history, all candidates use the same
    // observed mouse turn over the 48 ms scoring horizon; otherwise they keep
    // their strafe angle. Weak same-phase returns to 333 need 24 ms of advantage.
    // A landing, key change, bounce or discontinuous command clock resets stale
    // prediction/confirmation. Opening 333 ends when vertical motion predicted
    // at delivery reaches the apex; jumpTime identifies the arc but sets no
    // duration. Earlier speed exits stay until opposite keys, a 2-degree turn
    // reversal, bounce or landing. Positive gaps and mid-jump activation preserve
    // the arc. RPG rise and necessary target
    // height remain explicit exceptions. inPushRise is set by the RPG observer.
    // With autostrafe steering, W+A and W+D predictions use autostrafe's wish
    // direction and the view's turning is not treated as the player's steering.
    int opencj_autoFpsUpdateController(AutoFpsController *controller,
                                      const playerState_t *playerState,
                                      const usercmd_t *movementCommand,
                                      int switchLeadMs, const float *target,
                                      AutoFpsSteering steering);

    // True when a command ended rising, at least 50 units/s faster upward than the
    // previous command ended. Such a gain is a bounce or a push.
    bool opencj_autoFpsIsUpwardGain(float previousEndVerticalSpeed, float endVerticalSpeed);

    // True when two server times are close enough (500 ms) to link an upward gain
    // to an RPG shot.
    bool opencj_autoFpsIsWithinRPGWindow(int firstTime, int secondTime);

    // True when 333 makes the difference: flying the current way, the airborne
    // player would reach the target (x, y, z) horizontally below its height at
    // 250/125 FPS but at or above it at 333; or, climbing, its peak at 250/125
    // would stay below the target while its peak at 333 reaches it. False when not heading towards it, already over it, or 333 cannot help.
    bool opencj_autoFpsNeedsHeight(const playerState_t *playerState, const float *target);

    // True when the player, switching to 250/125 now and gaining horizontal speed at
    // horizontalAcceleration (units/s^2), would reach the target horizontally at
    // least 2 units above its height. This small clearance covers the free-flight
    // approximation, rather than requiring extra room above a reachable landing.
    bool opencj_autoFpsArrivesHighEnoughAt250(const playerState_t *playerState, const float *target,
                                              float horizontalAcceleration);

    // GSC: self setAutoFPSTarget(x, y, z) / self clearAutoFPSTarget().
    // The position of the player's next checkpoint, used by opencj_autoFpsNeedsHeight.
    void Gsc_AutoFps_SetTarget(int clientNum);
    void Gsc_AutoFps_ClearTarget(int clientNum);

    // GSC: self notifyAutoFPSRPGFired(). Reports an RPG shot; an upward gain within
    // 500 ms before or after it is treated as an RPG push (333 for height).
    void Gsc_AutoFps_NotifyRPGFired(int clientNum);

    // The speed and RPG parts of the rule: returns 333, 250 or 125 for this player
    // state and command, and updates *inPushRise (true from an RPG push until
    // shortly before the following peak). switchLeadMs moves that switch earlier,
    // to cover network delay. The height check is opencj_autoFpsNeedsHeight.
    int opencj_autoFpsChooseFrameRate(bool *inPushRise, const playerState_t *playerState,
                                      const usercmd_t *movementCommand, int switchLeadMs);

    // GSC: self setAutoFPSEnabled(enabled). Returns true for a valid client.
    void Gsc_AutoFps_SetEnabled(int clientNum);

    // GSC: self getAutoFPS(). The last com_maxfps sent, or 0 when none is active.
    void Gsc_AutoFps_GetCurrent(int clientNum);
}

#endif
#endif
