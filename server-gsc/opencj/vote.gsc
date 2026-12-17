#include openCJ\util;

onInit()
{
    // Stock callvote bypasses OpenCJ's map-pool and cooldown checks.
    setCvar("g_allowVote", 0);
    voteCommand = openCJ\commands_base::registerCommand(
        "vote", "Vote for something. Usage: !vote <extend|end|map mp_mapname|yes|no>",
        ::vote, 1, 2);
    openCJ\commands_base::addAlias(voteCommand, "v");

    restartCommand = openCJ\commands_base::registerCommand(
        "maprestart", "Restart the current map", ::onCmdRestartMap, 0, 0, "maprestart");
    openCJ\commands_base::addAlias(restartCommand, "restartmap");

    level.vote = undefined;
    level.autoExtendThreshold = 5 * 60; // Seconds remaining before an automatic extend vote.

    _initVoteRules();

    thread _autoExtendTimeLoop();
}

// Thresholds, pauses and the countdown strip of player votes. Runs during level init.
_initVoteRules()
{
    // A map vote passes only when this share of the active players votes yes, so
    // players who are busy jumping and do not vote keep the map.
    level.mapVoteYesPercent = 60;
    // A new map cannot be voted away at once, and a failed map vote pauses the next one.
    level.mapVoteProtectedStartSeconds = 10 * 60;
    level.mapVotePauseAfterFailSeconds = 5 * 60;
    level.mapVoteBlockedUntilMs = 0;
    level.voteDurationSeconds = 30;
    // Titles longer than this many characters use the vote panel's smaller title
    // text. Every map name up to 17 characters keeps 10% of the title width free at
    // the normal size; mp_raymanadventure (18) would keep only 7.6 of 89 units.
    level.voteLongTitleCharacters = 17;
    // The countdown strip runs along the vote panel's top edge (hud.menu VOTE_X, VOTE_Y, VOTE_W).
    level.votePanelLeftUnits = -170;
    level.votePanelTopUnits = -83;
    level.votePanelWidthUnits = 160;
    level.voteTimeStripHeightUnits = 2;
    // The countdown strip draws with this material; precaching it twice is harmless.
    precacheShader("white");
}

onCmdRestartMap(args)
{
    _changeMap(getCvar("mapname"));
}

onRemainingTimeIncreased() // Also called when end map vote changes remaining time, so be wary
{
    if (level.remainingTimeSeconds >= level.autoExtendThreshold)
    {
        // Time *increased* to above the auto extend threshold, so reset variable
        level.hasRequestedAutoExtend = false;
    }
}

_autoExtendTimeLoop() // For auto extend time
{
    level endon("map_ended");
    level endon("game_ended");

    level.hasRequestedAutoExtend = false;
    while (1)
    {
        if (!level.hasRequestedAutoExtend && (level.remainingTimeSeconds < level.autoExtendThreshold))
        {
            // Always call an auto extend vote when the time is low enough
            _setupVote(undefined, "Extend time (30m)", undefined);
            level.hasRequestedAutoExtend = true;
        }
        wait .1;
    }
}

voteSingleArg(arg) // Helper for externally calling vote command
{
    args = [];
    args[0] = arg;
    vote(args);
}

