// Feed synthetic per-command frame times through the production fast-frame rules.
// Frame times are what the engine simulates per movement command: 125 FPS = 8 ms,
// 142 = 7, 167 = 6, 200 = 5, 250 = 4, 333 = 3, 500 = 2, 1000 = 1.
// Frames are flown in the air unless a scenario puts the client on the ground.
#include "../../server-ext/opencj_fps_evidence.hpp"
#include <cstdio>
#include <cstdlib>
#include <string>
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

// One simulated client: its command time, where it moves, and every report the rules
// produced.
struct ClientTimeline
{
    FrameTimeEvidence evidence;
    int commandTimeMs;
    FrameMovement movement;
    int serverSnapshotsPerSecond;
    std::vector<FastFrameReport> reports;

    ClientTimeline()
    {
        FPS_ClearFrameEvidence(evidence);
        commandTimeMs = 100000;
        // OpenCJ servers run the default sv_fps of 20.
        serverSnapshotsPerSecond = 20;
        fly();
        observe();
    }

    void fly()
    {
        movement.onGround = false;
        movement.onSlickGround = false;
        movement.moving = true;
    }

    void standStill()
    {
        movement.onGround = true;
        movement.onSlickGround = false;
        movement.moving = false;
    }

    void walk()
    {
        movement.onGround = true;
        movement.onSlickGround = false;
        movement.moving = true;
    }

    void slideOnSlickGround()
    {
        movement.onGround = true;
        movement.onSlickGround = true;
        movement.moving = true;
    }

