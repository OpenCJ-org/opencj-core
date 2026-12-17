#include openCJ\util;
main()
{
    level.n72Checks = 0;
    level.n72Failures = 0;
    level.n72PlayerCount = 32;
    level.n72Public = [];
    level.n72Private = [];
    level.n72Sounds = [];
    databaseName = getCvar("notify72_database");
    if(getSubStr(databaseName, 0, 17) != "opencj_verify_72_")
    {
        return;
    }
    openCJ\mySQL::onInit();
    openCJ\settings::onInit();
    openCJ\commands_base::onInit();
    openCJ\notifications::onInit();
    check(isDefined(level.commands["notifications"]), "command available to automatic help");
    createPlayers();
    verifyBurstCleanup();
    verifyActionModes();
    player = level.clients[0];
    verifyEdgeFades(player);
    verifyPreferencePersistence(player);
    verifyResultFades(player);
    verifyResultPriority(player);
    verifyRecordMessages(player);
    verifyChallengeAwards(player);
    verifyDiscordAnnouncements();
    verifyMapPoolCommand();
    verifyMapPoolNameIsData();
    verifyCheckpointReplies(player);
    verifyRunFeedbackCleanup(player);
    verifyCheckpointQueueLifecycle(player, "menu");
    verifyCheckpointQueueLifecycle(player, "load");
    verifyCheckpointQueueLifecycle(player, "run");
    verifyCheckpointQueueLifecycle(player, "stop");
    verifyCheckpointQueueLifecycle(player, "disconnect");
    verifyFinishQueueLifecycle(player);
    verifyFinishSoundDelivery(player);
    verifyFinishSoundQueue(player, "load");
    verifyFinishSoundQueue(player, "run");
    verifyFinishSoundQueue(player, "disconnect");
    verifyLateFinishSound(player, "demo");
    verifyLateFinishSound(player, "owner");
    verifyLateFinishSound(player, "cleared");
    verifyChallengeUnavailableMenu(player);
    verifyConcurrentChallengeAwards(player);
    verifyChallengeAccountChange(player);
    verifyChallengeMenuOutput(player);
    verifyChallengeTransactionFailure("START TRANSACTION");
    verifyChallengeTransactionFailure("COMMIT");
    verifyChallengeTransactionSuccess();
    printf("N72 COMPLETE failures=" + level.n72Failures + " checks=" + level.n72Checks + "\n");
}

// Create isolated logged-in clients with default feedback.
createPlayers()
{
    level.clients = [];
    wait 1;
    for(i = 0; i < level.n72PlayerCount; i++)
    {
        player = addTestClient();
        wait .05;
        level.clients[i] = player;
        player.sessionTeam = "allies";
        player.sessionState = "playing";
        player.pers["team"] = "allies";
        player spawn((0, 0, 700), (0, 0, 0));
        player freezeControls(true);
        player.login_playerID = i + 1;
        player.playingDemo = false;
        player openCJ\settings::onPlayerConnect();
        player.settingsLoaded = true;
        player openCJ\notifications::action("save", "Saved");
        check(player openCJ\notifications::wantsText("save") && !isDefined(player.notificationFlash),
              "default text without HUD " + i);
    }
}

// Check that bursts reuse one pair and release it for every player.
verifyBurstCleanup()
{
    memoryAudit("text", level);
    for(i = 0; i < level.n72PlayerCount; i++)
    {
        player = level.clients[i];
        player.settingValues["notify_save"] = 3;
        player openCJ\notifications::action("save", "Saved");
        originalOverlay = player.notificationFlash;
        originalRightOverlay = player.notificationFlashRight;
        for(j = 0; j < 20; j++)
        {
            player openCJ\notifications::action("save", "Saved");
        }
        check(isDefined(originalOverlay) && player.notificationFlash == originalOverlay &&
                  player.notificationFlashRight == originalRightOverlay,
              "one edge pair during burst " + i);
    }
    memoryAudit("flashing", level);
    wait .35;
    for(i = 0; i < level.n72PlayerCount; i++)
    {
        check(!isDefined(level.clients[i].notificationFlash) &&
                  !isDefined(level.clients[i].notificationFlashRight),
              "expired pair freed " + i);
    }
    memoryAudit("expired", level);
}

// Check silent, flash, demo and disconnect behavior.
verifyActionModes()
{
    player = level.clients[0];
    player.settingValues["notify_save"] = 0;
    player openCJ\notifications::action("save", "Saved");
    check(!isDefined(player.notificationFlash) && !player openCJ\notifications::wantsText("save"),
          "off is silent");
    player.settingValues["notify_save"] = 2;
    player.playingDemo = true;
    player openCJ\notifications::action("save", "Saved");
    check(!isDefined(player.notificationFlash), "demo playback cannot flash");
    player.playingDemo = false;
    player openCJ\notifications::action("save", "Saved");
    check(isDefined(player.notificationFlash), "flash mode creates overlay");
    player openCJ\notifications::onDisconnect();
    check(!isDefined(player.notificationFlash), "disconnect cleanup");
    check(!isDefined(openCJ\notifications::modeValue("invalid")), "invalid mode rejected");
}

// Measure the encoded edge fade across real engine updates.
verifyEdgeFades(player)
{
    for(strength = 1; strength <= 3; strength++)
    {
        player.settingValues["notify_strength"] = strength;
        player openCJ\notifications::action("save");
        peakAlphaByte = 0;
        visibleFrames = 0;
        validGeometry = true;
        for(i = 0; i < 8; i++)
        {
            opacity = notificationHudProbe(player getEntityNumber(), 0);
            if(opacity < 0)
            {
                validGeometry = false;
            }
            if(opacity > peakAlphaByte)
            {
                peakAlphaByte = opacity;
            }
            if(opacity > 0)
            {
                visibleFrames++;
            }
            wait .05;
        }
        check(validGeometry, "only two edge bands with clear center " + strength);
        check(peakAlphaByte == 40 + 16 * strength, "encoded opacity reaches intended peak " + strength);
        check(visibleFrames >= 5, "flash persists across client updates " + strength);
        check(!isDefined(player.notificationFlash), "fade probe overlay released " + strength);
    }
}

