// FPS settings: a player with !hax or !standard off must not have the run change to
// that mode (R14: an easier FPS mode must not count in the stricter category).
// With a save the run loads back; without one the run restarts; only while the saves
// are still being read does the mode apply. Findings arrive through
// openCJ\fps::onFastFrames, the script entry of the engine's fast-frame callback.
// That callback runs between server frames, so the load or restart must be queued
// for the next frame (eventHandler::whileAlive) and not happen at once (R15).
// Processing the queued load is covered by the run restart decision in
// beta-hardening.gsc; this fixture checks what the detection itself decides.
// The test client has no account and writes no SQL.
main()
{
    if(getCvarInt("opencj_isolated_demo_test") != 1)
    {
        return;
    }
    level.settingsPreventChecks = 0;
    level.settingsPreventFailures = 0;
    // The emptied StartGameType callback skips these initializers, so run the ones used here.
    openCJ\settings::onInit();
    openCJ\commands_base::onInit();
    openCJ\savePosition::onInit();
    openCJ\fps::onInit();
    openCJ\huds\infiniteHuds::onInit();
    openCJ\huds\hudFps::onInit();
    wait 1;

    player = addTestClient();
    check(isDefined(player), "isolated client is available");
    if(isDefined(player))
    {
        wait 0.2;
        player prepareClient();
        player checkHaxWithoutSaves();
        player checkStandardWithoutSaves();
        player checkHaxAllowed();
        player checkHaxWhileSavesLoad();
    }
    printf("FPS SETTINGS PREVENT COMPLETE failures=" + level.settingsPreventFailures +
           " checks=" + level.settingsPreventChecks + "\n");
}

// A real client is needed for its native save history; the run and account are synthetic.
prepareClient()
{
    self.sessionTeam = "allies";
    self.sessionState = "playing";
    self.pers["team"] = "allies";
    self.cheating = false;
    self.playingDemo = false;
    self.login_playerID = 1;
    self openCJ\settings::onPlayerConnect();
    self.settingsLoaded = true;
    // Set the player back to 125 FPS updates the FPS overlay, which needs its HUD.
    self.hud = [];
    self.isFirstSpawn = false;
    self openCJ\huds\hudFps::onPlayerConnect();
    self.playerRuns_runID = 1;
    self.runInstanceNumber = 1;
    self.playerRuns_runPaused = false;
    self.playerRuns_runFinished = false;
    self openCJ\savePosition::resetBackwardsCount();
}

// Start a fresh 125 run with the given FPS settings and nothing queued.
startRun(allowMix, allowHax)
{
    self.FPSMode = "125";
    self.FPS = 125;
    self.allowMix = allowMix;
    self.allowHax = allowHax;
    self.historySaves = undefined;
    self.eventQueue = [];
}

checkHaxWithoutSaves()
{
    self startRun(true, false);
    check(self openCJ\savePosition::canLoadError(0) == level.loadError_empty,
          "the test client has no saves");

    // The player really runs at hax FPS when the finding arrives.
    self.FPS = 1000;
    self openCJ\fps::onFastFrames("hax", true);
    check(self.FPSMode == "125", "hax off without saves keeps the run out of hax");
    check(isDefined(self.eventQueue["load"]),
          "hax off without saves queues the load that restarts the run");
    check(self.playerRuns_runID == 1, "the restart waits for the next server frame");
    check(self.FPS == 125, "the player's FPS is set back to 125");
}

checkStandardWithoutSaves()
{
    self startRun(false, false);
    self openCJ\fps::onFastFrames("mix", false);
    check(self.FPSMode == "125", "standard off without saves keeps the run at 125");
    check(isDefined(self.eventQueue["load"]),
          "standard off without saves queues the load that restarts the run");
}

checkHaxAllowed()
{
    self startRun(true, true);
    self openCJ\fps::onFastFrames("hax", true);
    check(self.FPSMode == "hax", "hax on lets the run become hax");
    check(!isDefined(self.eventQueue["load"]), "hax on neither loads nor restarts");
}

// While the first page of saves is read, there may be saves the run would lose.
checkHaxWhileSavesLoad()
{
    self startRun(true, false);
    // The fields historySave::_isHistoryCurrent compares, as an initial read sets them.
    if(!isDefined(level.checkpointLayoutEpoch))
    {
        level.checkpointLayoutEpoch = 0;
    }
    if(!isDefined(openCJ\mapID::getMapID()))
    {
        level.mapid_mapID = 1;
    }
    historyInfo = self savePosition_historyInfo();
    self.historySaves = spawnStruct();
    self.historySaves.id = 1;
    self.historySaves.initial = true;
    self.historySaves.instance = 1;
    self.historySaves.owner = self openCJ\login::getPlayerID();
    self.historySaves.map = openCJ\mapID::getMapID();
    self.historySaves.layout = level.checkpointLayoutEpoch;
    self.historySaves.generation = historyInfo[2];
    check(self openCJ\historySave::isLoadingInitial(), "the saves are still being read");

    self openCJ\fps::onFastFrames("hax", true);
    check(self.FPSMode == "hax", "while saves load, the hax finding applies to the run");
    check(!isDefined(self.eventQueue["load"]), "while saves load, the run is not restarted");
    self.historySaves = undefined;
}

check(passed, description)
{
    level.settingsPreventChecks++;
    if(!isDefined(passed) || !passed)
    {
        level.settingsPreventFailures++;
    }
    printf("FPS SETTINGS PREVENT " + description + ": " + passed + "\n");
}
