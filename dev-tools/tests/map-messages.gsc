// Check who receives the map messages of the cleaned pool maps. The runner
// replaces iPrintLn and iPrintLnBold in private copies of the map scripts with
// recordPrint, so each message is recorded with its receiver instead of shown.
main()
{
    level.messageChecks = 0;
    level.messageFailures = 0;
    level.testBroadcasts = [];
    level.testEarthquakes = [];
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
    listLevelPlayers(getDvar("mapname"), first, second);

    // Nothing may be printed just because the map started or time passed.
    wait 3;
    check(level.testBroadcasts.size == 0, "no broadcast after map start: " + describe(level.testBroadcasts));
    check(first.testPrints.size == 0 && second.testPrints.size == 0, "no player message after map start");

    checkJoinIsSilent(first, second);
    checkMapTriggers(getDvar("mapname"), first, second);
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
    self.testStartOrigin = origin;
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

// Map scripts loop over the stock level.players list of joined players. The isolated
// fixture skips the connect handler that fills it, so list both clients for the maps
// whose scripts read it, before the map start and join checks.
listLevelPlayers(mapName, first, second)
{
    switch (mapName)
    {
        case "mp_eb_explicitbouncers":
        case "mp_eb_xmas":
        case "mp_mario":
        case "mp_miner_r4":
        case "mp_portal":
        case "mp_ramp":
        case "mp_sonic":
        case "mp_two":
            level.players = [];
            level.players[0] = first;
            level.players[1] = second;
            break;
    }
}

// Real players connect and spawn through OpenCJ's callbacks, which signal the map
// scripts (events/playerconnect.gsc and events/spawnplayer.gsc). The isolated
// fixture empties those callbacks, so send the same signals for both players.
// Then wait 13 seconds, longer than any of these maps waited before its removed
// welcome, and check that joining printed nothing.
checkJoinIsSilent(first, second)
{
    players = [];
    players[0] = first;
    players[1] = second;
    clearTestPrints(first, second);
    for (i = 0; i < players.size; i++)
    {
        level notify("connecting", players[i]);
        level notify("connected", players[i]);
    }
    // Some maps start listening for the spawn a moment after the connection.
    wait 0.2;
    for (i = 0; i < players.size; i++)
    {
        players[i] notify("spawned_player");
    }
    quietSeconds = 13;
    wait quietSeconds;
    check(level.testBroadcasts.size == 0, "no broadcast after joining: " + describe(level.testBroadcasts));
    check(first.testPrints.size == 0 && second.testPrints.size == 0,
          "no player message after joining: " + describe(first.testPrints) + describe(second.testPrints));
}

// The trigger checks of each map. mp_pfx_evacuate prints nothing at all, so the
// map start and join checks cover it.
checkMapTriggers(mapName, first, second)
{
    switch (mapName)
    {
        case "mp_miner_r4":
            checkMinerR4(first, second);
            break;
        case "mp_eb_explicitbouncers":
            checkEbExplicitBouncers(first, second);
            break;
        case "mp_eb_xmas":
            checkEbXmas(first, second);
            break;
        case "mp_portal":
            checkPortal(first, second);
            break;
        case "mp_mario":
            checkMario(first, second);
            break;
        case "mp_12":
            checkMp12(first, second);
            break;
        case "mp_4_seasons":
            checkSeasons(first, second);
            break;
        case "mp_aphex":
            checkAphex(first, second);
            break;
        case "mp_blue2":
            checkBlue2(first, second);
            break;
        case "mp_brony":
            checkBrony(first, second);
            break;
        case "mp_brony_v2":
            checkBronyV2(first, second);
            break;
        case "mp_chance":
            checkChance(first, second);
            break;
        case "mp_christmas":
            checkChristmas(first, second);
            break;
        case "mp_descent":
            checkDescentOne(first, second);
            break;
        case "mp_descent_v2":
            checkDescent(first, second);
            break;
        case "mp_descent_v3":
            checkDescentV3(first, second);
            break;
        case "mp_dream":
            checkDream(first, second);
            break;
        case "mp_empyreal":
            checkEmpyreal(first, second);
            break;
        case "mp_glados":
            checkGlados(first, second);
            break;
        case "mp_il_jump":
            checkIlJump(first, second);
            break;
        case "mp_legacy":
            checkLegacy(first, second);
            break;
        case "mp_lucid":
            checkLucid(first, second);
            break;
        case "mp_minecraft":
            checkMinecraft(first, second);
            break;
        case "mp_mody_v2":
            checkModyV2(first, second);
            break;
        case "mp_mody_v4":
            checkModyV4(first, second);
            break;
        case "mp_mosaic":
            checkMosaic(first, second);
            break;
        case "mp_on_the_sky":
            checkOnTheSky(first, second);
            break;
        case "mp_palm_v2":
            checkPalmV2(first, second);
            break;
        case "mp_palm_v3":
            checkPalmV3(first, second);
            break;
        case "mp_phoenix":
            checkPhoenix(first, second);
            break;
        case "mp_qube":
            checkQube(first, second);
            break;
        case "mp_qube_v2":
            checkQube2(first, second);
            break;
        case "mp_race":
            checkRace(first, second);
            break;
        case "mp_ramp":
            checkRamp(first, second);
            break;
        case "mp_restyled_v3":
            checkRestyled(first, second);
            break;
        case "mp_rift":
            checkRift(first, second);
            break;
        case "mp_ruins":
            checkRuins(first, second);
            break;
        case "mp_sierra":
            checkSierra(first, second);
            break;
        case "mp_sonic":
            checkSonic(first, second);
            break;
        case "mp_spirits":
            checkSpirits(first, second);
            break;
        case "mp_splinter":
            checkSplinter(first, second);
            break;
        case "mp_sunset_v2":
            checkSunset(first, second);
            break;
        case "mp_the_extreme_v2":
            checkExtreme(first, second);
            break;
        case "mp_to_the_moon":
            checkMoon(first, second);
            break;
        case "mp_toxic":
            checkToxic(first, second);
            break;
        case "mp_two":
            checkTwo(first, second);
            break;
        case "mp_unbelievable":
            checkUnbelievable(first, second);
            break;
        case "mp_void_v2":
            checkVoid(first, second);
            break;
    }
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

checkLucid(first, second)
{
    // The credit boards at spawn are silent; the finishes name the creator instead.
    for (boardNumber = 1; boardNumber <= 5; boardNumber++)
    {
        touchTrigger("txt" + boardNumber, first, second, false);
    }
    names = strTok("easycong intercong funcong hardcong", " ");
    for (i = 0; i < names.size; i++)
    {
        messages = touchTrigger(names[i], first, second, true);
        check(containsText(messages, "enter1337"), "finish keeps the creator credit: " + names[i]);
    }
}

checkPalmV3(first, second)
{
    // The board at spawn no longer prints the map name, version and creators.
    touchTrigger("info", first, second, false);
    touchTrigger("credits_trigger", first, second, true);
    finishes = getEntArray("end", "targetname");
    check(finishes.size > 0, "Palm finish triggers exist");
    for (i = 0; i < finishes.size; i++)
    {
        label = "end " + finishes[i].script_noteworthy;
        messages = touchTriggerEntity(finishes[i], label, first, second, true);
        check(containsText(messages, "sycotic"), "finish names the creators: " + label);
    }
}

checkQube(first, second)
{
    // Each end room has six pads with a credit or a joke.
    routes = strTok("easy inter hard", " ");
    for (i = 0; i < routes.size; i++)
    {
        for (padNumber = 1; padNumber <= 6; padNumber++)
        {
            messages = touchTrigger(routes[i] + padNumber, first, second, true);
            if (padNumber == 1)
            {
                check(containsText(messages, "calum"), "end room keeps the creator credit: " + routes[i]);
            }
        }
    }
    // OpenCJ announces finishes; the map's finish triggers only remember them.
    names = strTok("msgeasy msginter msghard", " ");
    for (i = 0; i < names.size; i++)
    {
        touchTrigger(names[i], first, second, false);
    }
    touchTrigger("secret", first, second, true);
    touchTrigger("easysecret", first, second, true);
    // A long jump set moves only a touching player, so place the player inside it.
    messages = standInTrigger("1set", first, second, true);
    check(containsText(messages, "350"), "long jump set names the next distance");
}

checkRace(first, second)
{
    // The credit and remark pads of every end room, plus remarks along the routes.
    names = strTok("map thankstest thanks3xp thankshelp congrats roofland gg bhoppro", " ");
    for (i = 0; i < names.size; i++)
    {
        triggers = getEntArray(names[i], "targetname");
        check(triggers.size > 0, "triggers exist: " + names[i]);
        for (j = 0; j < triggers.size; j++)
        {
            messages = touchTriggerEntity(triggers[j], names[i], first, second, true);
            if (names[i] == "map")
            {
                check(containsText(messages, "noob"), "end room keeps the creator credit");
            }
            check(!containsText(messages, "bouncebuilder"), names[i] + " has no advert for another map");
        }
    }
    // The key door, the five keys and then the secret tell only the player who uses them.
    touchTrigger("keydoortrig", first, second, true);
    for (keyNumber = 1; keyNumber <= 5; keyNumber++)
    {
        touchTrigger("key" + keyNumber, first, second, true);
    }
    touchTrigger("secret", first, second, true);
    // The key room still turns away a player without the five keys, without the insult.
    messages = touchTrigger("keyroom", second, first, true);
    check(containsText(messages, "access denied!"), "key room says only Access Denied: " +
          describe(messages));
}

checkEmpyreal(first, second)
{
    // The route hint stays; the bounce credit moved from the extra route to the finishes.
    touchTrigger("rpgnorpg", first, second, true);
    touchTrigger("bounces", first, second, false);
    finishTargets = strTok("easyend interend hardend extraend1 extraend2 2055end uniqend", " ");
    for (i = 0; i < finishTargets.size; i++)
    {
        trigger = teleportTo("enter", finishTargets[i]);
        check(isDefined(trigger), "finish teleport exists: " + finishTargets[i]);
        if (!isDefined(trigger))
        {
            continue;
        }
        messages = standInTriggerEntity(trigger, trigger.target, first, second, true);
        check(containsText(messages, "enter1337"), "finish keeps the creator credit: " + finishTargets[i]);
    }
}

checkGlados(first, second)
{
    // Roofs come first: touching a finish marks its roof as reached from below.
    names = strTok("easy_top Inter_top Advanced_top Inter_top2 vertexTopTrigger smiley", " ");
    for (i = 0; i < names.size; i++)
    {
        touchTrigger(names[i], first, second, true);
    }
    // Letters tell only their finder; the sixth opens the Beach for everyone, so that
    // is announced to everyone.
    letterCount = 6;
    for (i = 0; i < letterCount - 1; i++)
    {
        touchTrigger("letter_" + i, first, second, true);
    }
    clearTestPrints(first, second);
    lastLetter = getEnt("letter_" + (letterCount - 1), "targetname");
    check(isDefined(lastLetter), "trigger exists: last letter");
    if (isDefined(lastLetter))
    {
        lastLetter notify("trigger", first);
        wait 0.1;
        check(first.testPrints.size == 1 && second.testPrints.size == 0, "last letter tells only its finder");
        check(containsText(level.testBroadcasts, "beach"),
              "opening the Beach is announced to everyone: " + describe(level.testBroadcasts));
    }
    // Another player is told privately that a letter is already found.
    touchTrigger("letter_0", second, first, true);
    // A finish message needs the route's start first, which confirms the route choice.
    starts = strTok("easyStartTrigger interStartTrigger HArdStartTrigger AdvancedStartTrigger ChallengeStartTrigger vertexStartTrigger beach_start", " ");
    finishes = strTok("easyFinishTrigger interFinishTrigger HardFinishTrigger AdvancedFinishTrigger ChallengeFinishTrigger vertexFinishTrigger beach_fin", " ");
    for (i = 0; i < starts.size; i++)
    {
        touchTrigger(starts[i], first, second, true);
        messages = touchTrigger(finishes[i], first, second, true);
        check(containsText(messages, "rextrus"), "finish keeps the creator credit: " + finishes[i]);
    }
}

checkSunset(first, second)
{
    names = strTok("remake_end hard_end hardplus_end int_end int+_end ez_end adv_end beamed_end beamedplus_end bonuseasy_end bonusinter_end bonushard_end", " ");
    for (i = 0; i < names.size; i++)
    {
        messages = touchTrigger(names[i], first, second, true);
        check(containsText(messages, "toxic"), "finish keeps the creator credit: " + names[i]);
    }
    names = strTok("adv_roof beamed_roof bonuseasy_roof bonuseasy_rooftop bonusinter_roof bonushard_roof", " ");
    for (i = 0; i < names.size; i++)
    {
        touchTrigger(names[i], first, second, true);
    }
}

checkUnbelievable(first, second)
{
    touchTrigger("welcome", first, second, false);
    names = strTok("hardtext eletext intertext easytext hardroof interroof easyroof", " ");
    for (i = 0; i < names.size; i++)
    {
        touchTrigger(names[i], first, second, true);
    }
    names = strTok("hardend elefin interend easyfin", " ");
    for (i = 0; i < names.size; i++)
    {
        messages = touchTrigger(names[i], first, second, true);
        check(containsText(messages, "ultimate"), "finish keeps the creator credit: " + names[i]);
    }
    // Thanks and other lines in the end rooms.
    names = strTok("credit1 credit2 credit3 credit4 credit5 credit6 credit7 credit8 intercredit1 intercredit2 easycredit1 easycredit2 hardcredit6 hardroofcredit3 hardcredit2 hardcredit4", " ");
    for (i = 0; i < names.size; i++)
    {
        touchTrigger(names[i], first, second, true);
    }
    // Jokes, taunts and clan adverts are gone.
    names = strTok("joke1 joke2 toilet easycredit3 easycredit4 easycredit5 hardroofcredit1 hardroofcredit2 hardcredit1 hardcredit3 hardcredit5", " ");
    for (i = 0; i < names.size; i++)
    {
        touchTrigger(names[i], first, second, false);
    }
    // The earthquake shakes and tells only the player who started it. The other player
    // stands elsewhere on the map, out of the reach of that player's quake.
    quake = getEnt("earthquake", "targetname");
    check(isDefined(quake), "trigger exists: earthquake");
    if (!isDefined(quake))
    {
        return;
    }
    second setOriginAndAngles(second.testStartOrigin + (3000, 0, 0), (0, 0, 0));
    quakeStartSeconds = 1.2;
    clearTestPrints(first, second);
    level.testEarthquakes = [];
    quake notify("trigger", first);
    wait quakeStartSeconds;
    check(containsText(first.testPrints, "fury") && second.testPrints.size == 0 &&
          level.testBroadcasts.size == 0,
          "earthquake tells only the player who started it: " + describe(level.testBroadcasts));
    check(quakeShook(first) && !quakeShook(second) && eachQuakeShakesOnePlayer(),
          "earthquake shakes only the player who started it");
    // Each player has their own cooldown: the other player can start one at once, while
    // the first is still cooling down.
    clearTestPrints(first, second);
    level.testEarthquakes = [];
    quake notify("trigger", second);
    quake notify("trigger", first);
    wait quakeStartSeconds;
    check(containsText(second.testPrints, "fury") && first.testPrints.size == 0,
          "second player's earthquake starts at once; the first player's cooldown holds");
    check(quakeShook(second) && eachQuakeShakesOnePlayer(),
          "each earthquake shakes only its own player");
}

checkDream(first, second)
{
    // Each route start confirms the choice; each finish shows the time and the credit.
    starts = strTok("easyStartTrigger ChallStartTrigger HardStartTrigger InterStartTrigger " +
                    "HybridHardStartTrigger SrStartTrigger", " ");
    finishes = strTok("easyFinTrigger ChallFinTrigger HardFinTrigger InterFinTrigger " +
                      "HybridHardFinTrigger SrFinTrigger", " ");
    for (i = 0; i < starts.size; i++)
    {
        touchTrigger(starts[i], first, second, true);
        messages = touchTrigger(finishes[i], first, second, true);
        check(containsText(messages, "rextrus"), "finish keeps the creator credit: " + finishes[i]);
    }
}

checkIlJump(first, second)
{
    // finish5 is the easiest way: each harder finish after it is announced again.
    names = strTok("finish5 finish4 finish3 finish2 finish1", " ");
    for (i = 0; i < names.size; i++)
    {
        standInTrigger(names[i], first, second, true);
    }
    standInTriggerEntity(getEnt("finish5", "targetname"), "finish5 after finish1", first, second, false);
}

checkPalmV2(first, second)
{
    touchTrigger("msgwelcome", first, second, false);
    names = strTok("msgfinishedeasy msginter msghardfinish", " ");
    for (i = 0; i < names.size; i++)
    {
        messages = touchTrigger(names[i], first, second, true);
        check(containsText(messages, "furi"), "finish keeps the creator credit: " + names[i]);
    }
    names = strTok("msgeasyroof msginterroof msghardroof msgpro", " ");
    for (i = 0; i < names.size; i++)
    {
        touchTrigger(names[i], first, second, true);
    }
    messages = touchTrigger("msgthanks", first, second, true);
    check(containsText(messages, "wez"), "end room keeps the testers' thanks");
    names = strTok("msgfatdick sycoticnub wez bone msgmuffin msgfurikus", " ");
    for (i = 0; i < names.size; i++)
    {
        touchTrigger(names[i], first, second, false);
    }
    // The Easy route teleport carries the FPS note that was printed after spawning.
    easyTeleport = teleportTo("enter", "easy");
    messages = standInTriggerEntity(easyTeleport, "easy route teleport", first, second, true);
    check(containsText(messages, "250-125"), "easy route teleport shows the FPS note");
}

checkPhoenix(first, second)
{
    names = strTok("credit1 credit2 credit3 credit4 credit5 credit6", " ");
    for (i = 0; i < names.size; i++)
    {
        touchTrigger(names[i], first, second, true);
    }
    names = strTok("endeasy endinter endhard endadv endbhop endfun endsecret", " ");
    for (i = 0; i < names.size; i++)
    {
        messages = touchTrigger(names[i], first, second, true);
        check(containsText(messages, "furi"), "finish keeps the creator credit: " + names[i]);
    }
}

// The route and end teleports print nothing.
checkRift(first, second)
{
    names = strTok("easy_tp easyplustp inter_tp hard_tp adv_tp chall_tp " +
                   "ez_endtp int_endtp hard_endtp adv_endtp chall_endtp ezplus_endtp", " ");
    for (i = 0; i < names.size; i++)
    {
        touchTrigger(names[i], first, second, false);
    }
}

checkExtreme(first, second)
{
    // The end room credits and thanks stay; the other numbered messages were jokes.
    names = strTok("message_0 message_1 message_5 message_6 message_7 message_8 message_9", " ");
    for (i = 0; i < names.size; i++)
    {
        touchTrigger(names[i], first, second, true);
    }
    // Within its 3 second cooldown the credit is not repeated; the other player gets it.
    touchTrigger("message_7", first, second, false);
    messages = touchTrigger("message_7", second, first, true);
    check(containsText(messages, "arkani"), "end room keeps the creator credit");
    names = strTok("message_2 message_3 message_4 message_11 message_12 message_13 message_14 " +
                   "message_15 message_16 message_17 message_18 message_19", " ");
    for (i = 0; i < names.size; i++)
    {
        touchTrigger(names[i], first, second, false);
    }
    names = strTok("intertop extremetop ez_roof potato_secret pro end_interpluslastTOP fin_funk " +
                   "office_door_trig", " ");
    for (i = 0; i < names.size; i++)
    {
        touchTrigger(names[i], first, second, true);
    }
    // The funnel tells how many letters are missing before any is found.
    touchTrigger("detroit_trig", first, second, true);
    names = strTok("lettera_trig letterr_trig letterk_trig lettera2_trig lettern_trig letteri_trig", " ");
    for (i = 0; i < names.size; i++)
    {
        messages = touchTrigger(names[i], first, second, true);
        check(containsText(messages, "found the letter"), "letter finder is told: " + names[i]);
    }
    messages = touchTrigger("art_acti1", first, second, true);
    check(containsText(messages, "artifact"), "artifact finder is told");
    touchTrigger("art_acti1", first, second, false);
    touchTrigger("art_secret", first, second, true);
    touchTrigger("art_secret3", first, second, true);
    // A shot door reports that it opened once it has turned.
    doorTurnSeconds = 2;
    messages = touchTrigger("elesec1", first, second, true, doorTurnSeconds);
    check(containsText(messages, "opened"), "door opener is told");
    // The jukebox tells only the player who walks in which track plays, and the stop
    // trigger tells that player it stopped.
    tracks = strTok("title1 title2 title3 title4", " ");
    for (i = 0; i < tracks.size; i++)
    {
        messages = touchTrigger(tracks[i], first, second, true);
        check(containsText(messages, "currently playing"), tracks[i] + " starts for the touching player");
        messages = touchTrigger("musicstop", first, second, true);
        check(containsText(messages, "stopped"), "musicstop stops " + tracks[i] + " for that player");
    }
    touchTrigger("leaderboard_trig", first, second, false);
    checkExtremeTimer(first, second, "easybegin", "easy_chk_", "easyend");
    checkExtremeTimer(first, second, "interbegin", "inter_chk_", "interend");
    checkExtremeTimer(first, second, "interplusbegin", "interplus_chk_", "interplusend");
    checkExtremeTimer(first, second, "hardbegin", "hard_chk_", "hardend");
    checkExtremeTimer(first, second, "elevatebegin", "elevate_chk_", "elevateend");
    touchTrigger("extrplus", first, second, false);
    touchTrigger("explusend", first, second, true);
}

// A timed route: the start prints nothing, the three route checks are found by
// contact, and the finish time goes to the finisher only.
checkExtremeTimer(first, second, beginName, checkPrefix, endName)
{
    touchTrigger(beginName, first, second, false);
    for (i = 1; i <= 3; i++)
    {
        standInTrigger(checkPrefix + i, first, second, false);
    }
    messages = touchTrigger(endName, first, second, true);
    check(containsText(messages, "finished"), "route time is shown: " + endName);
}

checkSierra(first, second)
{
    // Route choices and finishes are told only to the player who reached them.
    names = strTok("easy_start inter_start hard_start test_start fun_start funky_start bhopsecret", " ");
    for (i = 0; i < names.size; i++)
    {
        touchTrigger(names[i], first, second, true);
    }
    names = strTok("easy_end inter_end hard_end test_end fun_end funky_end", " ");
    for (i = 0; i < names.size; i++)
    {
        touchTrigger(names[i], first, second, true);
    }
    // The end-room credits and jokes stay; the clan advert is gone.
    messages = touchTrigger("creator", first, second, true);
    check(containsText(messages, "funk"), "end room keeps the creator credit");
    names = strTok("cocreator credits1 credits2 credits3 credits4 credits5 drizz treax toxic hawk " +
                   "frisbee funky1 funky2 jack1 jack2 mapinfo pawz hardwt", " ");
    for (i = 0; i < names.size; i++)
    {
        touchTrigger(names[i], first, second, true);
    }
    touchTrigger("3xpclan", first, second, false);
    // The shared secrets tell only the asking player that they are still locked.
    names = strTok("secretroom hardtrigger easytrigger intertrigger gravtrigger", " ");
    for (i = 0; i < names.size; i++)
    {
        messages = touchTrigger(names[i], first, second, true);
        check(containsText(messages, "access denied"), "locked secret says so: " + names[i]);
    }
    checkSierraCollectable(first, second);
    checkSierraMusic(first, second);
    checkSierraPipes(first, second);
    // Shooting the shrine sign teleports and greets only the shooter.
    shrine = teleportTo("teleport", "shrinetp1_end");
    check(isDefined(shrine), "shrine teleport exists");
    if (isDefined(shrine))
    {
        messages = touchTriggerEntity(shrine, "shrine teleport", first, second, true);
        check(containsText(messages, "legends"), "shrine teleport greets the shooter");
    }
}

// A found collectable counts for the whole server, but only its finder is told.
checkSierraCollectable(first, second)
{
    buttons = getEntArray("easy_button", "targetname");
    check(buttons.size == 5, "five easy collectables exist");
    if (buttons.size == 0)
    {
        return;
    }
    messages = touchTriggerEntity(buttons[0], "easy collectable", first, second, true);
    check(containsText(messages, "1 of 5"), "finder is told the shared count: " + describe(messages));
    // A found collectable does not count again.
    touchTriggerEntity(buttons[0], "found easy collectable", second, first, false);
}

// Each player starts and stops their own music.
checkSierraMusic(first, second)
{
    messages = touchTrigger("funk3", first, second, true);
    check(containsText(messages, "now playing"), "music starts for the touching player");
    // The switch ignores the same player for 0.25 seconds, as the original did.
    wait 0.3;
    messages = touchTrigger("funk3", first, second, true);
    check(containsText(messages, "stopped"), "the same switch stops that player's music");
    wait 0.3;
    messages = touchTrigger("funk3", first, second, true);
    check(containsText(messages, "now playing"), "the stopped music can start again");
}

// The pipes open for everyone; the player who opened them is told when they have moved.
checkSierraPipes(first, second)
{
    trigger = getEnt("trigger_pipes", "targetname");
    check(isDefined(trigger), "trigger exists: trigger_pipes");
    if (!isDefined(trigger))
    {
        return;
    }
    clearTestPrints(first, second);
    trigger notify("trigger", first);
    pipeMoveSeconds = 3;
    wait pipeMoveSeconds + 1.2;
    check(containsText(first.testPrints, "secret"), "opening the pipes tells the opener");
    check(second.testPrints.size == 0, "opening the pipes does not message other players");
    check(level.testBroadcasts.size == 0, "opening the pipes broadcasts nothing: " + describe(level.testBroadcasts));
}

checkLegacy(first, second)
{
    messages = touchTrigger("credits", first, second, true);
    check(containsText(messages, "nicki"), "end room keeps the creator credit");
    // The old Xfire contact is gone.
    touchTrigger("credits2", first, second, false);
    names = strTok("end end2", " ");
    for (i = 0; i < names.size; i++)
    {
        messages = touchTrigger(names[i], first, second, true);
        check(containsText(messages, "nicki"), "finish keeps the creator credit: " + names[i]);
    }
}

checkSplinter(first, second)
{
    // A finish names the mapper at once and thanks the testers six seconds later.
    messages = touchTrigger("end_easy", first, second, true);
    check(containsText(messages, "hawkslayerr"), "finish keeps the creator credit: end_easy");
    waitForSplinterThanks(first, second);
    touchTrigger("easy_roof", first, second, true);
    touchTrigger("easy_roof", first, second, false);
    // A roof landing before the finish counts as finishing that way.
    messages = touchTrigger("inter_roof", first, second, true);
    check(containsText(messages, "hawkslayerr"), "first roof landing keeps the creator credit");
    waitForSplinterThanks(first, second);
    touchTrigger("end_inter", first, second, false);
    messages = touchTrigger("end_hard", first, second, true);
    check(containsText(messages, "hawkslayerr"), "finish keeps the creator credit: end_hard");
    waitForSplinterThanks(first, second);
}

waitForSplinterThanks(player, otherPlayer)
{
    thanksSeconds = 6;
    wait thanksSeconds + 0.2;
    check(containsText(player.testPrints, "thanks to treaxer"), "finisher is thanked with the testers");
    check(otherPlayer.testPrints.size == 0, "thanks do not message other players");
    check(level.testBroadcasts.size == 0, "thanks broadcast nothing: " + describe(level.testBroadcasts));
}

checkChance(first, second)
{
    names = strTok("end1 end2 end3", " ");
    for (i = 0; i < names.size; i++)
    {
        messages = touchTrigger(names[i], first, second, true);
        check(containsText(messages, "created by ata"), "finish keeps the creator credit: " + names[i]);
    }
    touchTrigger("end1", first, second, false);
}

checkBronyV2(first, second)
{
    for (i = 1; i <= 9; i++)
    {
        touchTrigger("credits" + i, first, second, true);
    }
    // The welcome's hint and credit now come with the teleports they belong to.
    messages = standInTriggerEntity(teleportTo("teleport", "spawn1"),
                                    "teleport to spawn1", first, second, true);
    check(containsText(messages, "skip the drop"), "the drop teleport gives the skip hint");
    messages = standInTriggerEntity(teleportTo("teleport", "easyfin"),
                                    "teleport to easyfin", first, second, true);
    check(containsText(messages, "wisp"), "the finish teleport keeps the creator credit");
}

checkMp12(first, second)
{
    names = strTok("cirno_fumo_trigger okuu_fumo_trigger yuyu_fumo_trigger reimu_fumo_trigger", " ");
    for (i = 0; i < names.size; i++)
    {
        messages = touchTrigger(names[i], first, second, true);
        check(containsText(messages, "fumo"), "fumo finder is told: " + names[i]);
    }
    // Each fumo is found once per map.
    touchTrigger("cirno_fumo_trigger", second, first, false);
}

checkVoid(first, second)
{
    // The creator credit moved from the 20 minute timer to the finishes.
    names = strTok("easyfinishprint interfinishprint interplusfinishprint hardfinishprint " +
        "advfinishprint botchallengefinishprint", " ");
    for (i = 0; i < names.size; i++)
    {
        messages = touchTrigger(names[i], first, second, true);
        check(containsText(messages, "terry"), "finish keeps the creator credit: " + names[i]);
    }
    // The tester thanks moved from the route start to the finish.
    messages = touchTrigger("hardfinishprint", second, first, true);
    check(containsText(messages, "wilhelm"), "hard finish thanks its testers");
    touchTrigger("easyfinishprint", first, second, false);
    names = strTok("easyroofprint interroofprint interplusroofprint hardroofprint advroofprint " +
        "botchallengeroofprint", " ");
    for (i = 0; i < names.size; i++)
    {
        touchTrigger(names[i], first, second, true);
    }
}

checkOnTheSky(first, second)
{
    // The welcome credits after touching the spawn area are gone.
    touchTrigger("welcome", first, second, false);
    names = strTok("end333 end125 endinter endhard endadv", " ");
    for (i = 0; i < names.size; i++)
    {
        messages = touchTrigger(names[i], first, second, true);
        check(containsText(messages, "skazy"), "finish keeps the creator credit: " + names[i]);
        check(containsText(messages, "tested by"), "finish keeps the tester credit: " + names[i]);
    }
    touchTrigger("end333", first, second, false);
}

checkQube2(first, second)
{
    touchTrigger("sean", first, second, true);
    // The GUID-only buttons are gone, with their replies.
    names = strTok("deagle colt usp promote boom", " ");
    for (i = 0; i < names.size; i++)
    {
        touchTrigger(names[i], first, second, false);
    }
    messages = touchTrigger("text", first, second, true);
    check(containsText(messages, "calum"), "hard finish keeps its creator credit");
    messages = touchTrigger("jack", first, second, true);
    check(containsText(messages, "jac/<"), "easy finish keeps its creator credit");
}

checkRuins(first, second)
{
    names = strTok("hardEnd easyEnd interEnd advEnd", " ");
    for (i = 0; i < names.size; i++)
    {
        messages = touchTrigger(names[i], first, second, true);
        check(containsText(messages, "rextrus"), "finish keeps the creator credit: " + names[i]);
    }
    messages = touchTrigger("advEnd", second, first, true);
    check(containsText(messages, "remix"), "advanced finish thanks its co-creator");
    names = strTok("easyRoof interRoof hardRoof", " ");
    for (i = 0; i < names.size; i++)
    {
        touchTrigger(names[i], first, second, true);
    }
    // The end teleport no longer announces docking or hands out a weapon.
    standInTrigger("teleport", first, second, false);
    check(!(first hasWeapon("coco_deserteagle_mp")), "end teleport gives no weapon");
    touchTrigger("disable_ocean", first, second, false);
    check(!(first hasWeapon("streetsign_mp")), "street sign button gives no weapon");
}

checkRestyled(first, second)
{
    // The mapper's end rooms show his credits to the player who walks over them.
    rooms = strTok("ez inter hard", " ");
    for (i = 0; i < rooms.size; i++)
    {
        touchTrigger("end1_" + rooms[i], first, second, true);
        messages = touchTrigger("end2_" + rooms[i], first, second, true);
        check(containsText(messages, "skazy"), "end room keeps the creator credit: " + rooms[i]);
        touchTrigger("end3_" + rooms[i], first, second, true);
        touchTrigger("end4_" + rooms[i], first, second, true);
    }
    // The finish and joke messages stay disabled, as the mapper left them.
    touchTrigger("endeasy", first, second, false);
    touchTrigger("secret_msg", first, second, false);
    // A player who fell from the left side of the hard way is told and sent back there.
    touchTrigger("getback_hard_left", first, second, false);
    messages = standInTrigger("enter_getback_hard_left", first, second, true);
    check(containsText(messages, "wrong way"), "wrong-way return tells the player");
    touchTrigger("setback_hard", first, second, false);
}

checkSeasons(first, second)
{
    for (i = 1; i <= 5; i++)
    {
        touchTrigger("textcredits" + i, first, second, true);
    }
    names = strTok("easyfinish interfinish hardfinish hardplusfinish", " ");
    for (i = 0; i < names.size; i++)
    {
        messages = touchTrigger(names[i], first, second, true);
        check(containsText(messages, "dutchnoob"), "finish keeps the creator credit: " + names[i]);
    }
    // The room teleporters still tell the player they are moved.
    standInTrigger("coolteleporter", first, second, true);
}

checkMosaic(first, second)
{
    messages = standInTrigger("trigger_teleport4", first, second, true);
    check(containsText(messages, "easy"), "route choice confirms the Easy route");
    names = strTok("easy_finish inter_finish inter_plus_finish hard_finish speedrun_finish " +
        "speedrun_secret_finish", " ");
    for (i = 0; i < names.size; i++)
    {
        messages = touchTrigger(names[i], first, second, true);
        check(containsText(messages, "hawkslayerr"), "finish keeps the creator credit: " + names[i]);
    }
    // The final room credits arrive over ten seconds and only for that player.
    touchTrigger("finalroom1", first, second, true);
    second.testPrints = [];
    wait 10.5;
    check(first.testPrints.size == 3, "final room shows its three credit lines: " +
        describe(first.testPrints));
    check(second.testPrints.size == 0 && level.testBroadcasts.size == 0,
        "final room credits reach nobody else");
}

checkBrony(first, second)
{
    // End rooms, the insane route and the Aura secret room tell only the touching player.
    names = strTok("text1easy text2easy text3easy text4easy text1inter text2inter text3inter " +
                   "text4inter text1hard text2hard text3hard text4hard text5hard text6hard " +
                   "insaneintro textinsane auratext1 auratext2 auratext3 auratext4", " ");
    for (i = 0; i < names.size; i++)
    {
        messages = touchTrigger(names[i], first, second, true);
        if (getSubStr(names[i], 0, 5) == "text2")
        {
            check(containsText(messages, "noobaim"), "end room keeps the creator credit: " + names[i]);
        }
    }
    // The former weapon pickups in the end and secret rooms give nothing.
    names = strTok("desert_mp sniper_mp desert2_mp sniper2_mp r700_mp aurawep1 aurawep2 aurawep3", " ");
    for (i = 0; i < names.size; i++)
    {
        touchPickup(names[i], first, second, false);
    }
}

checkDescentOne(first, second)
{
    // Both finishes keep the creator credit; each route has its own once-only message.
    names = strTok("end end1", " ");
    for (i = 0; i < names.size; i++)
    {
        messages = touchTrigger(names[i], first, second, true);
        check(containsText(messages, "vartazian"), "finish keeps the creator credit: " + names[i]);
    }
    // End-room credits stay, without the Xfire contact; the taunt is gone.
    messages = touchTrigger("message2", first, second, true);
    check(containsText(messages, "vartazian"), "end room keeps the creator credit");
    touchTrigger("message3", first, second, false);
    touchTrigger("message5", first, second, true);
    touchInTurn("message4", first, second);
}

checkDescentV3(first, second)
{
    // The finish triggers print nothing; OpenCJ announces finishes.
    names = strTok("easyfin hardfin mainfin", " ");
    for (i = 0; i < names.size; i++)
    {
        touchTrigger(names[i], first, second, false);
    }
    // Roofs and the end rooms after each finish talk only to the touching player.
    touchTrigger("mainhardroof", first, second, true);
    touchTrigger("easyroof", first, second, true);
    touchInTurn("hardroof", first, second);
    rooms = strTok("mainhardmsg hardmsg easymsg", " ");
    for (room = 0; room < rooms.size; room++)
    {
        for (i = 1; i <= 6; i++)
        {
            messages = touchTrigger(rooms[room] + i, first, second, true);
            if (i == 2)
            {
                check(containsText(messages, "viruz"), "end room keeps the creator credit: " + rooms[room]);
            }
        }
    }
}

checkMinecraft(first, second)
{
    names = strTok("konec konec1 konec2", " ");
    for (i = 0; i < names.size; i++)
    {
        messages = touchTrigger(names[i], first, second, true);
        check(containsText(messages, "lethalbeast"), "finish keeps the creator credit: " + names[i]);
    }
    // The former R700 pickup in the end room says and gives nothing.
    touchPickup("sniperthing", first, second, false);
}

checkModyV2(first, second)
{
    // The mapping-help thanks at each route start are gone.
    names = strTok("messagea messageb messagec", " ");
    for (i = 0; i < names.size; i++)
    {
        touchTrigger(names[i], first, second, false);
    }
    // The creator credit from the spawn text is shown at the finishes.
    names = strTok("easyend interend hardend", " ");
    for (i = 0; i < names.size; i++)
    {
        messages = touchTrigger(names[i], first, second, true);
        check(containsText(messages, "hamody"), "finish keeps the creator credit: " + names[i]);
    }
    touchTrigger("roofi", first, second, true);
    touchTrigger("roofh", first, second, true);
}

checkModyV4(first, second)
{
    // The taunt and the map info sign are silent now.
    touchTrigger("noob", first, second, false);
    touchTrigger("mapinfo", first, second, false);
    touchTrigger("easy_end", first, second, true);
    touchTrigger("inter_end", first, second, true);
    touchInTurn("hard_end", first, second);
    // The prize behind the node door still tells the player, without a weapon.
    messages = touchPickup("gravgun", first, second, true);
    check(containsText(messages, "you found the secret!"), "the prize says the secret was found: " +
          describe(messages));
    // An end teleport starts the creator credits for the player it moved, and only them.
    creditsSeconds = 1.2;
    messages = standInTrigger("teleport", first, second, true, creditsSeconds);
    check(containsText(messages, "congratulations"), "end teleport starts the credits");
}

checkSpirits(first, second)
{
    // The thank-you wall in the spawn room, where the finishes return the players, thanks
    // each player privately, once within its cooldown.
    names = strTok("team easythanks interthanks hardthanks threexpthanks boatsmansauce", " ");
    for (i = 0; i < names.size; i++)
    {
        messages = touchTrigger(names[i], first, second, true);
        check(containsText(messages, "thanks to"), "thank-you wall keeps its credit: " + names[i]);
        touchTrigger(names[i], first, second, false);
        touchTrigger(names[i], second, first, true);
    }
    names = strTok("blueend redend purpleend", " ");
    for (i = 0; i < names.size; i++)
    {
        messages = touchTrigger(names[i], first, second, true);
        check(containsText(messages, "moug"), "finish keeps the creator credit: " + names[i]);
    }
    touchTrigger("blueroof", first, second, true);
    touchTrigger("purpleroof", first, second, true);
    touchTrigger("justquit", first, second, true);
    touchInTurn("redroof", first, second);
}

checkToxic(first, second)
{
    // The handlers only answer a player standing on the trigger, so land on it. The three
    // finishes share one handler; the easy and hard finish volumes are centred on solid
    // geometry, so the inter finish stands for them.
    messages = landOnTrigger("end_inter", first, second);
    check(containsText(messages, "skazy"), "finish names the creators");
    names = strTok("roof_easy_1 roof_inter_1 roof_hard_1", " ");
    for (i = 0; i < names.size; i++)
    {
        landOnTrigger(names[i], first, second);
    }
}

checkRamp(first, second)
{
    // The two secrets are found in order by each player on their own: touching the
    // second one first tells nothing, and one player's first secret does not give
    // another player the code.
    touchTrigger("s2", first, second, false);
    touchTrigger("s1", first, second, true);
    messages = touchTrigger("s2", first, second, true);
    check(containsText(messages, "secret code"), "second secret tells the code: " + describe(messages));
    touchTrigger("s1", first, second, true);
    touchTrigger("s2", second, first, false);
    // The finish tells the finisher once per connection, without the map's own time.
    messages = touchTrigger("end333", first, second, true);
    check(containsText(messages, "333 fps way"), "finish names the route: " + describe(messages));
    check(!containsText(messages, "place"), "finish has no map placement: " + describe(messages));
    touchTrigger("end333", first, second, false);
    touchTrigger("end333", second, first, true);
    // A wrong code at the lock tells only the player who tried it and gives no weapon.
    weaponsBefore = first getWeaponsList().size;
    ocj\testAccess::setMapField(level, "input", "");
    ocj\testAccess::setMapField(level, "passworda", 1);
    touchTrigger("trigUnlock", first, second, true);
    check(first getWeaponsList().size == weaponsBefore, "the code lock gives no weapon");
    // Teleports are silent.
    names = strTok("tp tp2 nono startp1000 startp333 resettrigger", " ");
    for (i = 0; i < names.size; i++)
    {
        standInTrigger(names[i], first, second, false);
    }
}

checkSonic(first, second)
{
    // The music buttons and the boost pads answer without messages.
    names = strTok("button0 button1 button2", " ");
    for (i = 0; i < names.size; i++)
    {
        touchTrigger(names[i], first, second, false);
    }
    standInTrigger("speed", first, second, false);
    // The end sign spins for 1.75 seconds and then starts the private end credits;
    // the original then announced the finish, its time and placement to everyone.
    endSeconds = 5;
    touchTrigger("auto6", first, second, false, endSeconds);
}

checkTwo(first, second)
{
    // The race mode is gone: the race triggers neither announce nor move anyone.
    names = strTok("race1_start_blue race1_start_red race2_start_blue race2_start_red " +
                   "race1_area_blue race2_area_red race1_halfway_blue race1_finish_blue", " ");
    for (i = 0; i < names.size; i++)
    {
        twoCheckTriggerLeavesPlayer(names[i], first, second);
    }
}

// Stand in a race trigger and check that nobody is told and the player stays there.
twoCheckTriggerLeavesPlayer(triggerName, player, otherPlayer)
{
    trigger = getEnt(triggerName, "targetname");
    check(isDefined(trigger), "trigger exists: " + triggerName);
    if (!isDefined(trigger))
    {
        return;
    }
    clearTestPrints(player, otherPlayer);
    standOrigin = getBrushModelCenter(trigger);
    player setOriginAndAngles(standOrigin, (0, 0, 0));
    player setVelocity((0, 0, 0));
    trigger notify("trigger", player);
    // The original moved an entrant within the same frame.
    wait 0.3;
    horizontalOffset = (player.origin[0] - standOrigin[0], player.origin[1] - standOrigin[1], 0);
    check(length(horizontalOffset) < 1, triggerName + " leaves the player where they are");
    player setOriginAndAngles(player.testStartOrigin, (0, 0, 0));
    checkReceivers(triggerName, player.testPrints, otherPlayer, false);
}

checkMinerR4(first, second)
{
    // The removed spawn intro handed out a cutscene weapon, then a beretta and an RPG,
    // to every player who spawned; the removed mod menu lobby set MainLobby.
    check(getDvar("MainLobby") != "1", "the mod menu lobby is not set up");
    check(!first hasWeapon("beretta_mp") && !first hasWeapon("cinematic_mp") &&
          !second hasWeapon("beretta_mp") && !second hasWeapon("cinematic_mp"),
          "spawning gives no intro weapons");
    // The village pickups gave a pickaxe and a sword; they are silent props now.
    touchPickup("vill_pickaxe", first, second, false);
    touchPickup("vill_sword", first, second, false);
    // The spawn crystals teleport without a message.
    standInTrigger("crystal_tp_1", first, second, false);
    standInTrigger("crystal_tp_2", first, second, false);
    // The finish used to freeze and message every player; now only the finishing player
    // sees the finish text with the creator credit, once per connection.
    messages = touchTrigger("vill_finish", first, second, true);
    check(containsText(messages, "r4d0xzz"), "finish names the creator");
    touchTrigger("vill_finish", first, second, false);
    touchTrigger("vill_finish", second, first, true);
}

checkEbExplicitBouncers(first, second)
{
    // The credit pads in the room of the former weapon vending machines answer privately.
    for (padNumber = 1; padNumber <= 6; padNumber++)
    {
        touchTrigger("square" + padNumber, first, second, true);
    }
    // The vending machines and the admin zone pad give nothing.
    for (machineNumber = 1; machineNumber <= 7; machineNumber++)
    {
        touchPickup("weapon_vend" + machineNumber + "_trig", first, second, false);
    }
    standInTrigger("admin", first, second, false);
    // The ship pads still lead to the spacefighter zones and say so to the traveller only.
    messages = standInTrigger("ship_blue", first, second, true);
    check(containsText(messages, "spacefighter zone"), "blue ship pad names its zone");
    messages = standInTrigger("ship_red", first, second, true);
    check(containsText(messages, "spacefighter zone"), "red ship pad names its zone");
    // The finish keeps the creator credit and the thanks from the removed welcome, once.
    messages = touchTrigger("end", first, second, true);
    check(containsText(messages, "rotant"), "finish keeps the creator credit: end");
    check(containsText(messages, "rain"), "finish keeps the special thanks: end");
    touchTrigger("end", first, second, false);
    touchTrigger("end", second, first, true);
    checkEbExplicitBouncersQuake(first, second);
}

// The earthquake machine shakes and tells only the player who started it, seven seconds
// after the button. The other player stands out of reach of that player's quake.
checkEbExplicitBouncersQuake(first, second)
{
    quake = getEnt("earthquake", "targetname");
    check(isDefined(quake), "trigger exists: earthquake");
    if (!isDefined(quake))
    {
        return;
    }
    second setOriginAndAngles(second.testStartOrigin + (3000, 0, 0), (0, 0, 0));
    clearTestPrints(first, second);
    level.testEarthquakes = [];
    quake notify("trigger", first);
    wait 0.1;
    check(containsText(first.testPrints, "earthquake") && second.testPrints.size == 0 &&
          level.testBroadcasts.size == 0,
          "earthquake machine tells only the player who started it: " + describe(level.testBroadcasts));
    quakeStartSeconds = 7.3;
    wait quakeStartSeconds;
    check(quakeShook(first) && !quakeShook(second) && eachQuakeShakesOnePlayer(),
          "earthquake shakes only the player who started it");
    second setOriginAndAngles(second.testStartOrigin, (0, 0, 0));
}

checkEbXmas(first, second)
{
    // Both finishes keep their credit and tell the finisher once per connection.
    names = strTok("msfin end", " ");
    for (i = 0; i < names.size; i++)
    {
        messages = touchTrigger(names[i], first, second, true);
        check(containsText(messages, "rotant"), "finish keeps the creator credit: " + names[i]);
        touchTrigger(names[i], first, second, false);
        touchTrigger(names[i], second, first, true);
    }
    // The end room's credit pads answer privately; the contacts and the website are silent.
    touchTrigger("square3", first, second, true);
    touchTrigger("square4", first, second, true);
    messages = touchTrigger("square5", first, second, true);
    check(containsText(messages, "energie"), "contest winner keeps the thanks");
    touchTrigger("square6", first, second, false);
    touchTrigger("square7", first, second, false);
    // The vending machines give nothing, and the former model switches leave the
    // player's own OpenCJ model alone.
    for (machineNumber = 1; machineNumber <= 7; machineNumber++)
    {
        touchPickup("weapon_vend" + machineNumber + "_trig", first, second, false);
    }
    names = strTok("price alasad zak pilot", " ");
    for (i = 0; i < names.size; i++)
    {
        modelBefore = first.model;
        touchPickup(names[i], first, second, false);
        check(first.model == modelBefore, names[i] + " does not change the player's model");
    }
    checkEbXmasCombinationOrder(first, second);
    standInTrigger("enter_admin", first, second, false);
    checkEbXmasKeyboard(first, second);
    checkEbXmasQuake(first, second);
}

// Each player shoots the combination in their own order: another player's shots do not
// count, and a position load starts the order again.
checkEbXmasCombinationOrder(first, second)
{
    names = strTok("door3_trig1 door3_trig2 door3_trig3 door3_trig4 gunner_trig door3_trig2", " ");
    endRoom = (6488, -15544, -408);
    ebXmasShootMarks(names, 0, 3, first);
    ebXmasShootMarks(names, 3, names.size, second);
    check(distance(second.origin, endRoom) > 32, "another player's first marks do not count");
    ebXmasShootMarks(names, 0, names.size, second);
    check(distance(second.origin, endRoom) < 32, "a player's own full order opens the end room");
    second setOriginAndAngles(second.testStartOrigin, (0, 0, 0));
    ebXmasShootMarks(names, 3, names.size, first);
    check(distance(first.origin, endRoom) < 32, "the first player's progress was their own");
    first setOriginAndAngles(first.testStartOrigin, (0, 0, 0));
    ebXmasShootMarks(names, 0, 3, first);
    // The travel boundary a position load passes.
    first openCJ\mapBoost::cancel();
    ebXmasShootMarks(names, 3, names.size, first);
    check(distance(first.origin, endRoom) > 32, "a position load starts the order again");
    first setOriginAndAngles(first.testStartOrigin, (0, 0, 0));
}

// The player shoots the combination marks from firstPlace up to, not including, endPlace.
ebXmasShootMarks(names, firstPlace, endPlace, player)
{
    for (i = firstPlace; i < endPlace; i++)
    {
        getEnt(names[i], "targetname") notify("trigger", player);
        wait 0.05;
    }
}

// Each player types their own text, and Enter shows it only to that player.
checkEbXmasKeyboard(first, second)
{
    messages = touchTrigger("buttonA", first, second, true);
    check(containsText(messages, "a"), "first player's key adds its letter");
    messages = touchTrigger("buttonB", second, first, true);
    check(containsText(messages, "b") && !containsText(messages, "ab"),
          "second player's text is their own: " + describe(messages));
    messages = touchTrigger("buttonENTER", first, second, true);
    check(containsText(messages, "a") && !containsText(messages, "b"),
          "Enter shows the player's own text only to them: " + describe(messages));
}

// The earthquake shakes only the player who started it. It prints nothing.
checkEbXmasQuake(first, second)
{
    quake = getEnt("earthquake", "targetname");
    check(isDefined(quake), "trigger exists: earthquake");
    if (!isDefined(quake))
    {
        return;
    }
    second setOriginAndAngles(second.testStartOrigin + (3000, 0, 0), (0, 0, 0));
    clearTestPrints(first, second);
    level.testEarthquakes = [];
    quake notify("trigger", first);
    quakeStartSeconds = 1.3;
    wait quakeStartSeconds;
    check(level.testBroadcasts.size == 0 && second.testPrints.size == 0,
          "earthquake broadcasts nothing: " + describe(level.testBroadcasts));
    check(quakeShook(first) && !quakeShook(second) && eachQuakeShakesOnePlayer(),
          "earthquake shakes only the player who started it");
    second setOriginAndAngles(second.testStartOrigin, (0, 0, 0));
}

checkPortal(first, second)
{
    // The frame charge pickup, the glass and the strafe meter only tell the player at them.
    touchTrigger("get_tnt", first, second, true);
    messages = touchTrigger("auto1396", second, first, true);
    check(containsText(messages, "do not have"), "the glass tells a player without a frame charge");
    messages = touchTrigger("auto1398", first, second, true);
    check(containsText(messages, "strafed"), "the strafe meter reports the jump");
    // Fall teleports and portals move the player silently.
    standInTrigger("portal_teleport", first, second, false);
    standInTrigger("portal_blue", first, second, false);
    portalCheckTurret(first, second);
    portalCheckFrameCharge(first, second);
}

// A turret only shoots at the player in its zone, never at anyone else.
portalCheckTurret(first, second)
{
    second.health = 100;
    turretSeconds = 0.6;
    standInTrigger("auto1435", first, second, false, turretSeconds);
    check(second.health == 100, "a turret does not hurt a player outside its zone");
    first.health = 100;
}

// Both players wait next to the frame charge. The original killed every player within
// 200 units of the blast; only the player who planted it may die now.
portalCheckFrameCharge(first, second)
{
    charge = getEnt("auto1394", "targetname");
    check(isDefined(charge), "frame charge model exists");
    if (!isDefined(charge))
    {
        return;
    }
    first setOriginAndAngles(charge.origin + (40, 0, 0), (0, 0, 0));
    second setOriginAndAngles(charge.origin + (-40, 0, 0), (0, 0, 0));
    messages = touchTrigger("auto1396", first, second, true);
    check(containsText(messages, "set for"), "the planter is told the charge is set");
    fuseSeconds = 11;
    wait fuseSeconds;
    check(level.testBroadcasts.size == 0, "the blast broadcasts nothing: " + describe(level.testBroadcasts));
    check(isAlive(second), "the blast spares a player who did not plant the charge");
    check(!isAlive(first), "the blast still kills the planter next to it");
    check(!isDefined(getEnt("exploding_glass", "targetname")), "the blast removes the glass");
}

checkMario(first, second)
{
    // The map's own teleports along the classic course say nothing.
    standInTrigger("teleport", first, second, false);
    marioCheckBulletBillBlast(first, second);
    marioCheckBulletBillPickup(first, second);
    marioCheckDoorBlocking(first, second);
}

// The Bullet Bill chase in the danger zone never worked and is not started: standing
// there says nothing and shakes nobody.
marioCheckBulletBillBlast(first, second)
{
    level.testEarthquakes = [];
    dangerZoneSeconds = 3;
    standInTrigger("danger_zone", first, second, false, dangerZoneSeconds);
    check(level.testEarthquakes.size == 0, "the danger zone starts no earthquake");
}

// The Bullet Bill pickup, taken with Use, tells only the finder and gives no weapon.
marioCheckBulletBillPickup(first, second)
{
    zone = getEnt("danger_zone", "targetname");
    if (!isDefined(zone))
    {
        return;
    }
    pickup = getEnt(zone.target, "targetname");
    check(isDefined(pickup), "trigger exists: Bullet Bill pickup");
    if (!isDefined(pickup))
    {
        return;
    }
    weaponsBefore = first getWeaponsList().size;
    clearTestPrints(first, second);
    first setOriginAndAngles(getBrushModelCenter(pickup), (0, 0, 0));
    pickup notify("trigger", first);
    wait 0.1;
    first botAction("+activate");
    wait 0.3;
    first botAction("-activate");
    received = first.testPrints;
    first setOriginAndAngles(first.testStartOrigin, (0, 0, 0));
    checkReceivers("Bullet Bill pickup", received, second, true);
    check(containsText(received, "you found the secret!"), "the pickup says the secret was found: " +
          describe(received));
    check(first getWeaponsList().size == weaponsBefore, "the Bullet Bill pickup gives no weapon");
}

// A player who stands in a doorway for more than five seconds after opening the door is
// told, privately, and warped to the castle.
marioCheckDoorBlocking(first, second)
{
    doors = getEntArray("doorBasic", "targetname");
    check(doors.size > 0, "trigger exists: doorBasic");
    if (doors.size == 0)
    {
        return;
    }
    // Door swing, two seconds open, eleven checks half a second apart, then the warp.
    blockingSeconds = 10;
    messages = standInTriggerEntity(doors[0], "doorBasic", first, second, true, blockingSeconds);
    check(containsText(messages, "potential blocking"), "a blocking player is told why they move: " +
          describe(messages));
}

// Two players touch the same trigger one after the other: both are told, so one
// player's message does not hold it back from the next player.
touchInTurn(triggerName, first, second)
{
    touchTrigger(triggerName, first, second, true);
    touchTrigger(triggerName, second, first, true);
}

// Let one player touch a map trigger and check that only that player was told,
// that nobody else was, and that no message advertises an old contact or site.
// waitSeconds, 0.1 by default, is how long the map may take to answer.
// Returns the messages the player received.
touchTrigger(triggerName, player, otherPlayer, expectMessage, waitSeconds)
{
    trigger = getEnt(triggerName, "targetname");
    return touchTriggerEntity(trigger, triggerName, player, otherPlayer, expectMessage, waitSeconds);
}

// touchTrigger for one trigger entity, also one of several that share a name.
touchTriggerEntity(trigger, label, player, otherPlayer, expectMessage, waitSeconds)
{
    check(isDefined(trigger), "trigger exists: " + label);
    if (!isDefined(trigger))
    {
        return [];
    }
    if (!isDefined(waitSeconds))
    {
        waitSeconds = 0.1;
    }
    clearTestPrints(player, otherPlayer);
    trigger notify("trigger", player);
    wait waitSeconds;
    received = player.testPrints;
    checkReceivers(label, received, otherPlayer, expectMessage);
    return received;
}

// For handlers that answer only a player who really touches the trigger, such as
// teleports and areas the map checks for contact every frame: put the player
// inside the trigger, so both the engine's contact and a trigger notification
// reach the map, then check the receivers as touchTrigger does. Afterwards the
// player goes back to where the test placed them. waitSeconds, 0.2 by default,
// covers maps that look for contact once per server frame. Teleports often share
// a name, so this uses the first trigger with that name.
standInTrigger(triggerName, player, otherPlayer, expectMessage, waitSeconds)
{
    trigger = firstTrigger(triggerName);
    return standInTriggerEntity(trigger, triggerName, player, otherPlayer, expectMessage, waitSeconds);
}

// standInTrigger for one trigger entity.
standInTriggerEntity(trigger, label, player, otherPlayer, expectMessage, waitSeconds)
{
    check(isDefined(trigger), "trigger exists: " + label);
    if (!isDefined(trigger))
    {
        return [];
    }
    if (!isDefined(waitSeconds))
    {
        waitSeconds = 0.2;
    }
    clearTestPrints(player, otherPlayer);
    player setOriginAndAngles(getBrushModelCenter(trigger), (0, 0, 0));
    trigger notify("trigger", player);
    wait waitSeconds;
    received = player.testPrints;
    player setOriginAndAngles(player.testStartOrigin, (0, 0, 0));
    checkReceivers(label, received, otherPlayer, expectMessage);
    return received;
}

// For handlers that answer only a player standing on the ground: put the player
// on the trigger's floor, wait for the landing, then touch it as standInTrigger
// does. Messages from the landing contact count too.
// Returns the messages the player received.
landOnTrigger(triggerName, player, otherPlayer)
{
    trigger = getEnt(triggerName, "targetname");
    check(isDefined(trigger), "trigger exists: " + triggerName);
    if (!isDefined(trigger))
    {
        return [];
    }
    clearTestPrints(player, otherPlayer);
    player setOriginAndAngles(getBrushModelCenter(trigger), (0, 0, 0));
    player setVelocity((0, 0, 0));
    wait 0.05;
    landingFrames = 40;
    for (frame = 0; frame < landingFrames && !(player isOnGround()); frame++)
    {
        wait 0.05;
    }
    check(player isOnGround() && player isTouching(trigger), "player stands on " + triggerName);
    trigger notify("trigger", player);
    wait 0.1;
    received = player.testPrints;
    player setOriginAndAngles(player.testStartOrigin, (0, 0, 0));
    checkReceivers(triggerName, received, otherPlayer, true);
    return received;
}

// Stand in a former weapon pickup, so a handler that checks contact still runs,
// and check that no weapon was added while the player was there.
// Returns the messages the player received.
touchPickup(triggerName, player, otherPlayer, expectMessage)
{
    weaponsBefore = player getWeaponsList().size;
    pickupSeconds = 0.4;
    received = standInTrigger(triggerName, player, otherPlayer, expectMessage, pickupSeconds);
    check(player getWeaponsList().size == weaponsBefore, triggerName + " gives no weapon");
    return received;
}

// The first trigger with this targetname, for names that several triggers share.
firstTrigger(triggerName)
{
    triggers = getEntArray(triggerName, "targetname");
    if (triggers.size == 0)
    {
        return undefined;
    }
    return triggers[0];
}

// The map trigger with this targetname that teleports to the given destination.
teleportTo(triggerName, destinationName)
{
    triggers = getEntArray(triggerName, "targetname");
    for (i = 0; i < triggers.size; i++)
    {
        if (isDefined(triggers[i].target) && triggers[i].target == destinationName)
        {
            return triggers[i];
        }
    }
    return undefined;
}

clearTestPrints(player, otherPlayer)
{
    player.testPrints = [];
    otherPlayer.testPrints = [];
    level.testBroadcasts = [];
}

// The receiver checks of a touch, for the messages the touching player received.
checkReceivers(label, received, otherPlayer, expectMessage)
{
    check(level.testBroadcasts.size == 0, label + " broadcasts nothing: " + describe(level.testBroadcasts));
    check(otherPlayer.testPrints.size == 0, label + " does not message other players");
    if (expectMessage)
    {
        check(received.size > 0, label + " messages the touching player");
    }
    else
    {
        check(received.size == 0, label + " shows no message: " + describe(received));
    }
    check(!containsText(received, "xfire") && !containsText(received, "xf:") &&
          !containsText(received, ".co.") && !containsText(received, "steam"),
          label + " has no outdated contact or advert: " + describe(received));
}

// Replaces earthquake in the map scripts. The client shakes only within the quake's
// radius of its source, so record which players are inside it, then start the real quake.
recordEarthquake(scale, durationSeconds, source, radius)
{
    quake = spawnStruct();
    quake.shakenPlayers = [];
    players = getEntArray("player", "classname");
    for (i = 0; i < players.size; i++)
    {
        if (distance(players[i] getEye(), source) < radius)
        {
            quake.shakenPlayers[quake.shakenPlayers.size] = players[i];
        }
    }
    level.testEarthquakes[level.testEarthquakes.size] = quake;
    earthquake(scale, durationSeconds, source, radius);
}

// Replaces the one-player shake in the ocj module: it shakes only that player.
recordPlayerShake(scale, durationSeconds)
{
    quake = spawnStruct();
    quake.shakenPlayers = [];
    quake.shakenPlayers[0] = self;
    level.testEarthquakes[level.testEarthquakes.size] = quake;
    self shakeScreenForPlayer(scale, durationSeconds);
}

// Whether every recorded earthquake shook exactly one player.
eachQuakeShakesOnePlayer()
{
    for (i = 0; i < level.testEarthquakes.size; i++)
    {
        if (level.testEarthquakes[i].shakenPlayers.size != 1)
        {
            return false;
        }
    }
    return true;
}

// Whether a recorded earthquake shook this player.
quakeShook(player)
{
    for (i = 0; i < level.testEarthquakes.size; i++)
    {
        shakenPlayers = level.testEarthquakes[i].shakenPlayers;
        for (j = 0; j < shakenPlayers.size; j++)
        {
            if (shakenPlayers[j] == player)
            {
                return true;
            }
        }
    }
    return false;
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
