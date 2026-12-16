// mp_minecraft by lethalbeast. OpenCJ cleanup of the original map script:
// - finish messages only reach the player who finished, not everyone, and keep the
//   mapper credit; each route's message shows once per connection, where the original
//   showed only the first finish of any route;
// - the R700 pickup in the end room is removed;
// - teleports happen on contact through the shared helper instead of the map's own
//   maps\mp\_teleport, which moved the player after a delay.
main()
{
    maps\mp\_load::main();

    // The map's own teleport script waited 0.1 seconds before and after each teleport.
    teleportCooldownSeconds = 0.1;
    ocj\map::ocjTeleporters("enter", ocj\map::ocjTeleportOptions(teleportCooldownSeconds, false, undefined));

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
    setdvar("compassmaxrange", "2200");

    thread finishMessage("konec", "hard");
    thread finishMessage("konec1", "inter");
    thread finishMessage("konec2", "easy");
}

// Each player sees the finish message of a route once per connection; nobody else sees it.
finishMessage(targetName, routeName)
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
        if (!isDefined(player.minecraftFinished))
        {
            player.minecraftFinished = [];
        }
        if (isDefined(player.minecraftFinished[targetName]))
        {
            continue;
        }
        player.minecraftFinished[targetName] = true;
        player iPrintLnBold("^3Congratulations, you finished map ^2mp_Minecraft(" + routeName + ")^3!");
        player iPrintLnBold("^7Map made by ^2lethalbeast");
    }
}
