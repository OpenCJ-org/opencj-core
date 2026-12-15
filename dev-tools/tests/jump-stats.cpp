// Feed synthetic air frames, takeoffs and bounces through the production jump
// stats rules. Speeds are horizontal units per second; each air frame gives the
// speed before it, the best the frame could reach and what it reached.
#include "../../server-ext/opencj_jumpstats_logic.hpp"
#include <cstdio>
#include <cstdlib>
#include <cmath>

static int checks;

static void check(bool passed, const char *scenario)
{
    ++checks;
    if (!passed)
    {
        std::fprintf(stderr, "JUMP STATS FAIL: %s\n", scenario);
        std::exit(1);
    }
}

static void checkInt(int actual, int expected, const char *scenario)
{
    ++checks;
    if (actual != expected)
    {
        std::fprintf(stderr, "JUMP STATS FAIL: %s (expected %d, actual %d)\n", scenario, expected,
                     actual);
        std::exit(1);
    }
}

// count frames on one side, each able to gain bestGain and gaining gained.
static void addFrames(JumpStatsJump &jump, int side, int count, float startSpeed, float bestGain,
                      float gained)
{
    float speed = startSpeed;
    for (int frame = 0; frame < count; ++frame)
    {
        JumpStats_AddAirFrame(jump, side, speed, speed + bestGain, speed + gained);
        speed += gained;
    }
}

static void keysChooseTheSide()
{
    checkInt(JumpStats_SideFromRightMove(-127), JUMPSTATS_SIDE_LEFT, "A is the left side");
    checkInt(JumpStats_SideFromRightMove(127), JUMPSTATS_SIDE_RIGHT, "D is the right side");
    checkInt(JumpStats_SideFromRightMove(0), JUMPSTATS_SIDE_NONE, "no strafe key, or both");
}

static void efficiencyComparesWithTheBestFrame()
{
    checkInt(JumpStats_EfficiencyPercent(10.0f, 10.0f), 100, "every frame at its best");
    checkInt(JumpStats_EfficiencyPercent(5.0f, 10.0f), 50, "half of the possible gain");
    checkInt(JumpStats_EfficiencyPercent(9.999f, 10.0f), 99, "just short of the best rounds down");
    checkInt(JumpStats_EfficiencyPercent(-3.0f, 10.0f), 0, "losing speed shows 0");
    checkInt(JumpStats_EfficiencyPercent(0.0f, 0.0f), JUMPSTATS_UNAVAILABLE,
             "nothing could gain, as at 500 or 1000 FPS");
}

static void strafesSplitAtSideChanges()
{
    // A for 10 frames at its best (+1 each), 4 frames with no key that could
    // each have gained 1, D for 10 frames gaining half (+0.5 of 1), A again for
    // 5 frames losing 1 each (best was to keep the speed).
    JumpStatsJump jump;
    JumpStats_Begin(jump);
    addFrames(jump, JUMPSTATS_SIDE_LEFT, 10, 300.0f, 1.0f, 1.0f);
    addFrames(jump, JUMPSTATS_SIDE_NONE, 4, 310.0f, 1.0f, 0.0f);
    addFrames(jump, JUMPSTATS_SIDE_RIGHT, 10, 310.0f, 1.0f, 0.5f);
    addFrames(jump, JUMPSTATS_SIDE_LEFT, 5, 315.0f, 0.0f, -1.0f);

    checkInt(jump.strafeCount, 3, "three strafes: A, D, A; key-less frames start none");
    checkInt(JumpStats_EfficiencyPercent(jump.strafes[0].gainedSpeed, jump.strafes[0].possibleGain),
             100, "first strafe at its best");
    checkInt(JumpStats_EfficiencyPercent(jump.strafes[1].gainedSpeed, jump.strafes[1].possibleGain),
             50, "second strafe gained half");
    checkInt(JumpStats_EfficiencyPercent(jump.strafes[2].gainedSpeed, jump.strafes[2].possibleGain),
             JUMPSTATS_UNAVAILABLE, "third strafe could gain nothing");
    // Strafe frames only: gained 10 + 5 - 5 = 10 of 10 + 10 + 0 = 20 possible.
    checkInt(JumpStats_EfficiencyPercent(jump.gainedSpeed, jump.possibleGain), 50,
             "the average covers the strafes, losses included, not key-less frames");

    checkInt(JumpStats_StrafePercent(jump, 0), 100, "first slot shows the first strafe");
    checkInt(JumpStats_StrafePercent(jump, 2), JUMPSTATS_UNAVAILABLE, "third slot: nothing could gain");
    checkInt(JumpStats_StrafePercent(jump, 3), JUMPSTATS_NO_STRAFE, "fourth slot: no fourth strafe");
    checkInt(JumpStats_StrafePercent(jump, -1), JUMPSTATS_NO_STRAFE, "a negative slot is empty");
}

