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
    // Route lines end before the run mode icons, whose position this defines.
    openCJ\huds\hudRunInfo::onInit();
    openCJ\settings::addSettingInt("fpshud", 0, 2, 0, "", ::changed);
    openCJ\settings::addSettingBool("speedometer", false, "", ::changed);
    openCJ\settings::addSettingBool("maxspeed", false, "", ::changed);
    openCJ\settings::addSettingBool("poshud", false, "", ::changed);
    openCJ\settings::addSettingString("specfps", 3, 8, "detailed", "", ::changed);
    openCJ\settings::addSettingInt("speclisthud", 0, 5, 4, "", ::changed);
    openCJ\settings::addSettingBool("rpgtiming", false, "", ::changed);
    openCJ\settings::addSettingBool("rpgangle", false, "", ::changed);
    openCJ\settings::addSettingBool("smallcrosshair", false, "", ::changed);
    openCJ\settings::addSettingBool("fpswheel", false, "", ::changed);
    openCJ\settings::addSettingBool("strafetrainer", false, "", ::changed);
    openCJ\settings::addSettingInt("notify_checkpoint", 0, 3, 1, "", ::changed);
    openCJ\settings::addSettingInt("notify_save", 0, 3, 1, "", ::changed);
    openCJ\settings::addSettingInt("notify_load", 0, 3, 1, "", ::changed);
    openCJ\settings::addSettingInt("notify_results", 1, 3, 1, "", ::changed);
    openCJ\settings::addSettingInt("notify_strength", 1, 3, 1, "", ::changed);
    openCJ\settings::addSettingBool("showdemos", false, "", ::changed);
    openCJ\settings::addSettingBool("jumpstats", false, "", ::changed);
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
    checkRouteChoices(player);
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
        // The visual helper row has no setting of its own; checked below.
        if (settingName == "visualhelper")
        {
            continue;
        }
        settingChoices = level.hudMenuSettings[settingName];
        for (j = 0; j < settingChoices.size; j++)
        {
            player openCJ\menus\hudSettings::handleResponse(settingName + ":" + j);
            check(("" + player.settingValues[settingName]) == settingChoices[j],
                  "choice " + settingName + ":" + j + " applied");
        }
    }
    checkVisualHelper(player);
    player openCJ\menus\hudSettings::handleResponse("fpshelper:1");
    check(!isDefined(player.settingValues["fpshelper"]), "paused helper is not exposed");
    player openCJ\menus\hudSettings::handleResponse("speclisthud:6");
    check(player.settingValues["speclisthud"] == 5, "spectator list rejects more than five");
    player openCJ\menus\hudSettings::handleResponse("notify_results:2");
    check(player.settingValues["notify_results"] == 3, "results cannot hide completion text");
    player openCJ\menus\hudSettings::handleResponse("begin");
    check(player.settingValues["notify_results"] == 3, "opening preserves current choices");
}

