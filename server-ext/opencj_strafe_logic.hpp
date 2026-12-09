#ifndef OPENCJ_STRAFE_LOGIC_HPP
#define OPENCJ_STRAFE_LOGIC_HPP
#include <math.h>
#include <string.h>

// These flag values are also returned by the strafeTransition GSC function.
enum CJ_StrafeTransitionFlags {
    CJ_STRAFE_PHASE_SWITCH = 1,
    CJ_STRAFE_HALFBEAT = 2,
    CJ_STRAFE_BACKWARD = 4
};

// A long command gap no longer describes one continuous strafe.
static constexpr int CJ_STRAFE_MAX_COMMAND_GAP_MS = 250;
static constexpr float CJ_HALFBEAT_SPEED_TOLERANCE = 0.0001f;
// A halfbeat link from a diagonal to the opposite single key survives short
// inputs in between: at a key switch an overlap (W+A -> W+D -> D) or a gap
// lasts a few commands. Holding an input that ends the strafe for this long
// breaks the link. Each of those inputs gains nothing at the view a halfbeat
// phase uses, so breaking the link on purpose costs this much acceleration
// time per phase and stays slower than fullbeat.
static constexpr int CJ_HALFBEAT_LINK_BREAK_MS = 100;

inline int CJ_InputSign(int value)
{
    return (value > 0) - (value < 0);
}

// Compare key directions and return the phase flags. Adjacent directions
// (WA -> A, WA -> W) are adjustments, not phase switches.
inline int CJ_StrafeTransition(int anchorForward, int anchorRight, int forward, int right)
{
    anchorForward = CJ_InputSign(anchorForward);
    anchorRight = CJ_InputSign(anchorRight);
    forward = CJ_InputSign(forward);
    right = CJ_InputSign(right);
    const bool missingDirection = (!anchorForward && !anchorRight) || (!forward && !right);
    const bool adjacentDirection = anchorForward * forward + anchorRight * right > 0;
    if (missingDirection || adjacentDirection) {
        return 0;
    }

    int flags = CJ_STRAFE_PHASE_SWITCH;
    const bool oppositeSingleKey = !forward && right && anchorForward && anchorRight == -right;
    if (oppositeSingleKey) {
        flags |= CJ_STRAFE_HALFBEAT;
        if (anchorForward < 0) {
            flags |= CJ_STRAFE_BACKWARD;
        }
    }
    return flags;
}

enum CJ_StrafeSide {
    CJ_STRAFE_SIDE_LEFT = 0,
    CJ_STRAFE_SIDE_RIGHT = 1,
    CJ_STRAFE_SIDE_COUNT = 2
};

inline int CJ_StrafeSideIndex(int rightSign)
{
    if (rightSign > 0) {
        return CJ_STRAFE_SIDE_RIGHT;
    }
    return CJ_STRAFE_SIDE_LEFT;
}

struct CJ_StrafeState {
    bool valid;
    bool airborne;
    int forward;
    int right;
    int inputStartMs;
    // Forward sign (1 for W, -1 for S) of the latest diagonal on each side that
    // still links to a single key on the other side; 0 when there is none.
    int diagonalForwardBySide[CJ_STRAFE_SIDE_COUNT];
    int halfbeatForward;
    int commandTimeMs;
    // Horizontal speed the halfbeat limit removed since the last landing.
    float removedSpeedThisFlight;
};

inline void CJ_ResetStrafe(CJ_StrafeState &state)
{
    memset(&state, 0, sizeof(state));
}

