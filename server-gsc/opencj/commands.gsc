#include openCJ\util;

onInit()
{
    openCJ\commands_base::registerCommand(
        "sqlstats", "Show SQL queue, latency and failure diagnostics.",
        openCJ\mySQL::showStats, 0, 0, "uber");

    cmd = openCJ\commands_base::registerCommand("ip", "Shows you your own ip using getip() function", ::_onCommandShowIP, 0, 0);
    openCJ\commands_base::addAlias(cmd, "showip");

    cmd = openCJ\commands_base::registerCommand("resetrun", "Resets your current run.", ::_onCommandResetRun, 0, 0);
    openCJ\commands_base::addAlias(cmd, "reset");

    cmd = openCJ\commands_base::registerCommand("toggletarget", "Toggles a reference target.", ::_onCommandToggleTarget, 0, 0);
    openCJ\commands_base::addAlias(cmd, "target");

    cmd = openCJ\commands_base::registerCommand(
        "playerid", "Show your playerID, or online players' IDs. Usage: !playerid [player]",
        ::_onCmdPID, 0, 1);
    openCJ\commands_base::addAlias(cmd, "pid");

    cmd = openCJ\commands_base::registerCommand("saverun", "Save your current run. Usage: !saverun [label]", ::_onCmdSaveRun, 0, 1);
    cmd = openCJ\commands_base::registerCommand("pauserun", "Pause your current run", ::_onCmdPauseRun, 0, 0);
    openCJ\commands_base::addAlias(cmd, "p");
    cmd = openCJ\commands_base::registerCommand("resumerun", "Resume your current run", ::_onCmdResumeRun, 0, 0);
    openCJ\commands_base::addAlias(cmd, "r");

    cmd = openCJ\commands_base::registerCommand("restoreposition", "Restore your last used run", ::_onCmdRestorePosition, 0, 0);
    openCJ\commands_base::addAlias(cmd, "restorerun");
    openCJ\commands_base::addAlias(cmd, "rp");
    openCJ\commands_base::addAlias(cmd, "historyload");

    cmd = openCJ\commands_base::registerCommand("runs", "List your runs or load a specific run. Usage: !runs [runID]", ::_onCmdRuns, 0, 1);
    openCJ\commands_base::addAlias(cmd, "historyloads");

    cmd = openCJ\commands_base::registerCommand("ts", "Teleport to a specific player's save", ::_onCmdTeleSave, 1, 1);
    cmd = openCJ\commands_base::registerCommand("tp", "Teleport to a specific player's position", ::_onCmdTelePos, 1, 1);

    cmd = openCJ\commands_base::registerCommand("maplist", "List currently available maps.", ::_onCommandMapList, 0, 0);
    openCJ\commands_base::addAlias(cmd, "maps");

    // Useful admin commands for debugging maps
    cmd = openCJ\commands_base::registerCommand("ent", "Teleport to an entity", ::_onCmdEntTele, 1, 2, "mapdebug");
    cmd = openCJ\commands_base::registerCommand("setorigin",
        "Teleport to a position, optionally facing a yaw angle. Usage: !setorigin <x> <y> <z> [yaw]",
        ::_onCmdSetOrigin, 3, 4, "mapdebug");
}

onPlayerDisconnect()
{
    self cancelRestoreLookup();
    if (isDefined(self.targetRef))
    {
        self.targetRef delete();
    }
}

_onCommandMapList(args)
{
    maps = openCJ\maps::voteMaps(self.permissions);
    maxCharsPerLine = 100;
    mapStr = "";
    mapListNr = 1;
    for (i = 0; i < maps.size; i++)
    {
        mapName = maps[i]["name"];
        if ((mapStr.size + mapName.size) > maxCharsPerLine)
        {
            self sendLocalChatMessage("Maps (" + mapListNr + "): " + mapStr);
            mapListNr++;
            mapStr = mapName;
        }
        else
        {
            if (i != 0)
            {
                mapStr += ", ";
            }
            mapStr += mapName;
        }
    }
    self sendLocalChatMessage("Maps (" + mapListNr + "): " + mapStr);
}

_onCommandToggleTarget(args)
{
    if (isDefined(self.targetRef)) 
    {
        self.targetRef delete();
        self iPrintLn("^3[Target beta] Removed target");
    } 
    else 
    {
        targetRef = spawn("script_model", self getOrigin());
        targetRef setModel("body_mp_usmc_specops"); // @TODO: change to something simple
        targetRef hide();
        targetRef showToPlayer(self);
        self iPrintLn("^3[Target beta] Added target!");
        self.targetRef = targetRef;
    }
}

