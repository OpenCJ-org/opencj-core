#include openCJ\util;

// Assists: help that plays inputs for the player, switched one by one in the
// assists menu (!assists, the Assists button of the Escape menu, and after the
// tutorial lessons):
// - autofps: the server sets the player's com_maxfps during jumps (native code:
//   server-ext/opencj_autofps.cpp);
// - autostrafe: W+A and W+D in the air strafe for the player and turn the view
//   with it (server-ext/opencj_autostrafe.cpp; the client turns its own view, see
//   _syncClientTurn);
// - autorpg: 1 "assisted": the RPG fires straight down, or level while facing
//   away from the motion, and the view turns there and back with it
//   (rpgaim.gsc); 2 "full": also, the fire key is clicked for the player, timed
//   to each predicted bounce.
//
// The server playing inputs is what TAS means, so assisted runs are TAS runs
// (tas.gsc): while any assist is on, the current run is marked TAS and so is every
// run the player starts, loads or restores, like TAS auto. Turning every assist
// off leaves the current run's mark. Assists work only in a run marked TAS, or
// without a run (after !saverun, or in the jump workshop), where nothing is
// recorded.

onInit()
{
    level.assistNames = [];
    level.assistShortNames = [];
    level.assistTitles = [];
    level.assistDescriptions = [];
    _addAssist("autofps", "fps", "Auto FPS", "The server sets your FPS while you jump.");
    _addAssist("autostrafe", "strafe", "Auto strafe",
               "Holding W+A or W+D in the air strafes and turns your view for you.");
    _addAssist("autorpg", "rpg", "Auto RPG",
               "Assisted fires your RPG straight down (level when you face away from where " +
               "you are going) and turns your view with it; full also fires it for you on " +
               "every bounce.");

    // The assists are set only through !assists and the assists menu, so their
    // settings have no commands of their own. The stored names stay, so players
    // keep their choices.
    withOwnCommand = false;
    openCJ\settings::addSettingBool("autofps", false, undefined, ::_onSettingAutoFPS,
                                    withOwnCommand);
    openCJ\settings::addSettingBool("autostrafe", false, undefined, ::_onSettingAutoStrafe,
                                    withOwnCommand);
    // Auto RPG has three levels, so it is a number where the other assists are on/off.
    level.assistAutoRPGOff = 0;
    level.assistAutoRPGAssisted = 1;
    level.assistAutoRPGFull = 2;
    openCJ\settings::addSettingInt("autorpg", level.assistAutoRPGOff, level.assistAutoRPGFull,
                                   level.assistAutoRPGOff, undefined, ::_onSettingAutoRPG,
                                   withOwnCommand);

    level.assistsUsage = "Usage: !assists [on/off], or !assists <fps/strafe/rpg> [value]";
    openCJ\commands_base::registerCommand("assists",
        "Opens the assists menu, where you switch each assist. !assists on or off switches " +
        "every assist; !assists fps, strafe or rpg shows that assist, and with a value sets " +
        "it (on or off; for rpg off, assisted or full). Runs with an assist on are TAS runs. " +
        level.assistsUsage,
        ::_onCommandAssists, 0, 2);

    level.assistsMenu = "opencj_assists";
    precacheMenu(level.assistsMenu);

    // cl_maxpackets during auto-FPS (players' usual competitive setting).
    level.assistsMaxPackets = 100;

    openCJ\rpgAim::onInit();
}

// Names an assist. !assists <assist> accepts its setting name (autofps, also the
// stored name of the player's choice) or its short name (fps); replies call it
// by its title, and !assists <assist> also gives its description.
_addAssist(name, shortName, title, description)
{
    level.assistNames[level.assistNames.size] = name;
    level.assistShortNames[name] = shortName;
    level.assistTitles[name] = title;
    level.assistDescriptions[name] = description;
}

onPlayerConnect()
{
    // Counted so that showAssistsMenu cannot miss a quick open and close.
    self.assistsMenuOpenedCount = 0;
    self.assistsMenuClosedCount = 0;
    self.assisting = false;
    self.assistChanging = undefined;
    self.assistChangingValue = undefined;
    self.assistAutoFPSActive = false;
    self.assistRestoreFPS = undefined;
    self.assistRestoreMaxPackets = undefined;
    self.assistAutoFPSHaxRates = undefined;
    self.assistClientTurnPrepared = false;
    self.assistClientTurnThisJump = false;
    self.assistClientTurnNative = false;
    self.assistClientTurnRequested = undefined;
    self.assistClientTurnRequestTime = 0;
    self.assistClientTurnUnansweredStarts = 0;
    self openCJ\rpgAim::onPlayerConnect();
}

