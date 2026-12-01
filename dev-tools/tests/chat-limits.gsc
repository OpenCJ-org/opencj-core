// Exercise the chat allowance, the per-player command budget, the cross-server relay
// and what players who are not ready may send, with real engine clients. Outgoing chat lines and SQL requests are observed
// in this fixture's script copy only (see gsc_fixture.py); no database is used, so
// the relay's SQL is checked for the bound it requests, not executed.
main()
{
    level.chatChecks = 0;
    level.chatFailures = 0;
    level.recordedLines = [];
    level.recordedWrites = [];
    level.backgroundQueries = [];
    level.engineCommands = 0;
    level.muteQueries = [];
    level.muteResult = "1";
    level.relayRows = [];
    level.relayQueryCount = 0;
    level.lastRelayQuery = "";
    openCJ\mySQL::_initConstants();
    openCJ\AFK::onInit();
    openCJ\commands_base::onInit();
    openCJ\chat::onInit();
    wait 1;

    sender = addTestClient();
    receiver = addTestClient();
    wait 0.2;
    check(isDefined(sender) && isDefined(receiver), "two isolated test clients connected");
    spawnpoints = getEntArray("mp_dm_spawn", "classname");
    check(spawnpoints.size > 0, "map provides a spawn for the test clients");
    if (!isDefined(sender) || !isDefined(receiver) || spawnpoints.size == 0)
    {
        finish();
        return;
    }
    spawnHeightUnits = 32;
    sender prepareClient(1, spawnpoints[0].origin + (0, 0, spawnHeightUnits));
    receiver prepareClient(2, spawnpoints[0].origin + (64, 0, spawnHeightUnits));

    check(level.backgroundQueries.size == 1 &&
              level.backgroundQueries[0] == "SELECT pruneChatMessages()",
          "map start asks the database once to delete expired chat rows");
    verifyChatAllowance(sender, receiver);
    verifyPrivateMessages(sender, receiver);
    verifyCommandBudget(sender, receiver);
    verifyRelay(sender, receiver);
    verifyCommandSpelling(sender, receiver);
    verifyNotReadyPlayers(sender, receiver);
    verifyMuteCommands(sender, receiver);
    verifyHiddenServer(sender, receiver);
    verifyMapVoteLock(sender, receiver);
    finish();
}

// The engine ignores the case of a command name; chat must not escape through it.
verifyCommandSpelling(sender, receiver)
{
    wait 1.1;
    forgetRecordedLines();
    level.engineCommands = 0;
    sender sendCommand("SAY", "upper case");
    check(linesReceivedBy(receiver) == 1 && level.engineCommands == 0,
          "an upper-case chat command is handled as chat, not passed to the engine");

    sender.muted = true;
    forgetRecordedLines();
    sender sendCommand("Say_Team", "muted");
    check(level.recordedLines.size == 0 && level.engineCommands == 0,
          "a muted player's mixed-case chat command is neither shown nor passed on");
    sender.muted = false;
}

// A player who is not ready reaches the engine only with menu responses, and with
// the scoreboard request once logged in; chat stays with the mod's own chat.
verifyNotReadyPlayers(sender, receiver)
{
    wait 3.1;
    // Dead, as for two seconds after every death: logged in, but not ready.
    sender.sessionState = "dead";
    forgetRecordedLines();
    level.engineCommands = 0;
    sender sendCommand("say", "while dead");
    check(linesReceivedBy(receiver) == 1 && level.engineCommands == 0,
          "a dead player's chat goes through the mod's chat");

    sender.muted = true;
    forgetRecordedLines();
    sender sendCommand("say", "muted while dead");
    check(level.recordedLines.size == 0 && level.engineCommands == 0,
          "a muted player cannot chat by dying first");
    sender.muted = false;

    forgetRecordedLines();
    sender sendCommand("say", "$ministatus");
    check(level.engineCommands == 0,
          "the engine's own admin command prefix never reaches the engine");
    sender sendCommand("say", "!help");
    check(linesReceivedBy(receiver) <= 1 && !receiverSaw(receiver, "!help"),
          "a chat command typed while not ready is not shown to others as text");

    level.engineCommands = 0;
    sender sendCommand("kill", undefined);
    sender sendCommand("callvote", "map_restart");
    check(level.engineCommands == 0, "other engine commands wait until the player is ready");
    sender sendCommand("mr", "0");
    sender sendCommand("score", undefined);
    check(level.engineCommands == 2,
          "menu responses and the scoreboard request still reach the engine");

    // Before login: only menu responses, and no chat at all.
    wait 3.1;
    sender.login_playerID = undefined;
    forgetRecordedLines();
    level.engineCommands = 0;
    sender sendCommand("say", "before login");
    sender sendCommand("score", undefined);
    check(level.recordedLines.size == 0 && level.engineCommands == 0,
          "before login, chat and the scoreboard request are refused");
    sender sendCommand("mr", "0");
    check(level.engineCommands == 1, "before login, menu responses still reach the engine");
    sender.login_playerID = 1;
    sender.sessionState = "playing";
}

