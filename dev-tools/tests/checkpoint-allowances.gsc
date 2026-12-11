// Checkpoint allowances on the run HUD: the "Allowed:" line names the next section's
// exceptions (ele, old school, double RPG), hides itself when there are none or the run is
// not scored, follows checkpoint changes through the statistics poll, and stays hidden at a
// route split, where the split notice names each branch instead.
// The isolated GSC runner disables gameplay database callbacks; nothing here writes SQL.
main()
{
    if(getCvarInt("opencj_isolated_demo_test") != 1)
    {
        return;
    }
    level.allowanceChecks = 0;
    level.allowanceFailures = 0;
    // The emptied StartGameType callback skips this initializer; the HUD needs its names.
    openCJ\statistics::onInit();
    wait 1;

    checkSplitLabels();

    player = addTestClient();
    check(isDefined(player), "isolated client is available");
    if(isDefined(player))
    {
        wait 0.2;
        player prepareClient();
        player checkSectionExceptions();
        player checkUnscoredRunsShowNothing();
        player checkHudLine();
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
    // No login loads settings here; an empty table makes the HUD use its default labels.
    self.settingValues = [];
    self openCJ\statistics::onPlayerConnect();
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

allowedText()
{
    return openCJ\checkpoints::joinExceptionNames(
        self openCJ\checkpoints::nextAllowedExceptionNames());
}

checkSectionExceptions()
{
    self.checkpoints_checkpoint = sectionInto(checkpointAllowing(false, false, false));
    checkText(self allowedText(), "", "an ordinary section allows nothing");

    self.checkpoints_checkpoint = sectionInto(checkpointAllowing(true, true, true));
    checkText(self allowedText(), "ele, OS, 2x rpg", "every exception, in HUD order");

    self.checkpoints_checkpoint = sectionInto(checkpointAllowing(false, true, false));
    checkText(self allowedText(), "OS", "only old school");

    // The allowance belongs to the checkpoint landed on, not to the one jumped from.
    passed = sectionInto(checkpointAllowing(false, false, false));
    passed.isEleAllowed = true;
    self.checkpoints_checkpoint = passed;
    checkText(self allowedText(), "", "the passed checkpoint's own allowance does not apply");

    // A second area of the same checkpoint shares its allowance.
    self.checkpoints_checkpoint = sectionInto(checkpointAllowing(true, false, false));
    alternative = spawnStruct();
    alternative.bigBrother = self.checkpoints_checkpoint.childs[0];
    self.checkpoints_checkpoint.childs[1] = alternative;
    checkText(self allowedText(), "ele", "an alternative area keeps the allowance");

    // A split into different checkpoints grants nothing, as the run is judged.
    self.checkpoints_checkpoint.childs[2] = checkpointAllowing(false, false, false);
    checkText(self allowedText(), "", "a route split shows no exceptions");

    self.checkpoints_checkpoint.childs = [];
    checkText(self allowedText(), "", "the route end allows nothing");
}

checkUnscoredRunsShowNothing()
{
    self.checkpoints_checkpoint = sectionInto(checkpointAllowing(true, true, true));

    self.playerRuns_runPaused = true;
    checkText(self allowedText(), "", "a paused run shows nothing");
    self.playerRuns_runPaused = false;

    self.playerRuns_runFinished = true;
    checkText(self allowedText(), "", "a finished run shows nothing");
    self.playerRuns_runFinished = false;

    self.playingDemo = true;
    checkText(self allowedText(), "", "a demo shows nothing");
    self.playingDemo = false;

    checkText(self allowedText(), "ele, OS, 2x rpg", "the scored run shows them again");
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
    check(!isSubStr(hudText, "Allowed:"), "the HUD hides the line when nothing is allowed");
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