onPlayerConnected()
{
    self thread _syncAssistsLoop();
    self thread _assistsMenuResponses();
}

// The player's setting for this assist: on or off, Auto RPG's level (0 is off).
// While a setting changes, its update function runs before the settings store
// the new value, so the value being set is used for that setting.
_isAssistOn(name)
{
    if (isDefined(self.assistChanging) && self.assistChanging == name)
    {
        return self.assistChangingValue;
    }
    if (!isDefined(self.settingValues) || !isDefined(self.settingValues[name]))
    {
        return false;
    }
    return self.settingValues[name];
}

// True while any assist setting is on; tas.gsc then marks every run TAS.
isAnyAssistOn()
{
    for (i = 0; i < level.assistNames.size; i++)
    {
        if (self _isAssistOn(level.assistNames[i]))
        {
            return true;
        }
    }
    return false;
}

// Assists switched on without a run: they work where the player is, and saves
// made there carry the TAS flag. At login the settings load before the run
// exists; that is not practice.
isAssistedPractice()
{
    if (self openCJ\playerRuns::hasRunID())
    {
        return false;
    }
    if (!self openCJ\settings::areSettingsLoaded())
    {
        return false;
    }
    return self isAnyAssistOn();
}

// True while the server chooses the player's FPS. fps.gsc then accepts the FPS
// mode those frame rates give the run instead of loading the player back.
isSettingFPS()
{
    return self.assistAutoFPSActive;
}

onRunCreated()
{
    self _applyAssists();
}

onRunRestored()
{
    self _applyAssists();
}

onSaveLoaded()
{
    self _applyAssists();
}

onRunStopped()
{
    self _applyAssists();
    self _publishAssists();
}

// Lets auto-FPS tell an RPG push from a bounce: both raise the player's speed
// during movement, but only a push follows (or precedes) a shot.
onRPGFired()
{
    if (self.assistAutoFPSActive)
    {
        self notifyAutoFPSRPGFired();
    }
    self openCJ\rpgAim::onRPGFired();
}

_onSettingAutoFPS(enabled)
{
    self _onAssistSetting("autofps", enabled);
}

_onSettingAutoStrafe(enabled)
{
    self _onAssistSetting("autostrafe", enabled);
}

_onSettingAutoRPG(value)
{
    self _onAssistSetting("autorpg", value);
}

// Auto RPG's level: 0 off, 1 assisted, 2 full.
_autoRPGLevel()
{
    value = self _isAssistOn("autorpg");
    if (!isDefined(value) || !value)
    {
        return level.assistAutoRPGOff;
    }
    return int(value);
}

// Also runs once for each stored assist when the settings are applied after
// login, so a player who left an assist on gets the current run marked.
_onAssistSetting(name, enabled)
{
    self.assistChanging = name;
    self.assistChangingValue = enabled;
    if (enabled)
    {
        // Before the assist can act, so no input it plays lands in an unmarked run.
        self openCJ\tas::markRunForAssists();
    }
    self _applyAssists();
    self.assistChanging = undefined;
    self.assistChangingValue = undefined;
}

// The steering assists work only while the player plays: in a run that is
// marked TAS and has started, or without a run. The TAS check repeats tas.gsc's
// rule so that no path can ever assist an unmarked run.
_canAssist()
{
    if (!self openCJ\settings::areSettingsLoaded() || self.sessionState != "playing")
    {
        return false;
    }
    if (self openCJ\playerRuns::hasRunID())
    {
        if (!self openCJ\tas::isTASRun() || !self openCJ\playerRuns::hasRunStarted())
        {
            return false;
        }
    }
    if (self openCJ\demos::isPlayingDemo() || self openCJ\checkpointCreation::isEditing())
    {
        return false;
    }
    // Noclip and UFO fly the player: there is no strafe to assist, and client
    // turning would keep spinning the view.
    if (self openCJ\noclip::hasNoclip())
    {
        return false;
    }
    return true;
}

