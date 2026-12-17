#include openCJ\util;

// Tutorial tasks: practice for the lessons, in tutorial mode. Each task is checked
// from what the player does on any map (saves and loads, jump stats, bounces, RPG
// timing, FPS, checkpoints), so it never depends on one map's geometry.
//
// Completed tasks are stored per account (playerTutorialTasks, migration 045) by
// their key, so progress continues after a reconnect and on any map. The order of
// level.tutorialTasks, easiest first, is only kept in this file: a new task can be
// inserted anywhere, and the current task is always the first one not done.
// Never rename a key; stored progress refers to it.
//
// Family rule: tasks of one family check the same skill at rising levels (strafe
// efficiency 40, 60, 75). Doing a level counts for every lower level of its family.
//
// The task tracker takes the checkpoint records' place at the top right while
// tutorial mode is on (hud.menu "OpenCJ task tracker"). The tutorial menu lists the
// tasks.

onInit()
{
    // How long the tracker stays highlighted after the first visit's guide.
    level.tutorialTrackerHighlightSeconds = 8;
    level.tutorialTasks = [];
    level.tutorialTaskIndexByKey = [];
    _addTask("saveload", "save", 1, "Save and load",
        "Save your position, then load it three times.", "Save and load");
    _addTask("earliersave", "save", 2, "Load an earlier save",
        "Save in two places, then hold Use and press Fire to load the earlier one.", "Earlier saves");
    _addTask("sprint", "sprint", 1, "Sprint into a jump",
        "Press your sprint key while you run forward, then jump.", "Sprint");
    _addTask("checkpoint1", "route", 1, "Reach a checkpoint",
        "Reach the first checkpoint of a route. The easiest route is the best start.",
        "What CodJumper is");
    _addTask("strafe40", "strafe", 1, "Strafe jump",
        "Strafe in the air until jump stats show 40% or more for a jump.", "Strafe jumping");
    _addTask("bounce", "bounce", 1, "Bounce",
        "Hit a bounce while you fall, so it sends you up again.", "Bounces");
    _addTask("checkpoint3", "route", 2, "Reach 3 checkpoints",
        "Reach three checkpoints of your route.", "What CodJumper is");
    _addTask("strafeswitch", "strafeswitch", 1, "Switch strafes",
        "In one jump, strafe with W and A, then with W and D (or the other way round), at 40% or more.",
        "Switching strafes");
    _addTask("mixfps", "fps", 1, "Use 333 and 250",
        "Use both 333 and 250 FPS in one run.", "Your FPS keys");
    _addTask("fpsswitch", "fps", 2, "Switch FPS in the air",
        "Change your FPS in the middle of a jump.", "Switching FPS in a jump");
    _addTask("routequarter", "route", 3, "A quarter of the route",
        "Pass a quarter of your route's checkpoints.", "What CodJumper is");
    _addTask("rpgjump", "rpgjump", 1, "RPG jump",
        "Look down and fire, then jump as the rocket comes out, to jump higher than a normal jump.",
        "Timing the shot");
    _addTask("rpgbounce", "rpgbounce", 1, "RPG bounce",
        "Fire the RPG just after you hit a bounce, for an extra push up.", "Timing the shot");
    _addTask("strafe60", "strafe", 2, "Better strafe jump",
        "Strafe so jump stats show 60% or more for a jump.", "Turn at the right speed");
    _addTask("routehalf", "route", 4, "Half the route",
        "Pass half of your route's checkpoints.", "What CodJumper is");
    _addTask("bounceheight", "bounceheight", 1, "High bounce",
        "Bounce so jump stats show 80% or more of the possible height.", "When a bounce works");
    _addTask("routethreequarters", "route", 5, "Three quarters of the route",
        "Pass three quarters of your route's checkpoints.", "What CodJumper is");
    _addTask("strafe75", "strafe", 3, "Strong strafe jump",
        "Strafe so jump stats show 75% or more for a jump.", "Turn at the right speed");
    _addTask("rpgbounce32", "rpgbounce", 2, "Quick RPG bounce",
        "Fire the RPG at most 32 ms after you hit a bounce.", "Timing the shot");
    _addTask("finish", "route", 6, "Finish the route",
        "Finish a route of this map.", "What CodJumper is");

    // Measures (agreed with the maintainer, 2026-12-17; raise them as players improve).
    level.tutorialSaveLoadCount = 3;
    // Jumping ends a sprint, so a takeoff this soon after the last sprinting frame
    // was a sprint into the jump.
    level.tutorialSprintBeforeTakeoffMs = 200;
    level.tutorialStrafeSwitchCount = 2;
    level.tutorialStrafeSwitchEfficiency = 40;
    level.tutorialBounceHeightPercent = 80;
    // A late RPG loses about 0.064 units of height per ms (measurements.gsc), so even
    // 200 ms late still adds noticeable height for a beginner.
    level.tutorialRPGBounceMaxLateMs = 200;
    level.tutorialRPGBounceQuickMs = 32;
    // An RPG jump: fired from 500 ms before to 300 ms after the takeoff, reaching at
    // least this much higher than a plain jump at the takeoff FPS.
    level.tutorialRPGBeforeTakeoffMs = 500;
    level.tutorialRPGAfterTakeoffMs = 300;
    level.tutorialRPGExtraHeight = 12;
    // Standing jump peaks per FPS (the guide's FPS lesson, engine measurements).
    level.tutorialJumpPeak = [];
    level.tutorialJumpPeak[333] = 46.4;
    level.tutorialJumpPeak[250] = 41.6;
    level.tutorialJumpPeak[125] = 41.3;
    // Loads of one save before the "stuck" tip.
    level.tutorialStuckLoadCount = 20;
    level.tutorialTrackerLineCharacters = 44;
    level.tutorialMenuTaskLines = 20;
}

