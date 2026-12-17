onInit()
{
    level.endVote = [];
    level.endVote["menu"] = "opencj_endmapvote";
    level.endVote["nrMaps"] = 9; // Hardcoded in menu
    level.endVote["prefix"] = "opencj_ui_end_";
    level.endVote["winning"] = undefined;

    // Define random maps for the next map vote
    level.endVote["maps"] = [];
    level.endVote["randomMaps"] = [];
    level.endVote["nominations"] = [];
    // Keep some slots random so the vote still offers variety.
    level.endVote["maxNominations"] = 6;
    level.endVote["votes"] = [];
    // These values are shared with opencj_endmapvote.menu.
    level.endVote["phaseIdle"] = 0;
    level.endVote["phaseVoting"] = 1;
    level.endVote["phaseLoading"] = 2;
    level.endVote["status"] = level.endVote["phaseIdle"];
    for (i = 0; i < level.endVote["nrMaps"]; i++)
    {
        level.endVote["votes"][i] = 0;
    }

    precacheMenu(level.endVote["menu"]);
}

// Offer ordinary players' eligible maps, excluding the current map and empty slots.
fillRandomMaps() // Called when level.maps is filled.
{
    level.endVote["maps"] = [];
    ordinaryPlayerPermissions = 0;
    eligibleMaps = openCJ\maps::voteMaps(ordinaryPlayerPermissions);
    currentMapName = getCvar("mapname");
    for (i = 0; i < eligibleMaps.size; i++)
    {
        if (level.endVote["maps"].size >= level.endVote["nrMaps"])
        {
            break;
        }

        mapName = eligibleMaps[i]["name"];
        if (mapName != currentMapName)
        {
            nextSlot = level.endVote["maps"].size;
            level.endVote["maps"][nextSlot] = mapName;
        }
    }

    _shuffleEndVoteMaps();
    level.endVote["randomMaps"] = level.endVote["maps"];
    _rebuildSlots();
}

isIdle()
{
    return level.endVote["status"] == level.endVote["phaseIdle"];
}

// Put a map into the next end-of-map vote. Each player has one nomination; a new
// one replaces their own. When all nomination slots are taken, the oldest
// nomination makes way and its nominator is told.
nominate(mapName)
{
    if (!self openCJ\login::isLoggedIn())
    {
        return;
    }
    if (!isIdle())
    {
        self openCJ\util::sendLocalChatMessage(
            "Nominations are closed: the map vote has started.", true);
        return;
    }
    // The client only lists permitted maps, but the server decides what may be named.
    if (!openCJ\maps::canVoteMap(mapName, self.permissions))
    {
        self openCJ\util::sendLocalChatMessage("That map can't be nominated.", true);
        return;
    }
    if (mapName == getCvar("mapname"))
    {
        self openCJ\util::sendLocalChatMessage("You can't nominate the current map.", true);
        return;
    }

    remaining = [];
    nominations = level.endVote["nominations"];
    for (i = 0; i < nominations.size; i++)
    {
        nomination = nominations[i];
        if (nomination.mapName == mapName)
        {
            self openCJ\util::sendLocalChatMessage(
                mapName + " was already nominated by " + nomination.playerName + "^7.", true);
            return;
        }
        if (!isDefined(nomination.player) || nomination.player != self)
        {
            remaining[remaining.size] = nomination;
        }
    }
    if (remaining.size >= level.endVote["maxNominations"])
    {
        oldest = remaining[0];
        if (isDefined(oldest.player))
        {
            oldest.player openCJ\util::sendLocalChatMessage(
                "Your nomination of " + oldest.mapName + " made way for newer nominations.");
        }
        newer = [];
        for (i = 1; i < remaining.size; i++)
        {
            newer[newer.size] = remaining[i];
        }
        remaining = newer;
    }

    nomination = spawnStruct();
    nomination.mapName = mapName;
    nomination.player = self;
    nomination.playerName = self.name;
    remaining[remaining.size] = nomination;
    level.endVote["nominations"] = remaining;
    iprintln(self.name + "^7 nominated ^3" + mapName + "^7 for the map vote");
    _rebuildSlots();
}

