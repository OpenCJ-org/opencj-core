#include openCJ\util;

onInit()
{
    thread _getMessages();
    thread _pruneOldMessages();
    cmd = openCJ\commands_base::registerCommand("pm", "Send a pm to a player. Usage: !pm [player] [message]", ::_onCommandPM, 2, undefined);
    openCJ\commands_base::addAlias(cmd, "whisper");
    openCJ\commands_base::addAlias(cmd, "message");
    openCJ\commands_base::registerCommand("mute", "Mute a player. Usage: !mute [player] [time]. Time is optional and formatted in either [m]inutes, [h]ours or [d]ays", ::_onCommandmute, 1, 2, "mute");
    openCJ\commands_base::registerCommand("unmute", "Unmute a player. Usage: !unmute [player]", ::_onCommandUnmute, 1, 1, "mute");
    cmd = openCJ\commands_base::registerCommand("ignore", "Temporarily ignore a specific player until map change. Usage: !ignore <playerName|playerId>", ::_onCommandIgnore, 1, 1);
    openCJ\commands_base::addAlias(cmd, "tignore");
    cmd = openCJ\commands_base::registerCommand("pignore", "Permanently ignore a specific player. Usage: !pignore <playerName|playerId>", ::_onCommandPermIgnore, 1, 1);

    cmd = openCJ\commands_base::registerCommand("unignore", "Unignore a player, regardless of whether the ignore was temporary or permanent. Usage: !unignore <playerName|playerId>", ::_onCommandUnIgnore, 1, 1);
}

_onCommandIgnore(args)
{
    // !ignore <playerName>
    player = findPlayerByArg(args[0]);
    if(!isDefined(player))
    {
        self sendLocalChatMessage("Player " + args[0] + "^7 not found", true);
        return;
    }
    
    if(player == self)
    {
        self sendLocalChatMessage("Cannot ignore self", true);
        return;
    }
    if(self isIgnoring(player))
    {
        self sendLocalChatMessage("Already ignoring " + player.name, true);
        return;
    }
    self addToIgnoreList(player openCJ\login::getPlayerID());
    self sendLocalChatMessage("Ignoring " + player.name, false);
}

_onCommandPermIgnore(args)
{
    // !pignore <playerName>
    player = findPlayerByArg(args[0]);
    if(!isDefined(player))
    {
        self sendLocalChatMessage("Player " + args[0] + "^7 not found", true);
        return;
    }
    
    if(player == self)
    {
        self sendLocalChatMessage("Cannot ignore self", true);
        return;
    }
    ignoreID = player openCJ\login::getPlayerID();
    if(!self isIgnoring(player))
    {
        self addToIgnoreList(ignoreID);
    }
    self sendLocalChatMessage("Permanently ignoring " + player.name, false);
    self thread openCJ\mySQL::mysqlAsyncQueryNosave("INSERT IGNORE INTO playerIgnore (playerID, ignoreID) VALUES (" + self openCJ\login::getPlayerID() + ", " + ignoreID + ")");
}

_onCommandUnIgnore(args)
{
    // !pignore <playerName>
    player = findPlayerByArg(args[0]);
    if(!isDefined(player))
    {
        self sendLocalChatMessage("Player " + args[0] + "^7 not found", true);
        return;
    }
    
    if(player == self)
    {
        self sendLocalChatMessage("Cannot unignore self", true);
        return;
    }
    ignoreID = player openCJ\login::getPlayerID();
    if(self isIgnoring(player))
    {
        self removeFromIgnoreList(ignoreID);
        self sendLocalChatMessage("Unignoring " + player.name, false);
        self thread openCJ\mySQL::mysqlAsyncQueryNosave("DELETE FROM playerIgnore WHERE playerID = " + self openCJ\login::getPlayerID() + " AND ignoreID = " + ignoreID);
    }
}