_onCommandShowIP(args)
{
    self sendLocalChatMessage("Your IP is: " + self getip());
}

_onCmdPID(args)
{
    if (args.size > 0)
    {
        matches = openCJ\moderation::matchOnlinePlayers(args[0]);
        if (matches.size == 0)
        {
            self sendLocalChatMessage("No online player matches '" + args[0] + "'.", true);
            return;
        }
        self sendLocalChatMessage(openCJ\moderation::describePlayers(matches));
        return;
    }
    if (self openCJ\login::isLoggedIn())
    {
        self sendLocalChatMessage("Your playerID is: " + self openCJ\login::getPlayerID());
    }
    else
    {
        self sendLocalChatMessage("^1You are not logged in");
    }
}

_onCommandResetRun(args)
{
    self thread _resetRunInNextFrame();
}

// Chat commands run inside the client-command callback, between server frames.
// A reset of a run with nothing stored respawns the player at once, and the
// engine's spawn needs the shared game state (bgs) that only exists during a
// frame: spawning here crashed the server (ClientSpawn -> BG_UpdatePlayerDObj
// with a null bgs). Waiting one server frame runs the reset inside G_RunFrame.
_resetRunInNextFrame()
{
    self endon("disconnect");
    wait 0.05;
    self openCJ\playerRuns::stopRun(true);
}

_onCmdSaveRun(args)
{
    runLabel = "";
    if (args.size > 0)
    {
        runLabel = args[0];
    }
    self thread openCJ\playerRuns::saveRun(runLabel);
}

_onCmdPauseRun(args)
{
    if (self openCJ\playerRuns::hasRunID())
    {
        self thread openCJ\cheating::setCheating(true);
    }
    else
    {
        self sendLocalChatMessage("You are not in a run", true);
    }
}

_onCmdResumeRun(args)
{
    failed = true;
    cheatingFlag = level.saveFlags[level.saveFlagName_cheating];
    backwardsCount = self savePosition_selectWithoutFlag(cheatingFlag);
    if (isDefined(backwardsCount)) // If not defined, could not be found
    {
        if (self openCJ\savePosition::canLoadError(backwardsCount) == 0)
        {
            self openCJ\savePosition::resetBackwardsCount();
            self openCJ\events\eventHandler::onLoadPositionRequest(backwardsCount);
            failed = false;
        }
    }

    if (failed)
    {
        historyInfo = self savePosition_historyInfo();
        retainedSaveCount = historyInfo[0];
        if (self openCJ\historySave::maybePrefetch(retainedSaveCount - 1))
        {
            self sendLocalChatMessage("Loading older saves. Try again shortly.");
            return;
        }
        self sendLocalChatMessage("Could not find a safe position in the available save history.", true);
    }
}

_onCmdRestorePosition(args)
{
    self thread _restoreLastRun();
}

_onCmdRuns(args)
{
    if (args.size == 0)
    {
        self thread _listRunsInChat();
        return;
    }
    if (!isValidInt(args[0]))
    {
        self sendLocalChatMessage("Usage: !runs [runID]", true);
        return;
    }
    runID = int(args[0]);
    self thread openCJ\playerRuns::restoreRun(runID);
}

// List the newest unfinished runs on this map that can be restored, like the runs menu.
_listRunsInChat()
{
    self endon("disconnect");
    if (!self openCJ\playerRuns::_canAccessRuns())
    {
        return;
    }
    maxListedRuns = 5;
    excludeCurrentRun = "";
    if (self openCJ\playerRuns::hasRunID())
    {
        excludeCurrentRun = " AND pr.runID != " + self openCJ\playerRuns::getRunID();
    }
    query = "SELECT pr.runID, rl.runLabel, pr.timePlayed "
            + "FROM playerRuns pr "
            + "LEFT JOIN runLabels rl ON rl.runID = pr.runID "
            + "WHERE pr.playerID = " + self openCJ\login::getPlayerID()
            + " AND pr.mapID = " + openCJ\mapID::getMapID()
            + " AND pr.finishTimeStamp IS NULL AND pr.finishcpID IS NULL"
            + " AND pr.archived = False" + excludeCurrentRun
            + " AND EXISTS (SELECT 1 FROM playerSaves ps WHERE ps.runID = pr.runID)"
            + " ORDER BY pr.lastUsedTimeStamp DESC, pr.runID DESC"
            + " LIMIT " + maxListedRuns;
    rows = self openCJ\mySQL::mysqlAsyncRead(query);
    if (!isDefined(rows))
    {
        self sendLocalChatMessage("Could not load your runs right now. Try again later.", true);
        return;
    }
    if (rows.size == 0)
    {
        self sendLocalChatMessage("You have no other unfinished runs on this map.");
        return;
    }

    runIDColumn = 0;
    labelColumn = 1;
    timePlayedColumn = 2;
    self sendLocalChatMessage("Your latest unfinished runs on this map:");
    for (i = 0; i < rows.size; i++)
    {
        line = "^3" + rows[i][runIDColumn] + "^7: " +
               formatTimeString(int(rows[i][timePlayedColumn]), true);
        label = rows[i][labelColumn];
        if (isDefined(label) && label != "")
        {
            line += " (" + label + ")";
        }
        self sendLocalChatMessage(line);
    }
    self sendLocalChatMessage("Use ^3!runs <runID>^7 to continue one, or open the runs menu.");
}