// Nominated maps take the first slots in nomination order; the shuffled random
// maps fill the rest. Only called before voting starts, so no ballots move.
_rebuildSlots()
{
    slots = [];
    nominations = level.endVote["nominations"];
    for (i = 0; i < nominations.size && slots.size < level.endVote["nrMaps"]; i++)
    {
        slots[slots.size] = nominations[i].mapName;
    }
    randomMaps = level.endVote["randomMaps"];
    for (i = 0; i < randomMaps.size && slots.size < level.endVote["nrMaps"]; i++)
    {
        if (!openCJ\util::isInArray(randomMaps[i], slots))
        {
            slots[slots.size] = randomMaps[i];
        }
    }
    level.endVote["maps"] = slots;

    // Before the vote nobody is shown the slots; openEndMapVote sends them.
    if (isIdle())
    {
        return;
    }
    players = getEntArray("player", "classname");
    for (playerIndex = 0; playerIndex < players.size; playerIndex++)
    {
        for (slotIndex = 0; slotIndex < level.endVote["nrMaps"]; slotIndex++)
        {
            players[playerIndex] _sendSlot(slotIndex);
        }
    }
}

// Send one slot's map name and preview; an empty slot clears them.
_sendSlot(slotIndex)
{
    slotNumber = (slotIndex + 1); // Dvars for this start at 1
    mapName = "";
    mapImage = "";
    mapImageSelector = 0;
    if (isDefined(level.endVote["maps"][slotIndex]))
    {
        mapName = level.endVote["maps"][slotIndex];
        mapImage = openCJ\maps::previewImage(mapName);
        mapImageSelector = openCJ\maps::previewSelector(mapName);
    }
    self setClientCvar(level.endVote["prefix"] + "mapname" + slotNumber, mapName);
    self setClientCvar(level.endVote["prefix"] + "mapimage" + slotNumber, mapImage);
    self setClientCvar(level.endVote["prefix"] + "mapimageselector" + slotNumber, mapImageSelector);
}

_shuffleEndVoteMaps()
{
    size = level.endVote["maps"].size;
    if (size < 2) // Need at least 2 maps to randomly shuffle
    {
        return;
    }

    randMax = 2147483647; // INT32_MAX
    for (i = 0; i < size; i++)
    {
        j = int(i + (rand() / (randMax / (size - i) + 1)));
        tmp = level.endVote["maps"][j];
        level.endVote["maps"][j] = level.endVote["maps"][i];
        level.endVote["maps"][i] = tmp;
    }
}

// The menu's slots are sent only when the vote is shown (openEndMapVote): sent to
// every joining player as well, they made a joining player's reliable commands
// overflow (see clientInit::waitForReliableCommandRoom).
onPlayerConnected()
{
    self.endVote = -1;

    self setClientCvar(level.endVote["prefix"] + "status", level.endVote["status"]);

    if (level.endVote["status"] > level.endVote["phaseIdle"])
    {
        self openEndMapVote();
    }

    self thread _menuResponse();
}

onPlayerDisconnect()
{
    // A nomination outlives its nominator; only the player reference is dropped.
    nominations = level.endVote["nominations"];
    for (i = 0; i < nominations.size; i++)
    {
        if (isDefined(nominations[i].player) && nominations[i].player == self)
        {
            nominations[i].player = undefined;
        }
    }

    if (!isDefined(self.endVote))
    {
        return;
    }

    vote = self.endVote;
    if (vote != -1)
    {
        removeVote(vote);
    }
}

changeMap(mapName)
{
    // Let other scripts know map is changing

    // CoD4(x) map() gsc call is broken due to fs_searchpath only containing current map path, but not the normal usermaps folder itself
    // So instead, use nextmap and exitLevel so it skips the check for SV_MapExists
    setCvar("nextmap", "map " + mapName);
    openCJ\loadingScreen::prepareMapChange(mapName);
    exitLevel(false);
}

