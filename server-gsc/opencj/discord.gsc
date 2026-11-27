// The event numbers in this file must not be changed because they match an enum in opencj_discord.cpp
//    PLAYER_MESSAGE          = 0,
//    MAP_STARTED             = 1,
//    PLAYER_COUNT_CHANGED    = 2,
//    PLAYER_JOINED           = 3,
//    PLAYER_LEFT             = 4,
//    (5 retired: every finished run)
//    PLAYER_RENAMED          = 6,
//    SERVER_RECORD           = 7,
//    (8 retired: every completed challenge)
//    RANK_UP                 = 9,
//    FIRST_ROUTE_FINISH      = 10,
//    MAP_POOL_CHANGED        = 11,
//    MAP_VOTE_PASSED         = 12,
//    SERVER_STARTED          = 13,
//    MODERATION_ACTION       = 14,
//
// Discord is public: tutorial, assisted and tool-assisted (hard TAS) results must never be
// sent. Callers check this before calling the result events below.

#include openCJ\util;

onInit()
{
    level.discordIsConnected = false;

    // To maintain the Discord connection
    thread checkConnection();

    // Keep checking for Discord messages
    thread checkForEvents();
}

_updateVariables()
{
    onMapStart(getCvar("mapname"));
    _onPlayerCountChanged();
}

checkConnection()
{
    while (true)
    {
        // Connection may be lost at any point in time, as such we don't only check if there is no connection
        if (isDefined(discord_Connect()))
        {
            if (!level.discordIsConnected)
            {
                // Wasn't connected before, but now are. Let's send updated values because Discord module may have restarted
                level.discordIsConnected = true;
                _announceServerStartOnce();
                thread _updateVariables();
            }
        }
        else
        {
            level.discordIsConnected = false;
        }
        wait 5; // Doesn't have to be too often
    }
}

// Tell the bridge once per server process that the server has started. Cvars survive map
// changes but not a restart, so a reconnect after a map change or a bridge restart is not
// announced as a server start.
_announceServerStartOnce()
{
    startAnnouncedCvar = "opencj_discord_start_sent";
    if (getCvar(startAnnouncedCvar) != "")
    {
        return;
    }
    discord_onEvent(13, getCvar("mapname"));
    setCvar(startAnnouncedCvar, "1");
}

// Events from game:

onMessage(playerName, message)
{
    // Called from chat.gsc :: onChatMessage
    discord_onEvent(0, playerName, message);
}

onMapStart(mapName)
{
    // Called after every (re)connection, so the bridge also learns the map after it restarts
    discord_onEvent(1, mapName);
}

onPlayerConnect()
{
    // Called from playerconnect :: main()
    _onPlayerCountChanged();
}

onPlayerLogin()
{
    discord_onEvent(3, self.name);
}

onPlayerDisconnect()
{
    // Called from playerdisconnect :: main()
    _onPlayerCountChanged();
    if (self openCJ\login::isLoggedIn())
    {
        // If not logged in, it wouldn't have printed a 'joined the game' event
        discord_onEvent(4, self.name);
    }
}

onPlayerRenamed(oldName, newName)
{
    // Called from playerNames :: _applyName for logged-in players, matching the join message.
    // The bridge posts renames to its moderation channel, not the public one.
    discord_onEvent(6, oldName, newName);
}

onServerRecord(playerName, routeName, categoryLabel, timeMs, rpgCount, improvementText)
{
    // Called from recordNotices :: onRunFinished when a finish beats the server record of its
    // exact category, by time, by RPGs or both; improvementText says which and by how much.
    discord_onEvent(7, playerName, getCvar("mapname"), routeName, categoryLabel,
                    formatTimeString(timeMs, false), rpgCount, improvementText);
}

onRankUp(playerName, newLevel, mapName, challengeLabels)
{
    // Called from challenges :: announceRankUp; challengeLabels lists the challenges of this
    // map that the run completed, so readers see what earned the new level.
    discord_onEvent(9, playerName, newLevel, mapName, challengeLabels);
}

onFirstRouteFinish(playerName, routeName, categoryLabel, timeMs, rpgCount)
{
    // Called from recordNotices :: announceFirstRouteFinish for the first finish of a route.
    discord_onEvent(10, playerName, getCvar("mapname"), routeName, categoryLabel,
                    formatTimeString(timeMs, false), rpgCount);
}

onMapPoolChanged(mapName, wasAdded)
{
    // Called from maps :: onPoolCommand after the database accepted the change.
    poolChange = "removed";
    if (wasAdded)
    {
        poolChange = "added";
    }
    discord_onEvent(11, mapName, poolChange);
}

onMapVotePassed(mapName, voteText)
{
    // The bridge adds voteText to its next map change message when that map loads.
    discord_onEvent(12, mapName, voteText);
}

onModerationAction(moderatorName, actionText, targetName, detailText, reasonText)
{
    // Read as "<moderator> <action> <target> <detail>: <reason>", for example
    // "Admin banned Player for 7 days: cheating". Detail and reason may be empty.
    // The bridge only posts these to its private moderation channel.
    discord_onEvent(14, moderatorName, actionText, targetName, detailText, reasonText);
}

_onPlayerCountChanged()
{
    discord_onEvent(2, level.playerCount);
}

// Events from Discord:

checkForEvents()
{
    level endon("game_ended");
    // Several messages can arrive between polls; showing a few per poll catches up quickly
    // without one burst stalling the server frame.
    maxMessagesPerPoll = 8;
    while(true)
    {
        // Currently only messages arrive from Discord, one line per call
        for (messageIndex = 0; messageIndex < maxMessagesPerPoll; messageIndex++)
        {
            msg = discord_getEvent();
            if (!isDefined(msg))
            {
                break;
            }
            _onDiscordMessage(msg);
        }
        wait .1; // Should be fast enough :-)
    }
}

_onDiscordMessage(msg)
{
    players = getEntArray("player", "classname");
    for (i = 0; i < players.size; i++)
    {
        if (players[i] isPlayerReady(false))
        {
            players[i] sendChatMessage(msg);
        }
    }
}
