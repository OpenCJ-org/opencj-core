#include openCJ\util;

onInit()
{
    level.settings = [];
}

areSettingsLoaded()
{
    return self.settingsLoaded;
}

onPlayerConnect()
{
    self.settingValues = [];
    self.settingsLoaded = false;
    self setDefaultSettings();
}

setDefaultSettings()
{
    keys = getArrayKeys(level.settings);
    for(i = 0; i < keys.size; i++)
    {
        name = keys[i];
        // Only fill in default value here, but don't apply it. Defaults may not be to the player's liking and should only be a last resort.
        self.settingValues[name] = level.settings[name].defaultVal;
    }
}

loadSettingsFromDatabase()
{
    self endon("disconnect");

    availableSettings = getArrayKeys(level.settings);
    query = "SELECT a.settingName, b.value FROM settings a INNER JOIN playerSettings b ON a.settingID = b.settingID WHERE b.playerID = " + self openCJ\login::getPlayerID();
    rows = self openCJ\mySQL::mysqlAsyncQuery(query);
    if(isDefined(rows) && (rows.size > 0) && isDefined(rows[0][0]))
    {
        for(i = 0; i < rows.size; i++)
        {
            name = tolower(rows[i][0]);
            if(isInArray(name, availableSettings))
            {
                if(isDefined(level.settings[name].sessionOnly) && level.settings[name].sessionOnly)
                {
                    continue;
                }
                storedValue = normalizeStoredValue(name, rows[i][1]);
                value = parseSettingValue(level.settings[name], storedValue);
                if(!isDefined(value))
                {
                    self iprintln("Not setting " + name + " because it has an invalid stored value");
                    self thread _clearSetting(name);
                }
                else
                {
                    // Update the setting, will be applied later together with remaining defaults
                    self.settingValues[name] = value;
                }
            }
        }
    }

    // Now that the player's custom settings were retrieved, apply all settings (including any remaining defaults)
    self _waitForConnectionSteps();
    self applySettingValues();

    self.settingsLoaded = true;
    self openCJ\events\playerLogin::main();
}

// Settings' update functions use player state that the connection steps set up
// (events\playerConnected), for example halfBeat's. Login starts during those
// steps and can answer before the later ones have run, so wait for them; they
// take a few frames. A map change ends this thread; callers own disconnect.
_waitForConnectionSteps()
{
    pollSeconds = 0.05;
    while(!isDefined(self.connectionStepsDone) || !self.connectionStepsDone)
    {
        wait pollSeconds;
    }
}

// Send every current value to the client, including defaults. Without this, the
// client keeps its own state (for example stock view bobbing) while the server
// records the default, so the first toggle appears to do nothing.
applySettingValues()
{
    keys = getArrayKeys(self.settingValues);
    for (i = 0; i < keys.size; i++)
    {
        name = keys[i];
        if(isDefined(level.settings[name].updateFunc))
        {
            self [[level.settings[name].updateFunc]](self.settingValues[name]);
        }
    }
}

// Mark a setting whose update function only sends client dvars that a client
// vid_restart resets. It runs again after every restart with the same value, so
// it must not change server state or print anything.
restoreAfterVidRestart(name)
{
    level.settings[name].restoreAfterVidRestart = true;
}

// Send the marked settings again after a client vid_restart. Before the settings
// are loaded there is nothing to restore: loading applies every setting anyway.
applyVidRestartSettings()
{
    if(!self.settingsLoaded)
    {
        return;
    }

    keys = getArrayKeys(self.settingValues);
    for (i = 0; i < keys.size; i++)
    {
        name = keys[i];
        setting = level.settings[name];
        if(isDefined(setting.restoreAfterVidRestart) && isDefined(setting.updateFunc))
        {
            self [[setting.updateFunc]](self.settingValues[name]);
        }
    }
}

onNewAccount()
{
    // A new account has no stored settings, so only the defaults apply.
    self _waitForConnectionSteps();
    self applySettingValues();
    self.settingsLoaded = true;
    self openCJ\events\playerLogin::main();
}

_clearSetting(name)
{
    self thread openCJ\mySQL::mysqlAsyncQueryNosave(
        "DELETE FROM playerSettings " +
        "WHERE playerID = " + self openCJ\login::getPlayerID() +
        " AND settingID = (" +
            "SELECT settingID " +
            "FROM settings " +
            "WHERE settingName = " + dbStr(openCJ\mySQL::escapeString(name)) +
        ")");
}