// Save command choices and reload them from the disposable database.
verifyPreferencePersistence(player)
{
    args = [];
    args[0] = "all";
    args[1] = "both";
    player openCJ\notifications::command(args);
    args[0] = "load";
    args[1] = "flash";
    player openCJ\notifications::command(args);
    args[0] = "strength";
    args[1] = "medium";
    player openCJ\notifications::command(args);
    rows = undefined;
    for(i = 0; i < 40; i++)
    {
        wait .05;
        rows = openCJ\mySQL::mysqlAsyncRead(
            "SELECT s.settingName,p.value FROM playerSettings p JOIN settings s ON s.settingID=p.settingID WHERE p.playerID=1 ORDER BY s.settingName");
        if(isDefined(rows) && rows.size == 5)
        {
            break;
        }
    }
    check(isDefined(rows) && rows.size == 5, "five notification preferences persisted");
    player.settingValues = [];
    // A connected player: events\playerConnected has finished its steps.
    player.connectionStepsDone = true;
    player openCJ\settings::loadSettingsFromDatabase();
    check(player openCJ\notifications::mode("checkpoint") == 3 &&
              player openCJ\notifications::mode("save") == 3 &&
              player openCJ\notifications::mode("load") == 2 &&
              player openCJ\notifications::mode("results") == 3,
          "action and result choices restored");
    check(player.settingValues["notify_strength"] == 2, "strength restored");
    check(!player openCJ\notifications::wantsText("load"), "flash mode suppresses routine text");
}

// Check action colors and the stronger result overlay.
verifyResultFades(player)
{
    check(openCJ\notifications::color("checkpoint") == (.05, 1, .10), "checkpoint green");
    check(openCJ\notifications::color("save") == (.05, .25, 1), "save blue");
    check(openCJ\notifications::color("load") == (1, .05, .05), "load red");
    player.playerRuns_runID = 1002;
    player.runInstanceNumber = 1;
    player.playerRuns_runFinished = true;
    player.settingValues["notify_results"] = 1;
    player openCJ\notifications::beginResults(1002);
    check(!isDefined(player.notificationFlash), "results default to text");
    player.settingValues["notify_results"] = 3;
    for(strength = 1; strength <= 3; strength++)
    {
        player.settingValues["notify_strength"] = strength;
        player openCJ\notifications::beginResults(1002);
        peakAlphaByte = 0;
        visibleFrames = 0;
        validGeometry = true;
        for(i = 0; i < 15; i++)
        {
            opacity = notificationHudProbe(player getEntityNumber(), 1);
            if(opacity < 0)
            {
                validGeometry = false;
            }
            if(opacity > peakAlphaByte)
            {
                peakAlphaByte = opacity;
            }
            if(opacity > 0)
            {
                visibleFrames++;
            }
            wait .05;
        }
        check(validGeometry, "result uses one full-screen overlay " + strength);
        check(peakAlphaByte == 56 + 16 * strength, "result has stronger encoded peak " + strength);
        check(visibleFrames >= 10, "result remains more noticeable " + strength);
        check(!isDefined(player.notificationFlash), "result overlay expires " + strength);
    }
}

// Keep finish, challenge and record emphasis within the same run window.
verifyResultPriority(player)
{
    player openCJ\notifications::beginResults(1002);
    originalOverlay = player.notificationFlash;
    player openCJ\notifications::result("challenge", 1002);
    check(player.notificationResultPriority == 2 && player.notificationFlash == originalOverlay,
          "challenge upgrades same finish flash");
    player openCJ\notifications::result("record", 1002);
    player openCJ\notifications::result("finish", 1002);
    check(player.notificationResultPriority == 3 && player.notificationFlash == originalOverlay,
          "record takes priority without stacking");
    check(!isDefined(level.clients[1].notificationFlash),
          "completion never flashes for other players");
    player openCJ\notifications::cancelFlash();
    player openCJ\notifications::beginResults(1002);
    player.runInstanceNumber = 2;
    player openCJ\notifications::result("record", 1002);
    check(player.notificationResultPriority == 1, "old-instance record cannot upgrade flash");
    player.playerRuns_runID = undefined;
    player.runInstanceNumber = undefined;
    player openCJ\notifications::result("record", 1002);
    check(player.notificationResultPriority == 1,
          "cleared run identity cannot upgrade a result overlay");
    player.playerRuns_runID = 1002;
    player.runInstanceNumber = 1;
    player.notificationResultUntil = getTime() - 1;
    player openCJ\notifications::result("record", 1002);
    check(player.notificationResultPriority == 1, "late record outside result window ignored");
    player openCJ\notifications::cancelFlash();
    player openCJ\notifications::beginResults(1002);
    player openCJ\notifications::action("load");
    player openCJ\notifications::result("record", 1002);
    check(!isDefined(player.notificationResultRun) && !player.notificationFlashResult &&
              isDefined(player.notificationFlashRight),
          "load cancels result window and returns to edge feedback");
    player openCJ\notifications::cancelFlash();
    player openCJ\notifications::beginResults(1002);
    player openCJ\notifications::cancelAll();
    check(!isDefined(player.notificationFlash) && !isDefined(player.notificationResultRun),
          "demo entry cancels active finish emphasis");
    player.playingDemo = true;
    player openCJ\notifications::beginResults(1002);
    check(!isDefined(player.notificationFlash), "demo playback cannot start result flash");
    player.playingDemo = false;
    player openCJ\notifications::cancelResults();
}

