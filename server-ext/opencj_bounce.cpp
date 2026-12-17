#include "opencj_bounce.hpp"
#include "opencj_jumpstats.hpp"
#ifdef COD4
// Bounce reports. How a stock bounce works: during a jump, PM_StepSlideMove
// steps the hull up, slides again and traces down; when the trace finds a
// bounce face, the velocity is projected along it (PM_ProjectVelocity), the
// stepped path is kept if it got further, and the upward speed is capped at the
// jump line. The next ground trace finds the steep face and ends the jump, so a
// jump bounces once.
//
// At the end of every command Pmove also lowers the velocity to the distance
// the player actually moved, when that is less than half of the velocity. A
// player stopped by the face has hardly moved, so a bounce in such a command
// leaves as a weak hop. Players call a weak hop a mini bounce: it rises a little
// at most, and it is a failed bounce.
//
// For every player, the face contact that ends a jump is sorted into a real
// bounce, a weak hop or no bounce (a slide along the face or a fall onto it), so
// that CodeCallback_PlayerBounced and jump stats report only real bounces. This
// only reads the movement; it never changes it.
#include <string.h>

extern "C" void PM_ProjectVelocity(const float *velocityIn, const float *planeNormal,
                                   float *velocityOut);

static constexpr int PMF_JUMPING_FLAG = 0x4000;
static constexpr int NORMAL_MOVEMENT_TYPE = 0;
// Bounce faces: steeper than walkable ground (normal z 0.7) and not so steep that
// the engine's step-down gate rejects them (normal z 0.3).
static constexpr float MIN_BOUNCE_FACE_NORMAL_Z = 0.3f;
static constexpr float MIN_WALKABLE_NORMAL_Z = 0.7f;
// Pmove keeps the velocity when the distance moved in a command is at least
// half of what the velocity would give: (distance / frame time)^2 >= 0.25 v^2.
static constexpr float END_OF_COMMAND_SPEED_FRACTION_SQUARED = 0.25f;

// What the bounce face contact that ends a jump was (see the top of this file).
enum class JumpEndingContact
{
    // Not redirected upward along the face: a slide along it or a fall onto it.
    NoBounce,
    // A stock bounce that Pmove cut at the end of the command to the distance
    // the player moved, because the face stopped them.
    WeakHop,
    // Rises along the face: a stock bounce.
    Bounce,
};

struct BounceContactClient
{
    // The current PM_StepSlideMove; only valid for the command time beside it.
    int moveCommandTime;
    // Its stepped path was projected along a bounce face during a jump.
    bool redirectedAlongFace;
    // That path was kept and rises: a stock bounce.
    bool hasStockBounce;
    // The contact that ended the jump, until the end of the command takes it,
    // and whether it was a real bounce.
    bool hasContact;
    bool realBounce;
    // The latest real bounce: where the player was when it ended the jump and
    // the face it bounced on. History, so a spawn, load or teleport keeps it.
    bool hasLastBounce;
    int lastBounceCommandTime;
    float lastBounceOrigin[3];
    float lastBounceFaceNormal[3];
};

static BounceContactClient contactClients[MAX_CLIENTS];

static bool isValidClientNum(int clientNum)
{
    return clientNum >= 0 && clientNum < MAX_CLIENTS;
}

static bool isBounceFace(const float *planeNormal)
{
    return planeNormal[2] >= MIN_BOUNCE_FACE_NORMAL_Z && planeNormal[2] < MIN_WALKABLE_NORMAL_Z;
}

static bool isJumping(const playerState_t *playerState)
{
    return playerState->pm_type == NORMAL_MOVEMENT_TYPE &&
           (playerState->pm_flags & PMF_JUMPING_FLAG) != 0;
}

static BounceContactClient *contactClient(const playerState_t *playerState)
{
    if (!playerState || !isValidClientNum(playerState->clientNum))
    {
        return nullptr;
    }
    return &contactClients[playerState->clientNum];
}