onTimeLimitReached() // Called multiple times due to map vote
{
    if (level.endVote["maps"].size == 0)
    {
        changeMap(getCvar("mapname"));
        return;
    }

    level.endVote["status"]++;

    if (level.endVote["status"] == level.endVote["phaseVoting"]) // Start voting
    {
        level thread opencj\events\onMapEnded::main();
        opencj\timeLimit::muteTimerSound(true); // Mute second beep timer
        votingDurationSeconds = 20;
        opencj\timeLimit::addTimeSeconds(votingDurationSeconds);
    }
    else if (level.endVote["status"] == level.endVote["phaseLoading"]) // Start loading next map
    {
        opencj\timeLimit::muteTimerSound(false); // Unmute second beep timer
        loadingDelaySeconds = 3;
        opencj\timeLimit::addTimeSeconds(loadingDelaySeconds);
    }
    else // >=3
    {
        winnerIdx = level.endVote["winning"];
        if (!isDefined(winnerIdx))
        {
            winnerIdx = randomIntRange(0, level.endVote["maps"].size);
        }
        else if (level.endVote["votes"][winnerIdx] > 0)
        {
            // Only a map players voted for is announced as a vote result; a random pick is not.
            // Votes of players who left are removed, so a leader can be left with none.
            winnerVoteCount = level.endVote["votes"][winnerIdx];
            voteText = winnerVoteCount + " votes";
            if (winnerVoteCount == 1)
            {
                voteText = "1 vote";
            }
            openCJ\discord::onMapVotePassed(level.endVote["maps"][winnerIdx], voteText);
        }

        changeMap(level.endVote["maps"][winnerIdx]);
    }

    // Set the players' dvars and open menu if needed
    players = getEntArray("player", "classname");
    for (i = 0; i < players.size; i++)
    {
        players[i] setClientCvar(level.endVote["prefix"] + "status", level.endVote["status"]);

        if (level.endVote["status"] == level.endVote["phaseVoting"])
        {
            // End map vote is starting
            players[i] openEndMapVote();
        }
        else if (level.endVote["status"] == level.endVote["phaseLoading"])
        {
            // Tell players end map vote is over so that they draw "loading map" text instead
            players[i] setClientCvar(level.endVote["prefix"] + "active", "loading");
        }
        else
        {
            players[i] closeMenu();
            players[i] closeInGameMenu();
            players[i].sessionState = "intermission";
        }
    }
}

openEndMapVote()
{
    self closeMenu();
    self closeInGameMenu();

    // Before the menu opens; reliable commands arrive in order.
    self _sendBallot();
    self openMenu(level.endVote["menu"]);
}

// Send every slot with its votes, the winning slot and this player's own vote,
// so the menu cannot show an old map image or count from an earlier vote.
_sendBallot()
{
    ownVote = "";
    if (isDefined(self.endVote) && self.endVote != -1)
    {
        ownVote = (self.endVote + 1); // Dvars for this start at 1
    }
    self setClientCvar(level.endVote["prefix"] + "voted", ownVote);

    winningSlot = "";
    if (isDefined(level.endVote["winning"]))
    {
        winningSlot = (level.endVote["winning"] + 1);
    }
    self setClientCvar(level.endVote["prefix"] + "winning", winningSlot);

    for (i = 0; i < level.endVote["nrMaps"]; i++)
    {
        slotNumber = (i + 1); // Dvars for this start at 1
        self setClientCvar(level.endVote["prefix"] + "votes" + slotNumber, level.endVote["votes"][i]);
        self _sendSlot(i);
    }
}

removeVote(mapIdx) // When a player disconnected
{
    level.endVote["votes"][mapIdx]--;
    _updateVotes(mapIdx, -1);
}

// Move the player's ballot only while the server is still accepting votes.
onVoteChanged(slotNumber)
{
    if (level.endVote["status"] != level.endVote["phaseVoting"])
    {
        return;
    }
    // A player who joins during the vote is shown it before their account is
    // known. Until then they are nobody: a ballot needs a logged-in player.
    if (!self openCJ\login::isLoggedIn())
    {
        return;
    }
    if (slotNumber < 1 || slotNumber > level.endVote["maps"].size)
    {
        return;
    }

    newVoteIndex = slotNumber - 1; // The array indices are 0-based, but player votes are 1-based

    previousVoteIndex = -1;
    if ((self.endVote != -1) && (level.endVote["votes"][self.endVote] > 0))
    {
        previousVoteIndex = self.endVote;
        level.endVote["votes"][self.endVote]--;
    }

    // Update player's and total map votes
    self.endVote = newVoteIndex;
    level.endVote["votes"][newVoteIndex]++;
    self setClientCvar(level.endVote["prefix"] + "voted", slotNumber);

    _updateVotes(previousVoteIndex, newVoteIndex);
}