// Switches native autostrafe from the settings and the run; auto-FPS is started
// and stopped by _syncAssistsLoop. Called on every run and setting change, so
// autostrafe stops in the same call that ends its reason, not at the next check.
_applyAssists()
{
    self.assisting = self _canAssist();
    self setAutoStrafeEnabled(self.assisting && self _isAssistOn("autostrafe"));
    autoRPG = self _autoRPGLevel();
    self setRPGAim(self.assisting && autoRPG >= level.assistAutoRPGAssisted);
    self setAutoRPG(self.assisting && autoRPG == level.assistAutoRPGFull);
}

// !assists without arguments opens the menu; !assists on/off switches every
// assist; !assists <assist> describes one assist and !assists <assist> <value>
// sets it. The words come from the player's chat: anything else is answered with the
// usage and changes nothing.
_onCommandAssists(arguments)
{
    if (arguments.size == 0)
    {
        self thread showAssistsMenu();
        return;
    }
    if (arguments.size == 1 && isValidBool(arguments[0]))
    {
        self _switchEveryAssist(strToBool(arguments[0]));
        return;
    }
    name = _assistNamed(arguments[0]);
    if (!isDefined(name))
    {
        self sendLocalChatMessage("There is no such assist. " + level.assistsUsage, true);
        return;
    }
    if (arguments.size == 1)
    {
        self sendLocalChatMessage(self _assistStateText(name) + " " +
                                  level.assistDescriptions[name] + " " + _assistUsage(name));
        return;
    }
    value = _assistValueFromWord(name, arguments[1]);
    if (!isDefined(value))
    {
        self sendLocalChatMessage(_assistUsage(name), true);
        return;
    }
    self _setAssistFromCommand(name, value);
}

_switchEveryAssist(enabled)
{
    self _setAllAssists(enabled);
    if (enabled)
    {
        self sendLocalChatMessage("All assists are on: your runs are TAS runs. " +
                                  "Use !assists to choose them.");
        return;
    }
    self _sendAllOffNotice();
}

// The setting name of the assist that a word names, by its setting name or
// short name in any case, or undefined.
_assistNamed(word)
{
    word = toLower(word);
    for (i = 0; i < level.assistNames.size; i++)
    {
        name = level.assistNames[i];
        if (word == name || word == level.assistShortNames[name])
        {
            return name;
        }
    }
    return undefined;
}

// The value that a word sets for this assist, or undefined when the word means
// nothing for it. Auto RPG takes its levels by name or number, and on gives
// assisted as !assists on does; the other assists take the usual on/off words.
_assistValueFromWord(name, word)
{
    word = toLower(word);
    if (name != "autorpg")
    {
        if (!isValidBool(word))
        {
            return undefined;
        }
        return strToBool(word);
    }
    if (word == "off" || word == "0")
    {
        return level.assistAutoRPGOff;
    }
    if (word == "assisted" || word == "assist" || word == "1" || word == "on")
    {
        return level.assistAutoRPGAssisted;
    }
    if (word == "full" || word == "2")
    {
        return level.assistAutoRPGFull;
    }
    return undefined;
}

_assistUsage(name)
{
    values = "[on/off]";
    if (name == "autorpg")
    {
        values = "[off/assisted/full]";
    }
    return "Usage: !assists " + level.assistShortNames[name] + " " + values;
}

// The assist's current setting in words, for example "Auto RPG is on (full)."
_assistStateText(name)
{
    title = level.assistTitles[name];
    if (name == "autorpg")
    {
        autoRPG = self _autoRPGLevel();
        if (autoRPG == level.assistAutoRPGFull)
        {
            return title + " is on (full).";
        }
        if (autoRPG == level.assistAutoRPGAssisted)
        {
            return title + " is on (assisted).";
        }
        return title + " is off.";
    }
    if (self _isAssistOn(name))
    {
        return title + " is on.";
    }
    return title + " is off.";
}

// Sets one assist through its setting, as the menu does (an unchanged value
// stores nothing), and tells the player the result and what it means for runs.
_setAssistFromCommand(name, value)
{
    if (self _isAssistOn(name) != value)
    {
        self openCJ\settings::setSettingByScript(name, value);
    }
    stateText = self _assistStateText(name);
    if (value)
    {
        self sendLocalChatMessage(stateText + " Your runs are TAS runs.");
        return;
    }
    if (!self isAnyAssistOn() && self openCJ\tas::isTASRun())
    {
        self sendLocalChatMessage(stateText + " Your current run stays TAS; !reset starts a " +
                                  "normal run.");
        return;
    }
    self sendLocalChatMessage(stateText);
}