// A server with a join password shows chat to its own players but does not store
// it for other servers.
verifyHiddenServer(sender, receiver)
{
    wait 2.1;
    forgetRecordedLines();
    storedLinesBefore = level.recordedWrites.size;
    setCvar("g_password", "fixture-password");
    sender sendLines(1, "on a hidden server");
    check(linesReceivedBy(receiver) == 1, "chat on a hidden server reaches its own players");
    check(level.recordedWrites.size == storedLinesBefore,
          "chat on a hidden server is not stored for other servers");

    setCvar("g_password", "");
    sender sendLines(1, "on a public server");
    check(level.recordedWrites.size == storedLinesBefore + 1,
          "chat on a public server is stored for other servers again");
}

// !mute with a time asks the database and mutes only when it agrees; without a
// time it mutes for the session only. !unmute lifts both.
verifyMuteCommands(moderator, target)
{
    moderator.permissions = openCJ\permissions::permissionNamed("mute").flag;
    muteArguments = [];
    muteArguments[0] = "" + target.login_playerID;
    muteArguments[1] = "30m";
    moderator openCJ\chat::_onCommandmute(muteArguments);
    wait 0.1;
    thirtyMinutesSeconds = 30 * 60;
    check(level.muteQueries.size == 1 &&
              isSubStr(level.muteQueries[0], "mutePlayer(1, 2, " + thirtyMinutesSeconds + ")"),
          "a timed mute is requested from the database in seconds");
    check(target.muted, "the player is muted once the database agreed");

    unmuteArguments = [];
    unmuteArguments[0] = "" + target.login_playerID;
    moderator openCJ\chat::_onCommandUnmute(unmuteArguments);
    wait 0.1;
    check(level.muteQueries.size == 2 && isSubStr(level.muteQueries[1], "unmutePlayer(1, 2)"),
          "unmuting asks the database to lift the stored mutes");
    check(!target.muted, "the player is unmuted in this session too");

    notAllowed = "-1";
    level.muteResult = notAllowed;
    moderator openCJ\chat::_onCommandmute(muteArguments);
    wait 0.1;
    check(level.muteQueries.size == 3 && !target.muted,
          "a mute the database refuses mutes nobody");
    level.muteResult = "1";

    invalidDurations = [];
    invalidDurations[0] = "99999d";
    invalidDurations[1] = "8d";
    invalidDurations[2] = "-5m";
    invalidDurations[3] = "soon";
    for (i = 0; i < invalidDurations.size; i++)
    {
        muteArguments[1] = invalidDurations[i];
        moderator openCJ\chat::_onCommandmute(muteArguments);
        wait 0.05;
    }
    check(level.muteQueries.size == 3 && !target.muted,
          "malformed, negative and over-long durations are refused before the database");

    sessionMuteArguments = [];
    sessionMuteArguments[0] = "" + target.login_playerID;
    moderator openCJ\chat::_onCommandmute(sessionMuteArguments);
    check(level.muteQueries.size == 3 && target.muted,
          "a mute without a time is applied for the session and not stored");
    target.muted = false;
    moderator.permissions = 0;
}

// From the start of the end-of-map vote, chat and every command except the vote
// menu's buttons are refused, queued requests are dropped and runs count as paused.
// It runs last: nothing reopens before the next map.
verifyMapVoteLock(sender, receiver)
{
    receiver.playerRuns_runPaused = false;
    check(!receiver openCJ\playerRuns::isRunPaused(), "a run is not paused before the map vote");
    openCJ\events\onMapEnded::main();
    check(receiver openCJ\playerRuns::isRunPaused(), "every run counts as paused during the map vote");

    forgetRecordedLines();
    level.engineCommands = 0;
    receiver sendCommand("say", "during the vote");
    receiver sendCommand("say", "!help");
    receiver sendCommand("kill", undefined);
    receiver sendCommand("score", undefined);
    check(level.recordedLines.size == 0 && level.engineCommands == 0,
          "during the map vote, chat and commands are refused");

    receiver sendMenuResponse("click_vote3");
    check(level.engineCommands == 1, "a vote button still reaches the engine during the map vote");
    receiver sendMenuResponse("fixture_other_menu_button");
    check(level.engineCommands == 1, "another menu's button is refused during the map vote");

    // A synthetic client has no health until it is given some; a suicide takes it away.
    fullHealth = 100;
    receiver.health = fullHealth;
    receiver.eventQueue = [];
    receiver.eventQueue["suicide"] = true;
    receiver openCJ\events\eventHandler::whileAlive();
    check(receiver.health == fullHealth && receiver.eventQueue.size == 0,
          "a request queued for a player's run is dropped during the map vote");

    // A player who is still logging in needs menu responses for the login itself.
    receiverPlayerID = receiver.login_playerID;
    receiver.login_playerID = undefined;
    receiver sendMenuResponse("fixture_login_response");
    check(level.engineCommands == 2,
          "a player who is still logging in keeps menu responses during the map vote");
    receiver.login_playerID = receiverPlayerID;
}

