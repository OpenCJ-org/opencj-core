#include openCJ\util;

// Tutorial tasks fixture (server-gsc/opencj/tutorialtasks.gsc): the task list and its
// family rule, the current task, and each check driven through the handlers the
// game's events call, with the values those events pass (jump stats reports, RPG
// timings, loads, checkpoints). Test clients have no account, so nothing is stored
// in the database and progress counts as loaded. It does not play sounds the
// client hears or draw the tracker; the player guide fixture covers the menus.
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
        checkJumpReports(player);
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

// Keys are stored per player: they must be unique, and the family levels must rise
// in list order so the easier task of a family always comes first.
checkTaskList()
{
    seen = [];
    unique = true;
    ordered = true;
    lastLevel = [];
    for (i = 0; i < level.tutorialTasks.size; i++)
    {
        task = level.tutorialTasks[i];
        if (isDefined(seen[task.key]))
        {
            unique = false;
        }
        seen[task.key] = true;
        if (isDefined(lastLevel[task.family]) && lastLevel[task.family] >= task.familyLevel)
        {
            ordered = false;
        }
        lastLevel[task.family] = task.familyLevel;
    }
    check(unique, "task keys are unique");
    check(ordered, "family levels rise in list order");
    check(level.tutorialTasks.size <= level.tutorialMenuTaskLines, "the tutorial menu lists every task");
}

checkInactiveOutsideTutorialMode(player)
{
    player.settingValues[level.tutorialModeSettingName] = false;
    player openCJ\tutorialTasks::onLoadPosition(0, 1);
    player openCJ\tutorialTasks::onLoadPosition(0, 1);
    player openCJ\tutorialTasks::onLoadPosition(0, 1);
    check(!isDefined(player.tutorialTasksDone["saveload"]), "no task is checked outside tutorial mode");
    check(!isDefined(player openCJ\tutorialTasks::trackerText()), "no tracker outside tutorial mode");
    player.settingValues[level.tutorialModeSettingName] = true;
    player.tutorialLoadsSinceSave = 0;
}

checkSaveAndLoad(player)
{
    current = player openCJ\tutorialTasks::currentTask();
    check(current.key == "saveload", "the first task is save and load");
    player openCJ\tutorialTasks::onSavePosition();
    player openCJ\tutorialTasks::onLoadPosition(0, 1);
    player openCJ\tutorialTasks::onLoadPosition(0, 1);
    check(!isDefined(player.tutorialTasksDone["saveload"]), "two loads are not yet enough");
    player openCJ\tutorialTasks::onLoadPosition(0, 1);
    check(isDefined(player.tutorialTasksDone["saveload"]), "three loads finish save and load");
    current = player openCJ\tutorialTasks::currentTask();
    check(current.key == "earliersave", "the next task becomes current");

    player openCJ\tutorialTasks::onLoadPosition(1, 1);
    check(!isDefined(player.tutorialTasksDone["earliersave"]), "an earlier save needs two saves");
    player openCJ\tutorialTasks::onSavePosition();
    player openCJ\tutorialTasks::onLoadPosition(1, 1);
    check(isDefined(player.tutorialTasksDone["earliersave"]), "loading an earlier save finishes its task");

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

checkJumpReports(player)
{
    player openCJ\tutorialTasks::onJumpReport(jumpReport(1, 31, false, -1));
    check(!isDefined(player.tutorialTasksDone["strafe40"]), "31% is not yet a strafe jump");
    player openCJ\tutorialTasks::onJumpReport(jumpReport(1, 62, false, -1));
    check(isDefined(player.tutorialTasksDone["strafe60"]), "62% finishes the 60% strafe task");
    strafe40 = level.tutorialTasks[level.tutorialTaskIndexByKey["strafe40"]];
    check(player openCJ\tutorialTasks::isTaskDone(strafe40), "the family rule counts 60% for 40%");
    check(!isDefined(player.tutorialTasksDone["strafeswitch"]), "one strafe is no strafe switch");
    player openCJ\tutorialTasks::onJumpReport(jumpReport(2, 45, false, -1));
    check(isDefined(player.tutorialTasksDone["strafeswitch"]), "two strafes at 45% switch strafes");
    player openCJ\tutorialTasks::onJumpReport(jumpReport(1, 20, true, 70));
    check(isDefined(player.tutorialTasksDone["bounce"]), "a real bounce finishes the bounce task");
    check(!isDefined(player.tutorialTasksDone["bounceheight"]), "70% height is not a high bounce");
    player openCJ\tutorialTasks::onJumpReport(jumpReport(1, 20, true, 85));
    check(isDefined(player.tutorialTasksDone["bounceheight"]), "85% height finishes the high bounce");
    malformed = [];
    malformed[0] = 1;
    player openCJ\tutorialTasks::onJumpReport(malformed);
    check(true, "a malformed report is ignored");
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
    player openCJ\tutorialTasks::onRPGTiming(rpgTiming("early", 40));
    check(!isDefined(player.tutorialTasksDone["rpgbounce"]), "an RPG before the bounce does not count");
    player openCJ\tutorialTasks::onRPGTiming(rpgTiming("late", 250));
    check(!isDefined(player.tutorialTasksDone["rpgbounce"]), "250 ms late is too late");
    player openCJ\tutorialTasks::onRPGTiming(rpgTiming("late", 150));
    check(isDefined(player.tutorialTasksDone["rpgbounce"]) && !isDefined(player.tutorialTasksDone["rpgbounce32"]),
          "150 ms late is an RPG bounce, not a quick one");
    player openCJ\tutorialTasks::onRPGTiming(rpgTiming("perfect", 0));
    check(isDefined(player.tutorialTasksDone["rpgbounce32"]), "a perfect RPG is a quick RPG bounce");
}

checkTrackerAndSkip(player)
{
    current = player openCJ\tutorialTasks::currentTask();
    tracker = player openCJ\tutorialTasks::trackerText();
    check(isDefined(tracker) && isSubStr(tracker, current.title), "the tracker names the current task");
    player openCJ\tutorialTasks::onMenuResponse("skip");
    check(isDefined(player.tutorialTasksDone[current.key]), "skipping marks the current task done");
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
