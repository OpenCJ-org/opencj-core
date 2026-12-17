#include openCJ\util;

// Player guide fixture (server-gsc/opencj/guide.gsc): reading and cleaning release
// notes, every built-in page fitting the menu, the menu's responses, the order of
// the first-spawn steps with their stored results, a new player's tutorial mode,
// lessons and tour of the screen (tutorial.gsc, tutorialtour.gsc), and the
// end-of-map vote closing the guide, which then opens again on the same page.
// Test clients have no account, so the guide's settings are made session-only
// here: changing them stores nothing. Menu responses are sent as the engine
// delivers them, as a "menuresponse" notify on the player; a test client never
// draws the menu, so this does not show that the client opens it or sends them.
main()
{
    level.guideChecks = 0;
    level.guideFailures = 0;
    openCJ\mySQL::_initConstants();
    openCJ\commands_base::onInit();
    openCJ\settings::onInit();
    openCJ\menus\commands::onInit();
    // tutorial::onInit also registers commands; the introduction's menu and setting,
    // the tutorial mode setting and the tutorial menu, whose second view is the tour,
    // are all that the first-spawn steps need from it.
    level.tutorialIntroSettingName = "tutorialintro";
    level.tutorialIntroMenu = "opencj_tutorial_intro";
    level.tutorialModeSettingName = "tutorialmode";
    level.tutorialMenu = "opencj_tutorialmenu";
    openCJ\settings::addSettingBool(level.tutorialIntroSettingName, false, "test", undefined);
    openCJ\settings::addSettingBool(level.tutorialModeSettingName, false, "test",
                                    openCJ\tutorial::_onSettingTutorialMode);
    // The helpers tutorial mode shows, with their own settings. The FPS wheel also reads
    // the allowhax setting's name (fps.gsc), which this fixture does not load.
    level.allowHaxStr = "allowhax";
    openCJ\huds\hudSpeedometer::onInit();
    openCJ\huds\hudFpsWheel::onInit();
    openCJ\huds\hudStrafeTrainer::onInit();
    openCJ\jumpStats::onInit();
    openCJ\bounceHints::onInit();
    // Starting tutorial mode sets these; nothing here is saved.
    helperSettings = strTok("speedometer fpswheel strafetrainer jumpstats bouncehints", " ");
    for (i = 0; i < helperSettings.size; i++)
    {
        level.settings[helperSettings[i]].sessionOnly = true;
    }
    openCJ\tutorialHelpers::onInit();
    openCJ\tutorialTasks::onInit();
    // Menus can only be precached before the first wait; guide::onInit precaches its own.
    precacheMenu(level.tutorialIntroMenu);
    precacheMenu(level.tutorialMenu);
    // The server's own note, as the launcher links it, read by onInit itself.
    writeTestFile("release-notes.md", startupReleaseNote());
    openCJ\guide::onInit();
    checkStartupReleaseNote();
    level.settings[level.tutorialIntroSettingName].sessionOnly = true;
    level.settings[level.tutorialModeSettingName].sessionOnly = true;
    level.settings[level.guideOverviewSettingName].sessionOnly = true;
    level.settings[level.guideReleaseSettingName].sessionOnly = true;
    level.settings[level.guideResumeSettingName].sessionOnly = true;
    wait 1;

    checkReleaseNoteReading();
    checkBuiltInPagesFit();
    player = addTestClient();
    wait 0.5;
    check(isDefined(player), "test client connected");
    if (isDefined(player))
    {
        prepareTestClient(player);
        checkMenuResponses(player);
        checkNewAccount(player);
        checkFirstSpawnSteps(player);
        checkPostponedIntroduction(player);
        checkNewPlayerGetsLessons(player);
        checkCommandsWhileBusy(player);
        checkResume(player);
    }
    printf("GUIDE COMPLETE failures=" + level.guideFailures + " checks=" + level.guideChecks + "\n");
}