// Restore the newest eligible run only while this lookup still belongs to the player.
// Every login creates a run before the player moves, so the newest runs on a map are
// often empty. Like the runs menu and !runs, only a run with a save can be restored.
_restoreLastRun(excludedRunID)
{
    self endon("disconnect");
    if (isDefined(self.cpc))
    {
        self sendLocalChatMessage("Exit checkpoint editing with !cpc close before restoring a run.", true);
        return;
    }
    self endon("cpc_started");
    if (!self openCJ\playerRuns::_canAccessRuns())
    {
        return;
    }

    if (!isDefined(excludedRunID) && self openCJ\playerRuns::hasRunID())
    {
        excludedRunID = self openCJ\playerRuns::getRunID();
    }
    excludeCurrentRun = "";
    if (isDefined(excludedRunID))
    {
        excludeCurrentRun = " AND runID != " + excludedRunID;
    }
    query = "SELECT runID FROM playerRuns "
            + "WHERE playerID = " + self openCJ\login::getPlayerID()
            + " AND finishTimeStamp IS NULL"
            + " AND mapID = " + openCJ\mapID::getMapID()
            + excludeCurrentRun
            + " AND archived = False"
            + " AND EXISTS (SELECT 1 FROM playerSaves ps WHERE ps.runID = playerRuns.runID)"
            + " ORDER BY lastUsedTimeStamp DESC, runID DESC LIMIT 1";

    request = self _beginRestoreLookup();
    // Scoped cancellation uses the native menu-read policy, with a scope separate from UI menus.
    result = self openCJ\mySQL::_request(query, level.sqlConstants.policyMenu, "", request.scope,
                                       level.sqlConstants.defaultQueueWaitMs, true);
    // Cancellation can arrive after SQL completion but before this thread resumes.
    if (!isDefined(self.latestRunLookup) || self.latestRunLookup != request)
    {
        return;
    }
    self.latestRunLookup = undefined;
    rows = result.rows;
    if (!isDefined(rows))
    {
        self sendLocalChatMessage("Failed to restore position, please use runs menu instead", true);
        return;
    }
    if (rows.size == 0 || !isDefined(rows[0][0]))
    {
        self sendLocalChatMessage("You have no saved run to restore on this map.");
        return;
    }
    restoredRunID = int(rows[0][0]);
    if (!isDefined(excludedRunID) || restoredRunID != excludedRunID)
    {
        // The loader owns success/failure messages; selecting a row is not a successful restore.
        self openCJ\playerRuns::restoreRun(restoredRunID);
    }
}

// Give each lookup its own scope, including after an entity slot is reused.
_beginRestoreLookup()
{
    self cancelRestoreLookup();
    if (!isDefined(level.latestRunLookupSequence))
    {
        level.latestRunLookupSequence = 0;
    }
    level.latestRunLookupSequence++;
    request = spawnStruct();
    request.scope = "run-restore:" + self getEntityNumber() + ":" + level.latestRunLookupSequence;
    self.latestRunLookup = request;
    return request;
}

// Stop obsolete reads while retaining completion so waiting callers can finish normally.
cancelRestoreLookup()
{
    if (!isDefined(self.latestRunLookup))
    {
        return;
    }
    request = self.latestRunLookup;
    self.latestRunLookup = undefined;
    mysql_async_cancel(request.scope, level.sqlConstants.scopeExact,
                       level.sqlConstants.retainCompletion);
}

// Useful commands for debugging maps

// Validate the selected entity before marking the run assisted and moving the player.
_onCmdEntTele(args)
{
    if (self.sessionState != "playing")
    {
        return;
    }
    if (!isDefined(args) || args.size == 0)
    {
        return;
    }
    targetName = args[0];
    entities = getEntArray(targetName, "targetname");
    if (!isDefined(entities) || entities.size == 0)
    {
        self sendLocalChatMessage("Entity not found", true);
        return;
    }
    entityIndex = 0;
    if (args.size > 1)
    {
        entityIndex = _parseTeleportInteger(args[1]);
    }
    if (!isDefined(entityIndex) || entityIndex < 0 || entityIndex >= entities.size)
    {
        self sendLocalChatMessage("Use an entity index from 0 to " + (entities.size - 1), true);
        return;
    }

    self openCJ\cheating::setCheating(true);
    self _teleportTo(entities[entityIndex].origin, undefined);
    self sendLocalChatMessage("Teleported you to entity: " + targetName + "[" + entityIndex + "]");
}

