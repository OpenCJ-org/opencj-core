#include openCJ\util;

onInit()
{
    underlyingCmd = openCJ\settings::addSettingBool("allowhalfbeat", false, "Allow the use of halfbeat in your runs", ::_onSettingHalfBeat);
    openCJ\commands_base::addAlias(underlyingCmd, "halfbeat");
}

_onSettingHalfBeat(newVal)
{
    if (!newVal && self.allowHalfBeat && self openCJ\playerRuns::hasRunStarted())
    {
        self sendLocalChatMessage("Your run allows halfbeat, so load back or !reset your run", true);
    }
    else
    {
        self.allowHalfBeat = newVal;
        self resetTracking();
    }
}

onPlayerConnected()
{
    self.allowHalfBeat = false;
    self.hbMessagePrinted = false;
    self disableCorrection();
    self.hbLastLimitedJump = 0;
    thread _detectHalfBeat();
}

onLoadPosition()
{
    self resetTracking();
}

onRunStarted()
{
    self.allowHalfBeat = self openCJ\settings::getSetting("allowhalfbeat");
    self resetTracking();
}

onRunRestored()
{
    // The load position that occurs will properly set whether or not halfbeat is allowed
    self resetTracking();
}

isHalfBeatAllowed()
{
    return self.allowHalfBeat;
}

setAllowHalfBeat(val)
{
    // If saved position allowed halfbeat, it'll be enforced
    self.allowHalfBeat = val;
    self resetTracking();
}

// Detection and correction now run at the engine's air-acceleration step.
// This lightweight loop synchronizes run policy and reports the first jump in
// which the limit removed enough speed to matter.
syncPolicy()
{
    enabled = self isPlayerReady(true) && self openCJ\playerRuns::modeDetectionActive() &&
              !self isHalfBeatAllowed();
    if(!isDefined(self.hbCorrectionEnabled) || self.hbCorrectionEnabled != enabled)
    {
        self setHalfbeatCorrection(int(enabled));
        self.hbCorrectionEnabled = enabled;
    }
}

disableCorrection()
{
    self setHalfbeatCorrection(0);
    self.hbCorrectionEnabled = false;
    self resetStrafeTracking();
}

resetTracking()
{
    self.hbMessagePrinted = false;
    self resetStrafeTracking();
    self.hbLastLimitedJump = self limitedJumpCount();
    self syncPolicy();
}

_detectHalfBeat()
{
    self endon("disconnect");
    policyIntervalSeconds = 0.05;
    while(true)
    {
        self syncPolicy();
        currentLimitedJumpCount = self limitedJumpCount();
        if(isDefined(self.hbLastLimitedJump) && currentLimitedJumpCount > self.hbLastLimitedJump &&
           !self.hbMessagePrinted)
        {
            self iprintln("Limited halfbeat acceleration (^5!allowhalfbeat^7)");
            self.hbMessagePrinted = true;
        }
        self.hbLastLimitedJump = currentLimitedJumpCount;
        wait policyIntervalSeconds;
    }
}

// Jumps in which the engine's limit removed enough speed to change the result.
// Smaller corrections (a key overlap at a fullbeat switch) are still applied
// but not reported. The native result also contains the correction count,
// removed speed and phase direction; this loop needs only the jump count.
limitedJumpCount()
{
    limitedJumpCountIndex = 3;
    stats = self getHalfbeatStats();
    return stats[limitedJumpCountIndex];
}
