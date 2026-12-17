// Chat that looks like a command must never reach other players. Two real engine
// clients; every line is typed through run-chat-commands.py's plugin, which hands
// it to the engine's client command handler as the game client's chat field sends
// it, so CodeCallback_PlayerCommand and the whole chat path run. Lines shown to
// players, private replies, relay writes, Discord lines and commands passed to the
// engine are recorded in this fixture's script copy only; no database is used.
main()
{
    level.chatCommandChecks = 0;
    level.chatCommandFailures = 0;
    level.recordedLines = [];
    level.privateReplies = [];
    level.relayWrites = [];
    level.discordLines = [];
    level.engineCommands = 0;
    setDvar("opencj_test_chat_client", -1);
    openCJ\mySQL::_initConstants();
    openCJ\AFK::onInit();
    openCJ\commands_base::onInit();
    // A command whose name starts with a digit, like the camera's !3p alias.
    openCJ\commands_base::registerCommand("3fixture", "Fixture command. Usage: !3fixture",
                                          ::recordDigitCommand, 0, 0);
    level.digitCommandRuns = 0;
    // Far from the automatic extend vote that the vote module starts on low time.
    level.remainingTimeSeconds = 60 * 60;
    openCJ\vote::onInit();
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

    // say_team is shown to every player on the server too, so both verbs are checked.
    chatVerbs = [];
    chatVerbs[0] = "say";
    chatVerbs[1] = "say_team";
    for (i = 0; i < chatVerbs.size; i++)
    {
        verifyOrdinaryChat(sender, receiver, chatVerbs[i]);
        verifyUnknownCommands(sender, receiver, chatVerbs[i]);
        verifyUnknownSubcommands(sender, receiver, chatVerbs[i]);
        verifyCommandStartingWithDigit(sender, chatVerbs[i]);
        verifyNotReadyPlayer(sender, receiver, chatVerbs[i]);
    }
    finish();
}

// Ordinary chat, including lines that only start with punctuation, is unaffected.
verifyOrdinaryChat(sender, receiver, chatVerb)
{
    ordinaryLines = [];
    ordinaryLines[0] = "hello everyone";
    ordinaryLines[1] = "...";
    ordinaryLines[2] = "!!!";
    ordinaryLines[3] = "$5 says it works";
    for (i = 0; i < ordinaryLines.size; i++)
    {
        sender typeChat(chatVerb, ordinaryLines[i]);
        description = chatVerb + " \"" + ordinaryLines[i] + "\"";
        check(receiverSaw(receiver, ordinaryLines[i]), description + " reaches other players");
        check(level.discordLines.size == 1, description + " is passed to Discord");
        check(level.privateReplies.size == 0, description + " gets no private reply");
        if (chatVerb == "say")
        {
            check(level.relayWrites.size == 1, description + " is stored for other servers");
        }
    }
}

// A command word that names no command is answered privately and shown to no one.
verifyUnknownCommands(sender, receiver, chatVerb)
{
    unknownLines = [];
    unknownLines[0] = "!cjc bla";
    unknownLines[1] = "$cjc bla";
    unknownLines[2] = ".cjc bla";
    unknownLines[3] = "/cjc bla";
    unknownLines[4] = "!hlep";
    unknownLines[5] = "!HELPP me";
    for (i = 0; i < unknownLines.size; i++)
    {
        sender typeChat(chatVerb, unknownLines[i]);
        description = chatVerb + " \"" + unknownLines[i] + "\"";
        verifyHidden(description);
        check(sender privateReplyContains("Command not found"),
              description + " tells the sender that the command was not found");
    }
}

// A known command with an unknown action or extra words shows its help privately.
verifyUnknownSubcommands(sender, receiver, chatVerb)
{
    sender typeChat(chatVerb, "!vote bla");
    verifyHidden(chatVerb + " \"!vote bla\"");
    check(sender privateReplyContains("Usage: !vote"),
          chatVerb + " \"!vote bla\" shows the sender the usage of !vote");

    sender typeChat(chatVerb, "!vote map");
    verifyHidden(chatVerb + " \"!vote map\"");
    check(sender privateReplyContains("Usage: !vote"),
          chatVerb + " \"!vote map\" without a map shows the usage of !vote");

    sender typeChat(chatVerb, "!help vote extra");
    verifyHidden(chatVerb + " \"!help vote extra\"");
    check(sender privateReplyContains("Usage: !help"),
          chatVerb + " \"!help vote extra\" with too many words shows the usage of !help");
}