prepareTestClient(player)
{
    player openCJ\settings::onPlayerConnect();
    player openCJ\guide::onPlayerConnect();
    player openCJ\guide::onPlayerConnected();
    // Tutorial mode, its tour and the helpers it shows; their other threads need a
    // playing client.
    player openCJ\tutorial::onPlayerConnect();
    player openCJ\tutorialHelpers::onPlayerConnect();
    player thread openCJ\tutorialHelpers::_menuResponses();
    player openCJ\tutorialTasks::onPlayerConnect();
    player thread openCJ\tutorial::_tutorialMenuResponses();
    player openCJ\huds\hudSpeedometer::onPlayerConnect();
    player openCJ\huds\hudFpsWheel::onPlayerConnect();
    player openCJ\huds\hudStrafeTrainer::onPlayerConnect();
    player openCJ\bounceHints::onPlayerConnect();
    // The FPS wheel reads the field of view setting (graphics.gsc), which this fixture
    // does not load; 80 is its default.
    player.settingValues["fov"] = 80;
    player.settingValues[level.allowHaxStr] = false;
    player.settingsLoaded = true;
    // A spawned client is a "player" entity, which is how the end-of-map vote finds
    // the players whose guide it closes.
    spawnpoints = getEntArray("mp_dm_spawn", "classname");
    check(spawnpoints.size > 0, "the map provides a spawn for the test client");
    if (spawnpoints.size > 0)
    {
        player spawn(spawnpoints[0].origin + (0, 0, 32), (0, 0, 0));
    }
}

writeTestFile(path, lines)
{
    fileHandle = FS_FOpen(path, "write");
    for (i = 0; i < lines.size; i++)
    {
        FS_WriteLine(fileHandle, lines[i]);
    }
    FS_FClose(fileHandle);
}

startupReleaseNote()
{
    lines = [];
    lines[lines.size] = "# Startup note";
    lines[lines.size] = "Version: test-1.0";
    lines[lines.size] = "Released: 2027-01-01";
    lines[lines.size] = "";
    lines[lines.size] = "Read when the guide starts.";
    return lines;
}

// !changes opens the "release" page set; onInit once dropped it after reading the
// note, and opening it stopped the server.
checkStartupReleaseNote()
{
    check(isDefined(level.guideRelease) && level.guideRelease.version == "test-1.0",
          "the server's release note is read at startup");
    check(isDefined(level.guidePageSets["release"]) && level.guidePageSets["release"].size == 1,
          "the startup release note keeps its pages");
}

checkReleaseNoteReading()
{
    lines = [];
    lines[lines.size] = "# Guides \"for\" everyone";
    lines[lines.size] = "Version: test-2.0";
    lines[lines.size] = "Released: 2027-01-01";
    lines[lines.size] = "";
    lines[lines.size] = "A first paragraph";
    lines[lines.size] = "that continues here; with 100% `code`.";
    lines[lines.size] = "";
    lines[lines.size] = "## Gameplay";
    lines[lines.size] = "- One short item";
    longItem = "- A long item";
    for (i = 0; i < 30; i++)
    {
        longItem += " word";
    }
    lines[lines.size] = longItem;
    // With the 8 lines above, 35 items give 43 display lines: three pages of up to 18.
    for (i = 0; i < 35; i++)
    {
        lines[lines.size] = "- Item " + i;
    }
    writeTestFile("guide-test-release.md", lines);
    release = openCJ\guide::_readReleaseNote("guide-test-release.md");
    check(isDefined(release), "a valid release note is read");
    if (!isDefined(release))
    {
        return;
    }
    check(release.version == "test-2.0", "the version comes from the Version line");
    check(release.title == "Guides 'for' everyone", "quotes in the title become apostrophes");
    pages = level.guidePageSets["release"];
    check(pages.size == 3, "a long note is split into pages of whole lines (got " + pages.size + ")");
    firstPage = pages[0].lines;
    check(firstPage[0] == "Version test-2.0, released 2027-01-01", "the note starts with its version");
    check(firstPage[2] == "A first paragraph that continues here, with 100 percent code.",
          "a paragraph is joined and cleaned for a dvar (got '" + firstPage[2] + "')");
    check(firstPage[4] == "^5Gameplay^7", "a heading is shown in cyan");
    check(firstPage[5] == "- One short item", "a list item keeps its dash");
    check(getSubStr(firstPage[6], 0, 2) == "- " && getSubStr(firstPage[7], 0, 2) == "  ",
          "a wrapped list item indents its next line");
    longestLine = 0;
    for (pageIndex = 0; pageIndex < pages.size; pageIndex++)
    {
        check(pages[pageIndex].lines.size <= level.guideLineCount, "release page " + pageIndex + " fits");
        check(pages[pageIndex].lines[0] != "", "release page " + pageIndex + " does not start blank");
        for (i = 0; i < pages[pageIndex].lines.size; i++)
        {
            longestLine = int(max(longestLine, pages[pageIndex].lines[i].size));
        }
    }
    check(longestLine <= level.guideWideLineCharacters + 4, "release lines fit the width (" + longestLine + ")");
    checkHeadingStartsPage();

    badHeader = [];
    badHeader[0] = "# Title";
    badHeader[1] = "Released: 2027-01-01";
    badHeader[2] = "Version: test-3";
    writeTestFile("guide-test-bad-header.md", badHeader);
    check(!isDefined(openCJ\guide::_readReleaseNote("guide-test-bad-header.md")),
          "a note with its header lines in the wrong order is refused");
    badVersion = [];
    badVersion[0] = "# Title";
    badVersion[1] = "Version: 1.0; drop";
    badVersion[2] = "Released: 2027-01-01";
    writeTestFile("guide-test-bad-version.md", badVersion);
    check(!isDefined(openCJ\guide::_readReleaseNote("guide-test-bad-version.md")),
          "a version that could not be stored safely is refused");
    check(!isDefined(openCJ\guide::_readReleaseNote("guide-test-missing.md")),
          "a missing note gives no release notes");
    // Later checks use the valid note as the server's current release.
    openCJ\guide::_readReleaseNote("guide-test-release.md");
    level.guideRelease = release;
}

