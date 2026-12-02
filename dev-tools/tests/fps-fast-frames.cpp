// Feed synthetic per-command frame times through the production fast-frame rules.
// Frame times are what the engine simulates per movement command: 125 FPS = 8 ms,
// 142 = 7, 167 = 6, 200 = 5, 250 = 4, 333 = 3, 500 = 2, 1000 = 1.
#include "../../server-ext/opencj_fps_evidence.hpp"
#include <cstdio>
#include <cstdlib>
#include <vector>

static int checks;

static void check(bool passed, const char *scenario)
{
    ++checks;
    if (!passed)
    {
        std::fprintf(stderr, "FPS FAST FRAMES FAIL: %s\n", scenario);
        std::exit(1);
    }
}

// One simulated client: its command time and every report the rules produced.
struct ClientTimeline
{
    FrameTimeEvidence evidence;
    int commandTimeMs;
    std::vector<FastFrameReport> reports;

    ClientTimeline()
    {
        FPS_ClearFrameEvidence(evidence);
        commandTimeMs = 100000;
        observe();
    }

    void observe()
    {
        FastFrameReport report;
        if (FPS_ObserveCommandTime(evidence, commandTimeMs, report))
        {
            reports.push_back(report);
        }
    }

    void runFrames(int frameMs, int frameCount)
    {
        for (int frame = 0; frame < frameCount; ++frame)
        {
            commandTimeMs += frameMs;
            observe();
        }
    }

    void runSequence(const std::vector<int> &frameTimesMs)
    {
        for (int frameMs : frameTimesMs)
        {
            runFrames(frameMs, 1);
        }
    }

    FastFrameMode modeFor125Run() const
    {
        if (reports.empty())
        {
            return FAST_FRAMES_NONE;
        }
        return reports.back().modeFor125Run;
    }

    bool haxForMixRun() const
    {
        return !reports.empty() && reports.back().haxForMixRun;
    }
};

static const int ONE_SECOND_AT_125 = 125;
static const int ONE_SECOND_AT_250 = 250;
static const int ONE_SECOND_AT_333 = 333;

static void steadyLegalRatesReportAsToday()
{
    ClientTimeline steady125;
    steady125.runFrames(8, 5 * ONE_SECOND_AT_125);
    check(steady125.reports.empty(), "steady 125 proves nothing");

    ClientTimeline steady250;
    steady250.runFrames(4, ONE_SECOND_AT_250);
    check(steady250.reports.size() == 1, "steady 250 is reported once");
    check(steady250.modeFor125Run() == FAST_FRAMES_MIX && !steady250.haxForMixRun(),
          "steady 250 makes a 125 run mix and leaves a mix run alone");

    ClientTimeline steady333;
    steady333.runFrames(3, 3 * ONE_SECOND_AT_333);
    check(steady333.reports.size() == 1, "steady 333 is reported once");
    check(steady333.modeFor125Run() == FAST_FRAMES_MIX && !steady333.haxForMixRun(),
          "steady 333 makes a 125 run mix and leaves a mix run alone");
}

static void normalSwitchesBetweenLegalRates()
{
    ClientTimeline switching;
    for (int jump = 0; jump < 20; ++jump)
    {
        switching.runFrames(8, ONE_SECOND_AT_125 / 2);
        switching.runFrames(3, ONE_SECOND_AT_333 / 4);
        switching.runFrames(8, ONE_SECOND_AT_125 / 4);
        switching.runFrames(4, ONE_SECOND_AT_250 / 4);
    }
    check(switching.modeFor125Run() == FAST_FRAMES_MIX,
          "switching between 125, 250 and 333 makes a 125 run mix");
    check(!switching.haxForMixRun(), "switching between legal rates never proves hax");
}

static void briefHaxInA125Run()
{
    ClientTimeline haxBurst;
    haxBurst.runFrames(8, ONE_SECOND_AT_125);
    haxBurst.runFrames(5, 3);
    haxBurst.runFrames(8, ONE_SECOND_AT_125);
    check(haxBurst.modeFor125Run() == FAST_FRAMES_HAX,
          "three 200 FPS frames on a bounce make a 125 run hax");
    check(haxBurst.haxForMixRun(), "a clean step from steady 125 to 200 proves hax for mix too");

    ClientTimeline twoFrames;
    twoFrames.runFrames(8, ONE_SECOND_AT_125);
    twoFrames.runFrames(5, 2);
    twoFrames.runFrames(8, ONE_SECOND_AT_125);
    check(twoFrames.reports.empty(), "two fast frames stay within the agreed tolerance");

    ClientTimeline fps142;
    fps142.runFrames(8, ONE_SECOND_AT_125);
    fps142.runFrames(7, 3);
    check(fps142.modeFor125Run() == FAST_FRAMES_HAX, "three 142 FPS frames make a 125 run hax");

    ClientTimeline fps1000;
    fps1000.runFrames(8, ONE_SECOND_AT_125);
    fps1000.runFrames(1, 3);
    check(fps1000.modeFor125Run() == FAST_FRAMES_HAX && fps1000.haxForMixRun(),
          "three 1000 FPS frames prove hax for 125 and mix runs");
}

