// Checkpoint allowances: the run HUD's "Allowed" line for the next section (ele, old school,
// double RPG), hidden when nothing is allowed or the run is not scored; at a route split each
// allowing branch is named, and an exception used there stays pending until the next
// checkpoint decides it, through saves and loads.
// The isolated GSC runner disables gameplay database callbacks; nothing here writes SQL.
main()
{
    if(getCvarInt("opencj_isolated_demo_test") != 1)
    {
        return;
    }
    level.allowanceChecks = 0;
    level.allowanceFailures = 0;
    // The emptied StartGameType callback skips these initializers; the HUD and saves need them.
    openCJ\statistics::onInit();
    openCJ\savePosition::onInit();
    // Cheating, which a pending double RPG can cause, updates the run's progress bar.
    openCJ\huds\hudProgressBar::onInit();
    level.oldSchoolJumpHeight = 64;
    wait 1;

    checkSplitLabels();

    player = addTestClient();
    check(isDefined(player), "isolated client is available");
    if(isDefined(player))
    {
        wait 0.2;
        player prepareClient();
        player checkSectionLines();
        player checkUnscoredRunsShowNothing();
        player checkHudLine();
        player checkPendingSettlement();
        player checkPendingSaves();
        player checkUsesAtSplit();
        player checkUsesInOrdinarySection();
        player checkFinishWithPendingDoubleRPG();
    }
    printf("ALLOWANCES COMPLETE failures=" + level.allowanceFailures + " checks=" +
           level.allowanceChecks + "\n");
}

// A synthetic scored run; checkpoints are built like the published loader builds them.
prepareClient()
{
    self.sessionTeam = "allies";
    self.sessionState = "playing";
    self.pers["team"] = "allies";
    self.cheating = false;
    self.playingDemo = false;
    self.playerRuns_runID = 1;
    self.runInstanceNumber = 1;
    self.playerRuns_runStarted = true;
    self.playerRuns_runPaused = false;
    self.playerRuns_runFinished = false;
    self.startTime = getTime();
    // No login loads settings here; the HUD uses default labels and !ele stays off.
    self.settingValues = [];
    self.settingValues["allowele"] = false;
    self openCJ\statistics::onPlayerConnect();
    self openCJ\oldSchool::onPlayerConnected();
    self openCJ\huds\hudProgressBar::onPlayerConnect();
    // Finishing clears the route pointers, which a connected player always has.
    self.checkpointPointers_huds = [];
    self openCJ\splitExceptions::clear();
    self.checkpoints_checkpoint = sectionInto(checkpointAllowing(false, false, false));
}

checkpointAllowing(allowsEle, allowsOldSchool, allowsDoubleRPG)
{
    checkpoint = spawnStruct();
    checkpoint.childs = [];
    checkpoint.isEleAllowed = allowsEle;
    checkpoint.isOldSchoolAllowed = allowsOldSchool;
    checkpoint.allowDoubleRPG = allowsDoubleRPG;
    return checkpoint;
}

// The checkpoint the player last passed, whose only next checkpoint is nextCheckpoint.
sectionInto(nextCheckpoint)
{
    current = spawnStruct();
    current.childs = [];
    current.childs[0] = nextCheckpoint;
    return current;
}

// A split into an allowing branch (childs[0]) and an ordinary branch (childs[1]).
splitInto(allowingBranch)
{
    current = sectionInto(allowingBranch);
    current.childs[1] = checkpointAllowing(false, false, false);
    return current;
}

line()
{
    return self openCJ\checkpoints::allowedExceptionsLine();
}

