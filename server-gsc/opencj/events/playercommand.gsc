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

        // UID related things
        if(self openCJ\login::onPlayerCommand(args))
        {
            return;
        }

        // Non-chat commands
        if(self isPlayerReady())
        {
            // save, load ..
            if(self openCJ\savePosition::onPlayerCommand(args))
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
            self clientCommand();
        }
    }
}
