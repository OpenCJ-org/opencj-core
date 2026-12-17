#include openCJ\util;

// Tutorial tasks fixture (server-gsc/opencj/tutorialtasks.gsc): the task list, one task
// at a time, and each check driven through the handlers the game's events call, with
// the values those events pass (jump stats reports, RPG timings, saves, loads, takeoff
// FPS). Test clients have no account, so nothing is stored in the database and
// progress counts as loaded. It does not play sounds the client hears or draw the
// tracker; the player guide fixture covers the menus.
main()
{
    if (getCvarInt("opencj_isolated_demo_test") != 1)
    {
        return;
    }
    level.tasksChecks = 0;
    level.tasksFailures = 0;
    level.tutorialModeSettingName = "tutorialmode";
    openCJ\tutorialTasks::onInit();
    wait 1;

    checkTaskList();
    player = addTestClient();
    wait 0.5;
    check(isDefined(player), "test client connected");
    if (isDefined(player))
    {
        prepare(player);
        checkInactiveOutsideTutorialMode(player);
        checkSaveAndLoad(player);
        checkOneAtATime(player);
        checkJumpReports(player);
        checkJumpFPS(player);
        checkRPGTiming(player);
        checkRunsThatDoNotCount(player);
        checkTrackerAndSkip(player);
    }
    printf("TUTORIAL TASKS COMPLETE failures=" + level.tasksFailures + " checks=" + level.tasksChecks + "\n");
}

prepare(player)
{
    player.sessionTeam = "allies";
    player.sessionState = "playing";
    player.pers["team"] = "allies";
    player openCJ\tutorialTasks::onPlayerConnect();
    player.settingValues = [];
    player.settingValues[level.tutorialModeSettingName] = true;
    // As after loading the player's (empty) progress.
    player.tutorialTasksLoaded = true;
}

// Makes the task with this key the current one: every task before it done, the rest not.
// A task done just before would keep the next one waiting for its announcement, so
// that is forgotten too.
makeCurrent(player, key)
{
    player.tutorialCompletableFromMs = undefined;
    player.tutorialTaskBest = [];
    player.tutorialTasksDone = [];
    index = level.tutorialTaskIndexByKey[key];
    for (i = 0; i < index; i++)
    {
        player.tutorialTasksDone[level.tutorialTasks[i].key] = true;
    }
}

isDone(player, key)
{
    return isDefined(player.tutorialTasksDone[key]);
}

// Keys are stored per player, so they must be unique; the route comes last.
checkTaskList()
{
    seen = [];
    unique = true;
    for (i = 0; i < level.tutorialTasks.size; i++)
    {
        task = level.tutorialTasks[i];
        if (isDefined(seen[task.key]))
        {
            unique = false;
        }
        seen[task.key] = true;
    }
    check(unique, "task keys are unique");
    check(level.tutorialTasks.size <= level.tutorialMenuTaskLines, "the tutorial menu lists every task");
    last = level.tutorialTasks.size - 1;
    check(level.tutorialTasks[0].key == "save" && level.tutorialTasks[1].key == "load",
          "saving comes before loading");
    check(level.tutorialTasks[last - 3].key == "routequarter" && level.tutorialTasks[last].key == "finish",
          "the route's share tasks and the finish come last");
}

checkInactiveOutsideTutorialMode(player)
{
    player.settingValues[level.tutorialModeSettingName] = false;
    player openCJ\tutorialTasks::onSavePosition();
    check(!isDone(player, "save"), "no task is checked outside tutorial mode");
    check(!isDefined(player openCJ\tutorialTasks::trackerText()), "no tracker outside tutorial mode");
    check(player openCJ\tutorialTasks::trackerDescription() == "", "no tracker text outside tutorial mode");
    player.settingValues[level.tutorialModeSettingName] = true;
    player.tutorialSaveCount = 0;
}