checkSectionLines()
{
    self.checkpoints_checkpoint = sectionInto(checkpointAllowing(false, false, false));
    checkText(self line(), "", "an ordinary section shows no line");

    self.checkpoints_checkpoint = sectionInto(checkpointAllowing(true, true, true));
    checkText(self line(), "Allowed: ^1ele, OS, 2x rpg^7", "every exception, in HUD order");

    self.checkpoints_checkpoint = sectionInto(checkpointAllowing(false, true, false));
    checkText(self line(), "Allowed: ^1OS^7", "only old school");

    // The allowance belongs to the checkpoint landed on, not to the one jumped from.
    passed = sectionInto(checkpointAllowing(false, false, false));
    passed.isEleAllowed = true;
    self.checkpoints_checkpoint = passed;
    checkText(self line(), "", "the passed checkpoint's own allowance does not apply");

    // A second area of the same checkpoint shares its allowance.
    self.checkpoints_checkpoint = sectionInto(checkpointAllowing(true, false, false));
    alternative = spawnStruct();
    alternative.bigBrother = self.checkpoints_checkpoint.childs[0];
    self.checkpoints_checkpoint.childs[1] = alternative;
    checkText(self line(), "Allowed: ^1ele^7", "an alternative area keeps the allowance");

    // A split names the branch; these synthetic branches have no route names.
    self.checkpoints_checkpoint.childs[2] = checkpointAllowing(false, false, false);
    checkText(self line(), "Allowed (one branch): ^1ele^7", "a route split names the allowing branch");

    self.checkpoints_checkpoint.childs = [];
    checkText(self line(), "", "the route end allows nothing");
}

checkUnscoredRunsShowNothing()
{
    self.checkpoints_checkpoint = sectionInto(checkpointAllowing(true, true, true));

    self.playerRuns_runPaused = true;
    checkText(self line(), "", "a paused run shows nothing");
    self.playerRuns_runPaused = false;

    self.playerRuns_runFinished = true;
    checkText(self line(), "", "a finished run shows nothing");
    self.playerRuns_runFinished = false;

    self.playingDemo = true;
    checkText(self line(), "", "a demo shows nothing");
    self.playingDemo = false;

    checkText(self line(), "Allowed: ^1ele, OS, 2x rpg^7", "the scored run shows them again");
}

// The statistics poll picks up a new section without any event, and the HUD text shows
// the line only while something is allowed.
checkHudLine()
{
    self.checkpoints_checkpoint = sectionInto(checkpointAllowing(true, false, true));
    self openCJ\statistics::setHasUpdatedStatistics();
    self openCJ\statistics::whileAlive();
    check(self openCJ\statistics::haveStatisticsChanged(), "a new section marks the HUD for update");
    hudText = self openCJ\huds\hudStatistics::_getStatisticsString();
    check(isSubStr(hudText, "Allowed: ^1ele, 2x rpg^7\n"), "the HUD shows the allowed line");

    self openCJ\statistics::setHasUpdatedStatistics();
    self openCJ\statistics::whileAlive();
    check(!self openCJ\statistics::haveStatisticsChanged(),
          "an unchanged section does not resend the HUD");

    self.checkpoints_checkpoint = sectionInto(checkpointAllowing(false, false, false));
    self openCJ\statistics::whileAlive();
    check(self openCJ\statistics::haveStatisticsChanged(), "leaving the section marks the HUD");
    hudText = self openCJ\huds\hudStatistics::_getStatisticsString();
    check(!isSubStr(hudText, "Allowed"), "the HUD hides the line when nothing is allowed");
}

resetRunMarks()
{
    self openCJ\splitExceptions::clear();
    self openCJ\elevate::setUsedEle(false);
    // Cheating also pauses the run; a new run starts scored again.
    self.cheating = false;
    self.playerRuns_runPaused = false;
    self openCJ\oldSchool::onRunCreated();
}

