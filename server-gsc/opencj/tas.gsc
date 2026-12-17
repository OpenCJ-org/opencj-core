#include openCJ\util;

// TAS (tool-assisted) runs are one category for every run made with a bot or another input
// tool. !tas marks the current run; !tas auto also marks every run the player starts, restores
// or loads until !tas off. The assists (assists.gsc) play inputs for the player, so while any of
// them is on they mark runs like auto. Like old school, the mark lasts for the rest of the run:
// only loading a save from before it was set removes it, and with auto or an assist on every
// load marks again.
// The mark is stored as save flag 256, demo and challenge mode bit 8 and the playerRuns and
// checkpointStatistics column hardTAS, which keeps its name from when TAS was called hard TAS.

onInit()
{
    level.tasAutoSettingName = "tasauto";
    command = openCJ\commands_base::registerCommand("tas",
        "Mark your current run as TAS (tool-assisted). auto also marks every run you start " +
        "or load, until !tas off. Usage: !tas [on/auto/off]", ::_onCommand, 0, 1);
    openCJ\commands_base::addAlias(command, "hardtas");
    // Stored like other settings, so auto stays on across maps and reconnects.
    openCJ\settings::addSettingBool(level.tasAutoSettingName, false,
        "Mark every run you start or load as TAS. Usage: !tasauto [on/off]", ::_onAutoSettingChanged);
}

// True when the current run is marked TAS; this decides its category everywhere.
isTASRun()
{
    return isDefined(self.tasRun) && self.tasRun;
}

setTASRun(isMarked)
{
    self.tasRun = isMarked;
}

isAutoTASOn()
{
    return self openCJ\settings::getSetting(level.tasAutoSettingName);
}

// TAS auto and the assists both mark every run the player starts, restores or loads.
_marksEveryRun()
{
    // Undefined until the stored settings are loaded.
    autoTAS = self isAutoTASOn();
    if(isDefined(autoTAS) && autoTAS)
    {
        return true;
    }
    return self openCJ\assists::isAnyAssistOn();
}

onRunCreated()
{
    self.tasRun = self _marksEveryRun();
}

// A restore also loads the run's last save, and that load applies auto. When the save could
// not be loaded, no load runs, so auto has to mark the restored run here.
onRunRestored()
{
    if(self _marksEveryRun())
    {
        self.tasRun = true;
    }
}

// The mark a load gives the run: the save's own mark, or always TAS while auto or an assist
// is on.
isTASAfterLoad(saveWasTAS)
{
    return saveWasTAS || self _marksEveryRun();
}

// TAS launchers repeat !tas and !tas auto to keep every run marked, so outcomes that change
// nothing (not in a scored run, already marked, auto already on) stay silent instead of
// filling the chat.
_onCommand(args)
{
    action = "on";
    if(isDefined(args) && (args.size > 0))
    {
        action = toLower(args[0]);
    }

    if(action == "auto")
    {
        self _turnAutoOn();
        return;
    }

    if(!isValidBool(action))
    {
        self sendLocalChatMessage("Unknown option " + args[0] + "^7. Usage: !tas [on/auto/off]", true);
        return;
    }

    if(strToBool(action))
    {
        if(self _markCurrentRun())
        {
            self sendLocalChatMessage("Your current run (" + self openCJ\playerRuns::getRunID() +
                                      ") has now been marked as TAS.");
        }
        return;
    }

    self _turnAutoOff();
}

_turnAutoOn()
{
    if(self isAutoTASOn())
    {
        // Repeated by a launcher: new and loaded runs are marked already, so only the
        // current run may still need it. Rewriting the stored setting would change nothing.
        self _markRunForAuto();
        return;
    }

    // The setting's update function marks the current run.
    self openCJ\settings::setSettingByScript(level.tasAutoSettingName, "1");
    self sendLocalChatMessage("TAS auto is on: every run you start or load is marked as TAS. " +
                              "!tas off stops it.");
}

// A mark cannot be removed, so off only stops auto. A launcher may send off too, so it is
// silent when auto was already off and the run is not marked.
_turnAutoOff()
{
    wasAutoOn = self isAutoTASOn();
    if(wasAutoOn)
    {
        self openCJ\settings::setSettingByScript(level.tasAutoSettingName, "0");
    }

    if(self openCJ\assists::isAnyAssistOn())
    {
        self sendLocalChatMessage("TAS auto is off, but your assists still make every run a TAS " +
                                  "run (!assists off).");
    }
    else if(self isTASRun())
    {
        self sendLocalChatMessage("TAS auto is off. Your current run stays TAS; load a save from " +
                                  "before it was marked or start a new run to play without TAS.");
    }
    else if(wasAutoOn)
    {
        self sendLocalChatMessage("TAS auto is off.");
    }
}

// Runs for !tasauto, for !tas auto and off, and once when the stored settings are applied
// after login.
_onAutoSettingChanged(isAutoOn)
{
    if(isAutoOn)
    {
        self _markRunForAuto();
    }
}

// Called when an assist is switched on, also when the stored settings are applied after login.
markRunForAssists()
{
    self _markRunForAuto();
}

// Unlike !tas, auto also marks a run that is paused or watched from spectator: a spectator
// can return to the run without loading, and a load marks it again anyway.
_markRunForAuto()
{
    if(self openCJ\playerRuns::hasRunID() && !self openCJ\playerRuns::isRunFinished())
    {
        self.tasRun = true;
    }
}

// Marks the run being played and returns true when it was not marked before. Runs that are
// not being scored (paused, finished, in the editor, during a demo) are left alone, because
// the load that resumes them would take the mark from the save again.
_markCurrentRun()
{
    if(!self openCJ\playerRuns::modeDetectionActive() || self isTASRun())
    {
        return false;
    }

    self.tasRun = true;
    return true;
}
