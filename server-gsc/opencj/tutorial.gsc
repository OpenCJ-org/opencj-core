#include openCJ\util;

// The tutorial for new players: a new account is asked on its first spawn
// whether it knows CodJumper, and a player who does not gets the player guide's
// lessons (guide.gsc), which end with the assists menu (assists.gsc). !tutorial
// shows the lessons again.
//
// Tutorial runs: until 2026-12-17 the assists made runs tutorial runs, stored
// with save flag 512 and playerRuns.tutorial = 1. Assisted runs are TAS runs now,
// so no new run becomes a tutorial run, but a run continued from an old tutorial
// save stays one: it never counts for leaderboards, record notices, finish sounds
// or challenges, and is never recorded as a demo or clip.

onInit()
{
    openCJ\commands_base::registerCommand("tutorial",
        "Shows the basics of CodJumper in short lessons, then the assists. Usage: !tutorial",
        ::_onCommandTutorial, 0, 0);

    // New accounts get this switched on; answering the introduction switches it off.
    level.tutorialIntroSettingName = "tutorialintro";
    openCJ\settings::addSettingBool(level.tutorialIntroSettingName, false,
        "Show the beginner introduction (with the tutorial lessons) when you next spawn. " +
        "Usage: !tutorialintro [on/off]", ::_onSettingTutorialIntro);
    level.tutorialIntroMenu = "opencj_tutorial_intro";
    precacheMenu(level.tutorialIntroMenu);
}

onPlayerConnect()
{
    self.tutorialRun = false;
}

isTutorialRun()
{
    return isDefined(self.tutorialRun) && self.tutorialRun;
}

// New runs are never tutorial runs.
onRunCreated()
{
    self.tutorialRun = false;
}

// A load into a run takes the mode of the save's run: an old tutorial run stays
// one. Without a run nothing is recorded, so there is no mode to take.
onSaveLoaded(isTutorialSave)
{
    if (!self openCJ\playerRuns::hasRunID())
    {
        return;
    }
    self.tutorialRun = isTutorialSave;
}

onRunStopped()
{
    self.tutorialRun = false;
}

// Marks a run as a tutorial run in the database before it is finished, so the
// finish can never enter rankings. Returns false if that could not be confirmed;
// the caller must then not record the finish.
markRunAsTutorial(runID)
{
    query = "UPDATE playerRuns SET tutorial = 1" +
            " WHERE runID = " + runID +
            " AND playerID = " + self openCJ\login::getPlayerID();
    stored = self openCJ\mySQL::mysqlAsyncWrite(query, "run:" + runID);
    return isDefined(stored);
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
// for a new player, who then gets the tutorial lessons, "normal" for a player
// who knows the game, or "later" when the popup was closed with Escape: the
// question then comes again on the next connection.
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
            self sendLocalChatMessage("Welcome! !tutorial shows the basics any time.");
            return "normal";
        }
        if (response == "new")
        {
            self _finishIntroduction();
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
