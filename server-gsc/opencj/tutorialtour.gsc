#include openCJ\util;

// The tour of the screen: one page per visual helper, after the tutorial lessons in
// tutorial mode and from the tutorial menu. It is the second view of the tutorial
// menu (opencj_tutorialmenu, see its file for why), which stays open for the whole
// tour, and an open menu hides every HUD element that hides in menus, so
// each page shows only its own helper again, with sample values where the helper
// would otherwise be empty, the way the scoreboard shows the bottom HUDs. The
// explanation sits at the top centre, where no helper is drawn.

onInit()
{
    level.tourPages = [];
    _addPage("speedometer", "Speedometer",
        "The number at the bottom is your speed. It is green while you gain speed and red " +
        "while you keep or lose it. Strafe so it stays green.");
    _addPage("fpswheel", "FPS wheel",
        "In the air this strip shows which FPS gains the most speed for each way you could " +
        "look. The line in the middle is where you look now: use the FPS of its colour.");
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
}

_addPage(helper, title, text)
{
    page = spawnStruct();
    page.helper = helper;
    page.title = title;
    page.text = text;
    level.tourPages[level.tourPages.size] = page;
}

onPlayerConnect()
{
    self.tour = spawnStruct();
    self.tour.isOpen = false;
    self.tour.pageIndex = 0;
    // Counted so that run() cannot miss a quick open and close.
    self.tour.openedCount = 0;
    self.tour.closedCount = 0;
    self.tour.shownHuds = [];
}

// True while the tour menu is open; the speedometer and run badges then leave the
// samples the tour shows alone.
isTouring()
{
    return isDefined(self.tour) && self.tour.isOpen;
}

// Opens the tour and waits until it closes. Goes on without it when the menu does
// not report that it opened within the guide's timeout.
run()
{
    self endon("disconnect");
    openedBefore = self.tour.openedCount;
    closedBefore = self.tour.closedCount;
    // The menu sends "tour:begin" on open in this view.
    self setClientCvar("opencj_tutorial_view", 1);
    self openMenu(level.tutorialMenu);
    waitedSeconds = 0;
    while (self.tour.openedCount == openedBefore)
    {
        if (waitedSeconds >= level.guideMenuOpenTimeoutSeconds)
        {
            return;
        }
        wait 0.05;
        waitedSeconds += 0.05;
    }
    while (self.tour.closedCount == closedBefore)
    {
        self waittill("tour_closed");
    }
}

// The end-of-map vote takes over the screen.
onMapEnded()
{
    players = getEntArray("player", "classname");
    for (i = 0; i < players.size; i++)
    {
        if (players[i] isTouring())
        {
            players[i] closeMenu();
        }
    }
}

// Responses of the tutorial menu's tour view, passed on by tutorial.gsc without
// their "tour:" prefix: "begin" when it opens, "next" and "back" from its buttons,
// and the menu's "close" when it closes for any reason.
onMenuResponse(response)
{
    if (response == "begin")
    {
        self.tour.isOpen = true;
        self.tour.openedCount++;
        self.tour.pageIndex = 0;
        self _showPage();
        if (openCJ\events\onMapEnded::hasMapEnded())
        {
            self closeMenu();
        }
        return;
    }
    if (!self.tour.isOpen)
    {
        return;
    }
    if (response == "close")
    {
        self _hideHelper();
        self.tour.isOpen = false;
        self.tour.closedCount++;
        self notify("tour_closed");
        return;
    }
    if (response == "next")
    {
        if (self.tour.pageIndex + 1 >= level.tourPages.size)
        {
            // Closing sends "close", which ends the tour.
            self closeMenu();
            return;
        }
        self.tour.pageIndex++;
        self _showPage();
        return;
    }
    if (response == "back" && self.tour.pageIndex > 0)
    {
        self.tour.pageIndex--;
        self _showPage();
    }
}

_showPage()
{
    self _hideHelper();
    page = level.tourPages[self.tour.pageIndex];
    isLastPage = self.tour.pageIndex + 1 == level.tourPages.size;
    nextText = "Next";
    if (isLastPage)
    {
        nextText = "Done";
    }
    self setClientCvars(
        "opencj_tour_title", page.title,
        "opencj_tour_text", page.text,
        "opencj_tour_step", (self.tour.pageIndex + 1) + " of " + level.tourPages.size,
        "opencj_tour_back", int(self.tour.pageIndex > 0),
        "opencj_tour_next", nextText,
        "opencj_tour_show", page.helper,
        "opencj_tour_ready", 1);
    self _showHelper(page.helper);
}

// Shows one helper while the tour menu is open. HUD elements made visible in menus
// here are remembered, so _hideHelper can hide them in menus again.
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
        self openCJ\huds\hudRunInfo::showIconsForTour();
        icons = getArrayKeys(self.hudRunInfo);
        for (i = 0; i < icons.size; i++)
        {
            if (icons[i] != "status")
            {
                self _showHudInMenu(self.hudRunInfo[icons[i]]);
            }
        }
    }
    // The FPS wheel and jump stats are menu HUDs that check opencj_tour_show
    // themselves; bounce hints stay visible in menus anyway.
}

_showHudInMenu(hud)
{
    if (!isDefined(hud) || !hud.hideWhenInMenu)
    {
        return;
    }
    hud.hideWhenInMenu = false;
    self.tour.shownHuds[self.tour.shownHuds.size] = hud;
}

_hideHelper()
{
    for (i = 0; i < self.tour.shownHuds.size; i++)
    {
        if (isDefined(self.tour.shownHuds[i]))
        {
            self.tour.shownHuds[i].hideWhenInMenu = true;
        }
    }
    self.tour.shownHuds = [];
    if (isDefined(self.hudSpeed) && isDefined(self.hudSpeed["curr"]))
    {
        self.hudSpeed["curr"].alpha = 0;
    }
    self setClientCvars(
        "opencj_tour_show", "",
        "opencj_js_visible", 0);
}

// A jump with three strafes and a bounce, as the panel shows a real one.
_showSampleJumpStats()
{
    self setClientCvars(
        "opencj_js_count", 3,
        "opencj_js_strafes", "3 (avg ",
        "opencj_js_close", ")",
        "opencj_js_eff", 84,
        "opencj_js_s0", 91,
        "opencj_js_s1", 82,
        "opencj_js_s2", 78,
        "opencj_js_s3", -1,
        "opencj_js_s4", -1,
        "opencj_js_s5", -1,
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
