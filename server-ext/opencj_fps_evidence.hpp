#ifndef OPENCJ_FPS_EVIDENCE_HPP
#define OPENCJ_FPS_EVIDENCE_HPP
#include <string.h>

///
/// Per-frame evidence that a client ran faster or slower than its run's FPS category
/// allows. This is the only place that raises a CoD4 run's FPS mode: the FPS a
/// client reports and the averaged frame time are shown to players but never
/// change a run, because neither is the frame time the player moved with.
///
/// Hax FPS only has to be used for a few frames to help, for example while gliding
/// up a bounce. An average over many frames, or a value that must persist, misses
/// that. These rules therefore look at single frames, but need several in a row:
/// on every snapshot (about 20 a second) an honest client nudges its clock by 1 ms,
/// or 2 ms after extrapolating, which makes one isolated frame 1-2 ms shorter or
/// longer than its cap. Nudges never come in consecutive commands, while a hax
/// bind runs every frame at its value.
///
/// The frame time is the time the engine simulated for one movement command. CoD4
/// clients run whole milliseconds: 125 FPS = 8 ms, 142 = 7, 167 = 6, 200 = 5,
/// 250 = 4, 333 = 3, 500 = 2, 1000 = 1. A client capped at 125 never runs a frame
/// shorter than 8 ms. Every frame time other than 8, 4 and 3 ms is hax (owner,
/// 2026-12-16), whatever the client did before and whatever PC it runs on: the
/// physics of a frame depends only on its length. Lag makes single odd frames, so
/// the rules need several in a row.
///
/// Rules agreed with the owner:
/// - Faster than 125: 3 frames in a row shorter than 8 ms prove at least mix.
/// - Hax frames: 3 frames in a row shorter than 8 ms and not 3 or 4 ms (1000, 500,
///   200, 167 or 142 FPS) prove hax.
/// - Below 125: 3 frames in a row of 9-50 ms (20-111 FPS), within 1 ms of each
///   other, prove hax. A cap repeats its length up to the client's rounding (60 FPS
///   gives 17, 17, 16); lag and stutters make longer frames of varying length.
/// - Too many odd frames: frames shorter than 8 ms (in a 125 run) or hax frames (in
///   a mix run), more often within 100 ms than clock nudges explain. Honest nudges come at most once
///   per snapshot, and the server sends at most sv_fps snapshots a second, so the
///   allowance is the snapshots in 100 ms plus 2 for jitter: 4 on a 20 FPS server.
///   On a LAN with a fast server an honest 333 client nudges every 12 ms.
///   In a 125 run the frames shorter than 8 ms prove at least mix; hax frames among
///   them are judged by the mix-run window as well.
///
/// Evidence counts only from frames where the frame time can change movement
/// (owner's rule, 2026-12-15), so that standing around, for example while the game
/// is minimised, never changes a run:
/// - The player was in the air (steep faces included) when the command started or
///   when it ended: every air frame, the takeoff and landing commands, bunny hop
///   contacts, bounces and slides.
/// - The command ended on slick ground, which has no friction and is strafed like air.
/// - On other walkable ground, while moving, only frames of 2 ms or less (500 and
///   1000 FPS) feed the hax-frame rules (owner's rule). A walking 3 or 4 ms frame is
///   not a hax frame, so it breaks their run between two clock nudges; it must, or
///   only the nudges would be counted.
/// A frame that does not count for a rule neither adds to nor breaks that rule's run,
/// so switching to hax on the ground just before a jump is still caught in the air.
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
static constexpr int SLOWEST_BEYOND_MIX_FRAME_MS = 2; // 500 FPS; 1000 FPS is 1 ms
static constexpr int FASTEST_SLOW_CAP_FRAME_MS = 9; // 111 FPS
// 20 FPS, one frame per server frame at the default sv_fps. A slower client sends
// fewer commands than the server runs frames: that is a stalled game, not a cap.
static constexpr int SLOWEST_SLOW_CAP_FRAME_MS = 50;
static constexpr int FAST_FRAME_RUN_FRAMES = 3;
static constexpr int SLOW_CAP_RUN_FRAMES = 3;
// A capped client's frames differ by at most 1 ms: the limiter rounds to whole ms.
static constexpr int SLOW_CAP_MAX_SPREAD_MS = 1;
// Clock nudges come at most once per snapshot: on a 20 FPS server 2 per 100 ms. Jitter
// can bring 2 more into the window.
static constexpr int SHORT_FRAME_WINDOW_MS = 100;
static constexpr int SHORT_FRAME_JITTER_ALLOWANCE = 2;
// Room for the allowance on servers up to 600 FPS; faster servers skip this rule.
static constexpr int SHORT_FRAME_HISTORY = 64;

