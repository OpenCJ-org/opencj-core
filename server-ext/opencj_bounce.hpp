#ifndef OPENCJ_BOUNCE_HPP
#define OPENCJ_BOUNCE_HPP
#ifdef COD4
#include "shared.hpp"

// Tutorial bounce assists, chosen per player by scripts and off by default:
// bounce boost scales the velocity a bounce leaves with, and easier bounce makes
// a bounce happen where the stock movement code would let the jump slide off a
// bounce face. With both off every hook below leaves the stock result untouched.
// The same hooks also sort, for every player, the face contact that ends a jump,
// so that only real bounces are reported to scripts.
extern "C" {
void opencj_bounceInitClient(int clientNum);
// Keeps the settings, forgets the movement in progress (spawn, load, teleport).
void opencj_bounceResetClient(int clientNum);
// Return false and change nothing for a bad client number, or for a boost scale
// outside 1..2 (1 is stock).
bool opencj_bounceSetBoostScale(int clientNum, float boostScale);
bool opencj_bounceSetEasier(int clientNum, bool enabled);

// True once, after the command, when that command's contact with a bounce face
// ended the jump with a real bounce: one that rises along the face (a stock
// bounce, or one a tutorial assist starts).
// A weak hop ("mini bounce"), a slide or a fall onto the face is not one.
// Forgets the contact either way.
bool opencj_bounceTakeRealBounce(int clientNum);

// Called by PM_StepSlideMove (assembly) when it starts, after the stepped path's
// velocity projection and when it keeps the stepped path of a jump.
void OpenCJ_StepSlideMoveStart(pmove_t *movementContext);
void OpenCJ_StepProjectVelocity(const float *velocityIn, const float *planeNormal,
                                float *velocityOut, pmove_t *movementContext);
void OpenCJ_SteppedJumpKept(pmove_t *movementContext);

// Called by PM_GroundTrace (assembly) when the ground below a player is too steep
// to stand on, just before it ends the jump.
void OpenCJ_SteepContactWhileJumping(pmove_t *movementContext, pml_t *movementFrame);

void Gsc_Bounce_SetBoost(int clientNum);
void Gsc_Bounce_GetBoost(int clientNum);
void Gsc_Bounce_SetEasier(int clientNum);
void Gsc_Bounce_IsEasier(int clientNum);
void Gsc_Bounce_GetLast(int clientNum);
}
#endif
#endif
