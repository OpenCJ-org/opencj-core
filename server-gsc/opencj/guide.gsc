#include openCJ\util;

// The player guide: one menu (opencj_guide) that pages through a set of pages.
// - "lessons": the basics of CodJumper, the tutorial. Shown to a new player who
//   does not know CodJumper, and by !tutorial; in tutorial mode "Your helpers"
//   (tutorialhelpers.gsc) follows them.
// - "overview": what OpenCJ offers and where to find it. Shown once to new
//   accounts and by !overview.
// - "release": the note of the release this server runs (docs/releases). Shown
//   once per release to accounts that existed before it, and by !changes.
//
// On a connection's first spawn the steps that are still pending run one after
// another: the "familiar with CodJumper?" question (tutorial.gsc), then the
// lessons and "Your helpers" for a player who does not know it, then the
// overview, then the release note. Each step waits until its menu is closed.
//
// The end-of-map vote closes an open guide, and the lessons and overview remember
// their page: after a disconnect or on the next map they open again on that page
// (the "guideresume" setting).
//
// Page text comes from the server, so it can change without a client build. The
// menu draws each page's picture and animation from the page's visual name.

onInit()
{
    level.guideMenu = "opencj_guide";
    precacheMenu(level.guideMenu);

    // Text lines the menu has (GD_LINE in opencj_guide.menu): a page without a picture
    // uses them all; beside a picture only guidePictureLineCount fit above its captions.
    level.guideLineCount = 18;
    level.guidePictureLineCount = 14;
    // Characters per line. At text scale 0.22 a character is at most about 3.6 units
    // wide (measured for the command browser), plus up to 7% between the fonts that
    // different resolutions use, and about 3.4 on average (measured on a release
    // note at 2560x1440): 60 characters always fit the 260-unit column beside a
    // picture, and 140 fill about 83% of the 572-unit full width, 94% at most.
    level.guideNarrowLineCharacters = 60;
    level.guideWideLineCharacters = 140;
    // How long to wait for an opened menu to report itself before going on without
    // it, for example when the client could not open it.
    level.guideMenuOpenTimeoutSeconds = 5;

    // The launcher links the current release note here (dev-tools/setup/runtime.py).
    // FS_FOpen paths are relative to the mod folder, fs_homepath/fs_game.
    level.guideReleaseNotePath = "release-notes.md";
    // A release note is far shorter; this only bounds reading a damaged file.
    level.guideReleaseNoteMaxLines = 400;
    // Accounts that never stored a release saw everything up to the release in which
    // this guide arrived, so they are shown the notes of later releases only.
    level.guideReleaseBeforeGuide = "beta-0.1.0";
    // Before the release note is read, which adds the "release" page set.
    level.guidePageSets = [];
    level.guideRelease = _readReleaseNote(level.guideReleaseNotePath);

    _addLessons();
    _addOverview();

    level.guideOverviewSettingName = "showoverview";
    openCJ\settings::addSettingBool(level.guideOverviewSettingName, false,
        "Show the OpenCJ overview when you next spawn. New accounts get it once. " +
        "Usage: !showoverview [on/off]", undefined);
    level.guideReleaseSettingName = "seenrelease";
    openCJ\settings::addSettingString(level.guideReleaseSettingName, 0, 32,
        level.guideReleaseBeforeGuide,
        "The last OpenCJ release whose notes you were shown; a newer release shows its notes " +
        "once. Usage: !seenrelease <version>", undefined);
    level.guideResumeSettingName = "guideresume";
    openCJ\settings::addSettingString(level.guideResumeSettingName, 0, 32, "",
        "The lessons or overview page that was open when the map ended or you left, as " +
        "<set>:<page>; the guide opens there on your next spawn. Usage: !guideresume <value>",
        undefined);

    command = openCJ\commands_base::registerCommand("overview",
        "Shows the short tour of OpenCJ that new players get. Usage: !overview",
        ::_onCommandOverview, 0, 0);
    openCJ\commands_base::addAlias(command, "welcome");
    command = openCJ\commands_base::registerCommand("changes",
        "Shows what is new in the OpenCJ release this server runs. Usage: !changes",
        ::_onCommandChanges, 0, 0);
    openCJ\commands_base::addAlias(command, "changelog");
}

onPlayerConnect()
{
    self.guide = spawnStruct();
    self.guide.pages = [];
    self.guide.pageIndex = 0;
    self.guide.setName = "";
    self.guide.isOpen = false;
    // Counted rather than flagged, so a wait cannot miss an open and close that both
    // happen between two of its checks.
    self.guide.openedCount = 0;
    self.guide.closedCount = 0;
    self.guide.stepsRunning = false;
    self.guide.stepsDone = false;
    // Set while the overview follows the lessons: its first page says so (banner).
    self.guide.announceOverview = false;
    // Set when the server closes the guide for the end-of-map vote.
    self.guide.interrupted = false;
    self.guide.values = [];
}

