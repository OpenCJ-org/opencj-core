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
// A task done in this server frame would block the next one, so that is forgotten too.
makeCurrent(player, key)
{
    player.tutorialLastCompleteMs = undefined;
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
    check(!isDone(player, "load"), "a load in the same server frame waits for the next task");
    wait 0.05;
    player openCJ\tutorialTasks::onLoadPosition(0, 1);
    check(isDone(player, "load"), "a later load finishes loading");
    wait 0.05;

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
    makeCurrent(player, "strafe40");
    player openCJ\tutorialTasks::onJumpReport(jumpReport(2, 80, true, 90));
    check(isDone(player, "strafe40"), "an 80% jump finishes the current strafe task");
    check(!isDone(player, "bounce") && !isDone(player, "strafe60") && !isDone(player, "strafe75") &&
          !isDone(player, "strafeswitch") && !isDone(player, "bounceheight"),
          "the same jump finishes no other task");
    current = player openCJ\tutorialTasks::currentTask();
    check(current.key == "bounce", "the next task in the list becomes current");
}

checkJumpReports(player)
{
    makeCurrent(player, "strafe40");
    player openCJ\tutorialTasks::onJumpReport(jumpReport(1, 31, false, -1));
    check(!isDone(player, "strafe40"), "31% is not yet a strafe jump");
    check(player.tutorialTaskBest["strafe40"] == 31, "the best attempt is kept for the tracker");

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

    makeCurrent(player, "strafe60");
    player openCJ\tutorialTasks::onJumpReport(jumpReport(1, 62, false, -1));
    check(isDone(player, "strafe60"), "62% finishes the 60% strafe task");

    makeCurrent(player, "bounceheight");
    player openCJ\tutorialTasks::onJumpReport(jumpReport(1, 20, true, 70));
    check(!isDone(player, "bounceheight"), "70% height is not a high bounce");
    player openCJ\tutorialTasks::onJumpReport(jumpReport(1, 20, true, 85));
    check(isDone(player, "bounceheight"), "85% height finishes the high bounce");

    makeCurrent(player, "strafe75");
    player openCJ\tutorialTasks::onJumpReport(jumpReport(1, 74, false, -1));
    check(!isDone(player, "strafe75"), "74% is not yet a strong strafe jump");
    player openCJ\tutorialTasks::onJumpReport(jumpReport(1, 75, false, -1));
    check(isDone(player, "strafe75"), "75% finishes the strong strafe jump");

    malformed = [];
    malformed[0] = 1;
    player openCJ\tutorialTasks::onJumpReport(malformed);
    check(true, "a malformed report is ignored");
}

// "Jump at 333 and 250" counts takeoffs while it is current, not the run's FPS mode.
checkJumpFPS(player)
{
    makeCurrent(player, "strafe40");
    player openCJ\tutorialTasks::_noteJumpFPS(333);
    makeCurrent(player, "mixfps");
    player openCJ\tutorialTasks::_noteJumpFPS(125);
    player openCJ\tutorialTasks::_noteJumpFPS(125);
    check(!isDone(player, "mixfps"), "125 jumps do not count");
    player openCJ\tutorialTasks::_noteJumpFPS(250);
    check(!isDone(player, "mixfps"), "a 333 jump before the task does not count");
    player openCJ\tutorialTasks::_noteJumpFPS(333);
    check(isDone(player, "mixfps"), "a 333 and a 250 jump finish it");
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
    player openCJ\tutorialTasks::onRPGTiming(rpgTiming("early", 40));
    check(!isDone(player, "rpgbounce"), "an RPG before the bounce does not count");
    player openCJ\tutorialTasks::onRPGTiming(rpgTiming("late", 250));
    check(!isDone(player, "rpgbounce"), "250 ms late is too late");
    player openCJ\tutorialTasks::onRPGTiming(rpgTiming("perfect", 0));
    check(isDone(player, "rpgbounce") && !isDone(player, "rpgbounce32"),
          "a perfect RPG finishes the RPG bounce, not yet the quick one");

    makeCurrent(player, "rpgbounce32");
    player openCJ\tutorialTasks::onRPGTiming(rpgTiming("late", 150));
    check(!isDone(player, "rpgbounce32"), "150 ms late is no quick RPG bounce");
    player openCJ\tutorialTasks::onRPGTiming(rpgTiming("late", 30));
    check(isDone(player, "rpgbounce32"), "30 ms late is a quick RPG bounce");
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
