#ifndef OPENCJ_JUMPSTATS_LOGIC_HPP
#define OPENCJ_JUMPSTATS_LOGIC_HPP
#include <math.h>
#include <string.h>

///
/// Jump stats: how close one jump came to what the movement code allowed.
///
/// - Strafe efficiency: the horizontal speed each air frame gained, compared
///   with the most the engine's acceleration and per-axis velocity rounding
///   could have gained in that frame from the same velocity. Each strafe (a run
///   of frames with only the A side or only the D side held) gets its own share;
///   the jump's share also counts frames with no strafe key or both, so slow
///   switches show there.
/// - Bounce: the horizontal approach speed, its angle into the face (90 degrees
///   is head-on, 0 is along the face), and the rise the bounce gives compared
///   with the most it can give: the engine caps the upward speed at
///   sqrt(2 x gravity x room), room being the height left below the jump line.
///
/// Display information only; it never changes movement, runs or categories.
/// The engine side (opencj_jumpstats.cpp) gathers the numbers; these rules
/// only combine them, so they can be tested without a server.
///

static constexpr int JUMPSTATS_MAX_STRAFES = 16;
static constexpr int JUMPSTATS_UNAVAILABLE = -1;
// A strafe slot with no strafe in it (the jump had fewer strafes).
static constexpr int JUMPSTATS_NO_STRAFE = -2;
static constexpr int JUMPSTATS_FULL_PERCENT = 100;
// A jump's final strafe below this share is left out: it is usually cut short by
// a load right after it, and players do not want it counted.
static constexpr int JUMPSTATS_MIN_FINAL_STRAFE_PERCENT = 10;
// Jumping again at most this long after landing (command time) is a bunny hop: the
// chain is one jump, with its strafes across every hop and its newest bounce.
static constexpr int JUMPSTATS_BUNNY_HOP_MS = 100;
// A frame with less possible gain than this adds nothing worth comparing, for
// example at 500 or 1000 FPS, where no air acceleration survives the rounding.
static constexpr float JUMPSTATS_MIN_POSSIBLE_GAIN = 0.001f;
static constexpr float JUMPSTATS_DEGREES_PER_RADIAN = float(180.0 / M_PI);
// Below this the horizontal direction of a speed or face normal is meaningless.
static constexpr float JUMPSTATS_MIN_HORIZONTAL_LENGTH = 0.001f;

enum JumpStatsSide
{
    JUMPSTATS_SIDE_NONE = 0,
    JUMPSTATS_SIDE_LEFT = -1,
    JUMPSTATS_SIDE_RIGHT = 1
};

struct JumpStatsStrafe
{
    int side;
    float gainedSpeed;
    float possibleGain;
};

struct JumpStatsBounce
{
    bool happened;
    float approachSpeed;
    float approachAngleDegrees;
    // Upward speed after the bounce, the engine's cap for it and the upward
    // speed the redirect gave before that cap. capKnown is false when the
    // engine did not report the cap for this bounce; a known cap of 0 means
    // the contact was at the jump line, with no room left to rise.
    float upSpeed;
    bool capKnown;
    float capUpSpeed;
    float uncappedUpSpeed;
};

struct JumpStatsJump
{
    // Totals over every strafe frame together, the jump's average.
    float gainedSpeed;
    float possibleGain;
    // Strafes listed with their own numbers (at most JUMPSTATS_MAX_STRAFES) and
    // every strafe of the jump, listed or not.
    int strafeCount;
    int totalStrafeCount;
    // Side and totals of the newest strafe, listed or not.
    int lastSide;
    float lastStrafeGainedSpeed;
    float lastStrafePossibleGain;
    // Set once JumpStats_DropWeakFinalStrafe has looked at the newest strafe.
    bool finalStrafeChecked;
    // A bounce was recorded in the current hop of a bunny hop chain.
    bool hopBounced;
    JumpStatsStrafe strafes[JUMPSTATS_MAX_STRAFES];
    JumpStatsBounce bounce;
};

// The engine's rightmove is negative for A and positive for D; both keys give 0.
inline int JumpStats_SideFromRightMove(int rightMove)
{
    if (rightMove < 0) {
        return JUMPSTATS_SIDE_LEFT;
    }
    if (rightMove > 0) {
        return JUMPSTATS_SIDE_RIGHT;
    }
    return JUMPSTATS_SIDE_NONE;
}

inline void JumpStats_Begin(JumpStatsJump &jump)
{
    memset(&jump, 0, sizeof(jump));
}

// A takeoff this soon after the landing continues the jump as a bunny hop.
inline bool JumpStats_IsBunnyHop(int landingTime, int takeoffTime)
{
    const int groundMs = takeoffTime - landingTime;
    return groundMs >= 0 && groundMs <= JUMPSTATS_BUNNY_HOP_MS;
}

// After a landing the jump has ended once a bunny hop can no longer follow.
inline bool JumpStats_HasLandingEnded(int landingTime, int now)
{
    return now < landingTime || now - landingTime > JUMPSTATS_BUNNY_HOP_MS;
}

