#ifndef OPENCJ_JUMPSTATS_HPP
#define OPENCJ_JUMPSTATS_HPP
#ifdef COD4
#include "shared.hpp"

// Jump stats for players who turned them on: strafe efficiency and bounce
// numbers per jump, see opencj_jumpstats_logic.hpp. Measured on the server
// from the engine's own movement; nothing here changes movement.
extern "C" {
// A new player session: off, nothing measured.
void opencj_jumpStatsInitClient(int clientNum);
// Forget the jump in progress; the setting is kept.
void opencj_jumpStatsResetClient(int clientNum);
// End the jump in progress, reporting it (a load) or not (a spawn). Strafe
// tracking resets do not end jumps: the FPS history resets that on every
// ground change and bounce.
void opencj_jumpStatsEndJump(int clientNum, bool reportIt);

// Engine hooks. Each returns at once for clients without jump stats.
// Jump_Start, after the takeoff velocity is set.
void opencj_jumpStatsTakeoff(pmove_t *movementContext);
// PM_AirMove's acceleration site: before and after the acceleration.
void opencj_jumpStatsBeforeAirAccelerate(pmove_t *movementContext, pml_t *movementFrame,
                                         float wishSpeed);
void opencj_jumpStatsAfterAirAccelerate(pmove_t *movementContext);
// PM_StepSlideMove: its start, the stepped path's projection along a bounce
// face, and keeping the stepped path of a jump.
void opencj_jumpStatsStepSlideMoveStart(pmove_t *movementContext);
void opencj_jumpStatsBounceRedirect(pmove_t *movementContext, const float *velocityIn,
                                    const float *faceNormal);
void opencj_jumpStatsSteppedJumpKept(pmove_t *movementContext);
// PM_GroundTrace's bounce face contact that ends the jump: realBounce is the
// same decision that reports CodeCallback_PlayerBounced (opencj_bounce.cpp).
void opencj_jumpStatsJumpEndingContact(const pmove_t *movementContext, bool realBounce);
// Jump_ClampVelocity: the upward speed cap for the current height (0 at the
// jump line) and the upward speed before it. Also declared in opencj_main.hpp.
void opencj_jumpStatsCapUpSpeed(int clientNum, float capUpSpeed, float uncappedUpSpeed);
// After the engine simulated one movement command of a playing client.
void opencj_jumpStatsAfterCommand(int clientNum, const playerState_t *playerState,
                                  const usercmd_t *movementCommand);

// GSC: self setJumpStatsEnabled(enabled)
// GSC: self takeJumpStatsReport() - the newest ended jump's numbers once, as an
//      array of whole numbers, or undefined when no new jump ended (see the .cpp
//      for the fields).
void Gsc_JumpStats_SetEnabled(int clientNum);
void Gsc_JumpStats_TakeReport(int clientNum);
// GSC: self endJumpStats(report) - see opencj_jumpStatsEndJump.
void Gsc_JumpStats_EndJump(int clientNum);
}
#endif
#endif
