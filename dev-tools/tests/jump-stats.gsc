// Jump stats natives and command on an isolated server, plus real test-client
// jumps (straight up) for how jumps end: a jump survives a strafe-tracking reset
// in the air (the FPS history does that on every ground change and bounce), a
// load reports it at once, and a spawn discards it. Not covered: test clients'
// commands skip the client move hook (opencj_onClientMoveCommand) that real
// clients' packets pass, so their air frames and landings are never measured;
// strafe efficiency and landing reports need a real game client. The RPG row is
// script-side: its colour bands, the shared RPG timing, and which jump an RPG
// belongs to when the engine ended a jump the script has not taken yet. The
// panel hides after five minutes without a shown jump and when a run is created,
// restored or stopped or the checkpoint editor opens (state only: a test client
// has no client game to show the panel).
main()
{
    wait 2;
    level.jumpStatsChecks = 0;
    level.jumpStatsFailures = 0;
    player = playerChecks();
    nonPlayerChecks();
    rpgRuleChecks();
    if(isDefined(player))
    {
        jumpEndChecks(player);
        panelHidingChecks(player);
    }
    printf("JUMP STATS FIXTURE COMPLETE failures=" + level.jumpStatsFailures +
           " checks=" + level.jumpStatsChecks + "\n");
}

playerChecks()
{
    player = addTestClient();
    wait 0.5;
    check(isDefined(player), "test client created");
    if(!isDefined(player))
    {
        return;
    }
    // As events/playerconnect.gsc does: every jump report also reaches the tutorial tasks.
    player openCJ\tutorial::onPlayerConnect();
    player openCJ\tutorialTasks::onPlayerConnect();
    check(player setJumpStatsEnabled(true) == 1, "turning jump stats on succeeds");
    check(!isDefined(player takeJumpStatsReport()), "no report before any landing");
    check(player endJumpStats(true) == 1, "ending with no jump in progress succeeds");
    check(!isDefined(player takeJumpStatsReport()), "ending with no jump reports nothing");
    check(player setJumpStatsEnabled(false) == 1, "turning jump stats off succeeds");
    check(!isDefined(player takeJumpStatsReport()), "no report while off");

    player openCJ\jumpStats::_onSetting(true);
    check(player openCJ\jumpStats::_isOn(), "the jumpstats setting turns jump stats on");
    player openCJ\jumpStats::_onSetting(false);
    check(!player openCJ\jumpStats::_isOn(), "the jumpstats setting turns jump stats off");

    // The panel update: a malformed report is ignored, a full one sends every value
    // in one client dvar command (a script error fails the test).
    player openCJ\jumpStats::_showReport(strTok("1 2 3", " "));
    fullReport = [];
    for(i = 0; i < openCJ\jumpStats::reportFieldCount(); i++)
    {
        fullReport[i] = 0;
    }
    fullReport[0] = 8;
    fullReport[8] = 2;
    player openCJ\jumpStats::_showReport(fullReport);
    check(true, "a full report reaches the panel without a script error");
    check(!openCJ\jumpStats::_reportBounced(fullReport), "a jump without a bounce is not shown");
    fullReport[9] = 1;
    check(openCJ\jumpStats::_reportBounced(fullReport), "a jump with a bounce is shown");
    check(!openCJ\jumpStats::_reportBounced(strTok("1 2 3", " ")), "a malformed report is not shown");
    rpg = spawnStruct();
    rpg.angle = 84.5;
    rpg.timing = spawnStruct();
    rpg.timing.kind = "late";
    rpg.timing.ms = 16;
    player openCJ\jumpStats::_showReport(fullReport, rpg);
    check(true, "a report with an RPG reaches the panel without a script error");

    // The shared RPG timing (also the rpgtiming print), by command times.
    player.bounceTime = 1000;
    timing = player openCJ\measurements::getRPGTiming(true, 1016);
    check(isDefined(timing) && timing.kind == "late" && timing.ms == 16,
          "an RPG 16 ms after a bounce is late by 16 ms");
    timing = player openCJ\measurements::getRPGTiming(true, 1000);
    check(isDefined(timing) && timing.kind == "perfect",
          "an RPG on the bounce's command time after it is perfect, not late by 0 ms");
    check(!isDefined(player openCJ\measurements::getRPGTiming(true, 1500)),
          "an RPG 500 ms after a bounce has no timing");
    player.rpgTime = 2000;
    timing = player openCJ\measurements::getRPGTiming(false, 2000);
    check(isDefined(timing) && timing.kind == "perfect", "a bounce on the RPG's command time is perfect");
    timing = player openCJ\measurements::getRPGTiming(false, 2024);
    check(isDefined(timing) && timing.kind == "early" && timing.ms == 24,
          "a bounce 24 ms after the RPG makes it early by 24 ms");
    player.bounceTime = undefined;
    player.rpgTime = undefined;
    return player;
}

