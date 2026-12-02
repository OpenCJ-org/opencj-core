// Exercise real HUD callbacks in the engine, with no account/database access.
main()
{
    level.failures = 0;
    level.checks = 0;
    level.commands = [];
    openCJ\settings::onInit();
    openCJ\huds\infiniteHuds::onInit();
    openCJ\huds\hudFps::onInit();
    openCJ\huds\hudPosition::onInit();
    openCJ\huds\hudSpectatorList::onInit();
    settingNames = getArrayKeys(level.settings);
    for(i = 0; i < settingNames.size; i++)
    {
        level.settings[settingNames[i]].sessionOnly = true;
    }
    wait 1;
    player = addTestClient();
    wait 0.2;
    check(isDefined(player), "test client connected");
    if(!isDefined(player))
    {
        finish();
        return;
    }
    player.FPS = 250;
    player.isFirstSpawn = false;
    player.testClientDvars = [];
    player openCJ\settings::onPlayerConnect();
    player.settingsLoaded = true;
    player openCJ\huds\base::onPlayerConnect();
    player openCJ\huds\hudFps::onPlayerConnect();
    player openCJ\huds\hudSpectatorList::onPlayerConnected();
    player verifyFpsPreferences();
    player verifyFpsDelivery();
    player verifyPositionRows();
    player verifySpectatorLimits();
    finish();
}

verifyFpsPreferences()
{
    self openCJ\settings::setSettingByScript("fpshud", "0");
    check(self.hud["fps"].alpha == 0 && self.testClientDvars["cg_drawfps"] == "0",
          "Off hides both FPS overlays");
    self openCJ\settings::setSettingByScript("fpshud", "2");
    check(self.hud["fps"].alpha == 0 && self.testClientDvars["cg_drawfps"] == "1",
          "Standard enables cg_drawfps 1 only");
    self openCJ\settings::setSettingByScript("fpshud", "1");
    check(self.hud["fps"].alpha == 1 && self.testClientDvars["cg_drawfps"] == "0",
          "OpenCJ enables custom overlay only");
    check(self.hud["fps"].lastText == "250", "OpenCJ displays current FPS");
    self openCJ\settings::setSettingByScript("fpshud", "2");
    self openCJ\settings::setSettingByScript("fpshud", "0");
    check(self.hud["fps"].alpha == 0 && self.testClientDvars["cg_drawfps"] == "0",
          "Standard can switch directly to Off");
    check(openCJ\settings::parseSettingValue(level.settings["fpshud"], "0") == 0 &&
              openCJ\settings::parseSettingValue(level.settings["fpshud"], "1") == 1,
          "old saved FPS preferences retain meanings");
}

// Check the real delivery boundary; transport observation only wraps the fixture copy.
verifyFpsDelivery()
{
    viewer = addTestClient();
    wait 0.2;
    check(isDefined(viewer), "FPS spectator connected");
    if (!isDefined(viewer))
    {
        return;
    }
    viewer.FPS = 250;
    viewer.isFirstSpawn = false;
    viewer openCJ\huds\base::onPlayerConnect();
    viewer openCJ\huds\hudFps::onPlayerConnect();

    self.sessionTeam = "allies";
    self.sessionState = "playing";
    self spawn((0, 0, 700), (0, 0, 0));
    self freezeControls(true);
    viewer spawn((64, 0, 700), (0, 0, 0));
    viewer.sessionTeam = "spectator";
    viewer.sessionState = "spectator";
    viewer.spectatorClient = self getEntityNumber();
    wait 0.1;

    self.testHudCommands = [];
    viewer.testHudCommands = [];
    self openCJ\huds\hudFps::onFPSChanged(333);
    self openCJ\huds\hudFps::onFPSChanged(250);
    self openCJ\huds\hudFps::onFPSChanged(125);
    self verifyFpsSequence();
    viewer verifyFpsSequence();

    self openCJ\huds\hudFps::onFPSChanged(125);
    check(self.testHudCommands.size == 3 && viewer.testHudCommands.size == 3,
          "identical FPS does not queue duplicate reliable updates");

    viewer.testHudCommands = [];
    self.FPS = 333;
    viewer openCJ\huds\hudFps::onSpectatorClientChanged(self);
    check(viewer.testHudCommands.size == 1 && viewer.testHudCommands[0].reliable &&
          viewer.hud["fps"].lastText == "333",
          "changing spectator target refreshes FPS reliably");

    viewer.testHudCommands = [];
    viewer.FPS = 250;
    // Clearing forceSpectatorClient alone leaves ordinary following active.
    // Use the same native stop-following transition as the game's camera controls.
    viewer followPlayer(-1);
    check(viewer.spectatorClient == -1 && viewer.classname == "player",
          "viewer has actually returned to free spectating");
    viewer openCJ\huds\hudFps::onSpawnPlayer();
    check(viewer.testHudCommands.size == 1 && viewer.testHudCommands[0].reliable &&
          viewer.hud["fps"].lastText == "250",
          "spawn refreshes FPS reliably");

    viewer.testHudCommands = [];
    viewer openCJ\huds\hudFps::onFPSChanged(125);
    check(viewer.testHudCommands.size == 1 && viewer.testHudCommands[0].reliable &&
          viewer.hud["fps"].lastText == "125",
          "free spectator FPS changes are reliable");
}