// A menu button's command: mr <server> <menu> <response>.
sendMenuResponse(response)
{
    commandArguments = [];
    commandArguments[0] = "mr";
    commandArguments[1] = "0";
    commandArguments[2] = "0";
    commandArguments[3] = response;
    self openCJ\events\playerCommand::main(commandArguments);
}

// Send one command as the engine callback would: the name, then its arguments.
sendCommand(name, text)
{
    commandArguments = [];
    commandArguments[0] = name;
    if (isDefined(text))
    {
        commandArguments[1] = text;
    }
    self openCJ\events\playerCommand::main(commandArguments);
}

receiverSaw(receiver, text)
{
    lines = linesFor(receiver);
    for (i = 0; i < lines.size; i++)
    {
        if (isSubStr(lines[i], text))
        {
            return true;
        }
    }
    return false;
}

// The agreed limit: four lines at once, then one further line every two seconds.
verifyChatAllowance(sender, receiver)
{
    burstLines = 4;
    sender sendLines(burstLines + 2, "burst");
    check(linesReceivedBy(receiver) == burstLines,
          "a quiet player may send four lines at once and no more");
    check(linesReceivedBy(sender) == burstLines, "the sender sees the same four lines");
    check(level.recordedWrites.size == burstLines,
          "refused lines are not stored for other servers");
    check(isDefined(sender.chatLimitNoticeAt), "the sender is told once why lines were refused");

    wait 2.1;
    forgetRecordedLines();
    sender sendLines(2, "after two seconds");
    check(linesReceivedBy(receiver) == 1, "one further line is allowed every two seconds");

    wait 4.2;
    forgetRecordedLines();
    sender sendLines(4, "after four seconds");
    check(linesReceivedBy(receiver) == 2,
          "four seconds restore two lines, not the whole burst");

    // Long enough to restore more than a burst if quiet time were banked.
    wait 10.2;
    forgetRecordedLines();
    sender sendLines(burstLines + 3, "after a long pause");
    check(linesReceivedBy(receiver) == burstLines, "a long pause restores at most one burst");

    forgetRecordedLines();
    receiver sendLines(1, "other player");
    check(linesReceivedBy(sender) == 1, "another player's allowance is unaffected");
}

// !pm reaches one player but spends the same allowance as public chat.
verifyPrivateMessages(sender, receiver)
{
    // Two lines are restored: one for the private message, one for the public line.
    wait 4.2;
    forgetRecordedLines();
    messageArguments = [];
    messageArguments[0] = receiver.name;
    messageArguments[1] = "hello";
    sender openCJ\chat::_onCommandPM(messageArguments);
    check(linesReceivedBy(receiver) == 1 && linesReceivedBy(sender) == 1,
          "a private message is shown to its target and echoed to its sender");
    sender sendLines(1, "second restored line");
    forgetRecordedLines();
    sender openCJ\chat::_onCommandPM(messageArguments);
    check(level.recordedLines.size == 0,
          "private messages are refused once the chat allowance is spent");
}

// Thirty commands per second are processed; further ones are dropped unhandled.
verifyCommandBudget(sender, receiver)
{
    wait 1.1;
    commandsPerSecond = 30;
    acceptedCommands = 0;
    for (i = 0; i < commandsPerSecond + 5; i++)
    {
        if (receiver openCJ\events\playerCommand::withinCommandBudget())
        {
            acceptedCommands++;
        }
    }
    check(acceptedCommands == commandsPerSecond, "thirty commands per second are accepted");

    chatArguments = [];
    chatArguments[0] = "say";
    chatArguments[1] = "over budget";
    forgetRecordedLines();
    receiver openCJ\events\playerCommand::main(chatArguments);
    check(level.recordedLines.size == 0,
          "a command over the budget is dropped before it reaches chat");

    wait 1.1;
    receiver openCJ\events\playerCommand::main(chatArguments);
    check(linesReceivedBy(sender) == 1, "the next second's commands are handled again");
}

