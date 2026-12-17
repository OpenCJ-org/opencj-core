#include openCJ\util;

// TODO: set safe FPS somewhere somehow

onInit()
{
    level.allowHaxStr = "allowhax";
    level.allowMixStr = "allowmix";
    underlyingCmd = openCJ\settings::addSettingBool(level.allowHaxStr, false, "Set whether hax fps is allowed. Usage: !hax [on/off]", ::_onSettingAllowHax);
    openCJ\commands_base::addAlias(underlyingCmd, "hax");
    // Players know the mix category as standard; !mix stays for existing binds
    underlyingCmd = openCJ\settings::addSettingBool(level.allowMixStr, true, "Set whether standard fps (250/333) is allowed. Usage: !standard [on/off]", ::_onSettingAllowMix);
    openCJ\commands_base::addAlias(underlyingCmd, "standard");
    openCJ\commands_base::addAlias(underlyingCmd, "mix");
}

onPlayerConnect()
{
    self.allowMix = false;
    self.allowHax = false;
}

onSpawnPlayer()
{
    // Spawning and resuming set the FPS mode again, so report fast frames against it
    self resetFastFrameReports();
    if (reportedFPSDecidesMode())
    {
        // It may be that the player switched to haxFPS while in spectator mode
        self setFPSMode(self getNewFPSModeStrByFPS(self getCurrentFPSMode(), self getCurrentFPS()));
    }
}

// Whether the FPS a client reports, or its averaged frame time, changes a run's FPS
// mode. In CoD4 only the frames the player moved with do, judged by the engine where
// they can change movement (server-ext/opencj_fps_evidence.hpp): a reported value can
// be stale or false, and an average turns a stutter, alt-tab or map change into a
// fake FPS. CoD2 has no frame rules and keeps using the reported FPS.
reportedFPSDecidesMode()
{
    return (getCodVersion() == 2);
}

_onSettingAllowHax(newVal)
{
    if (newVal)
    {
        self.allowHax = true;
    }
}

_onSettingAllowMix(newVal)
{
    if (newVal)
    {
        self.allowMix = true;
    }
}

onRunStarted()
{
    // Start in the most basic FPS mode. Frames that need more raise it (in CoD2 the
    // reported FPS, below).
    self forceFPSMode("125");
    // Start with the player's setting. A detected mode the setting allows updates it.
    self.allowHax = self openCJ\settings::getSetting(level.allowHaxStr);
    self.allowMix = self openCJ\settings::getSetting(level.allowMixStr);

    fps = self _getFPSFromUserInfo();
    if (reportedFPSDecidesMode())
    {
        // Initialize the player's FPS mode
        if(!isDefined(fps))
        {
            self setFPSMode("hax"); // No FPS available, play it safe
        }
        else
        {
            self setFPSMode(self getNewFPSModeStrByFPS(undefined, fps));
        }
    }

    if (!isDefined(fps))
    {
        fps = 1000; // Shown until the client reports its FPS
    }
    self.FPS = fps;
}

onRunRestored()
{
    currentFPSMode = self getCurrentFPSMode();
    isHax = (currentFPSMode == "hax");
    isMix = (currentFPSMode == "mix");
    self.allowHax = self openCJ\settings::getSetting(level.allowHaxStr);
    self.allowMix = self openCJ\settings::getSetting(level.allowMixStr);

    if (isHax && !self.allowHax)
    {
        self openCJ\settings::setSetting(level.allowHaxStr, true);
        self.allowHax = true;
    }
    if ((isHax || isMix) && !self.allowMix)
    {
        self openCJ\settings::setSetting(level.allowMixStr, true);
        self.allowMix = true;
    }
}

_getFPSFromUserInfo()
{
    return intOrUndefined(self getUserInfo("com_maxfps"));
}

onFPSChange(newFPS) // Not called with undefined FPS
{
    if (!isDefined(newFPS))
    {
        // FPS not found in user info
        newFPS = 1000; // Will result in hax
    }

    // FPS did not change
    if (isDefined(self.FPS) && (self.FPS == newFPS))
    {
        return;
    }

    // Let other scripts know that the FPS changed. Do this before changing the FPS mode, because that one might call setSafeFPS which will call onFPSChange as well
    openCJ\events\onFPSChanged::main(newFPS);
    self.FPS = newFPS;

    // Update the FPS mode. This may be accepted or prevented based on user settings.
    if (reportedFPSDecidesMode() && self openCJ\playerRuns::modeDetectionActive())
    {
        self setFPSMode(self getNewFPSModeStrByFPS(self getCurrentFPSMode(), newFPS));
    }
}

// The engine saw frames faster than the run's FPS category allows, even if only for a
// few frames. See server-ext/opencj_fps_evidence.hpp for the rules.
onFastFrames(modeFor125Run, haxForMixRun)
{
    newFPSMode = getFPSModeForFastFrames(self getCurrentFPSMode(), modeFor125Run, haxForMixRun,
                                         self openCJ\tutorial::isTutorialRun());
    if (!isDefined(newFPSMode))
    {
        return;
    }

    // Applies the user's mix/hax settings and never downgrades, like any other change
    self setFPSMode(newFPSMode);
}

