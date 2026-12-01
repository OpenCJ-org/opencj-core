#ifndef OPENCJ_FPS_EVIDENCE_HPP
#define OPENCJ_FPS_EVIDENCE_HPP
#include <string.h>

///
/// Per-frame evidence that a client ran faster than its run's FPS category allows.
///
/// Hax FPS only has to be used for a few frames to help, for example while gliding
/// up a bounce. An average over many frames, or a value that must persist, misses
/// that. These rules therefore look at single frames, but need several of them:
/// an honest client may make one odd short frame when it corrects its estimate of
/// the server time after lag (assumed from the Quake 3 lineage, not measured for
/// CoD4 clients).
///
/// The frame time is the time the engine simulated for one movement command. CoD4
/// clients run whole milliseconds: 125 FPS = 8 ms, 142 = 7, 167 = 6, 200 = 5,
/// 250 = 4, 333 = 3, 500 = 2, 1000 = 1. A client capped at 125 never runs a frame
/// shorter than 8 ms; a weak PC only makes frames longer. A client capped at 250 or
/// 333 that cannot keep up makes 5-7 ms frames, exactly like 142/167/200, so those
/// count in a mix run only after a clean step away from a steady cap.
///
/// Rules agreed with the owner:
/// - Faster than 125: 3 frames shorter than 8 ms within 0.1 s. If any of those three
///   is a 250/333 frame (3 or 4 ms), they prove mix; otherwise hax.
/// - Faster than mix: 3 frames of 2 ms or less within 0.1 s prove hax.
/// - Step to a hax value: at least 5 of the previous 8 frames exactly 3, 4 or 8 ms
///   (one of these values), then 3 frames in a row of 5-7 ms prove hax.
///

// The FPS category that the evidence proves for a run that is still 125.
// Scripts receive these values; keep them in step with server-gsc/opencj/fps.gsc.
enum FastFrameMode {
    FAST_FRAMES_NONE = 0,
    FAST_FRAMES_MIX = 1,
    FAST_FRAMES_HAX = 2
};

// Everything proven since the reports were last re-armed.
struct FastFrameReport {
    FastFrameMode modeFor125Run;
    bool haxForMixRun;
};

static constexpr int FRAME_MS_125 = 8;
static constexpr int FRAME_MS_250 = 4;
static constexpr int FRAME_MS_333 = 3;
static constexpr int FASTEST_HAX_VALUE_FRAME_MS = 5; // 200 FPS
static constexpr int SLOWEST_HAX_VALUE_FRAME_MS = 7; // 142 FPS
static constexpr int SLOWEST_BEYOND_MIX_FRAME_MS = 2; // 500 FPS; 1000 FPS is 1 ms
static constexpr int FAST_FRAME_BURST_COUNT = 3;
static constexpr int FAST_FRAME_BURST_WINDOW_MS = 100;
static constexpr int STEADY_HISTORY_FRAMES = 8;
static constexpr int STEADY_MIN_MATCHING_FRAMES = 5;
static constexpr int HAX_VALUE_STEP_FRAMES = 3;

// The newest few frames that were faster than a limit, oldest first from `next`.
struct FastFrameBurst {
    int endTimeMs[FAST_FRAME_BURST_COUNT];
    int frameMs[FAST_FRAME_BURST_COUNT];
    int count;
    int next;
};

struct FrameTimeEvidence {
    bool hasPreviousCommandTime;
    int previousCommandTimeMs;
    // The most recent frames of any length, used to see whether the client held a cap.
    int recentFrameMs[STEADY_HISTORY_FRAMES];
    int recentFrameCount;
    int recentFrameNext;
    FastFrameBurst fasterThan125;
    FastFrameBurst fasterThanMix;
    // Consecutive 5-7 ms frames, and whether the client held a cap just before them.
    int haxValueRunFrames;
    bool haxValueRunAfterSteady;
    // Reports are sent only when the evidence goes beyond what was already reported.
    FastFrameMode reportedModeFor125Run;
    bool reportedHaxForMixRun;
};