_setAllAssists(enabled)
{
    for (i = 0; i < level.assistNames.size; i++)
    {
        name = level.assistNames[i];
        // Auto RPG's levels count as on; switching it on gives assisted.
        isOn = self _isAssistOn(name) != false;
        if (isOn != enabled)
        {
            self openCJ\settings::setSettingByScript(name, enabled);
        }
    }
}

_sendAllOffNotice()
{
    if (self openCJ\tas::isTASRun())
    {
        self sendLocalChatMessage("All assists are off. Your current run stays TAS; !reset starts " +
                                  "a normal run.");
        return;
    }
    self sendLocalChatMessage("All assists are off.");
}

// Opens the assists menu and waits until it closes. Goes on without it when the
// menu does not report that it opened within the guide's timeout.
showAssistsMenu()
{
    self endon("disconnect");
    openedBefore = self.assistsMenuOpenedCount;
    closedBefore = self.assistsMenuClosedCount;
    self openMenu(level.assistsMenu);
    waitedSeconds = 0;
    while (self.assistsMenuOpenedCount == openedBefore)
    {
        if (waitedSeconds >= level.guideMenuOpenTimeoutSeconds)
        {
            return;
        }
        wait 0.05;
        waitedSeconds += 0.05;
    }
    while (self.assistsMenuClosedCount == closedBefore)
    {
        self waittill("assists_menu_closed");
    }
}

// Handles the assists menu. Responses: "begin" when it opens, "<assist>:0" and
// "<assist>:1" from its rows (also "autorpg:2"), "close" when it closes. Anything
// else is ignored.
_assistsMenuResponses()
{
    self endon("disconnect");
    while (true)
    {
        self waittill("menuresponse", menu, response);
        if (toLower(menu) == level.assistsMenu)
        {
            self _onAssistsMenuResponse(response);
        }
    }
}

_onAssistsMenuResponse(response)
{
    if (!self openCJ\settings::areSettingsLoaded())
    {
        return;
    }
    if (response == "begin")
    {
        self.assistsMenuOpenedCount++;
        self _publishAssists();
        return;
    }
    if (response == "close")
    {
        self.assistsMenuClosedCount++;
        self notify("assists_menu_closed");
        return;
    }
    responseParts = strTok(response, ":");
    if (responseParts.size != 2 || response != responseParts[0] + ":" + responseParts[1] ||
        !isInArray(responseParts[0], level.assistNames))
    {
        return;
    }
    name = responseParts[0];
    allowsFull = name == "autorpg";
    if (responseParts[1] != "0" && responseParts[1] != "1" &&
        !(allowsFull && responseParts[1] == "2"))
    {
        return;
    }
    value = responseParts[1] == "1";
    if (allowsFull)
    {
        value = int(responseParts[1]);
    }
    if (self _isAssistOn(name) != value)
    {
        self openCJ\settings::setSettingByScript(name, value);
    }
    self _publishAssists();
}

// Sends the menu each assist's state and a line about the current run.
_publishAssists()
{
    if (!self openCJ\settings::areSettingsLoaded())
    {
        return;
    }
    for (i = 0; i < level.assistNames.size; i++)
    {
        name = level.assistNames[i];
        self setClientCvar("opencj_assists_" + name, self _isAssistOn(name));
    }
    self setClientCvar("opencj_assists_status", self _assistsStatusText());
    self setClientCvar("opencj_assists_ready", 1);
}

_assistsStatusText()
{
    anyAssistOn = self isAnyAssistOn();
    if (!self openCJ\playerRuns::hasRunID())
    {
        if (anyAssistOn)
        {
            return "You are not in a run: assists work where you are. !reset starts a TAS run.";
        }
        return "You are not in a run. Turning an assist on lets you practise where you are.";
    }
    if (anyAssistOn)
    {
        return "Your run is a TAS run. Changes apply immediately.";
    }
    if (self openCJ\tas::isTASRun())
    {
        return "All assists are off. Your run stays TAS; !reset starts a normal run.";
    }
    return "Turning an assist on makes your current run a TAS run.";
}