// Cast a ballot in the active vote, or start a permitted map/extension vote.
vote(args) // args[0] = map, extend, yes/no
{
    if(!self openCJ\login::isLoggedIn())
    {
        return;
    }

    if(isValidBool(args[0]) && isDefined(level.vote))
    {
        votesYes = strToBool(args[0]);
        if(isDefined(self.vote) && self.vote == votesYes)
        {
            return;
        }

        self.vote = votesYes;
        level _updateVoteCount();
        return;
    }

    voteAction = toLower(args[0]);
    if(!isVoteAction(voteAction, args.size))
    {
        self sendLocalChatMessage(level.commands["vote"].help, true);
        return;
    }

    // The cooldown is set when this player's login finishes.
    if(!isDefined(self.canVoteAt))
    {
        self iprintln("You can vote once you are logged in");
        return;
    }
    cooldownSecondsLeft = int(self.canVoteAt - (getTime() / 1000) + 0.5);
    if(cooldownSecondsLeft > 0 && !self _skipsVoteCooldown())
    {
        self iprintln("You can vote in another ^1" + cooldownSecondsLeft + "^7 seconds");
        return;
    }

    // Do not race a scheduled automatic vote with a player-created vote.
    if(isDefined(level.isAutoExtendQueued) && level.isAutoExtendQueued)
    {
        return;
    }

    if((voteAction == "map" || voteAction == "end") && !self _mayStartMapVote())
    {
        return;
    }

    if(voteAction == "map")
    {
        requestedMapName = toLower(args[1]);
        self thread _doVoteMap(requestedMapName);
    }
    else if(voteAction == "extend")
    {
        self thread _doVoteExtend();
    }
    else if(voteAction == "end")
    {
        self thread _doVoteEnd();
    }
}

// New maps and the minutes after a failed map vote are protected from map votes,
// except for uber-admins and a player who is the only active player.
_mayStartMapVote()
{
    if (self _skipsVoteCooldown() || self _isOnlyActivePlayer())
    {
        return true;
    }

    protectedSecondsLeft = level.mapVoteProtectedStartSeconds
        - int(openCJ\timeLimit::getTimePassedMs() / 1000);
    if (protectedSecondsLeft > 0)
    {
        self sendLocalChatMessage("Map votes open " + _minutesText(protectedSecondsLeft)
            + " after the map started", true);
        return false;
    }

    pausedSecondsLeft = int((level.mapVoteBlockedUntilMs - getTime()) / 1000);
    if (pausedSecondsLeft > 0)
    {
        self sendLocalChatMessage("A map vote just failed. Map votes open again in "
            + _minutesText(pausedSecondsLeft), true);
        return false;
    }
    return true;
}

// Whole minutes, rounded up, for messages about waiting times.
_minutesText(seconds)
{
    minutes = int((seconds + 59) / 60);
    if (minutes == 1)
    {
        return "1 minute";
    }
    return minutes + " minutes";
}

// True when no other logged-in player is active (not AFK).
_isOnlyActivePlayer()
{
    players = getEntArray("player", "classname");
    for (i = 0; i < players.size; i++)
    {
        otherPlayer = players[i];
        if (otherPlayer == self || !otherPlayer openCJ\login::isLoggedIn())
        {
            continue;
        }
        if (!otherPlayer openCJ\AFK::isAFK())
        {
            return false;
        }
    }
    return true;
}

// True for the words !vote understands: a ballot (yes/no, also without an active
// vote), or a request for a map, an extension or the end of the map.
isVoteAction(voteAction, argumentCount)
{
    if(isValidBool(voteAction))
    {
        return true;
    }
    if(voteAction == "map")
    {
        return argumentCount == 2;
    }
    return voteAction == "extend" || voteAction == "end";
}

onPlayerLogin()
{
    if(isDefined(level.vote))
    {
        self _showVoteTimeStrip();
        // A new active player raises the number of yes votes a vote needs.
        level _updateVoteCount();
    }
    else
    {
        self _clearVoteDisplay();
    }

    newPlayerCooldownSeconds = 5 * 60;
    self _setVoteCooldown(newPlayerCooldownSeconds);
    self thread menuResponse();
}

// An uber-admin never waits to start a vote, also before entering their admin
// code: skipping the wait gives a copied login token nothing beyond earlier
// votes, while voting for maps outside the pool still needs the unlock.
_skipsVoteCooldown()
{
    return openCJ\permissions::isUberMask(self openCJ\adminUnlock::storedPermissions());
}

_setVoteCooldown(cooldownSeconds)
{
    if (self _skipsVoteCooldown())
    {
        cooldownSeconds = 0;
    }
    self.canVoteAt = (getTime() / 1000) + cooldownSeconds;
}

menuResponse()
{
    self endon("disconnect");

    while (1)
    {
        self waittill("menuresponse", menu, response);
        if (response == "cjvoteyes")
        {
            self voteSingleArg("yes");
        }
        else if (response == "cjvoteno")
        {
            self voteSingleArg("no");
        }
    }
}

