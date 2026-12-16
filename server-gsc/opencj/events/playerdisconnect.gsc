#include openCJ\util;

main() // Threaded
{
    self openCJ\jumpBuilder::leave(true);
    self openCJ\notifications::onDisconnect();
    self openCJ\showRecords::cancelReads();
    self openCJ\halfBeat::disableCorrection();
    self openCJ\mySQL::cancelMenuReads();
    self openCJ\country::cancelLookup();
    self openCJ\mapBoost::cancel();
    self openCJ\scoreboard::onPlayerDisconnected();
    self openCJ\events\spawnPlayer::cancelPendingSpawn();
    self openCJ\shop::cancelEquipmentRead();
    self openCJ\shop::stopInspect();
    level.playerCount--;
    self openCJ\clips::onDisconnect();
    self openCJ\demos::onDisconnect();
    self openCJ\demoRecording::onDisconnect();
    self savePosition_initClient();
    self openCJ\checkpointCreation::onDisconnect();

    // Call functions that need to use 'self' before the next frame
    self openCJ\commands::onPlayerDisconnect();
    self openCJ\adminUnlock::onPlayerDisconnect();
    self openCJ\mapAudio::onPlayerDisconnect();
    self openCJ\menus\endMapVote::onPlayerDisconnect();
    self stopFollowingMe();
    self openCJ\huds\hudSpectatorList::onPlayerDisconnect();
    self thread openCJ\discord::onPlayerDisconnect();

    // Notify that the player is disconnected. After the next frame ends, player's "self" will really be gone
    self notify("disconnect");
    // Like stock, remove the player right after "disconnect" and before the engine
    // frees it, so map scripts that loop over level.players never reach a gone player.
    self _removeFromLevelPlayers();
    waittillframeend;

    // Call all other functions after the player's self is gone (postDisconnect waits until the next frame)
    // 'self' cannot be used for these functions!
    openCJ\vote::onPlayerDisconnect();
    openCJ\serverList::onPlayerCountChanged();
}

// Keeps the stock level.players list (see maps/mp/gametypes/cj.gsc) in join order without self.
_removeFromLevelPlayers()
{
    remainingPlayers = [];
    for (i = 0; i < level.players.size; i++)
    {
        if (level.players[i] != self)
        {
            remainingPlayers[remainingPlayers.size] = level.players[i];
        }
    }
    level.players = remainingPlayers;
}