// The next hop of a bunny hop chain: it may record its own bounce, which then
// replaces the earlier hop's.
inline void JumpStats_ContinueChain(JumpStatsJump &jump)
{
    jump.hopBounced = false;
}

// Count one free-flight air frame: the horizontal speed before it, the best the
// frame could have reached and what it reached. A frame where the best was to
// add nothing still counts a loss against its strafe. Frames without a strafe
// side (no A or D, or both) are not counted: the average covers the strafes.
inline void JumpStats_AddAirFrame(JumpStatsJump &jump, int side, float speedBefore,
                                  float bestSpeed, float speedAfter)
{
    const float gainedSpeed = speedAfter - speedBefore;
    const float possibleGain = fmaxf(bestSpeed - speedBefore, 0.0f);
    if (side == JUMPSTATS_SIDE_NONE) {
        return;
    }
    jump.gainedSpeed += gainedSpeed;
    jump.possibleGain += possibleGain;
    const bool startsStrafe = jump.totalStrafeCount == 0 || jump.lastSide != side;
    if (startsStrafe) {
        jump.lastSide = side;
        jump.lastStrafeGainedSpeed = 0;
        jump.lastStrafePossibleGain = 0;
        jump.finalStrafeChecked = false;
        ++jump.totalStrafeCount;
    }
    jump.lastStrafeGainedSpeed += gainedSpeed;
    jump.lastStrafePossibleGain += possibleGain;
    if (startsStrafe) {
        if (jump.strafeCount >= JUMPSTATS_MAX_STRAFES) {
            // Later strafes still count towards the jump's own share.
            return;
        }
        JumpStatsStrafe &strafe = jump.strafes[jump.strafeCount];
        strafe.side = side;
        strafe.gainedSpeed = 0;
        strafe.possibleGain = 0;
        ++jump.strafeCount;
    }
    // The current strafe is listed only while no strafe has gone unlisted.
    if (jump.totalStrafeCount > jump.strafeCount) {
        return;
    }
    JumpStatsStrafe &strafe = jump.strafes[jump.strafeCount - 1];
    strafe.gainedSpeed += gainedSpeed;
    strafe.possibleGain += possibleGain;
}

// Whole percent of the possible gain that was gained, rounded down and kept
// within 0..100 (a loss shows 0). JUMPSTATS_UNAVAILABLE when nothing could gain.
inline int JumpStats_EfficiencyPercent(float gainedSpeed, float possibleGain)
{
    if (!(possibleGain >= JUMPSTATS_MIN_POSSIBLE_GAIN)) {
        return JUMPSTATS_UNAVAILABLE;
    }
    const float share = gainedSpeed / possibleGain;
    const float percent = floorf(fminf(fmaxf(share, 0.0f), 1.0f) * JUMPSTATS_FULL_PERCENT);
    return int(percent);
}

// When the jump ends: leave out its final strafe if that gained under
// JUMPSTATS_MIN_FINAL_STRAFE_PERCENT of what it could (or nothing could gain).
// Its frames come off the jump's share and it is no longer counted or listed.
// Only the final strafe is checked, once.
inline void JumpStats_DropWeakFinalStrafe(JumpStatsJump &jump)
{
    if (jump.totalStrafeCount == 0 || jump.finalStrafeChecked) {
        return;
    }
    jump.finalStrafeChecked = true;
    const int percent =
        JumpStats_EfficiencyPercent(jump.lastStrafeGainedSpeed, jump.lastStrafePossibleGain);
    if (percent >= JUMPSTATS_MIN_FINAL_STRAFE_PERCENT) {
        return;
    }
    jump.gainedSpeed -= jump.lastStrafeGainedSpeed;
    jump.possibleGain -= jump.lastStrafePossibleGain;
    // The final strafe is listed exactly when no strafe went unlisted.
    if (jump.totalStrafeCount == jump.strafeCount) {
        --jump.strafeCount;
    }
    --jump.totalStrafeCount;
}

// The listed strafe's efficiency (see JumpStats_EfficiencyPercent), or
// JUMPSTATS_NO_STRAFE for a slot beyond the listed strafes.
inline int JumpStats_StrafePercent(const JumpStatsJump &jump, int strafeIndex)
{
    if (strafeIndex < 0 || strafeIndex >= jump.strafeCount) {
        return JUMPSTATS_NO_STRAFE;
    }
    const JumpStatsStrafe &strafe = jump.strafes[strafeIndex];
    return JumpStats_EfficiencyPercent(strafe.gainedSpeed, strafe.possibleGain);
}

// A measured value as a whole number within 0..maxValue for the panel, so no
// speed, however large, infinite or not a number, can overflow the conversion
// or the panel's space. Not a number shows 0.
inline int JumpStats_DisplayValue(float value, int maxValue)
{
    if (!(value > 0)) {
        return 0;
    }
    if (!(value < float(maxValue))) {
        return maxValue;
    }
    return int(lroundf(value));
}

