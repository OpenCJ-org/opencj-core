// Exercise what holds players in the end-of-map vote, with a real engine client:
// frozen controls, the vote shown to a player who connects during it and shown
// again after it was closed, and ballots only from logged-in players. Opening a
// menu and freezing controls are observed in this fixture's script copy only
// (see gsc_fixture.py); the compiled menu and the vote's timing are not exercised.
main()
{
    if (getCvarInt("opencj_isolated_demo_test") != 1)
    {
        return;
    }
    level.voteChecks = 0;
    level.voteFailures = 0;
    // Showing the vote sends its slots' previews. Set by maps::onInit, which also
    // starts the database catalogue query.
    level.genericPreviewSelector = 255;
    openCJ\menus\endMapVote::onInit();
    wait 1;

    voter = addTestClient();
    wait 0.2;
    spawnpoints = getEntArray("mp_dm_spawn", "classname");
    check(isDefined(voter) && spawnpoints.size > 0, "a test client and a spawn are available");
    if (!isDefined(voter) || spawnpoints.size == 0)
    {
        finish();
        return;
    }
    voter.sessionTeam = "allies";
    voter.sessionState = "playing";
    voter.pers["team"] = "allies";
    voter spawn(spawnpoints[0].origin, (0, 0, 0));
    voter.testOpenedMenus = 0;
    voter.testFreezes = 0;

    level.endVote["maps"][0] = "mp_fixture_first";
    level.endVote["maps"][1] = "mp_fixture_second";
    level.endVote["status"] = level.endVote["phaseVoting"];

    verifyConnectingPlayer(voter);
    verifyFrozenControls(voter);
    verifyBallots(voter);
    verifyReopening(voter);
    finish();
}

verifyConnectingPlayer(voter)
{
    voter openCJ\menus\endMapVote::onPlayerConnected();
    check(voter.testOpenedMenus == 1,
          "a player who connects during the vote is shown the vote before logging in");
}

verifyFrozenControls(voter)
{
    openCJ\events\onMapEnded::main();
    wait 0.2;
    check(voter.testFreezes > 0 && voter.testLastFreeze, "a playing player is kept frozen during the vote");

    voter.sessionState = "spectator";
    wait 0.1;
    freezesAsSpectator = voter.testFreezes;
    wait 0.2;
    check(voter.testFreezes == freezesAsSpectator, "a spectator's controls are left alone");
    voter.sessionState = "playing";
}

verifyBallots(voter)
{
    voter castVote(1);
    check(level.endVote["votes"][0] == 0,
          "a ballot from a player who is not logged in yet is not counted");

    voter.login_playerID = 1;
    voter castVote(1);
    check(level.endVote["votes"][0] == 1, "a logged-in player's ballot is counted");
    voter castVote(2);
    check(level.endVote["votes"][0] == 0 && level.endVote["votes"][1] == 1,
          "a second ballot moves the player's vote");
}

verifyReopening(voter)
{
    openedBefore = voter.testOpenedMenus;
    voter reportMenuClosed();
    check(voter.testOpenedMenus == openedBefore + 1, "a closed vote menu is shown again");

    voter reportMenuClosed();
    check(voter.testOpenedMenus == openedBefore + 1,
          "the vote menu is not shown again more than once per second");
    wait 1;
    check(voter.testOpenedMenus == openedBefore + 2,
          "a close within that second is answered when the second is over");

    // The step after the loading phase: the server is leaving the map.
    level.endVote["status"] = level.endVote["phaseLoading"] + 1;
    wait 1;
    voter reportMenuClosed();
    check(voter.testOpenedMenus == openedBefore + 2,
          "once the vote is over a closed menu is not shown again");
}

// What a vote button of the menu sends.
castVote(slotNumber)
{
    self notify("menuresponse", level.endVote["menu"], "click_vote" + slotNumber);
    wait 0.1;
}

// What the menu sends when it was closed.
reportMenuClosed()
{
    self notify("menuresponse", level.endVote["menu"], "vote_menu_closed");
    wait 0.2;
}

recordOpenMenu(menuName)
{
    if (menuName == level.endVote["menu"])
    {
        self.testOpenedMenus++;
    }
}

recordFreeze(isFrozen)
{
    self.testFreezes++;
    self.testLastFreeze = isFrozen;
}

check(passed, description)
{
    level.voteChecks++;
    if (!isDefined(passed) || !passed)
    {
        level.voteFailures++;
    }
    printf("END MAP VOTE CHECK " + int(isDefined(passed) && passed) + ": " + description + "\n");
}

finish()
{
    printf("END MAP VOTE COMPLETE failures=" + level.voteFailures + " checks=" +
           level.voteChecks + "\n");
}