// Check record comparison text, ownership and duplicate callbacks.
verifyRecordMessages(player)
{
    // The record query returns 16 columns; the last is the old school flag.
    recordRow = [];
    for(i = 0; i < 16; i++)
    {
        recordRow[i] = 0;
    }
    recordRow[1] = 0;
    recordRow[8] = 8000;
    recordRow[9] = 8;
    recordRow[10] = 10000;
    recordRow[11] = 10;
    check(openCJ\recordNotices::improvement(recordRow) == "time: 0:02.000 faster",
          "time improvement text");
    recordRow[8] = 10000;
    check(openCJ\recordNotices::improvement(recordRow) == "time: tied, 2 fewer RPGs",
          "time tiebreak text");
    recordRow[1] = 1;
    check(openCJ\recordNotices::improvement(recordRow) == "RPGs: 2 fewer", "RPG improvement text");
    recordRow[9] = 10;
    recordRow[8] = 8000;
    check(openCJ\recordNotices::improvement(recordRow) == "RPGs: tied, 0:02.000 faster",
          "RPG tiebreak text");
    recordRow[8] = 10000;
    check(openCJ\recordNotices::improvement(recordRow) == "", "exact ties do not announce");
    recordRow[10] = undefined;
    check(openCJ\recordNotices::improvement(recordRow) == "", "first finish is not a beaten record");
    malformedRows = [];
    for(i = 0; i < 4; i++)
    {
        malformedRows[i] = recordRow;
    }
    malformedRows[3] = [];
    check(!isDefined(openCJ\recordNotices::decodeRecords(malformedRows)),
          "malformed later record row rejects the complete result");
    check(openCJ\recordNotices::improvement([]) == "",
          "short record row cannot produce an improvement");

    player openCJ\notifications::beginResults(1002);
    player openCJ\recordNotices::onRunFinished(1002);
    check(player.notificationResultPriority == 3, "actual matching record selects record emphasis");
    check(level.n72Public.size == 1 && level.n72Private.size == 1,
          "server record global and PB private");
    check(level.n72Private[0].player == 1, "PB only goes to finishing player");
    player openCJ\recordNotices::onRunFinished(1002);
    check(level.n72Public.size == 1 && level.n72Private.size == 1,
          "duplicate callback does not repeat announcement");
    player.notificationFinishedRun = undefined;
    player openCJ\recordNotices::onRunFinished(2002);
    check(level.n72Public.size == 1 && level.n72Private.size == 1,
          "ten-minutes-faster any percent run cannot beat checkpoint record");
}

// Award each challenge once and show only the new completion.
verifyChallengeAwards(player)
{
    player openCJ\notifications::cancelFlash();
    player openCJ\notifications::cancelResults();
    level.challengesReady = true;
    level.challengeTierPoints[1] = 100;
    level.challengeTierPoints[2] = 0;
    player.challengePoints = 0;
    player.challengeRank = 1;
    privateMessageCount = level.n72Private.size;
    player openCJ\notifications::beginResults(1002);
    player openCJ\challenges::awardRun(1002);
    check(player.challengePoints == 10 && level.n72Private.size == privateMessageCount + 1,
          "actual challenge award prints private completion");
    check(player.notificationResultPriority == 2, "actual challenge award selects gold emphasis");
    player openCJ\notifications::cancelFlash();
    player openCJ\notifications::beginResults(1002);
    player openCJ\challenges::awardRun(1002);
    check(level.n72Private.size == privateMessageCount + 1 && player.notificationResultPriority == 1,
          "already awarded challenge does not repeat celebration");
    player openCJ\notifications::cancelFlash();
    player openCJ\notifications::cancelResults();
}

// Discord gets the first finish of a route and new challenge levels, never TAS results.
// The runner seeds route "hard" with a TAS finish (player 3) before the first ordinary
// finish (player 4). A later finish (player 5) is added afterwards, as it would be in a real
// game. Discord output is captured at its calls.
verifyDiscordAnnouncements()
{
    level.n72FirstRouteFinishes = [];
    level.n72RankUps = [];
    tasPlayer = level.clients[2];
    firstPlayer = level.clients[3];
    laterPlayer = level.clients[4];

    tasPlayer.notificationFinishedRun = undefined;
    tasPlayer openCJ\recordNotices::onRunFinished(3000);
    check(level.n72FirstRouteFinishes.size == 0, "TAS first finish stays off Discord");
    firstPlayer.notificationFinishedRun = undefined;
    firstPlayer openCJ\recordNotices::onRunFinished(3001);
    check(level.n72FirstRouteFinishes.size == 1, "first ordinary finish of a route is announced");
    if(level.n72FirstRouteFinishes.size == 1)
    {
        check(level.n72FirstRouteFinishes[0] == "Notification fixture 4|hard|6000|4",
              "first finish names player, route, time and RPGs");
    }
    openCJ\mySQL::mysqlAsyncWrite(
        "INSERT INTO playerRuns(runID,playerID,mapID,instanceNumber,finishcpID,finishTimeStamp,FPSMode,hb,anyPct)" +
        " VALUES (3002,5,1,1,2,NOW(),'mix',0,0)", "run:3002");
    openCJ\mySQL::mysqlAsyncWrite(
        "INSERT INTO checkpointStatistics(runID,cpID,timePlayed,saveCount,loadCount,explosiveJumps," +
        "explosiveLaunches,doubleExplosives) VALUES (3002,2,7000,1,1,5,5,0)", "run:3002");
    laterPlayer.notificationFinishedRun = undefined;
    laterPlayer openCJ\recordNotices::onRunFinished(3002);
    check(level.n72FirstRouteFinishes.size == 1, "later finish of the route is not a first finish");

    // 60 points reach level 2 when level 1 needs 50.
    openCJ\mySQL::mysqlAsyncWrite(
        "INSERT INTO challenges(challengeKey,tier,points,mapID,routeLabel,routeHint,routeID,allowedModes)" +
        " VALUES ('notify-rankup',6,60,1,'Hard','hard',2,8)", "challenge:notify-rankup");
    level.challenges = [];
    openCJ\challenges::add("notify-rankup", 6, "mp_killhouse", "Hard");
    level.challengeTierPoints[1] = 50;
    tasPlayer.challengePoints = 0;
    tasPlayer.challengeRank = 1;
    tasPlayer openCJ\challenges::awardRun(3000);
    check(tasPlayer.challengeRank == 2 && level.n72RankUps.size == 0,
          "level reached by a TAS run stays off Discord");
    firstPlayer.challengePoints = 0;
    firstPlayer.challengeRank = 1;
    firstPlayer openCJ\challenges::awardRun(3001);
    check(level.n72RankUps.size == 1, "new level is announced");
    if(level.n72RankUps.size == 1)
    {
        check(level.n72RankUps[0] == firstPlayer.name + "|2|mp_killhouse|Hard",
              "level-up names the level and the challenge that reached it");
    }

    // Leave the challenge catalogue and level steps as the later scenarios expect them.
    openCJ\mySQL::mysqlAsyncWrite("DELETE FROM challengeCompletions WHERE challengeKey='notify-rankup'",
                                   "challenge:notify-rankup");
    openCJ\mySQL::mysqlAsyncWrite("DELETE FROM challenges WHERE challengeKey='notify-rankup'",
                                   "challenge:notify-rankup");
    level.challengeTierPoints[1] = 100;
    level.challenges = [];
    for(i = 2; i < 5; i++)
    {
        level.clients[i].challengePoints = 0;
        level.clients[i].challengeRank = 1;
        level.clients[i] openCJ\notifications::cancelFlash();
        level.clients[i] openCJ\notifications::cancelResults();
    }
}

