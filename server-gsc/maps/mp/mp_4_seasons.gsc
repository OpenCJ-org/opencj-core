// mp_4_seasons by Dutchnoob, co-created by d*.*b, SkyLine, Skazy and Dexter. OpenCJ
// cleanup of the original map script:
// - the creator credit broadcast every three minutes and the credits, Steam and Xfire
//   lines 20 seconds after the first player connected are removed; the creator credit
//   now follows each finish message;
// - finish messages only reach the player who finished, once per connection;
// - teleports move the touching player at once instead of after one second, with a
//   one-second cooldown per player instead of a pause for everyone; the sound and
//   room message stay;
// - each tester credit in the credits room reaches only the player who walks over it.
main()
{
    maps\mp\_load::main();

    game["allies"] = "marines";
    game["axis"] = "opfor";
    game["attackers"] = "axis";
    game["defenders"] = "allies";
    game["allies_soldiertype"] = "desert";
    game["axis_soldiertype"] = "desert";

    if (getDvarInt("jump_slowdownEnable") > 0)
    {
        setDvar("jump_slowdownEnable", 0);
    }
    if (getDvarInt("bg_falldamagemaxheight") < 9999)
    {
        setdvar("bg_falldamagemaxheight", 9999);
    }
    if (getDvarInt("bg_fallDamageMinHeight") < 9998)
    {
        setDvar("bg_fallDamageMinHeight", "9998");
    }

    setdvar("r_specularcolorscale", "1");
    setdvar("r_glowbloomintensity0", ".25");
    setdvar("r_glowbloomintensity1", ".25");
    setdvar("r_glowskybleedintensity0", ".3");

    teleporters = getEntArray("coolteleporter", "targetname");
    for (i = 0; i < teleporters.size; i++)
    {
        teleporters[i] thread transporter();
    }

    // The original showed each credit once per connection; a cooldown lets it be read again.
    creditSeconds = 30;
    credits = [];
    credits["textcredits1"] = "^1BIG ^7thanks for testing ^3Easy:\n^3Weed, BlueSeven, IzNoGoD";
    credits["textcredits2"] = "^1BIG ^7thanks for testing ^2Inter:\n" +
        "^2Frisbeesky, Skorpiik, Bird, Weed, d*.*b, Drizzjeh";
    credits["textcredits3"] = "^1BIG ^7thanks for testing ^1Hard:\n" +
        "^1Skorpiik, Zombie, Viruz, FrisbeeSky, Drizzjeh, Skyline, Candy";
    credits["textcredits4"] = "^1BIG ^7thanks for all the support!";
    credits["textcredits5"] = "^1BIG ^7thanks for testing ^4Hard+:\n^3Kenedko, Skyline, n1kjs, Bang";
    names = getArrayKeys(credits);
    for (i = 0; i < names.size; i++)
    {
        maps\mp\_opencj_map_players::messageTriggers(names[i], credits[names[i]], creditSeconds);
    }

    thread finishMessage("easyfinish", "^3Easy Way!");
    thread finishMessage("interfinish", "^2Inter Way!");
    thread finishMessage("hardfinish", "^1Hard Way!");
    thread finishMessage("hardplusfinish", "^1Hard+ Way!");
}

transporter()
{
    // The original paused this teleporter for a second after each use.
    cooldownSeconds = 1;
    for (;;)
    {
        self waittill("trigger", player);
        if (self maps\mp\_opencj_map_players::teleportPlayer(player, cooldownSeconds, false))
        {
            player playLocalSound("mp_enemy_obj_captured");
            player iPrintLnBold("^1**moving your sexy ass to the next room!**");
        }
    }
}

// OpenCJ already announces finishes to everyone; the map tells only the finishing player.
finishMessage(triggerName, routeName)
{
    trigger = getEnt(triggerName, "targetname");
    if (!isDefined(trigger))
    {
        return;
    }
    for (;;)
    {
        trigger waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player))
        {
            continue;
        }
        if (!isDefined(player.seasonsFinished))
        {
            player.seasonsFinished = [];
        }
        if (isDefined(player.seasonsFinished[triggerName]))
        {
            continue;
        }
        player.seasonsFinished[triggerName] = true;
        player iPrintLnBold("Congrats " + player.name + " you've finished " + routeName);
        player iPrintLn("This map is created by: ^1Dutchnoob");
        player iPrintLn("Co-created by: ^1d*.*b & SkyLine & Skazy & Dexter");
    }
}