_updateVotes(prevVoteIdx, newVoteIdx)
{
    if ((prevVoteIdx == -1) && (newVoteIdx == -1))
    {
        return;
    }

    // Calculate current winning map
    winning = undefined;
    winningChanged = false;
    if (isDefined(level.endVote["winning"]))
    {
        winning = level.endVote["winning"];
        for (i = 0; i < level.endVote["maps"].size; i++)
        {
            // If this map now has less than another map
            if (level.endVote["votes"][i] > level.endVote["votes"][winning])
            {
                winning = i;
                winningChanged = true;
            }
        }
    }
    else if (newVoteIdx != -1)
    {
        winning = newVoteIdx;
        winningChanged = true;
    }

    if (winningChanged)
    {
        level.endVote["winning"] = winning;
    }

    players = getEntArray("player", "classname");
    for (i = 0; i < players.size; i++)
    {
        // Remove the player's previous vote if there was one
        if (isDefined(prevVoteIdx) && (prevVoteIdx != -1))
        {
            players[i] setClientCvar(level.endVote["prefix"] + "votes" + (prevVoteIdx + 1), level.endVote["votes"][prevVoteIdx]);
        }

        // Add the player's new vote if there is one
        if (isDefined(newVoteIdx) && (newVoteIdx != -1))
        {
            players[i] setClientCvar(level.endVote["prefix"] + "votes" + (newVoteIdx + 1), level.endVote["votes"][newVoteIdx]);
        }

        // Report if winning map changed
        if (winningChanged)
        {
            players[i] setClientCvar(level.endVote["prefix"] + "winning", (level.endVote["winning"] + 1));
        }
    }
}

// A vote button of opencj_endmapvote.menu answers with this text followed by its
// slot number.
voteButtonPrefix()
{
    return "click_vote";
}

// Whether a menu response comes from one of the vote buttons.
isVoteButton(response)
{
    buttonPrefix = voteButtonPrefix();
    return isDefined(response) && getSubStr(response, 0, buttonPrefix.size) == buttonPrefix;
}

// The menu answers with this when it was closed. A player cannot close it (Esc
// does nothing), but other features close a player's menus, for example while a
// newly joined player logs in and spawns.
closedResponse()
{
    return "vote_menu_closed";
}

// Whether a menu response comes from the vote menu itself: one of its vote
// buttons, or its report that it was closed.
isVoteMenuResponse(response)
{
    return isVoteButton(response) || (isDefined(response) && response == closedResponse());
}

// From the start of the vote until the map changes, keep every player frozen and
// in front of the vote. It runs every server frame, because a player can join and
// spawn during the vote, and other features release a player's controls or close
// their menus on their own events.
holdPlayersInVote()
{
    for (;;)
    {
        players = getEntArray("player", "classname");
        for (i = 0; i < players.size; i++)
        {
            if (players[i].sessionState == "playing")
            {
                players[i] freezeControls(true);
            }
            players[i] _reopenClosedVote();
        }
        wait 0.05;
    }
}

// Show the vote again to a player whose menu was closed while the votes or the
// result are still shown. At most once per interval for each player, so a client
// that keeps closing the menu cannot make the server send menu commands without end.
_reopenClosedVote()
{
    if (!isDefined(self.endVoteMenuClosed) || !self.endVoteMenuClosed)
    {
        return;
    }
    voteIsShown = level.endVote["status"] == level.endVote["phaseVoting"] ||
                  level.endVote["status"] == level.endVote["phaseLoading"];
    if (!voteIsShown)
    {
        self.endVoteMenuClosed = false;
        return;
    }
    reopenIntervalMs = 1000;
    nowMs = getTime();
    if (isDefined(self.endVoteReopenedAtMs) &&
        nowMs - self.endVoteReopenedAtMs < reopenIntervalMs)
    {
        return;
    }
    self.endVoteReopenedAtMs = nowMs;
    self.endVoteMenuClosed = false;
    // Only this menu is opened. Closing the player's other menus first, as at the
    // start of the vote, would close this menu again if it was in fact still open.
    self openMenu(level.endVote["menu"]);
}

// Accept only complete vote buttons from this menu while its voting phase is active,
// and note when the menu reports that it was closed.
_menuResponse()
{
    self endon("disconnect");
    buttonPrefix = voteButtonPrefix();

    for (;;)
    {
        self waittill("menuresponse", menu, response);
        if (menu != level.endVote["menu"])
        {
            continue;
        }

        if (response == closedResponse())
        {
            // holdPlayersInVote shows it again.
            self.endVoteMenuClosed = true;
            continue;
        }
        if (!isVoteButton(response))
        {
            continue;
        }

        slotText = getSubStr(response, buttonPrefix.size);
        if (!isValidInt(slotText))
        {
            continue;
        }

        self onVoteChanged(int(slotText));
    }
}
