// Feed synthetic per-command frame times through the production FPS stability rules.
// Frame times are whole milliseconds: 125 FPS = 8 ms, 250 = 4, 333 = 3, 1000 = 1.
// Command times start on a second boundary so each second's share is exact.
#include "../../server-ext/opencj_fps_stability.hpp"
#include <cstdio>
#include <cstdlib>
#include <vector>

static int checks;

static void check(bool passed, const char *scenario, int actual)
{
    ++checks;
    if (!passed)
    {
        std::fprintf(stderr, "FPS STABILITY FAIL: %s (actual %d)\n", scenario, actual);
        std::exit(1);
    }
}

// One simulated client: its reported cap and the server times of its commands.
struct ClientTimeline
{
    FPSStability stability;
    int commandTimeMs;

    explicit ClientTimeline(int maxFPS)
    {
        FPS_ClearStability(stability);
        FPS_SetStabilityCap(stability, maxFPS);
        commandTimeMs = 100000;
        FPS_ObserveStabilityCommand(stability, commandTimeMs);
    }

    void runFrames(int frameMs, int frameCount)
    {
        for (int frame = 0; frame < frameCount; ++frame)
        {
            commandTimeMs += frameMs;
            FPS_ObserveStabilityCommand(stability, commandTimeMs);
        }
    }

    void runForMs(int frameMs, int durationMs)
    {
        runFrames(frameMs, durationMs / frameMs);
    }

    void repeatPattern(const std::vector<int> &frameTimesMs, int repetitions)
    {
        for (int repetition = 0; repetition < repetitions; ++repetition)
        {
            for (int frameMs : frameTimesMs)
            {
                runFrames(frameMs, 1);
            }
        }
    }

    int percentNow() const
    {
        return FPS_StabilityPercent(stability, commandTimeMs);
    }
};

static void capFrameTimesMatchTheClientLimiter()
{
    check(FPS_StabilityCapFrameMs(333) == 3, "333 FPS waits 3 ms", FPS_StabilityCapFrameMs(333));
    check(FPS_StabilityCapFrameMs(250) == 4, "250 FPS waits 4 ms", FPS_StabilityCapFrameMs(250));
    check(FPS_StabilityCapFrameMs(125) == 8, "125 FPS waits 8 ms", FPS_StabilityCapFrameMs(125));
    check(FPS_StabilityCapFrameMs(142) == 7, "142 FPS waits 7 ms", FPS_StabilityCapFrameMs(142));
    check(FPS_StabilityCapFrameMs(1000) == 1, "1000 FPS waits 1 ms", FPS_StabilityCapFrameMs(1000));
    check(FPS_StabilityCapFrameMs(5000) == 1, "no command is shorter than 1 ms",
          FPS_StabilityCapFrameMs(5000));
    check(FPS_StabilityCapFrameMs(0) == 0, "com_maxfps 0 has no cap", FPS_StabilityCapFrameMs(0));
    check(FPS_StabilityCapFrameMs(-20) == 0, "negative com_maxfps has no cap",
          FPS_StabilityCapFrameMs(-20));
}

static void steadyCapsAreFullyStable()
{
    ClientTimeline client333(333);
    client333.runFrames(3, 3334);
    check(client333.percentNow() == 100, "steady 333 FPS", client333.percentNow());

    ClientTimeline client125(125);
    client125.runForMs(8, 10000);
    check(client125.percentNow() == 100, "steady 125 FPS", client125.percentNow());
}

static void clockNudgesAreNotStutter()
{
    // About every 50 ms the client clock nudge makes one frame 1 ms longer and a
    // later one 1 ms shorter: 15 frames of 3 ms plus one 4 ms and one 2 ms = 51 ms.
    ClientTimeline client(333);
    std::vector<int> nudgedSnapshot(15, 3);
    nudgedSnapshot.push_back(4);
    nudgedSnapshot.push_back(2);
    client.repeatPattern(nudgedSnapshot, 200);
    check(client.percentNow() == 100, "333 FPS with snapshot clock nudges", client.percentNow());
}

static void stutterFramesCountByTheirDuration()
{
    // Nine 3 ms frames and one 13 ms stutter: 27 of every 40 ms ran at the cap,
    // and 40 ms divides a second, so every second has the same 67.5%.
    ClientTimeline client(333);
    std::vector<int> stutteringCycle(9, 3);
    stutteringCycle.push_back(13);
    client.repeatPattern(stutteringCycle, 300);
    check(client.percentNow() == 67, "one 13 ms stutter per nine frames", client.percentNow());

    // Two milliseconds past the cap is no longer a nudge: all 5 ms frames are late.
    ClientTimeline slowClient(333);
    slowClient.runForMs(5, 10000);
    check(slowClient.percentNow() == 0, "333 FPS cap rendering only 200 FPS",
          slowClient.percentNow());
}

