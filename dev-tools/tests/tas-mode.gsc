// TAS mode: one TAS category marked by !tas (alias !hardtas) or, for every run the player
// starts, restores or loads, by !tas auto. Checks that a mark can never be removed by command
// (R14: a tool-assisted run must not become a normal one), how loads, new runs, restores and
// spectating treat the mark with auto on and off, and that repeated launcher commands stay silent.
// Commands go through the chat command registry (openCJ\commands_base::onPlayerCommand) from a
// level thread, not the engine's client command path; the TAS handlers only change script
// state, so the command context (R15) does not matter here. Test clients have no account:
// settings stay in memory and nothing here writes SQL.
main()
{
    if(getCvarInt("opencj_isolated_demo_test") != 1)
    {
        return;
    }
    level.tasChecks = 0;
    level.tasFailures = 0;
    // The emptied StartGameType callback skips these initializers, so run the ones used here.
    openCJ\settings::onInit();
    openCJ\commands_base::onInit();
    openCJ\savePosition::onInit();
    openCJ\tas::onInit();
    // tas.gsc marks every run while an assist is on, so it reads the assist names.
    openCJ\assists::onInit();
    // Keep the stored setting in memory: the isolated runner has no gameplay database.
    level.settings[level.tasAutoSettingName].sessionOnly = true;
    wait 1;

    checkRegistration();
    checkSaveFlag();

    player = addTestClient();
    check(isDefined(player), "isolated client is available");
    if(isDefined(player))
    {
        wait 0.2;
        player prepareClient();
        player checkMarkCommand();
        player checkAutoOnNewRuns();
        player checkAutoOnLoads();
        player checkAutoOff();
        player checkAutoWhileSpectating();
        player checkStoredAutoAtLogin();
    }
    printf("TAS MODE COMPLETE failures=" + level.tasFailures + " checks=" + level.tasChecks + "\n");
}

checkRegistration()
{
    tasCommand = level.commands["tas"];
    check(isDefined(tasCommand) && isDefined(tasCommand.func), "!tas is a registered command");
    alias = level.commands["hardtas"];
    check(isDefined(alias) && isDefined(alias.cmd) && alias.cmd == tasCommand,
          "!hardtas is an alias of !tas");
    check(isDefined(level.settings[level.tasAutoSettingName]) &&
              level.settings[level.tasAutoSettingName].type == "bool" &&
              !level.settings[level.tasAutoSettingName].defaultVal,
          "TAS auto is a stored bool setting that starts off");
}

checkSaveFlag()
{
    check(level.saveFlags[level.saveFlagName_tas] == 256, "TAS keeps save flag 256");
    save = spawnStruct();
    save.flags = 512 | 128 | 64 | 32 | 1;
    check(!openCJ\savePosition::getUsedTAS(save), "other flags do not read as TAS");
    save.flags |= 256;
    check(openCJ\savePosition::getUsedTAS(save), "TAS flag is read from a save");
}

// A real client is needed for chat replies; the run state and account are synthetic.
prepareClient()
{
    self.sessionTeam = "allies";
    self.sessionState = "playing";
    self.pers["team"] = "allies";
    self.cheating = false;
    self.playingDemo = false;
    self.login_playerID = 1;
    self openCJ\settings::onPlayerConnect();
    self openCJ\assists::onPlayerConnect();
    self.settingsLoaded = true;
    self startRun(1);
}

startRun(runID)
{
    self.playerRuns_runID = runID;
    self.runInstanceNumber = 1;
    self.playerRuns_runPaused = false;
    self.playerRuns_runFinished = false;
    self openCJ\tas::onRunCreated();
}

// Type a chat command the way the chat handler passes it to the registry.
typeCommand(text)
{
    words = strTok(text, " ");
    chatArguments = [];
    chatArguments[0] = "say";
    for(i = 0; i < words.size; i++)
    {
        chatArguments[chatArguments.size] = words[i];
    }
    self openCJ\commands_base::onPlayerCommand(chatArguments);
}

// Load the way events\loadPosition applies the save's flags.
loadSave(isTASSave)
{
    save = spawnStruct();
    save.flags = 0;
    if(isTASSave)
    {
        save.flags = level.saveFlags[level.saveFlagName_tas];
    }
    self openCJ\tas::setTASRun(self openCJ\tas::isTASAfterLoad(openCJ\savePosition::getUsedTAS(save)));
}

