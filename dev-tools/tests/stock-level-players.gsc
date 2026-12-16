// Stock level.players through real engine connects and disconnects, then mp_toxic's Inter
// platform script, which loops over level.players while it waits for 60 idle seconds.
main()
{
    level.stockPlayersChecks = 0;
    level.stockPlayersFailures = 0;
    // The isolated server skips OpenCJ's start-up, which normally resets this counter.
    level.playerCount = 0;
    level.lifecycleEvents = [];
    level.mapStartMs = getTime();

    // This thread starts at the top of the gametype's main(); let that main() finish first.
    wait 0.05;
    checkGameStart();
    level thread recordConnectNotifies();

    firstPlayer = connectClient("first client");
    secondPlayer = connectClient("second client");
    if (!isDefined(firstPlayer) || !isDefined(secondPlayer))
    {
        finish();
        return;
    }
    check(listEquals(firstPlayer, secondPlayer), "two clients listed in join order");

    checkDisconnect(firstPlayer, secondPlayer);
    returningPlayer = checkReconnect(secondPlayer);
    checkDisconnectBeforeBegin(secondPlayer, returningPlayer);
    checkInterPlatform(secondPlayer);
    finish();
}

checkGameStart()
{
    check(isDefined(level.players), "level.players defined at game start");
    check(isDefined(level.players) && level.players.size == 0, "level.players empty before any client");
}

// Threads waiting for a notify resume only after the notifying thread yields. Stock adds
// the player right after "connected" without yielding, so map scripts waiting for
// "connected" already find the new player in level.players.
recordConnectNotifies()
{
    for (;;)
    {
        level waittill("connected", player);
        entry = spawnStruct();
        entry.player = player;
        entry.wasListed = isListed(player);
        level.lifecycleEvents[level.lifecycleEvents.size] = entry;
    }
}

// Adds a test client through the engine and waits, bounded, until the connect handler lists it.
connectClient(label)
{
    player = addTestClient();
    check(isDefined(player), label + " created by the engine");
    if (!isDefined(player))
    {
        return undefined;
    }
    for (frame = 0; frame < 60 && !isListed(player); frame++)
    {
        wait 0.05;
    }
    check(isListed(player), label + " listed after connecting");
    check(countListed(player) == 1, label + " listed exactly once");
    check(sawConnectedNotify(player), label + " already listed for \"connected\" listeners");
    return player;
}

// Stock removes a leaving player right after "disconnect", in the same callback, so
// threads waiting for "disconnect" no longer find it in level.players.
checkDisconnect(leavingPlayer, stayingPlayer)
{
    leavingPlayer thread recordDisconnectNotify();
    kick(leavingPlayer getEntityNumber());
    check(listEquals(stayingPlayer), "leaving client removed in the kick's own callback");
    wait 0.05;
    check(isDefined(level.leavingWasListedAtDisconnect) && !level.leavingWasListedAtDisconnect,
          "leaving client already removed for \"disconnect\" listeners");
    check(listEquals(stayingPlayer), "list holds only the staying client a frame later");
}

recordDisconnectNotify()
{
    self waittill("disconnect");
    level.leavingWasListedAtDisconnect = isListed(self);
}

// A new connection after a disconnect is appended once, with no entry left behind.
checkReconnect(stayingPlayer)
{
    returningPlayer = connectClient("reconnecting client");
    if (!isDefined(returningPlayer))
    {
        return undefined;
    }
    check(listEquals(stayingPlayer, returningPlayer), "reconnect appended after the staying client");
    return returningPlayer;
}

// addTestClient() connects and begins the client before it returns, but OpenCJ's connect
// handler resumes from "begin" only after this thread yields. A client kicked in that
// window is gone when the handler resumes and must never be listed.
checkDisconnectBeforeBegin(stayingPlayer, returningPlayer)
{
    if (!isDefined(returningPlayer))
    {
        return;
    }
    earlyPlayer = addTestClient();
    check(isDefined(earlyPlayer), "early-leaving client created by the engine");
    if (!isDefined(earlyPlayer))
    {
        return;
    }
    check(!isListed(earlyPlayer), "client not listed before its connect handler resumes");
    kick(earlyPlayer getEntityNumber());
    wait 1;
    check(listEquals(stayingPlayer, returningPlayer), "client gone before its handler resumed never listed");
}

