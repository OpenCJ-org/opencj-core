// Isolated engine fixture: no account/database writes.
main()
{
    level.failures = 0;
    level.checks = 0;
    level.commands = [];
    level.pointerCenterLookups = 0;
    openCJ\settings::onInit();
    openCJ\checkpointPointers::onInit();
    openCJ\menus\hudSettings::onInit();
    openCJ\settings::addSettingInt("fpshud", 0, 2, 0, "", ::changed);
    openCJ\settings::addSettingBool("speedometer", false, "", ::changed);
    openCJ\settings::addSettingBool("poshud", false, "", ::changed);
    openCJ\settings::addSettingString("specfps", 3, 8, "detailed", "", ::changed);
    openCJ\settings::addSettingInt("speclisthud", 0, 5, 4, "", ::changed);
    openCJ\settings::addSettingBool("rpgtiming", false, "", ::changed);
    openCJ\settings::addSettingBool("rpgangle", false, "", ::changed);
    openCJ\settings::addSettingBool("smallcrosshair", false, "", ::changed);
    openCJ\settings::addSettingInt("notify_checkpoint", 0, 3, 1, "", ::changed);
    openCJ\settings::addSettingInt("notify_save", 0, 3, 1, "", ::changed);
    openCJ\settings::addSettingInt("notify_load", 0, 3, 1, "", ::changed);
    openCJ\settings::addSettingInt("notify_results", 1, 3, 1, "", ::changed);
    openCJ\settings::addSettingInt("notify_strength", 1, 3, 1, "", ::changed);
    keys = getArrayKeys(level.settings);
    for (i = 0; i < keys.size; i++)
    {
        level.settings[keys[i]].sessionOnly = true;
    }
    wait 1;
    player = addTestClient();
    wait 0.2;
    check(isDefined(player), "test client connected");
    if (!isDefined(player))
    {
        finish();
        return;
    }
    player openCJ\settings::onPlayerConnect();
    player openCJ\checkpointPointers::onPlayerConnect();
    player.sessionState = "spectator";
    player.changeCount = 0;
    checkMenuResponses(player);
    checkCheckpointIndicators(player);
    checkPointerCapacity(player);
    checkRouteLabels(player);
    finish();
}
// Exercise the actual response listener, validation and settings callbacks.
checkMenuResponses(player)
{
    player openCJ\menus\hudSettings::handleResponse("fpshud:1");
    check(player.settingValues["fpshud"] == false, "ignore changes before settings load");
    player.settingsLoaded = true;
    // Test the real response listener, including menu-name filtering.
    player thread openCJ\menus\hudSettings::responses();
    wait 0.05;
    player notify("menuresponse", "opencj_graphics", "fpshud:1");
    wait 0.05;
    check(player.settingValues["fpshud"] == false, "ignore other menus");
    player notify("menuresponse", "OPENCJ_HUDSETTINGS", "fpshud:1");
    wait 0.05;
    check(player.settingValues["fpshud"] == 2 && player.changeCount == 1,
          "apply one click through saved setting callback");
    player openCJ\menus\hudSettings::handleResponse("fpshud:1");
    check(player.changeCount == 1, "unchanged values do not rerun callback");
    invalidResponses = [];
    invalidResponses[0] = "fpshud:3";
    invalidResponses[1] = "fpshud:-1";
    invalidResponses[2] = "fpshud:1.0";
    invalidResponses[3] = "fpshud:01";
    invalidResponses[4] = "fpshud:0:1";
    invalidResponses[5] = "fullbright:1";
    invalidResponses[6] = "fpshud";
    for (i = 0; i < invalidResponses.size; i++)
    {
        player openCJ\menus\hudSettings::handleResponse(invalidResponses[i]);
    }
    check(player.changeCount == 1 && player.settingValues["fpshud"],
          "invalid and non-whitelisted responses rejected");
    keys = getArrayKeys(level.hudMenuSettings);
    for (i = 0; i < keys.size; i++)
    {
        settingName = keys[i];
        settingChoices = level.hudMenuSettings[settingName];
        for (j = 0; j < settingChoices.size; j++)
        {
            player openCJ\menus\hudSettings::handleResponse(settingName + ":" + j);
            check(("" + player.settingValues[settingName]) == settingChoices[j],
                  "choice " + settingName + ":" + j + " applied");
        }
    }
    player openCJ\menus\hudSettings::handleResponse("fpshelper:1");
    check(!isDefined(player.settingValues["fpshelper"]), "paused helper is not exposed");
    player openCJ\menus\hudSettings::handleResponse("speclisthud:6");
    check(player.settingValues["speclisthud"] == 5, "spectator list rejects more than five");
    player openCJ\menus\hudSettings::handleResponse("notify_results:2");
    check(player.settingValues["notify_results"] == 3, "results cannot hide completion text");
    player openCJ\menus\hudSettings::handleResponse("begin");
    check(player.settingValues["notify_results"] == 3, "opening preserves current choices");
}