// Registers one task. family and level implement the family rule; lessonTitle is the
// title of the lesson page the task practises.
_addTask(key, family, familyLevel, title, text, lessonTitle)
{
    task = spawnStruct();
    task.key = key;
    task.family = family;
    task.familyLevel = familyLevel;
    task.title = title;
    task.text = text;
    task.lessonTitle = lessonTitle;
    level.tutorialTaskIndexByKey[key] = level.tutorialTasks.size;
    level.tutorialTasks[level.tutorialTasks.size] = task;
}

onPlayerConnect()
{
    self.tutorialTasksDone = [];
    self.tutorialTasksLoaded = false;
    self.tutorialTasksLoadRequest = 0;
    self.tutorialTaskBest = [];
    self.tutorialLoadsSinceSave = 0;
    self.tutorialSaveCount = 0;
    self.tutorialStuckSaveNumber = undefined;
    self.tutorialStuckLoads = 0;
    self.tutorialTakeoffTime = undefined;
    self.tutorialTakeoffZ = undefined;
    self.tutorialTakeoffFPS = undefined;
    self.tutorialFPSChangedInAir = false;
    self.tutorialAirPeakZ = undefined;
    self.tutorialLastSprintMs = undefined;
    self.tutorialTrackerText = "";
}

// Every server frame while alive: remembers when the player last sprinted, for the
// sprint task.
whileAlive()
{
    if (!self _isActive() || isDefined(self.tutorialTasksDone["sprint"]))
    {
        return;
    }
    if (self isSprinting())
    {
        self.tutorialLastSprintMs = getTime();
    }
}

// Tasks are checked while tutorial mode is on and the player's progress is loaded.
_isActive()
{
    return self.tutorialTasksLoaded && self openCJ\tutorial::isTutorialMode();
}

// Called when tutorial mode switches on, also when the stored settings are applied
// after login. Loads the player's completed tasks once per connection.
onTutorialModeOn()
{
    if (self.tutorialTasksLoaded)
    {
        self _refreshTracker();
        return;
    }
    self thread _loadProgress();
}

onTutorialModeOff()
{
    self _refreshTracker();
}

// Reads the completed task keys. A newer request or a disconnect makes an older
// reply worthless, so only the latest request applies its rows.
_loadProgress()
{
    self endon("disconnect");
    if (!self openCJ\login::isLoggedIn())
    {
        return;
    }
    self.tutorialTasksLoadRequest++;
    request = self.tutorialTasksLoadRequest;
    query = "SELECT t.taskKey FROM playerTutorialTasks p" +
            " JOIN tutorialTasks t ON t.taskID = p.taskID" +
            " WHERE p.playerID = " + self openCJ\login::getPlayerID();
    rows = self openCJ\mySQL::mysqlAsyncQuery(query);
    if (request != self.tutorialTasksLoadRequest || !isDefined(rows))
    {
        return;
    }
    for (i = 0; i < rows.size; i++)
    {
        self.tutorialTasksDone[rows[i][0]] = true;
    }
    self.tutorialTasksLoaded = true;
    // The client keeps a highlight a disconnect cut short.
    self setClientCvar("opencj_task_tracker_highlight", 0);
    self _refreshTracker();
}