// Record the first bounce of the jump from the velocity going into the face, the
// face normal, the upward speed after the bounce, whether the engine reported
// its cap, that cap and the upward speed before it.
inline void JumpStats_SetBounce(JumpStatsJump &jump, const float *approachVelocity,
                                const float *faceNormal, float upSpeed, bool capKnown,
                                float capUpSpeed, float uncappedUpSpeed)
{
    // The engine bounces a jump once; a later hop of a chain may bounce again.
    if (jump.hopBounced) {
        return;
    }
    jump.hopBounced = true;
    JumpStatsBounce &bounce = jump.bounce;
    memset(&bounce, 0, sizeof(bounce));
    bounce.happened = true;
    bounce.approachSpeed = hypotf(approachVelocity[0], approachVelocity[1]);
    const float normalLength = hypotf(faceNormal[0], faceNormal[1]);
    bounce.approachAngleDegrees = 0;
    if (bounce.approachSpeed >= JUMPSTATS_MIN_HORIZONTAL_LENGTH &&
        normalLength >= JUMPSTATS_MIN_HORIZONTAL_LENGTH) {
        const float intoFace = fabsf(approachVelocity[0] * faceNormal[0] +
                                     approachVelocity[1] * faceNormal[1]) /
                               (bounce.approachSpeed * normalLength);
        bounce.approachAngleDegrees = asinf(fminf(intoFace, 1.0f)) * JUMPSTATS_DEGREES_PER_RADIAN;
    }
    bounce.upSpeed = upSpeed;
    bounce.capKnown = capKnown;
    bounce.capUpSpeed = capUpSpeed;
    bounce.uncappedUpSpeed = uncappedUpSpeed;
}

// A bounce the stepped path found, held until the contact that ends the jump
// in the same command shows whether it was real: Pmove may still cut it to a
// weak hop ("mini bounce") at the end of the command (server-ext/opencj_bounce.cpp).
struct JumpStatsPendingBounce
{
    bool held;
    int commandTime;
    float approachVelocity[3];
    float faceNormal[3];
    float upSpeed;
    bool capKnown;
    float capUpSpeed;
    float uncappedUpSpeed;
};

// Holds a bounce found in the command at commandTime, with the arguments of
// JumpStats_SetBounce; it replaces one held before.
inline void JumpStats_HoldBounce(JumpStatsPendingBounce &pending, int commandTime,
                                 const float *approachVelocity, const float *faceNormal,
                                 float upSpeed, bool capKnown, float capUpSpeed,
                                 float uncappedUpSpeed)
{
    pending.held = true;
    pending.commandTime = commandTime;
    memcpy(pending.approachVelocity, approachVelocity, sizeof(pending.approachVelocity));
    memcpy(pending.faceNormal, faceNormal, sizeof(pending.faceNormal));
    pending.upSpeed = upSpeed;
    pending.capKnown = capKnown;
    pending.capUpSpeed = capUpSpeed;
    pending.uncappedUpSpeed = uncappedUpSpeed;
}

// The contact that ends the jump in the command at commandTime: records that
// command's held bounce when the contact was a real bounce, and forgets the
// held bounce either way. A weak hop leaves an earlier hop's bounce in place.
inline void JumpStats_SettleBounce(JumpStatsJump &jump, JumpStatsPendingBounce &pending,
                                   int commandTime, bool realBounce)
{
    const bool heldThisCommand = pending.held && pending.commandTime == commandTime;
    pending.held = false;
    if (!heldThisCommand || !realBounce) {
        return;
    }
    JumpStats_SetBounce(jump, pending.approachVelocity, pending.faceNormal, pending.upSpeed,
                        pending.capKnown, pending.capUpSpeed, pending.uncappedUpSpeed);
}

// The rise the bounce gives above the contact point as whole percent of the most
// it can give, rounded down. With gravity g a rise is v^2 / 2g, so the share of
// the rise is the square of the share of the capped upward speed. The frame rate
// during the rise changes the real peak a little (see the movement reference);
// this compares what the bounce itself gave.
inline int JumpStats_BounceHeightPercent(const JumpStatsBounce &bounce)
{
    if (!bounce.happened || !bounce.capKnown) {
        return JUMPSTATS_UNAVAILABLE;
    }
    if (!(bounce.capUpSpeed > 0)) {
        return 0;
    }
    const float speedShare = fminf(fmaxf(bounce.upSpeed, 0.0f), bounce.capUpSpeed) / bounce.capUpSpeed;
    return int(floorf(speedShare * speedShare * JUMPSTATS_FULL_PERCENT));
}

// Upward speed the cap took off the bounce, 0 when it did not cap.
inline float JumpStats_BounceSpeedOverCap(const JumpStatsBounce &bounce)
{
    if (!bounce.happened || !bounce.capKnown) {
        return 0;
    }
    return fmaxf(bounce.uncappedUpSpeed - bounce.capUpSpeed, 0.0f);
}

#endif
