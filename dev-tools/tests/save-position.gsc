// Exercise script save publication using real native history. The private fixture
// copy observes persistence and demo calls so these checks never write player data.
main()
{
    if (getCvarInt("opencj_isolated_demo_test") != 1)
    {
        return;
    }
    level.savePositionChecks = 0;
    level.savePositionFailures = 0;
    level.savePositionClassicFPS = 2;
    level.weapons_rpgs = [];
    openCJ\statistics::onInit();
    openCJ\savePosition::onInit();
    wait 1;

    player = addTestClient();
    wait 0.2;
    check(isDefined(player), "synthetic player created");
    if (isDefined(player))
    {
        player.sessionTeam = "allies";
        player.sessionState = "playing";
        player.pers["team"] = "allies";
        player spawn((0, 0, 700), (0, 0, 0));
        player freezeControls(true);
        player verifyRejectedSave();
        player verifySuccessfulSave();
        player verifyUnscoredSave(false);
        player verifyUnscoredSave(true);
        player verifyPlatformSaves();
        player verifySaveAfterScriptMove();
    }
    printf("SAVE POSITION COMPLETE failures=" + level.savePositionFailures
        + " checks=" + level.savePositionChecks + "\n");
}

// A save on a moving platform is only loaded relative to that same platform: not
// to whatever later occupies its entity slot, and not at all when it is gone.
verifyPlatformSaves()
{
    self seedPosition();
    platformName = "fixture_save_platform";
    platform = spawn("script_origin", (300, 400, 500));
    platform.targetName = platformName;
    platformSaveNumber = 8;
    groundSaveNumber = 9;
    inserted = self savePosition_save((1, 2, 3), (0, 0, 0), platform getEntityNumber(),
        0, 0, 1, level.savePositionClassicFPS, 0, platformSaveNumber);
    check(isDefined(inserted) && inserted == 0, "a save on a platform is accepted");
    self openCJ\savePosition::rememberPlatform(platformSaveNumber, platformName, 0);

    found = self openCJ\savePosition::platformForSave(platformSaveNumber, platform);
    check(!found.isMissing && isDefined(found.entity) && found.entity == platform,
        "the platform in the saved slot is used while it is still that platform");
    found = self openCJ\savePosition::platformForSave(groundSaveNumber, undefined);
    check(!found.isMissing && !isDefined(found.entity), "a save on ordinary ground has no platform");

    intruder = spawn("script_origin", (9000, 9000, 9000));
    intruder.targetName = "fixture_other_entity";
    found = self openCJ\savePosition::platformForSave(platformSaveNumber, intruder);
    check(!found.isMissing && isDefined(found.entity) && found.entity == platform,
        "another entity in the saved slot is ignored and the platform is found by name");

    platform delete();
    found = self openCJ\savePosition::platformForSave(platformSaveNumber, intruder);
    check(found.isMissing && !isDefined(found.entity),
        "a save whose platform was deleted is reported as not loadable");

    replacement = spawn("script_origin", (700, 800, 900));
    replacement.targetName = platformName;
    found = self openCJ\savePosition::platformForSave(platformSaveNumber, intruder);
    check(!found.isMissing && isDefined(found.entity) && found.entity == replacement,
        "a platform spawned again under the same name is used");

    // Clearing native history starts a new generation: remembered platforms of the
    // earlier saves must not be applied to new saves with the same numbers.
    self savePosition_initClient();
    found = self openCJ\savePosition::platformForSave(platformSaveNumber, undefined);
    check(!found.isMissing && !isDefined(found.entity),
        "platforms remembered before the history was cleared are forgotten");
    intruder delete();
    replacement delete();
}

// A script that moves a player does not update the engine's on-ground state until
// the player's next movement step. A save requested in that moment must be judged
// by where the player is now: refused in the air, as from a map teleporter.
verifySaveAfterScriptMove()
{
    spawnpoints = getEntArray("mp_dm_spawn", "classname");
    check(spawnpoints.size > 0, "map provides a spawn to stand on");
    if (spawnpoints.size == 0)
    {
        return;
    }
    self freezeControls(false);
    spawnHeightUnits = 32;
    self setOrigin(spawnpoints[0].origin + (0, 0, spawnHeightUnits));
    check(self waitUntilOnGround(), "the player comes to stand on the floor");
    check(self openCJ\savePosition::canSaveError() == level.saveError_none,
        "a player standing on the ground may save");

    floorOrigin = self getOrigin();
    teleportHeightUnits = 300;
    self setOrigin(floorOrigin + (0, 0, teleportHeightUnits));
    check(self isOnGround(), "right after a script move the engine still reports the old ground state");
    check(self openCJ\savePosition::canSaveError() == level.saveError_airborne,
        "a save requested right after a script moved the player into the air is refused");

    self setOrigin(floorOrigin);
    check(self openCJ\savePosition::canSaveError() == level.saveError_none,
        "a save right after a script moved the player onto the ground is allowed");
    self freezeControls(true);
}