static void alternatingFramesInA125Run()
{
    ClientTimeline alternating;
    alternating.runFrames(8, ONE_SECOND_AT_125);
    alternating.runSequence({5, 8, 5, 8, 5, 8});
    check(alternating.reports.empty(),
          "isolated fast frames look like clock nudges, so alternation proves nothing (agreed limit)");
}

static void weakPCSwitchingTo333()
{
    ClientTimeline weakPC;
    weakPC.runFrames(8, ONE_SECOND_AT_125);
    weakPC.runSequence({4, 5, 3, 6, 4, 5, 4});
    check(weakPC.modeFor125Run() == FAST_FRAMES_MIX,
          "250/333 frames among the first fast frames keep a weak PC at mix");
    check(!weakPC.haxForMixRun(), "an irregular weak PC at 333 does not prove hax");
}

static void weakPCAt125()
{
    ClientTimeline weakPC;
    const std::vector<int> longFramesMs = {8, 9, 12, 8, 15, 10, 9, 8, 20, 11, 8, 13};
    for (int second = 0; second < 10; ++second)
    {
        weakPC.runSequence(longFramesMs);
    }
    check(weakPC.reports.empty(), "a weak PC capped at 125 only makes longer frames");
}

static void weakPCAt333InAMixRun()
{
    ClientTimeline dipping;
    dipping.runFrames(3, ONE_SECOND_AT_333);
    dipping.runSequence({3, 3, 6, 3, 3, 3, 5, 3, 4, 3, 7, 3});
    check(!dipping.haxForMixRun(), "single dips of a PC holding 333 do not prove hax");

    // Cannot hold its cap at all, so it never counts as steady, even for three 5s in a row.
    ClientTimeline struggling;
    for (int second = 0; second < 5; ++second)
    {
        struggling.runSequence({4, 5, 3, 6, 4, 5, 3, 5, 4, 6, 5, 5, 5, 4, 6, 3});
    }
    check(!struggling.haxForMixRun(), "a PC that cannot hold 333 is never steady");
}

static void stepToHaxValueInAMixRun()
{
    ClientTimeline from333;
    from333.runFrames(3, ONE_SECOND_AT_333);
    from333.runFrames(5, 3);
    from333.runFrames(3, ONE_SECOND_AT_333);
    check(from333.haxForMixRun(), "steady 333 then three 200 FPS frames proves hax");

    ClientTimeline from250;
    from250.runFrames(4, ONE_SECOND_AT_250);
    from250.runSequence({6, 7, 6});
    check(from250.haxForMixRun(), "steady 250 then 167/142 frames proves hax");

    ClientTimeline fiveOfEight;
    fiveOfEight.runSequence({3, 4, 3, 6, 3, 4, 3, 3});
    fiveOfEight.runFrames(5, 3);
    check(fiveOfEight.haxForMixRun(), "five of eight frames at 333 count as steady");

    ClientTimeline fourOfEight;
    fourOfEight.runSequence({4, 4, 4, 4, 4, 4, 4, 4});
    fourOfEight.runSequence({3, 4, 3, 6, 4, 3, 6, 3});
    fourOfEight.runFrames(5, 3);
    check(!fourOfEight.haxForMixRun(), "four of eight frames at one cap are not steady");
}

static void fasterThanMixInAMixRun()
{
    ClientTimeline fps500;
    fps500.runFrames(3, ONE_SECOND_AT_333);
    fps500.runFrames(2, 3);
    check(fps500.haxForMixRun(), "three 500 FPS frames in a row prove hax");

    ClientTimeline interrupted;
    interrupted.runFrames(3, ONE_SECOND_AT_333);
    interrupted.runSequence({2, 3, 2, 3, 2});
    check(!interrupted.haxForMixRun(), "500 FPS frames that are not in a row prove nothing");

    // Remote clients nudge their clock on every snapshot, about 20 times a second: at
    // 333 one frame becomes 2 ms, or 1 ms after extrapolating. Jitter can bring three
    // of them within 0.1 s; this pattern made honest 333 players hax in game.
    ClientTimeline nudged333;
    for (int second = 0; second < 30; ++second)
    {
        nudged333.runFrames(3, 10);
        nudged333.runSequence({2});
        nudged333.runFrames(3, 10);
        nudged333.runSequence({1});
        nudged333.runFrames(3, 10);
        nudged333.runSequence({2, 4});
        nudged333.runFrames(3, 250);
    }
    check(!nudged333.haxForMixRun(), "clock nudges of a 333 client never prove hax");

    ClientTimeline clockCorrections;
    // 15 x 3 ms, one 4 ms frame (+1 ms drift) and one 1 ms frame (-2 ms): 50 ms per snapshot.
    for (int snapshot = 0; snapshot < 60; ++snapshot)
    {
        clockCorrections.runFrames(3, 15);
        clockCorrections.runSequence({4, 1});
    }
    check(!clockCorrections.haxForMixRun(),
          "one corrected 333 frame per 50 ms snapshot does not prove hax");
}