// Return the FPS mode that fast frames prove for a run, or undefined to keep it.
// modeFor125Run is "mix", "hax" or undefined: what the frames prove when the run is 125.
// haxForMixRun is true when the frames also prove hax for a mix run. Frames that only
// prove a 125 run faster than 125 are 250/333 frames, which a mix run allows.
getFPSModeForFastFrames(currentFPSMode, modeFor125Run, haxForMixRun, isTutorialRun)
{
    // Old tutorial runs never rank, and their FPS was chosen by the server
    if (isTutorialRun)
    {
        return undefined;
    }

    // CoD2 has its own FPS categories; the engine reports fast frames for CoD4 only
    if (getCodVersion() == 2)
    {
        return undefined;
    }

    if (currentFPSMode == "125")
    {
        return modeFor125Run;
    }

    if ((currentFPSMode == "mix") && haxForMixRun)
    {
        return "hax";
    }

    return undefined;
}

forceFPSMode(newFPSMode) // For example called when restoring a previous load or when FPS is not present in UserInfo
{
    // Fast frames already reported belong to the mode being replaced
    self resetFastFrameReports();
    self _setFPSMode(newFPSMode, true); // force
}

setFPSMode(newFPSMode)
{
    self _setFPSMode(newFPSMode, false); // Don't force
}

_setFPSMode(newFPSMode, forced)
{
    // If player is not ready / no run started, FPS mode will be updated by onRunStarted
    if(!self isPlayerReady() || !self openCJ\playerRuns::hasRunID() ||
       self openCJ\checkpointCreation::isEditing() || self openCJ\demos::isPlayingDemo())
    {
        return;
    }

    if(!forced && !self openCJ\playerRuns::modeDetectionActive())
    {
        return;
    }

    // No hax for CoD2
    if ((getCodVersion() == 2) && (newFPSMode == "hax"))
    {
        newFPSMode = "mix";
    }

    // FPS mode is forced when for example loading back
    if (!isDefined(forced) || !forced)
    {
        // If there was a previous FPS mode set, then let's determine what the new FPS mode should be
        if (isDefined(self.FPSMode))
        {
            // If FPS mode is hax, no new FPS mode can be set 
            if (!self _shouldFPSModeChange(self.FPSMode, newFPSMode))
            {
                // For example, we don't want to change the FPS mode to 125 if the user is now using 125 FPS but was using hax before
                return;
            }
        }
    }

    // Update this run's allowed FPS settings
    if (newFPSMode == "hax")
    {
        self.allowHax = true;
        self.allowMix = true;
    }
    else if (newFPSMode == "mix")
    {
        // Occurs for example on restoring position that did not allow hax. At that point it depends on user settings whether it is allowed or not
        self.allowHax = self openCJ\settings::getSetting(level.allowHaxStr);
        self.allowMix = true;
    }
    else
    {
        // Occurs for example on restoring position that did not allow hax. At that point it depends on user settings whether it is allowed or not
        self.allowHax = self openCJ\settings::getSetting(level.allowHaxStr);
        self.allowMix = self openCJ\settings::getSetting(level.allowMixStr);
    }

    self.FPSMode = newFPSMode;
}

_shouldFPSModeChange(currentFPSMode, newFPSMode)
{
    // Goal: given the current FPS mode and the new FPS, determine if the FPS mode should change
    // Example: 125 -> <haxFps>: mode changes to hax
    // Example: <haxFps> -> 125: mode does not change (because user already used hax)

    if (!isDefined(newFPSMode))
    {
        return false;
    }

    // User's settings may prevent this change
    if (self userSettingsPreventFPSMode(currentFPSMode, newFPSMode))
    {
        return false;
    }

    if (isDefined(currentFPSMode))
    {
        // FPS mode is unchanged
        if (newFPSMode == currentFPSMode)
        {
            return false;
        }

        // Now the tricky part. Goal: never "downgrade" the FPS mode.
        switch(currentFPSMode)
        {
            case "43":  return true; // 43 can only be "upgraded"
            case "76":  return ((newFPSMode == "125") || (newFPSMode == "mix") || (newFPSMode == "hax"));
            case "125": return ((newFPSMode == "mix") || (newFPSMode == "hax"));
            case "250": return ((newFPSMode == "333") || (newFPSMode == "mix"));
            case "333": return ((newFPSMode == "mix") || (newFPSMode == "hax"));
            case "mix": return (newFPSMode == "hax"); // Allow only upgrade from mix->hax
            case "hax": return false; // Never downgrade hax
        }
    }

    return false;
}