getMapImage(mapName)
{
    if(isDefined(mapName))
    {
        if(getCodVersion() == 4)
        {
            return openCJ\maps::previewImage(mapName);
        }
        switch(mapName)
        {
        case "jm_pier_2":
        {
            return "jhs_jm_pier_2";
        }
        }
    }
    return "default";
}

// The cell selector for getMapImage(): see openCJ\maps::previewSelector().
getMapImageSelector(mapName)
{
    if (isDefined(mapName) && getCodVersion() == 4)
    {
        return openCJ\maps::previewSelector(mapName);
    }
    return level.genericPreviewSelector;
}

// The leaving player is still in the player list during this callback.
onPlayerDisconnect()
{
    level _updateVoteCount(self);
}

onAFKChanged(isNowAFK)
{
    level _updateVoteCount();
}

queueAutoExtendVote()
{
    if (!isDefined(level.hasAutoExtended) || !level.hasAutoExtended && !level.isAutoExtendQueued)
    {
        level.isAutoExtendQueued = true;
    }
}

// Resolve the player's map request before creating any shared vote state.
_doVoteMap(requestedMapName)
{
    self endon("disconnect");
    // The command layer already refuses votes during the end-of-map vote; this
    // keeps every other caller from starting one then too.
    if (!openCJ\menus\endMapVote::isIdle())
    {
        self iprintln("The map is already ending");
        return;
    }

    if (isDefined(level.vote))
    {
        self iprintln("Another vote is already in progress");
        return;
    }

    selectedMapName = self _findMapByName(requestedMapName);
    if (!isDefined(selectedMapName))
    {
        return;
    }
    if (selectedMapName == getCvar("mapname"))
    {
        self sendLocalChatMessage("You can't vote for the current map", true);
        return;
    }

    _setupVote(selectedMapName, selectedMapName, self);
}

_doVoteExtend()
{
    self endon("disconnect");
    // Same end-of-map rule as _doVoteMap and _doVoteEnd.
    if (!openCJ\menus\endMapVote::isIdle())
    {
        self iprintln("The map is already ending");
        return;
    }

    _setupVote(undefined, "Extend time (30m)", self);
}

// Vote to end the map now; a passed vote starts the end-of-map vote at once.
_doVoteEnd()
{
    self endon("disconnect");
    if (!openCJ\menus\endMapVote::isIdle())
    {
        self iprintln("The map is already ending");
        return;
    }
    _setupVote(undefined, "End map now", self, "end");
}

// Create one shared vote, clear old ballots, and start its timer if still needed.
// A vote changes to mapName when given, ends the map for voteKind "end", and
// otherwise extends the time. voteTitle is the panel's title line.
_setupVote(mapName, voteTitle, initiatingPlayer, voteKind)
{
    // Only one vote at a time
    if (isDefined(level.vote))
    {
        if (isDefined(initiatingPlayer))
        {
            initiatingPlayer iprintln("Another vote is already in progress");
        }
        return;
    }

    if (isDefined(initiatingPlayer))
    {
        repeatVoteCooldownSeconds = 2 * 60;
        initiatingPlayer _setVoteCooldown(repeatVoteCooldownSeconds);
    }

    level.vote = spawnStruct();
    level.vote.str = voteTitle;
    if (isDefined(mapName))
    {
        level.vote.map = mapName;
        level.vote.kind = "map";
    }
    else if (isDefined(voteKind) && voteKind == "end")
    {
        level.vote.endMap = true;
        level.vote.kind = "end";
    }
    else
    {
        level.vote.extend = true;
        level.vote.kind = "extend";
    }
    level.vote.mapImage = getMapImage(mapName);
    level.vote.mapImageSelector = getMapImageSelector(mapName);
    level.vote.yesCount = 0;
    level.vote.noCount = 0;
    level.vote.timeLeft = level.voteDurationSeconds;

    // Initialize all players' initial votes
    players = getEntArray("player", "classname");
    for (i = 0; i < players.size; i++)
    {
        players[i].vote = undefined;
        if (players[i] openCJ\login::isLoggedIn())
        {
            players[i] _showVoteTimeStrip();
        }
    }

    // Let everyone know
    if (isDefined(initiatingPlayer))
    {
        iprintln(initiatingPlayer.name + " ^7started a vote");
        initiatingPlayer.vote = true;
    }
    else
    {
        iprintln("Automatic extend time vote");
    }
    // Publishes the panel to everyone, or decides the vote at once (a player alone).
    level _updateVoteCount();

    // Keep monitoring the vote
    if (isDefined(level.vote)) // Could have already passed/failed immediately
    {
        level thread _monitorVote();
    }
}

