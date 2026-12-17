#include openCJ\util;

main() // Threaded
{
    level.playerCount++;
    self.isFullyConnected = false;
    self.connectionStepsDone = false;
    self openCJ\scoreboard::onPlayerConnecting();
    self.isFirstSpawn = true;

    // Note: only add functions here if it makes sense to call them before the player is really connected

    self openCJ\settings::onPlayerConnect();
    self openCJ\statistics::onPlayerConnect(); // Needs to be before hudStatistics
    self openCJ\playerRuns::onPlayerConnect();
    // Unranked players can save and load positions before visiting a checkpoint.
    self openCJ\checkpoints::resetPlayerCheckpointsToStart();
    self openCJ\checkpointPointers::onPlayerConnect();
    self openCJ\bounceHints::onPlayerConnect();
    self openCJ\showRecords::onPlayerConnect();
    self openCJ\country::onPlayerConnect();
    self openCJ\noclip::onPlayerConnect();
    self openCJ\huds\base::onPlayerConnect();
    self openCJ\huds\hudOnScreenKeyboard::onPlayerConnect();
    self openCJ\huds\hudGrenadeTimers::onPlayerConnect();
    self openCJ\huds\hudFps::onPlayerConnect();
    self openCJ\huds\hudFpsHistory::onPlayerConnect();
    self openCJ\huds\hudJumpSlowdown::onPlayerConnect();
    self openCJ\huds\hudSpeedometer::onPlayerConnect();
    self openCJ\huds\hudFpsWheel::onPlayerConnect();
    self openCJ\huds\hudStrafeTrainer::onPlayerConnect();
    self openCJ\huds\hudProgressBar::onPlayerConnect();
    self openCJ\huds\hudPosition::onPlayerConnect();
    self openCJ\huds\hudTimeLimit::onPlayerConnect();
    self openCJ\huds\hudRunInfo::onPlayerConnect();
    self openCJ\events\onGroundChanged::onPlayerConnect();
    self openCJ\demos::onPlayerConnect();
    self openCJ\playerNames::onPlayerConnect();
    self openCJ\chat::onPlayerConnect();
    self openCJ\playerCollision::onPlayerConnect();
    self openCJ\playTime::onPlayerConnect();
    self openCJ\events\eventHandler::onConnect();
    self openCJ\fps::onPlayerConnect();
    self openCJ\tutorial::onPlayerConnect();
    self openCJ\tutorialHelpers::onPlayerConnect();
    self openCJ\tutorialTasks::onPlayerConnect();
    self openCJ\assists::onPlayerConnect();
    self openCJ\guide::onPlayerConnect();

    level thread openCJ\discord::onPlayerConnect();
    openCJ\loadingScreen::onPlayerConnect();

    self player_onconnect();

    self thread _dummy();
    self waittill("begin");

    level notify("connected", self);
    // Stock adds the player to level.players here, after "connected", for map scripts.
    // A player who left after "begin" but before this thread resumed is already gone;
    // listing it would make map loops over level.players fail on a removed entity.
    if (isDefined(self))
    {
        level.players[level.players.size] = self;
    }

    self openCJ\events\playerConnected::main();
}

_dummy()
{
    waittillframeend;
    if(isDefined(self))
        level notify("connecting", self);
}