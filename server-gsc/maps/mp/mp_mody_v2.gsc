// mp_mody_v2 by HaMoDy@J. OpenCJ cleanup of the original map script:
// - the "Welcome to mp_mody_v2" and "Map created by HaMoDy@J" text after spawning is
//   removed; the mapper credit is shown at each finish instead;
// - the mapping-help thanks where each route starts are removed;
// - finish and roof messages only reach the player who reached them, once per
//   connection, instead of every player;
// - teleports happen on contact through the shared helper instead of after a delay.
main()
{
    maps\mp\_load::main();

    game["allies"] = "marines";
    game["axis"] = "opfor";
    game["attackers"] = "allies";
    game["defenders"] = "axis";
    game["allies_soldiertype"] = "desert";
    game["axis_soldiertype"] = "desert";

    setdvar("r_specularcolorscale", "1");

    setdvar("r_glowbloomintensity0", ".1");
    setdvar("r_glowbloomintensity1", ".1");
    setdvar("r_glowskybleedintensity0", ".1");
    setdvar("compassmaxrange", "1900");

    setdvar("r_specularcolorscale", "1.86");

    // The original waited 0.1 seconds before and after each teleport.
    teleportCooldownSeconds = 0.1;
    ocj\map::ocjTeleporters("teleport", ocj\map::ocjTeleportOptions(teleportCooldownSeconds, false, undefined));

    credit = "Map created by ^2HaMoDy@J";
    thread messageOnce("easyend", "Congratulations, you have completed ^1Easy ^7way!!!",
                       "Now go try Intermediate way;)", credit);
    thread messageOnce("interend", "Congratulations, you have completed Intermediate way!!!",
                       "Now go try ^5Hard ^7way;)", credit);
    thread messageOnce("hardend", "Congratulations, you have completed ^5Hard ^7way!;)", credit);
    thread messageOnce("roofi", "^2Nice Job^7, You landed on roof!!");
    thread messageOnce("roofh", "^2Nice Job^7, You landed on roof!!");
}

// Each player sees these lines the first time they touch the trigger in a connection,
// as in the original script, and nobody else sees them.
messageOnce(targetName, firstLine, secondLine, thirdLine)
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
        if (!isDefined(player.modyV2Reached))
        {
            player.modyV2Reached = [];
        }
        if (isDefined(player.modyV2Reached[targetName]))
        {
            continue;
        }
        player.modyV2Reached[targetName] = true;
        player iPrintLnBold(firstLine);
        if (isDefined(secondLine))
        {
            player iPrintLnBold(secondLine);
        }
        if (isDefined(thirdLine))
        {
            player iPrintLnBold(thirdLine);
        }
    }
}