setSetting(name, val)
{
    self _setSetting(name, val, false);
}

setSettingByScript(name, val)
{
    self _setSetting(name, val, true);
}

_setSetting(name, val, changedByScript)
{
    if(!isDefined(level.settings[name]))
    {
        return false;
    }

    args = [];
    args[0] = val;
    self onSetting(name, args, changedByScript);
    return true;
}

getSetting(name)
{
    return self.settingValues[name];
}

parseSettingValue(setting, value)
{
    if(!isDefined(value))
    {
        return undefined;
    }

    switch(setting.type)
    {
        case "string":
        {
            if((value.size < setting.minLen) || (value.size > setting.maxLen))
            {
                return undefined;
            }
            return value;
        }
        case "int":
        {
            if(!isValidInt(value))
            {
                return undefined;
            }

            value = int(value);
            if((value < setting.minVal) || (value > setting.maxVal))
            {
                return undefined;
            }
            return value;
        }
        case "bool":
        {
            if(!isValidBool(value))
            {
                return undefined;
            }
            return strToBool(value);
        }
        case "float":
        {
            if(!isValidFloat(value))
            {
                return undefined;
            }

            value = float(value);
            if((value < setting.minVal) || (value > setting.maxVal))
            {
                return undefined;
            }
            return value;
        }
    }
    return undefined;
}

onSetting(name, args, changedByScript)
{
    // For now we always have 0-1 arguments
    if(!isDefined(args) || (args.size > 1) || ((args.size == 0) && (level.settings[name].type != "bool")))
    {
        self sendLocalChatMessage("ERROR! Setting was called with unexpected args.size", true);
        return;
    }
    arg = args[0];

    setting = level.settings[name];

    update = false;
    newVal = undefined;
    switch(setting.type)
    {
        case "string":
        {
            if(arg.size < setting.minLen)
            {
                self sendLocalChatMessage("Length of argument " + arg + "^7 is below minimum " + setting.minLen, true);
                return;
            }
            if(arg.size > setting.maxLen)
            {
                self sendLocalChatMessage("Length of argument " + arg + "^7 is above maximum " + setting.minLen, true);
                return;
            }

            newVal = arg;
            update = true;
        } break;
        case "int":
        {
            if(!isValidInt(arg))
            {
                self sendLocalChatMessage("Argument " + arg + "^7 is not a valid integer", true);
                return;
            }

            arg = int(arg);
            if(arg < setting.minVal)
            {
                self sendLocalChatMessage("Argument " + arg + "^7 is below minimum " + setting.minVal, true);
                return;
            }
            if(arg > setting.maxVal)
            {
                self sendLocalChatMessage("Argument " + arg + "^7 is above maximum " + setting.maxVal, true);
                return;
            }

            newVal = arg;
            update = true;
        } break;
        case "bool":
        {
            if(isDefined(arg))
            {
                if(!isValidBool(arg))
                {
                    self sendLocalChatMessage("Argument " + arg + "^7 is not a valid bool", true);
                    return;
                }

                newVal = strToBool(arg);
            }
            else
            {
                newVal = !self.settingValues[name];
            }
            update = true;
        } break;
        case "float":
        {
            if(!isValidFloat(arg))
            {
                self sendLocalChatMessage("Argument " + arg + "^7 is not a valid float", true);
                return;
            }

            arg = float(arg);
            if(arg < setting.minVal)
            {
                self sendLocalChatMessage("Argument " + arg + "^7 is below minimum " + setting.minVal, true);
                return;
            }
            if(arg > setting.maxVal)
            {
                self sendLocalChatMessage("Argument " + arg + "^7 is above maximum " + setting.maxVal, true);
                return;
            }

            newVal = arg;
            update = true;
        } break;
        default:
        {
            self sendLocalChatMessage("ERROR! Setting: " + name + "^7 has invalid type: " + setting.type, true);
            return;
        }
    }

    if (!update)
    {
        // Some checks failed, not updating
        return;
    }

    // The setting may have an update func that can prevent the update (although it's typically used to update matching dvars or perform post-update actions)
    // This can be used, for example, to allow only certain values for a string setting.
    if (isDefined(setting.updateFunc))
    {
        result = self [[setting.updateFunc]](newVal);
        if (isDefined(result) && !result)
        {
            // Update func says no..
            return;
        }
    }

    // Update the setting!
    self.settingValues[name] = newVal;

    if (!isDefined(changedByScript) || !changedByScript)
    {
        self sendLocalChatMessage("Changed setting " + name + " to " + self.settingValues[name], false);
    }

    // Write updated setting to database
    if(!isDefined(setting.sessionOnly) || !setting.sessionOnly)
    {
        self thread writePlayerSettingToDb(name, self.settingValues[name]);
    }
}

