// Old school mode: checkpoint allowance storage, the temporary/marked rules of !oldschool,
// how loads, run changes and spectating end it, and the jump height a real client gets.
// The isolated GSC runner disables gameplay database callbacks; nothing here writes SQL.
main()
{
    if(getCvarInt("opencj_isolated_demo_test") != 1)
    {
        return;
    }
    level.oldSchoolChecks = 0;
    level.oldSchoolFailures = 0;
    // The emptied StartGameType callback skips these initializers, so run the ones used here.
    openCJ\savePosition::onInit();
    level.oldSchoolJumpHeight = 64;
    // OpenCJ servers play without landing slowdown; keep each measured jump independent of it.
    setCvar("jump_slowdownenable", 0);
    wait 1;

    checkDraftStorage();
    checkMigrationKeepsAllowance();
    checkNextCheckpointRule();
    checkSaveFlag();

    player = addTestClient();
    check(isDefined(player), "isolated client is available");
    if(isDefined(player))
    {
        wait 0.2;
        player prepareClient();
        player checkCommandRules();
        player checkLoads();
        player checkRunLifecycle();
        player checkJumpHeight();
    }
    printf("OLD SCHOOL COMPLETE failures=" + level.oldSchoolFailures + " checks=" +
           level.oldSchoolChecks + "\n");
}

squareArea(heightUnits)
{
    points = [];
    points[0] = (0, 0, heightUnits);
    points[1] = (100, 0, heightUnits);
    points[2] = (100, 100, heightUnits);
    points[3] = (0, 100, heightUnits);
    return points;
}

checkDraftStorage()
{
    checkpoint = openCJ\checkpointCreation::_empty();
    checkpoint.points = squareArea(0);
    check(!checkpoint.allowOldSchool, "new checkpoints do not allow old school");

    // Every older property combination must survive next to the newest field.
    for(allowOldSchool = 0; allowOldSchool <= 1; allowOldSchool++)
    {
        for(allowElevator = 0; allowElevator <= 1; allowElevator++)
        {
            for(heightIndex = 0; heightIndex <= 1; heightIndex++)
            {
                checkpoint.allowOldSchool = allowOldSchool;
                checkpoint.allowEle = allowElevator;
                checkpoint.heightAbove = heightIndex * 24;
                text = openCJ\checkpointCreation::_encode(checkpoint);
                restored = openCJ\checkpointCreation::_decode(text);
                label = "draft roundtrip os=" + allowOldSchool + " ele=" + allowElevator +
                        " height=" + checkpoint.heightAbove;
                check(isDefined(restored) && restored.allowOldSchool == allowOldSchool &&
                          restored.allowEle == allowElevator &&
                          restored.heightAbove == checkpoint.heightAbove,
                      label);
                check(isDefined(restored) &&
                          openCJ\checkpointNetwork::sameCheckpoint(checkpoint, restored),
                      label + " compares equal");
            }
        }
    }

    // Drafts written before old school existed have at most eight fields.
    legacy = openCJ\checkpointCreation::_decode("0:0:p0,0,0;100,0,0;100,100,0;0,100,0:1:1:1:-:24");
    check(isDefined(legacy) && !legacy.allowOldSchool && legacy.allowEle && legacy.heightAbove == 24,
          "older eight-field draft keeps old school off");
    check(!isDefined(openCJ\checkpointCreation::_decode(
              "0:0:p0,0,0;100,0,0;100,100,0;0,100,0:1:1:0:-:0:2")),
          "invalid old school flag is rejected");
    check(!isDefined(openCJ\checkpointCreation::_decode(
              "0:0:p0,0,0;100,0,0;100,100,0;0,100,0:1:1:0:-:0:1:1")),
          "a tenth draft field is rejected");

    other = openCJ\checkpointCreation::_decode(openCJ\checkpointCreation::_encode(checkpoint));
    other.allowOldSchool = !checkpoint.allowOldSchool;
    check(!openCJ\checkpointNetwork::sameCheckpoint(checkpoint, other),
          "shared-route comparison sees a different old school allowance");
    check(!openCJ\checkpointMigration::sameRequirements(checkpoint, other),
          "migration refuses alternative areas with a different old school allowance");
}

// An encoded draft row: a 100-unit square starting offsetX units along the route.
routeRow(offsetX, isFinish)
{
    checkpoint = openCJ\checkpointCreation::_empty();
    checkpoint.points[0] = (offsetX, 0, 0);
    checkpoint.points[1] = (offsetX + 100, 0, 0);
    checkpoint.points[2] = (offsetX + 100, 100, 0);
    checkpoint.points[3] = (offsetX, 100, 0);
    checkpoint.finish = isFinish;
    return openCJ\checkpointCreation::_encode(checkpoint);
}