static void manyStrafesKeepTheFirstSixteen()
{
    JumpStatsJump jump;
    JumpStats_Begin(jump);
    for (int strafe = 0; strafe < 20; ++strafe)
    {
        int side = strafe % 2 == 0 ? JUMPSTATS_SIDE_LEFT : JUMPSTATS_SIDE_RIGHT;
        addFrames(jump, side, 3, 300.0f + strafe * 3.0f, 1.0f, 1.0f);
    }
    checkInt(jump.strafeCount, JUMPSTATS_MAX_STRAFES, "strafes beyond sixteen are not listed");
    checkInt(jump.totalStrafeCount, 20, "every strafe is counted");
    check(jump.possibleGain == 60.0f && jump.gainedSpeed == 60.0f,
          "strafes beyond sixteen still count for the jump");
    // The 16th listed strafe gained 3; the 18th, on the same side, must not add to it.
    check(jump.strafes[15].gainedSpeed == 3.0f, "an unlisted strafe never adds to a listed one");
}

static void weakFinalStrafeIsLeftOut()
{
    // A, D at their best, then a final A tap gaining 0.5 of 10 possible (5%).
    JumpStatsJump jump;
    JumpStats_Begin(jump);
    addFrames(jump, JUMPSTATS_SIDE_LEFT, 10, 300.0f, 1.0f, 1.0f);
    addFrames(jump, JUMPSTATS_SIDE_RIGHT, 10, 310.0f, 1.0f, 1.0f);
    addFrames(jump, JUMPSTATS_SIDE_LEFT, 10, 320.0f, 1.0f, 0.05f);
    JumpStats_DropWeakFinalStrafe(jump);
    checkInt(jump.totalStrafeCount, 2, "a 5% final strafe is not counted");
    checkInt(jump.strafeCount, 2, "a 5% final strafe is not listed");
    checkInt(JumpStats_EfficiencyPercent(jump.gainedSpeed, jump.possibleGain), 100,
             "a 5% final strafe does not lower the average");
    JumpStats_DropWeakFinalStrafe(jump);
    checkInt(jump.totalStrafeCount, 2, "only the final strafe is checked, once");

    // Exactly 10% stays.
    JumpStats_Begin(jump);
    addFrames(jump, JUMPSTATS_SIDE_LEFT, 10, 300.0f, 1.0f, 1.0f);
    addFrames(jump, JUMPSTATS_SIDE_RIGHT, 10, 310.0f, 1.0f, 0.1f);
    JumpStats_DropWeakFinalStrafe(jump);
    checkInt(jump.totalStrafeCount, 2, "a 10% final strafe still counts");

    // A final strafe where nothing could gain is left out too.
    JumpStats_Begin(jump);
    addFrames(jump, JUMPSTATS_SIDE_LEFT, 10, 300.0f, 1.0f, 1.0f);
    addFrames(jump, JUMPSTATS_SIDE_RIGHT, 3, 310.0f, 0.0f, 0.0f);
    JumpStats_DropWeakFinalStrafe(jump);
    checkInt(jump.totalStrafeCount, 1, "a final strafe that could gain nothing is not counted");

    // Beyond the sixteen listed strafes the final one comes off the count and the
    // average while the listed ones stay as they were.
    JumpStats_Begin(jump);
    for (int strafe = 0; strafe < 19; ++strafe)
    {
        int side = strafe % 2 == 0 ? JUMPSTATS_SIDE_LEFT : JUMPSTATS_SIDE_RIGHT;
        addFrames(jump, side, 3, 300.0f + strafe * 3.0f, 1.0f, 1.0f);
    }
    addFrames(jump, JUMPSTATS_SIDE_RIGHT, 3, 400.0f, 1.0f, 0.0f);
    JumpStats_DropWeakFinalStrafe(jump);
    checkInt(jump.totalStrafeCount, 19, "an unlisted weak final strafe is not counted");
    checkInt(jump.strafeCount, JUMPSTATS_MAX_STRAFES, "the listed strafes stay");
    check(jump.possibleGain == 57.0f && jump.gainedSpeed == 57.0f,
          "an unlisted weak final strafe does not lower the average");

    // Key-less frames before and after a strafe do not lower the average: one
    // strafe at 99% averages 99%.
    JumpStats_Begin(jump);
    addFrames(jump, JUMPSTATS_SIDE_NONE, 10, 300.0f, 1.0f, 0.0f);
    addFrames(jump, JUMPSTATS_SIDE_LEFT, 10, 300.0f, 1.0f, 0.995f);
    addFrames(jump, JUMPSTATS_SIDE_NONE, 10, 310.0f, 1.0f, 0.0f);
    JumpStats_DropWeakFinalStrafe(jump);
    checkInt(JumpStats_StrafePercent(jump, 0), 99, "the strafe shows 99");
    checkInt(JumpStats_EfficiencyPercent(jump.gainedSpeed, jump.possibleGain), 99,
             "one strafe at 99 averages 99 whatever the key-less frames lost");
}