onPlayerConnected()
{
    self thread _menuResponses();
}

// A new account gets the overview once and has nothing to catch up on in the
// release notes. Called before its settings report the login, like tutorial.gsc.
onNewAccount()
{
    self openCJ\settings::setSettingByScript(level.guideOverviewSettingName, true);
    if (isDefined(level.guideRelease))
    {
        self openCJ\settings::setSettingByScript(level.guideReleaseSettingName,
                                                 level.guideRelease.version);
    }
}

// Asking for the introduction again (!tutorialintro on) runs the steps on the next
// spawn of this connection too.
onIntroductionRequested()
{
    self.guide.stepsDone = false;
}

isBusy()
{
    return self.guide.stepsRunning;
}

onSpawnPlayer()
{
    if (self.guide.stepsDone || self.guide.stepsRunning)
    {
        return;
    }
    if (!self openCJ\settings::areSettingsLoaded())
    {
        return;
    }
    self.guide.stepsDone = true;
    self thread _runPendingSteps();
}

// Shows every pending step in order. A player who answers the introduction with
// Escape is asked again on the next connection; the overview waits until then,
// because a new player should get the lessons first.
_runPendingSteps()
{
    self endon("disconnect");
    self endon("guide_steps_replaced");
    self.guide.stepsRunning = true;
    // Let the spawn finish first, so a popup is not closed by spawn menu handling.
    wait 1;

    resumeSetName = self _resumeSetName();
    lessonsShown = false;
    if (resumeSetName == "lessons")
    {
        // Lessons that the map vote or a disconnect cut short go on first.
        self _runLessonsAndHelpers(true);
        lessonsShown = true;
    }
    else if (self openCJ\tutorial::isIntroductionPending())
    {
        answer = self openCJ\tutorial::askIntroduction();
        if (answer == "later")
        {
            self.guide.stepsRunning = false;
            return;
        }
        if (answer == "lessons")
        {
            self _runLessonsAndHelpers(false);
            lessonsShown = true;
        }
    }

    if (self _canShowNextStep() &&
        (self openCJ\settings::getSetting(level.guideOverviewSettingName) || resumeSetName == "overview"))
    {
        // After the lessons a new player might not see that a different guide began.
        self.guide.announceOverview = lessonsShown;
        if (self _showPageSet("overview", true))
        {
            self openCJ\settings::setSettingByScript(level.guideOverviewSettingName, false);
        }
        self.guide.announceOverview = false;
    }

    if (self _canShowNextStep() && self _isReleaseNoteNew())
    {
        version = level.guideRelease.version;
        if (self _showPageSet("release", false))
        {
            self openCJ\settings::setSettingByScript(level.guideReleaseSettingName, version);
        }
    }
    // Once, after the guide of a player who took the lessons: where their first task is.
    if (lessonsShown && self _canShowNextStep())
    {
        self openCJ\tutorialTasks::pointToCurrentTask();
    }
    self.guide.stepsRunning = false;
}

// The end-of-map vote takes over the screen: it closes an open guide, which opens
// again on the same page on the next map, and a later step would cover it.
onMapEnded()
{
    players = getEntArray("player", "classname");
    for (i = 0; i < players.size; i++)
    {
        if (isDefined(players[i].guide) && players[i].guide.isOpen)
        {
            players[i] _interrupt();
        }
    }
}

_interrupt()
{
    self.guide.interrupted = true;
    self closeMenu();
}

_canShowNextStep()
{
    return !openCJ\events\onMapEnded::hasMapEnded();
}

_isReleaseNoteNew()
{
    if (!isDefined(level.guideRelease))
    {
        return false;
    }
    return self openCJ\settings::getSetting(level.guideReleaseSettingName) != level.guideRelease.version;
}

// !tutorial without arguments and the tutorial menu's Lessons: the lessons, then in
// tutorial mode the explanation of the player's helpers.
startTutorialLessons()
{
    self _replaceRunningSteps();
    self thread _runTutorialLessons();
}

_runTutorialLessons()
{
    self endon("disconnect");
    self endon("guide_steps_replaced");
    self.guide.stepsRunning = true;
    // The tutorial menu closes itself in the same frame; an openMenu then could be lost.
    wait 0.05;
    self _runLessonsAndHelpers(false);
    self.guide.stepsRunning = false;
}

// The lessons from the page with this title (a tutorial task's lesson), without the
// helper explanation after them.
startTutorialLessonAt(pageTitle)
{
    self _replaceRunningSteps();
    self thread _runLessonAt(pageTitle);
}

_runLessonAt(pageTitle)
{
    self endon("disconnect");
    self endon("guide_steps_replaced");
    self.guide.stepsRunning = true;
    wait 0.05;
    pages = level.guidePageSets["lessons"];
    for (i = 0; i < pages.size; i++)
    {
        if (pages[i].title == pageTitle)
        {
            self.guide.startPageIndex = i;
            break;
        }
    }
    self _showPageSet("lessons", false);
    self.guide.stepsRunning = false;
}