// Exact names take priority; partial names must identify one eligible installed map.
_findMapByName(searchText)
{
    searchText = toLower(searchText);

    // Exact names also cover maps installed since the catalogue was loaded.
    if (openCJ\maps::canVoteMap(searchText, self.permissions))
    {
        return searchText;
    }

    // An exact hidden name must give the same reply as a missing map, even if a variant is eligible.
    matchingMapNames = [];
    if (searchText != "" && !opencjMapExists(searchText))
    {
        eligibleMaps = openCJ\maps::voteMaps(self.permissions);
        for (i = 0; i < eligibleMaps.size; i++)
        {
            mapName = eligibleMaps[i]["name"];
            if (isSubStr(mapName, searchText))
            {
                matchingMapNames[matchingMapNames.size] = mapName;
            }
        }
    }

    if (matchingMapNames.size == 1)
    {
        return matchingMapNames[0];
    }

    // Longer lists do not fit usefully in a chat response.
    maxListedMatches = 5;
    if (matchingMapNames.size > maxListedMatches)
    {
        self sendLocalChatMessage(
            "Too many available maps match (" + matchingMapNames.size + ")", true);
    }
    else if (matchingMapNames.size > 1)
    {
        self sendLocalChatMessage(
            "Available matches: " + arrayConcat(matchingMapNames, ", "), true);
    }
    else
    {
        self sendLocalChatMessage("Map doesn't exist.", true);
    }
    return undefined;
}

// Count the ballots and decide the vote as soon as its result can no longer change:
// it passes once enough players voted yes, and fails once yes cannot reach that
// number even if every remaining active player voted yes. Otherwise everyone's
// panel is refreshed. leavingPlayer is a disconnecting player whose ballot no
// longer counts; it is still in the player list during the disconnect callback.
_updateVoteCount(leavingPlayer)
{
    if(!isDefined(level.vote))
    {
        return;
    }

    yesCount = 0;
    noCount = 0;
    eligibleCount = 0;

    players = getEntArray("player", "classname");
    for(i = 0; i < players.size; i++)
    {
        voter = players[i];
        if (isDefined(leavingPlayer) && voter == leavingPlayer)
        {
            continue;
        }
        if (!voter openCJ\login::isLoggedIn())
        {
            continue;
        }
        if (isDefined(voter.vote))
        {
            if (voter.vote)
            {
                yesCount++;
            }
            else
            {
                noCount++;
            }
            // A player who voted counts, also after going AFK.
            eligibleCount++;
        }
        else if (!voter openCJ\AFK::isAFK())
        {
            eligibleCount++;
        }
    }

    level.vote.yesCount = yesCount;
    level.vote.noCount = noCount;
    level.vote.yesNeeded = _yesVotesNeeded(eligibleCount);
    level.vote.noVotesToFail = eligibleCount - level.vote.yesNeeded + 1;

    // With nobody active the vote simply runs out and fails.
    if (eligibleCount > 0 && yesCount >= level.vote.yesNeeded)
    {
        _voteSuccess();
        return;
    }
    if (eligibleCount > 0 && noCount >= level.vote.noVotesToFail)
    {
        _voteFailed();
        return;
    }

    for(i = 0; i < players.size; i++)
    {
        if (isDefined(leavingPlayer) && players[i] == leavingPlayer)
        {
            continue;
        }
        if(players[i] openCJ\login::isLoggedIn())
        {
            players[i] _publishVote();
        }
    }
}