// !map add|remove changes the stored pool and this server's pool, and tells Discord once.
verifyMapPoolCommand()
{
    level.n72PoolChanges = [];
    admin = level.clients[5];
    level.poolMapNames = [];
    admin openCJ\maps::onPoolCommand(poolArguments("add", "mp_killhouse"));
    check(openCJ\maps::isPoolMap("mp_killhouse") && storedInRotation("mp_killhouse") == 1,
          "added map joins the stored and loaded pool");
    admin openCJ\maps::onPoolCommand(poolArguments("add", "mp_killhouse"));
    check(level.n72PoolChanges.size == 1, "adding a pool map again is not announced again");
    admin openCJ\maps::onPoolCommand(poolArguments("remove", "mp_killhouse"));
    check(!openCJ\maps::isPoolMap("mp_killhouse") && storedInRotation("mp_killhouse") == 0,
          "removed map leaves the stored and loaded pool");
    admin openCJ\maps::onPoolCommand(poolArguments("add", "mp_n72_not_installed"));
    check(storedInRotation("mp_n72_not_installed") == -1, "a map that is not installed is refused");
    check(level.n72PoolChanges.size == 2, "each real pool change is announced once");
    if(level.n72PoolChanges.size == 2)
    {
        check(level.n72PoolChanges[0] == "mp_killhouse|1" && level.n72PoolChanges[1] == "mp_killhouse|0",
              "pool announcements name the map and the change");
    }
}

// A map name with a quote must leave the pool unchanged.
verifyMapPoolNameIsData()
{
    level.n72PoolChanges = [];
    admin = level.clients[5];
    level.poolMapNames = [];
    admin openCJ\maps::onPoolCommand(poolArguments("add", "mp_killhouse"));
    injectedName = "mp_n72' or mapname='mp_killhouse";
    admin openCJ\maps::onPoolCommand(poolArguments("remove", injectedName));
    check(storedInRotation("mp_killhouse") == 1 && openCJ\maps::isPoolMap("mp_killhouse"),
          "a quoted map name does not remove another map from the pool");
    check(level.n72PoolChanges.size == 1, "a refused map name announces nothing");
    admin openCJ\maps::onPoolCommand(poolArguments("remove", "mp_killhouse"));
}

poolArguments(action, mapName)
{
    commandArguments = [];
    commandArguments[0] = action;
    commandArguments[1] = mapName;
    return commandArguments;
}

// The stored inRotation flag, or -1 when the map has no row.
storedInRotation(mapName)
{
    rows = openCJ\mySQL::mysqlAsyncRead("SELECT inRotation FROM mapids WHERE mapname=" + dbStr(mapName));
    if(!isDefined(rows) || rows.size == 0)
    {
        return -1;
    }
    return int(rows[0][0]);
}

captureMapPoolChange(mapName, wasAdded)
{
    level.n72PoolChanges[level.n72PoolChanges.size] = mapName + "|" + wasAdded;
}

captureFirstRouteFinish(playerName, routeName, categoryLabel, timeMs, rpgCount)
{
    level.n72FirstRouteFinishes[level.n72FirstRouteFinishes.size] =
        playerName + "|" + routeName + "|" + timeMs + "|" + rpgCount;
}

captureRankUp(playerName, newLevel, mapName, challengeLabels)
{
    level.n72RankUps[level.n72RankUps.size] = playerName + "|" + newLevel + "|" + mapName + "|" + challengeLabels;
}