inline void FPS_ClearFrameEvidence(FrameTimeEvidence &evidence)
{
    memset(&evidence, 0, sizeof(evidence));
}

// Let the same evidence be reported again, for example after a load restored the
// run's FPS mode or a paused run resumed. Frame history is kept.
inline void FPS_RearmFastFrameReports(FrameTimeEvidence &evidence)
{
    evidence.reportedModeFor125Run = FAST_FRAMES_NONE;
    evidence.reportedHaxForMixRun = false;
}

// Forget the frames that a time discontinuity (a spawn, or not playing) separates
// from the next ones. The reported state is kept.
inline void FPS_BreakFrameSequence(FrameTimeEvidence &evidence)
{
    memset(&evidence.fasterThan125, 0, sizeof(evidence.fasterThan125));
    memset(&evidence.fasterThanMix, 0, sizeof(evidence.fasterThanMix));
    evidence.haxValueRunFrames = 0;
    evidence.haxValueRunAfterSteady = false;
}

// Stop measuring until the next command; the first one after this only sets the start.
inline void FPS_ForgetPreviousCommand(FrameTimeEvidence &evidence)
{
    evidence.hasPreviousCommandTime = false;
    FPS_BreakFrameSequence(evidence);
}

// Add one fast frame and return whether the newest FAST_FRAME_BURST_COUNT of them
// ended less than FAST_FRAME_BURST_WINDOW_MS apart. Strictly less, so an honest
// clock correction on every 50 ms snapshot (three frames 100 ms apart) passes.
inline bool FPS_AddBurstFrame(FastFrameBurst &burst, int endTimeMs, int frameMs)
{
    burst.endTimeMs[burst.next] = endTimeMs;
    burst.frameMs[burst.next] = frameMs;
    burst.next = (burst.next + 1) % FAST_FRAME_BURST_COUNT;
    if (burst.count < FAST_FRAME_BURST_COUNT) {
        ++burst.count;
    }
    if (burst.count < FAST_FRAME_BURST_COUNT) {
        return false;
    }
    const int oldestEndTimeMs = burst.endTimeMs[burst.next];
    return endTimeMs - oldestEndTimeMs < FAST_FRAME_BURST_WINDOW_MS;
}

// 250/333 frames among the burst mean the client may only be a weak PC capped at
// 250/333 that dipped, so the burst proves mix. Without them it proves hax.
inline FastFrameMode FPS_BurstModeFor125Run(const FastFrameBurst &burst)
{
    for (int index = 0; index < burst.count; ++index) {
        const int frameMs = burst.frameMs[index];
        if (frameMs == FRAME_MS_250 || frameMs == FRAME_MS_333) {
            return FAST_FRAMES_MIX;
        }
    }
    return FAST_FRAMES_HAX;
}

inline bool FPS_IsHaxValueFrame(int frameMs)
{
    return frameMs >= FASTEST_HAX_VALUE_FRAME_MS && frameMs <= SLOWEST_HAX_VALUE_FRAME_MS;
}

// A client that cannot hold its cap makes irregular frames, so it never counts as
// steady. One honest cap in the recent frames is at least 5 of 8 exact matches.
inline bool FPS_WasHoldingOneCap(const FrameTimeEvidence &evidence)
{
    if (evidence.recentFrameCount < STEADY_HISTORY_FRAMES) {
        return false;
    }
    const int capFrameMs[] = {FRAME_MS_333, FRAME_MS_250, FRAME_MS_125};
    for (int capFrame : capFrameMs) {
        int matchingFrames = 0;
        for (int index = 0; index < STEADY_HISTORY_FRAMES; ++index) {
            if (evidence.recentFrameMs[index] == capFrame) {
                ++matchingFrames;
            }
        }
        if (matchingFrames >= STEADY_MIN_MATCHING_FRAMES) {
            return true;
        }
    }
    return false;
}

