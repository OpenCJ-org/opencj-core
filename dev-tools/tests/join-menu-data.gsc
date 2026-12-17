// A joining player must not be sent the map list page or the end-of-map vote's
// slots while those menus are closed: the client has to acknowledge every
// reliable command quickly, and the engine drops it after 128 unacknowledged
// ones ("Server command overflow"). Each menu's data must still arrive when it
// is shown. The two menus' client cvar writes are observed in this fixture's
// script copy (see gsc_fixture.py). A test client gets no reliable commands, so
// the engine's queue, the rest of the connection work and the compiled menus are
// not exercised; the real client's join is checked with the headless client.
main()
{
    if (getCvarInt("opencj_isolated_demo_test") != 1)
    {
        return;
    }
    level.joinChecks = 0;
    level.joinFailures = 0;
    // Set by maps::onInit, which also starts the database catalogue query.
    level.genericPreviewSelector = 255;
    level.maps = [];
    openCJ\menus\endMapVote::onInit();
    openCJ\menus\mapList::onInit();
    wait 1;

    player = addTestClient();
    wait 0.2;
    check(isDefined(player), "a test client is available");
    if (!isDefined(player))
    {
        finish();
        return;
    }
    // What login and the menus would have set for a player before these steps.
    player.permissions = 0;
    player.searchText = "";
    player.currentMenu = "";

    level.endVote["maps"][0] = "mp_fixture_first";
    level.endVote["maps"][1] = "mp_fixture_second";

    verifyJoinBeforeVote(player);
    verifyMapListOpened(player);
    verifyVoteShown(player);
    verifyJoinDuringVote(player);
    finish();
}

// Before the vote and with no menu open, only the vote's phase and the empty
// search field are sent.
verifyJoinBeforeVote(player)
{
    player startRecording();
    player openCJ\menus\endMapVote::onPlayerConnected();
    player openCJ\menus\mapList::onPlayerConnected();
    wait 0.1;

    check(player.testCvarWriteCount <= 2,
          "a joining player is sent at most 2 menu cvars, got " + player.testCvarWriteCount);
    check(!player wasSent("opencj_ui_maplist_map0"), "the map list page is not sent on joining");
    check(!player wasSent("opencj_ui_maplist_route0"), "the map list routes are not sent on joining");
    check(!player wasSent("opencj_ui_end_mapname1"), "the vote's slots are not sent on joining");
    check(player wasSent("opencj_ui_end_status"), "the vote's phase is sent on joining");
}

// Opening the map list sends its whole first page and clears the selection.
verifyMapListOpened(player)
{
    player startRecording();
    player.currentMenu = "opencj_maplist";
    player openCJ\menus\mapList::onOpen();
    wait 0.1;

    lastRow = level.mapListMaxEntriesPerPage - 1;
    check(player wasSent("opencj_ui_maplist_map0") &&
          player wasSent("opencj_ui_maplist_map" + lastRow),
          "opening the map list sends every row of its page");
    check(player wasSent("opencj_ui_maplist_pagetxt"), "opening the map list sends its page number");
    check(player wasSent("opencj_ui_maplist_route9"), "opening the map list clears the route rows");
    player.currentMenu = "";
}

// Showing the vote sends every slot first, with its map and votes.
verifyVoteShown(player)
{
    player startRecording();
    level.endVote["status"] = level.endVote["phaseVoting"];
    player openCJ\menus\endMapVote::openEndMapVote();

    lastSlot = level.endVote["nrMaps"];
    check(player sentValue("opencj_ui_end_mapname1") == "mp_fixture_first",
          "showing the vote sends the first slot's map");
    check(player wasSent("opencj_ui_end_mapname" + lastSlot) &&
          player wasSent("opencj_ui_end_votes" + lastSlot),
          "showing the vote sends every slot, empty ones included");
    check(player wasSent("opencj_ui_end_voted") && player wasSent("opencj_ui_end_winning"),
          "showing the vote resets the player's own vote and the winning slot");
}

// A player who joins during the vote is sent its slots with the current votes.
verifyJoinDuringVote(player)
{
    level.endVote["votes"][1] = 2;
    level.endVote["winning"] = 1;
    player startRecording();
    player openCJ\menus\endMapVote::onPlayerConnected();

    check(player sentValue("opencj_ui_end_mapname2") == "mp_fixture_second",
          "a player who joins during the vote is sent its slots");
    check(player sentValue("opencj_ui_end_votes2") == "2",
          "a player who joins during the vote is sent the current votes");
    check(player sentValue("opencj_ui_end_winning") == "2",
          "a player who joins during the vote is sent the winning slot");
    level.endVote["status"] = level.endVote["phaseIdle"];
}

startRecording()
{
    self.testCvarWriteCount = 0;
    self.testCvarValues = [];
}

wasSent(cvarName)
{
    return isDefined(self.testCvarValues[cvarName]);
}

// The last value recorded for a client cvar, or "(not sent)".
sentValue(cvarName)
{
    if (!self wasSent(cvarName))
    {
        return "(not sent)";
    }
    return self.testCvarValues[cvarName];
}

// Installed only in the fixture copy; the real client cvar is still sent.
recordClientCvar(cvarName, value)
{
    if (isDefined(self.testCvarWriteCount))
    {
        self.testCvarWriteCount++;
        self.testCvarValues[cvarName] = "" + value;
    }
    self setClientCvar(cvarName, value);
}

check(passed, description)
{
    level.joinChecks++;
    if (!isDefined(passed) || !passed)
    {
        level.joinFailures++;
    }
    printf("JOIN MENU DATA CHECK " + int(isDefined(passed) && passed) + ": " + description + "\n");
}

finish()
{
    printf("JOIN MENU DATA COMPLETE failures=" + level.joinFailures + " checks=" +
           level.joinChecks + "\n");
}