// A heading that would end a full page starts the next one instead.
checkHeadingStartsPage()
{
    lines = [];
    lines[lines.size] = "# Headings";
    lines[lines.size] = "Version: test-2.1";
    lines[lines.size] = "Released: 2027-01-01";
    lines[lines.size] = "## First";
    // Version, blank, heading and 13 items, then a blank and the second heading as the
    // page's 18th line.
    for (i = 0; i < 13; i++)
    {
        lines[lines.size] = "- First item " + i;
    }
    lines[lines.size] = "## Second";
    lines[lines.size] = "- Second item";
    writeTestFile("guide-test-headings.md", lines);
    openCJ\guide::_readReleaseNote("guide-test-headings.md");
    pages = level.guidePageSets["release"];
    check(pages.size == 2, "the heading note has two pages (got " + pages.size + ")");
    if (pages.size != 2)
    {
        return;
    }
    firstPage = pages[0].lines;
    check(firstPage[firstPage.size - 1] == "- First item 12",
          "a page does not end with a heading (got '" + firstPage[firstPage.size - 1] + "')");
    check(pages[1].lines[0] == "^5Second^7", "the heading starts the next page");
}

checkBuiltInPagesFit()
{
    setNames = strTok("lessons overview", " ");
    for (setIndex = 0; setIndex < setNames.size; setIndex++)
    {
        pages = level.guidePageSets[setNames[setIndex]];
        check(pages.size > 0, setNames[setIndex] + " has pages");
        for (pageIndex = 0; pageIndex < pages.size; pageIndex++)
        {
            page = pages[pageIndex];
            limit = level.guideWideLineCharacters;
            if (page.visual != "")
            {
                limit = level.guideNarrowLineCharacters;
            }
            lineLimit = level.guideLineCount;
            if (page.visual != "")
            {
                lineLimit = level.guidePictureLineCount;
            }
            fits = page.lines.size <= lineLimit;
            for (i = 0; i < page.lines.size; i++)
            {
                fits = fits && page.lines[i].size <= limit;
            }
            check(fits, setNames[setIndex] + " page '" + page.title + "' fits the menu");
        }
    }
}

sendResponse(player, menu, response)
{
    player notify("menuresponse", menu, response);
    wait 0.05;
}

startPageSet(player, setName)
{
    player thread openCJ\guide::_showPageSet(setName, false);
    wait 0.05;
}