checkSaveAndLoad(player)
{
    current = player openCJ\tutorialTasks::currentTask();
    check(current.key == "save", "the first task is saving");
    player openCJ\tutorialTasks::onLoadPosition(0, 1);
    check(!isDone(player, "load"), "a load does not count before saving is done");
    player openCJ\tutorialTasks::onSavePosition();
    check(isDone(player, "save"), "a save finishes saving");
    player openCJ\tutorialTasks::onLoadPosition(0, 1);
    check(!isDone(player, "load"), "a load right after waits until the next task was announced");
    wait level.tutorialNextTaskPauseMs / 1000 + 0.1;
    player openCJ\tutorialTasks::onLoadPosition(0, 1);
    check(isDone(player, "load"), "a load after the announcement finishes loading");
    wait level.tutorialNextTaskPauseMs / 1000 + 0.1;

    player openCJ\tutorialTasks::onLoadPosition(1, 1);
    check(!isDone(player, "earliersave"), "an older save needs two saves");
    player openCJ\tutorialTasks::onSavePosition();
    player openCJ\tutorialTasks::onLoadPosition(1, 1);
    check(isDone(player, "earliersave"), "loading the save before the last finishes its task");

    // The stuck tip comes once, at the 20th load of one save.
    player.tutorialStuckLoads = 0;
    player.tutorialStuckSaveNumber = undefined;
    for (i = 0; i < level.tutorialStuckLoadCount; i++)
    {
        player openCJ\tutorialTasks::onLoadPosition(0, 7);
    }
    check(isDefined(player.tutorialHintTimes) && isDefined(player.tutorialHintTimes["stuck"]),
          "many loads of one save give the stuck tip");
    player openCJ\tutorialTasks::onLoadPosition(0, 8);
    check(player.tutorialStuckLoads == 1, "another save starts counting again");
}

// A jump stats report with the fields of Gsc_JumpStats_TakeReport.
jumpReport(strafeCount, efficiency, bounced, bounceHeightPercent)
{
    report = [];
    for (i = 0; i < openCJ\jumpStats::reportFieldCount(); i++)
    {
        report[i] = 0;
    }
    report[0] = strafeCount;
    report[1] = efficiency;
    report[9] = int(bounced);
    report[12] = bounceHeightPercent;
    return report;
}

// A jump good enough for several tasks finishes only the current one.
checkOneAtATime(player)
{
    makeCurrent(player, "strafe30");
    player openCJ\tutorialTasks::onJumpReport(jumpReport(2, 80, true, 90));
    check(isDone(player, "strafe30"), "an 80% jump finishes the current strafe task");
    check(!isDone(player, "bounce") && !isDone(player, "strafe50") && !isDone(player, "strafe70") &&
          !isDone(player, "strafeswitch") && !isDone(player, "bounceheight"),
          "the same jump finishes no other task");
    current = player openCJ\tutorialTasks::currentTask();
    check(current.key == "bounce", "the next task in the list becomes current");
}