// A registered command whose name starts with a digit runs and is shown to no one;
// other words after a prefix that start with a digit stay chat (see "$5" above).
verifyCommandStartingWithDigit(sender, chatVerb)
{
    level.digitCommandRuns = 0;
    sender typeChat(chatVerb, "!3fixture");
    description = chatVerb + " \"!3fixture\"";
    verifyHidden(description);
    check(level.digitCommandRuns == 1, description + " runs the command");
    check(!sender privateReplyContains("Command not found"),
          description + " is not answered as an unknown command");
}

// A player who cannot run commands right now, here while dead, is told so privately.
verifyNotReadyPlayer(sender, receiver, chatVerb)
{
    sender.sessionState = "dead";
    sender typeChat(chatVerb, "!cjc bla");
    description = chatVerb + " \"!cjc bla\" from a dead player";
    verifyHidden(description);
    check(sender privateReplyContains("Commands are not available"),
          description + " tells the sender that commands are not available");
    sender.sessionState = "playing";
}

verifyHidden(description)
{
    check(level.recordedLines.size == 0, description + " is shown to no player");
    check(level.relayWrites.size == 0, description + " is not stored for other servers");
    check(level.discordLines.size == 0, description + " is not passed to Discord");
    check(level.engineCommands == 0, description + " does not reach the engine's own chat");
}

// Type one chat line as this client and wait until the plugin handed it to the
// engine. The handler runs the script callback before the plugin answers, so the
// line's effects are recorded by then.
typeChat(chatVerb, typedText)
{
    forgetRecords();
    // Each line starts from a full chat allowance and no recent notice, so a
    // refusal for chatting too fast cannot hide a line that would have been shown.
    self.chatAllowance = undefined;
    self.chatLimitNoticeAt = undefined;
    setDvar("opencj_test_chat_verb", chatVerb);
    setDvar("opencj_test_chat_text", typedText);
    setDvar("opencj_test_chat_client", self getEntityNumber());
    maximumPolls = 200;
    for (poll = 0; poll < maximumPolls; poll++)
    {
        wait 0.05;
        if (getDvarInt("opencj_test_chat_client") == -1)
        {
            return;
        }
    }
    check(false, "the plugin delivered " + chatVerb + " \"" + typedText + "\"");
}

forgetRecords()
{
    level.recordedLines = [];
    level.privateReplies = [];
    level.relayWrites = [];
    level.discordLines = [];
    level.engineCommands = 0;
}

receiverSaw(receiver, text)
{
    for (i = 0; i < level.recordedLines.size; i++)
    {
        line = level.recordedLines[i];
        if (line.player == receiver && isSubStr(line.text, text))
        {
            return true;
        }
    }
    return false;
}

privateReplyContains(text)
{
    for (i = 0; i < level.privateReplies.size; i++)
    {
        reply = level.privateReplies[i];
        if (reply.player == self && isSubStr(reply.text, text))
        {
            return true;
        }
    }
    return false;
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
    self.canVoteAt = 0;
    // Already active, so chat only refreshes the idle timer.
    self.isAFK = false;
}

// Observation hooks installed by run-chat-commands.py in this fixture's script copy.

// A chat line sent to one player (self).
recordChatLine(text)
{
    line = spawnStruct();
    line.player = self;
    line.text = text;
    level.recordedLines[level.recordedLines.size] = line;
}

// A private reply to the player who typed (self).
recordPrivateReply(text, isError)
{
    reply = spawnStruct();
    reply.player = self;
    reply.text = text;
    level.privateReplies[level.privateReplies.size] = reply;
}

recordRelayWrite(query)
{
    level.relayWrites[level.relayWrites.size] = query;
}

recordDiscordLine(playerName, message)
{
    level.discordLines[level.discordLines.size] = message;
}

// The fixture's !3fixture command.
recordDigitCommand(commandArguments)
{
    level.digitCommandRuns++;
}

recordEngineCommand()
{
    level.engineCommands++;
}

escapeText(text)
{
    return text;
}

check(condition, message)
{
    level.chatCommandChecks++;
    if (!isDefined(condition) || !condition)
    {
        level.chatCommandFailures++;
        printf("CHAT COMMANDS FAIL: " + message + "\n");
    }
}

finish()
{
    printf("CHAT COMMANDS COMPLETE failures=" + level.chatCommandFailures + " checks=" +
           level.chatCommandChecks + "\n");
}