// "Your helpers" from the tutorial menu. Only tutorial mode shows every helper it
// explains.
startHelpers()
{
    if (!self openCJ\tutorial::isTutorialMode())
    {
        self sendLocalChatMessage("Switch tutorial mode on first: it shows the helpers.", true);
        return;
    }
    self _replaceRunningSteps();
    self thread _runHelpers();
}

_runHelpers()
{
    self endon("disconnect");
    self endon("guide_steps_replaced");
    self.guide.stepsRunning = true;
    wait 0.05;
    self openCJ\tutorialHelpers::run();
    self.guide.stepsRunning = false;
}

// However the lessons end (their last page, Skip, X or Escape), "Your helpers"
// follows in tutorial mode. resume opens the lessons on the page where they were cut
// short.
_runLessonsAndHelpers(resume)
{
    self _showPageSet("lessons", resume);
    if (self _canShowNextStep() && self openCJ\tutorial::isTutorialMode())
    {
        self openCJ\tutorialHelpers::run();
    }
}

_onCommandOverview(arguments)
{
    self _replaceRunningSteps();
    self thread _runPageSet("overview");
}

_onCommandChanges(arguments)
{
    if (!isDefined(level.guideRelease))
    {
        self sendLocalChatMessage("This server has no release notes.", true);
        return;
    }
    self _replaceRunningSteps();
    self thread _runPageSet("release");
}

// !overview and !changes.
_runPageSet(setName)
{
    self endon("disconnect");
    self endon("guide_steps_replaced");
    self.guide.stepsRunning = true;
    self _showPageSet(setName, false);
    self.guide.stepsRunning = false;
}

// A guide step the player asks for (a command or a tutorial menu button) replaces
// one that still runs. The player asks from the chat or another menu, so the running
// step's menu is not on screen: it may still be opening, or it closed without
// reporting it, and the step would otherwise wait for it until the player leaves.
_replaceRunningSteps()
{
    if (!self.guide.stepsRunning)
    {
        return;
    }
    self notify("guide_steps_replaced");
    self.guide.stepsRunning = false;
    if (self.guide.isOpen)
    {
        self.guide.isOpen = false;
        self.guide.closedCount++;
    }
    self openCJ\tutorialHelpers::onReplaced();
}

// Opens the guide on the first page of a page set, or with resume on the page where
// it was cut short, and waits until it closes. Returns true when the player finished
// or closed it; false when the menu never reported that it opened or the end-of-map
// vote closed it.
_showPageSet(setName, resume)
{
    self endon("disconnect");
    self.guide.setName = setName;
    self.guide.pages = level.guidePageSets[setName];
    self.guide.pageIndex = 0;
    if (isDefined(resume) && resume)
    {
        self.guide.pageIndex = self _resumePageIndex(setName);
    }
    else if (isDefined(self.guide.startPageIndex))
    {
        // A task's lesson (startTutorialLessonAt).
        self.guide.pageIndex = self.guide.startPageIndex;
    }
    self.guide.startPageIndex = undefined;
    self.guide.isOpen = false;
    self.guide.interrupted = false;
    openedBefore = self.guide.openedCount;
    closedBefore = self.guide.closedCount;
    self openMenu(level.guideMenu);
    if (!self _waitForGuideOpen(openedBefore))
    {
        return false;
    }
    while (self.guide.closedCount == closedBefore)
    {
        self waittill("guide_closed");
    }
    if (self.guide.interrupted)
    {
        return false;
    }
    if (_isResumable(setName))
    {
        self _storeResumePoint("");
    }
    return true;
}

// The release note is shown whole again until it was closed, so it needs no page.
_isResumable(setName)
{
    return setName == "lessons" || setName == "overview";
}

_resumeSetName()
{
    parts = strTok(self openCJ\settings::getSetting(level.guideResumeSettingName), ":");
    if (parts.size != 2 || !_isResumable(parts[0]))
    {
        return "";
    }
    return parts[0];
}

_resumePageIndex(setName)
{
    if (self _resumeSetName() != setName)
    {
        return 0;
    }
    parts = strTok(self openCJ\settings::getSetting(level.guideResumeSettingName), ":");
    pageIndex = int(parts[1]);
    if (pageIndex < 0 || pageIndex >= level.guidePageSets[setName].size)
    {
        return 0;
    }
    return pageIndex;
}

// Stored on every page turn, since a disconnect sends no close.
_storeResumePoint(resumePoint)
{
    if (self openCJ\settings::getSetting(level.guideResumeSettingName) != resumePoint)
    {
        self openCJ\settings::setSettingByScript(level.guideResumeSettingName, resumePoint);
    }
}