static void bunnyHopChainsAreOneJump()
{
    check(JumpStats_IsBunnyHop(1000, 1000) && JumpStats_IsBunnyHop(1000, 1100),
          "jumping again within 100 ms of landing is a bunny hop");
    check(!JumpStats_IsBunnyHop(1000, 1101) && !JumpStats_IsBunnyHop(1000, 999),
          "later, or before the landing, is a new jump");
    check(!JumpStats_HasLandingEnded(1000, 1100) && JumpStats_HasLandingEnded(1000, 1101),
          "a landing ends the jump once no bunny hop can follow");
    check(JumpStats_HasLandingEnded(1000, 900), "a clock that went back ends it too");

    // Strafes count across the hops; the newest bounce of the chain is kept.
    const float faceNormal[3] = {0.0f, -0.93f, 0.36f};
    const float firstApproach[3] = {0.0f, 300.0f, -400.0f};
    const float secondApproach[3] = {0.0f, 500.0f, -400.0f};
    JumpStatsJump jump;
    JumpStats_Begin(jump);
    addFrames(jump, JUMPSTATS_SIDE_LEFT, 10, 300.0f, 1.0f, 1.0f);
    JumpStats_SetBounce(jump, firstApproach, faceNormal, 300.0f, false, 0.0f, 0.0f);
    JumpStats_SetBounce(jump, secondApproach, faceNormal, 300.0f, false, 0.0f, 0.0f);
    checkInt(int(jump.bounce.approachSpeed), 300, "one hop bounces once");
    JumpStats_ContinueChain(jump);
    addFrames(jump, JUMPSTATS_SIDE_RIGHT, 10, 310.0f, 1.0f, 1.0f);
    checkInt(jump.totalStrafeCount, 2, "the next hop's strafe adds to the chain");
    checkInt(int(jump.bounce.approachSpeed), 300, "a hop without a bounce keeps the chain's bounce");
    JumpStats_ContinueChain(jump);
    JumpStats_SetBounce(jump, secondApproach, faceNormal, 300.0f, false, 0.0f, 0.0f);
    checkInt(int(jump.bounce.approachSpeed), 500, "a later hop's bounce replaces the earlier one");
}