// mp_toxic's Inter platform rises when its trigger fires and lowers again after 60 seconds
// without anyone from level.players touching the trigger.
checkInterPlatform(player)
{
    platform = getEnt("inter_plat1", "targetname");
    trigger = getEnt("inter_bm1_trigger", "targetname");
    check(isDefined(platform) && isDefined(trigger), "Inter platform and trigger exist");
    if (!isDefined(platform) || !isDefined(trigger) || !isDefined(player))
    {
        return;
    }
    // The map lowers the platform over 5 seconds at start.
    waitUntilMapTime(6000);
    loweredHeight = platform.origin[2];

    // Fire the map's own listener; the map ignores the actor.
    trigger notify("trigger", player);
    raisedAtMs = getTime();
    wait 6;
    check(isAtHeight(platform, loweredHeight + 384), "Inter platform raised by its trigger");

    // The map counts idle seconds while looping over level.players.
    wait 30;
    check(isAtHeight(platform, loweredHeight + 384), "Inter platform stays up within 60 idle seconds");

    // 5 seconds up, 60 idle seconds, 5 seconds down, plus margin for the per-second loop.
    remainingMs = raisedAtMs + 75000 - getTime();
    wait remainingMs / 1000;
    check(isAtHeight(platform, loweredHeight), "Inter platform lowered after 60 idle seconds");
}

// Allows for float rounding in the mover's end position.
isAtHeight(platform, expectedHeight)
{
    heightDifference = platform.origin[2] - expectedHeight;
    if (heightDifference < -0.5 || heightDifference > 0.5)
    {
        report("platform height " + platform.origin[2] + ", expected " + expectedHeight);
        return false;
    }
    return true;
}

waitUntilMapTime(elapsedMs)
{
    remainingMs = level.mapStartMs + elapsedMs - getTime();
    if (remainingMs > 0)
    {
        wait remainingMs / 1000;
    }
}

// Uses the latest matching notify: a reconnecting client can reuse an earlier client's entity.
sawConnectedNotify(player)
{
    for (i = level.lifecycleEvents.size - 1; i >= 0; i--)
    {
        entry = level.lifecycleEvents[i];
        if (entry.player == player)
        {
            return entry.wasListed;
        }
    }
    report("no \"connected\" notify recorded for this client");
    return false;
}

isListed(player)
{
    return countListed(player) > 0;
}

countListed(player)
{
    if (!isDefined(level.players))
    {
        return 0;
    }
    listedCount = 0;
    for (i = 0; i < level.players.size; i++)
    {
        if (isDefined(level.players[i]) && level.players[i] == player)
        {
            listedCount++;
        }
    }
    return listedCount;
}

// True when level.players holds exactly the given players, in this order, with no gaps.
listEquals(firstPlayer, secondPlayer)
{
    expectedPlayers = [];
    expectedPlayers[expectedPlayers.size] = firstPlayer;
    if (isDefined(secondPlayer))
    {
        expectedPlayers[expectedPlayers.size] = secondPlayer;
    }
    if (!isDefined(level.players))
    {
        report("level.players undefined, expected " + expectedPlayers.size + " players");
        return false;
    }
    if (level.players.size != expectedPlayers.size)
    {
        report("level.players.size " + level.players.size + ", expected " + expectedPlayers.size);
        return false;
    }
    for (i = 0; i < expectedPlayers.size; i++)
    {
        if (!isDefined(level.players[i]) || level.players[i] != expectedPlayers[i])
        {
            report("level.players[" + i + "] is not the expected player");
            return false;
        }
    }
    return true;
}

report(message)
{
    printf("STOCK PLAYERS INFO " + message + "\n");
}

check(passed, label)
{
    level.stockPlayersChecks++;
    if (passed)
    {
        printf("STOCK PLAYERS PASS " + label + "\n");
        return;
    }
    level.stockPlayersFailures++;
    printf("STOCK PLAYERS FAIL " + label + "\n");
}

finish()
{
    printf("STOCK PLAYERS COMPLETE failures=" + level.stockPlayersFailures
           + " checks=" + level.stockPlayersChecks + "\n");
}
