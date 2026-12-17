#include openCJ\util;

onInit()
{
    thread _getMessages();
    thread _pruneOldMessages();
    cmd = openCJ\commands_base::registerCommand("pm", "Send a pm to a player. Usage: !pm [player] [message]", ::_onCommandPM, 2, undefined);
    // A private message is not for the server log.
    cmd.redactArgs = true;
    openCJ\commands_base::addAlias(cmd, "whisper");
    openCJ\commands_base::addAlias(cmd, "message");
    openCJ\commands_base::registerCommand(
        "mute",
        "Mute a player. Usage: !mute <player> [30m|12h|7d]. With a time (at most 7 days) the " +
        "mute also covers their address and game installation; without one it lasts until " +
        "they reconnect.",
        ::_onCommandmute, 1, 2, "mute");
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
    if(!isDefined(args[1]))
    {
        // Without a time the mute is not stored, so it ends when the player reconnects.
        player setMuted(true);
        self openCJ\moderation::reportAction("muted", player _moderationLabel(),
                                             "until they reconnect", "");
        return;
    }

    durationSeconds = openCJ\moderation::parseDurationSeconds(args[1]);
    if(!isDefined(durationSeconds) || durationSeconds > openCJ\moderation::maximumTempBanSeconds())
    {
        self sendLocalChatMessage("Use a duration like 30m, 12h or 7d (at most 7 days).", true);
        return;
    }
    self thread _muteForDuration(player, durationSeconds);
}

// Store a timed mute through the database, which decides whether it is allowed,
// then apply it to the player if they are still online. The mute also covers the
// address and game installation the account last used.
_muteForDuration(player, durationSeconds)
{
    self endon("disconnect");
    targetPlayerID = player openCJ\login::getPlayerID();
    targetLabel = player _moderationLabel();
    if(!self openCJ\moderation::beginRequest())
    {
        return;
    }
    rows = self openCJ\mySQL::mysqlAsyncWrite(
        "SELECT mutePlayer(" + self openCJ\login::getPlayerID() + ", " + targetPlayerID + ", " +
        durationSeconds + ")",
        "mute:" + targetPlayerID);
    self openCJ\moderation::endRequest();
    if(!hasResult(rows))
    {
        self sendLocalChatMessage("Could not mute; try again later.", true);
        return;
    }
    muteResult = int(rows[0][0]);
    if(muteResult < 0)
    {
        self sendLocalChatMessage(_muteFailureText(muteResult), true);
        return;
    }

    // Look the target up again: they may have left while the database answered.
    onlineTarget = getPlayerByPlayerID(targetPlayerID);
    if(isDefined(onlineTarget))
    {
        onlineTarget setMuted(true);
        onlineTarget unmuteAfterTime(durationSeconds);
    }
    self sendLocalChatMessage("Muted " + targetLabel + " for " +
                              openCJ\moderation::formatDuration(durationSeconds) + ".");
    self openCJ\moderation::reportAction(
        "muted", targetLabel, "for " + openCJ\moderation::formatDuration(durationSeconds), "");
}

_onCommandUnmute(args)
{
    // !unmute <player>
    player = self _findModerationTarget(args[0]);
    if(!isDefined(player))
    {
        return;
    }
    self thread _liftMutes(player);
}

// Lift the stored mutes that reach the player (their account, address or game
// installation) and the mute in this session.
_liftMutes(player)
{
    self endon("disconnect");
    targetPlayerID = player openCJ\login::getPlayerID();
    targetLabel = player _moderationLabel();
    if(!self openCJ\moderation::beginRequest())
    {
        return;
    }
    rows = self openCJ\mySQL::mysqlAsyncWrite(
        "SELECT unmutePlayer(" + self openCJ\login::getPlayerID() + ", " + targetPlayerID + ")",
        "mute:" + targetPlayerID);
    self openCJ\moderation::endRequest();
    if(!hasResult(rows))
    {
        self sendLocalChatMessage("Could not unmute; try again later.", true);
        return;
    }
    unmuteResult = int(rows[0][0]);
    if(unmuteResult < 0)
    {
        self sendLocalChatMessage(_muteFailureText(unmuteResult), true);
        return;
    }

    onlineTarget = getPlayerByPlayerID(targetPlayerID);
    if(isDefined(onlineTarget))
    {
        onlineTarget setMuted(false);
    }
    self sendLocalChatMessage("Unmuted " + targetLabel + ".");
    self openCJ\moderation::reportAction("unmuted", targetLabel, "", "");
}

// Translate mutePlayer's and unmutePlayer's negative result codes.
_muteFailureText(resultCode)
{
    actorNotAllowed = -1;
    invalidDuration = -2;
    targetMissing = -4;
    targetIsUber = -5;
    targetIsActor = -6;

    if(resultCode == actorNotAllowed)
    {
        return "You are not allowed to mute or unmute.";
    }
    if(resultCode == invalidDuration)
    {
        return "Mutes last from one minute to 7 days.";
    }
    if(resultCode == targetMissing)
    {
        return "No account has that playerID.";
    }
    if(resultCode == targetIsUber)
    {
        return "Uber-admins cannot be moderated.";
    }
    if(resultCode == targetIsActor)
    {
        return "You cannot do that to yourself.";
    }
    return "Could not change the mute (code " + resultCode + ").";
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
    // Filled at login; other players' chat reaches this player before that.
    self.ignoreList = [];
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
    return 4; // Lines a player may send at once after being quiet.
}

chatRefillMs()
{
    return 2000; // After the burst, one further line every two seconds.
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

// Chat is closed once the end-of-map vote has started.
onChatDuringMapVote()
{
    self _limitedChatNotice("Chat is paused during the map vote.");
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

// An admin who types their code into chat by mistake must not show it to anyone.
// Returns true after refusing.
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
// A chat command typed in that moment, known or not, must not be shown to everyone
// as text.
onChatWhileNotReady(args)
{
    if(isDefined(openCJ\commands_base::commandNameFromChat(args)))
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

    // Save into database for cross-server chat, but only if this message was not meant for current server only (say_team).
    // A hidden server's chat stays on it: other servers would show it with this server's name.
    if (!isLocalMessage && !serverHasJoinPassword())
    {
        thread openCJ\mySQL::mysqlAsyncQueryNosave("INSERT INTO messages (playerID, message, server) VALUES (" + self openCJ\login::getPlayerID() + ", '" + openCJ\mySQL::escapeString(msg) + "', '" + openCJ\mySQL::escapeString(getServerName()) + "')");
    }
}

isIgnoring(player)
{
    return self isIgnoringPlayerID(player openCJ\login::getPlayerID());
}

// Whether this player ignores an account that may be on another server. A player
// who has not logged in yet has no ignore list and ignores nobody.
isIgnoringPlayerID(playerID)
{
    return isDefined(playerID) && isDefined(self.ignoreList) && isInArray(playerID, self.ignoreList);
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