checkMarkCommand()
{
    check(!self openCJ\tas::isTASRun(), "a new run starts without TAS");
    self typeCommand("!tas");
    check(self openCJ\tas::isTASRun(), "!tas marks the current run");
    self typeCommand("!tas off");
    check(self openCJ\tas::isTASRun(), "!tas off cannot remove the mark");
    self typeCommand("!tas 0");
    check(self openCJ\tas::isTASRun(), "a false bool cannot remove the mark either");

    self startRun(2);
    self typeCommand("!hardtas");
    check(self openCJ\tas::isTASRun(), "!hardtas marks the run like !tas");
    self startRun(3);
    self typeCommand("!HardTAS on");
    check(self openCJ\tas::isTASRun(), "the alias with on marks the run");
    self typeCommand("!tas bogus");
    check(self openCJ\tas::isTASRun(), "an unknown option changes nothing");

    // Without auto the mark lives in the run and its saves, as before the merge.
    self loadSave(false);
    check(!self openCJ\tas::isTASRun(), "without auto, loading a save from before the mark removes it");
    self loadSave(true);
    check(self openCJ\tas::isTASRun(), "loading a marked save restores the mark");

    self startRun(4);
    self.playerRuns_runPaused = true;
    self typeCommand("!tas");
    check(!self openCJ\tas::isTASRun(), "!tas leaves a paused run alone (the resuming load decides)");
    self.playerRuns_runPaused = false;
    self.sessionState = "spectator";
    self typeCommand("!tas");
    check(!self openCJ\tas::isTASRun(), "!tas from spectator leaves the run alone");
    self.sessionState = "playing";
}

checkAutoOnNewRuns()
{
    self startRun(10);
    check(!self openCJ\tas::isAutoTASOn(), "auto starts off");
    self typeCommand("!tas auto");
    check(self openCJ\tas::isAutoTASOn(), "!tas auto turns auto on");
    check(self openCJ\tas::isTASRun(), "!tas auto marks the current run too");
    self startRun(11);
    check(self openCJ\tas::isTASRun(), "with auto on a new run starts as TAS");
    self typeCommand("!hardtas auto");
    check(self openCJ\tas::isAutoTASOn() && self openCJ\tas::isTASRun(),
          "repeating auto through the alias keeps everything on");
}

checkAutoOnLoads()
{
    self startRun(20);
    self loadSave(false);
    check(self openCJ\tas::isTASRun(), "with auto on, loading an unmarked save keeps the run TAS");

    // A restored run whose save could not be loaded gets no flags from a load.
    self.tasRun = false;
    self openCJ\tas::onRunRestored();
    check(self openCJ\tas::isTASRun(), "with auto on, a restored run is TAS even when its load failed");
}

checkAutoOff()
{
    self typeCommand("!tas off");
    check(!self openCJ\tas::isAutoTASOn(), "!tas off turns auto off");
    check(self openCJ\tas::isTASRun(), "!tas off keeps the current run's mark");
    self startRun(30);
    check(!self openCJ\tas::isTASRun(), "after auto off a new run starts without TAS");
    self loadSave(false);
    check(!self openCJ\tas::isTASRun(), "after auto off, loads follow the save again");
    self openCJ\tas::onRunRestored();
    check(!self openCJ\tas::isTASRun(), "after auto off, a restore does not mark the run");
    self typeCommand("!hardtas off");
    check(!self openCJ\tas::isAutoTASOn() && !self openCJ\tas::isTASRun(),
          "a repeated off changes nothing");
}

// A spectator can return to the run without loading, so auto marks the run right away.
checkAutoWhileSpectating()
{
    self startRun(40);
    self.sessionState = "spectator";
    self typeCommand("!tas auto");
    check(self openCJ\tas::isTASRun(), "auto turned on from spectator marks the run");
    self.sessionState = "playing";
    self typeCommand("!tas off");

    // A finished run's category is already stored; turning auto on must not relabel it.
    self startRun(41);
    self.playerRuns_runFinished = true;
    self typeCommand("!tas auto");
    check(self openCJ\tas::isAutoTASOn() && !self openCJ\tas::isTASRun(),
          "auto never marks a finished run");
    self.playerRuns_runFinished = false;
    self typeCommand("!tas off");
}

// The settings loader applies a stored auto before any run exists, then the first run is TAS.
checkStoredAutoAtLogin()
{
    self.playerRuns_runID = undefined;
    self.runInstanceNumber = undefined;
    self.tasRun = false;
    self.settingValues[level.tasAutoSettingName] = true;
    self openCJ\settings::applySettingValues();
    check(!self openCJ\tas::isTASRun(), "applying the stored setting without a run marks nothing");
    self startRun(50);
    check(self openCJ\tas::isTASRun(), "the first run after login with stored auto is TAS");
}

check(value, name)
{
    level.tasChecks++;
    if(!value)
    {
        level.tasFailures++;
        printf("TAS FAIL " + name + "\n");
    }
    else
    {
        printf("TAS PASS " + name + "\n");
    }
}