isTaskDone(task)
{
    if (isDefined(self.tutorialTasksDone[task.key]))
    {
        return true;
    }
    // Family rule: a higher level of the same family counts for this one.
    for (i = 0; i < level.tutorialTasks.size; i++)
    {
        other = level.tutorialTasks[i];
        if (other.family == task.family && other.familyLevel > task.familyLevel &&
            isDefined(self.tutorialTasksDone[other.key]))
        {
            return true;
        }
    }
    return false;
}

// The first task not done, or undefined when every task is done.
currentTask()
{
    for (i = 0; i < level.tutorialTasks.size; i++)
    {
        if (!self isTaskDone(level.tutorialTasks[i]))
        {
            return level.tutorialTasks[i];
        }
    }
    return undefined;
}

doneCount()
{
    count = 0;
    for (i = 0; i < level.tutorialTasks.size; i++)
    {
        if (self isTaskDone(level.tutorialTasks[i]))
        {
            count++;
        }
    }
    return count;
}

// Marks a task done (when it is not yet), stores it and tells the player. Tasks can
// be done in any order; the tracker always shows the first one still open. A skipped
// task is stored the same way but gets no "done" sound.
_complete(key, wasSkipped)
{
    task = level.tutorialTasks[level.tutorialTaskIndexByKey[key]];
    if (self isTaskDone(task))
    {
        return;
    }
    wasCurrent = self currentTask() == task;
    self.tutorialTasksDone[key] = true;
    self _store(key);
    if (isDefined(wasSkipped) && wasSkipped)
    {
        self iprintlnbold("^3Task skipped: ^7" + task.title);
    }
    else
    {
        self playLocalSound("opencj_tutorial_task_done");
        self iprintlnbold("^2Task done: ^7" + task.title);
    }
    self _refreshTracker();
    next = self currentTask();
    if (!isDefined(next))
    {
        self thread _announceAllDone();
        return;
    }
    if (wasCurrent)
    {
        self thread _announceNext(next);
    }
}

_store(key)
{
    if (!self openCJ\login::isLoggedIn())
    {
        return;
    }
    query = "CALL completeTutorialTask(" + self openCJ\login::getPlayerID() + ", " + dbStr(key) + ")";
    self thread openCJ\mySQL::mysqlAsyncQueryNosave(query);
}

// The next task comes a moment after the "done" sound, so the two do not overlap.
_announceNext(task)
{
    self endon("disconnect");
    pauseSeconds = 1.5;
    wait pauseSeconds;
    // Meanwhile the task may be done too, or every task (no current task at all).
    current = self currentTask();
    if (!self _isActive() || !isDefined(current) || current != task)
    {
        return;
    }
    self playLocalSound("opencj_tutorial_task_new");
    self sendLocalChatMessage("Next task: " + task.title + ". " + task.text);
}

_announceAllDone()
{
    self endon("disconnect");
    pauseSeconds = 1.5;
    wait pauseSeconds;
    self playLocalSound("opencj_tutorial_complete");
    self iprintlnbold("^2You finished every tutorial task!");
    self sendLocalChatMessage("You finished every tutorial task. Switch tutorial mode off in the " +
                              "Tutorial menu when you no longer want its helpers.");
}

// A tip with its own sound, at most once per kind and minute, so tips never spam.
_hint(kind, text)
{
    tipIntervalMs = 60 * 1000;
    if (!isDefined(self.tutorialHintTimes))
    {
        self.tutorialHintTimes = [];
    }
    if (isDefined(self.tutorialHintTimes[kind]) && getTime() - self.tutorialHintTimes[kind] < tipIntervalMs)
    {
        return;
    }
    self.tutorialHintTimes[kind] = getTime();
    self playLocalSound("opencj_tutorial_hint");
    self sendLocalChatMessage("^3Tip: ^7" + text);
}

// Remembers a new best attempt at the current task's measure for the tracker, with a
// quiet tick. Higher is better.
_noteBest(key, value)
{
    current = self currentTask();
    if (!isDefined(current) || current.key != key)
    {
        return;
    }
    if (isDefined(self.tutorialTaskBest[key]) && self.tutorialTaskBest[key] >= value)
    {
        return;
    }
    self.tutorialTaskBest[key] = value;
    self playLocalSound("opencj_tutorial_best");
    self _refreshTracker();
}