_waitForGuideOpen(openedBefore)
{
    self endon("disconnect");
    waitedSeconds = 0;
    while (self.guide.openedCount == openedBefore)
    {
        if (waitedSeconds >= level.guideMenuOpenTimeoutSeconds)
        {
            return false;
        }
        wait 0.05;
        waitedSeconds += 0.05;
    }
    return true;
}

// Responses: "begin" when the menu opens, "next", "back" and "skip" from its
// buttons, "close" when it closes for any reason. Anything else is ignored.
_menuResponses()
{
    self endon("disconnect");
    while (true)
    {
        self waittill("menuresponse", menu, response);
        if (toLower(menu) == level.guideMenu)
        {
            self _onMenuResponse(response);
        }
    }
}

_onMenuResponse(response)
{
    if (response == "begin")
    {
        if (self.guide.pages.size == 0)
        {
            self closeMenu();
            return;
        }
        self.guide.isOpen = true;
        self.guide.openedCount++;
        // The menu clears its ready flag when it opens, so it must be sent again even
        // when the page is unchanged.
        self.guide.values["ready"] = undefined;
        self _publishPage();
        if (openCJ\events\onMapEnded::hasMapEnded())
        {
            // Opened just as the end-of-map vote started.
            self _interrupt();
        }
        return;
    }
    if (!self.guide.isOpen)
    {
        return;
    }
    if (response == "close")
    {
        self.guide.isOpen = false;
        self.guide.closedCount++;
        self notify("guide_closed");
        return;
    }
    if (response == "next")
    {
        if (self.guide.pageIndex + 1 >= self.guide.pages.size)
        {
            // Closing sends "close", which finishes the step.
            self closeMenu();
            return;
        }
        self.guide.pageIndex++;
        self _publishPage();
        return;
    }
    if (response == "back")
    {
        if (self.guide.pageIndex > 0)
        {
            self.guide.pageIndex--;
            self _publishPage();
        }
        return;
    }
    if (response == "skip" && self.guide.setName == "lessons")
    {
        self closeMenu();
    }
}

// Sends the current page. Only changed values are sent, since a page turn
// otherwise costs about twenty reliable commands.
_publishPage()
{
    page = self.guide.pages[self.guide.pageIndex];
    isLastPage = self.guide.pageIndex + 1 == self.guide.pages.size;
    self _publish("title", page.title);
    self _publish("visual", page.visual);
    self _publish("step", self _stepText());
    self _publish("banner", self _bannerText());
    self _publish("progress", (self.guide.pageIndex + 1) * 1.0 / self.guide.pages.size);
    for (i = 0; i < level.guideLineCount; i++)
    {
        lineText = "";
        if (i < page.lines.size)
        {
            lineText = page.lines[i];
        }
        self _publish("line" + i, lineText);
    }
    self _publish("back", self.guide.pageIndex > 0);
    self _publish("skip", self.guide.setName == "lessons" && !isLastPage);
    self _publish("next", self _nextButtonText(isLastPage));
    self _publish("ready", 1);
    if (_isResumable(self.guide.setName))
    {
        self _storeResumePoint(self.guide.setName + ":" + self.guide.pageIndex);
    }
}

_publish(fieldName, fieldValue)
{
    fieldValue = "" + fieldValue;
    if (isDefined(self.guide.values[fieldName]) && self.guide.values[fieldName] == fieldValue)
    {
        return;
    }
    self.guide.values[fieldName] = fieldValue;
    self setClientCvar("opencj_guide_" + fieldName, fieldValue);
}

// A line above the guide that says what this guide is, when another one came before it.
_bannerText()
{
    if (self.guide.announceOverview && self.guide.setName == "overview" && self.guide.pageIndex == 0)
    {
        return "The lessons are done. Next: a short overview of what OpenCJ offers.";
    }
    return "";
}

_stepText()
{
    position = (self.guide.pageIndex + 1) + " of " + self.guide.pages.size;
    if (self.guide.setName == "lessons")
    {
        return "Lesson " + position;
    }
    return "Page " + position;
}

_nextButtonText(isLastPage)
{
    if (!isLastPage)
    {
        return "Next";
    }
    if (self.guide.setName == "lessons")
    {
        if (self openCJ\tutorial::isTutorialMode())
        {
            return "Explain my helpers";
        }
        return "Done";
    }
    if (self.guide.setName == "overview")
    {
        return "Start playing";
    }
    return "Close";
}

_lineLimit(visual)
{
    if (visual == "")
    {
        return level.guideLineCount;
    }
    return level.guidePictureLineCount;
}

// Adds one page. An empty visual gives the text the whole width.
_addPage(setName, visual, title, text)
{
    lineCharacters = level.guideWideLineCharacters;
    if (visual != "")
    {
        lineCharacters = level.guideNarrowLineCharacters;
    }
    page = spawnStruct();
    page.visual = visual;
    page.title = title;
    page.lines = openCJ\menus\commands::wrapText(text, lineCharacters);
    lineLimit = _lineLimit(visual);
    if (page.lines.size > lineLimit)
    {
        printf("WARN: guide page '" + title + "' has " + page.lines.size + " lines; " +
               lineLimit + " fit\n");
    }
    if (!isDefined(level.guidePageSets[setName]))
    {
        level.guidePageSets[setName] = [];
    }
    pages = level.guidePageSets[setName];
    pages[pages.size] = page;
    level.guidePageSets[setName] = pages;
}