    void observe()
    {
        FastFrameReport report;
        if (FPS_ObserveCommandTime(evidence, commandTimeMs, movement, serverSnapshotsPerSecond,
                                   report))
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

// check() with the frame time in the scenario name.
static void checkFrameTime(bool passed, int frameMs, const char *scenario)
{
    char description[256];
    std::snprintf(description, sizeof(description), "%d ms frames: %s", frameMs, scenario);
    check(passed, description);
}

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

// Run a repeating pattern of frame times for about durationMs.
static void runPattern(ClientTimeline &client, const std::vector<int> &patternMs, int durationMs)
{
    int elapsedMs = 0;
    while (elapsedMs < durationMs)
    {
        for (int frameMs : patternMs)
        {
            client.runFrames(frameMs, 1);
            elapsedMs += frameMs;
        }
    }
}

static void alternatingFramesInA125Run()
{
    ClientTimeline brief;
    brief.runFrames(8, ONE_SECOND_AT_125);
    brief.runSequence({5, 8, 5, 8, 5, 8});
    check(brief.reports.empty(), "three isolated fast frames look like clock nudges");

    ClientTimeline hax1000;
    hax1000.runFrames(8, ONE_SECOND_AT_125);
    runPattern(hax1000, {1, 8}, 100);
    check(hax1000.modeFor125Run() == FAST_FRAMES_HAX && hax1000.haxForMixRun(),
          "alternating 1 and 8 ms frames for 0.1 s proves hax for 125 and mix runs");

    ClientTimeline hax200;
    hax200.runFrames(8, ONE_SECOND_AT_125);
    runPattern(hax200, {5, 8}, 100);
    check(hax200.modeFor125Run() == FAST_FRAMES_HAX && hax200.haxForMixRun(),
          "alternating 5 and 8 ms frames proves hax for 125 and mix runs");

    ClientTimeline mixRun200;
    mixRun200.runFrames(3, ONE_SECOND_AT_333);
    runPattern(mixRun200, {5, 3}, 100);
    check(mixRun200.haxForMixRun(), "alternating 5 and 3 ms frames proves hax for a mix run");

    ClientTimeline nudged250;
    for (int snapshot = 0; snapshot < 40; ++snapshot)
    {
        nudged250.runFrames(4, 12);
        nudged250.runSequence({snapshot % 2 == 0 ? 5 : 3});
    }
    check(!nudged250.haxForMixRun(), "a 250 client's 5 ms nudge once per snapshot proves nothing");

    ClientTimeline sparse;
    sparse.runFrames(8, ONE_SECOND_AT_125);
    runPattern(sparse, {1, 8, 8, 8}, 1000);
    check(sparse.reports.empty(), "one short frame per 25 ms is within the nudge allowance");

    ClientTimeline mixed250;
    mixed250.runFrames(8, ONE_SECOND_AT_125);
    runPattern(mixed250, {4, 8}, 100);
    check(mixed250.modeFor125Run() == FAST_FRAMES_MIX && !mixed250.haxForMixRun(),
          "alternating 4 and 8 ms frames makes a 125 run mix");

    ClientTimeline mixRunAlternating;
    mixRunAlternating.runFrames(3, ONE_SECOND_AT_333);
    runPattern(mixRunAlternating, {2, 3}, 100);
    check(mixRunAlternating.haxForMixRun(), "alternating 2 and 3 ms frames proves hax for a mix run");

    // On a LAN with a 250 FPS server an honest 333 client gets a snapshot every 4 ms and
    // nudges its clock on almost every one (timing simulation of the stock client).
    ClientTimeline lan333;
    lan333.serverSnapshotsPerSecond = 250;
    runPattern(lan333, {2, 3, 4, 3}, 5000);
    check(!lan333.haxForMixRun(), "honest 333 nudges on a fast LAN server do not prove hax");

    ClientTimeline lan333AtDefaultRate;
    runPattern(lan333AtDefaultRate, {2, 3, 4, 3}, 1000);
    check(lan333AtDefaultRate.haxForMixRun(),
          "the same nudges every 12 ms are too many for a 20 FPS server");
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

    // A PC that cannot hold 333 and makes 142-200 frames about half the time plays with
    // their physics, so it is hax (owner, 2026-12-16); it can cap at 250 instead.
    ClientTimeline struggling;
    for (int second = 0; second < 5; ++second)
    {
        struggling.runSequence({4, 5, 3, 6, 4, 5, 3, 5, 4, 6, 5, 4, 5, 4, 6, 3});
    }
    check(struggling.haxForMixRun(), "a 333 PC that keeps dropping to 142-200 frames is hax");

    // Three in a row are played with 142-200 physics, whatever the PC (owner, 2026-12-16).
    ClientTimeline threeInARow;
    threeInARow.runFrames(3, ONE_SECOND_AT_333);
    threeInARow.runSequence({4, 5, 3, 6, 5, 5, 5});
    check(threeInARow.haxForMixRun(), "three 200 FPS frames in a row make a mix run hax");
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

    // Recorded on dev: binds cycled 250, 125 and 333 just before switching to 142, then
    // jumps at 142 in a mix run. The frames before a switch do not matter.
    ClientTimeline afterCycling;
    afterCycling.walk();
    afterCycling.runSequence({4, 4, 8, 8, 3, 3, 4, 8, 3, 4, 8, 3, 4});
    afterCycling.runFrames(7, 40);
    afterCycling.fly();
    afterCycling.runFrames(7, 3);
    check(afterCycling.haxForMixRun(), "142 FPS in the air after cycling binds proves hax");

    ClientTimeline fromTheStart;
    fromTheStart.runFrames(6, ONE_SECOND_AT_125);
    check(fromTheStart.haxForMixRun(), "a whole run at 166 FPS proves hax");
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

static void groundFramesCountOnlyWhenTheyCanMatter()
{
    ClientTimeline standing;
    standing.standStill();
    standing.runFrames(8, ONE_SECOND_AT_125);
    standing.runFrames(4, ONE_SECOND_AT_250);
    standing.runFrames(5, ONE_SECOND_AT_125);
    standing.runFrames(1, 1000);
    runPattern(standing, {1, 8}, 1000);
    check(standing.reports.empty(), "standing still at any FPS changes nothing");

    ClientTimeline walking;
    walking.walk();
    walking.runFrames(8, ONE_SECOND_AT_125);
    walking.runFrames(3, ONE_SECOND_AT_333);
    walking.runFrames(6, ONE_SECOND_AT_125);
    walking.runFrames(10, 100);
    check(walking.reports.empty(), "walking at 142-333 or a slow cap changes nothing");

    // Recorded on dev: walking at 333 after spawning, with one 1 or 2 ms clock nudge per
    // snapshot. The nudges are as short as 500/1000 frames, but the 3 ms frames between
    // them show the client runs at 333.
    ClientTimeline walking333;
    walking333.walk();
    for (int snapshot = 0; snapshot < 40; ++snapshot)
    {
        walking333.runFrames(3, 15);
        walking333.runSequence({snapshot % 2 == 0 ? 1 : 2});
    }
    check(walking333.reports.empty(), "walking at 333 with clock nudges proves nothing");

    ClientTimeline walking1000;
    walking1000.walk();
    walking1000.runFrames(8, ONE_SECOND_AT_125);
    walking1000.runFrames(1, 3);
    check(walking1000.haxForMixRun(), "walking at 1000 FPS proves hax");

    ClientTimeline slide;
    slide.slideOnSlickGround();
    slide.runFrames(8, ONE_SECOND_AT_125);
    slide.runFrames(5, 3);
    check(slide.modeFor125Run() == FAST_FRAMES_HAX, "sliding on slick ground counts like air");
}

static void takeoffsAndLandingsCount()
{
    // Standing at 250, then a takeoff command and two air frames: the takeoff starts on
    // the ground but ends in the air.
    ClientTimeline takeoff;
    takeoff.standStill();
    // The timeline starts in the air, so its first ground frame is a landing.
    takeoff.runFrames(8, ONE_SECOND_AT_125);
    takeoff.runFrames(4, ONE_SECOND_AT_250);
    takeoff.fly();
    takeoff.runFrames(4, 2);
    check(takeoff.reports.empty(), "two fast frames from the takeoff prove nothing yet");
    takeoff.runFrames(4, 1);
    check(takeoff.modeFor125Run() == FAST_FRAMES_MIX, "the third fast air frame proves mix");

    // A bunny hop: landing command (starts in the air), one ground command, jump again.
    ClientTimeline bunnyHop;
    bunnyHop.runFrames(8, ONE_SECOND_AT_125);
    bunnyHop.runFrames(5, 1);
    bunnyHop.standStill();
    bunnyHop.runFrames(5, 1);
    bunnyHop.fly();
    bunnyHop.runFrames(5, 1);
    check(bunnyHop.modeFor125Run() == FAST_FRAMES_HAX,
          "landing, ground contact and the next takeoff of a bunny hop all count");

    ClientTimeline groundBetween;
    groundBetween.runFrames(8, ONE_SECOND_AT_125);
    groundBetween.runFrames(5, 1);
    groundBetween.standStill();
    groundBetween.runFrames(5, 1);
    groundBetween.runFrames(5, 30);
    groundBetween.fly();
    groundBetween.runFrames(5, 1);
    check(groundBetween.modeFor125Run() == FAST_FRAMES_HAX,
          "ground frames neither add to nor break a run of fast frames");
}

static void switchingOnTheGroundBeforeAJump()
{
    ClientTimeline fromSteady333;
    fromSteady333.walk();
    fromSteady333.runFrames(3, ONE_SECOND_AT_333);
    fromSteady333.runFrames(5, 50);
    check(fromSteady333.reports.empty(), "333 and 200 FPS while walking prove nothing by themselves");
    fromSteady333.fly();
    fromSteady333.runFrames(5, 3);
    check(fromSteady333.haxForMixRun(),
          "a switch from 333 to 200 on the ground is caught in the air");
}

static void slowCapSteps()
{
    ClientTimeline atApex;
    atApex.runFrames(8, ONE_SECOND_AT_125);
    atApex.runFrames(10, 2);
    check(atApex.reports.empty(), "two 100 FPS frames prove nothing yet");
    atApex.runFrames(10, 1);
    check(atApex.haxForMixRun() && atApex.modeFor125Run() == FAST_FRAMES_HAX,
          "a switch from steady 125 to 100 FPS in the air proves hax");

    ClientTimeline nudged;
    nudged.runFrames(4, ONE_SECOND_AT_250);
    nudged.runSequence({10, 10, 11, 10, 10, 9, 10, 10});
    check(nudged.haxForMixRun(), "a slow cap with clock nudges still proves hax");

    ClientTimeline stutter;
    stutter.runFrames(8, ONE_SECOND_AT_125);
    stutter.runSequence({12, 9, 15, 10, 18, 11, 9, 14, 8});
    check(stutter.reports.empty(), "an irregular slow-down of a weak PC proves nothing");

    // Every rate other than 125, 250 and 333 is hax (owner, 2026-12-16): a steady rate
    // below 125 in the air counts, whatever came before it.
    ClientTimeline steady100;
    for (int second = 0; second < 10; ++second)
    {
        steady100.runFrames(10, 100);
    }
    check(steady100.haxForMixRun(), "a steady 100 FPS in the air proves hax");

    ClientTimeline afterCycling;
    afterCycling.runSequence({4, 4, 8, 8, 3, 3, 4, 8, 3, 4, 8, 3, 4});
    afterCycling.runFrames(10, 3);
    check(afterCycling.haxForMixRun(), "100 FPS in the air after cycling binds proves hax");

    // 60 FPS: 17, 17, 16 ms, never three of one length.
    ClientTimeline fps60;
    fps60.runFrames(8, ONE_SECOND_AT_125);
    fps60.runSequence({17, 17, 16});
    check(fps60.haxForMixRun(), "60 FPS in the air proves hax within three frames");

    ClientTimeline onTheGround;
    onTheGround.walk();
    onTheGround.runFrames(8, ONE_SECOND_AT_125);
    onTheGround.runFrames(10, 500);
    check(onTheGround.reports.empty(), "a steady 100 FPS on the ground changes nothing");

    // 43 FPS: the client's limiter makes 23 ms frames with an occasional 24.
    ClientTimeline fps43;
    fps43.runFrames(8, ONE_SECOND_AT_125);
    fps43.runSequence({23, 24, 23});
    check(fps43.haxForMixRun(), "43 FPS in the air proves hax within three frames");

    ClientTimeline tooSlow;
    tooSlow.runFrames(8, ONE_SECOND_AT_125);
    tooSlow.runFrames(60, 20);
    check(tooSlow.reports.empty(), "frames slower than the server's frames are a stall, not a cap");
}

static void groundSurfaceIsCheckedOnlyWhenNeeded()
{
    ClientTimeline client;
    client.standStill();
    client.runFrames(8, 10);
    FrameMovement standing = client.movement;
    check(!FPS_NeedsGroundSurface(client.evidence, client.commandTimeMs + 8, standing),
          "a 125 FPS frame never needs the surface");
    check(FPS_NeedsGroundSurface(client.evidence, client.commandTimeMs + 5, standing),
          "a fast frame standing on the ground needs the surface");
    client.fly();
    client.runFrames(5, 1);
    check(!FPS_NeedsGroundSurface(client.evidence, client.commandTimeMs + 5, standing),
          "a frame starting in the air counts without the surface");

    // Once a run is proven mix, 250/333 ground frames can prove nothing more, so a
    // player at 333 costs no trace; hax frames still can.
    ClientTimeline at333;
    at333.runFrames(3, ONE_SECOND_AT_333);
    at333.walk();
    at333.runFrames(3, 10);
    FrameMovement walking = at333.movement;
    check(!FPS_NeedsGroundSurface(at333.evidence, at333.commandTimeMs + 3, walking),
          "a 333 ground frame after mix was proven needs no surface");
    check(FPS_NeedsGroundSurface(at333.evidence, at333.commandTimeMs + 5, walking),
          "a 200 FPS ground frame still needs the surface");
    check(!FPS_NeedsGroundSurface(at333.evidence, at333.commandTimeMs + 60, walking),
          "a stalled frame never needs the surface");
}

// A load restores the save's FPS mode and re-arms the reports. Whether the player still
// plays at a faster FPS is decided by the next frames that count, as at any other time.
static void loadsOnlyRestoreTheMode()
{
    ClientTimeline client;
    client.runFrames(3, ONE_SECOND_AT_333);
    check(client.modeFor125Run() == FAST_FRAMES_MIX, "333 in the air makes a 125 run mix");

    // Load a 125 save, onto the ground, while still playing at 333.
    FPS_RearmFastFrameReports(client.evidence);
    client.standStill();
    client.runFrames(3, ONE_SECOND_AT_333);
    check(client.reports.size() == 1, "standing at 333 after the load changes nothing");

    client.fly();
    client.runFrames(3, 1);
    check(client.reports.size() == 2 && client.modeFor125Run() == FAST_FRAMES_MIX,
          "the first air frame after the load makes the run mix again");
}

// The owner's rule (2026-12-16), written out independently of the production code:
// 8, 4 and 3 ms are 125, 250 and 333; every other frame time up to the server's 50 ms
// frame is hax. Slower frames are a stalled game.
enum ExpectedFinding
{
    EXPECT_NOTHING,
    EXPECT_MIX,
    EXPECT_HAX
};

static const int SLOWEST_MATRIX_FRAME_MS = 60;
static const int SERVER_FRAME_MS = 50;

static ExpectedFinding expectedFinding(int frameMs)
{
    if (frameMs == 8 || frameMs > SERVER_FRAME_MS)
    {
        return EXPECT_NOTHING;
    }
    if (frameMs == 3 || frameMs == 4)
    {
        return EXPECT_MIX;
    }
    return EXPECT_HAX;
}

// Whether a timeline's reports are exactly what the frame time should prove.
static bool provesExpected(const ClientTimeline &client, ExpectedFinding expected)
{
    switch (expected)
    {
    case EXPECT_NOTHING:
        return client.reports.empty();
    case EXPECT_MIX:
        return client.modeFor125Run() == FAST_FRAMES_MIX && !client.haxForMixRun();
    case EXPECT_HAX:
        return client.modeFor125Run() == FAST_FRAMES_HAX && client.haxForMixRun();
    }
    return false;
}

// A short burst at the frame time, in the air, after a steady 125 run.
static void matrixBurstAfter125(int frameMs)
{
    ClientTimeline threeFrames;
    threeFrames.runFrames(8, ONE_SECOND_AT_125);
    threeFrames.runFrames(frameMs, 3);
    threeFrames.runFrames(8, ONE_SECOND_AT_125);
    checkFrameTime(provesExpected(threeFrames, expectedFinding(frameMs)), frameMs,
                   "three in the air after 125 prove what the frame time is");

    ClientTimeline twoFrames;
    twoFrames.runFrames(8, ONE_SECOND_AT_125);
    twoFrames.runFrames(frameMs, 2);
    twoFrames.runFrames(8, ONE_SECOND_AT_125);
    checkFrameTime(twoFrames.reports.empty(), frameMs, "two in the air are within the tolerance");

    ClientTimeline slick;
    slick.slideOnSlickGround();
    slick.runFrames(8, ONE_SECOND_AT_125);
    slick.runFrames(frameMs, 3);
    checkFrameTime(provesExpected(slick, expectedFinding(frameMs)), frameMs,
                   "three on slick ground count like air");
}

// The same burst in a mix run: a steady 333 in the air first.
static void matrixBurstInMixRun(int frameMs)
{
    ClientTimeline mixRun;
    mixRun.runFrames(3, ONE_SECOND_AT_333);
    mixRun.runFrames(frameMs, 3);
    mixRun.runFrames(3, ONE_SECOND_AT_333);
    checkFrameTime(mixRun.haxForMixRun() == (expectedFinding(frameMs) == EXPECT_HAX), frameMs,
                   "three in the air make a mix run hax exactly when they are hax");

    ClientTimeline from250;
    from250.runFrames(4, ONE_SECOND_AT_250);
    from250.runFrames(frameMs, 3);
    checkFrameTime(from250.haxForMixRun() == (expectedFinding(frameMs) == EXPECT_HAX), frameMs,
                   "three in the air after 250 make a mix run hax exactly when they are hax");
}

// Nothing before the switch hides it: cycled binds, standing at 1000, a load.
static void matrixBurstAfterTricks(int frameMs)
{
    const bool expectHax = expectedFinding(frameMs) == EXPECT_HAX;

    ClientTimeline afterCycling;
    afterCycling.runFrames(3, ONE_SECOND_AT_333);
    afterCycling.walk();
    afterCycling.runSequence({4, 4, 8, 8, 3, 3, 4, 8, 3, 4, 8, 3, 4, 8, 4, 3});
    afterCycling.fly();
    afterCycling.runFrames(frameMs, 3);
    checkFrameTime(afterCycling.haxForMixRun() == expectHax, frameMs,
                   "cycling binds just before does not hide the frames");

    ClientTimeline afterStanding1000;
    afterStanding1000.runFrames(3, ONE_SECOND_AT_333);
    afterStanding1000.standStill();
    afterStanding1000.runFrames(1, 300);
    afterStanding1000.runFrames(frameMs, 5);
    afterStanding1000.fly();
    afterStanding1000.runFrames(frameMs, 3);
    checkFrameTime(afterStanding1000.haxForMixRun() == expectHax, frameMs,
                   "standing at 1000 and at the frame time before a jump does not hide it");

    ClientTimeline afterLoad;
    afterLoad.runFrames(3, ONE_SECOND_AT_333);
    FPS_RearmFastFrameReports(afterLoad.evidence);
    afterLoad.standStill();
    afterLoad.runFrames(frameMs, 50);
    const bool standingProvedNothing = afterLoad.reports.size() == 1;
    afterLoad.fly();
    afterLoad.runFrames(frameMs, 3);
    checkFrameTime(standingProvedNothing && afterLoad.haxForMixRun() == expectHax, frameMs,
                   "after a load, standing proves nothing and the jump decides");
}

// On walkable ground only 500/1000 FPS counts, and only while moving.
static void matrixOnTheGround(int frameMs)
{
    ClientTimeline walking;
    walking.walk();
    walking.runFrames(8, ONE_SECOND_AT_125);
    walking.runFrames(frameMs, 1000 / frameMs);
    const bool walkingHax = frameMs <= 2;
    checkFrameTime(walking.haxForMixRun() == walkingHax &&
                       (walkingHax || walking.reports.empty()),
                   frameMs, "walking proves hax only at 500/1000");

    ClientTimeline standing;
    standing.standStill();
    standing.runFrames(8, ONE_SECOND_AT_125);
    standing.runFrames(frameMs, 1000 / frameMs);
    checkFrameTime(standing.reports.empty(), frameMs, "standing still proves nothing");
}

// A hax frame alternating with a 125/250/333 frame never makes 3 in a row; it is
// still far more often than clock nudges.
static void matrixAlternation(int frameMs)
{
    if (expectedFinding(frameMs) != EXPECT_HAX || frameMs >= 8)
    {
        return;
    }
    const int standardFrameMs[] = {3, 4, 8};
    for (int standardMs : standardFrameMs)
    {
        ClientTimeline alternating;
        alternating.runFrames(standardMs, 200);
        runPattern(alternating, {frameMs, standardMs}, 200);
        char scenario[128];
        std::snprintf(scenario, sizeof(scenario), "alternating with %d ms proves hax", standardMs);
        checkFrameTime(alternating.haxForMixRun(), frameMs, scenario);
    }
}

// Honest clients at 125, 250 and 333 nudge one frame per snapshot by 1 ms, or 2 ms back
// after extrapolating. Over ten seconds in the air that proves only their category.
static void matrixHonestNudges()
{
    const int standardFrameMs[] = {8, 4, 3};
    const int snapshotsPerSecond[] = {20, 30};
    for (int standardMs : standardFrameMs)
    {
        for (int snapshotRate : snapshotsPerSecond)
        {
            ClientTimeline honest;
            honest.serverSnapshotsPerSecond = snapshotRate;
            const int snapshotMs = 1000 / snapshotRate;
            const int nudges[] = {+1, -1, -2, +1, -1};
            for (int snapshot = 0; snapshot < 10 * snapshotRate; ++snapshot)
            {
                const int nudgeMs = nudges[snapshot % 5];
                honest.runFrames(standardMs, snapshotMs / standardMs - 1);
                honest.runFrames(standardMs + nudgeMs, 1);
            }
            const ExpectedFinding expected = expectedFinding(standardMs);
            char scenario[128];
            std::snprintf(scenario, sizeof(scenario),
                          "honest nudges at %d snapshots a second prove only the category",
                          snapshotRate);
            checkFrameTime(provesExpected(honest, expected), standardMs, scenario);
        }
    }
}

static void frameTimeMatrix()
{
    for (int frameMs = 1; frameMs <= SLOWEST_MATRIX_FRAME_MS; ++frameMs)
    {
        matrixBurstAfter125(frameMs);
        matrixBurstInMixRun(frameMs);
        matrixBurstAfterTricks(frameMs);
        matrixOnTheGround(frameMs);
        matrixAlternation(frameMs);
    }
    matrixHonestNudges();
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
    groundFramesCountOnlyWhenTheyCanMatter();
    takeoffsAndLandingsCount();
    switchingOnTheGroundBeforeAJump();
    slowCapSteps();
    groundSurfaceIsCheckedOnlyWhenNeeded();
    loadsOnlyRestoreTheMode();
    reportsGrowUntilRearmed();
    frameTimeMatrix();
    std::printf("FPS FAST FRAMES COMPLETE checks=%d\n", checks);
}