// The run state is synthetic; the player is a real engine client standing still.
preparePlayer(player)
{
    player.sessionTeam = "allies";
    player.sessionState = "playing";
    player.pers["team"] = "allies";
    spawnpoints = getEntArray("mp_dm_spawn", "classname");
    minimumClearanceUnits = 160;
    chosen = spawnpoints[0];
    for(i = 0; i < spawnpoints.size; i++)
    {
        start = spawnpoints[i].origin + (0, 0, 8);
        trace = bulletTrace(start, start + (0, 0, minimumClearanceUnits), false, undefined);
        if(trace["fraction"] == 1)
        {
            chosen = spawnpoints[i];
            break;
        }
    }
    player.jumpStatsSpawn = chosen;
}

// Respawn on the ground and press jump until the test client leaves it. Right after
// a spawn the engine ignores jump until every button was released (pm_flags 0x400),
// so a press can be lost; release and press again.
jumpFromGround(player)
{
    player spawn(player.jumpStatsSpawn.origin + (0, 0, 16), player.jumpStatsSpawn.angles);
    player botStop();
    player freezeControls(false);
    settleFrameLimit = 40;
    for(i = 0; i < settleFrameLimit && !player isOnGround(); i++)
    {
        wait 0.05;
    }
    wait 0.2;
    pressAttemptLimit = 3;
    pressFrameLimit = 10;
    for(attempt = 0; attempt < pressAttemptLimit && player isOnGround(); attempt++)
    {
        player botAction("-gostand");
        wait 0.2;
        player botAction("+gostand");
        for(i = 0; i < pressFrameLimit && player isOnGround(); i++)
        {
            wait 0.05;
        }
    }
    player botAction("-gostand");
    // Leave whatever an earlier landing reported.
    player takeJumpStatsReport();
    return !player isOnGround();
}

waitForLanding(player)
{
    landingFrameLimit = 60;
    for(i = 0; i < landingFrameLimit && !player isOnGround(); i++)
    {
        wait 0.05;
    }
    // The landing command reports; give the script one more frame.
    wait 0.1;
}

jumpEndChecks(player)
{
    preparePlayer(player);
    // On without the report thread, so this test takes the reports itself.
    player.jumpStatsOn = true;
    player setJumpStatsEnabled(true);

    check(jumpFromGround(player), "test client jumps");
    wait 0.1;
    // What the FPS history does when the player leaves the ground.
    player resetStrafeTracking();
    wait 0.1;
    player openCJ\jumpStats::onRPGFired(85);
    player openCJ\jumpStats::onLoadPosition();
    report = player.jumpStatsPendingReport;
    check(isDefined(report), "a jump survives a strafe-tracking reset and a load reports it");
    check(isDefined(player.jumpStatsPendingRPG) && player.jumpStatsPendingRPG.angle == 85,
          "an RPG in the air belongs to the jump the load ends");
    if(isDefined(report))
    {
        check(report.size == openCJ\jumpStats::reportFieldCount(), "the report has every field");
        check(report[0] == 0 && report[2] == -2 && report[9] == 0,
              "a straight jump has no strafes, an empty first slot and no bounce");
    }
    player.jumpStatsPendingReport = undefined;
    player.jumpStatsPendingRPG = undefined;
    player openCJ\jumpStats::onLoadPosition();
    check(!isDefined(player.jumpStatsPendingReport), "a second load has no jump left to report");
    waitForLanding(player);

    check(jumpFromGround(player), "test client jumps again");
    player.jumpStatsRPG = undefined;
    player openCJ\jumpStats::onRPGFired(85);
    wait 0.1;
    // The engine ends the jump, as a landing does, before the script takes it.
    player endJumpStats(true);
    player openCJ\jumpStats::onRPGFired(20);
    check(isDefined(player.jumpStatsPendingReport) && isDefined(player.jumpStatsPendingRPG) &&
          player.jumpStatsPendingRPG.angle == 85 && isDefined(player.jumpStatsRPG) &&
          player.jumpStatsRPG.angle == 20,
          "an RPG after the jump ended counts for the next jump");
    player openCJ\jumpStats::onLoadPosition();
    check(!isDefined(player.jumpStatsRPG), "a load without a jump drops RPGs that belong to no jump");
    player.jumpStatsPendingReport = undefined;
    player.jumpStatsPendingRPG = undefined;
    waitForLanding(player);

    check(jumpFromGround(player), "test client jumps a third time");
    wait 0.1;
    player openCJ\jumpStats::onSpawnPlayer();
    waitForLanding(player);
    check(!isDefined(player takeJumpStatsReport()), "a spawn in the air discards the jump");
}