// The basics, the tutorial for new players. The last pages set up FPS keys, point
// to other players and demos, and say what tutorial mode does. Pages stay short: a
// few sentences each, so a page can be read at a glance.
// Movement numbers come from the cj-movement-mechanics skill (engine measurements).
_addLessons()
{
    _addPage("lessons", "course", "What CodJumper is",
        "CodJumper is about movement, not shooting. Every map is a course of jumps " +
        "from a start to a finish.\n\n" +
        "Your run is timed, and checkpoints along the way record how far you got. Many " +
        "maps have several routes, from easy to hard.\n\n" +
        "Nobody makes every jump on the first try. These lessons show the basics.");
    _addPage("lessons", "saveload", "Save and load",
        "You will fail jumps, many times. So before a jump, stand in the right position, " +
        "look in the right direction and save.\n\n" +
        "After you fail the jump, load. You are back in that position with that view, " +
        "ready to try again.\n\n" +
        "The boxes on the right show your keys. Click one and press a key to set it.");
    _addPage("lessons", "", "Earlier saves",
        "Your earlier saves are kept too. Hold " + _highlight("Use") + " and press " +
        _highlight("Fire") + " to load the save before your last one. Each press goes one " +
        "save further back. That helps when your last save is in a bad spot.\n\n" +
        "Already have your own keys for saving and loading? Keep them.");
    _addPage("lessons", "bounce", "Bounces",
        "A bounce is a steep slope that you hit while falling. Instead of stopping you, " +
        "it turns your fall into speed up along the slope, and you fly up again.\n\n" +
        "Most long jumps end on a bounce, like the ones in the first picture.");
    _addPage("lessons", "bounce", "When a bounce works",
        "A bounce only works when you are falling: you must touch the slope below the " +
        "peak of your jump.\n\n" +
        "It takes you about one jump height above the spot you jumped from, a little " +
        "more after a longer fall. The slope turns most of your speed upward; strafing, " +
        "a few lessons on, wins it back.");
    _addPage("lessons", "weapons", "Switching weapons",
        "You carry two weapons: your pistol and the " + _highlight("RPG") + ". The RPG is for " +
        "RPG jumps, the next lessons; the pistol is for everything else.\n\n" +
        "With only these two, next weapon and previous weapon both switch between them. " +
        "Most players use the mouse wheel or the keys 1 and 2.\n\n" +
        "The boxes on the right show your keys. Click one and press a key to set it.");
    _addPage("lessons", "rpg", "RPG jumps",
        "You have an RPG on every map. Some jumps need it, because a normal jump cannot " +
        "take you high enough.\n\n" +
        "Firing it pushes you away from where you aim. Look down and fire to be pushed " +
        "up.");
    _addPage("lessons", "rpg", "Timing the shot",
        "The RPG only fires once its sights are up, which takes about half a second. So " +
        "press fire well before you jump, and jump the moment the rocket comes out.\n\n" +
        "Then the push adds the most height. A push while you still stand on the ground " +
        "is lost when you jump, and one near the peak adds very little.\n\n" +
        "In the picture the push takes the player high enough to land on a platform that " +
        "a jump alone could not reach.");
    _addPage("lessons", "sprint", "Sprint",
        "Sprint while you run up to a jump. Sprinting makes you about one and a half " +
        "times as fast, and you keep that speed when you jump. On OpenCJ sprint never " +
        "runs out.\n\n" +
        "Press your sprint key once while you run forward: you keep sprinting until you " +
        "press it again or stop running forward. The box on the right shows your key.");
    _addPage("lessons", "strafe", "Strafe jumping",
        "Running is slow. Most of your speed comes from strafing in the air.\n\n" +
        "To strafe, hold W together with a sideways key and turn your mouse the same " +
        "way: W and A while you turn left, or W and D while you turn right.");
    _addPage("lessons", "strafe", "Turn at the right speed",
        "While you strafe in the air, every frame pushes you a little to the side, and " +
        "turning keeps that push adding to your speed. Turn too fast or too slow and you " +
        "lose speed instead. It takes practice.\n\n" +
        "The picture shows a beginner's jump: run and turn on the platform first (the " +
        "prestrafe, grey), jump off its edge and keep strafing to the bounce.");
    _addPage("lessons", "fps", "Your FPS changes the jump",
        "In CoD4 your frame rate limit (com_maxfps) is part of the physics. Players use " +
        "125, 250 and 333.\n\n" +
        "At 333 FPS you fall the slowest, so you jump the highest and stay in the air " +
        "the longest. At 250 and 125 you jump about five units lower.");
    _addPage("lessons", "fpsmodes", "Classic, standard and hax",
        "A run that only uses 125 FPS is a " + _highlight("classic") + " run. A run that " +
        "also uses 250 or 333 is a " + _highlight("standard") + " run.\n\n" +
        "Any other FPS is " + _highlight("hax") + ". Hax was discovered after most maps " +
        "were made for 125, 250 and 333, so walkthroughs leave it out. Players mostly use " +
        "it to land new jumps, such as shortcuts, or for clips.\n\n" +
        "Each of the three has its own records.");
    _addPage("lessons", "grid", "Switching FPS in a jump",
        "No FPS is best for a whole jump. Which one gains the most speed depends on where " +
        "you look, compared with the grid the map is built on.\n\n" +
        "Strafing with W and A turns your view left, the way the arrow points. Just after " +
        "your view crosses a grid line 125 gains the most, then 333 for most of the way, " +
        "and 250 as you come up to the next line. With W and D it is the same, " +
        "mirrored.\n\n" +
        "So experienced players switch FPS during a jump.");
    _addPage("lessons", "fpskeys", "Your FPS keys",
        "You will change FPS a lot, often in the middle of a jump. So every FPS needs to " +
        "be one key press away, without passing another FPS on the way.\n\n" +
        "We recommend two binds: one switches between 125 and 333, the other between 250 " +
        "and 333. Or give each FPS its own bind.\n\n" +
        "Pick one way and set its keys on the right.");
    _addPage("lessons", "techniques", "Switching strafes",
        "Good players also switch strafes in the air. In the picture the jump strafes with " +
        "W and A and the mouse turning left, then at the white dot switches to W and D " +
        "with the mouse turning right, all the way to the bounce.\n\n" +
        "Each new strafe starts its best FPS over: 333 first, then 250 as it turns " +
        "further.");
    _addPage("lessons", "", "Learn from others",
        "The quickest way to learn is to watch good players.\n\n" +
        "Spectate someone on the server with the Spectate button in the Escape menu, or " +
        "follow a player's run with !view <player>.\n\n" +
        "Type !demo to watch a recorded run of the route you are on. A walkthrough shows " +
        "every jump, and its controls pause, rewind and jump between checkpoints.");
    _addPage("lessons", "", "Tutorial mode",
        _highlight("Tutorial mode") + " turns on the speedometer, strafe trainer, jump stats " +
        "and bounce hints, and shows other players your tutorial badge. Turn off a helper you " +
        "do not want in the HUD settings, or bounce hints with !bouncehints off. Your runs " +
        "count like everyone else's.\n\n" +
        "Next, \"Your helpers\" explains each helper on your screen. Then your tasks begin: " +
        "practice for each lesson, shown top right, one at a time.\n\n" +
        "The Tutorial button in the Escape menu switches tutorial mode and lists your tasks.");
}

