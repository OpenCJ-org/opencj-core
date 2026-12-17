#include openCJ\util;

onInit()
{
    level.commands = [];
    helpCommand = registerCommand(
        "help", "Browse commands, or show help for a command or alias. Usage: !help [command]",
        ::_showHelp, 0, 1);
    addAlias(helpCommand, "commands");
}

// requiredPermission is a short name from openCJ\permissions, or undefined for
// commands everyone may use. See docs/reference/permissions.md.
registerCommand(commandName, description, callback, minArgs, maxArgs, requiredPermission,
                settingName)
{
    commandName = toLower(commandName);
    // Fail closed: a misspelled permission must not leave a command open to everyone.
    if (isDefined(requiredPermission) &&
        !isDefined(openCJ\permissions::permissionNamed(requiredPermission)))
    {
        printf("WARN: !" + commandName + " requires unknown permission '" + requiredPermission +
               "'; restricting it to uber-admins\n");
        requiredPermission = "uber";
    }
    command = spawnStruct();
    command.name = commandName;
    command.help = description;
    command.func = callback;
    command.minArgs = minArgs;
    command.maxArgs = maxArgs;
    command.requiredPermission = requiredPermission;
    command.settingName = settingName;
    level.commands[commandName] = command;

    return level.commands[commandName];
}

addAlias(command, aliasName)
{
    // Keep alias metadata separate so registering an alias cannot modify its primary command.
    aliasCommand = spawnStruct();
    aliasCommand.cmd = command;
    level.commands[toLower(aliasName)] = aliasCommand;
}

isCommandAllowed(command, permissionMask)
{
    if (!isDefined(command.requiredPermission))
    {
        return true;
    }
    return openCJ\permissions::maskHasPermission(permissionMask, command.requiredPermission);
}

// The command name a chat line addresses, in lower case and without its prefix, or
// undefined for ordinary chat. The chat verb (say or say_team, both seen by other
// players) precedes the command word, for example: say !help. A command word is a
// prefix followed by a letter, or by a registered command name that starts otherwise
// (the camera's !3p), so lines such as "...", "!!!" or "$5" stay chat.
// "$" and "/" count as prefixes too: players type them for the engine's own admin
// and console commands, which must not be shown as chat either.
commandNameFromChat(chatArguments)
{
    if(chatArguments.size < 2)
    {
        return undefined;
    }

    chatVerb = chatArguments[0];
    commandToken = chatArguments[1];
    if((chatVerb != "say" && chatVerb != "say_team") || commandToken.size < 2)
    {
        return undefined;
    }

    commandPrefix = commandToken[0];
    if(commandPrefix != "!" && commandPrefix != "." && commandPrefix != "/" && commandPrefix != "$")
    {
        return undefined;
    }

    commandName = getsubstr(tolower(commandToken), 1);
    startsWithLetter = isSubStr("abcdefghijklmnopqrstuvwxyz", commandName[0]);
    if(!startsWithLetter && !isDefined(level.commands[commandName]))
    {
        return undefined;
    }
    return commandName;
}

// The registered command a chat line addresses, or undefined for ordinary chat and
// for command words that name no command. An alias resolves to its primary command.
commandFromChat(chatArguments)
{
    commandName = commandNameFromChat(chatArguments);
    if(!isDefined(commandName))
    {
        return undefined;
    }

    command = level.commands[commandName];
    if(!isDefined(command))
    {
        return undefined;
    }
    if(isDefined(command.cmd))
    {
        command = command.cmd; // Redirect alias commands to their real command counterpart
    }
    return command;
}

// Return true for every command word, including unknown commands and permission or
// argument failures, so none of them is shown as chat; the sender is answered instead.
onPlayerCommand(chatArguments)
{
    if(!self isPlayerReady())
    {
        return;
    }
    if(!isDefined(commandNameFromChat(chatArguments)))
    {
        return false;
    }
    // A mistyped or unknown command is answered privately. Its words are not logged:
    // they can hold a mistyped admin code.
    command = commandFromChat(chatArguments);
    if(!isDefined(command))
    {
        self sendLocalChatMessage("Command not found. Type !help to browse the commands.", true);
        return true;
    }
    chatArguments[1] = getsubstr(tolower(chatArguments[1]), 1);

    commandText = arrayConcat(subArray(chatArguments, 1));

    if(isDefined(command.redactArgs) && command.redactArgs)
    {
        printf("Player " + self openCJ\login::getPlayerID() + " used !" + command.name +
               " (arguments withheld)\n");
    }
    else
    {
        printf(self.name + " is executing command: " + commandText + "\n");
    }

    // Does the player have sufficient permissions?
    if(!isCommandAllowed(command, self.permissions))
    {
        self sendLocalChatMessage("You do not have sufficient permissions to execute this command",
                                  true);
        return true;
    }

    // Get rid of say/say_team and the command itself
    commandArguments = subArray(chatArguments, 2);

    // Check the number of arguments is correct for this command
    if(isDefined(command.minArgs) && (commandArguments.size < command.minArgs))
    {
        self sendLocalChatMessage(command.help);
        return true;
    }
    // Extra words are usually a mistyped or unknown subcommand: show the usage.
    if(isDefined(command.maxArgs) && (commandArguments.size > command.maxArgs))
    {
        self sendLocalChatMessage(command.help);
        return true;
    }

    // Command might be a setting, if so, let the settings handler deal with it
    if(isDefined(command.settingName))
    {
        self openCJ\settings::onSetting(command.settingName, commandArguments); // Name of setting and the arguments
    }
    if(isDefined(command.func))
    {
        // Execute the command with any arguments that may have been passed
        self [[command.func]] (commandArguments);
    }

    return true;
}