// Publishing keeps the IDs that runs and saves refer to. Migration matches checkpoints
// by place and treats the old school allowance as a requirement, like height or
// elevators: turning it on keeps the checkpoint's ID. The deleted neighbour makes this
// observable, because an unmatched row there would get a new ID instead.
checkMigrationKeepsAllowance()
{
    publishedRows = [];
    publishedRows[0] = routeRow(0, false);
    publishedRows[1] = routeRow(200, false);
    publishedRows[2] = routeRow(400, false);
    publishedRows[3] = routeRow(600, true);

    allowingCheckpoint = openCJ\checkpointCreation::_decode(publishedRows[1]);
    allowingCheckpoint.allowOldSchool = true;
    editedRows = [];
    editedRows[0] = publishedRows[0];
    editedRows[1] = openCJ\checkpointCreation::_encode(allowingCheckpoint);
    editedRows[2] = publishedRows[3];
    migrationPlan = openCJ\checkpointMigration::plan(publishedRows, editedRows);

    actualMapping = "none";
    if(isDefined(migrationPlan))
    {
        actualMapping = "";
        for(i = 0; i < migrationPlan.mapping.size; i++)
        {
            actualMapping += migrationPlan.mapping[i] + " ";
        }
    }
    check(actualMapping == "0 1 3 ",
          "allowing old school keeps the checkpoint ID next to a deletion (expected 0 1 3, got " +
              actualMapping + ")");
}

// Build current -> next checkpoint graphs like the published loader does.
playerAtSection(nextAllowsOldSchool)
{
    player = spawnStruct();
    current = spawnStruct();
    current.childs = [];
    next = spawnStruct();
    next.isOldSchoolAllowed = nextAllowsOldSchool;
    current.childs[0] = next;
    player.checkpoints_checkpoint = current;
    return player;
}

checkNextCheckpointRule()
{
    player = playerAtSection(true);
    check(player openCJ\checkpoints::nextAllowsOldSchool(), "allowing next checkpoint");
    player = playerAtSection(false);
    check(!player openCJ\checkpoints::nextAllowsOldSchool(), "ordinary next checkpoint");

    player = playerAtSection(true);
    alternative = spawnStruct();
    alternative.bigBrother = player.checkpoints_checkpoint.childs[0];
    player.checkpoints_checkpoint.childs[1] = alternative;
    check(player openCJ\checkpoints::nextAllowsOldSchool(), "alternative area keeps the allowance");
    branch = spawnStruct();
    branch.isOldSchoolAllowed = false;
    player.checkpoints_checkpoint.childs[2] = branch;
    check(!player openCJ\checkpoints::nextAllowsOldSchool(),
          "a split does not lend one branch's allowance to the other");

    player.checkpoints_checkpoint.childs = [];
    check(!player openCJ\checkpoints::nextAllowsOldSchool(), "route end allows nothing");
}

checkSaveFlag()
{
    save = spawnStruct();
    save.flags = level.saveFlags[level.saveFlagName_tas];
    check(!openCJ\savePosition::getUsedOldSchool(save), "other flags do not read as old school");
    save.flags |= level.saveFlags[level.saveFlagName_oldSchool];
    check(openCJ\savePosition::getUsedOldSchool(save), "old school flag is read from a save");
    check(level.saveFlags[level.saveFlagName_oldSchool] == 1024,
          "old school uses the unused 1024 save bit");
}

// A real client is needed for chat, HUD text and jump height; the run state is synthetic.
prepareClient()
{
    self.sessionTeam = "allies";
    self.sessionState = "playing";
    self.pers["team"] = "allies";
    self.cheating = false;
    self.playingDemo = false;
    self.playerRuns_runID = 1;
    self.runInstanceNumber = 1;
    self.playerRuns_runPaused = false;
    self.playerRuns_runFinished = false;
    self openCJ\oldSchool::onPlayerConnected();
    self.checkpoints_checkpoint = playerAtSection(false).checkpoints_checkpoint;
    self spawnAtOpenSky();
}