// How the player moved in one command, as far as the frame time can matter.
struct FrameMovement {
    // On walkable ground after the command. Steep faces are not walkable ground.
    bool onGround;
    // That ground has the slick surface flag: no friction.
    bool onSlickGround;
    // Movement keys held, or still moving horizontally.
    bool moving;
};

// The newest frames of the current run of frames faster than a limit.
struct FastFrameRun {
    int frameMs[FAST_FRAME_RUN_FRAMES];
    int count;
    int next;
};

// The newest frames of the current run of 9-20 ms frames.
struct SlowFrameRun {
    int frameMs[SLOW_CAP_RUN_FRAMES];
    int count;
    int next;
};

// The command times of the latest frames shorter than a run category allows.
struct ShortFrameWindow {
    int commandTimeMs[SHORT_FRAME_HISTORY];
    int count;
    int next;
};

struct FrameTimeEvidence {
    bool hasPreviousCommandTime;
    int previousCommandTimeMs;
    // Whether the previous command ended in the air: where this command starts.
    bool previousCommandEndedInAir;
    FastFrameRun fasterThan125;
    FastFrameRun haxFrames;
    SlowFrameRun slowFrames;
    ShortFrameWindow shorterThan125;
    ShortFrameWindow haxFramesForMix;
    // Reports are sent only when the evidence goes beyond what was already reported.
    FastFrameMode reportedModeFor125Run;
    bool reportedHaxForMixRun;
};

inline void FPS_ClearFrameEvidence(FrameTimeEvidence &evidence)
{
    memset(&evidence, 0, sizeof(evidence));
}

// Let the same evidence be reported again, for example after a load restored the
// run's FPS mode or a paused run resumed. Runs of frames are kept,
// so a player who keeps playing at a faster FPS is reported again on the next frame
// that counts. A load or spawn moves the player, so the next command does not start
// where the last one ended. A player put in the air still counts: that command ends
// in the air.
inline void FPS_RearmFastFrameReports(FrameTimeEvidence &evidence)
{
    evidence.reportedModeFor125Run = FAST_FRAMES_NONE;
    evidence.reportedHaxForMixRun = false;
    evidence.previousCommandEndedInAir = false;
}

// Forget the frames that a time discontinuity (a spawn, or not playing) separates
// from the next ones. The reported state is kept.
inline void FPS_BreakFrameSequence(FrameTimeEvidence &evidence)
{
    memset(&evidence.fasterThan125, 0, sizeof(evidence.fasterThan125));
    memset(&evidence.haxFrames, 0, sizeof(evidence.haxFrames));
    memset(&evidence.slowFrames, 0, sizeof(evidence.slowFrames));
    memset(&evidence.shorterThan125, 0, sizeof(evidence.shorterThan125));
    memset(&evidence.haxFramesForMix, 0, sizeof(evidence.haxFramesForMix));
    evidence.previousCommandEndedInAir = false;
}

// Stop measuring until the next command; the first one after this only sets the start.
inline void FPS_ForgetPreviousCommand(FrameTimeEvidence &evidence)
{
    evidence.hasPreviousCommandTime = false;
    FPS_BreakFrameSequence(evidence);
}

// Which rules a frame feeds, by where its time can change movement.
enum FrameEvidenceScope {
    FRAME_FEEDS_NO_RULE,
    // Walking on walkable ground: only the 500/1000 FPS rules.
    FRAME_FEEDS_BEYOND_MIX_RULES,
    FRAME_FEEDS_EVERY_RULE
};

// Which rules this frame feeds, before knowing about slick ground.
inline FrameEvidenceScope FPS_FrameScopeWithoutSurface(const FrameTimeEvidence &evidence,
                                                       const FrameMovement &movement)
{
    if (evidence.previousCommandEndedInAir || !movement.onGround) {
        return FRAME_FEEDS_EVERY_RULE;
    }
    if (movement.moving) {
        return FRAME_FEEDS_BEYOND_MIX_RULES;
    }
    return FRAME_FEEDS_NO_RULE;
}

inline FrameEvidenceScope FPS_FrameScope(const FrameTimeEvidence &evidence,
                                         const FrameMovement &movement)
{
    if (movement.onSlickGround) {
        return FRAME_FEEDS_EVERY_RULE;
    }
    return FPS_FrameScopeWithoutSurface(evidence, movement);
}