_onCommandmute(args)
{
    // !mute <player> [time]
    player = self _findModerationTarget(args[0]);
    if(!isDefined(player))
    {
        return;
    }
    time = undefined;
    if(isDefined(args[1]) && isValidInt(getsubstr(args[1], 0, args[1].size - 1)))
    {
        time = int(getsubstr(args[1], 0, args[1].size - 1));
        switch(args[1][args[1].size - 1])
        {
            case "d":
                time *= 24;
            case "h":
                time *= 60;
            case "m":
                time *= 60;
                break;
            default:
            {
                self sendLocalChatMessage("Incorrect time format given", true);
                return;
            }
        }
        if(time > 60 * 60 * 24 * 7)
        {
            self sendLocalChatMessage("Cannot mute for more than 7 days", true);
            return;
        }
        query = "UPDATE playerInformation SET mutedUntil = ADDTIME(NOW(), SEC_TO_TIME(" + time + ")) WHERE playerID = " + player openCJ\login::getPlayerID();
        openCJ\mySQL::mysqlAsyncQueryNosave(query);
    }
    player setMuted(true);
    player unmuteAfterTime(time);
    // Without a time the mute is not stored, so it ends when the player reconnects.
    muteLength = "until they reconnect";
    if(isDefined(time))
    {
        muteLength = "for " + openCJ\moderation::formatDuration(time);
    }
    self openCJ\moderation::reportAction("muted", player _moderationLabel(), muteLength, "");
}

_onCommandUnmute(args)
{
    // !unmute <player>
    player = self _findModerationTarget(args[0]);
    if(!isDefined(player))
    {
        return;
    }
    query = "UPDATE playerInformation SET mutedUntil = NULL WHERE playerID = " + player openCJ\login::getPlayerID();
    openCJ\mySQL::mysqlAsyncQueryNosave(query);
    player setMuted(false);
    self openCJ\moderation::reportAction("unmuted", player _moderationLabel(), "", "");
}

// "Name (#12)", as moderation messages name their targets.
_moderationLabel()
{
    return self.name + "^7 (#" + self openCJ\login::getPlayerID() + ")";
}

// An online player for !mute/!unmute: an exact or unique name, or a playerID.
// Refuses self and, for non-uber moderators, uber-admins.
_findModerationTarget(targetText)
{
    target = self openCJ\moderation::resolveTarget(targetText);
    if(!isDefined(target) || !self openCJ\moderation::canModerate(target))
    {
        return undefined;
    }
    if(!isDefined(target.player))
    {
        self sendLocalChatMessage("That player is not online.", true);
        return undefined;
    }
    return target.player;
}

onPlayerConnect()
{
    self applyMute(false);
    self.chatAllowance = undefined;
    self.chatAllowanceAt = undefined;
    self.chatLimitNoticeAt = undefined;
}

// Every chat line is sent to each player as a guaranteed command, and the engine
// disconnects a client that falls 128 such commands behind. One player must
// therefore not be able to send lines faster than the others can receive them.
chatBurstLines()
{
    return 6; // Lines a player may send at once after being quiet.
}

chatRefillMs()
{
    return 1000; // After the burst, one further line per second.
}

// Spend one line of this player's chat allowance. Returns false when none is
// left, after telling the player at most once per notice interval.
takeChatAllowance()
{
    nowMs = getTime();
    if(!isDefined(self.chatAllowance))
    {
        self.chatAllowance = chatBurstLines();
        self.chatAllowanceAt = nowMs;
    }

    refilledLines = int((nowMs - self.chatAllowanceAt) / chatRefillMs());
    if(refilledLines > 0)
    {
        self.chatAllowance += refilledLines;
        self.chatAllowanceAt += refilledLines * chatRefillMs();
    }
    if(self.chatAllowance >= chatBurstLines())
    {
        // A full allowance does not bank time towards lines beyond the burst.
        self.chatAllowance = chatBurstLines();
        self.chatAllowanceAt = nowMs;
    }

    if(self.chatAllowance > 0)
    {
        self.chatAllowance--;
        return true;
    }

    self _limitedChatNotice("You are sending messages too quickly. Wait a moment.");
    return false;
}