// Choose a spawn with room above it for a 64-unit jump, then stand still on the ground.
spawnAtOpenSky()
{
    spawnpoints = getEntArray("mp_dm_spawn", "classname");
    minimumClearanceUnits = 160;
    chosen = undefined;
    for(i = 0; i < spawnpoints.size && !isDefined(chosen); i++)
    {
        start = spawnpoints[i].origin + (0, 0, 8);
        trace = bulletTrace(start, start + (0, 0, minimumClearanceUnits), false, undefined);
        if(trace["fraction"] == 1)
        {
            chosen = spawnpoints[i];
        }
    }
    check(isDefined(chosen), "stock map has a spawn with jumping room");
    if(!isDefined(chosen))
    {
        chosen = spawnpoints[0];
    }
    self.openSkySpawn = chosen;
    self spawn(chosen.origin + (0, 0, 16), chosen.angles);
    self botStop();
    self freezeControls(false);
}

setNextAllowsOldSchool(allowed)
{
    self.checkpoints_checkpoint.childs[0].isOldSchoolAllowed = allowed;
}

checkCommandRules()
{
    self setNextAllowsOldSchool(true);
    self openCJ\oldSchool::_onCommand();
    check(self openCJ\oldSchool::isTemporaryOldSchool() && !self openCJ\oldSchool::isOldSchoolRun(),
          "allowing section turns on temporary old school only");
    check(self openCJ\oldSchool::isOldSchoolActive(), "temporary old school is active");

    args = [];
    args[0] = "off";
    self openCJ\oldSchool::_onCommand(args);
    check(!self openCJ\oldSchool::isOldSchoolActive(), "temporary old school can be turned off");

    self openCJ\oldSchool::_onCommand();
    self setNextAllowsOldSchool(false);
    self openCJ\oldSchool::onCheckpointsChanged();
    check(!self openCJ\oldSchool::isOldSchoolActive(),
          "reaching a section that does not allow it ends temporary old school");

    self openCJ\oldSchool::_onCommand();
    check(self openCJ\oldSchool::isOldSchoolRun() && !self openCJ\oldSchool::isTemporaryOldSchool(),
          "ordinary section marks the run");
    self openCJ\oldSchool::_onCommand(args);
    check(self openCJ\oldSchool::isOldSchoolRun(), "the mark cannot be turned off by command");
    self setNextAllowsOldSchool(true);
    self openCJ\oldSchool::onCheckpointsChanged();
    check(self openCJ\oldSchool::isOldSchoolRun(), "an allowing section does not clear the mark");

    // Paused play is not scored, so old school there is temporary even in an ordinary section.
    self openCJ\oldSchool::onRunCreated();
    self setNextAllowsOldSchool(false);
    self.playerRuns_runPaused = true;
    self openCJ\oldSchool::_onCommand();
    check(self openCJ\oldSchool::isTemporaryOldSchool() && !self openCJ\oldSchool::isOldSchoolRun(),
          "paused run gets temporary old school");
    self.playerRuns_runPaused = false;
    self openCJ\oldSchool::onRunResumed();
    check(!self openCJ\oldSchool::isOldSchoolActive(),
          "resuming into an ordinary section ends temporary old school");

    self.sessionState = "spectator";
    self openCJ\oldSchool::_onCommand();
    check(!self openCJ\oldSchool::isOldSchoolActive(), "spectators cannot turn it on");
    self.sessionState = "playing";
}

saveWithFlags(isOldSchool)
{
    save = spawnStruct();
    save.flags = 0;
    if(isOldSchool)
    {
        save.flags = level.saveFlags[level.saveFlagName_oldSchool];
    }
    return save;
}

checkLoads()
{
    self openCJ\oldSchool::onRunCreated();
    self setNextAllowsOldSchool(false);
    self openCJ\oldSchool::_onCommand();
    check(self openCJ\oldSchool::isOldSchoolRun(), "run marked before loading");
    self openCJ\oldSchool::beginLoad();
    self openCJ\oldSchool::onLoadPosition(saveWithFlags(false));
    check(!self openCJ\oldSchool::isOldSchoolActive(), "loading an earlier save removes the mark");
    self openCJ\oldSchool::beginLoad();
    self openCJ\oldSchool::onLoadPosition(saveWithFlags(true));
    check(self openCJ\oldSchool::isOldSchoolRun(), "loading a marked save restores the mark");

    // Temporary old school stays through a load when the loaded section still allows it.
    self openCJ\oldSchool::onRunCreated();
    self setNextAllowsOldSchool(true);
    self openCJ\oldSchool::_onCommand();
    self openCJ\oldSchool::beginLoad();
    // A load can resume a paused run before it moves the checkpoint; that must not decide.
    self setNextAllowsOldSchool(false);
    self openCJ\oldSchool::onRunResumed();
    check(self openCJ\oldSchool::isTemporaryOldSchool(), "the check waits for the load to finish");
    self setNextAllowsOldSchool(true);
    self openCJ\oldSchool::onLoadPosition(saveWithFlags(false));
    check(self openCJ\oldSchool::isTemporaryOldSchool() && !self openCJ\oldSchool::isOldSchoolRun(),
          "temporary old school survives a load into an allowing section");
    self openCJ\oldSchool::beginLoad();
    self setNextAllowsOldSchool(false);
    self openCJ\oldSchool::onLoadPosition(saveWithFlags(false));
    check(!self openCJ\oldSchool::isOldSchoolActive(),
          "a load into an ordinary section ends temporary old school");
}

