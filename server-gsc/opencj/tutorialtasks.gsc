#include openCJ\util;

// Tutorial tasks: practice for the lessons, in tutorial mode. Each task is checked
// from what the player does on any map (saves and loads, jump stats, bounces, RPG
// timing, FPS, checkpoints), so it never depends on one map's geometry.
//
// Completed tasks are stored per account (playerTutorialTasks, migration 045) by
// their key, so progress continues after a reconnect and on any map. The order of
// level.tutorialTasks, easiest first, is only kept in this file: a new task can be
// inserted anywhere, and the current task is always the first one not done. Tasks are
// done one at a time: only the current task can be done (user decision, 2026-12-17),
// so a jump that would satisfy several tasks never finishes more than one.
// Never rename a key; stored progress refers to it.
//
// The task tracker takes the checkpoint records' place at the top right while
// tutorial mode is on (hud.menu "OpenCJ task tracker"): the task's number and title,
// and below them, smaller, what to do. The tutorial menu lists the tasks.

onInit()
{
    // How long the tracker stays highlighted after the first visit's guide.
    level.tutorialTrackerHighlightSeconds = 8;
    level.tutorialTasks = [];
    level.tutorialTaskIndexByKey = [];
    _addTask("save", "Save your position",
        "Press your save key. You can save as often as you like.", "Save and load");
    _addTask("load", "Load your position",
        "Press your load key to go back to your last save.", "Save and load");
    _addTask("earliersave", "Load an older save",
        "Every save is kept. Save in a new spot, then hold Use and press Fire to go back to " +
        "the save before it.", "Earlier saves");
    _addTask("sprint", "Sprint into a jump",
        "Press your sprint key while you run forward, then jump.", "Sprint");
    _addTask("checkpoint1", "Reach a checkpoint",
        "Reach the first checkpoint of a route. The easiest route is the best start.",
        "What CodJumper is");
    _addTask("strafe30", "Strafe jump",
        "Strafe in the air until jump stats show an average (avg) of 30 or more for a jump.",
        "Strafe jumping");
    _addTask("bounce", "Bounce",
        "Jump, then touch a bounce while you fall, before you land: it sends you up again.",
        "Bounces");
    _addTask("checkpoint3", "Reach 3 checkpoints",
        "Reach three checkpoints of your route.", "What CodJumper is");
    _addTask("strafeswitch", "Switch strafes",
        "In one jump, strafe with W and A, then with W and D (or the other way round), with an " +
        "average of 40 or more.",
        "Switching strafes");
    _addTask("fps333to250", "333 to 250 in a jump",
        "Take off at 333 FPS, then switch to 250 FPS with your FPS bind before you land.",
        "Switching FPS in a jump");
    _addTask("rpgjump", "RPG jump",
        "Look down and fire, then jump as the rocket comes out, to jump higher than a normal jump.",
        "Timing the shot");
    _addTask("rpgbounce", "RPG bounce",
        "Fire the RPG straight down just after you hit a bounce, for an extra push up.",
        "Timing the shot");
    _addTask("strafe50", "Better strafe jump",
        "Strafe so jump stats show an average (avg) of 50 or more for a jump.", "Turn at the right speed");
    _addTask("bounceheight", "High bounce",
        "Bounce so the Height line of jump stats shows 80 or more.", "When a bounce works");
    _addTask("strafe70", "Strong strafe jump",
        "Strafe so jump stats show an average (avg) of 70 or more for a jump.", "Turn at the right speed");
    _addTask("rpgbouncequick", "Quick RPG bounce",
        "Fire the RPG straight down at most 75 ms after you hit a bounce.", "Timing the shot");
    // The route comes last, once every skill was practised.
    _addTask("routequarter", "A quarter of the route",
        "Pass a quarter of your route's checkpoints.", "What CodJumper is");
    _addTask("routehalf", "Half the route",
        "Pass half of your route's checkpoints.", "What CodJumper is");
    _addTask("routethreequarters", "Three quarters of the route",
        "Pass three quarters of your route's checkpoints.", "What CodJumper is");
    _addTask("finish", "Finish a route",
        "Finish a route of any map.", "What CodJumper is");

    // Measures (agreed with the maintainer, 2026-12-17; raise them as players improve).
    // Jumping ends a sprint, so a takeoff this soon after the last sprinting frame
    // was a sprint into the jump.
    level.tutorialSprintBeforeTakeoffMs = 200;
    // Tasks that need the route's checkpoints in order, so an any% run does not count.
    level.tutorialRouteTasks = [];
    routeKeys = strTok("checkpoint1 checkpoint3 routequarter routehalf routethreequarters finish", " ");
    for (i = 0; i < routeKeys.size; i++)
    {
        level.tutorialRouteTasks[routeKeys[i]] = true;
    }
    // Jump stats' average strafe efficiency for the strafe tasks.
    level.tutorialStrafeEfficiency = [];
    level.tutorialStrafeEfficiency["strafe30"] = 30;
    level.tutorialStrafeEfficiency["strafe50"] = 50;
    level.tutorialStrafeEfficiency["strafe70"] = 70;
    level.tutorialStrafeSwitchCount = 2;
    level.tutorialStrafeSwitchEfficiency = 40;
    level.tutorialBounceHeightPercent = 80;
    // A late RPG loses about 0.064 units of height per ms (measurements.gsc), so even
    // 200 ms late still adds noticeable height for a beginner.
    level.tutorialRPGBounceMaxLateMs = 200;
    level.tutorialRPGBounceQuickMs = 75;
    // RPG bounces count only when fired close to straight down (85; jump stats show the
    // angle), since a flat shot gives little push however well it is timed.
    level.tutorialRPGBounceMinAngle = 70;
    // A task can be done only once it was announced, so two tasks never finish back to
    // back before the player saw the second one.
    level.tutorialNextTaskPauseMs = 1500;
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
    // The tracker's task text is smaller than its title, so a line holds more.
    level.tutorialTrackerLineCharacters = 54;
    level.tutorialTrackerTextLines = 4;
    level.tutorialMenuTaskLines = 22;
}

