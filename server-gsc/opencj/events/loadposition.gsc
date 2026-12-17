#include openCJ\util;

main(backwardsCount)
{
    self openCJ\mapBoost::cancel();
    self openCJ\shop::stopInspect();
    if (self openCJ\checkpointCreation::isEditing())
    {
        return self openCJ\checkpointCreation::loadPosition(backwardsCount);
    }
    if (self.sessionState != "playing")
    {
        return;
    }

    if(!self openCJ\login::isLoggedIn())
    {
        return undefined;
    }

    save = self openCJ\savePosition::getSavedPosition(backwardsCount);
    if (!isDefined(save))
    {
        self iprintln("^1Could not load position");
        return undefined;
    }

    // Noclip holds the player on an anchor and marked the run as cheating. A clean
    // save clears that mark below, so noclip must end here or the player could
    // keep flying in a run that counts. The native teleport further down already
    // unlinks the player, but it leaves the script's noclip state behind.
    self openCJ\noclip::disableNoclip();

    if(getCodVersion() == 4)
    {
        giveRPG = (self openCJ\settings::getSetting("rpgonload") && self openCJ\savePosition::hasRPG(save)) || openCJ\weapons::isRPG(self getCurrentWeapon());
    }
    else
    {
        giveRPG = false;
        self openCJ\playTime::addTimeUntil(getTime() + (int(self getJumpSlowdownTimer() / 50) * 50)); //todo: make this flag-specific since disabling jump_slowdown should not give this delay, might already work baked-in to the function though
    }

    // Before anything moves the player, so the jump shows as it was.
    self openCJ\jumpStats::onLoadPosition();

    // Old school waits until the load has also moved the player's checkpoint
    self openCJ\oldSchool::beginLoad();

    // Cheating
    wasCheating = self openCJ\cheating::isCheating();
    if(wasCheating && !openCJ\savePosition::isCheating(save))
    {
        self openCJ\cheating::setCheating(false);
    }
    else if(!wasCheating && openCJ\savePosition::isCheating(save))
    {
        self openCJ\cheating::setCheating(true);
    }

    // Set speed mode
    self openCJ\speedMode::setSpeedModeEver(openCJ\savePosition::hasSpeedModeEver(save));
    self openCJ\speedMode::setSpeedMode(openCJ\savePosition::hasSpeedModeNow(save));

    // Set elevator
    self openCJ\elevate::setUsedEle(openCJ\savePosition::getFlagUsedEle(save));
    // Exceptions used at a route split and not yet decided
    self openCJ\splitExceptions::onLoadPosition(save);
    // Set allow halfbeat. Don't want to put it back to non-halfbeat if player didn't save but still allows halfbeat
    self openCJ\halfBeat::setAllowHalfBeat(openCJ\savePosition::getFlagAllowHalfBeat(save) || self openCJ\settings::getSetting("allowhalfbeat"));

    // Set TAS: the save's mark, or always while TAS auto or an assist is on
    self openCJ\tas::setTASRun(self openCJ\tas::isTASAfterLoad(openCJ\savePosition::getUsedTAS(save)));
    // Old tutorial runs: a save belongs to one run, so it carries that run's mode
    self openCJ\tutorial::onSaveLoaded(openCJ\savePosition::isTutorialRun(save));
    self openCJ\assists::onSaveLoaded();
    // Set any%
    self openCJ\anyPct::setAnyPct(openCJ\savePosition::getUsedAnyPct(save));

    // Set origin and angles
    self openCJ\mapBoost::cancel();
    self setoriginandangles(save.origin, save.angles);

    self openCJ\statistics::setExplosiveJumps(save.explosiveJumps);
    self openCJ\statistics::setDoubleExplosives(save.doubleExplosives);
    self openCJ\statistics::onLoadPosition();
    self openCJ\checkpoints::onLoadPosition();
    self openCJ\halfBeat::onLoadPosition();
    self openCJ\huds\hudSpeedometer::onLoadPosition();
    self openCJ\huds\hudFpsWheel::onLoadPosition();
    self openCJ\huds\hudStrafeTrainer::onLoadPosition();

    // The run continues in the save's FPS mode. In CoD4 the engine judges the frames
    // after the load like any others, so a player who still plays at a faster FPS is
    // caught on the first frames that can change movement.
    self openCJ\fps::forceFPSMode(save.FPSMode);
    if (openCJ\fps::reportedFPSDecidesMode())
    {
        // CoD2: the FPS mode also depends on the user's current FPS, so that loading
        // with hax cannot keep mix. A setting that disallows the FPS loads back again.
        currFPS = self openCJ\fps::getCurrentFPS();
        self openCJ\fps::setFPSMode(self openCJ\fps::getNewFPSModeStrByFPS(save.FPSMode, currFPS));
    }

    self openCJ\events\spawnPlayer::setSharedSpawnVars(giveRPG, false);
    self openCJ\savePosition::printLoadSuccess();
    
    self openCJ\huds\hudFpsHistory::onLoaded();
    self thread openCJ\checkpoints::updateCheckpointsForPlayer(save.checkpointID); // This may take a bit of computational time, so let it run in background
    // The update above does not wait, so the save's checkpoint is already current here
    self openCJ\oldSchool::onLoadPosition(save);
    self openCJ\demoRecording::onLoaded(save.saveNum);
    self openCJ\clips::onLoaded();
    return save.saveNum;
}