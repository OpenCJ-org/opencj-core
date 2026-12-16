// mp_christmas by eBc|Nicki. OpenCJ cleanup of the original map script:
// - the map's server-wide jump_height 64 is not set: OpenCJ's !oldschool gives that
//   height per player, and checkpoints decide where it is allowed;
// - the weapon grants, the health vending machine and the GUID exceptions of the
//   death room are removed; everyone dies there, as every other player did before;
// - teleports, hints, credits and finish messages only reach the player who touches them;
// - the old Xfire contact, the website advert and the welcome credit on the start
//   platform are removed; the credits in the end rooms stay.
// - the map's background track is not started: the map does not ship it, so players'
//   consoles reported it missing.
main()
{
    maps\mp\_load::main();

    game["allies"] = "sas";
    game["axis"] = "russian";
    game["attackers"] = "axis";
    game["defenders"] = "allies";
    game["allies_soldiertype"] = "woodland";
    game["axis_soldiertype"] = "woodland";

    setdvar("r_specularcolorscale", "1");
    setdvar("r_glowbloomintensity0", ".25");
    setdvar("r_glowbloomintensity1", ".25");
    setdvar("r_glowskybleedintensity0", ".3");
    setdvar("compassmaxrange", "1800");

    teleports();
    hints();
    thread finishMessage("part1", "^2 has completed ! ^3Easy Way !");
    thread finishMessage("part2", "^2 has completed the map! ^1Hard Way");
    thread deathRoom();
    thread avalanche();
}

// The original scripts waited 0.1 seconds before and after each teleport.
teleports()
{
    cooldownSeconds = 0.1;
    names = strTok("enter enter2 enter7 enter8 enter10 enter11 enter12 enter13 enter14 " +
                   "enter18 enter19 enter22 enter25 enter26 enter27 enter30 enter31 " +
                   "enter35 enter36 enter37 enter38 enter39 enter40", " ");
    for (i = 0; i < names.size; i++)
    {
        ocj\map::ocjTeleporters(names[i], ocj\map::ocjTeleportOptions(cooldownSeconds, false, undefined));
    }
}

hints()
{
    // The mapper's credits and greetings, now shown only to the touching player.
    messageSeconds = 2;
    credits = [];
    credits["message2"] = "^1Special thanks to ^3ROTANT";
    credits["message3"] = "^1Special thanks to ^3TrikX";
    credits["message4"] = "Map made by ^2eBc|Nicki";
    credits["message7"] = "^1eBc|Pr!m3 ^3is Pro";
    credits["message8"] = "^1eBc|ROTANT ^3is Pro ^0<3";
    credits["message9"] = "^1eBc|TrikX ^3is Pro ^0<3";
    credits["message10"] = "^1eBc|Energie ^3is Pro";
    credits["message11"] = "^1eBc|Dome ^3is Pro";
    credits["message12"] = "^1eBc|Stone ^3is Pro";
    credits["message13"] = "^1eBc|hAze ^3is Pro";
    credits["message14"] = "^1eBc|DevilsYard ^3is Pro";
    credits["message15"] = "^1eBc|FrozenSteve ^3 is Pro";
    credits["message16"] = "^1eBc|Wu ^3is Pro";
    credits["message17"] = "^1eBc|Zicmu ^3is Pro";
    credits["message18"] = "^1eBc|Snipes ^3is Pro";
    credits["message19"] = "^1=.VaRtaZiaN.=  ^3is Pro";
    credits["message20"] = "^1eBc|Megan ^3is Pro^0<3<3";
    credits["message21"] = "^6eBc|Nicki ^3is ^4Pro";
    credits["message22"] = "^4Thanks ^3fre4kZ^4 for testing";
    credits["message23"] = "^4Thanks ^3Pretty^4 for testing";
    credits["message28"] = "^7 Map by ^3eBc|Nicki";
    credits["gun"] = "^1Merry ^3Christmas ^7:'D ^0Thanks to Lossy...";
    credits["gun2"] = "^1Merry ^3Christmas ^7:'D";
    names = getArrayKeys(credits);
    for (i = 0; i < names.size; i++)
    {
        ocj\map::ocjMessageZones(names[i], credits[names[i]], messageSeconds);
    }

    // The map was built for old school jump height; tell players on the start platform.
    startSeconds = 30;
    ocj\map::ocjMessageZones("startmap", "^7This map is made for ^3old school^7: " +
        "type ^3!oldschool ^7(or ^3!os^7) to jump as high as it intends.", startSeconds);
}

// Each player sees their own finish message once per connection. OpenCJ already
// announces finishes to everyone.
finishMessage(targetName, text)
{
    trigger = getEnt(targetName, "targetname");
    if (!isDefined(trigger))
    {
        return;
    }
    for (;;)
    {
        trigger waittill("trigger", player);
        if (!ocj\map::ocjCanActivate(player))
        {
            continue;
        }
        if (!isDefined(player.christmasFinished))
        {
            player.christmasFinished = [];
        }
        if (isDefined(player.christmasFinished[targetName]))
        {
            continue;
        }
        player.christmasFinished[targetName] = true;
        player iPrintLnBold("^3" + player.name + "," + text);
    }
}

deathRoom()
{
    trigger = getEnt("deathjail", "targetname");
    if (!isDefined(trigger))
    {
        return;
    }
    for (;;)
    {
        trigger waittill("trigger", player);
        if (ocj\map::ocjCanActivate(player))
        {
            player suicide();
        }
    }
}

// A shared world effect, so one avalanche at a time.
avalanche()
{
    trigger = getEnt("earthquake", "targetname");
    speaker = getEnt("sound", "targetname");
    if (!isDefined(trigger) || !isDefined(speaker))
    {
        return;
    }
    magnitude = 0.7;
    durationSeconds = 8;
    for (;;)
    {
        trigger waittill("trigger", player);
        if (!ocj\map::ocjCanActivate(player))
        {
            continue;
        }
        wait 1;
        if (isDefined(player))
        {
            iPrintLnBold(player.name + " active ^1Snow ^1Avalanche!!!");
        }
        speaker playSound("elm_quake_sub_rumble");
        // The original shook the whole map; now only the player who started it.
        if (isDefined(player))
        {
            player ocj\map::ocjScreenShake(magnitude, durationSeconds);
        }
        wait 2;
    }
}
