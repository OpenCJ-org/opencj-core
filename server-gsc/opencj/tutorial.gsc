#include openCJ\util;

// The tutorial for new players. A new account is asked on its first spawn whether it
// knows CodJumper; a player who does not gets tutorial mode and the player guide's
// lessons (guide.gsc). !tutorial shows the lessons again.
//
// Tutorial mode (the "tutorialmode" setting) only guides: runs stay normal runs and
// count like any other. While it is on, the visual helpers (speedometer, FPS wheel,
// jump stats and bounce hints) are shown whatever their own settings say, the task
// tracker (tutorialtasks.gsc) replaces the run statistics, and the player wears the
// tutorial badge in the run HUD and on the scoreboard. Switching it
// off shows the player's own helper settings again; they are never changed.

onInit()
{
    openCJ\commands_base::registerCommand("tutorial",
        "Shows the basics of CodJumper in short lessons. Usage: !tutorial",
        ::_onCommandTutorial, 0, 0);

    level.tutorialModeSettingName = "tutorialmode";
    openCJ\settings::addSettingBool(level.tutorialModeSettingName, false,
        "Tutorial mode for new players: shows the speedometer, FPS wheel, jump stats and bounce " +
        "hints, and the tutorial badge. Your runs count as normal. Usage: !tutorialmode [on/off]",
        ::_onSettingTutorialMode);

    // New accounts get this switched on; answering the introduction switches it off.
    level.tutorialIntroSettingName = "tutorialintro";
    openCJ\settings::addSettingBool(level.tutorialIntroSettingName, false,
        "Show the beginner introduction (with the tutorial lessons) when you next spawn. " +
        "Usage: !tutorialintro [on/off]", ::_onSettingTutorialIntro);
    level.tutorialIntroMenu = "opencj_tutorial_intro";
    precacheMenu(level.tutorialIntroMenu);
    level.tutorialMenu = "opencj_tutorialmenu";
    precacheMenu(level.tutorialMenu);
}

onPlayerConnect()
{
    self.tutorialModeChanging = undefined;
}

onPlayerConnected()
{
    self thread _tutorialMenuResponses();
}

// The tutorial menu (Tutorial button of the Escape menu). Responses: "begin" when it
// opens, "mode:0" and "mode:1" from its switch, "lessons" and "helpers" from its
// buttons, and "task:lesson", "task:skip" and "task:reset" for the tasks
// (tutorialtasks.gsc). Anything else is ignored.
_tutorialMenuResponses()
{
    self endon("disconnect");
    while (true)
    {
        self waittill("menuresponse", menu, response);
        if (toLower(menu) == level.tutorialMenu)
        {
            self _onTutorialMenuResponse(response);
        }
    }
}

_onTutorialMenuResponse(response)
{
    if (!self openCJ\settings::areSettingsLoaded())
    {
        return;
    }
    taskPrefix = "task:";
    if (response.size > taskPrefix.size && getSubStr(response, 0, taskPrefix.size) == taskPrefix)
    {
        self openCJ\tutorialTasks::onMenuResponse(getSubStr(response, taskPrefix.size));
        return;
    }
    if (response == "mode:0" || response == "mode:1")
    {
        self setTutorialMode(response == "mode:1");
    }
    else if (response == "lessons")
    {
        self closeMenus();
        self openCJ\guide::startTutorialLessons();
        return;
    }
    else if (response == "helpers")
    {
        self closeMenus();
        self openCJ\guide::startHelpers();
        return;
    }
    else if (response != "begin")
    {
        return;
    }
    self setClientCvar("opencj_tutorial_mode", self isTutorialMode());
    self openCJ\tutorialTasks::publishMenu();
    self setClientCvar("opencj_tutorial_ready", 1);
}

// Closes the tutorial menu and the Escape menu under it, before the guide opens.
closeMenus()
{
    self closeInGameMenu();
    self closeMenu();
}

// Whether tutorial mode is on. While the setting changes, its update function runs
// before the settings store the new value, so the value being set is used.
isTutorialMode()
{
    if (isDefined(self.tutorialModeChanging))
    {
        return self.tutorialModeChanging;
    }
    if (!isDefined(self.settingValues))
    {
        return false;
    }
    enabled = self.settingValues[level.tutorialModeSettingName];
    return isDefined(enabled) && enabled;
}

// Whether a visual helper is shown: its own setting, or tutorial mode. Undefined
// settings (still loading) count as off.
showsHelper(ownSetting)
{
    if (isDefined(ownSetting) && ownSetting)
    {
        return true;
    }
    return self isTutorialMode();
}

// Also runs when the stored settings are applied after login.
_onSettingTutorialMode(enabled)
{
    self.tutorialModeChanging = enabled;
    self _applyHelpers();
    if (enabled)
    {
        self openCJ\tutorialTasks::onTutorialModeOn();
    }
    else
    {
        self openCJ\tutorialTasks::onTutorialModeOff();
    }
    self.tutorialModeChanging = undefined;
}

// Each helper applies its own setting again, which now includes tutorial mode.
_applyHelpers()
{
    self openCJ\huds\hudSpeedometer::applySetting();
    self openCJ\huds\hudFpsWheel::applySetting();
    self openCJ\jumpStats::applySetting();
    self openCJ\bounceHints::applySetting();
}

// Switches tutorial mode by script (the introduction and the tutorial menu).
setTutorialMode(enabled)
{
    if (self isTutorialMode() == enabled)
    {
        return;
    }
    self openCJ\settings::setSettingByScript(level.tutorialModeSettingName, enabled);
}

_onCommandTutorial(arguments)
{
    self openCJ\guide::startTutorialLessons();
}

// A brand-new account is asked whether it knows CodJumper on its first spawn.
onNewAccount()
{
    self openCJ\settings::setSettingByScript(level.tutorialIntroSettingName, true);
}

// Switching the introduction on (also with !tutorialintro) shows it on the next spawn.
_onSettingTutorialIntro(showIntroduction)
{
    if (showIntroduction)
    {
        self openCJ\guide::onIntroductionRequested();
    }
}

// The question is pending until it is answered; guide.gsc asks it on a spawn.
isIntroductionPending()
{
    return self openCJ\settings::getSetting(level.tutorialIntroSettingName);
}

// Asks "familiar with CodJumper?" and waits for the answer. Returns "lessons"
// for a new player, who then gets tutorial mode and the lessons, "normal" for a
// player who knows the game, or "later" when the popup was closed with Escape:
// the question then comes again on the next connection.
askIntroduction()
{
    self endon("disconnect");
    self openMenu(level.tutorialIntroMenu);

    while (true)
    {
        self waittill("menuresponse", menu, response);
        if (menu != level.tutorialIntroMenu)
        {
            continue;
        }
        if (response == "familiar")
        {
            self _finishIntroduction();
            self sendLocalChatMessage("Welcome! The Tutorial button in the Escape menu has the " +
                                      "basics any time.");
            return "normal";
        }
        if (response == "new")
        {
            self _finishIntroduction();
            self setTutorialMode(true);
            return "lessons";
        }
        if (response == "later")
        {
            return "later";
        }
    }
}

_finishIntroduction()
{
    self openCJ\settings::setSettingByScript(level.tutorialIntroSettingName, false);
}