// Break the halfbeat links that the current input ends once it has been held
// for CJ_HALFBEAT_LINK_BREAK_MS. W or S alone breaks nothing: it can still gain
// speed at the halfbeat view, so treating it as a break would let it carry a
// halfbeat phase past the limit.
inline void CJ_BreakHalfbeatLinks(CJ_StrafeState &state)
{
    if (!state.right) {
        if (!state.forward) {
            state.diagonalForwardBySide[CJ_STRAFE_SIDE_LEFT] = 0;
            state.diagonalForwardBySide[CJ_STRAFE_SIDE_RIGHT] = 0;
        }
        return;
    }
    const int inputSide = CJ_StrafeSideIndex(state.right);
    const int otherSide = CJ_StrafeSideIndex(-state.right);
    if (state.forward) {
        // A held diagonal (W+D) ends the link from the other diagonal (W+A) to
        // the single key on its own side (D): that is a fullbeat phase.
        state.diagonalForwardBySide[otherSide] = 0;
    } else {
        // A held single key (A) after a diagonal on its own side (W+A) starts
        // invert strafing; the next opposite key (D) is not a halfbeat phase.
        state.diagonalForwardBySide[inputSide] = 0;
    }
}

// Track the keys of one movement sequence and decide whether the current
// single-key input is a halfbeat phase: an A or D whose opposite diagonal
// (W+D or W+A, or the S variants) is still linked to it. Links carry over from
// the ground into a jump, so a prestrafe diagonal counts. A landing, a rewind
// or a command gap starts a new sequence so an old strafe cannot affect a new
// jump.
inline void CJ_UpdateStrafe(CJ_StrafeState &state, int forward, int right, bool airborne,
                            int commandTimeMs)
{
    const int forwardSign = CJ_InputSign(forward);
    const int rightSign = CJ_InputSign(right);
    const bool commandGap =
        state.valid && (commandTimeMs < state.commandTimeMs ||
                        commandTimeMs - state.commandTimeMs > CJ_STRAFE_MAX_COMMAND_GAP_MS);
    const bool landed = state.valid && state.airborne && !airborne;
    if (!state.valid || commandGap || landed) {
        CJ_ResetStrafe(state);
        state.valid = true;
        state.forward = forwardSign;
        state.right = rightSign;
        state.inputStartMs = commandTimeMs;
    }

    if (forwardSign != state.forward || rightSign != state.right) {
        state.forward = forwardSign;
        state.right = rightSign;
        state.inputStartMs = commandTimeMs;
    }
    if (commandTimeMs - state.inputStartMs >= CJ_HALFBEAT_LINK_BREAK_MS) {
        CJ_BreakHalfbeatLinks(state);
    }

    // A diagonal links at once, however briefly it is held, so short diagonal
    // phases cannot avoid the limit.
    const bool diagonal = forwardSign && rightSign;
    if (diagonal) {
        state.diagonalForwardBySide[CJ_StrafeSideIndex(rightSign)] = forwardSign;
    }
    const bool singleKey = !forwardSign && rightSign;
    state.halfbeatForward = 0;
    if (singleKey) {
        state.halfbeatForward = state.diagonalForwardBySide[CJ_StrafeSideIndex(-rightSign)];
    }
    state.commandTimeMs = commandTimeMs;
    state.airborne = airborne;
}

// Compare actual acceleration with the engine's fullbeat result. Preserve
// pre-existing momentum, actual steering direction and all vertical velocity.
// Non-finite speeds leave the input velocity unchanged and report no correction.
inline float CJ_CapHalfbeatGain(const float *priorVelocity, const float *referenceVelocity,
                                float *actualVelocity)
{
    const float priorSpeed = hypotf(priorVelocity[0], priorVelocity[1]);
    const float allowedSpeed =
        fmaxf(priorSpeed, hypotf(referenceVelocity[0], referenceVelocity[1]));
    const float actualSpeed = hypotf(actualVelocity[0], actualVelocity[1]);
    const bool finiteSpeeds =
        isfinite(priorSpeed) && isfinite(allowedSpeed) && isfinite(actualSpeed);
    if (!finiteSpeeds || actualSpeed <= allowedSpeed + CJ_HALFBEAT_SPEED_TOLERANCE ||
        actualSpeed <= 0) {
        return 0;
    }

    const float speedScale = allowedSpeed / actualSpeed;
    actualVelocity[0] *= speedScale;
    actualVelocity[1] *= speedScale;
    return actualSpeed - allowedSpeed;
}
#endif
