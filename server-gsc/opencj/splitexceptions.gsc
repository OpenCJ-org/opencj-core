#include openCJ\util;

// Exceptions used on the way to a checkpoint that allows them.
//
// A checkpoint's allowance (elevator, old school or double RPG) covers only the way to that
// checkpoint. So every allowed use stays pending until the player reaches the next
// checkpoint: if that is a next checkpoint of the section and allows the exception, the use
// was legal and is forgotten. Ending up anywhere else (another branch of a route split, a
// skipped checkpoint, another route's checkpoint) gives the run the same consequence as
// using the exception where it is not allowed: an ele run, an old school run, or cheating
// for a double RPG.
//
// At a route split the run cannot know yet which branch the player takes, so an exception
// that one of the branches allows may be used there on the same terms.
//
// Saves carry pending uses, so loading a later save cannot drop one; loading a save from
// before the use removes it, like every other run mark.
//
// Exception names are the ones openCJ\checkpoints::allowsException understands.

clear()
{
    self.splitExceptionsPending = [];
}

isPending(exceptionName)
{
    return isDefined(self.splitExceptionsPending) &&
           isDefined(self.splitExceptionsPending[exceptionName]);
}

// Remember an allowed use until the next checkpoint. At a route split, tell the player once
// which branch allows it.
setPending(exceptionName)
{
    if (self isPending(exceptionName))
    {
        return;
    }
    if (!isDefined(self.splitExceptionsPending))
    {
        self clear();
    }
    self.splitExceptionsPending[exceptionName] = true;
    if (!self openCJ\checkpoints::splitAllowsException(exceptionName))
    {
        return;
    }
    self iprintln("^1" + openCJ\checkpoints::exceptionDisplayName(exceptionName) +
                  "^7 is only allowed towards " +
                  self openCJ\checkpoints::splitBranchesAllowing(exceptionName) +
                  ": reach it next, or your run counts it");
}

// Save flag bits for the pending uses; see openCJ\savePosition::onInit.
saveFlags()
{
    flags = 0;
    if (self isPending("ele"))
    {
        flags |= level.saveFlags[level.saveFlagName_pendingEle];
    }
    if (self isPending("os"))
    {
        flags |= level.saveFlags[level.saveFlagName_pendingOldSchool];
    }
    if (self isPending("rpg"))
    {
        flags |= level.saveFlags[level.saveFlagName_pendingDoubleRPG];
    }
    return flags;
}

// A load replaces the pending uses with the save's, without messages: the player already
// saw them when they were made.
onLoadPosition(save)
{
    self clear();
    if ((save.flags & level.saveFlags[level.saveFlagName_pendingEle]) != 0)
    {
        self.splitExceptionsPending["ele"] = true;
    }
    if ((save.flags & level.saveFlags[level.saveFlagName_pendingOldSchool]) != 0)
    {
        self.splitExceptionsPending["os"] = true;
    }
    if ((save.flags & level.saveFlags[level.saveFlagName_pendingDoubleRPG]) != 0)
    {
        self.splitExceptionsPending["rpg"] = true;
    }
}

// Decide every pending use when a checkpoint is reached. Call this before the checkpoint's
// finish or progress is recorded, so a finish already has the right category.
// previousCheckpoint is the checkpoint the player had passed before this contact.
settle(reachedCheckpoint, previousCheckpoint)
{
    if (!isDefined(self.splitExceptionsPending) || self.splitExceptionsPending.size == 0)
    {
        return;
    }
    pendingNames = getArrayKeys(self.splitExceptionsPending);
    self clear();
    // Only a next checkpoint of the section can make the use legal. Skipping it (any%) or
    // landing on another route's checkpoint counts as one that does not allow it.
    reachedBranch = openCJ\checkpoints::nextCheckpointGroup(previousCheckpoint, reachedCheckpoint);
    for (i = 0; i < pendingNames.size; i++)
    {
        if (isDefined(reachedBranch) &&
            openCJ\checkpoints::allowsException(reachedBranch, pendingNames[i]))
        {
            continue;
        }
        self _applyUnallowedUse(pendingNames[i]);
    }
}

// The consequence of each exception used where it is not allowed, as elsewhere in OpenCJ.
_applyUnallowedUse(exceptionName)
{
    switch (exceptionName)
    {
    case "ele":
        self openCJ\elevate::setUsedEle(true);
        self iprintlnbold("Elevator used towards a checkpoint that does not allow it: " +
                          "your run is now an ele run");
        break;
    case "os":
        self openCJ\oldSchool::markRun();
        break;
    case "rpg":
        self iprintlnbold("^1Double rpg detected");
        self openCJ\cheating::setCheating(true);
        break;
    }
}