// Exercise real native HUDs through static, moving, hidden and legacy marker modes.
checkCheckpointIndicators(player)
{
    // Real waypoint creation and cleanup, including moving checkpoints.
    player.sessionState = "playing";
    player.playerRuns_runID = 1;
    player.runInstanceNumber = 1;
    player.playerRuns_runFinished = false;
    player.anyPct = false;
    checkpoint = spawnStruct();
    checkpoint.origin = player.origin + (100, 0, 40);
    checkpoint.endShaderColor = "blue";
    checkpoint.routeInfo = spawnStruct();
    checkpoint.routeInfo.color = (0, 0.8, 1);
    player.checkpoints_checkpoint = spawnStruct();
    player.checkpoints_checkpoint.childs = [];
    player.checkpoints_checkpoint.childs[0] = checkpoint;
    player openCJ\menus\hudSettings::handleResponse("checkpointicons:2");
    player openCJ\checkpointPointers::showCheckpointPointers();
    check(isDefined(player.checkpointPointers_huds[0]) &&
              isDefined(player.checkpointPointers_objectives[0]),
          "all markers creates world and minimap icons");
    check(player.checkpointPointers_huds[0].testOffscreen,
          "all markers uses offscreen waypoint material");
    check(player.checkpointPointers_huds[0].testShader == "opencj_checkpoint_tint_obj",
          "all markers uses the 2D material");
    player openCJ\menus\hudSettings::handleResponse("checkpointicons:1");
    check(isDefined(player.checkpointPointers_huds[0]) &&
              !isDefined(player.checkpointPointers_objectives[0]),
          "locations removes minimap but retains world icon");
    check(!player.checkpointPointers_huds[0].testOffscreen,
          "locations uses world sprite with no edge clamping");
    check(player.checkpointPointers_huds[0].testShader == "opencj_checkpoint_tint",
          "locations uses the renderable effect material");
    mover = spawn("script_model", checkpoint.origin);
    mover.targetname = "hud_settings_test_mover";
    checkpoint.platformRef = "nhud_settings_test_mover";
    player openCJ\checkpointPointers::showCheckpointPointers();
    wait 0.15;
    check(!isDefined(player.checkpointPointers_objectives[0]),
          "moving locations does not recreate minimap icon");
    check(!player.checkpointPointers_huds[0].testOffscreen,
          "moving locations stays in world-sprite mode");
    check(player.checkpointPointers_huds[0].testShader == "opencj_checkpoint_tint",
          "moving locations retains the effect material");
    previousMarkerX = player.checkpointPointers_huds[0].x;
    mover.origin = mover.origin + (100, 0, 0);
    wait 0.15;
    check(abs(player.checkpointPointers_huds[0].x - previousMarkerX - 100) < 0.01,
          "moving marker follows the platform's actual translation");
    lookupsBeforeOff = level.pointerCenterLookups;
    player openCJ\menus\hudSettings::handleResponse("checkpointicons:0");
    wait 0.15;
    check(!isDefined(player.checkpointPointers_huds[0]) &&
              !isDefined(player.checkpointPointers_objectives[0]),
          "off cancels moving updates and removes both icons");
    check(level.pointerCenterLookups == lookupsBeforeOff,
          "switching indicators off stops platform lookups before their next tick");
    player openCJ\menus\hudSettings::handleResponse("checkpointicons:2");
    wait 0.15;
    check(isDefined(player.checkpointPointers_huds[0]) &&
              isDefined(player.checkpointPointers_objectives[0]),
          "all markers restores moving icons");
    check(player.checkpointPointers_huds[0].testShader == "opencj_checkpoint_tint_obj",
          "switching back restores the 2D material");
    checkpoint.routeInfo = undefined;
    player openCJ\menus\hudSettings::handleResponse("checkpointicons:1");
    check(player.checkpointPointers_huds[0].testShader == "opencj_checkpoint_blue" &&
              !player.checkpointPointers_huds[0].testOffscreen,
          "legacy locations retains its world effect material");
    player openCJ\checkpointPointers::onRunStopped();
    check(!isDefined(player.checkpointPointers_huds[0]) &&
              !isDefined(player.checkpointPointers_objectives[0]),
          "run end cleans icons");
    player.sessionState = "spectator";
    player openCJ\checkpointPointers::showCheckpointPointers();
    check(!isDefined(player.checkpointPointers_huds[0]), "spectator does not create icons");
    mover delete();
}