// ---- Task checks ------------------------------------------------------------------

onSavePosition()
{
    if (!self _isActive())
    {
        return;
    }
    self.tutorialSaveCount++;
    self.tutorialLoadsSinceSave = 0;
}

// backwardsCount is 0 for the newest save and more for earlier ones (Use + Fire).
onLoadPosition(backwardsCount, saveNumber)
{
    if (!self _isActive())
    {
        return;
    }
    self.tutorialLoadsSinceSave++;
    if (self.tutorialLoadsSinceSave >= level.tutorialSaveLoadCount)
    {
        self _complete("saveload");
    }
    if (isDefined(backwardsCount) && backwardsCount > 0 && self.tutorialSaveCount >= 2)
    {
        self _complete("earliersave");
    }
    self _checkStuck(saveNumber);
}

// Many loads of the same save: the player is stuck on that jump.
_checkStuck(saveNumber)
{
    if (!isDefined(saveNumber))
    {
        return;
    }
    if (!isDefined(self.tutorialStuckSaveNumber) || self.tutorialStuckSaveNumber != saveNumber)
    {
        self.tutorialStuckSaveNumber = saveNumber;
        self.tutorialStuckLoads = 0;
    }
    self.tutorialStuckLoads++;
    if (self.tutorialStuckLoads == level.tutorialStuckLoadCount)
    {
        self _hint("stuck", "Stuck on this jump? Type !demo to watch how this route is done, or " +
                            "spectate a player who is further.");
    }
}

// Called with the filtered ground state (events/onGroundChanged.gsc) at takeoff and
// landing.
onOnGround(isOnGround)
{
    if (!self _isActive())
    {
        return;
    }
    if (!isOnGround)
    {
        self _onTakeoff();
        return;
    }
    self _onLanding();
}

_onTakeoff()
{
    self.tutorialTakeoffTime = getTime();
    self.tutorialTakeoffZ = self.origin[2];
    self.tutorialTakeoffFPS = self openCJ\fps::getCurrentFPS();
    self.tutorialFPSChangedInAir = false;
    self.tutorialAirPeakZ = self.origin[2];
    if (isDefined(self.tutorialLastSprintMs) &&
        getTime() - self.tutorialLastSprintMs <= level.tutorialSprintBeforeTakeoffMs)
    {
        self _complete("sprint");
    }
    self thread _trackAirPeak();
}

// The highest point of the jump, for the RPG jump task.
_trackAirPeak()
{
    self endon("disconnect");
    self notify("tutorial_air_peak");
    self endon("tutorial_air_peak");
    while (isDefined(self.isOnGround) && !self.isOnGround && self.sessionState == "playing")
    {
        if (self.origin[2] > self.tutorialAirPeakZ)
        {
            self.tutorialAirPeakZ = self.origin[2];
        }
        wait 0.05;
    }
}

_onLanding()
{
    self notify("tutorial_air_peak");
    if (self.tutorialFPSChangedInAir)
    {
        self _complete("fpsswitch");
    }
    fpsMode = self openCJ\fps::getCurrentFPSMode();
    if (fpsMode == "mix" || fpsMode == "hax")
    {
        self _complete("mixfps");
    }
    self _checkRPGJump();
}

onFPSChanged(newFPS)
{
    if (!self _isActive() || !isDefined(self.isOnGround) || self.isOnGround)
    {
        return;
    }
    if (isDefined(self.tutorialTakeoffTime))
    {
        self.tutorialFPSChangedInAir = true;
    }
}

