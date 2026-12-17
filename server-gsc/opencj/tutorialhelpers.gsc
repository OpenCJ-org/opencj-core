#include openCJ\util;

// "Your helpers": explains the visual helpers on the screen one at a time, after the
// tutorial lessons in tutorial mode and from the tutorial menu. Its menu
// (opencj_helpers) stays open the whole time, and an open menu hides every HUD
// element that hides in menus, so each page shows only its own helper again, with
// sample values where the helper would otherwise be empty, the way the scoreboard
// shows the bottom HUDs. The explanation sits at the top centre, where no helper is
// drawn.

onInit()
{
    level.helpersMenu = "opencj_helpers";
    precacheMenu(level.helpersMenu);

    level.helperPages = [];
    _addPage("speedometer", "Speedometer",
        "The number at the bottom is your speed. It is green while you gain speed and red " +
        "while you keep or lose it. Strafe so it stays green.");
    _addPage("fpswheel", "FPS wheel",
        "In the air this strip shows which FPS gains the most speed for each way you could " +
        "look. The line in the middle is where you look now: use the FPS of its colour.");
    // In the FPS wheel's place when the wheel is off (_pageAt).
    level.strafeTrainerHelperPage = spawnStruct();
    level.strafeTrainerHelperPage.helper = "strafetrainer";
    level.strafeTrainerHelperPage.title = "Strafe trainer";
    level.strafeTrainerHelperPage.text =
        "In the air a strip under your crosshair shows whether you turn your mouse too slowly " +
        "(orange), right (green) or too fast (red). The word above it says the same.";
    _addPage("jumpstats", "Jump stats",
        "After a jump with a bounce, this panel rates it: how much speed each strafe gained " +
        "(100 is perfect), how you hit the bounce, and the timing of your RPG.");
    _addPage("badges", "Run badges",
        "Bottom left are your run's badges. The first is its FPS category: classic (125 " +
        "only), standard (250 and 333) or hax. The cap means tutorial mode; others mark " +
        "easier modes.");
    _addPage("bouncehints", "Bounce hints",
        "Where the next jump of your route should bounce, a marker floats over the bounce " +
        "in your route's colour. Aim your jump at it.");
    _addPage("tasks", "Task tracker",
        "Top right, in place of the checkpoint records, is your current tutorial task. The " +
        "Tutorial button in the Escape menu lists every task.");
}

_addPage(helper, title, text)
{
    page = spawnStruct();
    page.helper = helper;
    page.title = title;
    page.text = text;
    level.helperPages[level.helperPages.size] = page;
}

onPlayerConnect()
{
    self.helpers = spawnStruct();
    self.helpers.isOpen = false;
    self.helpers.pageIndex = 0;
    // Counted so that run() cannot miss a quick open and close.
    self.helpers.openedCount = 0;
    self.helpers.closedCount = 0;
    self.helpers.shownHuds = [];
}

onPlayerConnected()
{
    self thread _menuResponses();
}

// True while the menu is open; the speedometer and run badges then leave the samples
// it shows alone.
isExplaining()
{
    return isDefined(self.helpers) && self.helpers.isOpen;
}

// Opens the menu and waits until it closes. Goes on without it when the menu does
// not report that it opened within the guide's timeout.
run()
{
    self endon("disconnect");
    openedBefore = self.helpers.openedCount;
    closedBefore = self.helpers.closedCount;
    self openMenu(level.helpersMenu);
    waitedSeconds = 0;
    while (self.helpers.openedCount == openedBefore)
    {
        if (waitedSeconds >= level.guideMenuOpenTimeoutSeconds)
        {
            return;
        }
        wait 0.05;
        waitedSeconds += 0.05;
    }
    while (self.helpers.closedCount == closedBefore)
    {
        self waittill("helpers_closed");
    }
}

// Another guide step replaced this one (guide.gsc): its menu is not on screen.
onReplaced()
{
    if (!self isExplaining())
    {
        return;
    }
    self _hideHelper();
    self.helpers.isOpen = false;
    self.helpers.closedCount++;
}

// The end-of-map vote takes over the screen.
onMapEnded()
{
    players = getEntArray("player", "classname");
    for (i = 0; i < players.size; i++)
    {
        if (players[i] isExplaining())
        {
            players[i] closeMenu();
        }
    }
}

// Responses: "begin" when the menu opens, "next" and "back" from its buttons,
// "close" when it closes for any reason. Anything else is ignored.
_menuResponses()
{
    self endon("disconnect");
    while (true)
    {
        self waittill("menuresponse", menu, response);
        if (toLower(menu) == level.helpersMenu)
        {
            self onMenuResponse(response);
        }
    }
}