// Checks every server frame (50 ms) whether the steering assists may work,
// switches autostrafe with it, and switches the native auto-FPS selection on or
// off. When auto-FPS switches off, the player's own com_maxfps from before is
// given back.
_syncAssistsLoop()
{
    self endon("disconnect");
    while (true)
    {
        // Practice and a run's start change this without any event here.
        if (self _canAssist() != self.assisting)
        {
            self _applyAssists();
        }
        shouldAutoSetFPS = self.assisting && self _isAssistOn("autofps");
        if (shouldAutoSetFPS != self.assistAutoFPSActive)
        {
            if (shouldAutoSetFPS)
            {
                self _startAutoFPS();
            }
            else
            {
                self _stopAutoFPS();
            }
        }
        if (self.assistAutoFPSActive)
        {
            self _syncAutoFPSHaxRates();
        }
        self _syncClientTurn();
        self openCJ\rpgAim::sync(self.assisting && self _autoRPGLevel() >= level.assistAutoRPGAssisted);
        wait 0.05;
    }
}

// Client turning (_syncClientTurn) runs these console commands on the client,
// stored in its opencj_turn_* dvars at connect. Start saves the player's own
// m_yaw and cl_yawspeed in archived dvars, turns the mouse's yaw off and holds
// +left, and arms opencj_turn_restore with the stop commands; stop gives the
// values back and disarms it. Start runs opencj_turn_restore first, so a
// repeated start never saves the turning values as the player's own, and every
// connection runs it once, which repairs a game closed in the air. Userinfo
// opencj_turn tells the server the state: 2 turning, 1 not.
_clientTurnIdleCommand()
{
    return "setu opencj_turn 1";
}

_clientTurnStopCommand()
{
    return "-left; " +
        "setfromdvar m_yaw opencj_turn_saved_m_yaw; " +
        "setfromdvar cl_yawspeed opencj_turn_saved_cl_yawspeed; " +
        "setfromdvar opencj_turn_restore opencj_turn_idle; " +
        "setu opencj_turn 1";
}

_clientTurnStartCommand()
{
    return "vstr opencj_turn_restore; " +
        "seta opencj_turn_saved_m_yaw 0; " +
        "setfromdvar opencj_turn_saved_m_yaw m_yaw; " +
        "seta opencj_turn_saved_cl_yawspeed 0; " +
        "setfromdvar opencj_turn_saved_cl_yawspeed cl_yawspeed; " +
        "seta opencj_turn_restore 0; " +
        "setfromdvar opencj_turn_restore opencj_turn_stop; " +
        "set m_yaw 0; " +
        "setfromdvar cl_yawspeed opencj_turn_rate; " +
        "+left; " +
        "setu opencj_turn 2";
}