_addOverview()
{
    _addPage("overview", "logo", "Welcome to OpenCJ",
        "OpenCJ is an open-source CodJumper mod for Call of Duty 4. This short tour shows " +
        "what you can do here.\n\n" +
        "Press Escape any time for the main menu: map records, your runs, challenges, " +
        "clips, the shop, map voting and your settings.");
    _addPage("overview", "runs", "Runs",
        "Every attempt is a run with its own timer, saves and checkpoints.\n\n" +
        "Your unfinished runs are kept, so you can come back to them later. Finished " +
        "runs go on the records of their route.");
    _addPage("overview", "runs", "Your runs",
        "!reset starts a new run.\n\n" +
        "!runs lists your unfinished runs on this map.\n\n" +
        "!rp continues one of them.");
    _addPage("overview", "fpsmodes", "FPS records",
        "Records are kept apart for " + _highlight("classic") + " runs (125 FPS only), " +
        _highlight("standard") + " runs (250 and 333) and " + _highlight("hax") +
        " runs (any FPS).\n\n" +
        "!standard and !hax choose which of them your runs may use.");
    _addPage("overview", "modes", "Run marks",
        "Some runs get a mark and their own record filters, so that records compare like " +
        "with like:\n\n" +
        _highlight("Ele") + ": elevators allowed (!ele)\n" +
        _highlight("Any percent") + ": a checkpoint skipped\n" +
        _highlight("Halfbeat") + ": halfbeat strafing allowed (!halfbeat)\n" +
        _highlight("Old school") + ": higher jumps, as in old school mode (!os)\n" +
        _highlight("TAS") + ": tool-assisted or with assists (!tas, !assists)");
    _addPage("overview", "ranks", "Challenges, ranks and the shop",
        "Finishing routes and beating challenge times earns points and challenge ranks, " +
        "from 1 up to 10. The best players make the Top 10. Find both under Competitive " +
        "in the Escape menu.\n\n" +
        "Spend your points on skins in the shop (!shop). You can try every item before " +
        "you buy it.");
    _addPage("overview", "voting", "Voting",
        "Players can vote to change the map or to extend its time (!vote). While a vote " +
        "runs, press your vote yes or vote no key.\n\n" +
        "The boxes on the right show your keys. Click one and press a key to set it.\n\n" +
        "When the time runs out, everyone picks the next map in the map vote.");
    _addPage("overview", "demos", "Demos",
        "A demo is a recorded run that you can watch in game, to see how a jump is " +
        "done.\n\n" +
        "Type !demo for one of the route you are on: a walkthrough, a speedrun or a run " +
        "with few RPG jumps. Every record under Map records in the Escape menu has a demo " +
        "button too, and !view <player> shows another player's current run.\n\n" +
        "The controls on the right pause, rewind and jump between checkpoints; Escape " +
        "hides them.");
    _addPage("overview", "clips", "Clips",
        "A clip is a short piece of your own play, to keep and share.\n\n" +
        "Type !record before you try: from then on your last 60 seconds are kept. After " +
        "the jump, type !stoprecord, then trim the clip and name it.\n\n" +
        "Your clips and everyone else's are under Clips in the Escape menu. With " +
        "!showclips on, markers show where clips start on the map: walk into one to play " +
        "it.");
    _addPage("overview", "", "Settings and help",
        "Your HUD and graphics are set under HUD settings and GFX settings in the Escape " +
        "menu.\n\n" +
        "Type !help to search every command. The Tutorial button has the lessons, your " +
        "helpers and your tasks, !overview this page set and !changes what is new in this " +
        "release.");
}

