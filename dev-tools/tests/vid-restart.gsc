// Client video restart: the engine's "vdr" handler reaches CodeCallback_VidRestart,
// which sends the Esc menu and client-dvar settings again. Observed client cvar
// writes come from hooks in the isolated script copy; no account is used.
main()
{
    level.vidRestartChecks = 0;
    level.vidRestartFailures = 0;
    openCJ\settings::onInit();
    openCJ\commands_base::onInit();
    level.spawnpoints_player = [];
    spawnpoint = spawnStruct();
    spawnpoint.origin = (0, 0, 0);
    level.spawnpoints_player[0] = spawnpoint;
    openCJ\graphics::onInit();
    openCJ\camera::onInit();
    // A setting that changes server state must not run again after a restart.
    openCJ\settings::addSettingBool("fixtureserverstate", false, "Fixture server state",
                                    ::countServerStateUpdate);
    level.serverStateUpdates = 0;
    settingNames = getArrayKeys(level.settings);
    for(i = 0; i < settingNames.size; i++)
    {
        level.settings[settingNames[i]].sessionOnly = true;
    }
    setDvar("opencj_test_vdr_count", 0);

    wait 1;
    player = addTestClient();
    wait 0.2;
    check(isDefined(player), "synthetic client connected");
    if(!isDefined(player))
    {
        finish();
        return;
    }
    player.clientCvarWrites = [];
    player openCJ\settings::onPlayerConnect();
    // The field of view setting tells the FPS wheel and the strafe trainer, which read
    // their own player state.
    player openCJ\huds\hudFpsWheel::onPlayerConnect();
    player openCJ\huds\hudStrafeTrainer::onPlayerConnect();

    player verifyNothingIsSentBeforeLogin();
    player verifyRestartSendsClientState();
    player verifyLatestValuesAreSent();
    player verifyRepeatedRestartsAreCombined();
    player notify("disconnect");
    finish();
}

// Before login there is no Esc menu or loaded setting to send; login sends them.
verifyNothingIsSentBeforeLogin()
{
    self.clientCvarWrites = [];
    sendVidRestarts(1);
    wait 0.3;
    check(self.clientCvarWrites.size == 0, "nothing is sent before settings and menu exist");
}

verifyRestartSendsClientState()
{
    self.settingsLoaded = true;
    self openCJ\menus::setScriptMainMenu("openCJ_ingame");
    self.clientCvarWrites = [];
    level.serverStateUpdates = 0;
    // Wait out the minimum interval since the restart before login.
    wait 1;
    sendVidRestarts(1);
    wait 0.3;
    check(self sentValue("g_scriptMainMenu") == "openCJ_ingame",
          "the Esc menu is sent again");
    check(self sentValue("bg_bobmax") == "0", "view bobbing off is sent again");
    check(self sentValue("cg_fov") == "80" && self sentValue("cg_fovscale") == "1.125",
          "the field of view is sent again");
    check(self sentValue("r_fullbright") == "0", "fullbright is sent again");
    check(self sentValue("cg_thirdPerson") == "0", "the camera mode is sent again");
    check(self sentValue("r_zfar") == "(not sent)",
          "an unset graphics preference still leaves the client's own value");
    check(level.serverStateUpdates == 0, "settings that change server state are not run again");
}

verifyLatestValuesAreSent()
{
    self openCJ\settings::setSetting("viewbob", "on");
    self openCJ\settings::setSetting("gfx_distance", "4000");
    self openCJ\menus::setScriptMainMenu("opencj_demo");
    self.clientCvarWrites = [];
    // Wait out the minimum interval since the previous restart.
    wait 1;
    sendVidRestarts(1);
    wait 0.3;
    check(self sentValue("bg_bobmax") == "8", "the current view bobbing value is sent");
    check(self sentValue("r_zfar") == "4000", "a chosen graphics preference is sent");
    check(self sentValue("g_scriptMainMenu") == "opencj_demo",
          "the current Esc menu (demo playback) is sent");
}

// Many restarts in a row send one batch, and at most one batch per second.
verifyRepeatedRestartsAreCombined()
{
    wait 1;
    self.clientCvarWriteCounts = [];
    sendVidRestarts(5);
    wait 0.3;
    check(self sentCount("g_scriptMainMenu") == 1,
          "five restarts in one frame send the menu once");
    sendVidRestarts(1);
    wait 0.3;
    check(self sentCount("g_scriptMainMenu") == 1,
          "a restart within a second waits for the interval");
    wait 1;
    check(self sentCount("g_scriptMainMenu") == 2,
          "the waiting restart sends once the interval has passed");
}

// The plugin hands the commands to the engine once the client is in the game,
// then sets the request back to zero.
sendVidRestarts(commandCount)
{
    setDvar("opencj_test_vdr_count", commandCount);
    maximumPolls = 200;
    for(poll = 0; poll < maximumPolls; poll++)
    {
        wait 0.05;
        if(getDvarInt("opencj_test_vdr_count") == 0)
        {
            return;
        }
    }
    check(false, "the plugin delivered the vdr commands");
}

countServerStateUpdate(value)
{
    level.serverStateUpdates++;
}

// The last value sent for a client cvar since the scenario cleared the record.
sentValue(cvarName)
{
    if(!isDefined(self.clientCvarWrites[cvarName]))
    {
        return "(not sent)";
    }
    return self.clientCvarWrites[cvarName];
}

sentCount(cvarName)
{
    if(!isDefined(self.clientCvarWriteCounts) || !isDefined(self.clientCvarWriteCounts[cvarName]))
    {
        return 0;
    }
    return self.clientCvarWriteCounts[cvarName];
}

// Record the requested client value and retain the real native side effect.
recordClientCvar(cvarName, value)
{
    self.clientCvarWrites[cvarName] = "" + value;
    if(!isDefined(self.clientCvarWriteCounts))
    {
        self.clientCvarWriteCounts = [];
    }
    if(!isDefined(self.clientCvarWriteCounts[cvarName]))
    {
        self.clientCvarWriteCounts[cvarName] = 0;
    }
    self.clientCvarWriteCounts[cvarName]++;
    self setClientCvar(cvarName, value);
}

check(passed, description)
{
    level.vidRestartChecks++;
    if(!isDefined(passed) || !passed)
    {
        level.vidRestartFailures++;
        printf("VID RESTART FAIL: " + description + "\n");
    }
}

finish()
{
    printf("VID RESTART COMPLETE failures=" + level.vidRestartFailures
           + " checks=" + level.vidRestartChecks + "\n");
}