checkJumpReports(player)
{
    makeCurrent(player, "strafe30");
    player openCJ\tutorialTasks::onJumpReport(jumpReport(1, 25, false, -1));
    check(!isDone(player, "strafe30"), "an average of 25 is not yet a strafe jump");
    check(player.tutorialTaskBest["strafe30"] == 25, "the best attempt is kept for the tracker");
    player openCJ\tutorialTasks::onJumpReport(jumpReport(1, 31, false, -1));
    check(isDone(player, "strafe30"), "an average of 31 is a strafe jump");

    makeCurrent(player, "bounce");
    player openCJ\tutorialTasks::onJumpReport(jumpReport(1, 20, false, -1));
    check(!isDone(player, "bounce"), "a jump without a bounce is no bounce");
    player openCJ\tutorialTasks::onJumpReport(jumpReport(1, 20, true, 70));
    check(isDone(player, "bounce"), "a real bounce finishes the bounce task");

    makeCurrent(player, "strafeswitch");
    player openCJ\tutorialTasks::onJumpReport(jumpReport(1, 60, false, -1));
    check(!isDone(player, "strafeswitch"), "one strafe is no strafe switch");
    player openCJ\tutorialTasks::onJumpReport(jumpReport(2, 45, false, -1));
    check(isDone(player, "strafeswitch"), "two strafes at 45% switch strafes");

    makeCurrent(player, "strafe50");
    player openCJ\tutorialTasks::onJumpReport(jumpReport(1, 48, false, -1));
    check(!isDone(player, "strafe50"), "an average of 48 is not yet a better strafe jump");
    player openCJ\tutorialTasks::onJumpReport(jumpReport(1, 52, false, -1));
    check(isDone(player, "strafe50"), "an average of 52 is a better strafe jump");

    makeCurrent(player, "bounceheight");
    player openCJ\tutorialTasks::onJumpReport(jumpReport(1, 20, true, 70));
    check(!isDone(player, "bounceheight"), "70% height is not a high bounce");
    player openCJ\tutorialTasks::onJumpReport(jumpReport(1, 20, true, 85));
    check(isDone(player, "bounceheight"), "85% height finishes the high bounce");

    makeCurrent(player, "strafe70");
    player openCJ\tutorialTasks::onJumpReport(jumpReport(1, 69, false, -1));
    check(!isDone(player, "strafe70"), "an average of 69 is not yet a strong strafe jump");
    player openCJ\tutorialTasks::onJumpReport(jumpReport(1, 70, false, -1));
    check(isDone(player, "strafe70"), "an average of 70 finishes the strong strafe jump");

    // A jump before a task was announced is no best attempt at it.
    makeCurrent(player, "bounceheight");
    player.tutorialCompletableFromMs = getTime() + 1000;
    player openCJ\tutorialTasks::onJumpReport(jumpReport(1, 20, true, 100));
    check(!isDefined(player.tutorialTaskBest["bounceheight"]) && !isDone(player, "bounceheight"),
          "a bounce before the task was announced neither counts nor shows as best");
    player.tutorialCompletableFromMs = undefined;

    malformed = [];
    malformed[0] = 1;
    player openCJ\tutorialTasks::onJumpReport(malformed);
    check(true, "a malformed report is ignored");
}

// "333 to 250 in a jump": a jump that took off at 333 switches to 250 in the air.
checkJumpFPS(player)
{
    makeCurrent(player, "fps333to250");
    player.isOnGround = false;
    player.tutorialTakeoffFPS = 250;
    player openCJ\tutorialTasks::onFPSChanged(333);
    check(!isDone(player, "fps333to250"), "250 to 333 is the wrong way round");
    player.tutorialTakeoffFPS = 333;
    player openCJ\tutorialTasks::onFPSChanged(125);
    check(!isDone(player, "fps333to250"), "333 to 125 is not the task");
    player.isOnGround = true;
    player openCJ\tutorialTasks::onFPSChanged(250);
    check(!isDone(player, "fps333to250"), "switching on the ground does not count");
    player.isOnGround = false;
    player openCJ\tutorialTasks::onFPSChanged(250);
    check(isDone(player, "fps333to250"), "333 to 250 in the air finishes it");
    player.isOnGround = true;

    // A run that turns any% while a checkpoint task is current says it does not count.
    makeCurrent(player, "checkpoint3");
    player.tutorialHintTimes = [];
    player openCJ\anyPct::setAnyPct(true);
    check(isDefined(player.tutorialHintTimes["anypct"]), "turning any% on a checkpoint task gives a tip");
    player openCJ\anyPct::setAnyPct(false);
}

rpgTiming(kind, ms)
{
    timing = spawnStruct();
    timing.kind = kind;
    timing.ms = ms;
    return timing;
}