static void displayValuesStayInRange()
{
    checkInt(JumpStats_DisplayValue(412.6f, 9999), 413, "ordinary speeds round to whole units");
    checkInt(JumpStats_DisplayValue(1e30f, 9999), 9999, "a huge speed shows the limit");
    checkInt(JumpStats_DisplayValue(INFINITY, 9999), 9999, "an infinite speed shows the limit");
    checkInt(JumpStats_DisplayValue(NAN, 9999), 0, "not a number shows 0");
    checkInt(JumpStats_DisplayValue(-5.0f, 9999), 0, "a negative value shows 0");
    checkInt(JumpStats_DisplayValue(90.4f, 90), 90, "an angle stays within 90 degrees");
}

static void bounceAngleIsMeasuredIntoTheFace()
{
    // A face of about 68 degrees facing -x.
    const float faceNormal[3] = {-0.93f, 0.0f, 0.37f};
    const float headOn[3] = {300.0f, 0.0f, -100.0f};
    const float alongFace[3] = {0.0f, 300.0f, -100.0f};
    const float diagonal[3] = {300.0f, 300.0f, -100.0f};
    JumpStatsJump jump;

    JumpStats_Begin(jump);
    JumpStats_SetBounce(jump, headOn, faceNormal, 250.0f, true, 250.0f, 250.0f);
    checkInt(int(lroundf(jump.bounce.approachAngleDegrees)), 90, "head-on is 90 degrees");
    checkInt(int(lroundf(jump.bounce.approachSpeed)), 300, "approach speed is horizontal");

    JumpStats_Begin(jump);
    JumpStats_SetBounce(jump, alongFace, faceNormal, 50.0f, true, 250.0f, 50.0f);
    checkInt(int(lroundf(jump.bounce.approachAngleDegrees)), 0, "along the face is 0 degrees");

    JumpStats_Begin(jump);
    JumpStats_SetBounce(jump, diagonal, faceNormal, 200.0f, true, 250.0f, 200.0f);
    checkInt(int(lroundf(jump.bounce.approachAngleDegrees)), 45, "diagonal is 45 degrees");

    const float other[3] = {100.0f, 0.0f, 0.0f};
    JumpStats_SetBounce(jump, other, faceNormal, 10.0f, true, 250.0f, 10.0f);
    checkInt(int(lroundf(jump.bounce.approachAngleDegrees)), 45, "only the first bounce counts");
}

static void bounceHeightComparesTheRiseWithTheCap()
{
    const float faceNormal[3] = {-0.93f, 0.0f, 0.37f};
    const float approach[3] = {300.0f, 0.0f, -100.0f};
    JumpStatsJump jump;

    JumpStats_Begin(jump);
    JumpStats_SetBounce(jump, approach, faceNormal, 250.0f, true, 250.0f, 290.0f);
    checkInt(JumpStats_BounceHeightPercent(jump.bounce), 100, "a capped bounce reaches the most");
    checkInt(int(lroundf(JumpStats_BounceSpeedOverCap(jump.bounce))), 40, "speed the cap took off");

    // Rise grows with the square of the upward speed: half the cap is a quarter.
    JumpStats_Begin(jump);
    JumpStats_SetBounce(jump, approach, faceNormal, 125.0f, true, 250.0f, 125.0f);
    checkInt(JumpStats_BounceHeightPercent(jump.bounce), 25, "half the cap speed is 25% of the rise");
    checkInt(int(lroundf(JumpStats_BounceSpeedOverCap(jump.bounce))), 0, "an uncapped bounce loses nothing");

    JumpStats_Begin(jump);
    JumpStats_SetBounce(jump, approach, faceNormal, 0.0f, true, 0.0f, 120.0f);
    checkInt(JumpStats_BounceHeightPercent(jump.bounce), 0, "contact at the jump line rises nothing");

    JumpStats_Begin(jump);
    JumpStats_SetBounce(jump, approach, faceNormal, 225.0f, false, 0.0f, 0.0f);
    checkInt(JumpStats_BounceHeightPercent(jump.bounce), JUMPSTATS_UNAVAILABLE,
             "cap not reported by the engine");

    JumpStats_Begin(jump);
    checkInt(JumpStats_BounceHeightPercent(jump.bounce), JUMPSTATS_UNAVAILABLE, "no bounce");
}