userSettingsPreventFPSMode(currentFPSMode, newFPSMode)
{
    // Old tutorial runs never rank. Auto FPS changes the player's FPS on purpose: the run
    // takes the FPS mode of the rates it chooses instead of loading the player back.
    if (self openCJ\tutorial::isTutorialRun() || self openCJ\assists::isSettingFPS())
    {
        return false;
    }

    if (!self openCJ\playerRuns::modeDetectionActive())
    {
        return false;
    }

    if ((newFPSMode != "mix") && (newFPSMode != "hax"))
    {
        // User settings can (currently) only prevent mix or hax
        return false;
    }

    // If current FPS mode was already hax, then the settings don't matter
    if (currentFPSMode == "hax")
    {
        return false;
    }

    // When current FPS mode is mix and we're not switching to hax, settings don't matter either
    if ((currentFPSMode == "mix") && (newFPSMode != "hax"))
    {
        return false;
    }

    fpsTypeStr = "hax";
    fpsTypeLabel = "hax";
    if (newFPSMode == "mix")
    {
        fpsTypeStr = "mix";
        fpsTypeLabel = "standard";
    }

    allowThisFPSMode = undefined;
    if (fpsTypeStr == "hax")
    {
        allowThisFPSMode = self.allowHax;
    }
    else
    {
        allowThisFPSMode = self.allowMix;
    }

    if(!allowThisFPSMode)
    {
        return self _preventFPSModeBySettings(fpsTypeLabel);
    }

    return false; // No prevention
}

// Keep the run out of an FPS mode the player's settings forbid: load back to the
// latest save, or restart the run when there is no save yet. Returns false when
// the saves cannot be read, so the mode must apply to the run.
_preventFPSModeBySettings(fpsTypeLabel)
{
    loadError = self openCJ\savePosition::canLoadError(0);
    if((loadError != level.loadError_none) && (loadError != level.loadError_empty))
    {
        // While the saves are still being read we cannot tell whether there are any,
        // and restarting here could throw away a run that has them.
        self iprintlnbold("^1Detected " + fpsTypeLabel + " fps while your saves were unavailable. "
                          + "This run now counts as " + fpsTypeLabel
                          + "; load an earlier save to undo it");
        return false;
    }

    self iprintln("^5Prevented " + fpsTypeLabel + " fps based on your settings");
    self setSafeFPS();

    // Queue the load instead of acting here: FPS reports arrive between server
    // frames, where respawning the player for a restart crashes the server (R15).
    // A queued load without saves restarts the run (eventHandler::whileAlive), and
    // keeps the same run ID when nothing of the run has been stored yet.
    self openCJ\events\eventHandler::onLoadPositionRequest(0);
    return true;
}

setSafeFPS()
{
    // Attempt to force user's FPS to 125 (safe value)
    self setClientCvar("com_maxfps", 125);
    self clearFPSFilter(); // No sampling over this value
    self onFPSChange(125);
}

getCurrentFPS()
{
    if(!isDefined(self.FPS))
    {
        return 1000; // Don't want to divide by zero...
    }

    return self.FPS;
}

getCurrentFPSMode()
{
    if (!isDefined(self.FPSMode))
    {
        // Not initialized yet
        return "125";
    }

    return self.FPSMode;
}

isMixAllowed()
{
    return (self.FPSMode == "hax" || self.FPSMode == "mix");
}

isHaxAllowed()
{
    return (self.FPSMode == "hax");
}

getShortFPS(fps) // For spectator FPS
{
    switch (fps)
    {
        case 125:  return "1";
        case 142:  return "4";
        case 167:  return "6";
        case 200:  return "0";
        case 250:  return "2";
        case 333:  return "3";
        case 500:  return "5";
        case 1000: return "K";
        default:   return "?";
    }
}

getNewFPSModeStrByFPS(currentFPSMode, newFPS)
{
    // Specific to CoD version
    if (getCodVersion() == 2)
    {
        // Handle the mix specific logic before
        if (isDefined(currentFPSMode))
        {
            newFPSStr = "" + newFPS;
            if (currentFPSMode != newFPSStr)
            {
                // This will work even if current FPS mode is mix
                return "mix";
            }
        }

        switch(newFPS)
        {
            case 43:  return "43";
            case 76:  return "76";
            case 125: return "125";
            case 250: return "250";
            case 333: return "333";
            default:  return "mix";
        }
    }
    else
    {
        switch(newFPS)
        {
            case 125: return "125";
            case 250: return "mix";
            case 333: return "mix";
            default:  return "hax";
        }
    }
}


// Converting back and forth between FPSMode server enum:

FPSModeToInt(str)
{
    if (getCodVersion() == 2)
    {
        switch(str)
        {
            case "43":  return 0;
            case "76":  return 1;
            case "125": return 2;
            case "250": return 3;
            case "333": return 4;
            default: // Fallthrough
            return 5; // Mix
        }
    }
    else
    {
        switch(str)
        {
            case "125": return 2;
            case "mix": return 5;
            default: // Fallthrough
            return 6; // Hax
        }
    }
}

FPSModeToString(val)
{
    switch(val) // fps mode enum in server code
    {
        case 0: return "43";
        case 1: return "76";
        case 2: return "125";
        case 3: return "250";
        case 4: return "333";
        case 5: return "mix";
        default: // Fallthrough
        case 6: return "hax";
    }
}