checkRunLifecycle()
{
    self setNextAllowsOldSchool(false);
    self openCJ\oldSchool::_onCommand();
    self openCJ\oldSchool::onRunCreated();
    check(!self openCJ\oldSchool::isOldSchoolActive(), "a new run starts without old school");

    self setNextAllowsOldSchool(true);
    self openCJ\oldSchool::_onCommand();
    self openCJ\oldSchool::onRunStopped();
    check(!self openCJ\oldSchool::isOldSchoolActive(), "stopping the run ends old school");

    self openCJ\oldSchool::_onCommand();
    self openCJ\oldSchool::onSpawnSpectator();
    check(!self openCJ\oldSchool::isTemporaryOldSchool(), "spectating ends temporary old school");

    self setNextAllowsOldSchool(false);
    self openCJ\oldSchool::_onCommand();
    self openCJ\oldSchool::onSpawnSpectator();
    check(self openCJ\oldSchool::isOldSchoolRun(), "spectating keeps the run's mark");
    self openCJ\oldSchool::onRunCreated();
}

// Jump straight up from rest and return the highest point above the take-off height.
measureJumpApex()
{
    self spawn(self.openSkySpawn.origin + (0, 0, 16), self.openSkySpawn.angles);
    self openCJ\oldSchool::onSpawnPlayer();
    self botStop();
    self freezeControls(false);
    // Land first: a jump only starts from the ground.
    settleFrameLimit = 40;
    for(i = 0; i < settleFrameLimit && !self isOnGround(); i++)
    {
        wait 0.05;
    }
    wait 0.2;
    check(self isOnGround(), "jump measurement starts on the ground");
    startHeight = self.origin[2];
    highest = startHeight;
    // Right after a spawn the engine ignores jump until every button has been released
    // (pm_flags 0x400 in Jump_Check), so a press can be lost. Release and press again.
    pressAttemptLimit = 3;
    pressFrameLimit = 10;
    for(attempt = 0; attempt < pressAttemptLimit && self isOnGround(); attempt++)
    {
        self botAction("-gostand");
        wait 0.2;
        self botAction("+gostand");
        for(i = 0; i < pressFrameLimit && self isOnGround(); i++)
        {
            wait 0.05;
        }
    }
    self botAction("-gostand");
    check(!self isOnGround(), "jump press leaves the ground");
    sampleCount = 24;
    for(i = 0; i < sampleCount; i++)
    {
        wait 0.05;
        if(self.origin[2] > highest)
        {
            highest = self.origin[2];
        }
    }
    landingSeconds = 0.5;
    wait landingSeconds;
    return highest - startHeight;
}

checkJumpHeight()
{
    normalHeight = getCvarInt("jump_height");
    self openCJ\oldSchool::onRunCreated();
    normalApex = self measureJumpApex();
    printf("OLD SCHOOL normal apex " + normalApex + " (jump_height " + normalHeight + ")\n");
    // Discrete 50 ms movement steps land within a few units of the configured height.
    toleranceUnits = 6;
    check(normalApex > normalHeight - toleranceUnits && normalApex < normalHeight + toleranceUnits,
          "normal jump reaches the server jump height");

    self setNextAllowsOldSchool(false);
    self openCJ\oldSchool::_onCommand();
    oldSchoolApex = self measureJumpApex();
    printf("OLD SCHOOL marked apex " + oldSchoolApex + "\n");
    check(oldSchoolApex > level.oldSchoolJumpHeight - toleranceUnits &&
              oldSchoolApex < level.oldSchoolJumpHeight + toleranceUnits,
          "old school jump reaches 64 units after a respawn");

    self openCJ\oldSchool::onRunCreated();
    returnedApex = self measureJumpApex();
    check(returnedApex > normalHeight - toleranceUnits && returnedApex < normalHeight + toleranceUnits,
          "a new run jumps normally again");
}

check(value, name)
{
    level.oldSchoolChecks++;
    if(!value)
    {
        level.oldSchoolFailures++;
        printf("OLD SCHOOL FAIL " + name + "\n");
    }
    else
    {
        printf("OLD SCHOOL PASS " + name + "\n");
    }
}