// Reaching the allowing branch forgets a pending use; anything else applies its consequence.
checkPendingSettlement()
{
    allowingBranch = checkpointAllowing(true, true, true);
    split = splitInto(allowingBranch);
    otherBranch = split.childs[1];
    self.checkpoints_checkpoint = split;
    check(self openCJ\checkpoints::splitAllowsException("ele"), "the split allows ele on one branch");
    splitWithoutEle = splitInto(checkpointAllowing(false, true, false));
    check(!splitWithoutEle checkpointsSplitAllows("ele"),
          "a split where no branch allows ele does not allow it");

    self resetRunMarks();
    self openCJ\splitExceptions::setPending("ele");
    self openCJ\splitExceptions::settle(allowingBranch, split);
    check(!self openCJ\elevate::hasUsedEle(), "reaching the allowing branch keeps the run clean");
    check(!self openCJ\splitExceptions::isPending("ele"), "settling forgets the pending use");

    self resetRunMarks();
    self openCJ\splitExceptions::setPending("ele");
    self openCJ\splitExceptions::settle(otherBranch, split);
    check(self openCJ\elevate::hasUsedEle(), "reaching the other branch makes an ele run");

    self resetRunMarks();
    alternative = spawnStruct();
    alternative.bigBrother = allowingBranch;
    self openCJ\splitExceptions::setPending("ele");
    self openCJ\splitExceptions::settle(alternative, split);
    check(!self openCJ\elevate::hasUsedEle(), "an alternative area of the allowing branch counts");

    // Skipping past the split (any%) or touching another route's checkpoint is no branch.
    self resetRunMarks();
    self openCJ\splitExceptions::setPending("ele");
    self openCJ\splitExceptions::settle(checkpointAllowing(true, true, true), split);
    check(self openCJ\elevate::hasUsedEle(), "an allowing checkpoint that is not a branch does not count");

    self resetRunMarks();
    self openCJ\splitExceptions::setPending("rpg");
    self openCJ\splitExceptions::settle(otherBranch, split);
    check(self openCJ\cheating::isCheating(), "a pending double RPG at the other branch is cheating");

    self resetRunMarks();
    self openCJ\splitExceptions::setPending("os");
    self openCJ\splitExceptions::settle(otherBranch, split);
    check(self openCJ\oldSchool::isOldSchoolRun(), "pending old school at the other branch marks the run");

    self resetRunMarks();
    self openCJ\splitExceptions::setPending("os");
    self openCJ\splitExceptions::setPending("rpg");
    self openCJ\splitExceptions::settle(allowingBranch, split);
    check(!self openCJ\oldSchool::isOldSchoolRun() && !self openCJ\cheating::isCheating(),
          "several pending uses at the allowing branch all stay clean");
    self resetRunMarks();
}

checkpointsSplitAllows(exceptionName)
{
    player = spawnStruct();
    player.checkpoints_checkpoint = self;
    return player openCJ\checkpoints::splitAllowsException(exceptionName);
}

saveWithFlags(flags)
{
    save = spawnStruct();
    save.flags = flags;
    return save;
}

// Pending uses travel in three save bits; loading replaces them with the save's.
checkPendingSaves()
{
    self resetRunMarks();
    check(self openCJ\splitExceptions::saveFlags() == 0, "nothing pending saves no bits");
    self.checkpoints_checkpoint = splitInto(checkpointAllowing(true, true, true));
    self openCJ\splitExceptions::setPending("ele");
    self openCJ\splitExceptions::setPending("rpg");
    check(self openCJ\splitExceptions::saveFlags() == 2048 + 8192, "pending ele and rpg save bits 2048 and 8192");

    self openCJ\splitExceptions::onLoadPosition(saveWithFlags(4096 + 1024));
    check(self openCJ\splitExceptions::isPending("os") &&
              !self openCJ\splitExceptions::isPending("ele") &&
              !self openCJ\splitExceptions::isPending("rpg"),
          "a load replaces the pending uses with the save's");
    self openCJ\splitExceptions::onLoadPosition(saveWithFlags(1024));
    check(!self openCJ\splitExceptions::isPending("os"), "a save from before the use clears it");
    self resetRunMarks();
}

// The real entry points: an elevator and temporary old school at a split become pending.
checkUsesAtSplit()
{
    self resetRunMarks();
    self.checkpoints_checkpoint = splitInto(checkpointAllowing(true, true, false));
    self openCJ\elevate::_updateAllowEle();
    check(self.allowEle, "the engine lets the elevator through at the split");
    self openCJ\elevate::onElevate();
    check(self openCJ\splitExceptions::isPending("ele") && !self openCJ\elevate::hasUsedEle(),
          "an elevator at the split is pending, not an ele run");

    self openCJ\oldSchool::_onCommand();
    check(self openCJ\oldSchool::isTemporaryOldSchool() && !self openCJ\oldSchool::isOldSchoolRun(),
          "old school at the split is temporary");
    check(self openCJ\splitExceptions::isPending("os"), "temporary old school at the split is pending");

    self.checkpoints_checkpoint = splitInto(checkpointAllowing(false, false, false));
    self resetRunMarks();
    self openCJ\elevate::_updateAllowEle();
    check(!self.allowEle, "a split without an allowing branch keeps elevators blocked");
    self resetRunMarks();
}