// Wait, within a bound, until the player's own movement has put them on the ground.
waitUntilOnGround()
{
    maxWaitSeconds = 5;
    pollSeconds = 0.05;
    for (waitedSeconds = 0; waitedSeconds < maxWaitSeconds; waitedSeconds += pollSeconds)
    {
        if (self isOnGround())
        {
            return true;
        }
        wait pollSeconds;
    }
    return false;
}

check(passed, description)
{
    level.savePositionChecks++;
    if (!isDefined(passed) || !passed)
    {
        level.savePositionFailures++;
        printf("SAVE POSITION FAIL: " + description + "\n");
    }
}

seedPosition()
{
    self openCJ\statistics::onPlayerConnect();
    self openCJ\statistics::setSaveCount(7);
    self.playerRuns_runID = 1;
    self.runInstanceNumber = 1;
    self.playerRuns_runFinished = false;
    self.cpc = undefined;
    self.cheating = false;
    self.speedModeNow = false;
    self.speedModeEver = false;
    self.allowHalfBeat = false;
    self.FPSMode = "125";
    self.checkpoints_checkpoint = spawnStruct();
    self.checkpoints_checkpoint.id = 1;
    self.testPersistenceRequests = 0;
    self.testDemoMarkers = 0;
    self.testDemoSaveNumber = undefined;
    self savePosition_initClient();
    inserted = self savePosition_save((100, 200, 700), (0, 90, 0), undefined,
        0, 0, 1, level.savePositionClassicFPS, 0, 7);
    check(isDefined(inserted) && inserted == 0, "seed position accepted");
}

verifyRejectedSave()
{
    self seedPosition();
    // The native reader rejects a noninteger statistic without altering history.
    self.statistics[level.statisticsStrings_explosiveJumps] = "invalid";

    saveNumber = self openCJ\savePosition::setSavedPosition();
    wait 0.05;

    check(!isDefined(saveNumber), "rejected save returns no save number");
    check(self openCJ\statistics::getSaveCount() == 7,
        "rejected save preserves the previous counter");
    check(self.testPersistenceRequests == 0, "rejected save starts no persistence request");
    check(self.testDemoMarkers == 0, "rejected save adds no demo marker");
    self checkNativeHistory(1, 7, "rejected save");
}

verifySuccessfulSave()
{
    self seedPosition();

    saveNumber = self openCJ\savePosition::setSavedPosition();
    wait 0.05;

    check(isDefined(saveNumber) && saveNumber == 8, "accepted save returns the next number");
    check(self openCJ\statistics::getSaveCount() == 8, "accepted save advances the counter once");
    check(self.testPersistenceRequests == 1, "accepted save requests persistence once");
    check(self.testDemoMarkers == 1 && self.testDemoSaveNumber == 8,
        "accepted save records the same number in the demo");
    self checkNativeHistory(2, 8, "accepted save");
}

verifyUnscoredSave(editing)
{
    self seedPosition();
    if (editing)
    {
        self.cpc = spawnStruct();
        scenario = "editor save";
    }
    else
    {
        self.playerRuns_runFinished = true;
        scenario = "finished-run save";
    }

    saveNumber = self openCJ\savePosition::setSavedPosition();
    wait 0.05;

    check(isDefined(saveNumber) && saveNumber == -1, scenario + " keeps the unscored marker");
    check(self openCJ\statistics::getSaveCount() == 7, scenario + " does not advance the counter");
    self checkNativeHistory(2, -1, scenario);
}

checkNativeHistory(expectedCount, expectedNewestNumber, scenario)
{
    history = self savePosition_historyInfo();
    retainedCount = history[0];
    newestSaveNumber = history[4];
    check(retainedCount == expectedCount, scenario + " retains the expected number of positions");
    check(newestSaveNumber == expectedNewestNumber, scenario + " keeps the expected newest position");
}

recordPersistence(origin, angles, entityTargetName, siblingIndex, explosiveJumps,
    doubleExplosives, checkpointID, fpsMode, flags)
{
    self.testPersistenceRequests++;
}

recordDemoSave(saveNumber)
{
    self.testDemoMarkers++;
    self.testDemoSaveNumber = saveNumber;
}