// An RPG fired around the takeoff that took the player clearly higher than a plain
// jump at the takeoff FPS.
_checkRPGJump()
{
    if (!isDefined(self.rpgTime) || !isDefined(self.tutorialTakeoffTime) || !isDefined(self.tutorialAirPeakZ))
    {
        return;
    }
    firedAfterTakeoffMs = self.rpgTime - self.tutorialTakeoffTime;
    if (firedAfterTakeoffMs < 0 - level.tutorialRPGBeforeTakeoffMs ||
        firedAfterTakeoffMs > level.tutorialRPGAfterTakeoffMs)
    {
        return;
    }
    plainPeak = level.tutorialJumpPeak[125];
    if (isDefined(self.tutorialTakeoffFPS) && isDefined(level.tutorialJumpPeak[self.tutorialTakeoffFPS]))
    {
        plainPeak = level.tutorialJumpPeak[self.tutorialTakeoffFPS];
    }
    reached = self.tutorialAirPeakZ - self.tutorialTakeoffZ;
    if (reached >= plainPeak + level.tutorialRPGExtraHeight)
    {
        self _complete("rpgjump");
    }
    if (!isDefined(self.tutorialTakeoffFPS) || self.tutorialTakeoffFPS != 333)
    {
        self _hint("rpg333", "If you use 333 FPS, your RPG jumps reach higher.");
    }
}

// The jump stats report of every jump (jumpstats.gsc): fields as documented at
// Gsc_JumpStats_TakeReport.
onJumpReport(report)
{
    if (!self _isActive() || !isDefined(report) || report.size != openCJ\jumpStats::reportFieldCount())
    {
        return;
    }
    strafeCount = report[0];
    efficiency = report[1];
    bounced = report[9] != 0;
    bounceHeightPercent = report[12];
    if (strafeCount > 0 && efficiency >= 0)
    {
        self _noteBest("strafe40", efficiency);
        self _noteBest("strafe60", efficiency);
        self _noteBest("strafe75", efficiency);
        if (efficiency >= 75)
        {
            self _complete("strafe75");
        }
        else if (efficiency >= 60)
        {
            self _complete("strafe60");
        }
        else if (efficiency >= 40)
        {
            self _complete("strafe40");
        }
    }
    if (strafeCount >= level.tutorialStrafeSwitchCount && efficiency >= level.tutorialStrafeSwitchEfficiency)
    {
        self _complete("strafeswitch");
    }
    if (bounced)
    {
        self _complete("bounce");
        if (bounceHeightPercent >= 0)
        {
            self _noteBest("bounceheight", bounceHeightPercent);
        }
        if (bounceHeightPercent >= level.tutorialBounceHeightPercent)
        {
            self _complete("bounceheight");
        }
    }
}

// RPG timing against a bounce (openCJ\measurements::getRPGTiming): early when the RPG
// came before the bounce, late or perfect after it.
onRPGTiming(timing)
{
    if (!self _isActive() || !isDefined(timing))
    {
        return;
    }
    if (timing.kind == "early")
    {
        self _hint("rpgearly", "That RPG came before the bounce, and the bounce took its push away. " +
                               "Fire just after you touch the bounce.");
        return;
    }
    if (timing.ms > level.tutorialRPGBounceMaxLateMs)
    {
        return;
    }
    self _complete("rpgbounce");
    if (timing.ms <= level.tutorialRPGBounceQuickMs)
    {
        self _complete("rpgbounce32");
        return;
    }
    self _hint("rpglate", "Good RPG bounce! Firing even sooner after the bounce pushes you higher.");
}

// Called by checkpoints.gsc when a checkpoint of the run is passed.
onCheckpointPassed(checkpoint)
{
    if (!self _isActive())
    {
        return;
    }
    passed = openCJ\checkpoints::getPassedCheckpointCount(checkpoint);
    remaining = openCJ\checkpoints::getRemainingCheckpointCount(checkpoint);
    if (!isDefined(passed))
    {
        return;
    }
    if (passed >= 1)
    {
        self _complete("checkpoint1");
    }
    if (passed >= 3)
    {
        self _complete("checkpoint3");
    }
    if (!isDefined(remaining) || passed + remaining <= 0)
    {
        return;
    }
    share = passed / (passed + remaining);
    if (share >= 0.75)
    {
        self _complete("routethreequarters");
    }
    else if (share >= 0.5)
    {
        self _complete("routehalf");
    }
    else if (share >= 0.25)
    {
        self _complete("routequarter");
    }
}

onRunFinished()
{
    if (!self _isActive())
    {
        return;
    }
    self _complete("finish");
}

// ---- Tracker and menu ---------------------------------------------------------------