static void tooLittleTimeIsUnavailable()
{
    ClientTimeline client(333);
    client.runFrames(3, 600);
    check(client.percentNow() == FPS_STABILITY_UNAVAILABLE, "1.8 s measured is not enough",
          client.percentNow());
    client.runFrames(3, 100);
    check(client.percentNow() == 100, "2.1 s measured gives a value", client.percentNow());
}

static void unknownCapIsUnavailable()
{
    ClientTimeline client(0);
    client.runForMs(3, 10000);
    check(client.percentNow() == FPS_STABILITY_UNAVAILABLE, "no usable com_maxfps",
          client.percentNow());
}

static void pausesAreNotCounted()
{
    // A 2 s gap (loading, vid_restart) is not frame rate.
    ClientTimeline client(333);
    client.runFrames(3, 1000);
    client.runFrames(2000, 1);
    client.runFrames(3, 1000);
    check(client.percentNow() == 100, "a long pause between steady frames", client.percentNow());
}

static void timeGoingBackIsSkipped()
{
    ClientTimeline client(333);
    client.runFrames(3, 1000);
    // A new map starts the server clock again from a lower time.
    client.commandTimeMs -= 50000;
    FPS_ObserveStabilityCommand(client.stability, client.commandTimeMs);
    client.runFrames(3, 1000);
    check(client.percentNow() == 100, "frames after the clock went back", client.percentNow());
}

static void staleMeasurementsExpire()
{
    ClientTimeline client(333);
    client.runFrames(3, 3334);
    const int laterServerTimeMs = client.commandTimeMs + 11000;
    const int laterPercent = FPS_StabilityPercent(client.stability, laterServerTimeMs);
    check(laterPercent == FPS_STABILITY_UNAVAILABLE, "no commands for eleven seconds",
          laterPercent);
}

static void oldCapFramesCountShortlyAfterAChange()
{
    // The player switches 125 -> 333. 200 ms of 8 ms frames made before the switch
    // still arrive after the new setting; they are within the 250 ms grace time.
    ClientTimeline client(125);
    client.runForMs(8, 5000);
    FPS_SetStabilityCap(client.stability, 333);
    client.runFrames(8, 25);
    client.runFrames(3, 1600);
    check(client.percentNow() == 100, "old cap frames within the grace time", client.percentNow());
}

static void oldCapFramesAreLateAfterTheGraceTime()
{
    // 125 FPS from 100000 to 109000, then com_maxfps 333 is reported but the client
    // keeps 8 ms frames until 110000. At 110000 the window holds the frames ending
    // 101000..110000: 1126 frames, 9008 ms. Frames ending up to 109248 are within
    // the grace time; the 94 ending 109256..110000 (752 ms) are late.
    // 8256 / 9008 = 91.65%, shown as 91.
    ClientTimeline client(125);
    client.runForMs(8, 9000);
    FPS_SetStabilityCap(client.stability, 333);
    client.runForMs(8, 1000);
    check(client.percentNow() == 91, "old cap frames after the grace time", client.percentNow());
}

static void resetForgetsFramesButKeepsTheCap()
{
    ClientTimeline client(333);
    client.runForMs(5, 10000);
    FPS_ResetStabilityMeasurement(client.stability);
    check(FPS_StabilityPercent(client.stability, client.commandTimeMs) ==
              FPS_STABILITY_UNAVAILABLE,
          "a new client in the slot starts without frames",
          FPS_StabilityPercent(client.stability, client.commandTimeMs));
    FPS_ObserveStabilityCommand(client.stability, client.commandTimeMs);
    client.runFrames(3, 1000);
    check(client.percentNow() == 100, "the cap read before setup still applies",
          client.percentNow());
}

int main()
{
    capFrameTimesMatchTheClientLimiter();
    steadyCapsAreFullyStable();
    clockNudgesAreNotStutter();
    stutterFramesCountByTheirDuration();
    tooLittleTimeIsUnavailable();
    unknownCapIsUnavailable();
    pausesAreNotCounted();
    timeGoingBackIsSkipped();
    staleMeasurementsExpire();
    oldCapFramesCountShortlyAfterAChange();
    oldCapFramesAreLateAfterTheGraceTime();
    resetForgetsFramesButKeepsTheCap();
    std::printf("FPS STABILITY COMPLETE checks=%d\n", checks);
}