checkMenuResponses(player)
{
    startPageSet(player, "lessons");
    sendResponse(player, level.guideMenu, "next");
    check(player.guide.pageIndex == 0, "buttons before the menu opened are ignored");
    sendResponse(player, level.guideMenu, "begin");
    check(player.guide.isOpen, "begin marks the guide open");
    check(player.guide.values["step"] == "Lesson 1 of " + level.guidePageSets["lessons"].size,
          "the step shows the lesson number (got '" + player.guide.values["step"] + "')");
    check(player.guide.values["back"] == "0" && player.guide.values["skip"] == "1",
          "the first lesson offers Skip but not Back");
    malformed = strTok("next:1 Next skip_all page:3 begin2", " ");
    for (i = 0; i < malformed.size; i++)
    {
        sendResponse(player, level.guideMenu, malformed[i]);
    }
    check(player.guide.pageIndex == 0 && player.guide.isOpen, "malformed responses change nothing");
    sendResponse(player, level.guideMenu, "next");
    check(player.guide.pageIndex == 1 && player.guide.values["back"] == "1", "Next turns the page");
    sendResponse(player, level.guideMenu, "back");
    sendResponse(player, level.guideMenu, "back");
    check(player.guide.pageIndex == 0, "Back stops at the first page");
    lastPage = level.guidePageSets["lessons"].size - 1;
    for (i = 0; i < lastPage; i++)
    {
        sendResponse(player, level.guideMenu, "next");
    }
    check(player.guide.values["next"] == "Done" && player.guide.values["skip"] == "0",
          "outside tutorial mode the last lesson ends the lessons");
    sendResponse(player, level.guideMenu, "close");
    check(!player.guide.isOpen, "close ends the guide");
    sendResponse(player, level.guideMenu, "next");
    check(player.guide.pageIndex == lastPage, "buttons after closing are ignored");

    startPageSet(player, "overview");
    sendResponse(player, level.guideMenu, "begin");
    check(player.guide.pageIndex == 0 && player.guide.values["ready"] == "1",
          "reopening starts on the first page and sends ready again");
    sendResponse(player, level.guideMenu, "skip");
    check(player.guide.isOpen, "only the lessons can be skipped");
    sendResponse(player, level.guideMenu, "close");
}

checkNewAccount(player)
{
    player openCJ\guide::onNewAccount();
    check(player openCJ\settings::getSetting(level.guideOverviewSettingName),
          "a new account gets the overview");
    check(player openCJ\settings::getSetting(level.guideReleaseSettingName) == "test-2.0",
          "a new account has seen the current release");
    player.settingValues[level.guideOverviewSettingName] = false;
}

// The overview, then the release note, each stored as seen once closed.
checkFirstSpawnSteps(player)
{
    player.settingValues[level.tutorialIntroSettingName] = false;
    player.settingValues[level.guideOverviewSettingName] = true;
    player.settingValues[level.guideReleaseSettingName] = level.guideReleaseBeforeGuide;
    player.guide.stepsDone = false;
    player openCJ\guide::onSpawnPlayer();
    check(player openCJ\guide::isBusy(), "a spawn starts the pending steps");
    wait 1.1;
    check(player.guide.setName == "overview", "the overview comes first");
    // Open and close one frame apart, faster than a person: a step that only polled an
    // open flag missed the open and waited out its timeout here.
    sendResponse(player, level.guideMenu, "begin");
    sendResponse(player, level.guideMenu, "close");
    check(!player openCJ\settings::getSetting(level.guideOverviewSettingName),
          "a closed overview is not shown again");
    check(player.guide.setName == "release", "the release note follows the overview");
    sendResponse(player, level.guideMenu, "begin");
    check(player openCJ\settings::getSetting(level.guideReleaseSettingName) == level.guideReleaseBeforeGuide,
          "an open release note is not yet marked as seen");
    sendResponse(player, level.guideMenu, "close");
    check(player openCJ\settings::getSetting(level.guideReleaseSettingName) == "test-2.0",
          "a closed release note is marked as seen");
    check(!player openCJ\guide::isBusy(), "the steps end after the last one");
    player openCJ\guide::onSpawnPlayer();
    check(!player openCJ\guide::isBusy(), "a later spawn of the connection starts nothing");

    // A menu that never reports itself is skipped and stays pending.
    player.settingValues[level.guideOverviewSettingName] = true;
    player.guide.stepsDone = false;
    player openCJ\guide::onSpawnPlayer();
    wait 1 + level.guideMenuOpenTimeoutSeconds + 0.5;
    check(!player openCJ\guide::isBusy() && player openCJ\settings::getSetting(level.guideOverviewSettingName),
          "an overview that never opened is shown on a later connection");
    player.settingValues[level.guideOverviewSettingName] = false;
}

