#include "opencj_bounce.hpp"
#include "opencj_jumpstats.hpp"
#ifdef COD4
// Tutorial bounce assists. See cj-movement-mechanics (references/surfaces.md)
// for how a stock bounce works: during a jump, PM_StepSlideMove steps the hull
// up, slides again and traces down; when the trace finds a bounce face, the
// velocity is projected along it (PM_ProjectVelocity), the stepped path is kept
// if it got further, and the upward speed is capped at the jump line. The next
// ground trace finds the steep face and ends the jump, so a jump bounces once.
//
// At the end of every command Pmove also lowers the velocity to the distance
// the player actually moved, when that is less than half of the velocity. A
// player stopped by the face has hardly moved, so a bounce in such a command
// leaves as a weak hop: this, and a fall too fast for the projection, is how
// most bounces fail. For the same reason both assists start their velocity
// with the next command's move instead of setting it in the command that
// found the bounce.
//
// Bounce boost multiplies the whole velocity of a stock bounce (one that rises
// along the face, not a slide), after the height cap, so the boosted bounce may
// rise above the jump line. A weak hop is not boosted.
//
// Easier bounce makes a bounce of a jump that meets a bounce face below the
// jump line, when the ground trace is about to end that jump without a full
// bounce: a weak hop keeps the velocity of its bounce, and a jump that was not
// redirected (too fast a fall, or the step-up probe missed the face) gets the
// projection of the fastest fall stock still redirects and the same height cap.
// Neither rises higher nor leaves faster than a stock bounce from the same spot can.
//
// Like the per-player RPG push this runs on the server only; the client
// predicts the stock movement and is corrected by the next snapshot.
//
// Bounce reports, for every player: the face contact that ends a jump is sorted
// into a real bounce, a weak hop or no bounce (a slide along the face or a fall
// onto it), so that CodeCallback_PlayerBounced reports only real bounces.
// Players call a weak hop a mini bounce: it rises a little at most, and it is
// a failed bounce. This only reads the movement; it never changes it.
#include <math.h>
#include <string.h>

extern "C" void PM_ProjectVelocity(const float *velocityIn, const float *planeNormal,
                                   float *velocityOut);

static constexpr int PMF_JUMPING_FLAG = 0x4000;
static constexpr int NORMAL_MOVEMENT_TYPE = 0;
static constexpr float STOCK_BOUNCE_BOOST_SCALE = 1.0f;
// Highest scale scripts may set; tutorial runs use far less.
static constexpr float MAX_BOUNCE_BOOST_SCALE = 2.0f;
// Bounce faces: steeper than walkable ground (normal z 0.7) and not so steep that
// the engine's step-down gate rejects them (normal z 0.3).
static constexpr float MIN_BOUNCE_FACE_NORMAL_Z = 0.3f;
static constexpr float MIN_WALKABLE_NORMAL_Z = 0.7f;
// Jump_ClampVelocity's smallest room below the jump line; with less it stops
// the rise instead of capping it.
static constexpr float MIN_ROOM_BELOW_JUMP_LINE = 0.1f;
// Pmove keeps the velocity when the distance moved in a command is at least
// half of what the velocity would give: (distance / frame time)^2 >= 0.25 v^2.
static constexpr float END_OF_COMMAND_SPEED_FRACTION_SQUARED = 0.25f;
// A bounce velocity waits for the player's next command. A later command (after
// a lag gap) no longer belongs to that contact, so the velocity is dropped.
static constexpr int MAX_BOUNCE_START_DELAY_MS = 100;

struct BounceAssistClient
{
    float boostScale;
    bool easierBounce;
    // Velocity when the current PM_StepSlideMove started, before any contact
    // with the face; only valid for the command time beside it.
    bool hasMoveStart;
    int moveStartCommandTime;
    float moveStartVelocity[3];
    // The stepped path projected the velocity along a bounce face in this move;
    // it is a bounce only if the stepped path is then kept.
    bool steppedRedirectPending;
    // A stock bounce of this command time and the velocity it left with.
    bool hasStockBounce;
    int stockBounceCommandTime;
    float stockBounceVelocity[3];
    // The velocity a bounce found at a contact starts with in the next command.
    bool hasBounceStart;
    int bounceStartContactTime;
    float bounceStartVelocity[3];
};

static BounceAssistClient bounceClients[MAX_CLIENTS];