// An allowed use is pending even with one next checkpoint: ending up anywhere else counts it.
checkUsesInOrdinarySection()
{
    self resetRunMarks();
    allowing = checkpointAllowing(true, true, true);
    section = sectionInto(allowing);
    self.checkpoints_checkpoint = section;
    self openCJ\elevate::onElevate();
    check(self openCJ\splitExceptions::isPending("ele") && !self openCJ\elevate::hasUsedEle(),
          "an allowed elevator is pending until the next checkpoint");
    self openCJ\splitExceptions::settle(allowing, section);
    check(!self openCJ\elevate::hasUsedEle(), "reaching the allowing checkpoint keeps the run clean");

    self resetRunMarks();
    self.checkpoints_checkpoint = section;
    self openCJ\splitExceptions::setPending("rpg");
    self openCJ\splitExceptions::settle(checkpointAllowing(true, true, true), section);
    check(self openCJ\cheating::isCheating(),
          "a double RPG that ends at another checkpoint than the allowing one is cheating");

    self resetRunMarks();
    self.checkpoints_checkpoint = section;
    self openCJ\oldSchool::_onCommand();
    check(self openCJ\splitExceptions::isPending("os"), "allowed temporary old school is pending");
    self openCJ\splitExceptions::settle(checkpointAllowing(false, false, false), section);
    check(self openCJ\oldSchool::isOldSchoolRun(),
          "old school that ends at another checkpoint marks the run");
    self resetRunMarks();
}

// Touching the finish with a double RPG that its checkpoint does not allow is cheating, and
// the finish is not recorded: settling comes before the finish, and cheating pauses the run.
checkFinishWithPendingDoubleRPG()
{
    self resetRunMarks();
    finish = checkpointAllowing(false, false, false);
    // An area finish has no radius timing to interpolate.
    finish.area = [];
    otherBranch = checkpointAllowing(false, false, true);
    split = sectionInto(finish);
    split.childs[1] = otherBranch;
    self.checkpoints_checkpoint = split;
    self.checkpoints_passed = [];
    self openCJ\splitExceptions::setPending("rpg");
    self openCJ\checkpoints::recordCheckpointContact(finish);
    wait 0.05;
    check(self openCJ\cheating::isCheating(), "a pending double RPG at a finish that does not allow it is cheating");
    check(!self openCJ\playerRuns::isRunFinished() &&
              !(isDefined(self.playerRuns_runFinishing) && self.playerRuns_runFinishing),
          "that finish is not recorded");
    self resetRunMarks();
}

checkSplitLabels()
{
    routeNames = [];
    routeNames[0] = "easy";
    routeNames[1] = "hard";
    checkText(openCJ\checkpoints::_splitBranchLabel(routeNames, 1), "The next hard checkpoint",
              "a branch to its own route is named");

    routeNames[2] = "hard";
    checkText(openCJ\checkpoints::_splitBranchLabel(routeNames, 1), "One of the next checkpoints",
              "two branches of one route are not named");
    checkText(openCJ\checkpoints::_splitBranchLabel(routeNames, 0), "The next easy checkpoint",
              "the other route keeps its name");

    routeNames[3] = undefined;
    checkText(openCJ\checkpoints::_splitBranchLabel(routeNames, 3), "One of the next checkpoints",
              "a shared branch has no route name");

    names = openCJ\checkpoints::allowedExceptionNames(checkpointAllowing(false, false, true));
    checkText(openCJ\checkpoints::joinExceptionNames(names), "2x rpg",
              "a branch lists only its own exceptions");
}

checkText(actual, expected, name)
{
    if(!isDefined(actual))
    {
        actual = "<undefined>";
    }
    check(actual == expected, name + " (expected '" + expected + "', got '" + actual + "')");
}

check(value, name)
{
    level.allowanceChecks++;
    if(!value)
    {
        level.allowanceFailures++;
        printf("ALLOWANCES FAIL " + name + "\n");
    }
    else
    {
        printf("ALLOWANCES PASS " + name + "\n");
    }
}