changed(value)
{
    self.changeCount++;
}
check(condition, label)
{
    level.checks++;
    if (!condition)
    {
        level.failures++;
        printf("HUD SELFTEST FAIL " + label + "\n");
    }
}
finish()
{
    printf("HUD SELFTEST COMPLETE failures=" + level.failures + " checks=" + level.checks + "\n");
}

// Fixture-only observation seam forwards both forms to the real engine method.
waypoint(constantSize, offscreen)
{
    self.testOffscreen = isDefined(offscreen);
    if (isDefined(offscreen))
    {
        self setWaypoint(constantSize, offscreen);
    }
    else
    {
        self setWaypoint(constantSize);
    }
}

recordShader(material, width, height)
{
    self.testShader = material;
    self setShader(material, width, height);
}

// A large set of next checkpoints must not consume unbounded HUD slots.
checkPointerCapacity(player)
{
    player.sessionState = "playing";
    player.checkpoints_checkpoint.childs = [];
    for (i = 0; i < 20; i++)
    {
        checkpoint = spawnStruct();
        checkpoint.origin = player.origin + (100 + i * 10, 0, 40);
        checkpoint.endShaderColor = "blue";
        player.checkpoints_checkpoint.childs[i] = checkpoint;
    }
    player openCJ\menus\hudSettings::handleResponse("checkpointicons:2");
    player openCJ\checkpointPointers::showCheckpointPointers();
    check(player.checkpointPointers_huds.size == 16,
          "twenty next checkpoints use at most sixteen world markers");
    check(getArrayKeys(player.checkpointPointers_objectives).size == 16,
          "world marker capacity matches the compass slots");
    check(player.checkpoints_checkpoint.childs.size == 20,
          "marker capacity does not discard gameplay checkpoints");

    lastHud = player.checkpointPointers_huds[15];
    firstCheckpoint = player.checkpoints_checkpoint.childs[0];
    player.checkpoints_checkpoint.childs = [];
    player.checkpoints_checkpoint.childs[0] = firstCheckpoint;
    player openCJ\checkpointPointers::showCheckpointPointers();
    check(player.checkpointPointers_huds.size == 1 && !isDefined(lastHud),
          "refresh releases markers no longer needed");
    player openCJ\checkpointPointers::onRunStopped();
    check(player.checkpointPointers_huds.size == 0 &&
              getArrayKeys(player.checkpointPointers_objectives).size == 0,
          "stopping after capacity use releases all markers and objectives");
}

// Count lookup work while forwarding to the real moving-platform resolver.
recordMovingCenter(checkpoint)
{
    level.pointerCenterLookups++;
    return openCJ\checkpointMoving::center(checkpoint);
}


