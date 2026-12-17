#ifndef OPENCJ_BOUNCE_HPP
#define OPENCJ_BOUNCE_HPP
#ifdef COD4
#include "shared.hpp"

// Bounce reports: for every player, the hooks below sort the bounce face contact
// that ends a jump, so that only real bounces are reported to scripts and jump
// stats. They only read the movement; they never change it.
extern "C" {
void opencj_bounceInitClient(int clientNum);
// Forgets the movement in progress (spawn, load, teleport), keeps the last bounce.
void opencj_bounceResetClient(int clientNum);

// True once, after the command, when that command's contact with a bounce face
// ended the jump with a real bounce: a stock bounce that rises along the face.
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

void Gsc_Bounce_GetLast(int clientNum);
}
#endif
#endif