// Registers one task. lessonTitle is the title of the lesson page the task practises.
_addTask(key, title, text, lessonTitle)
{
    task = spawnStruct();
    task.key = key;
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
    self.tutorialSaveCount = 0;
    self.tutorialStuckSaveNumber = undefined;
    self.tutorialStuckLoads = 0;
    self.tutorialTakeoffTime = undefined;
    self.tutorialTakeoffZ = undefined;
    self.tutorialTakeoffFPS = undefined;
    self.tutorialAirPeakZ = undefined;
    self.tutorialLastSprintMs = undefined;
    self.tutorialTrackerText = "";
    self.tutorialTrackerDescription = "";
    self.tutorialCompletableFromMs = undefined;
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

// Tasks are checked while tutorial mode is on and the player's progress is loaded. The
// hooks run from many events, also for test players that fixtures create without
// events/playerConnect, which never set up the tasks.
_isActive()
{
    return isDefined(self.tutorialTasksLoaded) && self.tutorialTasksLoaded &&
           self openCJ\tutorial::isTutorialMode();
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
    return isDefined(self.tutorialTasksDone[task.key]);
}

_isCurrent(key)
{
    current = self currentTask();
    return isDefined(current) && current.key == key;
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

// Marks the current task done, stores it and tells the player; any other task stays
// as it is, since tasks are done one at a time. A skipped task is stored the same way
// but gets no "done" sound.
_complete(key, wasSkipped)
{
    if (!self _isCurrent(key))
    {
        return;
    }
    skipped = isDefined(wasSkipped) && wasSkipped;
    if (!skipped)
    {
        // Not before the task was announced: the jump or load that finished a task does
        // not also finish the next one.
        if (isDefined(self.tutorialCompletableFromMs) && getTime() < self.tutorialCompletableFromMs)
        {
            return;
        }
        // Assists play the movement for the player, so TAS runs do not count.
        if (self openCJ\tas::isTASRun())
        {
            self _hint("tas", "Tutorial tasks do not count in TAS runs. Switch the assists off to do them.");
            return;
        }
    }
    self.tutorialCompletableFromMs = getTime() + level.tutorialNextTaskPauseMs;
    task = level.tutorialTasks[level.tutorialTaskIndexByKey[key]];
    self.tutorialTasksDone[key] = true;
    self _store(key);
    if (skipped)
    {
        self iprintln("^3Task skipped: ^7" + task.title);
    }
    else
    {
        self playLocalSound("opencj_tutorial_task_done");
        self iprintln("^2Task done: ^7" + task.title);
    }
    self _refreshTracker();
    next = self currentTask();
    if (!isDefined(next))
    {
        self thread _announceAllDone();
        return;
    }
    self thread _announceNext(next);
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
    wait level.tutorialNextTaskPauseMs / 1000;
    // Meanwhile the task may be done too, or every task (no current task at all).
    current = self currentTask();
    if (!self _isActive() || !isDefined(current) || current != task)
    {
        return;
    }
    self playLocalSound("opencj_tutorial_task_new");
    self iprintlnbold("Next task: ^3" + task.title);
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
    // Not before the task was announced, like _complete: a jump in that moment would show
    // as the best attempt at a task the player has not started.
    if (!self _isCurrent(key) ||
        (isDefined(self.tutorialCompletableFromMs) && getTime() < self.tutorialCompletableFromMs))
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
    self _complete("save");
}

// backwardsCount is 0 for the newest save and more for earlier ones (Use + Fire).
onLoadPosition(backwardsCount, saveNumber)
{
    if (!self _isActive())
    {
        return;
    }
    self _complete("load");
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
                            "spectate a player on this route to see how they do it.");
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
    self _checkRPGJump();
}

// The FPS reported by the client (com_maxfps) changed. "333 to 250 in a jump": a jump
// that took off at 333 switches to 250 before it lands.
onFPSChanged(newFPS)
{
    if (!self _isActive() || !isDefined(self.isOnGround) || self.isOnGround)
    {
        return;
    }
    if (isDefined(self.tutorialTakeoffFPS) && self.tutorialTakeoffFPS == 333 && newFPS == 250)
    {
        self _complete("fps333to250");
    }
}

// The run became any% (checkpoints.gsc skipped a checkpoint): the checkpoint and route
// tasks no longer count in it, so a player on one is told how to get back.
onAnyPct()
{
    if (!self _isActive())
    {
        return;
    }
    task = self currentTask();
    if (!isDefined(task) || !isDefined(level.tutorialRouteTasks[task.key]))
    {
        return;
    }
    self _hint("anypct", "This run skipped a checkpoint, so it does not count for your checkpoint " +
                         "task. Load a save from before the skip to go on.");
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
        // Only the current one of these can be done.
        keys = getArrayKeys(level.tutorialStrafeEfficiency);
        for (i = 0; i < keys.size; i++)
        {
            self _noteBest(keys[i], efficiency);
            if (efficiency >= level.tutorialStrafeEfficiency[keys[i]])
            {
                self _complete(keys[i]);
            }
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
    // self.rpgAngle is the newest RPG's angle (events/rpgFired.gsc), 85 straight down.
    if (!isDefined(self.rpgAngle) || self.rpgAngle < level.tutorialRPGBounceMinAngle)
    {
        self _hint("rpgangle", "Aim straight down when you fire on a bounce: a flatter shot pushes " +
                               "you up much less.");
        return;
    }
    self _complete("rpgbounce");
    if (timing.ms <= level.tutorialRPGBounceQuickMs)
    {
        self _complete("rpgbouncequick");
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
    // An any% run skipped checkpoints, so its share of the route says little.
    if (self openCJ\anyPct::hasAnyPct())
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
    // Only the current one of these can be done.
    if (share >= 0.25)
    {
        self _complete("routequarter");
    }
    if (share >= 0.5)
    {
        self _complete("routehalf");
    }
    if (share >= 0.75)
    {
        self _complete("routethreequarters");
    }
}

onRunFinished()
{
    if (!self _isActive() || self openCJ\anyPct::hasAnyPct())
    {
        return;
    }
    self _complete("finish");
}

// ---- Tracker and menu ---------------------------------------------------------------

// The task tracker's heading (task number and title), or undefined to show the
// checkpoint records: tutorial mode off, progress not loaded, or every task done.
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
    return "^5Task " + taskNumber + " of " + level.tutorialTasks.size + "\n^7" + task.title;
}

// What to do for the tracker's task, wrapped, and the best attempt so far for
// measured tasks; "" without a tracker.
trackerDescription()
{
    if (!isDefined(self trackerText()))
    {
        return "";
    }
    task = self currentTask();
    text = "";
    lines = openCJ\menus\commands::wrapText(task.text, level.tutorialTrackerLineCharacters);
    for (i = 0; i < lines.size && i < level.tutorialTrackerTextLines; i++)
    {
        if (i > 0)
        {
            text += "\n";
        }
        text += lines[i];
    }
    if (isDefined(self.tutorialTaskBest[task.key]))
    {
        text += "\n^3Best so far: " + self.tutorialTaskBest[task.key];
    }
    return text;
}

// Sends the tracker when it changed; an empty heading hides it and shows the
// checkpoint records again.
_refreshTracker()
{
    text = self trackerText();
    if (!isDefined(text))
    {
        text = "";
    }
    description = self trackerDescription();
    if (text == self.tutorialTrackerText && description == self.tutorialTrackerDescription)
    {
        return;
    }
    self.tutorialTrackerText = text;
    self.tutorialTrackerDescription = description;
    self setClientCvars(
        "opencj_task_tracker", text,
        "opencj_task_tracker_text", description);
}

// Sends the tutorial menu its task list: the current task, its lesson, how many are
// done and one line per task with its state for the marker in front of it (0 to do,
// 1 done, 2 current): done ones green, the current one white.
publishMenu()
{
    task = self currentTask();
    title = "Every task done!";
    text = "Well played. Switch tutorial mode off when you no longer want its helpers.";
    lessonTitle = "";
    if (isDefined(task))
    {
        title = task.title;
        text = task.text;
        lessonTitle = task.lessonTitle;
    }
    self setClientCvars(
        "opencj_task_title", title,
        "opencj_task_text", text,
        "opencj_task_lesson", lessonTitle,
        "opencj_task_count", self doneCount() + " of " + level.tutorialTasks.size + " done",
        "opencj_task_open", int(isDefined(task)),
        "opencj_task_any_done", int(self doneCount() > 0));
    for (i = 0; i < level.tutorialMenuTaskLines; i++)
    {
        line = "";
        state = 0;
        if (i < level.tutorialTasks.size)
        {
            listed = level.tutorialTasks[i];
            line = listed.title;
            if (self isTaskDone(listed))
            {
                line = "^2" + listed.title;
                state = 1;
            }
            else if (isDefined(task) && listed == task)
            {
                line = "^7" + listed.title;
                state = 2;
            }
        }
        else
        {
            state = -1;
        }
        self setClientCvars(
            "opencj_task_line" + i, line,
            "opencj_task_state" + i, state);
    }
}

// Tutorial menu: "skip" and "lesson" (the lesson page it practises) for the current
// task, "reset" (Reset tasks, after its confirmation) for every task.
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
    self.tutorialCompletableFromMs = undefined;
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