// A name in page text, in cyan. Every word gets the colour, so a name that wraps
// onto the next line keeps it there.
_highlight(name)
{
    words = strTok(name, " ");
    highlighted = "";
    for (i = 0; i < words.size; i++)
    {
        if (i > 0)
        {
            highlighted += " ";
        }
        highlighted += "^5" + words[i];
    }
    return highlighted + "^7";
}

// Reads the release note in the format of docs/releases/README.md: "# Title",
// "Version: ...", "Released: ...", then paragraphs, "## " headings and "- " items.
// Returns undefined when the file is missing or its header is invalid, so no
// player is shown a broken note. Builds the "release" page set.
_readReleaseNote(path)
{
    fileHandle = FS_FOpen(path, "read");
    if (!fileHandle)
    {
        return undefined;
    }
    fileLines = [];
    while (fileLines.size < level.guideReleaseNoteMaxLines)
    {
        line = FS_ReadLine(fileHandle);
        if (!isDefined(line))
        {
            break;
        }
        fileLines[fileLines.size] = _withoutCarriageReturn(line);
    }
    FS_FClose(fileHandle);

    release = _parseReleaseHeader(fileLines);
    if (!isDefined(release))
    {
        printf("WARN: " + path + " has no valid release note header; release notes are off\n");
        return undefined;
    }
    noteLines = [];
    noteLines[0] = "Version " + release.version + ", released " + release.released;
    noteLines[1] = "";
    noteLines = _appendReleaseBody(noteLines, fileLines);
    _addReleasePages(release.title, noteLines);
    return release;
}

_withoutCarriageReturn(line)
{
    if (line.size > 0 && line[line.size - 1] == "\r")
    {
        return getSubStr(line, 0, line.size - 1);
    }
    return line;
}

_parseReleaseHeader(fileLines)
{
    titlePrefix = "# ";
    versionPrefix = "Version: ";
    releasedPrefix = "Released: ";
    if (fileLines.size < 3)
    {
        return undefined;
    }
    if (!_startsWith(fileLines[0], titlePrefix) || !_startsWith(fileLines[1], versionPrefix) ||
        !_startsWith(fileLines[2], releasedPrefix))
    {
        return undefined;
    }
    release = spawnStruct();
    release.title = _menuSafeText(getSubStr(fileLines[0], titlePrefix.size));
    release.version = getSubStr(fileLines[1], versionPrefix.size);
    release.released = _menuSafeText(getSubStr(fileLines[2], releasedPrefix.size));
    if (!_isValidVersion(release.version))
    {
        return undefined;
    }
    return release;
}

// The version is stored as a player setting and compared as text, so it must fit
// that setting and contain nothing that could change a stored value.
_isValidVersion(version)
{
    allowedCharacters = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_";
    if (version.size == 0 || version.size > 32)
    {
        return false;
    }
    for (i = 0; i < version.size; i++)
    {
        if (!isSubStr(allowedCharacters, version[i]))
        {
            return false;
        }
    }
    return true;
}

