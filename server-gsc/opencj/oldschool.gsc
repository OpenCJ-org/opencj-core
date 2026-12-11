#include openCJ\util;

// Old school movement uses the jump height of stock CoD4 old school mode. OpenCJ already
// turns jump slowdown and fall damage off for everyone, so the height is all that differs.
//
// !oldschool has two outcomes. Where the next checkpoint allows old school, or while no
// scored run is being played, it turns on temporary old school: the run is not marked and
// no mode icon is shown. It ends when the next checkpoint no longer allows it, when the run
// is reset or replaced, and when the player goes to spectator. Anywhere else the command
// marks the run as old school. Like TAS, that mark lasts for the rest of the run;
// only loading a save from before it was set removes it. New runs never start marked.

onInit()
{
    // Stock CoD4 old school mode (scr_oldschool) raises jump_height from 39 to 64.
    level.oldSchoolJumpHeight = 64;
    command = openCJ\commands_base::registerCommand("oldschool",
        "Jump as high as in old school mode. Marks your run unless the next checkpoint " +
        "allows old school. Usage: !oldschool [on/off]", ::_onCommand, 0, 1);
    openCJ\commands_base::addAlias(command, "os");
}

onPlayerConnected()
{
    self.oldSchoolRun = false;
    self.oldSchoolTemporary = false;
    self.oldSchoolLoading = false;
    self.oldSchoolMovement = false;
}

// True when the run is marked old school; this decides its category everywhere.
isOldSchoolRun()
{
    return isDefined(self.oldSchoolRun) && self.oldSchoolRun;
}

isTemporaryOldSchool()
{
    return isDefined(self.oldSchoolTemporary) && self.oldSchoolTemporary;
}

// True when the player currently jumps with the old school height.
isOldSchoolActive()
{
    return self isOldSchoolRun() || self isTemporaryOldSchool();
}

// Temporary old school leaves no mark on the run, so it is limited to sections whose next
// checkpoint allows it and to play that is not scored (no run, paused, finished, editor).
isTemporaryAllowed()
{
    if (self.sessionState != "playing")
    {
        return false;
    }
    if (!self openCJ\playerRuns::modeDetectionActive())
    {
        return true;
    }
    return self openCJ\checkpoints::nextAllowsOldSchool() ||
           self openCJ\checkpoints::splitAllowsException("os");
}

// Temporary old school at a route split counts as used until the next checkpoint decides
// whether its branch allowed it (openCJ\splitExceptions).
_notePendingAtSplit()
{
    if (self isTemporaryOldSchool() && self openCJ\playerRuns::modeDetectionActive() &&
        !self openCJ\checkpoints::nextAllowsOldSchool())
    {
        self openCJ\splitExceptions::setPending("os");
    }
}

_onCommand(args)
{
    if (getCodVersion() != 4)
    {
        self sendLocalChatMessage("Old school is not available on this server", true);
        return;
    }
    if (self.sessionState != "playing" || self openCJ\demos::isPlayingDemo())
    {
        self sendLocalChatMessage("Old school can only be used while playing", true);
        return;
    }

    turnOn = !self isOldSchoolActive();
    if (isDefined(args) && args.size > 0)
    {
        if (!isValidBool(args[0]))
        {
            self sendLocalChatMessage("Argument " + args[0] + "^7 is not a bool", true);
            return;
        }
        turnOn = strToBool(args[0]);
    }

    if (!turnOn)
    {
        self _turnOff();
    }
    else if (self isOldSchoolActive())
    {
        self sendLocalChatMessage("Old school is already on");
    }
    else if (self isTemporaryAllowed())
    {
        self.oldSchoolTemporary = true;
        self _updateMovement();
        self iprintln("Old school on until a checkpoint that does not allow it");
        self _notePendingAtSplit();
    }
    else
    {
        self markRun();
    }
}

