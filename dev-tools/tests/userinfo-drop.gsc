// A client whose userinfo is too long is dropped, and nothing runs for it after
// the drop. Two real engine clients; run-userinfo-drop.py's plugin sends their
// "userinfo" commands through the engine's client command handler. The userinfo
// callback is recorded in this fixture's script copy; no database is used.
main()
{
    level.userinfoChecks = 0;
    level.userinfoFailures = 0;
    level.userinfoCallbacks = [];
    // clientState_t values in the engine's server.h.
    level.clientStateFree = 0;
    level.clientStateActive = 4;
    setDvar("opencj_test_userinfo_client", -1);
    setDvar("opencj_test_userinfo_state", -1);
    wait 1;

    victim = addTestClient();
    bystander = addTestClient();
    wait 0.5;
    check(isDefined(victim) && isDefined(bystander), "two isolated test clients connected");
    if (!isDefined(victim) || !isDefined(bystander))
    {
        finish();
        return;
    }
    victimNumber = victim getEntityNumber();

    // Connecting ran the callback too; count only what the commands cause.
    level.userinfoCallbacks = [];
    sendUserinfo(victimNumber, "short");
    check(callbacksFor(victimNumber) == 1, "an ordinary userinfo reaches the script callback");
    check(getDvarInt("opencj_test_userinfo_state") == level.clientStateActive,
          "an ordinary userinfo keeps the client in the game");

    level.userinfoCallbacks = [];
    sendUserinfo(victimNumber, "long");
    // A dropped test client has no connection to wait for and is freed at once.
    check(getDvarInt("opencj_test_userinfo_state") == level.clientStateFree,
          "a userinfo too long for the address field drops the client");
    wait 0.5;
    check(level.userinfoCallbacks.size == 0, "no userinfo callback runs for the dropped client");
    finish();
}

// Hand one userinfo command to the engine and wait until the plugin sent it.
sendUserinfo(clientNumber, kind)
{
    setDvar("opencj_test_userinfo_kind", kind);
    setDvar("opencj_test_userinfo_state", -1);
    setDvar("opencj_test_userinfo_client", clientNumber);
    deadlineMs = getTime() + 3000;
    while (getDvarInt("opencj_test_userinfo_client") != -1 && getTime() < deadlineMs)
    {
        wait 0.05;
    }
    check(getDvarInt("opencj_test_userinfo_client") == -1, kind + " userinfo was handed to the engine");
    wait 0.1;
}

// Called from the production userinfo event in the fixture's script copy.
recordUserinfoCallback()
{
    level.userinfoCallbacks[level.userinfoCallbacks.size] = self getEntityNumber();
}

callbacksFor(entityNumber)
{
    count = 0;
    for (i = 0; i < level.userinfoCallbacks.size; i++)
    {
        if (level.userinfoCallbacks[i] == entityNumber)
        {
            count++;
        }
    }
    return count;
}

check(passed, label)
{
    level.userinfoChecks++;
    if (isDefined(passed) && passed)
    {
        printf("USERINFO PASS " + label + "\n");
    }
    else
    {
        level.userinfoFailures++;
        printf("USERINFO FAIL " + label + "\n");
    }
}

finish()
{
    printf("USERINFO COMPLETE failures=" + level.userinfoFailures + " checks=" + level.userinfoChecks + "\n");
}