// Compare exact checkpoint categories and reject obsolete replies.
verifyCheckpointReplies(player)
{
    rows = player openCJ\mySQL::mysqlAsyncRead(
        openCJ\recordNotices::checkpointQuery(1002, 1, "mix", 0, 0, 0, 0, 0, "rpgs"));
    check(isDefined(rows) && rows.size == 1 && int(rows[0][0]) == 9000 && int(rows[0][1]) == 8,
          "checkpoint split excludes faster any percent result");
    rows = player openCJ\mySQL::mysqlAsyncRead(
        openCJ\recordNotices::checkpointQuery(2002, 1, "mix", 0, 1, 0, 0, 0, "time"));
    check(isDefined(rows) && !rows.size, "any percent checkpoint has no comparable prior split");
    player.playerRuns_runID = 1002;
    player.runInstanceNumber = 1;
    level.checkpointLayoutEpoch = 1;
    player.FPSMode = "mix";
    player.allowHalfBeat = false;
    level.statisticsStrings_explosiveJumps = "fixtureRPGs";
    player.statistics["fixtureRPGs"] = 7;
    player.settingValues["lbsort"] = "time";
    player.settingValues["notify_checkpoint"] = 1;
    privateMessageCount = level.n72Private.size;
    player openCJ\recordNotices::checkpoint(1002, 1, 8000);
    check(level.n72Private.size == privateMessageCount + 1 &&
              level.n72Private[privateMessageCount].text == "Checkpoint passed | ^2-0:01.000^7 | ^2-1 RPG",
          "checkpoint split uses comparable completed run");
    player.settingValues["lbsort"] = "rpgs";
    privateMessageCount = level.n72Private.size;
    player openCJ\recordNotices::checkpoint(1002, 1, 8000);
    check(level.n72Private.size == privateMessageCount + 1 &&
              level.n72Private[privateMessageCount].text ==
                  "Checkpoint passed | ^2-1 RPG^7 | ^2-0:01.000",
          "RPG leaderboard sort shows the RPG difference before the time");
    player.settingValues["lbsort"] = "time";
    comparedRows = [];
    comparedRows[0] = [];
    comparedRows[0][0] = "9000";
    comparedRows[0][1] = "0";
    check(openCJ\recordNotices::checkpointMessage(comparedRows, "time", 9500, 0) ==
              "Checkpoint passed | ^1+0:00.500",
          "routes without RPGs show only the time difference");
    check(openCJ\recordNotices::checkpointMessage(comparedRows, "rpgs", 9000, 2) ==
              "Checkpoint passed | ^1+2 RPGs^7 | ^7+0:00.000",
          "equal split time and extra RPGs are both shown");
    level.n72DelayCheckpoint = true;
    level.n72CheckpointWaiting = false;
    privateMessageCount = level.n72Private.size;
    player thread openCJ\recordNotices::checkpoint(1002, 1, 8000);
    waitForCheckpoint();
    player.playerRuns_runID = 9999;
    wait .30;
    check(level.n72Private.size == privateMessageCount, "late checkpoint response rejected after run change");
    player.playerRuns_runID = 1002;
    level.n72CheckpointWaiting = false;
    player thread openCJ\recordNotices::checkpoint(1002, 1, 8000);
    waitForCheckpoint();
    // Bypass cancellation to exercise the late-result guard itself.
    player.playerRuns_runID = undefined;
    player.runInstanceNumber = undefined;
    wait .30;
    check(level.n72Private.size == privateMessageCount,
          "late checkpoint reply tolerates a cleared run identity");

    player.playerRuns_runID = 1002;
    player.runInstanceNumber = 1;
    level.n72CheckpointWaiting = false;
    player thread openCJ\recordNotices::checkpoint(1002, 1, 8000);
    waitForCheckpoint();
    player openCJ\notifications::action("load");
    wait .30;
    check(level.n72Private.size == privateMessageCount, "load cancels pending checkpoint message");
    level.n72DelayCheckpoint = false;
}

capturePublic(message)
{
    level.n72Public[level.n72Public.size] = message;
}
capturePrivate(message)
{
    entry = spawnStruct();
    entry.player = self openCJ\login::getPlayerID();
    entry.text = message;
    level.n72Private[level.n72Private.size] = entry;
}
check(ok, label)
{
    level.n72Checks++;
    if(!isDefined(ok) || !ok)
    {
        level.n72Failures++;
        printf("N72 FAIL " + label + "\n");
    }
}

waitForCheckpoint()
{
    maxPolls = 100;
    pollIntervalSeconds = .05;
    for(i = 0; i < maxPolls && !level.n72CheckpointWaiting; i++)
    {
        wait pollIntervalSeconds;
    }
    check(level.n72CheckpointWaiting, "checkpoint response reached test delay");
}

// Hold delivery after the real query completes, so stale-result checks remain real.
observeSQLResult(query)
{
    if(isDefined(level.n72DelayChallenge) && level.n72DelayChallenge &&
       isSubStr(query, "SUM(c.points)") && isSubStr(query, "challengeCompletions"))
    {
        level.n72ChallengeWaiting = true;
        wait .20;
        return;
    }
    if(isDefined(level.n72DelaySound) && level.n72DelaySound &&
       isSubStr(query, "timeAhead AS"))
    {
        level.n72SoundWaiting = true;
        wait .20;
        return;
    }
    if(!isDefined(level.n72DelayCheckpoint) || !level.n72DelayCheckpoint)
    {
        return;
    }
    if(getSubStr(query, 0, 6) != "SELECT" || !isSubStr(query, "checkpointStatistics cs"))
    {
        return;
    }
    level.n72CheckpointWaiting = true;
    wait .20;
}

// Keep every worker occupied so removal from the queue cannot be mistaken for execution.
verifyCheckpointQueueLifecycle(player, cancellation)
{
    player.playerRuns_runID = 1002;
    player.runInstanceNumber = 1;
    privateMessageCount = level.n72Private.size;
    workerCount = occupySQLWorkers();

    player thread openCJ\recordNotices::checkpoint(1002, 1, 8000);
    wait .05;
    stats = mysql_async_stats();
    check(stats[1] == 1, cancellation + " checkpoint waits in native queue");
    if(cancellation == "menu")
    {
        player openCJ\mySQL::cancelMenuReads();
    }
    else if(cancellation == "load")
    {
        player openCJ\notifications::action("load");
    }
    else if(cancellation == "run")
    {
        player openCJ\playerRuns::setRunIDAndInstanceNumber(9999, 1);
    }
    else if(cancellation == "stop")
    {
        player openCJ\playerRuns::_clearRunVars();
    }
    else
    {
        player openCJ\notifications::onDisconnect();
    }
    wait .10;
    stats = mysql_async_stats();
    expectedQueued = 0;
    if(cancellation == "menu")
    {
        expectedQueued = 1;
    }
    check(stats[1] == expectedQueued && stats[2] == workerCount,
          cancellation + " keeps only relevant checkpoint work before a worker is free");

    waitForSQLWorkers(workerCount);
    expectedMessageCount = privateMessageCount;
    if(cancellation == "menu")
    {
        expectedMessageCount++;
    }
    check(level.n72Private.size == expectedMessageCount,
          cancellation + " prints only a relevant checkpoint reply");
}