// Tell the player why a chat line was refused. The notice is itself a guaranteed
// line to this player, so repeated refusals share one notice per interval.
_limitedChatNotice(text)
{
    noticeIntervalMs = 3000;
    nowMs = getTime();
    if(!isDefined(self.chatLimitNoticeAt) || nowMs - self.chatLimitNoticeAt >= noticeIntervalMs)
    {
        self.chatLimitNoticeAt = nowMs;
        self sendLocalChatMessage(text, true);
    }
}

onPlayerLogin()
{
    self.ignoreList = [];
    players = getEntArray("player", "classname");
    for(i = 0; i < players.size; i++)
    {
        if(players[i] openCJ\login::isLoggedIn() && players[i] openCJ\settings::areSettingsLoaded())
        {
            if(players[i] isIgnoring(self))
            {
                players[i] openCJ\playerCollision::onIgnore(self);
            }
        }
    }
    self thread _fetchIgnoreList();
}

unmuteAfterTime(seconds)
{
    if(isDefined(seconds) && seconds > 0)
    {
        self thread _unmuteCountdown(seconds);
    }
}

applyMute(value)
{
    self openCJ\playerCollision::onMuteChanged(value);
    self.muted = value;
}

isMuted()
{
    return self.muted;
}

setMuted(value)
{

    if(value)
    {
        self iprintlnbold("You have been muted");
        self applyMute(value);
    }
    else
    {
        self notify("unmuteCountdown");
        self iprintlnbold("You have been unmuted");
        self applyMute(value);
    }
}

_unmuteCountdown(seconds)
{
    self endon("disconnect");
    self notify("unmuteCountdown");
    self endon("unmuteCountdown");
    wait seconds;
    self setMuted(false);
}

_fetchIgnoreList()
{
    self endon("disconnect");

    // Retrieve the player's ignore list
    rows = self openCJ\mySQL::mysqlAsyncQuery("SELECT ignoreID FROM playerIgnore WHERE playerID = " + self openCJ\login::getPlayerID());
    if(!isDefined(rows))
    {
        return;
    }
    for(i = 0; i < rows.size; i++)
    {
        self addToIgnoreList(int(rows[i][0]));
    }
}

removeFromIgnoreList(playerID)
{
    for(i = 0; i < self.ignoreList.size; i++)
    {
        if(self.ignoreList[i] == playerID)
        {
            player = getPlayerByPlayerID(playerID);
            if(isDefined(player))
            {
                self openCJ\playerCollision::onUnIgnore(player);
            }
            self.ignoreList[i] = self.ignoreList[self.ignoreList.size - 1];
            self.ignoreList[self.ignoreList.size - 1] = undefined;
            return true;
        }
    }
    return undefined;
}

addToIgnoreList(playerID)
{
    if(!isInArray(playerID, self.ignoreList))
    {
        player = getPlayerByPlayerID(playerID);
        if(isDefined(player))
        {
            self openCJ\playerCollision::onIgnore(player);
        }
        self.ignoreList[self.ignoreList.size] = playerID;
        return true;
    }
    return false;
}