panelHidingChecks(player)
{
    player openCJ\jumpStats::_onSetting(true);
    bouncedReport = [];
    for(i = 0; i < openCJ\jumpStats::reportFieldCount(); i++)
    {
        bouncedReport[i] = 0;
    }
    bouncedReport[9] = 1;

    // A shown jump stays for less than five minutes and hides after them.
    fiveMinutesMs = 5 * 60 * 1000;
    player.jumpStatsShownMs = getTime() - fiveMinutesMs + 2000;
    wait 0.1;
    check(isDefined(player.jumpStatsShownMs), "a jump shown under five minutes ago stays");
    player.jumpStatsShownMs = getTime() - fiveMinutesMs;
    wait 0.1;
    check(!isDefined(player.jumpStatsShownMs), "the panel hides five minutes after the last shown jump");

    // A new, restored or stopped run drops a jump waiting to be shown.
    hooks = strTok("created restored stopped", " ");
    for(i = 0; i < hooks.size; i++)
    {
        player.jumpStatsPendingReport = bouncedReport;
        player.jumpStatsShownMs = getTime();
        if(hooks[i] == "created")
        {
            player openCJ\jumpStats::onRunCreated();
        }
        else if(hooks[i] == "restored")
        {
            player openCJ\jumpStats::onRunRestored();
        }
        else
        {
            player openCJ\jumpStats::onRunStopped();
        }
        check(!isDefined(player.jumpStatsPendingReport) && !isDefined(player.jumpStatsShownMs),
              "a " + hooks[i] + " run hides the panel and drops the waiting jump");
    }

    // A jump in progress when the panel clears is not shown afterwards.
    check(jumpFromGround(player), "test client jumps before the panel clears");
    wait 0.1;
    player openCJ\jumpStats::clearPanel();
    waitForLanding(player);
    check(!isDefined(player takeJumpStatsReport()), "clearing the panel discards the jump in progress");
    player openCJ\jumpStats::_onSetting(false);
}

rpgRuleChecks()
{
    check(openCJ\measurements::getRPGLateBand(1) == 0 && openCJ\measurements::getRPGLateBand(16) == 0,
          "up to 16 ms late is the first band");
    check(openCJ\measurements::getRPGLateBand(17) == 1 && openCJ\measurements::getRPGLateBand(32) == 1,
          "17 to 32 ms late is the second band");
    check(openCJ\measurements::getRPGLateBand(33) == 2 && openCJ\measurements::getRPGLateBand(64) == 2,
          "33 to 64 ms late is the third band");
    check(openCJ\measurements::getRPGLateBand(65) == 3 && openCJ\measurements::getRPGLateBand(499) == 3,
          "later than 64 ms is the last band");
    check(openCJ\measurements::_rpgLateColour(10) == "^2" && openCJ\measurements::_rpgLateColour(50) == "^3" &&
          openCJ\measurements::_rpgLateColour(100) == "^1",
          "the chat print colours late RPGs by the same bands");
    check(openCJ\jumpStats::rpgTimingText("early", 16) == "16ms early" &&
          openCJ\jumpStats::rpgTimingText("late", 8) == "8ms late",
          "the timing text names the milliseconds and the side");
}

nonPlayerChecks()
{
    entity = spawn("script_origin", (0, 0, 700));
    check(entity setJumpStatsEnabled(true) == 0, "non-player cannot turn jump stats on");
    check(!isDefined(entity takeJumpStatsReport()), "non-player has no report");
    check(entity endJumpStats(true) == 0, "non-player has no jump to end");
    entity delete();
}

check(passed, label)
{
    level.jumpStatsChecks++;
    if(!passed)
    {
        level.jumpStatsFailures++;
        printf("JUMP STATS FIXTURE FAIL " + label + "\n");
    }
    else
    {
        printf("JUMP STATS FIXTURE PASS " + label + "\n");
    }
}