// The addSetting functions return the setting's !<name> command (for addAlias),
// or undefined when the name is already registered or the setting has no
// command of its own.

addSettingString(name, minLen, maxLen, defaultVal, help, updateFunc)
{
    setting = _createSetting(name, defaultVal, help, updateFunc, "string");
    if (!isDefined(setting))
    {
        return undefined;
    }
    setting.minLen = minLen;
    setting.maxLen = maxLen;
    return setting.command;
}

// withOwnCommand false registers the setting without a !<name> command (see
// _createSetting).
addSettingInt(name, minVal, maxVal, defaultVal, help, updateFunc, withOwnCommand)
{
    setting = _createSetting(name, defaultVal, help, updateFunc, "int", withOwnCommand);
    if (!isDefined(setting))
    {
        return undefined;
    }
    setting.minVal = minVal;
    setting.maxVal = maxVal;
    return setting.command;
}

// withOwnCommand false registers the setting without a !<name> command (see
// _createSetting).
addSettingBool(name, defaultVal, help, updateFunc, withOwnCommand)
{
    setting = _createSetting(name, defaultVal, help, updateFunc, "bool", withOwnCommand);
    if (!isDefined(setting))
    {
        return undefined;
    }
    return setting.command;
}

addSettingFloat(name, minVal, maxVal, defaultVal, help, updateFunc)
{
    setting = _createSetting(name, defaultVal, help, updateFunc, "float");
    if (!isDefined(setting))
    {
        return undefined;
    }
    setting.minVal = minVal;
    setting.maxVal = maxVal;
    return setting.command;
}

// Registers a setting and, unless withOwnCommand is false, the !<name> command
// that sets it. A setting without its own command is still loaded, stored and
// applied like any other, but only script sets it, for example a command that
// sets several settings (!assists). Returns the setting, or undefined when the
// name is already registered.
_createSetting(name, defaultVal, help, updateFunc, typeStr, withOwnCommand)
{
    if(isDefined(level.settings[name]))
    {
        printf("WARN: Attempted to register the same setting twice: " + name + "\n");
        return undefined;
    }

    setting = spawnStruct();
    setting.type = typeStr;
    setting.defaultVal = defaultVal;
    if(isDefined(updateFunc))
    {
        setting.updateFunc = updateFunc;
    }
    level.settings[name] = setting;
    if(isDefined(withOwnCommand) && !withOwnCommand)
    {
        return setting;
    }

    // For now these values are hardcoded; settings need no permission.
    // If we want to change this, just change the addSettingXXXX functions to accept the new parameters
    maxArgs = 1;
    minArgs = 1;
    if(setting.type == "bool")
    {
        minArgs = 0;
    }
    setting.command = openCJ\commands_base::registerCommand(name, help, undefined, minArgs, maxArgs,
                                                            undefined, name);
    return setting;
}

writePlayerSettingToDb(setting, value)
{
    query = "CALL setPlayerSetting(" + self openCJ\login::getPlayerID() + ", '" + openCJ\mySQL::escapeString(setting) + "', '" + openCJ\mySQL::escapeString(value + "") + "')";
    self thread openCJ\mySQL::mysqlAsyncQueryNosave(query);
}

// Accept older saved spectator limits without clearing a valid preference or
// touching account records. The current UI and command accept only 0..5.
normalizeStoredValue(name, value)
{
    if(name != "speclisthud" || !isValidInt(value))
    {
        return value;
    }
    currentMaximumNames = 5;
    legacyMaximumNames = 10;
    storedLimit = int(value);
    if(storedLimit > currentMaximumNames && storedLimit <= legacyMaximumNames)
    {
        return "" + currentMaximumNames;
    }
    return value;
}