onMenuResponse(response)
{
    if (response == "begin")
    {
        self.helpers.isOpen = true;
        self.helpers.openedCount++;
        self.helpers.pageIndex = 0;
        self _showPage();
        if (openCJ\events\onMapEnded::hasMapEnded())
        {
            self closeMenu();
        }
        return;
    }
    if (!self.helpers.isOpen)
    {
        return;
    }
    if (response == "close")
    {
        self _hideHelper();
        self.helpers.isOpen = false;
        self.helpers.closedCount++;
        self notify("helpers_closed");
        return;
    }
    if (response == "next")
    {
        if (self.helpers.pageIndex + 1 >= level.helperPages.size)
        {
            // Closing sends "close", which ends the explanation.
            self closeMenu();
            return;
        }
        self.helpers.pageIndex++;
        self _showPage();
        return;
    }
    if (response == "back" && self.helpers.pageIndex > 0)
    {
        self.helpers.pageIndex--;
        self _showPage();
    }
}

_showPage()
{
    self _hideHelper();
    page = self _pageAt(self.helpers.pageIndex);
    isLastPage = self.helpers.pageIndex + 1 == level.helperPages.size;
    nextText = "Next";
    if (isLastPage)
    {
        nextText = "Done";
    }
    self setClientCvars(
        "opencj_helpers_title", page.title,
        "opencj_helpers_text", page.text,
        "opencj_helpers_step", (self.helpers.pageIndex + 1) + " of " + level.helperPages.size,
        "opencj_helpers_back", int(self.helpers.pageIndex > 0),
        "opencj_helpers_next", nextText,
        "opencj_helpers_show", page.helper,
        "opencj_helpers_ready", 1);
    self _showHelper(page.helper);
}

// Shows one helper while the menu is open. HUD elements made visible in menus here
// are remembered, so _hideHelper can hide them in menus again.
// The FPS wheel and the strafe trainer share one strip, and tutorial mode starts with
// the trainer: the wheel's page explains the trainer unless the wheel is on.
_pageAt(pageIndex)
{
    page = level.helperPages[pageIndex];
    if (page.helper == "fpswheel" && !self.fpsWheelEnabled)
    {
        return level.strafeTrainerHelperPage;
    }
    return page;
}

_showHelper(helper)
{
    if (helper == "speedometer")
    {
        sampleSpeed = 320;
        speed = self.hudSpeed["curr"];
        speed setValue(sampleSpeed);
        // The speedometer's colour while speed rises.
        speed.color = (0.3, 1.0, 0.3);
        speed.alpha = 1;
        self _showHudInMenu(speed);
        return;
    }
    if (helper == "jumpstats")
    {
        self _showSampleJumpStats();
        return;
    }
    if (helper == "badges")
    {
        self openCJ\huds\hudRunInfo::showIconsForExplanation();
        icons = getArrayKeys(self.hudRunInfo);
        for (i = 0; i < icons.size; i++)
        {
            if (icons[i] != "status")
            {
                self _showHudInMenu(self.hudRunInfo[icons[i]]);
            }
        }
    }
    // The FPS wheel, jump stats and the task tracker are menu HUDs that check
    // opencj_helpers_show themselves; bounce hints stay visible in menus anyway.
}

_showHudInMenu(hud)
{
    if (!isDefined(hud) || !hud.hideWhenInMenu)
    {
        return;
    }
    hud.hideWhenInMenu = false;
    self.helpers.shownHuds[self.helpers.shownHuds.size] = hud;
}

_hideHelper()
{
    for (i = 0; i < self.helpers.shownHuds.size; i++)
    {
        if (isDefined(self.helpers.shownHuds[i]))
        {
            self.helpers.shownHuds[i].hideWhenInMenu = true;
        }
    }
    self.helpers.shownHuds = [];
    if (isDefined(self.hudSpeed) && isDefined(self.hudSpeed["curr"]))
    {
        self.hudSpeed["curr"].alpha = 0;
    }
    self setClientCvars(
        "opencj_helpers_show", "",
        "opencj_js_visible", 0);
}

// A jump with three strafes and a bounce, as the panel shows a real one: -2 marks an
// empty strafe slot (jumpstats.gsc report fields).
_showSampleJumpStats()
{
    emptySlot = -2;
    self setClientCvars(
        "opencj_js_count", 3,
        "opencj_js_strafes", "3 (avg ",
        "opencj_js_close", ")",
        "opencj_js_eff", 84,
        "opencj_js_s0", 91,
        "opencj_js_s1", 82,
        "opencj_js_s2", 78,
        "opencj_js_s3", emptySlot,
        "opencj_js_s4", emptySlot,
        "opencj_js_s5", emptySlot,
        "opencj_js_more", "",
        "opencj_js_bounce", 1,
        "opencj_js_bspeed", 312,
        "opencj_js_bangle", 71,
        "opencj_js_bheight", 94,
        "opencj_js_bover", 0,
        "opencj_js_rpg", 0,
        "opencj_js_rpg_band", 0,
        "opencj_js_rpg_text", "",
        "opencj_js_rpg_angle_kind", 0,
        "opencj_js_rpg_angle", "",
        "opencj_js_visible", 1);
}