_onCmdSetOrigin(args)
{
    if (self.sessionState != "playing")
    {
        return;
    }
    // Command registration allows three coordinates and an optional yaw.
    numbers = [];
    for (i = 0; i < args.size; i++)
    {
        numbers[i] = _parseTeleportInteger(args[i]);
        if (!isDefined(numbers[i]))
        {
            self sendLocalChatMessage("Use integers, for example: !setorigin -10 20 30 90", true);
            return;
        }
    }
    angles = undefined;
    if (numbers.size > 3)
    {
        // Keep the current pitch so only the direction faced changes.
        angles = (self getPlayerAngles()[0], numbers[3], 0);
    }

    // Administrative movement must not leave an ordinary competitive run eligible to continue.
    self openCJ\cheating::setCheating(true);
    self _teleportTo((numbers[0], numbers[1], numbers[2]), angles);
}

// Move the player, and turn them when angles are given, also while noclip holds them.
_teleportTo(origin, angles)
{
    self openCJ\mapBoost::cancel();
    if (self openCJ\noclip::hasNoclip())
    {
        self openCJ\noclip::moveNoclipAnchor(origin);
    }
    self setOrigin(origin);
    if (isDefined(angles))
    {
        self setPlayerAngles(angles);
    }
}

// Require canonical signed decimal input: the legacy native validator also accepts numeric prefixes.
_parseTeleportInteger(text)
{
    if (!isValidInt(text))
    {
        return undefined;
    }
    value = int(text);
    if ("" + value != text)
    {
        return undefined;
    }
    return value;
}

_onCmdTeleSave(args)
{
    self thread _teleportToPlayer(args, true);
}

_onCmdTelePos(args)
{
    self thread _teleportToPlayer(args, false);
}

// Resolve command text before starting the player's teleport operation.
_teleportToPlayer(args, teleportToSave)
{
    if (args.size != 1)
    {
        return;
    }
    targetPlayer = findPlayerByArg(args[0]);
    if (!isDefined(targetPlayer))
    {
        self sendLocalChatMessage("Target player could not be found", true);
        return;
    }
    if (targetPlayer == self)
    {
        self sendLocalChatMessage("You're already at your own location..", true);
        return;
    }
    self teleportToPlayer(targetPlayer, teleportToSave);
}

// Move to a resolved target only after this operation's spawn has succeeded.
teleportToPlayer(targetPlayer, teleportToSave)
{
    self notify("command_teleport_changed");
    self endon("command_teleport_changed");
    self endon("disconnect");
    self endon("cpc_started");
    if (self.sessionState != "playing" && self.sessionState != "spectator")
    {
        return;
    }

    // Mark assistance before spawning so no intervening save can look competitive.
    self openCJ\cheating::setCheating(true);
    if (self isSpectator())
    {
        waittillframeend;
        expectedSpawnVersion = 1;
        if (isDefined(self.spawnRequestVersion))
        {
            expectedSpawnVersion = self.spawnRequestVersion + 1;
        }
        // The spawn routine has bounded SQL waits and can return without spawning.
        self openCJ\events\spawnPlayer::main();
        waittillframeend;
        if (self.sessionState != "playing" || self.spawnRequestVersion != expectedSpawnVersion)
        {
            return;
        }
    }
    if (!isDefined(targetPlayer))
    {
        self sendLocalChatMessage("Target player disconnected before teleporting", true);
        return;
    }

    useCurrentPosition = !teleportToSave;
    if (teleportToSave)
    {
        savedPositionIndex = targetPlayer openCJ\savePosition::getBackwardsCount();
        savedPosition = targetPlayer openCJ\savePosition::getSavedPosition(savedPositionIndex);
        if (isDefined(savedPosition))
        {
            self sendLocalChatMessage("Teleported you to target player's save");
            self _teleportTo(savedPosition.origin, savedPosition.angles);
        }
        else
        {
            self sendLocalChatMessage("Target player save not available, teleporting to position", true);
            useCurrentPosition = true;
        }
    }
    if (useCurrentPosition)
    {
        self _teleportTo(targetPlayer getOrigin(), targetPlayer getPlayerAngles());
    }
}