// Read the live registry, including aliases registered after initialization.
availableCommands(permissionMask, search)
{
    if (!isDefined(search))
    {
        search = "";
    }
    search = toLower(search);
    commandNames = sortedNames(getArrayKeys(level.commands));
    exactEntries = [];
    partialEntries = [];
    for (i = 0; i < commandNames.size; i++)
    {
        command = level.commands[commandNames[i]];
        if (isDefined(command.cmd) || !isCommandAllowed(command, permissionMask))
        {
            continue;
        }
        entry = describeCommand(commandNames[i], command, commandNames);
        exactMatch = search == entry.name || isInArray(search, entry.aliases);
        searchableNames = toLower(entry.name + " " + entry.aliasText);
        if (exactMatch)
        {
            exactEntries[exactEntries.size] = entry;
        }
        else if (search == "" || isSubStr(searchableNames, search))
        {
            partialEntries[partialEntries.size] = entry;
        }
    }
    // Exact command/alias matches come first; each group keeps alphabetical order.
    for (i = 0; i < partialEntries.size; i++)
    {
        exactEntries[exactEntries.size] = partialEntries[i];
    }
    return exactEntries;
}

// Describe one primary command and its aliases without exposing a second menu entry per alias.
describeCommand(commandName, command, registeredNames)
{
    entry = spawnStruct();
    entry.name = commandName;
    entry.help = command.help;
    if (!isDefined(entry.help) || entry.help == "")
    {
        entry.help = "No description provided.";
    }
    entry.aliases = [];
    entry.aliasText = "";
    for (i = 0; i < registeredNames.size; i++)
    {
        aliasCommand = level.commands[registeredNames[i]];
        if (!isDefined(aliasCommand.cmd) || aliasCommand.cmd != command)
        {
            continue;
        }
        entry.aliases[entry.aliases.size] = registeredNames[i];
        if (entry.aliasText != "")
        {
            entry.aliasText += ", ";
        }
        entry.aliasText += "!" + registeredNames[i];
    }
    return entry;
}

helpText(commandName, permissionMask)
{
    commandName = toLower(commandName);
    command = level.commands[commandName];
    if (!isDefined(command))
    {
        return "Command not found.";
    }
    heading = "!" + commandName;
    if (isDefined(command.cmd))
    {
        command = command.cmd;
        heading += " (alias for !" + command.name + ")";
    }
    if (!isCommandAllowed(command, permissionMask))
    {
        return "You do not have sufficient permissions to use this command.";
    }
    description = command.help;
    if (!isDefined(description) || description == "")
    {
        description = "No description provided.";
    }
    return heading + ": " + description;
}

sortedNames(commandNames)
{
    // GSC does not compare strings with <; use the runtime's character codes.
    for (i = 1; i < commandNames.size; i++)
    {
        commandName = commandNames[i];
        j = i;
        while (j > 0 && nameBefore(commandName, commandNames[j - 1]))
        {
            commandNames[j] = commandNames[j - 1];
            j--;
        }
        commandNames[j] = commandName;
    }
    return commandNames;
}

nameBefore(firstName, secondName)
{
    firstName = toLower(firstName);
    secondName = toLower(secondName);
    for (i = 0; i < min(firstName.size, secondName.size); i++)
    {
        if (firstName[i] != secondName[i])
        {
            return getAscii(firstName[i]) < getAscii(secondName[i]);
        }
    }
    return firstName.size < secondName.size;
}

// !help opens the command browser; !help <command> opens it with that command
// selected, because a chat line cuts long help off. Unknown commands and ones the
// player may not use are answered in chat as before.
_showHelp(commandArguments)
{
    if (!isDefined(commandArguments) || commandArguments.size == 0)
    {
        self openMenu("opencj_commands");
        return;
    }
    command = level.commands[toLower(commandArguments[0])];
    if (isDefined(command) && isDefined(command.cmd))
    {
        command = command.cmd;
    }
    if (!isDefined(command) || !isCommandAllowed(command, self.permissions))
    {
        self sendLocalChatMessage(helpText(commandArguments[0], self.permissions));
        return;
    }
    self openCJ\menus\commands::openAt(command.name);
}