static void startContactMove(const pmove_t *movementContext)
{
    BounceContactClient *contact = contactClient(movementContext->ps);
    if (!contact)
    {
        return;
    }
    contact->moveCommandTime = movementContext->cmd.serverTime;
    contact->redirectedAlongFace = false;
    contact->hasStockBounce = false;
}

static void noteContactRedirect(const pmove_t *movementContext, const float *planeNormal,
                                bool redirected)
{
    BounceContactClient *contact = contactClient(movementContext->ps);
    if (!contact || contact->moveCommandTime != movementContext->cmd.serverTime)
    {
        return;
    }
    if (redirected && isJumping(movementContext->ps) && isBounceFace(planeNormal))
    {
        contact->redirectedAlongFace = true;
    }
}

// The stepped path was kept, after the height cap: redirected along a bounce
// face and rising, this move was a stock bounce (a slide still falls along the
// face).
static void noteSteppedJumpKept(const pmove_t *movementContext)
{
    BounceContactClient *contact = contactClient(movementContext->ps);
    if (!contact)
    {
        return;
    }
    bool redirectedThisMove = contact->redirectedAlongFace &&
                              contact->moveCommandTime == movementContext->cmd.serverTime;
    contact->redirectedAlongFace = false;
    if (redirectedThisMove && movementContext->ps->velocity[2] > 0)
    {
        contact->hasStockBounce = true;
    }
}

extern "C" void opencj_bounceInitClient(int clientNum)
{
    if (!isValidClientNum(clientNum))
    {
        return;
    }
    contactClients[clientNum] = BounceContactClient();
}

// Forgets the current move and any contact not yet reported: a spawn, load or
// teleport must never start with the report of a bounce from before it.
extern "C" void opencj_bounceResetClient(int clientNum)
{
    if (!isValidClientNum(clientNum))
    {
        return;
    }
    BounceContactClient &contact = contactClients[clientNum];
    BounceContactClient lastBounce = contact;
    contact = BounceContactClient();
    contact.hasLastBounce = lastBounce.hasLastBounce;
    contact.lastBounceCommandTime = lastBounce.lastBounceCommandTime;
    memcpy(contact.lastBounceOrigin, lastBounce.lastBounceOrigin, sizeof(contact.lastBounceOrigin));
    memcpy(contact.lastBounceFaceNormal, lastBounce.lastBounceFaceNormal,
           sizeof(contact.lastBounceFaceNormal));
}

extern "C" void __attribute__((force_align_arg_pointer))
OpenCJ_StepSlideMoveStart(pmove_t *movementContext)
{
    opencj_jumpStatsStepSlideMoveStart(movementContext);
    startContactMove(movementContext);
}

// Runs the stock projection unchanged and notes whether it redirected a jump
// along a bounce face.
extern "C" void __attribute__((force_align_arg_pointer))
OpenCJ_StepProjectVelocity(const float *velocityIn, const float *planeNormal, float *velocityOut,
                           pmove_t *movementContext)
{
    float velocityBefore[3] = {velocityIn[0], velocityIn[1], velocityIn[2]};
    PM_ProjectVelocity(velocityIn, planeNormal, velocityOut);
    bool changedByProjection = velocityOut[0] != velocityBefore[0] ||
                               velocityOut[1] != velocityBefore[1] ||
                               velocityOut[2] != velocityBefore[2];
    if (changedByProjection)
    {
        opencj_jumpStatsBounceRedirect(movementContext, velocityBefore, planeNormal);
    }
    noteContactRedirect(movementContext, planeNormal, changedByProjection);
}

// The stepped path of a jump was kept and its upward speed capped: when that
// path was redirected along a bounce face and rises, this was a stock bounce.
extern "C" void __attribute__((force_align_arg_pointer))
OpenCJ_SteppedJumpKept(pmove_t *movementContext)
{
    opencj_jumpStatsSteppedJumpKept(movementContext);
    noteSteppedJumpKept(movementContext);
}