// The visual helper row chooses the FPS wheel or the strafe trainer, never both. The settings here
// are stubs, so this checks the row's own switching, not the helpers' (fps-wheel.gsc does).
checkVisualHelper(player)
{
    player openCJ\menus\hudSettings::handleResponse("visualhelper:1");
    check(player.settingValues["fpswheel"] && !player.settingValues["strafetrainer"],
          "visual helper 1 turns the FPS wheel on");
    player openCJ\menus\hudSettings::handleResponse("visualhelper:2");
    check(!player.settingValues["fpswheel"] && player.settingValues["strafetrainer"],
          "visual helper 2 turns the FPS wheel off and the strafe trainer on");
    player openCJ\menus\hudSettings::handleResponse("visualhelper:0");
    check(!player.settingValues["fpswheel"] && !player.settingValues["strafetrainer"],
          "visual helper 0 turns both off");
    player openCJ\menus\hudSettings::handleResponse("visualhelper:3");
    check(!player.settingValues["fpswheel"] && !player.settingValues["strafetrainer"],
          "visual helper rejects a fourth choice");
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
// Route choices replace the developer-only world labels in the statistics route line.
checkRouteChoices(player)
{
    openCJ\statistics::onInit();
    level.checkpoints_checkpoints = [];
    player.sessionState = "playing";
    player.route = undefined;
    player.anyPct = false;
    player.checkpointIconMode = level.checkpointIconsAll;
    easy = routeCheckpoint(player.origin + (100, 0, 40), 1, "easy");
    hard = routeCheckpoint(player.origin + (200, 0, 40), 2, "hard");
    opening = spawnStruct();
    opening.childs = [];
    opening.childs[0] = easy;
    opening.childs[1] = hard;
    player.checkpoints_checkpoint = opening;

    choices = player openCJ\checkpointPointers::nextRouteChoices();
    check(choiceNames(choices) == "easy,hard", "a split lists both routes");
    lines = openCJ\statistics::routeChoiceLines(choices);
    check(lines.size == 1 && visibleText(lines[0]) == "Route: Easy / Hard",
          "two short routes fit on the route line");
    player openCJ\checkpointPointers::showCheckpointPointers();
    check(player.checkpointPointers_huds.size == 2, "route choices add no HUD elements");

    player.route = "easy";
    choices = player openCJ\checkpointPointers::nextRouteChoices();
    check(choiceNames(choices) == "easy,hard",
          "a selected route still lists its own continuation among the choices");
    check(player.route == "easy" && !player.anyPct,
          "guidance does not select a route or change competitive classification");
    player.route = undefined;

    // Markers in any order list easiest first; unknown names follow, alphabetically.
    challenge = routeCheckpoint(player.origin + (300, 0, 40), 3, "Challenge");
    inter = routeCheckpoint(player.origin + (400, 0, 40), 4, "inter");
    advanced = routeCheckpoint(player.origin + (500, 0, 40), 5, "Advanced");
    beta = routeCheckpoint(player.origin + (600, 0, 40), 6, "Beta");
    opening.childs = [];
    opening.childs[0] = challenge;
    opening.childs[1] = hard;
    opening.childs[2] = beta;
    opening.childs[3] = advanced;
    opening.childs[4] = easy;
    opening.childs[5] = inter;
    choices = player openCJ\checkpointPointers::nextRouteChoices();
    check(choiceNames(choices) == "easy,inter,hard,Advanced,Beta,Challenge",
          "route choices run from easiest to hardest, then other names alphabetically");
    check(openCJ\mapRoutes::difficultyRank("ADV") == openCJ\mapRoutes::difficultyRank("advanced"),
          "a difficulty abbreviation ranks with its full name");
    opening.childs = [];
    opening.childs[0] = easy;
    opening.childs[1] = hard;

    // Several incoming branches meet at a single legacy checkpoint.
    parentA = spawnStruct();
    parentA.childs = [];
    parentA.childs[0] = hard;
    parentB = spawnStruct();
    parentB.childs = [];
    parentB.childs[0] = hard;
    level.checkpoints_checkpoints[0] = parentA;
    level.checkpoints_checkpoints[1] = parentB;
    choices = player openCJ\checkpointPointers::nextRouteChoices();
    check(choices.size == 0, "a merge checkpoint is not offered as a route choice");
    level.checkpoints_checkpoints = [];

    shared = spawnStruct();
    shared.origin = easy.origin;
    shared.routeInfo = spawnStruct();
    shared.routeInfo.name = "normal";
    shared.routeInfo.color = (0, 0.8, 1);
    opening.childs = [];
    opening.childs[0] = shared;
    check(player openCJ\checkpointPointers::nextRouteChoices().size == 0,
          "a single route ahead is not a choice");
    opening.childs[1] = easy;
    choices = player openCJ\checkpointPointers::nextRouteChoices();
    lines = openCJ\statistics::routeChoiceLines(choices);
    check(choiceNames(choices) == "normal,easy" && lines[0] == "Route: ^5Normal^7 / ^7Easy^7",
          "an authored shared-opening name uses the nearest text color of its route");

    player.anyPct = true;
    level.checkpoints_checkpoints[0] = easy;
    check(player openCJ\checkpointPointers::nextRouteChoices().size == 0,
          "any-percent finish pointers do not list route choices");
    player.anyPct = false;
    level.checkpoints_checkpoints = [];

    // Widths in normalFont pixels, read from the stock font: "Route: Easy / Inter / Hard"
    // is 125 px, and the gap before the first mode icon holds (128 - 6 - 4) / 0.75 px.
    check(openCJ\statistics::hudTextWidth("Route: Easy / Inter / Hard") == 125,
          "route text is measured with the font's own character widths");
    check(int(openCJ\statistics::routeLineWidthLimit()) == 157,
          "the route line ends just before the first run mode icon");

    // mp_futile_fixed starts with three routes; they fit on one line (151 px).
    threeWay = [];
    threeWay[0] = namedChoice("advanced", (0.67, 0.33, 1));
    threeWay[1] = namedChoice("easy", (0, 1, 0));
    threeWay[2] = namedChoice("inter", (1, 1, 0));
    lines = openCJ\statistics::routeChoiceLines(threeWay);
    check(lines.size == 1 && visibleText(lines[0]) == "Route: Advanced / Easy / Inter",
          "three short routes share one line");
    check(lines[0] == "Route: ^6Advanced^7 / ^2Easy^7 / ^3Inter^7",
          "purple, green and yellow routes use the nearest text colors");

    // 214 px: the third name wraps to a second line.
    longNames = [];
    longNames[0] = namedChoice("advanced", undefined);
    longNames[1] = namedChoice("beginner", undefined);
    longNames[2] = namedChoice("intermediate", undefined);
    lines = openCJ\statistics::routeChoiceLines(longNames);
    check(lines.size == 2 && visibleText(lines[0]) == "Route: Advanced / Beginner" &&
              visibleText(lines[1]) == "Intermediate",
          "routes that do not fit wrap within the statistics column");

    many = [];
    for (i = 0; i < 20; i++)
    {
        many[i] = namedChoice("route" + i, undefined);
    }
    lines = openCJ\statistics::routeChoiceLines(many);
    limit = openCJ\statistics::routeLineWidthLimit();
    check(lines.size == 2 && isSubStr(lines[1], " +") &&
              openCJ\statistics::hudTextWidth(visibleText(lines[0])) <= limit &&
              openCJ\statistics::hudTextWidth(visibleText(lines[1])) <= limit,
          "a large split keeps two lines, counts the names that do not fit and stays before the icons");

    // The statistics text replaces "Shared" with the choices and keeps progress when it fits.
    player.statistics = [];
    player.statistics[level.statisticsStrings_route] = "Shared";
    player.statistics[level.statisticsStrings_progress] = "0 / 5 (0'/.)";
    pair = [];
    pair[0] = namedChoice("easy", undefined);
    pair[1] = namedChoice("hard", undefined);
    player.statistics[level.statisticsStrings_routeChoices] = pair;
    check(visibleText(player openCJ\statistics::getRouteAndProgress()) ==
              "Route: Easy / Hard\nProgress: 0 / 5 (0'/.)",
          "one choice line keeps the progress line");
    player.statistics[level.statisticsStrings_routeChoices] = longNames;
    check(visibleText(player openCJ\statistics::getRouteAndProgress()) ==
              "Route: Advanced / Beginner\nIntermediate",
          "a second choice line takes the progress line's place");
    player.statistics[level.statisticsStrings_routeChoices] = [];
    check(visibleText(player openCJ\statistics::getRouteAndProgress()) ==
              "Route: Shared\nProgress: 0 / 5 (0'/.)",
          "without a choice the route line is unchanged");

    // At the map start the current checkpoint is the virtual start: no route, no id and
    // no hasChildren flag. Its first checkpoints can still split into named routes.
    mapStart = spawnStruct();
    mapStart.childs = [];
    mapStart.childs[0] = easy;
    mapStart.childs[1] = hard;
    mapStart.checkpointsFromStart = 0;
    mapStart.checkpointsTillEnd = 5;
    player.checkpoints_checkpoint = mapStart;
    player.playerRuns_runStarted = true;
    player openCJ\statistics::onCheckpointsChanged();
    startText = visibleText(player openCJ\statistics::getRouteAndProgress());
    check(startText == "Route: Easy / Hard\nProgress: 0 / 5 (0'/.)",
          "the map start lists its route choices before any checkpoint is passed (got: " + startText + ")");
    player.playerRuns_runStarted = undefined;
    player.sessionState = "spectator";
}

namedChoice(routeName, color)
{
    choice = spawnStruct();
    choice.name = routeName;
    choice.color = color;
    return choice;
}

choiceNames(choices)
{
    names = "";
    for (i = 0; i < choices.size; i++)
    {
        if (i > 0)
        {
            names += ",";
        }
        names += choices[i].name;
    }
    return names;
}

// The text a player reads: drop the two-character color codes.
visibleText(text)
{
    visible = "";
    for (i = 0; i < text.size; i++)
    {
        if (text[i] == "^" && i + 1 < text.size)
        {
            i++;
            continue;
        }
        visible += text[i];
    }
    return visible;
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