verifyFpsSequence()
{
    check(self.testHudCommands.size == 3, "rapid FPS changes all reach the delivery boundary");
    if (self.testHudCommands.size != 3)
    {
        return;
    }
    expectedFPS = [];
    expectedFPS[0] = 333;
    expectedFPS[1] = 250;
    expectedFPS[2] = 125;
    prefix = "d " + self.hud["fps"].configstringIndex + " ";
    for (index = 0; index < expectedFPS.size; index++)
    {
        command = self.testHudCommands[index];
        check(command.text == prefix + expectedFPS[index] && command.reliable,
              "FPS " + expectedFPS[index] + " is sent reliably");
    }
    check(self.testHudCommands[2].time == self.testHudCommands[0].time,
          "rapid FPS updates add no script delay");
}

recordServerCommand(text, reliable)
{
    if (!isDefined(self.testHudCommands))
    {
        self.testHudCommands = [];
    }
    command = spawnStruct();
    command.text = text;
    command.reliable = reliable;
    command.time = getTime();
    self.testHudCommands[self.testHudCommands.size] = command;
    self SV_GameSendServerCommand(text, reliable);
}

verifyPositionRows()
{
    self openCJ\huds\hudPosition::_createPositionHud();
    rowNames = [];
    rowNames[0] = "x";
    rowNames[1] = "y";
    rowNames[2] = "z";
    rowNames[3] = "angle";
    for(i = 0; i < rowNames.size; i++)
    {
        hud = self.hudPos[rowNames[i]];
        check(hud.x == 80 && hud.y == 8 + 16 * i && abs(hud.fontscale - 1.4) < 0.001 &&
                  hud.font == "default",
              "compact position row " + rowNames[i]);
        check(hud.horzalign == "left" && hud.vertalign == "top" && hud.hideWhenInMenu,
              "position shares minimap anchors and menu visibility");
    }
    self openCJ\huds\hudPosition::_destroyPositionHud();
    check(!isDefined(self.hudPos), "position HUD cleans up");
}

verifySpectatorLimits()
{
    check(level.settings["speclisthud"].maxVal == 5, "spectator command capped at five");
    check(!isDefined(openCJ\settings::parseSettingValue(level.settings["speclisthud"], "6")),
          "new spectator limits above five rejected");
    for(i = 6; i <= 10; i++)
    {
        check(openCJ\settings::normalizeStoredValue("speclisthud", "" + i) == "5",
              "legacy spectator limit " + i + " becomes five");
    }
    check(openCJ\settings::normalizeStoredValue("speclisthud", "0") == "0", "legacy Off preserved");
    check(openCJ\settings::normalizeStoredValue("speclisthud", "4") == "4",
          "legacy default preserved");
    check(openCJ\settings::normalizeStoredValue("unrelated", "8") == "8",
          "unrelated stored settings preserved");
    spectators = [];
    for(i = 0; i < 10; i++)
    {
        spectator = spawnStruct();
        spectator.name = "Spec" + (i + 1);
        spectators[i] = spectator;
    }
    self.settingValues["speclisthud"] = 5;
    self openCJ\huds\hudSpectatorList::_updateSpecListHud(spectators);
    spectatorText = self.hud["speclist"].lastText;
    check(isSubStr(spectatorText, "Spec5") && !isSubStr(spectatorText, "Spec6")
          && isSubStr(spectatorText, "and 5 more"),
          "only five names rendered with remaining count");
}

recordClientCvar(name, value)
{
    self.testClientDvars[name] = "" + value;
    self setClientCvar(name, value);
}

check(passed, label)
{
    level.checks++;
    if(!passed)
    {
        level.failures++;
    }
    printf("DISPLAY SELFTEST " + label + ": " + passed + "\n");
}

finish()
{
    printf("DISPLAY SELFTEST COMPLETE failures=" + level.failures + " checks=" + level.checks +
           "\n");
}