awaitBlocker(jobID)
{
    openCJ\mySQL::awaitNative(jobID);
    level.n72BlockersDone++;
}

occupySQLWorkers()
{
    workerCount = level.sqlConstants.workerCount;
    level.n72BlockersDone = 0;
    for(i = 0; i < workerCount; i++)
    {
        jobID = mysql_async_submit("SELECT SLEEP(1)", level.sqlConstants.policyProgress,
                                  "", "", level.sqlConstants.defaultQueueWaitMs, true);
        check(isDefined(jobID) && jobID > 0, "queue blocker admitted");
        thread awaitBlocker(jobID);
    }
    stats = mysql_async_stats();
    for(attempt = 0; attempt < 10; attempt++)
    {
        stats = mysql_async_stats();
        if(stats[2] == workerCount)
        {
            break;
        }
        wait .05;
    }
    check(stats[2] == workerCount, "queue blockers occupy all workers");

    return workerCount;
}

waitForSQLWorkers(workerCount)
{
    stats = mysql_async_stats();
    for(attempt = 0; attempt < 40 && level.n72BlockersDone < workerCount; attempt++)
    {
        wait .05;
    }
    wait .10;
    stats = mysql_async_stats();
    check(level.n72BlockersDone == workerCount && stats[4] == 0,
          "queue scenario releases all results");
}

verifyRunFeedbackCleanup(player)
{
    player.playerRuns_runID = 1002;
    player.runInstanceNumber = 1;
    player.playerRuns_runFinished = true;
    player openCJ\notifications::beginResults(1002);
    player openCJ\playerRuns::setRunIDAndInstanceNumber(9999, 1);
    check(!isDefined(player.notificationFlash) && !isDefined(player.notificationResultRun),
          "replacing a run removes its active result feedback");

    player.playerRuns_runID = 1002;
    player.playerRuns_runFinished = true;
    player openCJ\notifications::beginResults(1002);
    player openCJ\playerRuns::_clearRunVars();
    check(!isDefined(player.notificationFlash) && !isDefined(player.notificationResultRun),
          "stopping a run removes its active result feedback");
}

// A new run keeps a saved finish announcement; disconnect removes its queued read.
verifyFinishQueueLifecycle(player)
{
    workerCount = occupySQLWorkers();
    publicMessageCount = level.n72Public.size;
    privateMessageCount = level.n72Private.size;
    player.notificationFinishedRun = undefined;
    player thread openCJ\recordNotices::onRunFinished(1002);
    wait .05;
    stats = mysql_async_stats();
    check(stats[1] == 1, "finished record waits in native queue");

    player openCJ\playerRuns::setRunIDAndInstanceNumber(9999, 1);
    stats = mysql_async_stats();
    check(stats[1] == 1, "new run keeps the saved finish announcement");
    player openCJ\notifications::onDisconnect();
    wait .10;
    stats = mysql_async_stats();
    check(stats[1] == 0 && stats[2] == workerCount,
          "disconnect removes the finish query before a worker is free");
    waitForSQLWorkers(workerCount);
    check(level.n72Public.size == publicMessageCount && level.n72Private.size == privateMessageCount,
          "disconnected finish read cannot publish a late announcement");
}

captureFinishSound(soundAlias)
{
    level.n72Sounds[level.n72Sounds.size] = soundAlias;
    self playLocalSound(soundAlias);
}

prepareFinishedRun(player)
{
    player.login_playerID = 1;
    player.playerRuns_runID = 1002;
    player.runInstanceNumber = 1;
    player.playerRuns_runFinished = true;
    player.finishSoundRun = undefined;
    player.playingDemo = false;
}

verifyFinishSoundDelivery(player)
{
    prepareFinishedRun(player);
    soundCount = level.n72Sounds.size;
    player openCJ\finishSounds::onRunFinished(1002);
    check(level.n72Sounds.size == soundCount + 1 &&
          level.n72Sounds[soundCount] == "opencj_route_record",
          "saved podium finish selects the record sound");
    player openCJ\finishSounds::onRunFinished(1002);
    check(level.n72Sounds.size == soundCount + 1,
          "duplicate finish callback cannot repeat the sound");
    check(openCJ\finishSounds::soundForResult(undefined) == "opencj_route_complete",
          "unavailable ranking keeps ordinary completion feedback");
}

verifyFinishSoundQueue(player, cancellation)
{
    prepareFinishedRun(player);
    soundCount = level.n72Sounds.size;
    workerCount = occupySQLWorkers();
    player thread openCJ\finishSounds::onRunFinished(1002);
    wait .05;
    stats = mysql_async_stats();
    check(stats[1] == 1, cancellation + " finish sound waits in queue");
    if(cancellation == "load")
    {
        player openCJ\notifications::action("load");
    }
    else if(cancellation == "run")
    {
        player openCJ\playerRuns::setRunIDAndInstanceNumber(9999, 1);
    }
    else
    {
        player openCJ\notifications::onDisconnect();
    }
    wait .10;
    stats = mysql_async_stats();
    check(stats[1] == 0 && stats[2] == workerCount,
          cancellation + " removes obsolete sound query before a worker is free");
    waitForSQLWorkers(workerCount);
    check(level.n72Sounds.size == soundCount, cancellation + " cannot play an obsolete finish sound");
}