_getMessages(previousMessageID) // CSC: Get player messages from servers that are not the current server
{
    if(!isDefined(previousMessageID))
    {
        // Initially, function is called without argument, so obtain last messageID
        // An empty table has no maximum; start before the first row instead of
        // skipping it.
        rows = openCJ\mySQL::mysqlAsyncQuery("SELECT COALESCE(MAX(messageID), 0) FROM messages");
        if(isDefined(rows) && isDefined(rows[0]) && isDefined(rows[0][0]))
        {
            previousMessageID = rows[0][0];
        }
    }
    else
    {
        // Every subsequent call to this function will only obtain any new messages (from other servers)
        // Relay only the newest lines of a poll, oldest first. Every relayed line is
        // a guaranteed command to each player here, so a backlog or a burst on
        // another server must not reach them all at once; older lines are skipped.
        newestLinesQuery =
            "SELECT messageID, playerID, message, server" +
            " FROM messages" +
            " WHERE server != '" + openCJ\mySQL::escapeString(getServerName()) + "'" +
            " AND messageID > " + previousMessageID +
            " ORDER BY messageID DESC" +
            " LIMIT " + relayLinesPerPoll();
        rows = openCJ\mySQL::mysqlAsyncQuery(
            "SELECT a.messageID, b.playerName, a.message, a.playerID, a.server" +
            " FROM (" + newestLinesQuery + ") a" +
            " INNER JOIN playerInformation b ON a.playerID = b.playerID" +
            " ORDER BY a.messageID");
        // Retry cross-server polling after the usual delay.
        if(!isDefined(rows))
        {
            rows = [];
        }
        // Read the player list after the database answered: players may have
        // joined or left while the query was waiting.
        players = getEntArray("player", "classname");
        for(i = 0; i < rows.size; i++)
        {
            name = rows[i][1];
            msg = rows[i][2];
            senderPlayerID = int(rows[i][3]);
            server = rows[i][4];

            // This message will have to be sent to all players in this server..
            for(j = 0; j < players.size; j++)
            {
                // ..unless the player is ignoring the sender
                if(players[j] isIgnoringPlayerID(senderPlayerID))
                {
                    continue;
                }
                players[j] sendChatMessage("^3[^7" + server + "^3]^7 " + name + ":^7 " +  msg);
            }
        }

        // The rows are ordered by ID, so the last one is the newest line processed.
        if(rows.size > 0)
        {
            previousMessageID = rows[rows.size - 1][0];
        }
    }

    // Throttle CSC polling to 0.5 seconds plus exec time of query
    wait 0.5;

    // And do the whole thing again!
    thread _getMessages(previousMessageID);
}

relayLinesPerPoll()
{
    return 8; // With the 0.5 second poll: at most 16 relayed lines per second.
}

// Delete chat rows past the database's retention period. The database function
// removes one bounded batch per call; calling it at every map start clears any
// backlog over time without a long-running delete.
_pruneOldMessages()
{
    openCJ\mySQL::mysqlAsyncBackground("SELECT pruneChatMessages()", "chat-prune");
}

// An admin who pastes their code into chat by mistake (a missing slash, a
// misspelled command) must not show it to anyone. Returns true after refusing.
_refusedAsAdminCode(words, firstWordIndex)
{
    if(!self openCJ\adminUnlock::wouldRevealCode(words, firstWordIndex))
    {
        return false;
    }
    self sendLocalChatMessage(
        "That looks like an admin code, so it was not sent. Never type a code in chat.", true);
    return true;
}

// Chat needs the account: the sender's identity, mutes and ignore lists are only
// known once login and settings have loaded. It does not need the player to be
// alive, so a dead player's chat is handled here and not by the engine.
_accountReadyForChat()
{
    return self openCJ\login::isLoggedIn() && self openCJ\settings::areSettingsLoaded();
}

// Chat from a player who cannot run commands right now, for example while dead.
// A chat command typed in that moment must not be shown to everyone as text.
onChatWhileNotReady(args)
{
    if(isDefined(openCJ\commands_base::commandFromChat(args)))
    {
        self _limitedChatNotice("Commands are not available right now.");
        return;
    }
    self onChatMessage(args);
}

