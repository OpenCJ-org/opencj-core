#include openCJ\util;

hasAnyPct()
{
    if (isDefined(self.anyPct))
    {
        return self.anyPct;
    }
    return false;
}

setAnyPct(value)
{
    wasAnyPct = self hasAnyPct();
    self.anyPct = value;
    if (value && !wasAnyPct)
    {
        self openCJ\tutorialTasks::onAnyPct();
    }
}

onRunCreated()
{
    // New run started, all any% things are not relevant anymore
    self.anyPct = false;
}

onRunRestored()
{
    // onRunRestored is called after loading, so the loading will have already set this variable properly
}