// Whether Pmove will lower the velocity at the end of this command because the
// player moved less than half of it (see the top of this file).
static bool willLowerVelocity(const playerState_t *playerState, const pml_t *movementFrame)
{
    float frameSeconds = movementFrame->frametime;
    if (frameSeconds <= 0)
    {
        return false;
    }
    float movedSquared = 0;
    float velocitySquared = 0;
    for (int axis = 0; axis < 3; ++axis)
    {
        float moved = playerState->origin[axis] - movementFrame->previous_origin[axis];
        movedSquared += moved * moved;
        velocitySquared += playerState->velocity[axis] * playerState->velocity[axis];
    }
    float movedSpeedSquared = movedSquared / (frameSeconds * frameSeconds);
    return END_OF_COMMAND_SPEED_FRACTION_SQUARED * velocitySquared > movedSpeedSquared;
}

static JumpEndingContact sortJumpEndingContact(const playerState_t *playerState,
                                               const pml_t *movementFrame,
                                               bool stockBounceThisMove)
{
    if (!stockBounceThisMove)
    {
        return JumpEndingContact::NoBounce;
    }
    if (willLowerVelocity(playerState, movementFrame))
    {
        return JumpEndingContact::WeakHop;
    }
    return JumpEndingContact::Bounce;
}

// Sorts the bounce face contact that is about to end this player's jump, tells
// jump stats whether it was a real bounce and keeps that until
// opencj_bounceTakeRealBounce reads it after the command.
static void recordJumpEndingContact(const pmove_t *movementContext, const pml_t *movementFrame)
{
    playerState_t *playerState = movementContext->ps;
    BounceContactClient *contact = contactClient(playerState);
    if (!contact || !isJumping(playerState))
    {
        return;
    }
    int commandTime = movementContext->cmd.serverTime;
    bool stockBounceThisMove = contact->hasStockBounce && contact->moveCommandTime == commandTime;
    contact->hasStockBounce = false;
    JumpEndingContact sorted = sortJumpEndingContact(playerState, movementFrame, stockBounceThisMove);
    contact->realBounce = sorted == JumpEndingContact::Bounce;
    contact->hasContact = true;
    if (contact->realBounce)
    {
        // The ground trace that ends the jump found the bounce face below.
        contact->hasLastBounce = true;
        contact->lastBounceCommandTime = commandTime;
        memcpy(contact->lastBounceOrigin, playerState->origin, sizeof(contact->lastBounceOrigin));
        memcpy(contact->lastBounceFaceNormal, movementFrame->groundTrace.normal,
               sizeof(contact->lastBounceFaceNormal));
    }
    opencj_jumpStatsJumpEndingContact(movementContext, contact->realBounce);
}

extern "C" void __attribute__((force_align_arg_pointer))
OpenCJ_SteepContactWhileJumping(pmove_t *movementContext, pml_t *movementFrame)
{
    recordJumpEndingContact(movementContext, movementFrame);
}

extern "C" bool opencj_bounceTakeRealBounce(int clientNum)
{
    if (!isValidClientNum(clientNum))
    {
        return false;
    }
    BounceContactClient &contact = contactClients[clientNum];
    if (!contact.hasContact)
    {
        return false;
    }
    contact.hasContact = false;
    return contact.realBounce;
}

// GSC: self getLastBounce(). The player's latest real bounce as an array
// [origin, face normal, command time in ms], or undefined when this player has
// not bounced since connecting.
extern "C" void Gsc_Bounce_GetLast(int clientNum)
{
    if (!isValidClientNum(clientNum) || !contactClients[clientNum].hasLastBounce)
    {
        stackPushUndefined();
        return;
    }
    const BounceContactClient &contact = contactClients[clientNum];
    stackMakeArray();
    stackPushVector(contact.lastBounceOrigin);
    stackPushArrayNext();
    stackPushVector(contact.lastBounceFaceNormal);
    stackPushArrayNext();
    stackPushInt(contact.lastBounceCommandTime);
    stackPushArrayNext();
}

#endif
