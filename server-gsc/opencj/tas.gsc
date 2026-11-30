#include openCJ\util;

onInit()
{
    cmd = openCJ\commands_base::registerCommand("hardtas", "Used to set current run as hard TAS (bot). Usage: !hardtas [on/off]", ::_onCommandHardTAS, 0, 1);

    // TODO: soft TAS
}

// TAS launchers repeat !hardtas to keep every run marked, so the outcomes that change
// nothing (not in a run, or already marked) stay silent instead of filling the chat.
_onCommandHardTAS(args)
{
    if (!self openCJ\playerRuns::modeDetectionActive())
    {
        return;
    }

    wasEnabled = self hasHardTAS();
    shouldEnable = false;
    if(!isDefined(args) || (args.size == 0))
    {
        shouldEnable = !wasEnabled;
    }
    else
    {
        if(!isValidBool(args[0]))
        {
            self sendLocalChatMessage("Argument " + args[0] + "^7 is not a bool", true);
            return;
        }
        shouldEnable = strToBool(args[0]);
    }

    if(shouldEnable && !wasEnabled)
    {
        self setHardTAS(true);
        runID = self openCJ\playerRuns::getRunID();
        self sendLocalChatMessage("Your current run (" + runID + ") has now been marked as hard TAS.");
    }

    // Hard TAS cannot be removed from a run; a new run starts without it.
}

hasHardTAS()
{
    if (!isDefined(self.hardTAS))
    {
        return false;
    }
    return self.hardTAS;
}

setHardTAS(value)
{
    self.hardTAS = value;
}

onRunCreated()
{
    // New run started, all TAS things are not relevant anymore
    self.hardTAS = false;
}

onRunRestored()
{
    // onRunRestored is called after loading, so the loading will have already set this variable properly
}