// Jump stats show a bounce only once the contact that ends the jump confirms it;
// Pmove can still cut a stepped bounce to a weak hop ("mini bounce").
static void onlyRealBouncesAreRecorded()
{
    const float faceNormal[3] = {0.0f, -0.93f, 0.36f};
    const float approach[3] = {0.0f, 400.0f, -300.0f};
    const float laterApproach[3] = {0.0f, 600.0f, -300.0f};
    const int bounceCommandTime = 5000;
    JumpStatsJump jump;
    JumpStatsPendingBounce pending = {};

    JumpStats_Begin(jump);
    JumpStats_HoldBounce(pending, bounceCommandTime, approach, faceNormal, 250.0f, true, 250.0f,
                         250.0f);
    check(!jump.bounce.happened, "a held bounce is not shown before its contact");
    JumpStats_SettleBounce(jump, pending, bounceCommandTime, false);
    check(!jump.bounce.happened, "a weak hop is not shown as a bounce");
    check(!jump.hopBounced, "a weak hop leaves the hop free to record a bounce");

    JumpStats_HoldBounce(pending, bounceCommandTime, approach, faceNormal, 250.0f, true, 250.0f,
                         250.0f);
    JumpStats_SettleBounce(jump, pending, bounceCommandTime, true);
    check(jump.bounce.happened, "a real bounce is shown");
    checkInt(int(jump.bounce.approachSpeed), 400, "the shown bounce has its approach speed");
    checkInt(int(jump.bounce.upSpeed), 250, "the shown bounce has its upward speed");
    JumpStats_SettleBounce(jump, pending, bounceCommandTime, true);
    checkInt(int(jump.bounce.approachSpeed), 400, "a settled bounce is not recorded twice");

    JumpStats_Begin(jump);
    JumpStats_HoldBounce(pending, bounceCommandTime, approach, faceNormal, 250.0f, true, 250.0f,
                         250.0f);
    JumpStats_SettleBounce(jump, pending, bounceCommandTime + 8, true);
    check(!jump.bounce.happened, "a contact of another command does not confirm a held bounce");
    JumpStats_SettleBounce(jump, pending, bounceCommandTime, true);
    check(!jump.bounce.happened, "a held bounce is forgotten after any contact");

    // A bunny hop chain keeps its earlier real bounce when a later hop only weak hops.
    JumpStats_Begin(jump);
    JumpStats_HoldBounce(pending, bounceCommandTime, approach, faceNormal, 250.0f, true, 250.0f,
                         250.0f);
    JumpStats_SettleBounce(jump, pending, bounceCommandTime, true);
    JumpStats_ContinueChain(jump);
    JumpStats_HoldBounce(pending, bounceCommandTime + 400, laterApproach, faceNormal, 40.0f, true,
                         250.0f, 40.0f);
    JumpStats_SettleBounce(jump, pending, bounceCommandTime + 400, false);
    checkInt(int(jump.bounce.approachSpeed), 400, "a later weak hop keeps the chain's bounce");
}

int main()
{
    keysChooseTheSide();
    efficiencyComparesWithTheBestFrame();
    strafesSplitAtSideChanges();
    manyStrafesKeepTheFirstSixteen();
    weakFinalStrafeIsLeftOut();
    bunnyHopChainsAreOneJump();
    displayValuesStayInRange();
    bounceAngleIsMeasuredIntoTheFace();
    bounceHeightComparesTheRiseWithTheCap();
    onlyRealBouncesAreRecorded();
    std::printf("JUMP STATS COMPLETE checks=%d\n", checks);
}