// Turns the note's body into display lines: a paragraph's lines joined and
// wrapped, headings in cyan, list items with their following lines indented.
_appendReleaseBody(noteLines, fileLines)
{
    bulletPrefix = "- ";
    headingPrefix = "## ";
    paragraph = "";
    for (i = 3; i < fileLines.size; i++)
    {
        line = _menuSafeText(fileLines[i]);
        isBlank = strTok(line, " ").size == 0;
        isHeading = _startsWith(line, headingPrefix);
        isBullet = _startsWith(line, bulletPrefix);
        if (paragraph != "" && (isBlank || isHeading || isBullet))
        {
            noteLines = _appendWrapped(noteLines, paragraph, "", "");
            noteLines[noteLines.size] = "";
            paragraph = "";
        }
        if (isBlank)
        {
            continue;
        }
        if (isHeading)
        {
            if (noteLines.size > 0 && noteLines[noteLines.size - 1] != "")
            {
                noteLines[noteLines.size] = "";
            }
            noteLines[noteLines.size] = "^5" + getSubStr(line, headingPrefix.size) + "^7";
            continue;
        }
        if (isBullet)
        {
            noteLines = _appendWrapped(noteLines, getSubStr(line, bulletPrefix.size), "- ", "  ");
            continue;
        }
        if (paragraph != "")
        {
            paragraph += " ";
        }
        paragraph += line;
    }
    if (paragraph != "")
    {
        noteLines = _appendWrapped(noteLines, paragraph, "", "");
    }
    return noteLines;
}

_appendWrapped(noteLines, text, firstPrefix, laterPrefix)
{
    wrapped = openCJ\menus\commands::wrapText(text,
        level.guideWideLineCharacters - firstPrefix.size);
    for (i = 0; i < wrapped.size; i++)
    {
        prefix = laterPrefix;
        if (i == 0)
        {
            prefix = firstPrefix;
        }
        noteLines[noteLines.size] = prefix + wrapped[i];
    }
    return noteLines;
}

// Splits the note into pages of whole lines. A page does not start with a blank line,
// and a heading never ends one: it moves to the next page with what it introduces.
_addReleasePages(title, noteLines)
{
    level.guidePageSets["release"] = [];
    pageLines = [];
    for (i = 0; i < noteLines.size; i++)
    {
        if (pageLines.size == 0 && noteLines[i] == "")
        {
            continue;
        }
        pageLines[pageLines.size] = noteLines[i];
        if (pageLines.size == level.guideLineCount)
        {
            kept = _linesBeforeTrailingHeading(pageLines);
            carried = [];
            for (lineIndex = kept; lineIndex < pageLines.size; lineIndex++)
            {
                if (carried.size > 0 || pageLines[lineIndex] != "")
                {
                    carried[carried.size] = pageLines[lineIndex];
                }
            }
            _addReleasePage(title, _firstLines(pageLines, kept));
            pageLines = carried;
        }
    }
    if (pageLines.size > 0)
    {
        _addReleasePage(title, pageLines);
    }
}

// How many of a full page's lines stay on it: all but a heading at its end and the
// blank lines around it. A page of only headings keeps them all.
_linesBeforeTrailingHeading(pageLines)
{
    kept = pageLines.size;
    while (kept > 0 && (pageLines[kept - 1] == "" || _isReleaseHeading(pageLines[kept - 1])))
    {
        kept--;
    }
    if (kept == 0 || kept == pageLines.size)
    {
        return pageLines.size;
    }
    // Only a heading moves; trailing blank lines alone stay where they are.
    for (lineIndex = kept; lineIndex < pageLines.size; lineIndex++)
    {
        if (_isReleaseHeading(pageLines[lineIndex]))
        {
            return kept;
        }
    }
    return pageLines.size;
}

// Headings are the only note lines with colour codes: _menuSafeText drops "^" from text.
_isReleaseHeading(line)
{
    return _startsWith(line, "^5");
}

_firstLines(lines, count)
{
    first = [];
    for (i = 0; i < count; i++)
    {
        first[first.size] = lines[i];
    }
    return first;
}

_addReleasePage(title, pageLines)
{
    page = spawnStruct();
    page.visual = "";
    page.title = title;
    page.lines = pageLines;
    pages = level.guidePageSets["release"];
    pages[pages.size] = page;
    level.guidePageSets["release"] = pages;
}

// Text from a file becomes a client dvar: quotes, semicolons and backslashes would
// end or split the command that carries it, a "%" arrives as "." and "^" starts a
// colour code. Backticks mark code on the website and are dropped here.
_menuSafeText(text)
{
    safeText = "";
    for (i = 0; i < text.size; i++)
    {
        character = text[i];
        if (character == "\"")
        {
            safeText += "'";
        }
        else if (character == ";")
        {
            safeText += ",";
        }
        else if (character == "%")
        {
            safeText += " percent";
        }
        else if (character == "\\" || character == "^" || character == "`")
        {
            continue;
        }
        else
        {
            safeText += character;
        }
    }
    return safeText;
}

_startsWith(text, prefix)
{
    if (text.size < prefix.size)
    {
        return false;
    }
    return getSubStr(text, 0, prefix.size) == prefix;
}
