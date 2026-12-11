#ifndef OPENCJ_FPS_STABILITY_HPP
#define OPENCJ_FPS_STABILITY_HPP
#include <string.h>

///
/// FPS stability: how much of a client's recent play time ran at its FPS cap.
///
/// The scoreboard shows it so a player whose PC cannot hold its com_maxfps (for
/// example because of a very high mouse polling rate) can see that it stutters.
/// It is display information only and never changes runs or FPS categories.
///
/// CoD4 clients run whole-millisecond frames. The client's frame limiter waits
/// 1000 / com_maxfps milliseconds, rounded down, so 333 FPS is 3 ms, 250 is 4 ms
/// and 125 is 8 ms. A frame counts as on time when it is at most 1 ms longer than
/// that: on every snapshot an honest client nudges its clock by 1 ms, which makes
/// one isolated frame 1 ms long (see opencj_fps_evidence.hpp). A longer frame means
/// the client did not finish the frame in time, which the player sees as a stutter.
///
/// The share is weighted by time, so a 20 ms stutter counts as 20 ms that did not
/// run at the cap rather than as one frame among hundreds.
///

static constexpr int FPS_STABILITY_UNAVAILABLE = -1;
// The scoreboard refreshes once a second; ten seconds keeps the value readable
// while still showing a stutter that started a few seconds ago.
static constexpr int FPS_STABILITY_WINDOW_SECONDS = 10;
// Less measured time than this gives a noisy share right after connecting.
static constexpr int FPS_STABILITY_MIN_MEASURED_MS = 2000;
// One honest clock nudge per snapshot, see the summary above.
static constexpr int FPS_STABILITY_NUDGE_TOLERANCE_MS = 1;
// Gaps this long are pauses (loading, vid_restart, a stalled connection), not
// frame rate. Counting them would hide the frame rate for the whole window.
static constexpr int FPS_STABILITY_MAX_COUNTED_FRAME_MS = 500;
// Frames rendered just before an FPS change can reach the server after the new
// com_maxfps does, because the client sends the changed setting in its next
// packet. 100 packets a second plus resent commands stay well within this.
static constexpr int FPS_STABILITY_CAP_CHANGE_GRACE_MS = 250;
static constexpr int MILLISECONDS_PER_SECOND = 1000;
static constexpr int FPS_STABILITY_FULL_PERCENT = 100;

// Measured play time of one second of command time.
struct FPSStabilitySecond {
    int second;
    int measuredMs;
    int onTimeMs;
};

struct FPSStability {
    // The cap's frame time, or 0 when the client reports no usable com_maxfps.
    int capFrameMs;
    // The cap before the latest change, still accepted for a short grace time.
    int previousCapFrameMs;
    int capChangedAtCommandMs;
    bool hasPreviousCommandTime;
    int previousCommandTimeMs;
    FPSStabilitySecond seconds[FPS_STABILITY_WINDOW_SECONDS];
};

// The frame time a client capped at maxFPS aims for, or 0 when the cap does not
// limit frames (0 or negative means unlimited in CoD4).
inline int FPS_StabilityCapFrameMs(int maxFPS)
{
    if (maxFPS <= 0) {
        return 0;
    }
    const int capFrameMs = MILLISECONDS_PER_SECOND / maxFPS;
    if (capFrameMs < 1) {
        // Commands carry whole milliseconds, so no frame is shorter than 1 ms.
        return 1;
    }
    return capFrameMs;
}

inline void FPS_ClearStability(FPSStability &stability)
{
    memset(&stability, 0, sizeof(stability));
}

// Forget measured frames, for example for a new client in the slot, but keep the
// current cap: the engine reads the new client's settings before the client is
// set up. The previous cap's grace time belonged to the earlier frames.
inline void FPS_ResetStabilityMeasurement(FPSStability &stability)
{
    stability.previousCapFrameMs = 0;
    stability.capChangedAtCommandMs = 0;
    stability.hasPreviousCommandTime = false;
    stability.previousCommandTimeMs = 0;
    memset(stability.seconds, 0, sizeof(stability.seconds));
}