verifyLateFinishSound(player, changedState)
{
    prepareFinishedRun(player);
    soundCount = level.n72Sounds.size;
    level.n72DelaySound = true;
    level.n72SoundWaiting = false;
    player thread openCJ\finishSounds::onRunFinished(1002);
    for(attempt = 0; attempt < 100 && !level.n72SoundWaiting; attempt++)
    {
        wait .05;
    }
    check(level.n72SoundWaiting, "finish sound reached delayed result delivery");
    // Bypass cancellation so the current-run/demo guard must reject the late reply itself.
    if(changedState == "demo")
    {
        player.playingDemo = true;
    }
    else if(changedState == "owner")
    {
        player.login_playerID = 2;
    }
    else
    {
        player.playerRuns_runID = undefined;
        player.runInstanceNumber = undefined;
    }
    wait .30;
    check(level.n72Sounds.size == soundCount, changedState + " state rejects a late finish sound");
    level.n72DelaySound = false;
    player.playingDemo = false;
}

recordChallengeCvar(name, value)
{
    if(!isDefined(self.n72ChallengeCvars))
    {
        self.n72ChallengeCvars = [];
    }
    self.n72ChallengeCvars[name] = value;
    self setClientCvar(name, value);
}

// Only transaction-boundary failures are injected; other statements still use the real database.
observeSyncQuery(query)
{
    if(isDefined(level.n72FailTransactionStage) && query == level.n72FailTransactionStage)
    {
        if(query == "COMMIT")
        {
            openCJ\mySQL::_n72RealSyncQuery("ROLLBACK");
        }
        return undefined;
    }
    return openCJ\mySQL::_n72RealSyncQuery(query);
}

verifyChallengeUnavailableMenu(player)
{
    player.login_playerID = 1;
    level.challengesReady = false;
    player openCJ\challenges::show(true);
    check(player.n72ChallengeCvars["ocj_ch_busy"] == 0,
          "unavailable challenges stop the menu loading indicator");
    level.challengesReady = true;
}

verifyConcurrentChallengeAwards(player)
{
    player.login_playerID = 1;
    player.challengePoints = 0;
    player.challengeRank = 1;
    openCJ\mySQL::mysqlAsyncWrite("DELETE FROM challengeCompletions WHERE playerID=1", "player:1");
    privateMessageCount = level.n72Private.size;
    level.n72AwardCallbacksDone = 0;
    stats = mysql_async_stats();
    acceptedBefore = stats[8];
    player thread runAwardCallback();
    player thread runAwardCallback();
    for(attempt = 0; attempt < 100 && level.n72AwardCallbacksDone < 2; attempt++)
    {
        wait .05;
    }
    check(level.n72AwardCallbacksDone == 2, "both duplicate award callbacks settle");
    stats = mysql_async_stats();
    // One award starts a write and a progress read; 10 points stay below the next level, so
    // there is no level-up read for Discord. The duplicate callback must start none.
    sqlJobsForOneAward = 2;
    check(stats[8] - acceptedBefore == sqlJobsForOneAward,
          "duplicate award skips a second write and progress read");
    check(player.challengePoints == 10, "duplicate award retains one reward");
    check(level.n72Private.size == privateMessageCount + 1,
          "overlapping callbacks announce the challenge once");
    rows = openCJ\mySQL::mysqlAsyncRead(
        "SELECT COUNT(*) FROM challengeCompletions WHERE playerID=1 AND challengeKey='notify-fixture'");
    check(isDefined(rows) && int(rows[0][0]) == 1, "overlapping awards retain one durable completion");

    player openCJ\challenges::awardRun(1002);
    check(player.challengePoints == 10, "settled award can be retried without adding points");
    check(level.n72Private.size == privateMessageCount + 1,
          "settled award retry does not repeat the announcement");
}

runAwardCallback()
{
    self openCJ\challenges::awardRun(1002);
    level.n72AwardCallbacksDone++;
}

verifyChallengeTransactionFailure(stage)
{
    level.challenges = [];
    openCJ\challenges::add("transaction.fixture", 1, "mp_killhouse", "Easy");
    level.challengesReady = false;
    level.n72FailTransactionStage = stage;
    openCJ\challenges::initialize();
    level.n72FailTransactionStage = undefined;
    check(!level.challengesReady, stage + " failure cannot publish catalogue readiness");
    rows = openCJ\mySQL::mysqlAsyncRead(
        "SELECT COUNT(*) FROM challenges WHERE challengeKey='transaction.fixture'");
    check(isDefined(rows) && int(rows[0][0]) == 0, stage + " failure leaves no partial definition");
    rows = openCJ\mySQL::mysqlAsyncRead(
        "SELECT active FROM challenges WHERE challengeKey='notify-fixture'");
    check(isDefined(rows) && int(rows[0][0]) == 1, stage + " failure preserves the previous catalogue");

    // Each failure scenario starts from the same synthetic catalogue.
    openCJ\mySQL::mysqlAsyncWrite(
        "DELETE FROM challengeCompletions WHERE challengeKey='transaction.fixture'", "challenge-fixture");
    openCJ\mySQL::mysqlAsyncWrite(
        "DELETE FROM challenges WHERE challengeKey='transaction.fixture'", "challenge-fixture");
    openCJ\mySQL::mysqlAsyncWrite(
        "UPDATE challenges SET active=1 WHERE challengeKey='notify-fixture'", "challenge-fixture");
}