// What the bounce face contact that ends a jump was (see the top of this file).
enum class JumpEndingContact
{
    // Not redirected upward along the face: a slide along it or a fall onto it.
    NoBounce,
    // A stock bounce that Pmove cut at the end of the command to the distance
    // the player moved, because the face stopped them.
    WeakHop,
    // Rises along the face: a stock bounce, or one a tutorial assist starts.
    Bounce,
};

// Followed for every player, assisted or not.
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

static BounceAssistClient *assistedClient(const playerState_t *playerState)
{
    if (!playerState || !isValidClientNum(playerState->clientNum))
    {
        return nullptr;
    }
    BounceAssistClient &state = bounceClients[playerState->clientNum];
    bool assisted = state.easierBounce || state.boostScale != STOCK_BOUNCE_BOOST_SCALE;
    if (!assisted)
    {
        return nullptr;
    }
    return &state;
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
// face and rising, this move was a stock bounce (the assists below use the
// same rule; a slide still falls along the face).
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

static void setBounceStart(BounceAssistClient &state, const float *velocity, int contactTime)
{
    state.hasBounceStart = true;
    state.bounceStartContactTime = contactTime;
    for (int axis = 0; axis < 3; ++axis)
    {
        state.bounceStartVelocity[axis] = velocity[axis] * state.boostScale;
    }
}

// Gives the player the velocity of the bounce found at the previous command's
// contact, if it still belongs to it: the very next command, still in the air.
static void startBounceVelocity(BounceAssistClient &state, playerState_t *playerState,
                                int commandTime)
{
    if (!state.hasBounceStart)
    {
        return;
    }
    state.hasBounceStart = false;
    int delayMs = commandTime - state.bounceStartContactTime;
    bool stillInAir = playerState->groundEntityNum == ENTITYNUM_NONE &&
                      playerState->pm_type == NORMAL_MOVEMENT_TYPE;
    if (delayMs <= 0 || delayMs > MAX_BOUNCE_START_DELAY_MS || !stillInAir)
    {
        return;
    }
    for (int axis = 0; axis < 3; ++axis)
    {
        playerState->velocity[axis] = state.bounceStartVelocity[axis];
    }
}

extern "C" void opencj_bounceInitClient(int clientNum)
{
    if (!isValidClientNum(clientNum))
    {
        return;
    }
    BounceAssistClient &state = bounceClients[clientNum];
    state = BounceAssistClient();
    state.boostScale = STOCK_BOUNCE_BOOST_SCALE;
    contactClients[clientNum] = BounceContactClient();
}

// Forgets the current move, any bounce velocity still waiting for the next
// command and any contact not yet reported, keeping the player's assist
// settings: a spawn, load or teleport must never start with the velocity or
// the report of a bounce from before it.
extern "C" void opencj_bounceResetClient(int clientNum)
{
    if (!isValidClientNum(clientNum))
    {
        return;
    }
    BounceAssistClient &state = bounceClients[clientNum];
    float boostScale = state.boostScale;
    bool easierBounce = state.easierBounce;
    state = BounceAssistClient();
    state.boostScale = boostScale;
    state.easierBounce = easierBounce;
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
    BounceAssistClient *state = assistedClient(movementContext->ps);
    if (!state)
    {
        return;
    }
    playerState_t *playerState = movementContext->ps;
    startBounceVelocity(*state, playerState, movementContext->cmd.serverTime);
    state->hasStockBounce = false;
    state->hasMoveStart = true;
    state->moveStartCommandTime = movementContext->cmd.serverTime;
    for (int axis = 0; axis < 3; ++axis)
    {
        state->moveStartVelocity[axis] = playerState->velocity[axis];
    }
    state->steppedRedirectPending = false;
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

    BounceAssistClient *state = assistedClient(movementContext->ps);
    if (!state || !isJumping(movementContext->ps) || !isBounceFace(planeNormal))
    {
        return;
    }
    bool redirected = velocityOut[0] != velocityBefore[0] || velocityOut[1] != velocityBefore[1] ||
                      velocityOut[2] != velocityBefore[2];
    if (redirected)
    {
        state->steppedRedirectPending = true;
    }
}

// The stepped path of a jump was kept and its upward speed capped: when that
// path was redirected along a bounce face and rises, this was a stock bounce.
// A slide (still falling along the face) is not a bounce.
extern "C" void __attribute__((force_align_arg_pointer))
OpenCJ_SteppedJumpKept(pmove_t *movementContext)
{
    opencj_jumpStatsSteppedJumpKept(movementContext);
    noteSteppedJumpKept(movementContext);
    BounceAssistClient *state = assistedClient(movementContext->ps);
    if (!state)
    {
        return;
    }
    playerState_t *playerState = movementContext->ps;
    int commandTime = movementContext->cmd.serverTime;
    bool redirectedThisMove = state->steppedRedirectPending && state->hasMoveStart &&
                              state->moveStartCommandTime == commandTime;
    state->steppedRedirectPending = false;
    if (!redirectedThisMove || playerState->velocity[2] <= 0)
    {
        return;
    }
    state->hasStockBounce = true;
    state->stockBounceCommandTime = commandTime;
    for (int axis = 0; axis < 3; ++axis)
    {
        state->stockBounceVelocity[axis] = playerState->velocity[axis];
    }
    // Usually the ground trace below refines this; it starts the boost even if
    // that trace no longer finds the face.
    if (state->boostScale != STOCK_BOUNCE_BOOST_SCALE)
    {
        setBounceStart(*state, playerState->velocity, commandTime);
    }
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

static float roomBelowJumpLine(playerState_t *playerState)
{
    return playerState->jumpOriginZ + Jump_GetHeight(playerState) - playerState->origin[2];
}

// Jump_ClampVelocity's cap: the upward speed that just reaches the jump line.
static float maxUpSpeedBelowJumpLine(const playerState_t *playerState, float room)
{
    return sqrtf(2.0f * room * (float)playerState->gravity);
}

// The velocity a stock bounce would leave with from the start velocity, without
// the projection's fall speed condition: horizontal speed into the face becomes
// upward speed along it, the total speed is kept, and the upward speed is capped
// at the jump line. Returns false when the player does not move into the face.
static bool addedBounceVelocity(const playerState_t *playerState, const float *startVelocity,
                                const float *planeNormal, float room, float *bounceVelocity)
{
    float horizontalSpeedSquared =
        startVelocity[0] * startVelocity[0] + startVelocity[1] * startVelocity[1];
    if (horizontalSpeedSquared <= 0)
    {
        return false;
    }
    float alongFaceUpSpeed =
        -(startVelocity[0] * planeNormal[0] + startVelocity[1] * planeNormal[1]) / planeNormal[2];
    if (alongFaceUpSpeed <= 0)
    {
        return false;
    }
    // The stock projection keeps the speed, but redirects a fall only when that
    // lowers it (scale below 1); a faster fall is not redirected at all. Capping
    // the scale at 1 gives such a fall the bounce of the fastest fall stock still
    // redirects, so the extra fall speed never turns into horizontal speed.
    float totalSpeedSquared = horizontalSpeedSquared + startVelocity[2] * startVelocity[2];
    float redirectedSpeedSquared = horizontalSpeedSquared + alongFaceUpSpeed * alongFaceUpSpeed;
    float keepSpeedScale = fminf(1.0f, sqrtf(totalSpeedSquared / redirectedSpeedSquared));
    bounceVelocity[0] = startVelocity[0] * keepSpeedScale;
    bounceVelocity[1] = startVelocity[1] * keepSpeedScale;
    bounceVelocity[2] = alongFaceUpSpeed * keepSpeedScale;

    bounceVelocity[2] = fminf(bounceVelocity[2], maxUpSpeedBelowJumpLine(playerState, room));
    return true;
}

// A stock bounce in this command: keep its boosted velocity for the next
// command, unless Pmove is about to cut it to a weak hop. Only easier bounce
// turns a weak hop into a bounce, with the height cap applied: Jump_ClampVelocity
// skips it when the stepped path ends no higher than the plain slide.
static void refineStockBounce(BounceAssistClient &state, playerState_t *playerState,
                              const pml_t *movementFrame, int commandTime)
{
    bool weakHop = willLowerVelocity(playerState, movementFrame);
    if (!weakHop)
    {
        if (state.boostScale != STOCK_BOUNCE_BOOST_SCALE)
        {
            setBounceStart(state, state.stockBounceVelocity, commandTime);
        }
        return;
    }
    state.hasBounceStart = false;
    float room = roomBelowJumpLine(playerState);
    if (!state.easierBounce || room < MIN_ROOM_BELOW_JUMP_LINE)
    {
        return;
    }
    float bounceVelocity[3] = {state.stockBounceVelocity[0], state.stockBounceVelocity[1],
                               state.stockBounceVelocity[2]};
    bounceVelocity[2] = fminf(bounceVelocity[2], maxUpSpeedBelowJumpLine(playerState, room));
    setBounceStart(state, bounceVelocity, commandTime);
}

static void applyAssistsAtSteepContact(pmove_t *movementContext, pml_t *movementFrame)
{
    BounceAssistClient *state = assistedClient(movementContext->ps);
    if (!state)
    {
        return;
    }
    playerState_t *playerState = movementContext->ps;
    int commandTime = movementContext->cmd.serverTime;
    // Only the ground trace after this command's own move: its start velocity
    // is the one that met the face. It is the last use of that move.
    bool hasStartOfThisMove = state->hasMoveStart && state->moveStartCommandTime == commandTime;
    state->hasMoveStart = false;
    if (!hasStartOfThisMove || !isJumping(playerState))
    {
        return;
    }
    if (state->hasStockBounce && state->stockBounceCommandTime == commandTime)
    {
        refineStockBounce(*state, playerState, movementFrame, commandTime);
        return;
    }
    const float *planeNormal = movementFrame->groundTrace.normal;
    if (!state->easierBounce || !isBounceFace(planeNormal))
    {
        return;
    }
    // Like a stock bounce, only below the jump line.
    float room = roomBelowJumpLine(playerState);
    if (room < MIN_ROOM_BELOW_JUMP_LINE)
    {
        return;
    }
    float bounceVelocity[3];
    if (addedBounceVelocity(playerState, state->moveStartVelocity, planeNormal, room,
                            bounceVelocity))
    {
        setBounceStart(*state, bounceVelocity, commandTime);
    }
}

// Whether a tutorial assist starts a bounce velocity in the next command
// because of this contact.
static bool hasAssistedBounceStart(int clientNum, int contactTime)
{
    const BounceAssistClient &state = bounceClients[clientNum];
    return state.hasBounceStart && state.bounceStartContactTime == contactTime;
}

static JumpEndingContact sortJumpEndingContact(const playerState_t *playerState,
                                               const pml_t *movementFrame, int commandTime,
                                               bool stockBounceThisMove)
{
    if (hasAssistedBounceStart(playerState->clientNum, commandTime))
    {
        return JumpEndingContact::Bounce;
    }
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
    JumpEndingContact sorted =
        sortJumpEndingContact(playerState, movementFrame, commandTime, stockBounceThisMove);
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
    applyAssistsAtSteepContact(movementContext, movementFrame);
    // After the assists, so that a bounce one of them starts here counts.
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

extern "C" bool opencj_bounceSetBoostScale(int clientNum, float boostScale)
{
    // Written as a range check so that NaN is rejected too.
    bool isValidScale = boostScale >= STOCK_BOUNCE_BOOST_SCALE && boostScale <= MAX_BOUNCE_BOOST_SCALE;
    if (!isValidClientNum(clientNum) || !isValidScale)
    {
        return false;
    }
    bounceClients[clientNum].boostScale = boostScale;
    return true;
}

extern "C" bool opencj_bounceSetEasier(int clientNum, bool enabled)
{
    if (!isValidClientNum(clientNum))
    {
        return false;
    }
    bounceClients[clientNum].easierBounce = enabled;
    return true;
}

// GSC: self setBounceBoost(<scale>). Sets the factor this player's velocity is
// multiplied by after a bounce (stock 1). Returns false and keeps the current
// factor when the scale is outside 1..MAX_BOUNCE_BOOST_SCALE.
extern "C" void Gsc_Bounce_SetBoost(int clientNum)
{
    float boostScale = 0;
    if (!stackGetParams("f", &boostScale))
    {
        stackError("setBounceBoost(scale) argument is undefined or has a wrong type");
        stackPushUndefined();
        return;
    }
    stackPushBool(opencj_bounceSetBoostScale(clientNum, boostScale) ? qtrue : qfalse);
}

extern "C" void Gsc_Bounce_GetBoost(int clientNum)
{
    if (!isValidClientNum(clientNum))
    {
        stackPushFloat(STOCK_BOUNCE_BOOST_SCALE);
        return;
    }
    stackPushFloat(bounceClients[clientNum].boostScale);
}

// GSC: self setEasierBounce(<enabled>). Switches easier bounce for this player.
extern "C" void Gsc_Bounce_SetEasier(int clientNum)
{
    int enabled = 0;
    if (!stackGetParams("i", &enabled))
    {
        stackError("setEasierBounce(enabled) argument is undefined or has a wrong type");
        stackPushUndefined();
        return;
    }
    stackPushBool(opencj_bounceSetEasier(clientNum, enabled != 0) ? qtrue : qfalse);
}

extern "C" void Gsc_Bounce_IsEasier(int clientNum)
{
    bool easierBounce = isValidClientNum(clientNum) && bounceClients[clientNum].easierBounce;
    stackPushBool(easierBounce ? qtrue : qfalse);
}

#endif
