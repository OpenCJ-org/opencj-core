main()
{
    // This event is the 'safe' version of 'onTimeLimitReached'. It is only called once when end map vote starts.
    level.mapEnded = true;
    // Before the vote opens, so it closes the guide and not the vote.
    openCJ\guide::onMapEnded();
    openCJ\tutorialHelpers::onMapEnded();
    level thread openCJ\menus\endMapVote::holdPlayersInVote();
}

// True from the start of the end-of-map vote until the next map loads. In that
// time the map's runs are closed, so that nothing changes them while the server
// is about to leave the map: chat and all commands except the vote are refused
// (events\playerCommand), queued saves, loads and respawns are dropped
// (events\eventHandler), every run counts as paused (playerRuns), and players are
// kept frozen in front of the vote (menus\endMapVote).
hasMapEnded()
{
    return isDefined(level.mapEnded) && level.mapEnded;
}