// Yes votes a vote needs out of eligibleCount active players: more than half for
// an extension, mapVoteYesPercent (rounded up) for a map change or end.
_yesVotesNeeded(eligibleCount)
{
    if (level.vote.kind == "extend")
    {
        return int(eligibleCount / 2) + 1;
    }
    // Round up: 60% of 4 players is 2.4, so 3 must vote yes.
    roundUpPercent = 99;
    return int((eligibleCount * level.mapVoteYesPercent + roundUpPercent) / 100);
}

// Fraction of a side's target reached, for the result bar; 1 when there is no target.
_fractionOfTarget(count, target)
{
    if (target <= 0)
    {
        return 1;
    }
    if (count >= target)
    {
        return 1;
    }
    return count / target;
}

// Send this player everything the vote panel shows. The countdown is sent each
// second by the vote timer; the strip along the top animates on its own.
_publishVote()
{
    vote = level.vote;
    yesStillNeeded = vote.yesNeeded - vote.yesCount;
    if (yesStillNeeded < 1)
    {
        yesStillNeeded = 1;
    }

    ownBallot = "";
    if (isDefined(self.vote))
    {
        if (self.vote)
        {
            ownBallot = "yes";
        }
        else
        {
            ownBallot = "no";
        }
    }

    titleSize = "normal";
    if (vote.str.size > level.voteLongTitleCharacters)
    {
        titleSize = "small";
    }

    displayValues = [];
    displayValues["openCJ_voteKind"] = vote.kind;
    displayValues["openCJ_mapvoteImage"] = vote.mapImage;
    displayValues["openCJ_mapvoteImageSelector"] = "" + vote.mapImageSelector;
    displayValues["openCJ_voteTitleSize"] = titleSize;
    displayValues["openCJ_voteStatus"] = "Needs " + yesStillNeeded + " more yes";
    displayValues["openCJ_voteYes"] = "" + vote.yesCount;
    displayValues["openCJ_voteNo"] = "" + vote.noCount;
    displayValues["openCJ_voteYesFill"] = "" + _fractionOfTarget(vote.yesCount, vote.yesNeeded);
    displayValues["openCJ_voteNoFill"] = "" + _fractionOfTarget(vote.noCount, vote.noVotesToFail);
    displayValues["openCJ_voteMine"] = ownBallot;
    displayValues["openCJ_voteTimeString"] = vote.timeLeft + "s";
    displayValues["openCJ_voteHeaderString"] = vote.str;
    self thread setALotOfCvars(displayValues, "vote");
}

// Hide the vote panel and its countdown strip for this player.
_clearVoteDisplay()
{
    clearedValues = [];
    clearedValues["openCJ_voteHeaderString"] = "";
    clearedValues["openCJ_voteTimeString"] = "";
    clearedValues["openCJ_voteMine"] = "";
    clearedValues["openCJ_mapvoteImage"] = "";
    self thread setALotOfCvars(clearedValues, "vote");
    self _destroyVoteTimeStrip();
}

// Draw the countdown strip along the top of the vote panel; the menu draws the dark
// track under it. The client shrinks the strip smoothly until the vote's end, so the
// server does not resend it every second. It is a HUD element because a menu item
// only changes size when the server sends a new value. One element per player keeps
// the per-player HUD bucket below 90% (docs/reference/client-resource-budgets.md).
_showVoteTimeStrip()
{
    self _destroyVoteTimeStrip();
    stripWidthUnits = int(level.votePanelWidthUnits * level.vote.timeLeft / level.voteDurationSeconds);
    if (stripWidthUnits < 1)
    {
        return;
    }

    strip = newClientHudElem(self);
    strip.horzAlign = "right";
    strip.vertAlign = "bottom";
    strip.alignX = "left";
    strip.alignY = "top";
    strip.x = level.votePanelLeftUnits;
    strip.y = level.votePanelTopUnits;
    strip.color = (0, 0.8, 0.85);
    strip.alpha = 1;
    // Foreground elements draw after the HUD menus, so the strip covers the menu's track.
    strip.foreground = true;
    strip.hideWhenInMenu = true;
    strip.archived = false;
    strip setShader("white", stripWidthUnits, level.voteTimeStripHeightUnits);
    // scaleOverTime needs a positive size; one unit is not visible on the panel edge.
    strip scaleOverTime(level.vote.timeLeft, 1, level.voteTimeStripHeightUnits);
    self.voteTimeStrip = strip;
}