onChatMessage(args)
{
    if(!self _accountReadyForChat())
    {
        self _limitedChatNotice("Your account is still loading; chat is not available yet.");
        return;
    }

    self openCJ\AFK::onChatMessage(); // If player writes a chat message, clearly they are not AFK (even if they are muted)

    //say and say_team have identical behavior
    if(self isMuted())
    {
        self sendLocalChatMessage("You are currently muted", true);
        return;
    }
    if(self _refusedAsAdminCode(args, 1))
    {
        return;
    }
    if(!self takeChatAllowance())
    {
        return;
    }

    isLocalMessage = (isDefined(args) && isDefined(args[0]) && (args[0] == "say_team"));

    // Build the message (without the 'say' / 'say_team')
    msg = "";
    for(i = 1; i < args.size; i++)
    {
        msg += args[i] + " ";
    }

    // Forward the event to Discord (but not if they were muted, which is checked above)
    thread openCJ\discord::onMessage(self.name, msg);

    // Direct the message to other players, keeping  in mind ignore, mute ..
    messageColor = "^7";
    if (isLocalMessage)
    {
        messageColor = "^5";
    }
    players = getEntArray("player", "classname");
    for(i = 0; i < players.size; i++)
    {
        if(!players[i] openCJ\login::isLoggedIn() || !players[i] openCJ\settings::areSettingsLoaded())
        {
            // Don't direct messages to any non-logged in players
            continue;
        }

        if(players[i] isIgnoring(self))
        {
            // Don't direct messages to any players who are ignoring this player
            continue;
        }

        // Send the message (local messages get a cyan color)
        if(self.pers["team"] == "spectator")
        {
            players[i] sendChatMessage("(Spectator)" + self.name + "^7: " + messageColor + msg);
        }
        else
        {
            players[i] sendChatMessage(self.name + "^7: " + messageColor + msg);
        }
    }

    // Save into database for cross-server chat, but only if this message was not meant for current server only (say_team)
    if (!isLocalMessage)
    {
        thread openCJ\mySQL::mysqlAsyncQueryNosave("INSERT INTO messages (playerID, message, server) VALUES (" + self openCJ\login::getPlayerID() + ", '" + openCJ\mySQL::escapeString(msg) + "', '" + openCJ\mySQL::escapeString(getServerName()) + "')");
    }
}

isIgnoring(player)
{
    playerID = player openCJ\login::getPlayerID();
    return isInArray(playerID, self.ignoreList);
}

// Whether this player ignores an account that may be on another server. A player
// who has not logged in yet has no ignore list and ignores nobody.
isIgnoringPlayerID(playerID)
{
    return isDefined(self.ignoreList) && isInArray(playerID, self.ignoreList);
}

// Identify this server in the shared chat table. Installations set opencj_server_id
// to their instance name (for example main-eu); two servers must never share one.
getServerName()
{
    serverID = getCvar("opencj_server_id");
    if(serverID != "")
    {
        return serverID;
    }
    // Older installations without an ID keep their previous name.
    return "cod" + getCodVersion() + " " + getCvarInt("net_port");
}

_onCommandPM(args)
{
    // !pm <playerName> <message> [message] [message] ..
    player = findPlayerByArg(args[0]);
    if(!isDefined(player) || !player openCJ\login::isLoggedIn() || !player openCJ\settings::areSettingsLoaded() || player isIgnoring(self))
    {
        self sendLocalChatMessage("Player " + args[0] + "^7 not found or they are ignoring you", true);
        return;
    }
    if(self isMuted())
    {
        self sendLocalChatMessage("You are currently muted", true);
        return;
    }
    
    if(player == self)
    {
        self sendLocalChatMessage("Cannot pm self", true);
        return;
    }
    if(self _refusedAsAdminCode(args, 1))
    {
        return;
    }
    if(!self takeChatAllowance())
    {
        return;
    }

    // Construct the entire message as it may have spaces
    message = args[1];
    for(i = 2; i < args.size; i++)
    {
        message += " " + args[i];
    }

    // Send the message to the player, but also let the sender view their message back
    self sendChatMessage("[you->^5" + stripcolors(player.name) + "^7]: " + message);
    player sendChatMessage("[^5" + stripcolors(self.name) + "^7->you]: ^5" + message);
}
