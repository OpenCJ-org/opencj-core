#ifndef OPENCJ_STRAFETRAINER_HPP
#define OPENCJ_STRAFETRAINER_HPP
#ifdef COD4
#include "shared.hpp"

// The strafe trainer: for players who turned it on, works out where the view
// should point in an air strafe and lets the HUD show it as a green range.
// It only reads movement; nothing here changes acceleration, inputs or FPS, so
// runs with it on stay normal runs.
//
// The range is measured with the engine's own air acceleration and velocity
// rounding: every wish angle from the velocity, held for the next
// STRAFE_TRAINER_HORIZON_MS while the velocity turns, as a player holding the
// angle would. The angles that gain at least STRAFE_TRAINER_GOOD_GAIN_SHARE of
// the most any angle gains are good. Closer to the velocity the air step is cut
// short and rounds away (the player turns the mouse too slowly); further away
// the step leaves the rounding window and gains nothing or loses speed (the
// player turns too fast).

// Which way a strafe turns the velocity, seen from above.
enum StrafeTrainerSide
{
    STRAFE_TRAINER_NONE = 0,
    STRAFE_TRAINER_LEFT = 1,   // A held: counterclockwise, increasing yaw
    STRAFE_TRAINER_RIGHT = -1, // D held: clockwise, decreasing yaw
};

extern "C"
{
    // A new player session: off, nothing measured.
    void opencj_strafeTrainerInitClient(int clientNum);
    // Forget the measured range, for example after a load moved the player.
    void opencj_strafeTrainerResetClient(int clientNum);

    // PM_AirMove's acceleration site, before the acceleration. Measures the
    // range at most every STRAFE_TRAINER_INTERVAL_MS of command time for clients
    // with the trainer on; the player state is restored before returning.
    void opencj_strafeTrainerBeforeAirAccelerate(pmove_t *movementContext, pml_t *movementFrame,
                                               const float *wishDirection, float wishSpeed);

    // Horizontal speed gained (units) over frameCount air frames of this frame's
    // length, holding the wish direction offsetDegrees from the velocity towards
    // side, with the engine's PM_Accelerate and end-of-frame rounding. The player
    // state's velocity is restored.
    float opencj_strafeTrainerHeldGain(playerState_t *playerState, const pml_t *movementFrame,
                                     float wishSpeed, int side, float offsetDegrees,
                                     int frameCount);

    // The good offsets from the velocity towards side, in degrees: the
    // contiguous range around the first best offset. Returns false, leaving the
    // outputs unchanged, when the side is STRAFE_TRAINER_NONE, the input is not
    // usable or no offset gains at least STRAFE_TRAINER_MIN_GAIN_UNITS.
    bool opencj_strafeTrainerGoodOffsets(playerState_t *playerState, const pml_t *movementFrame,
                                       float wishSpeed, int side, float *nearOffsetDegrees,
                                       float *farOffsetDegrees);

    // Turns the trainer on or off for a client; either way nothing is measured yet.
    void opencj_strafeTrainerSetEnabled(int clientNum, bool enabled);
    // The good view yaws in degrees and the strafe's side (see
    // getStrafeTrainerRange below). Returns false, leaving the outputs unchanged,
    // when nothing is measured.
    bool opencj_strafeTrainerGetRange(int clientNum, int leadMs, float *nearYawDegrees,
                                    float *farYawDegrees, int *side);

    // GSC: self setStrafeTrainerEnabled(enabled)
    void Gsc_StrafeTrainer_SetEnabled(int clientNum);
    // GSC: self getStrafeTrainerRange(leadMs) - the good view yaws as
    // [nearYaw, farYaw, side] (degrees; side as StrafeTrainerSide), moved on by
    // the velocity's turn over leadMs after the newest air command, or
    // undefined when nothing is measured. nearYaw is the edge towards the
    // velocity (turn faster before it), farYaw the edge away from it (turn
    // slower past it).
    void Gsc_StrafeTrainer_GetRange(int clientNum);
}

#endif
#endif