// Apply the client's reported com_maxfps. Frames that suit the previous cap keep
// counting as on time for a short grace time after a change.
inline void FPS_SetStabilityCap(FPSStability &stability, int maxFPS)
{
    const int capFrameMs = FPS_StabilityCapFrameMs(maxFPS);
    if (capFrameMs == stability.capFrameMs) {
        return;
    }
    stability.previousCapFrameMs = stability.capFrameMs;
    stability.capFrameMs = capFrameMs;
    stability.capChangedAtCommandMs = stability.previousCommandTimeMs;
}

inline bool FPS_IsFrameOnTimeForCap(int frameMs, int capFrameMs)
{
    return capFrameMs > 0 && frameMs <= capFrameMs + FPS_STABILITY_NUDGE_TOLERANCE_MS;
}

inline bool FPS_IsStabilityFrameOnTime(const FPSStability &stability, int frameMs,
                                       int commandTimeMs)
{
    if (FPS_IsFrameOnTimeForCap(frameMs, stability.capFrameMs)) {
        return true;
    }
    const bool withinCapChangeGrace =
        commandTimeMs - stability.capChangedAtCommandMs <= FPS_STABILITY_CAP_CHANGE_GRACE_MS;
    return withinCapChangeGrace && FPS_IsFrameOnTimeForCap(frameMs, stability.previousCapFrameMs);
}

// The bucket for this second, emptied first when it still holds an older second.
inline FPSStabilitySecond &FPS_StabilitySecondFor(FPSStability &stability, int second)
{
    int slot = second % FPS_STABILITY_WINDOW_SECONDS;
    if (slot < 0) {
        slot += FPS_STABILITY_WINDOW_SECONDS;
    }
    FPSStabilitySecond &bucket = stability.seconds[slot];
    if (bucket.second != second) {
        bucket.second = second;
        bucket.measuredMs = 0;
        bucket.onTimeMs = 0;
    }
    return bucket;
}

// Measure one movement command of the client. commandTimeMs is the command's
// server time; the difference to the previous command is the client's frame time.
inline void FPS_ObserveStabilityCommand(FPSStability &stability, int commandTimeMs)
{
    if (!stability.hasPreviousCommandTime) {
        stability.hasPreviousCommandTime = true;
        stability.previousCommandTimeMs = commandTimeMs;
        return;
    }
    const int frameMs = commandTimeMs - stability.previousCommandTimeMs;
    stability.previousCommandTimeMs = commandTimeMs;
    if (frameMs <= 0) {
        // A map start or spawn sets the time back; there is no frame to measure.
        return;
    }
    if (frameMs > FPS_STABILITY_MAX_COUNTED_FRAME_MS) {
        return;
    }
    if (stability.capFrameMs == 0) {
        return;
    }
    FPSStabilitySecond &bucket =
        FPS_StabilitySecondFor(stability, commandTimeMs / MILLISECONDS_PER_SECOND);
    bucket.measuredMs += frameMs;
    if (FPS_IsStabilityFrameOnTime(stability, frameMs, commandTimeMs)) {
        bucket.onTimeMs += frameMs;
    }
}

// The whole percentage of the last FPS_STABILITY_WINDOW_SECONDS before nowMs (server
// time) that ran on time, rounded down so 100 means no stutter at all. Returns
// FPS_STABILITY_UNAVAILABLE with less than FPS_STABILITY_MIN_MEASURED_MS measured,
// which includes a client that stopped sending commands.
inline int FPS_StabilityPercent(const FPSStability &stability, int nowMs)
{
    const int nowSecond = nowMs / MILLISECONDS_PER_SECOND;
    int measuredMs = 0;
    int onTimeMs = 0;
    for (const FPSStabilitySecond &bucket : stability.seconds) {
        // A client's command clock runs slightly ahead of or behind the server's.
        const bool isRecent = bucket.second > nowSecond - FPS_STABILITY_WINDOW_SECONDS &&
                              bucket.second <= nowSecond + 1;
        if (!isRecent) {
            continue;
        }
        measuredMs += bucket.measuredMs;
        onTimeMs += bucket.onTimeMs;
    }
    if (measuredMs < FPS_STABILITY_MIN_MEASURED_MS) {
        return FPS_STABILITY_UNAVAILABLE;
    }
    return onTimeMs * FPS_STABILITY_FULL_PERCENT / measuredMs;
}

#endif