// Exercise route guidance without storing a checkpoint or changing run classification.
checkRouteLabels(player)
{
    level.checkpoints_checkpoints = [];
    player.sessionState = "playing";
    player.route = undefined;
    player.anyPct = false;
    player.labelCommands = [];
    player.FPS = 250;
    checkLabelLifetimes(player);
    player.checkpointIconMode = level.checkpointIconsAll;
    easy = routeCheckpoint(player.origin + (100, 0, 40), 1, "easy");
    hard = routeCheckpoint(player.origin + (200, 0, 40), 2, "hard");
    opening = spawnStruct();
    opening.childs = [];
    opening.childs[0] = easy;
    opening.childs[1] = hard;
    player.checkpoints_checkpoint = opening;
    player openCJ\checkpointPointers::showCheckpointPointers();
    check(player.labelCommands.size == 2 &&
          isSubStr(player.labelCommands[0].command, ";Easy") &&
          isSubStr(player.labelCommands[1].command, ";Hard"),
          "unselected route names both available branches");
    check(player.checkpointPointers_huds.size == 2,
          "route labels reuse world text without extra HUD allocations");
    check(isSubStr(player.labelCommands[0].command, ";0.5;75;Easy"),
          "labels use small text and a bounded lifetime");
    expectedPosition = easy.origin + (0, 0, 34);
    check(isSubStr(player.labelCommands[0].command,
                  "M t " + openCJ\checkpointCreation::_vec(expectedPosition) + ";"),
          "route label is above its checkpoint marker");

    player.route = "easy";
    player.labelCommands = [];
    player openCJ\checkpointPointers::showCheckpointPointers();
    check(player.labelCommands.size == 1 &&
          isSubStr(player.labelCommands[0].command, ";Hard"),
          "selected route labels a different successor but not its own continuation");
    check(player.route == "easy" && !player.anyPct,
          "guidance does not select a route or change competitive classification");
    check(player.checkpointPointers_huds.size == 2,
          "different-route graph successor remains visible at a split");

    // Several incoming branches meet at a single legacy checkpoint.
    parentA = spawnStruct();
    parentA.childs = [];
    parentA.childs[0] = hard;
    parentB = spawnStruct();
    parentB.childs = [];
    parentB.childs[0] = hard;
    level.checkpoints_checkpoints[0] = parentA;
    level.checkpoints_checkpoints[1] = parentB;
    player.labelCommands = [];
    player openCJ\checkpointPointers::showCheckpointPointers();
    check(player.labelCommands.size == 0, "merge checkpoint does not advertise a route choice");
    level.checkpoints_checkpoints = [];

    player.route = undefined;
    shared = spawnStruct();
    shared.origin = easy.origin;
    shared.routeInfo = spawnStruct();
    shared.routeInfo.name = "normal";
    shared.routeInfo.color = (0, 0.8, 1);
    opening.childs = [];
    opening.childs[0] = shared;
    player.labelCommands = [];
    player openCJ\checkpointPointers::showCheckpointPointers();
    check(player.labelCommands.size == 1 &&
          isSubStr(player.labelCommands[0].command, ";Normal"),
          "shared opening uses its authored name before a finish route is selected");
    shared.routeInfo.name = "invalid\ncommand";
    player.labelCommands = [];
    player openCJ\checkpointPointers::showCheckpointPointers();
    check(player.labelCommands.size == 0, "unsafe legacy names cannot enter draw commands");

    opening.childs[0] = easy;
    mover = spawn("script_model", easy.origin);
    mover.targetname = "route_label_mover";
    easy.platformRef = "nroute_label_mover";
    player.labelCommands = [];
    player openCJ\checkpointPointers::showCheckpointPointers();
    mover.origin += (80, 0, 0);
    wait 0.25;
    expectedPosition = mover.origin + (0, 0, 34);
    lastCommand = player.labelCommands[player.labelCommands.size - 1].command;
    check(isSubStr(lastCommand,
                  "M t " + openCJ\checkpointCreation::_vec(expectedPosition) + ";"),
          "route label follows a moving checkpoint");
    player openCJ\checkpointPointers::onIconSetting(level.checkpointIconsOff);
    commandsBeforeWait = player.labelCommands.size;
    wait 0.35;
    check(player.labelCommands.size == commandsBeforeWait,
          "turning markers off cancels label commands before the next refresh");
    easy.platformRef = undefined;
    mover delete();

    player openCJ\checkpointPointers::onIconSetting(level.checkpointIconsLocations);
    commandsBeforeWait = player.labelCommands.size;
    check(commandsBeforeWait > 0, "location-only markers also show route labels");
    player openCJ\checkpointPointers::onRunStopped();
    wait 0.35;
    check(player.labelCommands.size == commandsBeforeWait,
          "stopping a run cancels the label loop");

    player.anyPct = true;
    level.checkpoints_checkpoints[0] = easy;
    player.labelCommands = [];
    player openCJ\checkpointPointers::showCheckpointPointers();
    check(player.labelCommands.size == 0, "any-percent finish pointers do not show choice labels");
    player.anyPct = false;
    level.checkpoints_checkpoints = [];

    opening.childs = [];
    for (i = 0; i < 20; i++)
    {
        opening.childs[i] = routeCheckpoint(player.origin + (100 + i * 10, 0, 40),
                                          i + 1, "route" + i);
    }
    player.labelCommands = [];
    player openCJ\checkpointPointers::showCheckpointPointers();
    check(player.labelCommands.size == 8, "large splits send at most eight labels before yielding");
    wait 0.15;
    check(player.labelCommands.size == 16 && player.checkpointPointers_huds.size == 16,
          "twenty successors retain the sixteen-marker and label limit");
    if (player.labelCommands.size >= 16)
    {
        check(player.labelCommands[8].timeMs - player.labelCommands[0].timeMs >= 50,
              "large split command batches yield a server frame");
    }
    player openCJ\checkpointPointers::onSpawnSpectator();
    commandsBeforeWait = player.labelCommands.size;
    wait 0.35;
    check(player.labelCommands.size == commandsBeforeWait,
          "spectating cancels label updates without changing gameplay checkpoints");
    player.labelCommands = [];
    player openCJ\checkpointPointers::showCheckpointPointers();
    player openCJ\checkpointPointers::onPlayerKilled();
    wait 0.35;
    check(player.labelCommands.size == 8,
          "death cancels a pending second label batch");

    player.labelCommands = [];
    player.cpc = spawnStruct();
    player openCJ\checkpointPointers::showCheckpointPointers();
    check(player.labelCommands.size == 0 && player.checkpointPointers_huds.size == 0,
          "CPC mode does not run normal jumping labels");
    player.cpc = undefined;
    player.playingDemo = true;
    player openCJ\checkpointPointers::showCheckpointPointers();
    check(player.labelCommands.size == 0, "demo playback does not create route-choice labels");
    player.playingDemo = false;
    player.sessionState = "spectator";
}