// Escape on the introduction asks again next connection; the overview waits for it.
checkPostponedIntroduction(player)
{
    player.settingValues[level.tutorialIntroSettingName] = true;
    player.settingValues[level.guideOverviewSettingName] = true;
    player.guide.setName = "";
    player.guide.stepsDone = false;
    player openCJ\guide::onSpawnPlayer();
    wait 1.1;
    sendResponse(player, level.tutorialIntroMenu, "later");
    check(!player openCJ\guide::isBusy() && player.guide.setName == "",
          "a postponed introduction also postpones the overview");
    check(player openCJ\settings::getSetting(level.tutorialIntroSettingName),
          "a postponed introduction stays pending");

    player.guide.stepsDone = false;
    player openCJ\guide::onSpawnPlayer();
    wait 1.1;
    sendResponse(player, level.tutorialIntroMenu, "familiar");
    check(!player openCJ\settings::getSetting(level.tutorialIntroSettingName),
          "an answered introduction is not asked again");
    check(player.guide.setName == "overview", "a player who knows CodJumper gets the overview next");
    sendResponse(player, level.guideMenu, "begin");
    check(player.guide.values["banner"] == "", "without the lessons the overview needs no banner");
    sendResponse(player, level.guideMenu, "close");
    check(!player openCJ\guide::isBusy(), "the steps end after the overview");
}

// A player who does not know CodJumper gets tutorial mode, the lessons, the tour of
// the screen, then the overview. Starting tutorial mode turns the helpers' own
// settings on; one the player turns off stays off until tutorial mode starts again.
checkNewPlayerGetsLessons(player)
{
    player.settingValues[level.tutorialIntroSettingName] = true;
    player.settingValues[level.guideOverviewSettingName] = true;
    player.guide.setName = "";
    player.guide.stepsDone = false;
    player openCJ\guide::onSpawnPlayer();
    wait 1.1;
    sendResponse(player, level.tutorialIntroMenu, "new");
    check(!player openCJ\settings::getSetting(level.tutorialIntroSettingName),
          "a new player's answer is not asked again");
    check(player openCJ\tutorial::isTutorialMode(), "a new player gets tutorial mode");
    check(player.showSpeedometer && player.strafeTrainerEnabled && player.jumpStatsOn &&
          !player.fpsWheelEnabled,
          "tutorial mode shows the speedometer, strafe trainer and jump stats, not the FPS wheel");
    check(player openCJ\settings::getSetting("speedometer") &&
          player openCJ\settings::getSetting("strafetrainer") &&
          player openCJ\settings::getSetting("jumpstats") &&
          !player openCJ\settings::getSetting("fpswheel"),
          "starting tutorial mode turns the helpers' own settings on");
    check(player.guide.setName == "lessons", "a new player gets the lessons");
    sendResponse(player, level.guideMenu, "begin");
    lastPage = level.guidePageSets["lessons"].size - 1;
    player.guide.pageIndex = lastPage;
    player openCJ\guide::_publishPage();
    check(player.guide.values["next"] == "Explain my helpers",
          "in tutorial mode the last lesson leads to the helper explanation");
    sendResponse(player, level.guideMenu, "close");

    // "Your helpers" follows.
    sendResponse(player, level.helpersMenu, "begin");
    check(player openCJ\tutorialHelpers::isExplaining() && player.helpers.pageIndex == 0,
          "the helper explanation follows the lessons, on its first page");
    check(player.guide.setName == "lessons", "the overview waits for the helper explanation");
    sendResponse(player, level.helpersMenu, "back");
    check(player.helpers.pageIndex == 0, "Back stops at the first helper");
    check(!player.hudSpeed["curr"].hideWhenInMenu, "the speedometer page shows the speedometer in the menu");
    sendResponse(player, level.helpersMenu, "next");
    check(player.helpers.pageIndex == 1 && player.hudSpeed["curr"].hideWhenInMenu,
          "the next page hides the speedometer in the menu again");
    sendResponse(player, level.helpersMenu, "unknown");
    check(player.helpers.pageIndex == 1, "an unknown response changes nothing");
    check(level.helperPages[1].helper == "strafetrainer" && level.helperPages[2].helper == "fpswheel",
          "the strafe trainer and the FPS wheel follow the speedometer");
    listsBounceHints = false;
    for (i = 0; i < level.helperPages.size; i++)
    {
        if (level.helperPages[i].helper == "bouncehints")
        {
            listsBounceHints = true;
        }
    }
    check(!listsBounceHints, "the bounce hints page waits until they are finished");
    check(player.strafeTrainerSample, "the strafe trainer page shows a sample strip");
    sendResponse(player, level.helpersMenu, "next");
    check(!player.strafeTrainerSample && player.fpsWheelSample,
          "the FPS wheel page ends the trainer's sample and shows the wheel's");
    sendResponse(player, level.helpersMenu, "close");
    check(!player openCJ\tutorialHelpers::isExplaining(), "closing the menu ends the explanation");
    check(!player.fpsWheelSample, "closing the menu ends the FPS wheel's sample");
    check(player.guide.setName == "overview", "the overview follows the helper explanation");
    sendResponse(player, level.guideMenu, "begin");
    check(player.guide.values["banner"] != "", "the overview after the lessons says so above its first page");
    sendResponse(player, level.guideMenu, "close");
    check(!player openCJ\guide::isBusy(), "the steps end after the overview");

    player openCJ\settings::setSettingByScript("speedometer", "0");
    check(!player.showSpeedometer, "in tutorial mode a helper the player turns off stays off");
    // A login applies every stored value before the settings count as loaded.
    player.settingsLoaded = false;
    loginSettings = strTok("tutorialmode speedometer strafetrainer jumpstats", " ");
    for (i = 0; i < loginSettings.size; i++)
    {
        name = loginSettings[i];
        player [[level.settings[name].updateFunc]](player.settingValues[name]);
    }
    player.settingsLoaded = true;
    check(!player.showSpeedometer && player.strafeTrainerEnabled,
          "applying the stored settings again (a login) keeps it off and the others on");
    player openCJ\tutorial::setTutorialMode(false);
    check(!player openCJ\tutorial::isTutorialMode() && player.strafeTrainerEnabled &&
          player.jumpStatsOn && !player.showSpeedometer,
          "switching tutorial mode off leaves the helpers as they are");
    sendResponse(player, level.tutorialMenu, "mode:1");
    check(player openCJ\tutorial::isTutorialMode(), "the tutorial menu switches tutorial mode on");
    check(player.showSpeedometer, "starting tutorial mode again turns a helper back on");
    sendResponse(player, level.tutorialMenu, "mode:0");
    check(!player openCJ\tutorial::isTutorialMode(), "the tutorial menu switches tutorial mode off");
}