// The task tracker's text, or undefined to show the checkpoint records: tutorial
// mode off, progress not loaded, or every task done.
trackerText()
{
    if (!self _isActive())
    {
        return undefined;
    }
    task = self currentTask();
    if (!isDefined(task))
    {
        return undefined;
    }
    taskNumber = level.tutorialTaskIndexByKey[task.key] + 1;
    text = "^5Task " + taskNumber + " of " + level.tutorialTasks.size + "\n^7" + task.title;
    lines = openCJ\menus\commands::wrapText(task.text, level.tutorialTrackerLineCharacters);
    maxTextLines = 3;
    for (i = 0; i < lines.size && i < maxTextLines; i++)
    {
        text += "\n^7" + lines[i];
    }
    if (isDefined(self.tutorialTaskBest[task.key]))
    {
        text += "\n^3Best so far: " + self.tutorialTaskBest[task.key] + "%";
    }
    return text;
}

// Sends the tracker's text when it changed; empty hides it and shows the checkpoint
// records again.
_refreshTracker()
{
    text = self trackerText();
    if (!isDefined(text))
    {
        text = "";
    }
    if (text == self.tutorialTrackerText)
    {
        return;
    }
    self.tutorialTrackerText = text;
    self setClientCvar("opencj_task_tracker", text);
}

// Sends the tutorial menu its task list: the current task, how many are done and one
// line per task (done in green, the current one in yellow).
publishMenu()
{
    task = self currentTask();
    title = "Every task done!";
    text = "Well played. Switch tutorial mode off when you no longer want its helpers.";
    if (isDefined(task))
    {
        title = task.title;
        text = task.text;
    }
    self setClientCvars(
        "opencj_task_title", title,
        "opencj_task_text", text,
        "opencj_task_count", self doneCount() + " of " + level.tutorialTasks.size + " done",
        "opencj_task_open", int(isDefined(task)),
        "opencj_task_any_done", int(self doneCount() > 0));
    for (i = 0; i < level.tutorialMenuTaskLines; i++)
    {
        line = "";
        if (i < level.tutorialTasks.size)
        {
            listed = level.tutorialTasks[i];
            line = "   " + listed.title;
            if (self isTaskDone(listed))
            {
                line = "^2+ " + listed.title;
            }
            else if (isDefined(task) && listed == task)
            {
                line = "^3> " + listed.title;
            }
        }
        self setClientCvar("opencj_task_line" + i, line);
    }
}

// The tutorial menu's task buttons: skip the current task, show its lesson or a demo.
// Tutorial menu: "skip" and "lesson" (How to do it) for the current task, "reset"
// (Start over, after its confirmation) for every task.
onMenuResponse(response)
{
    if (response == "reset")
    {
        self _resetProgress();
        return;
    }
    task = self currentTask();
    if (!isDefined(task))
    {
        return;
    }
    if (response == "skip")
    {
        self _complete(task.key, true);
        self publishMenu();
        return;
    }
    if (response == "lesson")
    {
        self openCJ\tutorial::closeMenus();
        self openCJ\guide::startTutorialLessonAt(task.lessonTitle);
    }
}

// After the guide of a player who took the lessons (guide.gsc), once: says where the
// current task is and highlights the tracker for a moment.
pointToCurrentTask()
{
    task = self currentTask();
    if (!self _isActive() || !isDefined(task))
    {
        return;
    }
    which = "first";
    if (self doneCount() > 0)
    {
        which = "next";
    }
    self playLocalSound("opencj_tutorial_task_new");
    self iprintlnbold("Your " + which + " task is top right: ^3" + task.title);
    self sendLocalChatMessage("Your " + which + " task: " + task.title + ". " + task.text);
    self setClientCvar("opencj_task_tracker_highlight", 1);
    self thread _endTrackerHighlight();
}

_endTrackerHighlight()
{
    self endon("disconnect");
    wait level.tutorialTrackerHighlightSeconds;
    self setClientCvar("opencj_task_tracker_highlight", 0);
}

// Forgets every done and skipped task, so the tasks start again from the first.
_resetProgress()
{
    // A load still on its way would bring the old progress back.
    self.tutorialTasksLoadRequest++;
    self.tutorialTasksLoaded = true;
    self.tutorialTasksDone = [];
    self.tutorialTaskBest = [];
    self _storeReset();
    self iprintlnbold("Your tasks start again from the first one.");
    self _refreshTracker();
    self publishMenu();
}

_storeReset()
{
    if (!self openCJ\login::isLoggedIn())
    {
        return;
    }
    query = "CALL resetTutorialTasks(" + self openCJ\login::getPlayerID() + ")";
    self thread openCJ\mySQL::mysqlAsyncQueryNosave(query);
}
