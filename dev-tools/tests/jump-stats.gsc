// Jump stats natives and command on an isolated server, plus real test-client
// jumps (straight up) for how jumps end: a jump survives a strafe-tracking reset
// in the air (the FPS history does that on every ground change and bounce), a
// load reports it at once, and a spawn discards it. Not covered: test clients'
// commands skip the client move hook (opencj_onClientMoveCommand) that real
// clients' packets pass, so their air frames and landings are never measured;
// strafe efficiency and landing reports need a real game client.
main()
{
    wait 2;
    level.jumpStatsChecks = 0;
    level.jumpStatsFailures = 0;
    player = playerChecks();
    nonPlayerChecks();
    if(isDefined(player))
    {
        jumpEndChecks(player);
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
    player openCJ\jumpStats::onLoadPosition();
    report = player takeJumpStatsReport();
    check(isDefined(report), "a jump survives a strafe-tracking reset and a load reports it");
    if(isDefined(report))
    {
        check(report.size == openCJ\jumpStats::reportFieldCount(), "the report has every field");
        check(report[0] == 0 && report[2] == -2 && report[9] == 0,
              "a straight jump has no strafes, an empty first slot and no bounce");
    }
    player openCJ\jumpStats::onLoadPosition();
    check(!isDefined(player takeJumpStatsReport()), "a second load has no jump left to report");
    waitForLanding(player);

    check(jumpFromGround(player), "test client jumps a third time");
    wait 0.1;
    player openCJ\jumpStats::onSpawnPlayer();
    waitForLanding(player);
    check(!isDefined(player takeJumpStatsReport()), "a spawn in the air discards the jump");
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
