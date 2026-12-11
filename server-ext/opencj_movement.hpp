#ifndef OPENCJ_MOVEMENT_HPP
#define OPENCJ_MOVEMENT_HPP
#ifdef COD4
#include "shared.hpp"
extern "C" {
// Halfbeat limit totals for one player since connecting.
struct opencj_halfbeatStats_t {
    unsigned correctionCount;
    float removedSpeed;
    // 1 or -1 while a halfbeat phase is compared with W or S added, else 0.
    int halfbeatForward;
    // Jumps in which the limit removed enough speed to tell the player.
    unsigned limitedJumpCount;
};

void opencj_resetMovement(int clientNum);
void opencj_initMovement(int clientNum);
void opencj_invalidateMovementInput(int clientNum);
void opencj_setHalfbeatCorrection(int clientNum, bool enabled);
// Fill stats for a valid client number; returns false and leaves stats unchanged otherwise.
bool opencj_getHalfbeatStats(int clientNum, opencj_halfbeatStats_t *stats);
void opencj_observeMovement(playerState_t *playerState, const usercmd_t *command);
// True from the takeoff of a jump started without W (neither on the last
// command on the ground nor on the jump's own command) until the landing.
bool opencj_jumpStartedWithoutForward(int clientNum);
void opencj_airAccelerate(pmove_t *movementContext, pml_t *movementFrame,
                          const float *wishDirection, float wishSpeed);
void Gsc_Movement_SetHalfbeatCorrection(int clientNum);
void Gsc_Movement_Reset(int clientNum);
void Gsc_Movement_GetHalfbeatStats(int clientNum);
// GSC: self jumpStartedWithoutForward().
void Gsc_Movement_JumpStartedWithoutForward(int clientNum);
void Gsc_Movement_StrafeTransition();
}
#endif
#endif