// Extend the run when this frame is fast and counts, end it when the frame is not
// fast, and return whether the run now holds FAST_FRAME_RUN_FRAMES frames. A fast
// frame that does not count leaves the run as it is.
inline bool FPS_ObserveRunFrame(FastFrameRun &run, bool isFast, bool frameCounts, int frameMs)
{
    if (!isFast) {
        run.count = 0;
        return false;
    }
    if (!frameCounts) {
        return false;
    }
    run.frameMs[run.next] = frameMs;
    run.next = (run.next + 1) % FAST_FRAME_RUN_FRAMES;
    if (run.count < FAST_FRAME_RUN_FRAMES) {
        ++run.count;
    }
    return run.count >= FAST_FRAME_RUN_FRAMES;
}

// Faster than 125 but not a 250/333 frame: 1000, 500, 200, 167 or 142 FPS.
inline bool FPS_IsHaxFrame(int frameMs)
{
    return frameMs < FRAME_MS_125 && frameMs != FRAME_MS_250 && frameMs != FRAME_MS_333;
}

// Whether a hax frame feeds the hax-frame rules: every counting frame, and while
// walking only 500/1000 FPS frames.
inline bool FPS_HaxFrameCounts(FrameEvidenceScope scope, int frameMs)
{
    if (scope == FRAME_FEEDS_EVERY_RULE) {
        return true;
    }
    return scope == FRAME_FEEDS_BEYOND_MIX_RULES && frameMs <= SLOWEST_BEYOND_MIX_FRAME_MS;
}

inline bool FPS_IsSlowCapFrame(int frameMs)
{
    return frameMs >= FASTEST_SLOW_CAP_FRAME_MS && frameMs <= SLOWEST_SLOW_CAP_FRAME_MS;
}

// Whether a frame of this length can still add evidence. 250/333 frames only prove a
// 125 run mix; hax and slow-cap frames only prove hax; 125 frames and stalls nothing.
inline bool FPS_CanFrameAddEvidence(const FrameTimeEvidence &evidence, int frameMs)
{
    if (FPS_IsHaxFrame(frameMs) || FPS_IsSlowCapFrame(frameMs)) {
        return !evidence.reportedHaxForMixRun;
    }
    if (frameMs == FRAME_MS_250 || frameMs == FRAME_MS_333) {
        return evidence.reportedModeFor125Run == FAST_FRAMES_NONE;
    }
    return false;
}

// Whether the caller should find out if the player stands on slick ground before
// observing this command: only when that could decide whether new evidence counts, so
// players whose frames can prove nothing more never cost a trace.
// commandTimeMs is the command time after the command, as FPS_ObserveCommandTime gets.
inline bool FPS_NeedsGroundSurface(const FrameTimeEvidence &evidence, int commandTimeMs,
                                   const FrameMovement &movement)
{
    if (!evidence.hasPreviousCommandTime) {
        return false;
    }
    const int frameMs = commandTimeMs - evidence.previousCommandTimeMs;
    if (frameMs <= 0 || !FPS_CanFrameAddEvidence(evidence, frameMs)) {
        return false;
    }
    return FPS_FrameScopeWithoutSurface(evidence, movement) != FRAME_FEEDS_EVERY_RULE;
}


// Extend the run of 9-50 ms frames when this frame is one and counts, end it when the
// frame is not one, and return whether its newest SLOW_CAP_RUN_FRAMES frames are close
// enough in length to be a cap. A slow frame that does not count leaves the run.
inline bool FPS_ObserveSlowFrame(SlowFrameRun &run, bool frameCounts, int frameMs)
{
    if (!FPS_IsSlowCapFrame(frameMs)) {
        run.count = 0;
        return false;
    }
    if (!frameCounts) {
        return false;
    }
    run.frameMs[run.next] = frameMs;
    run.next = (run.next + 1) % SLOW_CAP_RUN_FRAMES;
    if (run.count < SLOW_CAP_RUN_FRAMES) {
        ++run.count;
    }
    if (run.count < SLOW_CAP_RUN_FRAMES) {
        return false;
    }
    int shortestMs = run.frameMs[0];
    int longestMs = run.frameMs[0];
    for (int index = 1; index < SLOW_CAP_RUN_FRAMES; ++index) {
        if (run.frameMs[index] < shortestMs) {
            shortestMs = run.frameMs[index];
        }
        if (run.frameMs[index] > longestMs) {
            longestMs = run.frameMs[index];
        }
    }
    return longestMs - shortestMs <= SLOW_CAP_MAX_SPREAD_MS;
}

