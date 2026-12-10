#ifndef OPENCJ_AUTOFPS_HPP
#define OPENCJ_AUTOFPS_HPP
#ifdef COD4
#include "shared.hpp"

// How predictions find the wish direction of a command's movement keys.
enum AutoFpsSteering
{
    // The keys relative to the player's view and its recent turning.
    AUTO_FPS_STEERING_VIEW = 0,
    // Tutorial autostrafe's choice for W+A and W+D in every predicted frame
    // (opencj_autostrafe.hpp); other keys still follow the view.
    AUTO_FPS_STEERING_AUTOSTRAFE = 1,
};

// Which frame rates the choice may use: 333, 250 and 125, or also hax 200 for a
// player who allows hax FPS (setting allowhax).
enum AutoFpsRates
{
    AUTO_FPS_RATES_STANDARD = 0,
    AUTO_FPS_RATES_WITH_200 = 1,
};

// Pure controller state, independent of client slots and network delivery. Zero
// initialization is valid; reset it whenever tutorial control starts or stops.
struct AutoFpsController
{
    bool inPushRise;
    bool hasMovementHistory;
    int lastCommandTime;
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
    // Delivery prediction is capped at 100 ms. After 24 ms of consistent history,
    // all candidates use the same observed mouse turn over the 48 ms scoring
    // horizon; otherwise they keep their strafe angle. Weak same-phase returns to
    // 333 need 24 ms of advantage. A landing, key change, bounce or discontinuous
    // command clock resets stale prediction/confirmation. The rise after an RPG
    // push stays at 333; inPushRise is set by the RPG observer. With autostrafe
    // steering, W+A and W+D predictions use autostrafe's wish direction and the
    // view's turning is not treated as the player's steering. With
    // AUTO_FPS_RATES_WITH_200, hax 200 competes with the other rates.
    int opencj_autoFpsUpdateController(AutoFpsController *controller,
                                      const playerState_t *playerState,
                                      const usercmd_t *movementCommand,
                                      int switchLeadMs, AutoFpsSteering steering,
                                      AutoFpsRates rates);

    // True when a command ended rising, at least 50 units/s faster upward than the
    // previous command ended. Such a gain is a bounce or a push.
    bool opencj_autoFpsIsUpwardGain(float previousEndVerticalSpeed, float endVerticalSpeed);

    // True when two server times are close enough (500 ms) to link an upward gain
    // to an RPG shot.
    bool opencj_autoFpsIsWithinRPGWindow(int firstTime, int secondTime);

    // GSC: self notifyAutoFPSRPGFired(). Reports an RPG shot; an upward gain within
    // 500 ms before or after it is treated as an RPG push (333 for height).
    void Gsc_AutoFps_NotifyRPGFired(int clientNum);

    // The speed and RPG parts of the rule without steering history or delivery
    // prediction: returns 333, 250 or 125 for this player state and command, and
    // updates *inPushRise (true from an RPG push until shortly before the
    // following peak). switchLeadMs moves that switch earlier, to cover network
    // delay.
    int opencj_autoFpsChooseFrameRate(bool *inPushRise, const playerState_t *playerState,
                                      const usercmd_t *movementCommand, int switchLeadMs);

    // GSC: self setAutoFPSEnabled(enabled). Returns true for a valid client.
    void Gsc_AutoFps_SetEnabled(int clientNum);

    // GSC: self getAutoFPS(). The last com_maxfps sent, or 0 when none is active.
    void Gsc_AutoFps_GetCurrent(int clientNum);

    // GSC: self setAutoFPSHaxRates(enabled). Lets the choice use hax 200 (for a
    // player who allows hax FPS). Returns true for a valid client.
    void Gsc_AutoFps_SetHaxRates(int clientNum);
}

#endif
#endif