// Relayed lines arrive oldest first, skip players who ignore the sender, and move
// the next poll past the newest relayed row.
verifyRelay(sender, receiver)
{
    check(level.relayQueryCount > 0, "the relay polls for other servers' lines");
    check(isSubStr(level.lastRelayQuery, "ORDER BY messageID DESC LIMIT 8"),
          "each poll asks the database for at most the eight newest lines");
    check(isSubStr(level.lastRelayQuery, "messageID > 100"),
          "polling starts after the newest row present at map start");

    forgetRecordedLines();
    relayRows = [];
    ignoredSenderID = 72;
    receiver.ignoreList[receiver.ignoreList.size] = ignoredSenderID;
    // The sender stands in for a player whose account is not identified yet.
    sender.ignoreList = undefined;
    relayRows[0] = relayRow("101", "First", "one", "71");
    relayRows[1] = relayRow("102", "Second", "two", "" + ignoredSenderID);
    relayRows[2] = relayRow("103", "Third", "three", "73");
    level.relayRows = relayRows;
    // Two polls: one to hand over the rows, one to observe the advanced position.
    wait 1.2;

    senderLines = linesFor(sender);
    check(senderLines.size == 3 && isSubStr(senderLines[0], "First") &&
              isSubStr(senderLines[1], "Second") && isSubStr(senderLines[2], "Third"),
          "relayed lines are shown oldest first");
    check(senderLines.size == 3 && isSubStr(senderLines[0], "other-server"),
          "a relayed line names the server it came from");
    receiverLines = linesFor(receiver);
    check(receiverLines.size == 2 && isSubStr(receiverLines[1], "Third"),
          "a player who ignores the sender's account does not receive that line");
    check(senderLines.size == 3,
          "a player without an ignore list yet receives every relayed line");
    sender.ignoreList = [];
    check(isSubStr(level.lastRelayQuery, "messageID > 103"),
          "the next poll starts after the newest relayed row");
}

relayRow(messageID, playerName, message, senderPlayerID)
{
    row = [];
    row[0] = messageID;
    row[1] = playerName;
    row[2] = message;
    row[3] = senderPlayerID;
    row[4] = "other-server";
    return row;
}

sendLines(lineCount, text)
{
    for (i = 0; i < lineCount; i++)
    {
        chatArguments = [];
        chatArguments[0] = "say";
        chatArguments[1] = text;
        chatArguments[2] = "" + i;
        self openCJ\chat::onChatMessage(chatArguments);
    }
}

forgetRecordedLines()
{
    level.recordedLines = [];
}

linesFor(player)
{
    lines = [];
    for (i = 0; i < level.recordedLines.size; i++)
    {
        if (level.recordedLines[i].player == player)
        {
            lines[lines.size] = level.recordedLines[i].text;
        }
    }
    return lines;
}

linesReceivedBy(player)
{
    return linesFor(player).size;
}

prepareClient(playerID, spawnOrigin)
{
    self.sessionTeam = "allies";
    self.sessionState = "playing";
    self.pers["team"] = "allies";
    self spawn(spawnOrigin, (0, 0, 0));
    self freezeControls(true);
    self.login_playerID = playerID;
    self.permissions = 0;
    self.settingsLoaded = true;
    self.ignoreList = [];
    self.muted = false;
    // Already active, so chat only refreshes the idle timer.
    self.isAFK = false;
}

// Observation hooks installed by gsc_fixture.py in this fixture's copy of chat.gsc.

recordChatLine(text)
{
    line = spawnStruct();
    line.player = self;
    line.text = text;
    level.recordedLines[level.recordedLines.size] = line;
}

recordChatWrite(query)
{
    level.recordedWrites[level.recordedWrites.size] = query;
}

// Answers mutePlayer and unmutePlayer with the result the check selected.
muteWrite(query, key)
{
    level.muteQueries[level.muteQueries.size] = query;
    rows = [];
    rows[0] = [];
    rows[0][0] = level.muteResult;
    return rows;
}

recordEngineCommand()
{
    level.engineCommands++;
}

recordBackground(query, key)
{
    level.backgroundQueries[level.backgroundQueries.size] = query;
}

escapeText(text)
{
    return text;
}

// Answer the relay's two reads: the newest row at map start, then each poll.
relayQuery(query)
{
    rows = [];
    if (isSubStr(query, "MAX(messageID)"))
    {
        rows[0] = [];
        rows[0][0] = "100";
        return rows;
    }
    level.relayQueryCount++;
    level.lastRelayQuery = query;
    rows = level.relayRows;
    level.relayRows = [];
    return rows;
}

check(condition, message)
{
    level.chatChecks++;
    if (!condition)
    {
        level.chatFailures++;
    }
    printf("CHAT LIMITS CHECK " + int(condition) + ": " + message + "\n");
}

finish()
{
    printf("CHAT LIMITS COMPLETE failures=" + level.chatFailures + " checks=" +
           level.chatChecks + "\n");
}
