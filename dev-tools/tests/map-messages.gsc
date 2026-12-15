// Check who receives the map messages of the cleaned pool maps. The runner
// replaces iPrintLn and iPrintLnBold in private copies of the map scripts with
// recordPrint, so each message is recorded with its receiver instead of shown.
main()
{
    level.messageChecks = 0;
    level.messageFailures = 0;
    level.testBroadcasts = [];
    wait 1;
    first = addTestClient();
    second = addTestClient();
    wait 0.3;
    check(isDefined(first) && isDefined(second), "two isolated clients connected");
    if (!isDefined(first) || !isDefined(second))
    {
        finish();
        return;
    }
    first preparePlayer((0, 0, 5000));
    second preparePlayer((100, 0, 5000));

    // Nothing may be printed just because the map started or time passed.
    wait 3;
    check(level.testBroadcasts.size == 0, "no broadcast after map start: " + describe(level.testBroadcasts));
    check(first.testPrints.size == 0 && second.testPrints.size == 0, "no player message after map start");

    mapName = getDvar("mapname");
    if (mapName == "mp_aphex")
    {
        checkAphex(first, second);
    }
    if (mapName == "mp_blue2")
    {
        checkBlue2(first, second);
    }
    if (mapName == "mp_christmas")
    {
        checkChristmas(first, second);
    }
    if (mapName == "mp_descent_v2")
    {
        checkDescent(first, second);
    }
    if (mapName == "mp_to_the_moon")
    {
        checkMoon(first, second);
    }
    finish();
}

preparePlayer(origin)
{
    self botStop();
    self.sessionTeam = "allies";
    self.sessionState = "playing";
    self.pers["team"] = "allies";
    self spawn(origin, (0, 0, 0));
    self.maxhealth = 100;
    self.health = 100;
    self.noclip = false;
    self.playingDemo = false;
    self.testPrints = [];
}

// Replaces iPrintLn and iPrintLnBold. Called on a player it is a private
// message; called on the level it would reach everyone.
recordPrint(message)
{
    if (isPlayer(self))
    {
        self.testPrints[self.testPrints.size] = message;
        return;
    }
    level.testBroadcasts[level.testBroadcasts.size] = message;
}

checkAphex(first, second)
{
    // The bhop pad hint stays; the credit moved from the timer to the finishes.
    touchTrigger("bhop_trigger", first, second, true);
    names = strTok("easy_finish inter_finish hard_finish", " ");
    for (i = 0; i < names.size; i++)
    {
        messages = touchTrigger(names[i], first, second, true);
        check(containsText(messages, "noxe"), "finish keeps the creator credit: " + names[i]);
    }
}

checkBlue2(first, second)
{
    // Route choices still confirm the choice, without the creator credit.
    names = strTok("easystart interstart hardstart", " ");
    for (i = 0; i < names.size; i++)
    {
        messages = touchTrigger(names[i], first, second, true);
        check(!containsText(messages, "chucky"), "route choice has no creator credit: " + names[i]);
    }
    // The credit is shown at the finishes instead.
    names = strTok("easyend interend hardend", " ");
    for (i = 0; i < names.size; i++)
    {
        messages = touchTrigger(names[i], first, second, true);
        check(containsText(messages, "chucky"), "finish keeps the creator credit: " + names[i]);
    }
}

checkChristmas(first, second)
{
    messages = touchTrigger("startmap", first, second, true);
    check(containsText(messages, "!oldschool"), "start platform keeps the old school hint");
    check(!containsText(messages, "welcome"), "start platform has no welcome credit");
    touchTrigger("message4", first, second, true);
    touchTrigger("message5", first, second, false);
    touchTrigger("message6", first, second, false);
    touchTrigger("part1", first, second, true);
    touchTrigger("part2", first, second, true);
}

checkDescent(first, second)
{
    names = strTok("msg1 msg2 msg3 msg4 msg5 msg6 easyend hardend", " ");
    for (i = 0; i < names.size; i++)
    {
        touchTrigger(names[i], first, second, true);
    }
}

checkMoon(first, second)
{
    // The mid-route creator credit and the taunt are gone.
    touchTrigger("message2", first, second, false);
    touchTrigger("message3", first, second, false);
    touchTrigger("message4", first, second, true);
    names = strTok("end end1 end2", " ");
    for (i = 0; i < names.size; i++)
    {
        messages = touchTrigger(names[i], first, second, true);
        check(containsText(messages, "vartazian"), "finish keeps the creator credit: " + names[i]);
    }
}

// Let one player touch a map trigger and check that only that player was told,
// that nobody else was, and that no message advertises an old contact or site.
// Returns the messages the player received.
touchTrigger(triggerName, player, otherPlayer, expectMessage)
{
    trigger = getEnt(triggerName, "targetname");
    check(isDefined(trigger), "trigger exists: " + triggerName);
    if (!isDefined(trigger))
    {
        return [];
    }
    player.testPrints = [];
    otherPlayer.testPrints = [];
    level.testBroadcasts = [];
    trigger notify("trigger", player);
    wait 0.1;
    received = player.testPrints;
    check(level.testBroadcasts.size == 0, triggerName + " broadcasts nothing: " + describe(level.testBroadcasts));
    check(otherPlayer.testPrints.size == 0, triggerName + " does not message other players");
    if (expectMessage)
    {
        check(received.size > 0, triggerName + " messages the touching player");
    }
    else
    {
        check(received.size == 0, triggerName + " shows no message: " + describe(received));
    }
    check(!containsText(received, "xfire") && !containsText(received, "xf:") &&
          !containsText(received, ".co.") && !containsText(received, "steam"),
          triggerName + " has no outdated contact or advert: " + describe(received));
    return received;
}

// Case-insensitive search, ignoring colour codes such as ^1.
containsText(messages, text)
{
    for (i = 0; i < messages.size; i++)
    {
        if (isSubStr(toLower(stripColours(messages[i])), text))
        {
            return true;
        }
    }
    return false;
}

stripColours(message)
{
    plain = "";
    for (i = 0; i < message.size; i++)
    {
        if (message[i] == "^" && i + 1 < message.size)
        {
            i++;
            continue;
        }
        plain += message[i];
    }
    return plain;
}

describe(messages)
{
    text = "";
    for (i = 0; i < messages.size; i++)
    {
        text += "[" + messages[i] + "]";
    }
    return text;
}

check(passed, message)
{
    level.messageChecks++;
    if (!passed)
    {
        level.messageFailures++;
    }
    printf("MAP MESSAGES " + passed + ": " + message + "\n");
}

finish()
{
    printf("MAP MESSAGES COMPLETE failures=" + level.messageFailures +
           " checks=" + level.messageChecks + "\n");
}