_turnOff()
{
    if (self isOldSchoolRun())
    {
        self sendLocalChatMessage("Your run is old school. Load a save from before it was turned " +
                                  "on, or reset your run.", true);
        return;
    }
    if (!self isTemporaryOldSchool())
    {
        self sendLocalChatMessage("Old school is already off");
        return;
    }
    self.oldSchoolTemporary = false;
    self _updateMovement();
    self iprintln("Old school off");
}

// Saves made from now on carry the mark, so loading an earlier save is the only way back.
markRun()
{
    self.oldSchoolRun = true;
    self.oldSchoolTemporary = false;
    self _updateMovement();
    runID = self openCJ\playerRuns::getRunID();
    self sendLocalChatMessage("Your run (" + runID + ") is now old school. Load a save from " +
                              "before this, or reset your run, to undo it.");
}

// Loading sets the mark from the save; the caller rechecks temporary old school afterwards.
setOldSchoolRun(value)
{
    self.oldSchoolRun = value;
}

onRunCreated()
{
    // New runs start without old school, even when the previous run had it.
    self.oldSchoolRun = false;
    self.oldSchoolTemporary = false;
    self _updateMovement();
}

onRunStopped()
{
    // Without a run there is nothing the mark could belong to; a restored run loads its save.
    self.oldSchoolRun = false;
    self.oldSchoolTemporary = false;
    self _updateMovement();
}

onSpawnSpectator()
{
    self.oldSchoolTemporary = false;
    self.oldSchoolMovement = false;
}

// The engine forgets a player's own jump height whenever they spawn, so send it again.
onSpawnPlayer()
{
    self _sendJumpHeight();
}

onCheckpointsChanged()
{
    self refresh();
}

onRunResumed()
{
    self refresh();
}

// A load first applies the save's run flags, which can resume a paused run, and only then
// moves to the save's checkpoint. Checking temporary old school in between would use the
// checkpoint from before the load, so the check waits until the load has finished.
beginLoad()
{
    self.oldSchoolLoading = true;
}

onLoadPosition(save)
{
    self.oldSchoolRun = openCJ\savePosition::getUsedOldSchool(save);
    self.oldSchoolLoading = false;
    self refresh();
}

// Recheck everything that can end temporary old school, then apply the resulting height.
refresh()
{
    if (isDefined(self.oldSchoolLoading) && self.oldSchoolLoading)
    {
        return;
    }
    if (self isTemporaryOldSchool() && !self isTemporaryAllowed())
    {
        self.oldSchoolTemporary = false;
        self iprintln("Old school off: the next checkpoint does not allow it");
    }
    self _notePendingAtSplit();
    self _updateMovement();
}

// Send the jump height only when old school movement starts or stops.
_updateMovement()
{
    if (self.sessionState != "playing")
    {
        return;
    }
    active = self isOldSchoolActive();
    if (isDefined(self.oldSchoolMovement) && self.oldSchoolMovement == active)
    {
        return;
    }
    self _sendJumpHeight();
}

// The client predicts jumps with the height it was last sent, so the normal height is sent
// explicitly too: setJumpHeight(0) would restore the server's value but tell the client 0.
_sendJumpHeight()
{
    if (getCodVersion() != 4)
    {
        return;
    }
    active = self isOldSchoolActive();
    jumpHeight = getCvarInt("jump_height");
    if (active)
    {
        jumpHeight = level.oldSchoolJumpHeight;
    }
    self setJumpHeight(jumpHeight);
    self.oldSchoolMovement = active;
}

// Record the run's old school category just before its finish is stored. A finish that was
// already recorded keeps its category, matching runFinished, which never rewrites a finish.
storeFinishCategory(runID, instanceNumber, usedOldSchool)
{
    if (getCodVersion() != 4)
    {
        return true;
    }
    query = "UPDATE playerRuns SET oldschool=" + int(usedOldSchool) +
            " WHERE runID=" + runID +
            " AND instanceNumber=" + instanceNumber +
            " AND finishcpID IS NULL";
    stored = self openCJ\mySQL::mysqlAsyncWrite(query, "run:" + runID);
    return isDefined(stored);
}