// A step the player asks for replaces one that still runs: its menu may still be
// opening, or may have closed without reporting it.
checkCommandsWhileBusy(player)
{
    player.guide.stepsRunning = true;
    player.guide.setName = "";
    player openCJ\guide::_onCommandChanges([]);
    wait 0.1;
    check(player.guide.setName == "release", "!changes replaces a guide step that still runs");
    check(player openCJ\guide::isBusy(), "the release note runs as a step");

    // The release note opened, then its menu went away without a close.
    sendResponse(player, level.guideMenu, "begin");
    player openCJ\guide::startTutorialLessons();
    wait 0.1;
    check(player.guide.setName == "lessons" && !player.guide.isOpen,
          "the lessons replace a guide whose close never came");
    sendResponse(player, level.guideMenu, "begin");
    sendResponse(player, level.guideMenu, "close");
    wait 0.1;
    check(!player openCJ\guide::isBusy(), "the steps end when the lessons close");

    // "Your helpers" whose menu went away, replaced by a task's lesson.
    player openCJ\tutorial::setTutorialMode(true);
    player openCJ\guide::startHelpers();
    wait 0.1;
    sendResponse(player, level.helpersMenu, "begin");
    check(player openCJ\tutorialHelpers::isExplaining(), "Your helpers opens from the tutorial menu");
    player openCJ\guide::startTutorialLessonAt("Sprint");
    wait 0.1;
    check(!player openCJ\tutorialHelpers::isExplaining(), "a task's lesson replaces Your helpers");
    sendResponse(player, level.guideMenu, "begin");
    check(player.guide.pages[player.guide.pageIndex].title == "Sprint", "a task's lesson opens on its page");
    sendResponse(player, level.guideMenu, "close");
    wait 0.1;
    check(!player openCJ\guide::isBusy(), "the steps end when the task's lesson closes");
    player openCJ\tutorial::setTutorialMode(false);
}