checkRPGTiming(player)
{
    makeCurrent(player, "rpgbounce");
    player.rpgAngle = 40;
    player openCJ\tutorialTasks::onRPGTiming(rpgTiming("late", 20));
    check(!isDone(player, "rpgbounce"), "a flat RPG does not count, however well timed");
    player.rpgAngle = 85;
    player openCJ\tutorialTasks::onRPGTiming(rpgTiming("early", 40));
    check(!isDone(player, "rpgbounce"), "an RPG before the bounce does not count");
    player openCJ\tutorialTasks::onRPGTiming(rpgTiming("late", 250));
    check(!isDone(player, "rpgbounce"), "250 ms late is too late");
    player openCJ\tutorialTasks::onRPGTiming(rpgTiming("perfect", 0));
    check(isDone(player, "rpgbounce") && !isDone(player, "rpgbouncequick"),
          "a perfect RPG finishes the RPG bounce, not yet the quick one");

    makeCurrent(player, "rpgbouncequick");
    player openCJ\tutorialTasks::onRPGTiming(rpgTiming("late", 150));
    check(!isDone(player, "rpgbouncequick"), "150 ms late is no quick RPG bounce");
    player openCJ\tutorialTasks::onRPGTiming(rpgTiming("late", 70));
    check(isDone(player, "rpgbouncequick"), "70 ms late is a quick RPG bounce");
}

// Assists play the movement in TAS runs, and an any% run skipped checkpoints.
checkRunsThatDoNotCount(player)
{
    makeCurrent(player, "strafe30");
    player.tasRun = true;
    player openCJ\tutorialTasks::onJumpReport(jumpReport(1, 80, false, -1));
    check(!isDone(player, "strafe30"), "a TAS run's jump does not count");
    player.tasRun = false;
    player openCJ\tutorialTasks::onJumpReport(jumpReport(1, 80, false, -1));
    check(isDone(player, "strafe30"), "the same jump in a normal run counts");

    makeCurrent(player, "finish");
    player.anyPct = true;
    player openCJ\tutorialTasks::onRunFinished();
    check(!isDone(player, "finish"), "an any% finish does not count");
    player.anyPct = false;
    player openCJ\tutorialTasks::onRunFinished();
    check(isDone(player, "finish"), "a normal finish counts");
}

checkTrackerAndSkip(player)
{
    makeCurrent(player, "save");
    current = player openCJ\tutorialTasks::currentTask();
    tracker = player openCJ\tutorialTasks::trackerText();
    check(isDefined(tracker) && isSubStr(tracker, current.title), "the tracker names the current task");
    check(isSubStr(player openCJ\tutorialTasks::trackerDescription(), "save key"),
          "the tracker's text under it says what to do");
    player openCJ\tutorialTasks::onMenuResponse("skip");
    check(isDone(player, current.key), "skipping marks the current task done");
    check(player openCJ\tutorialTasks::currentTask() != current, "skipping moves on to the next task");
    for (i = 0; i < level.tutorialTasks.size; i++)
    {
        player.tutorialTasksDone[level.tutorialTasks[i].key] = true;
    }
    check(!isDefined(player openCJ\tutorialTasks::currentTask()), "with every task done there is none current");
    check(!isDefined(player openCJ\tutorialTasks::trackerText()), "with every task done the statistics return");
    check(player openCJ\tutorialTasks::doneCount() == level.tutorialTasks.size, "every task counts as done");

    player openCJ\tutorialTasks::onMenuResponse("reset");
    check(player openCJ\tutorialTasks::doneCount() == 0, "starting over forgets every task");
    first = player openCJ\tutorialTasks::currentTask();
    check(isDefined(first) && first == level.tutorialTasks[0], "after starting over the first task is current");
}

check(passed, label)
{
    level.tasksChecks++;
    if (passed)
    {
        printf("TUTORIAL TASKS PASS: " + label + "\n");
        return;
    }
    level.tasksFailures++;
    printf("TUTORIAL TASKS FAIL: " + label + "\n");
}