_destroyVoteTimeStrip()
{
    if (isDefined(self.voteTimeStrip))
    {
        self.voteTimeStrip destroy();
        self.voteTimeStrip = undefined;
    }
}

_destroyVote()
{
    level.vote = undefined;

    players = getEntArray("player", "classname");
    for(i = 0; i < players.size; i++)
    {
        players[i] _clearVoteDisplay();
    }
    // Finish cleanup before this notification can stop the calling timer.
    level notify("vote_finished");
}

// Publish the countdown only while this timer still owns the active vote.
_monitorVote()
{
    level endon("vote_finished");
    activeVote = level.vote;
    if(!isDefined(activeVote))
    {
        return;
    }

    // Each timer belongs to one vote, including the final check after its wait.
    for(remainingSeconds = activeVote.timeLeft; remainingSeconds > 0; remainingSeconds--)
    {
        if(!isDefined(level.vote) || level.vote != activeVote)
        {
            return;
        }

        activeVote.timeLeft = remainingSeconds;
        players = getEntArray("player", "classname");
        for(i = 0; i < players.size; i++)
        {
            if(players[i] openCJ\login::isLoggedIn())
            {
                players[i] setClientCvar("openCJ_voteTimeString", remainingSeconds + "s");
            }
        }

        wait 1;
    }

    // The original vote failed if its full duration elapsed.
    if(isDefined(level.vote) && level.vote == activeVote)
    {
        _voteFailed();
    }
}

// A failed map change or map end pauses further map votes for everyone.
_voteFailed()
{
    if (level.vote.kind != "extend")
    {
        level.mapVoteBlockedUntilMs = getTime() + level.mapVotePauseAfterFailSeconds * 1000;
    }
    iprintln("Vote ^1failed^7");
    _destroyVote();
}

_voteSuccess()
{
    if(isDefined(level.vote.map))
    {
        iprintln("Vote ^2passed^7: " + level.vote.map);
        // A vote for the current map only restarts it; Discord announces real map changes only.
        if (level.vote.map != getCvar("mapname"))
        {
            openCJ\discord::onMapVotePassed(level.vote.map,
                                            level.vote.yesCount + " yes, " + level.vote.noCount + " no");
        }
        thread _changeMap(level.vote.map);
    }
    else if(isDefined(level.vote.extend))
    {
        // A vote can still pass during the end-of-map vote, when the map is over.
        if (openCJ\menus\endMapVote::isIdle())
        {
            iprintln("Vote ^2passed^7: " + "extend time");
            thread _extendTime(30);
        }
        else
        {
            iprintln("Vote ^1failed^7: the map vote has already started");
        }
    }
    else if(isDefined(level.vote.endMap))
    {
        iprintln("Vote ^2passed^7: end map");
        thread _endMapNow();
    }

    _destroyVote();
}

_changeMap(map)
{
    if (getCvar("mapname") == map)
    {
        iprintlnbold("Current map will restart in 5 seconds..");
    }
    else
    {
        iprintlnbold("Changing map to " + map + " in 5 seconds..");
    }

    wait 5;
    self openCJ\menus\endMapVote::changeMap(map);
}

_endMapNow()
{
    if (!openCJ\menus\endMapVote::isIdle())
    {
        return;
    }
    // Dropping straight to zero time must not start the automatic extend vote.
    level.hasRequestedAutoExtend = true;
    openCJ\timeLimit::endNow();
}

_extendTime(minutes)
{
    openCJ\timeLimit::addTimeSeconds(minutes * 60);
}
