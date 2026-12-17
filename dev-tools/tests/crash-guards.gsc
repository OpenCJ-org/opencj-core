// Script errors found in the review before the beta, each driven through the
// production function in the state that triggered it: a player who is still
// logging in (no account, ignore list, AFK state or run yet), a console key the
// search field does not know, a restored run's history after the run stopped, no
// database connection, and map entities that share a name. On main's scripts the
// first of these stops the fixture with the original script runtime error.
// Not exercised here: the demo, clip and movement-key paths that must wait a
// frame (a test client cannot play demos), the vote fixes and real clients.
main()
{
    if (getCvarInt("opencj_isolated_demo_test") != 1)
    {
        return;
    }
    level.guardChecks = 0;
    level.guardFailures = 0;
    wait 1;

    player = addTestClient();
    other = addTestClient();
    wait 0.2;
    check(isDefined(player) && isDefined(other), "two test clients are available");
    spawnpoints = getEntArray("mp_dm_spawn", "classname");
    if (!isDefined(player) || !isDefined(other) || spawnpoints.size == 0)
    {
        finish();
        return;
    }
    // Spawned, the test clients are listed as players, as findPlayerByArg needs.
    player spawnFixturePlayer(spawnpoints[0].origin);
    other spawnFixturePlayer(spawnpoints[0].origin + (64, 0, 0));
    check(getEntArray("player", "classname").size == 2, "both test clients are listed as players");

    verifyNextFrameHelper(player);
    verifySearchKeys(player);
    verifyIgnoreListsBeforeLogin(player, other);
    verifyAFKBeforeLogin(player);
    verifyOlderSaveKeyBeforeRun(player);
    verifyNamedPlayerMustBeLoggedIn(player, other);
    verifyHistoryAfterRunStopped(player);
    verifyEscapeWithoutConnection();
    verifyTeleportOptions();
    verifySharedPlatformName();
    finish();
}

// Movement work from a command must run in a later frame, not at the end of this one.
verifyNextFrameHelper(player)
{
    level.guardNextFrameRan = false;
    player thread openCJ\util::doNextFrame(::markNextFrameRan);
    waittillframeend;
    check(!level.guardNextFrameRan, "doNextFrame does not run at the end of the current frame");
    wait 0.1;
    check(level.guardNextFrameRan, "doNextFrame runs in the next frame");
}

spawnFixturePlayer(origin)
{
    self.sessionTeam = "allies";
    self.sessionState = "playing";
    self.pers["team"] = "allies";
    self spawn(origin, (0, 0, 0));
}

markNextFrameRan()
{
    level.guardNextFrameRan = true;
}

// What a client sends with /inputkey: only letters, digits and _ are typed.
verifySearchKeys(player)
{
    player.searchText = "ab";
    player openCJ\menus\helper::onInputKey("f1");
    player openCJ\menus\helper::onInputKey("c");
    check(player.searchText == "abc", "an unknown key adds nothing to the search text");
}

// Chat reaches a player before their login sets the ignore list.
verifyIgnoreListsBeforeLogin(player, other)
{
    player openCJ\chat::onPlayerConnect();
    check(!player openCJ\chat::isIgnoring(other),
          "a player still logging in ignores nobody");

    player.ignoreList = [];
    player.ignoreList[0] = 5;
    check(!player openCJ\chat::isIgnoring(other),
          "a player without an account yet is not ignored");
}

// A player carried over a map change has no AFK state until they act.
verifyAFKBeforeLogin(player)
{
    check(!player openCJ\AFK::isAFK(), "a player without AFK state counts as active");
}

// The older-save key can arrive before the first run exists.
verifyOlderSaveKeyBeforeRun(player)
{
    check(player openCJ\savePosition::getBackwardsCount() == 0,
          "no older save is selected before the first run");
    count = player openCJ\savePosition::incrementBackwardsCount(1);
    check(isDefined(count), "selecting an older save before the first run gives a count");
}

// !ignore, !pignore, !pm and !ts name a player and act on their account.
verifyNamedPlayerMustBeLoggedIn(player, other)
{
    found = openCJ\util::findPlayerByArg(other.name);
    check(!isDefined(found), "a player still logging in cannot be named");
    other.login_playerID = 7;
    found = openCJ\util::findPlayerByArg(other.name);
    check(isDefined(found) && found == other, "a logged-in player can be named");
    other.login_playerID = undefined;
}

// After a restored run is stopped or reset the player has no run ID.
verifyHistoryAfterRunStopped(player)
{
    level.mapid_mapID = 1;
    player.login_playerID = 3;
    historyInfo = player savePosition_historyInfo();
    state = spawnStruct();
    state.owner = 3;
    state.map = 1;
    state.generation = historyInfo[2];
    state.initial = false;
    state.runID = 11;
    state.instance = 1;
    state.loading = false;
    state.requestID = 0;
    player.historySaves = state;
    player.playerRuns_runID = undefined;
    check(!player openCJ\historySave::maybePrefetch(1),
          "a restored run's older saves are not used after the run stopped");
    player.historySaves = undefined;
    player.login_playerID = undefined;
    level.mapid_mapID = undefined;
}

// The fixture has no database, like a map that started while it was down.
verifyEscapeWithoutConnection()
{
    escaped = openCJ\mySQL::escapeString("it's a \"name\"");
    check(escaped == "it\\'s a \\\"name\\\"", "text is escaped without a connection, got " + escaped);
}

// "cooldown = 0.1" in a teleport trigger's script_noteworthy.
verifyTeleportOptions()
{
    trigger = spawn("script_origin", (0, 0, 0));
    trigger.script_noteworthy = "keepangles cooldown = 0.1";
    options = ocj\map::teleportOptionsFromKeys(trigger);
    // The options live in the mapper API's own field names; the error was the failure.
    check(isDefined(options), "a lone = in teleport options is skipped");
    trigger delete();
}

// Two moving platforms with one name.
verifySharedPlatformName()
{
    first = spawn("script_model", (0, 0, 0));
    second = spawn("script_model", (64, 0, 0));
    first.targetname = "guard_platform";
    second.targetname = "guard_platform";
    level.movingPlats = undefined;
    openCJ\cheating::addProtectedMovingPlatform("guard_platform");
    check(isDefined(level.movingPlats) && level.movingPlats.size == 2,
          "every platform that shares a name is protected");
    level.movingPlats = undefined;
    first delete();
    second delete();
}

check(passed, description)
{
    level.guardChecks++;
    if (!isDefined(passed) || !passed)
    {
        level.guardFailures++;
    }
    printf("CRASH GUARD CHECK " + int(isDefined(passed) && passed) + ": " + description + "\n");
}

finish()
{
    printf("CRASH GUARDS COMPLETE failures=" + level.guardFailures + " checks=" +
           level.guardChecks + "\n");
}