// The end-of-map vote closes an open guide and keeps its page; the next spawn opens
// it there. A disconnect sends no close, so every page turn stores the page.
checkResume(player)
{
    overviewPages = level.guidePageSets["overview"].size;
    player.settingValues[level.guideOverviewSettingName] = true;
    player.settingValues[level.guideResumeSettingName] = "";
    player.settingValues[level.guideReleaseSettingName] = level.guideRelease.version;
    player.guide.stepsDone = false;
    player openCJ\guide::onSpawnPlayer();
    wait 1.1;
    sendResponse(player, level.guideMenu, "begin");
    sendResponse(player, level.guideMenu, "next");
    sendResponse(player, level.guideMenu, "next");
    stored = player openCJ\settings::getSetting(level.guideResumeSettingName);
    check(stored == "overview:2", "each page turn stores the page (got '" + stored + "')");
    check(player.guide.values["progress"] == "" + (3 * 1.0 / overviewPages),
          "the progress bar shows the pages seen (got '" + player.guide.values["progress"] + "')");

    level.mapEnded = true;
    openCJ\guide::onMapEnded();
    check(player.guide.interrupted, "the end-of-map vote closes an open guide");
    sendResponse(player, level.guideMenu, "close");
    wait 0.1;
    check(!player openCJ\guide::isBusy() && player.guide.setName == "overview",
          "the steps stop for the map vote; the release note is not shown over it");
    check(player openCJ\settings::getSetting(level.guideOverviewSettingName),
          "an overview cut short by the map vote stays pending");
    check(player openCJ\settings::getSetting(level.guideResumeSettingName) == "overview:2",
          "an overview cut short keeps its page");
    level.mapEnded = false;

    player.guide.stepsDone = false;
    player openCJ\guide::onSpawnPlayer();
    wait 1.1;
    sendResponse(player, level.guideMenu, "begin");
    check(player.guide.setName == "overview" && player.guide.pageIndex == 2,
          "the next spawn opens the overview on that page");
    check(player.guide.values["back"] == "1", "a resumed page offers Back");
    sendResponse(player, level.guideMenu, "close");
    check(!player openCJ\settings::getSetting(level.guideOverviewSettingName) &&
          player openCJ\settings::getSetting(level.guideResumeSettingName) == "",
          "closing the resumed overview finishes it and clears its page");

    // Lessons cut short go on before anything else, here until the next map vote.
    player.settingValues[level.guideResumeSettingName] = "lessons:4";
    player.guide.stepsDone = false;
    player openCJ\guide::onSpawnPlayer();
    wait 1.1;
    sendResponse(player, level.guideMenu, "begin");
    check(player.guide.setName == "lessons" && player.guide.pageIndex == 4,
          "lessons cut short open first on the next spawn, on their page");
    level.mapEnded = true;
    openCJ\guide::onMapEnded();
    sendResponse(player, level.guideMenu, "close");
    wait 0.1;
    check(!player openCJ\guide::isBusy() &&
          player openCJ\settings::getSetting(level.guideResumeSettingName) == "lessons:4",
          "lessons closed by the map vote skip the assists and keep their page");
    level.mapEnded = false;

    // Opened just as the vote starts: closed again at once.
    level.mapEnded = true;
    startPageSet(player, "overview");
    sendResponse(player, level.guideMenu, "begin");
    check(player.guide.interrupted, "a guide that opens during the map vote closes again");
    sendResponse(player, level.guideMenu, "close");
    level.mapEnded = false;

    player.settingValues[level.guideResumeSettingName] = "release:1";
    check(player openCJ\guide::_resumeSetName() == "", "only the lessons and overview resume");
    player.settingValues[level.guideResumeSettingName] = "overview:" + overviewPages;
    check(player openCJ\guide::_resumePageIndex("overview") == 0,
          "a stored page past the end opens the first page");
    player.settingValues[level.guideResumeSettingName] = "";
}

check(passed, label)
{
    level.guideChecks++;
    if (passed)
    {
        printf("GUIDE PASS: " + label + "\n");
        return;
    }
    level.guideFailures++;
    printf("GUIDE FAIL: " + label + "\n");
}