static void honestTimingAnomaliesIn125()
{
    ClientTimeline corrections;
    // 4 x 8 ms, one 6 ms frame (-2 ms) and one slow 12 ms frame: 50 ms per snapshot.
    for (int snapshot = 0; snapshot < 60; ++snapshot)
    {
        corrections.runFrames(8, 4);
        corrections.runSequence({6, 12});
    }
    check(corrections.reports.empty(),
          "a 2 ms clock correction on every 50 ms snapshot proves nothing");

    // 7 ms nudges of a remote 125 client, three of them within 0.1 s.
    ClientTimeline nudged125;
    for (int second = 0; second < 30; ++second)
    {
        nudged125.runFrames(8, 4);
        nudged125.runSequence({7, 9, 8, 8, 7, 8, 8, 7, 8, 9});
        nudged125.runFrames(8, 100);
    }
    check(nudged125.reports.empty(), "clock nudges of a 125 client prove nothing");

    ClientTimeline lag;
    lag.runFrames(8, ONE_SECOND_AT_125);
    lag.runSequence({200, 1, 8, 8, 120, 3, 8, 2, 7, 8});
    lag.runFrames(8, ONE_SECOND_AT_125);
    check(lag.reports.empty(), "isolated short frames around lag prove nothing");

    ClientTimeline repeatedTime;
    repeatedTime.runFrames(8, ONE_SECOND_AT_125);
    repeatedTime.runSequence({0, 0, 0, 8, 0, 8});
    check(repeatedTime.reports.empty(), "commands without simulated time are ignored");
}

static void discontinuitiesSeparateFrames()
{
    ClientTimeline spawn;
    spawn.runFrames(8, ONE_SECOND_AT_125);
    spawn.runFrames(5, 2);
    spawn.commandTimeMs -= 100;
    spawn.observe();
    spawn.runFrames(5, 1);
    check(spawn.reports.empty(), "a spawn setting the time back separates fast frames");

    ClientTimeline spectating;
    spectating.runFrames(8, ONE_SECOND_AT_125);
    spectating.runFrames(5, 2);
    FPS_ForgetPreviousCommand(spectating.evidence);
    spectating.commandTimeMs += 3;
    spectating.observe();
    spectating.runFrames(5, 1);
    check(spectating.reports.empty(),
          "leaving play separates frames, and the first command only sets the start");
}

static void reportsGrowUntilRearmed()
{
    ClientTimeline client;
    client.runFrames(3, ONE_SECOND_AT_333);
    check(client.reports.size() == 1, "mix evidence is reported once");
    client.runFrames(3, ONE_SECOND_AT_333);
    check(client.reports.size() == 1, "unchanged evidence is not reported again");
    client.runFrames(5, 3);
    check(client.reports.size() == 2 && client.haxForMixRun() &&
              client.modeFor125Run() == FAST_FRAMES_HAX,
          "stronger evidence is reported once more");
    client.runFrames(5, ONE_SECOND_AT_333);
    check(client.reports.size() == 2, "continuing hax does not call scripts every frame");

    FPS_RearmFastFrameReports(client.evidence);
    client.runFrames(8, ONE_SECOND_AT_125);
    check(client.reports.size() == 2, "after re-arming, steady 125 reports nothing");
    client.runFrames(1, 3);
    check(client.reports.size() == 3 && client.haxForMixRun(),
          "after re-arming, new hax is reported again");
}

int main()
{
    steadyLegalRatesReportAsToday();
    normalSwitchesBetweenLegalRates();
    briefHaxInA125Run();
    alternatingFramesInA125Run();
    weakPCSwitchingTo333();
    weakPCAt125();
    weakPCAt333InAMixRun();
    stepToHaxValueInAMixRun();
    fasterThanMixInAMixRun();
    honestTimingAnomaliesIn125();
    discontinuitiesSeparateFrames();
    reportsGrowUntilRearmed();
    std::printf("FPS FAST FRAMES COMPLETE checks=%d\n", checks);
}
