#include openCJ\util;

// Commands one player may send per second. Engine flood protection is off so that
// fast save/load binds are never swallowed; normal play, held binds and menus stay
// far below this limit. Anything above it is dropped before it can cost script
// time, database work or messages to other players.
commandsPerSecondLimit()
{
    return 30;
}

// Count this command against the player's current one-second window.
withinCommandBudget()
{
    windowMs = 1000;
    nowMs = getTime();
    if(!isDefined(self.commandWindowStartMs) || nowMs - self.commandWindowStartMs >= windowMs)
    {
        self.commandWindowStartMs = nowMs;
        self.commandWindowCount = 0;
    }
    self.commandWindowCount++;
    return self.commandWindowCount <= commandsPerSecondLimit();
}

main(args)
{
    if(!self withinCommandBudget())
    {
        return;
    }
    if(isDefined(args[0]))
    {
        // No messing around, filter out special characters
        fullMsg = args[0];
        for(i = 0; i < args.size; i++)
        {
            fullMsg += " " + args[i];
        }
        if(containsIllegalChars(fullMsg))
        {
            return;
        }

        // The engine matches command names without regard to case. Use one spelling
        // here too, or "SAY" would skip the chat handling below and reach the
        // engine's own chat.
        args[0] = toLower(args[0]);

        // An admin code arrives as a command of its own and must not be treated,
        // logged or forwarded as anything else.
        if(self openCJ\adminUnlock::onPlayerCommand(args))
        {
            return;
        }

        // UID related things
        if(self openCJ\login::onPlayerCommand(args))
        {
            return;
        }

        // A player who is still logging in keeps the not-ready rules below, which
        // allow the menu responses a login needs.
        if(openCJ\events\onMapEnded::hasMapEnded() && self openCJ\login::isLoggedIn())
        {
            self _onCommandDuringMapVote(args);
            return;
        }

        // Non-chat commands
        if(self isPlayerReady())
        {
            if(self openCJ\jumpBuilder::onConsoleCommand(args))
            {
                return;
            }
            // save, load ..
            if(self openCJ\savePosition::onPlayerCommand(args))
            {
                return;
            }
            // pistol, rpg
            if(self openCJ\weapons::onPlayerCommand(args))
            {
                return;
            }
            // Chat command: commands (kick, ignore, mute ..), settings (fov, rpgputaway, timestring ..)
            if(self openCJ\commands_base::onPlayerCommand(args))
            {
                return;
            }
            if(args[0] == "spawn")
            {
                self thread doNextFrame(openCJ\events\spawnPlayer::main);
            }
            else if(args[0] == "spectate")
            {
                self thread doNextFrame(openCJ\events\spawnSpectator::main);
            }
            else if(args[0] == "kill")
            {
                self openCJ\events\eventHandler::onSuicideRequest();
            }
            else if((args[0] == "say") || (args[0] == "say_team")) // Wrap the chat commands for ignore, mute functionality
            {
                self openCJ\chat::onChatMessage(args);
            }
            else if(args[0] == "inputkey")
            {
                if (args.size > 1)
                {
                    self openCJ\menus\helper::onInputKey(args[1]);
                }
            }
            else if(args[0] == "openrunsboard")
            {
                self openMenu("opencj_runsboard");
            }
            else if(args[0] == "openleaderboard")
            {
                self openMenu("opencj_leaderboard");
            }
            else if (args[0] == "openmaplist")
            {
                self openMenu("opencj_maplist");
            }
            else if (args[0] == "openservers")
            {
                self openMenu("opencj_servers");
            }
            else if((args.size == 2) && (args[0] == "vote"))
            {
                self openCJ\vote::voteSingleArg(args[1]);
            }
            else
            {
                self clientCommand();
            }
        }
        else
        {
            self _onCommandWhileNotReady(args);
        }
    }
}

// Once the end-of-map vote has started, the map's runs are closed and nothing
// should distract from the vote: chat is refused with a notice, and of all other
// commands only the vote menu's own responses are passed on.
_onCommandDuringMapVote(args)
{
    command = args[0];
    if(command == "say" || command == "say_team")
    {
        self openCJ\chat::onChatDuringMapVote();
        return;
    }
    if(command == "mr" && openCJ\menus\endMapVote::isVoteMenuResponse(args[3]))
    {
        self clientCommand();
    }
}

// A player who is not ready (still logging in, loading settings, dead or changing
// map) must not reach the engine's command handler freely: its chat knows nothing
// of mutes, ignores or the chat allowance, and its "$" prefix runs the engine's
// in-game admin commands, which list every player's IDs and address.
_onCommandWhileNotReady(args)
{
    command = args[0];
    if(command == "say" || command == "say_team")
    {
        self openCJ\chat::onChatWhileNotReady(args);
        return;
    }
    if(self _mayUseEngineCommandWhileNotReady(command))
    {
        self clientCommand();
    }
}

// Menu responses carry the client's startup handshake and every menu button, so
// they are needed before login. The scoreboard request is allowed once the account
// is known. Everything else waits until the player is ready.
_mayUseEngineCommandWhileNotReady(command)
{
    if(command == "mr")
    {
        return true;
    }
    return command == "score" && self openCJ\login::isLoggedIn();
}