routeCheckpoint(origin, checkpointId, routeName)
{
    checkpoint = spawnStruct();
    checkpoint.id = checkpointId;
    checkpoint.origin = origin;
    checkpoint.ender = routeName;
    checkpoint.endShaderColor = "blue";
    checkpoint.childs = [];
    return checkpoint;
}

// Observe and forward the real disposable text command in the isolated fixture only.
recordRouteLabel(command, reliable)
{
    if (!isDefined(self.labelCommands))
    {
        self.labelCommands = [];
    }
    entry = spawnStruct();
    entry.command = command;
    entry.timeMs = getTime();
    self.labelCommands[self.labelCommands.size] = entry;
    check(!reliable, "route label uses a disposable server command");
    self SV_GameSendServerCommand(command, reliable);
}


// The wire duration is frames, so common jumping FPS values need different counts.
checkLabelLifetimes(player)
{
    frameRates = [];
    frameRates[0] = 125;
    frameRates[1] = 250;
    frameRates[2] = 333;
    frameRates[3] = 1000;
    expectedFrames = [];
    expectedFrames[0] = 37;
    expectedFrames[1] = 75;
    expectedFrames[2] = 99;
    expectedFrames[3] = 300;
    for (i = 0; i < frameRates.size; i++)
    {
        player.FPS = frameRates[i];
        check(player openCJ\checkpointPointers::routeLabelLifetimeFrames() == expectedFrames[i],
              "world label lifetime uses frames at " + frameRates[i] + " FPS");
    }
    player.FPS = 0;
    check(player openCJ\checkpointPointers::routeLabelLifetimeFrames() == 300,
          "unlimited FPS retains a bounded label lifetime");
    player.FPS = 250;
}