// Client turning: from takeoff to landing with autostrafe the client turns
// its own view, holding +left at the cl_yawspeed the native side sets, with the
// mouse's yaw off (see the commands above). The view then turns smoothly
// instead of in snapshot steps, and the mouse cannot fight it. The commands go
// through the client command menu; an openMenu can be replaced by another one in
// the same frame or wait behind an open menu, so a request is sent again until
// userinfo opencj_turn reports the state. A client that never answers a start
// keeps the server-turned view.
// The client replaces its key input mode when a script menu opens, which closes
// a chat line the player is typing; so no command is sent while chat, the
// console or a menu has the player's keyboard.
_syncClientTurn()
{
    if (isDefined(self.clientInitPending) && self.clientInitPending)
    {
        return;
    }
    if (!self.assistClientTurnPrepared)
    {
        if (self isChatOrMenuOpen())
        {
            return;
        }
        self setClientCvar("opencj_turn_idle", _clientTurnIdleCommand());
        self setClientCvar("opencj_turn_stop", _clientTurnStopCommand());
        self setClientCvar("opencj_turn_start", _clientTurnStartCommand());
        self setClientCvar("opencj_turn_rate", 0);
        self execClientCmd("vstr opencj_turn_restore");
        self.assistClientTurnPrepared = true;
        return;
    }
    reported = self getUserInfo("opencj_turn");
    turning = isDefined(reported) && reported == "2";
    // Client turning locks the mouse's yaw, so a jump starts it only once W+A or
    // W+D is held (autostrafe has nothing to turn otherwise) and keeps it until
    // the landing, so changing keys in the air does not lock and free the mouse
    // again and again. A jump without those keys keeps the mouse free (user
    // request, 2026-12-10).
    inAir = self.sessionState == "playing" && !self isOnGround();
    if (!inAir)
    {
        self.assistClientTurnThisJump = false;
    }
    else if (!self jumpStartedWithoutForward() && self forwardButtonPressed() &&
             (self moveLeftButtonPressed() || self moveRightButtonPressed()))
    {
        self.assistClientTurnThisJump = true;
    }
    wanted = self isAutoStrafeEnabled() && inAir && self.assistClientTurnThisJump;
    if (turning)
    {
        self.assistClientTurnUnansweredStarts = 0;
    }
    if (wanted && turning && !self.assistClientTurnNative)
    {
        // The start commands have set cl_yawspeed to opencj_turn_rate and hold +left.
        self setAutoStrafeClientTurn(true);
        self.assistClientTurnNative = true;
    }
    if (!wanted && self.assistClientTurnNative)
    {
        self setAutoStrafeClientTurn(false);
        self.assistClientTurnNative = false;
        // Stops the turn at once; the stop commands then give the player's value back.
        self setClientCvar("cl_yawspeed", 0);
    }
    if (wanted == turning)
    {
        self.assistClientTurnRequested = undefined;
        return;
    }
    // A landing while typing already stopped the turn above (cl_yawspeed 0); the
    // stop commands give the player's settings back once the chat is closed. A
    // start that waits keeps the server-turned view meanwhile.
    if (self isChatOrMenuOpen())
    {
        return;
    }
    maxUnansweredStarts = 5;
    if (wanted && self.assistClientTurnUnansweredStarts >= maxUnansweredStarts)
    {
        return;
    }
    retryMs = 300;
    if (isDefined(self.assistClientTurnRequested) && self.assistClientTurnRequested == wanted &&
        getTime() - self.assistClientTurnRequestTime < retryMs)
    {
        return;
    }
    self.assistClientTurnRequested = wanted;
    self.assistClientTurnRequestTime = getTime();
    if (wanted)
    {
        self.assistClientTurnUnansweredStarts++;
        // The turn starts with the strafe's own turn rate, so the view keeps
        // turning when the mouse is locked instead of standing still until the
        // first rate arrives.
        self setClientCvar("opencj_turn_rate", self getAutoStrafeStartTurnRate());
        self execClientCmd("vstr opencj_turn_start");
    }
    else
    {
        self execClientCmd("vstr opencj_turn_restore");
    }
}

// Hax 200 joins auto-FPS's choice while the player allows hax FPS (!hax), so a
// change of that setting applies within a server frame.
_syncAutoFPSHaxRates()
{
    allowHax = self openCJ\settings::getSetting(level.allowHaxStr);
    useHaxRates = isDefined(allowHax) && allowHax;
    if (isDefined(self.assistAutoFPSHaxRates) && self.assistAutoFPSHaxRates == useHaxRates)
    {
        return;
    }
    self.assistAutoFPSHaxRates = useHaxRates;
    self setAutoFPSHaxRates(useHaxRates);
}

_startAutoFPS()
{
    // Remember the player's own FPS before the server starts changing it.
    self.assistRestoreFPS = intOrUndefined(self getUserInfo("com_maxfps"));
    self setAutoFPSEnabled(true);
    self.assistAutoFPSActive = true;
    self.assistAutoFPSHaxRates = undefined;
    self _syncAutoFPSHaxRates();

    // More packets per second let the server see strafe switches sooner, so FPS
    // changes arrive earlier. Only for clients that report their own value (the
    // client mod registers it), so it can be given back.
    maxPackets = intOrUndefined(self getUserInfo("cl_maxpackets"));
    if (isDefined(maxPackets) && maxPackets < level.assistsMaxPackets)
    {
        self.assistRestoreMaxPackets = maxPackets;
        self setClientCvar("cl_maxpackets", level.assistsMaxPackets);
    }
}

_stopAutoFPS()
{
    self setAutoFPSEnabled(false);
    self.assistAutoFPSActive = false;
    if (isDefined(self.assistRestoreFPS))
    {
        self setClientCvar("com_maxfps", self.assistRestoreFPS);
    }
    self.assistRestoreFPS = undefined;
    if (isDefined(self.assistRestoreMaxPackets))
    {
        self setClientCvar("cl_maxpackets", self.assistRestoreMaxPackets);
    }
    self.assistRestoreMaxPackets = undefined;
}