// How many short frames clock nudges can explain within SHORT_FRAME_WINDOW_MS, or -1
// when the server sends snapshots too often for this rule.
inline int FPS_ShortFrameAllowance(int serverSnapshotsPerSecond)
{
    if (serverSnapshotsPerSecond < 1) {
        serverSnapshotsPerSecond = 1;
    }
    const int millisecondsPerSecond = 1000;
    const int snapshotsPerWindow = (serverSnapshotsPerSecond * SHORT_FRAME_WINDOW_MS +
                                    millisecondsPerSecond - 1) / millisecondsPerSecond;
    const int allowance = snapshotsPerWindow + SHORT_FRAME_JITTER_ALLOWANCE;
    if (allowance >= SHORT_FRAME_HISTORY) {
        return -1;
    }
    return allowance;
}

// Remember a counting frame shorter than a run category allows, and return whether
// more of them fell within SHORT_FRAME_WINDOW_MS than the allowance explains. The
// verdict covers the latest allowance + 1 short frames.
inline bool FPS_ObserveShortFrame(ShortFrameWindow &window, int commandTimeMs, int frameMs,
                                  int allowance)
{
    window.commandTimeMs[window.next] = commandTimeMs;
    window.next = (window.next + 1) % SHORT_FRAME_HISTORY;
    if (window.count < SHORT_FRAME_HISTORY) {
        ++window.count;
    }
    if (allowance < 0 || window.count <= allowance) {
        return false;
    }
    const int oldestIndex = (window.next + SHORT_FRAME_HISTORY - (allowance + 1)) %
                            SHORT_FRAME_HISTORY;
    return commandTimeMs - window.commandTimeMs[oldestIndex] < SHORT_FRAME_WINDOW_MS;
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

// Apply every rule to one frame and record what it proves.
inline bool FPS_ObserveFrame(FrameTimeEvidence &evidence, int commandTimeMs, int frameMs,
                             FrameEvidenceScope scope, int serverSnapshotsPerSecond,
                             FastFrameReport &report)
{
    FastFrameMode modeFor125Run = FAST_FRAMES_NONE;
    bool haxForMixRun = false;
    const bool frameCounts = scope == FRAME_FEEDS_EVERY_RULE;

    if (FPS_ObserveRunFrame(evidence.fasterThan125, frameMs < FRAME_MS_125, frameCounts,
                            frameMs)) {
        modeFor125Run = FAST_FRAMES_MIX;
    }
    const bool isHaxFrame = FPS_IsHaxFrame(frameMs);
    const bool haxFrameCounts = FPS_HaxFrameCounts(scope, frameMs);
    if (FPS_ObserveRunFrame(evidence.haxFrames, isHaxFrame, haxFrameCounts, frameMs)) {
        haxForMixRun = true;
    }
    if (FPS_ObserveSlowFrame(evidence.slowFrames, frameCounts, frameMs)) {
        haxForMixRun = true;
    }
    const int shortFrameAllowance = FPS_ShortFrameAllowance(serverSnapshotsPerSecond);
    if (frameCounts && frameMs < FRAME_MS_125 &&
        FPS_ObserveShortFrame(evidence.shorterThan125, commandTimeMs, frameMs,
                              shortFrameAllowance)) {
        modeFor125Run = FAST_FRAMES_MIX;
    }
    if (isHaxFrame && haxFrameCounts &&
        FPS_ObserveShortFrame(evidence.haxFramesForMix, commandTimeMs, frameMs,
                              shortFrameAllowance)) {
        haxForMixRun = true;
    }
    // What proves hax for a mix run proves it for a 125 run too.
    if (haxForMixRun) {
        modeFor125Run = FAST_FRAMES_HAX;
    }
    return FPS_RaiseReport(evidence, modeFor125Run, haxForMixRun, report);
}

// Observe the player's command time after the engine simulated one movement command.
// movement describes the player after the command; whether it started in the air is
// remembered from the previous command. serverSnapshotsPerSecond is sv_fps, the most
// snapshots, and so clock nudges, a client gets per second. Returns true and fills
// `report` when the frames prove more than was reported so far.
inline bool FPS_ObserveCommandTime(FrameTimeEvidence &evidence, int commandTimeMs,
                                   const FrameMovement &movement, int serverSnapshotsPerSecond,
                                   FastFrameReport &report)
{
    if (!evidence.hasPreviousCommandTime) {
        evidence.hasPreviousCommandTime = true;
        evidence.previousCommandTimeMs = commandTimeMs;
        evidence.previousCommandEndedInAir = !movement.onGround;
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
        evidence.previousCommandEndedInAir = !movement.onGround;
        return false;
    }

    const FrameEvidenceScope scope = FPS_FrameScope(evidence, movement);
    evidence.previousCommandEndedInAir = !movement.onGround;
    return FPS_ObserveFrame(evidence, commandTimeMs, frameMs, scope,
                            serverSnapshotsPerSecond, report);
}

#endif