// The success case exercises the same transaction path after both injected failures.
verifyChallengeTransactionSuccess()
{
    level.challenges = [];
    openCJ\challenges::add("transaction.fixture", 1, "mp_killhouse", "Easy");
    level.challengesReady = false;
    openCJ\challenges::initialize();
    check(level.challengesReady, "committed catalogue becomes ready after route and award setup");
    rows = openCJ\mySQL::mysqlAsyncRead(
        "SELECT active,points FROM challenges WHERE challengeKey='transaction.fixture'");
    check(isDefined(rows) && rows.size == 1 && int(rows[0][0]) == 1 && int(rows[0][1]) == 10,
          "successful transaction stores the active challenge and its reward");
    rows = openCJ\mySQL::mysqlAsyncRead(
        "SELECT active FROM challenges WHERE challengeKey='notify-fixture'");
    check(isDefined(rows) && int(rows[0][0]) == 0,
          "successful catalogue refresh retires the old definition");
}


// Hold a real reply until the account changes, then verify that it cannot replace current progress.
verifyChallengeAccountChange(player)
{
    player.login_playerID = 1;
    player.challengePoints = 777;
    level.n72ChallengeWaiting = false;
    level.n72ChallengeRefreshDone = false;
    level.n72DelayChallenge = true;
    player thread refreshChallengeProgress();
    for(attempt = 0; attempt < 100 && !level.n72ChallengeWaiting; attempt++)
    {
        wait .05;
    }
    check(level.n72ChallengeWaiting, "challenge progress reply is held at the delivery boundary");
    player.login_playerID = 2;
    for(attempt = 0; attempt < 100 && !level.n72ChallengeRefreshDone; attempt++)
    {
        wait .05;
    }
    check(level.n72ChallengeRefreshDone, "old-account progress request settles");
    check(player.challengePoints == 777, "old-account progress cannot overwrite the new account");
    level.n72DelayChallenge = false;
    player.login_playerID = 1;
}

refreshChallengeProgress()
{
    self openCJ\challenges::refresh();
    level.n72ChallengeRefreshDone = true;
}


// Exercise completed, available, unavailable and paginated entries against the real SQL projection.
verifyChallengeMenuOutput(player)
{
    player.login_playerID = 1;
    player.challengeTab = 1;
    player.challengePage = 0;
    player openCJ\challenges::show(true);
    menu = player.challengeMenuValues;
    check(menu["ocj_ch_rows"] == 1 && menu["ocj_ch_height"] == 184,
          "single challenge uses one row and the progress header");
    check(menu["ocj_ch_done0"] == 1 && menu["ocj_ch_status0"] == 2,
          "completed challenge keeps its completed marker");
    check(menu["ocj_ch_name0"] == "mp_killhouse" && menu["ocj_ch_detail0"] == "easy",
          "challenge displays its map and published route name");
    player recordChallengeMenu("completed");

    for(i = 0; i < 17; i++)
    {
        suffix = "" + i;
        if(i < 10)
        {
            suffix = "0" + suffix;
        }
        openCJ\mySQL::mysqlAsyncWrite(
            "INSERT INTO challenges(challengeKey,tier,points,mapID,routeLabel)" +
            " VALUES('menu-fixture-" + suffix + "',2,20,1,'Preview')", "challenge-menu-fixture");
    }
    openCJ\mySQL::mysqlAsyncWrite(
        "UPDATE challenges SET routeID=1,maxTimeMs=60000,maxRPG=3,fpsModes='125,mix',allowedModes=3" +
        " WHERE challengeKey='menu-fixture-00'", "challenge-menu-fixture");
    player.challengeTab = 2;
    player.challengePage = 0;
    player openCJ\challenges::show(false);
    menu = player.challengeMenuValues;
    check(menu["ocj_ch_rows"] == 15 && menu["ocj_ch_pages"] == 2,
          "challenge list leaves room for the header under the engine item limit");
    check(menu["ocj_ch_status0"] == 1 && menu["ocj_ch_state0"] == "Incomplete",
          "published incomplete challenge remains available");
    check(isSubStr(menu["ocj_ch_target0"], "3 RPG") && menu["ocj_ch_points0"] == "20 pts",
          "challenge row includes its time/RPG goal and reward");
    check(menu["ocj_ch_modes0"] == 4 && menu["ocj_ch_fpscount0"] == 2,
          "challenge row publishes FPS and allowed-mode icons separately");
    check(menu["ocj_ch_status1"] == 3 && menu["ocj_ch_state1"] == "Not available yet",
          "unlinked challenge remains visibly unavailable");
    player recordChallengeMenu("first-page");

    player.challengePage = 99;
    player openCJ\challenges::show(false);
    menu = player.challengeMenuValues;
    check(menu["ocj_ch_rows"] == 2 && menu["ocj_ch_page"] == 1,
          "page beyond the list is clamped to the final two rows");
    player recordChallengeMenu("last-page");

    player.challengeTab = 3;
    player.challengePage = 0;
    player openCJ\challenges::show(false);
    menu = player.challengeMenuValues;
    check(menu["ocj_ch_rows"] == 0 && menu["ocj_ch_pages"] == 1,
          "empty challenge tier retains one empty page");
    player recordChallengeMenu("empty");

    player.challengeTab = 0;
    player.challengePage = 0;
    player openCJ\challenges::show(false);
    menu = player.challengeMenuValues;
    check(menu["ocj_ch_rows"] == 10 && menu["ocj_ch_points0"] == "10 pts",
          "competitive table shows ten players ordered by active challenge points");
    check(getSubStr(menu["ocj_ch_name1"], 0, 3) == "2. " &&
          getSubStr(menu["ocj_ch_name2"], 0, 3) == "2. ",
          "players with equal points share their competitive position");
    player recordChallengeMenu("competitive");
}

recordChallengeMenu(scenario)
{
    keys = getArrayKeys(self.challengeMenuValues);
    for(i = 0; i < keys.size; i++)
    {
        printf("CHALLENGE_UI|" + scenario + "|" + keys[i] + "|" +
               self.challengeMenuValues[keys[i]] + "\n");
    }
}