// Must run before this frame is remembered, so steadiness describes the frames
// before the 5-7 ms run.
inline bool FPS_ObserveHaxValueStep(FrameTimeEvidence &evidence, int frameMs)
{
    if (!FPS_IsHaxValueFrame(frameMs)) {
        evidence.haxValueRunFrames = 0;
        return false;
    }
    if (evidence.haxValueRunFrames == 0) {
        evidence.haxValueRunAfterSteady = FPS_WasHoldingOneCap(evidence);
    }
    if (evidence.haxValueRunFrames < HAX_VALUE_STEP_FRAMES) {
        ++evidence.haxValueRunFrames;
    }
    return evidence.haxValueRunAfterSteady && evidence.haxValueRunFrames >= HAX_VALUE_STEP_FRAMES;
}

inline void FPS_RememberFrame(FrameTimeEvidence &evidence, int frameMs)
{
    evidence.recentFrameMs[evidence.recentFrameNext] = frameMs;
    evidence.recentFrameNext = (evidence.recentFrameNext + 1) % STEADY_HISTORY_FRAMES;
    if (evidence.recentFrameCount < STEADY_HISTORY_FRAMES) {
        ++evidence.recentFrameCount;
    }
}

// Record new evidence and return whether it goes beyond what was already reported.
// Reports only grow until re-armed, so a client cannot cause a callback per frame.
inline bool FPS_RaiseReport(FrameTimeEvidence &evidence, FastFrameMode modeFor125Run,
                            bool haxForMixRun, FastFrameReport &report)
{
    const bool raises125Run = modeFor125Run > evidence.reportedModeFor125Run;
    const bool raisesMixRun = haxForMixRun && !evidence.reportedHaxForMixRun;
    if (!raises125Run && !raisesMixRun) {
        return false;
    }
    if (raises125Run) {
        evidence.reportedModeFor125Run = modeFor125Run;
    }
    if (raisesMixRun) {
        evidence.reportedHaxForMixRun = true;
    }
    report.modeFor125Run = evidence.reportedModeFor125Run;
    report.haxForMixRun = evidence.reportedHaxForMixRun;
    return true;
}

// Observe the player's command time after the engine simulated one movement command.
// Returns true and fills `report` when the frames prove more than was reported so far.
inline bool FPS_ObserveCommandTime(FrameTimeEvidence &evidence, int commandTimeMs,
                                   FastFrameReport &report)
{
    if (!evidence.hasPreviousCommandTime) {
        evidence.hasPreviousCommandTime = true;
        evidence.previousCommandTimeMs = commandTimeMs;
        return false;
    }
    const int frameMs = commandTimeMs - evidence.previousCommandTimeMs;
    evidence.previousCommandTimeMs = commandTimeMs;
    if (frameMs == 0) {
        // No movement was simulated, for example when a command claiming to be from
        // the future was limited to the same time as the previous one.
        return false;
    }
    if (frameMs < 0) {
        // A spawn sets the time back; earlier fast frames must not join later ones.
        FPS_BreakFrameSequence(evidence);
        return false;
    }

    FastFrameMode modeFor125Run = FAST_FRAMES_NONE;
    bool haxForMixRun = false;
    if (frameMs < FRAME_MS_125 &&
        FPS_AddBurstFrame(evidence.fasterThan125, commandTimeMs, frameMs)) {
        modeFor125Run = FPS_BurstModeFor125Run(evidence.fasterThan125);
    }
    if (frameMs <= SLOWEST_BEYOND_MIX_FRAME_MS &&
        FPS_AddBurstFrame(evidence.fasterThanMix, commandTimeMs, frameMs)) {
        haxForMixRun = true;
    }
    if (FPS_ObserveHaxValueStep(evidence, frameMs)) {
        haxForMixRun = true;
    }
    FPS_RememberFrame(evidence, frameMs);

    // What proves hax for a mix run proves it for a 125 run too.
    if (haxForMixRun) {
        modeFor125Run = FAST_FRAMES_HAX;
    }
    return FPS_RaiseReport(evidence, modeFor125Run, haxForMixRun, report);
}

#endif
