// mp_splinter by hawkslayerr. OpenCJ cleanup of the original map script:
// - the forced client graphics settings (specular, glow, bloom and sun shadow sample size)
//   are removed;
// - the welcome and "Map by hawkslayerr" lines on spawn, the credit repeated every 1000
//   seconds and the GUID-based "map creator has joined" announcement are removed; the
//   finishes name the mapper instead;
// - finish and roof messages, with the thanks to the testers, only reach the player who
//   lands there, and each roof message shows once per player;
// - teleports go through OpenCJ's checked placement and clear carried speed.
main()
{
    ocj\map::ocjSpecular(true); // The original forced specular on.
    maps\mp\_load::main();

    game["allies"] = "sas";
    game["axis"] = "opfor";
    game["attackers"] = "axis";
    game["defenders"] = "allies";
    game["allies_soldiertype"] = "woodland";
    game["axis_soldiertype"] = "woodland";

    teleports();
    thread finish("end_easy", "easy", "^2Easy");
    thread finish("end_inter", "inter", "^3Inter");
    thread finish("end_hard", "hard", "^1Hard");
    thread roof("easy_roof", "easy", "^2Easy");
    thread roof("inter_roof", "inter", "^3Inter");
    thread roof("hard_roof", "hard", "^1Hard");
}

// The original teleported at once, without a cooldown.
teleports()
{
    // The four teleports on the way keep the player's view direction.
    for (i = 1; i <= 4; i++)
    {
        teleport("trigger_teleport" + i, "origin_teleport" + i, true);
    }
    teleport("trigger_teleport_easy", "origin_teleport_easy", false);
    teleport("trigger_teleport_medium", "origin_teleport_medium", false);
    teleport("trigger_teleport_hard", "origin_teleport_hard", false);
    // After a finish, back to the spawn.
    teleport("trigger_teleport_end_easy", "script_origin_spawn", false);
    teleport("trigger_teleport_end_inter", "script_origin_spawn", false);
    teleport("trigger_teleport_end_hard", "script_origin_spawn", false);
}

teleport(triggerName, destinationName, preserveAngles)
{
    trigger = getEnt(triggerName, "targetname");
    destination = getEnt(destinationName, "targetname");
    if (!isDefined(trigger) || !isDefined(destination))
    {
        return;
    }
    cooldownSeconds = 0;
    trigger thread ocj\map::ocjTeleporter(destination, ocj\map::ocjTeleportOptions(cooldownSeconds, preserveAngles, undefined));
}

// The first finish of a way congratulates the player and thanks the testers. OpenCJ
// already announces finishes to everyone.
finish(triggerName, route, routeLabel)
{
    trigger = getEnt(triggerName, "targetname");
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
        player initSplinterState();
        if (isDefined(player.splinterFinished[route]))
        {
            continue;
        }
        player.splinterFinished[route] = true;
        player iPrintLnBold("^7You finished the " + routeLabel + " ^7way! Map by ^1hawkslayerr");
        player thread thankPlayer();
    }
}

// Landing on a finish building's roof also counts as finishing that way for the thanks.
roof(triggerName, route, routeLabel)
{
    trigger = getEnt(triggerName, "targetname");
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
        player initSplinterState();
        if (isDefined(player.splinterRoof[route]))
        {
            continue;
        }
        player.splinterRoof[route] = true;
        if (isDefined(player.splinterFinished[route]))
        {
            player iPrintLnBold("^7You landed the " + routeLabel + " ^7roof!");
            continue;
        }
        player.splinterFinished[route] = true;
        player iPrintLnBold("^7You landed the " + routeLabel + " ^7roof! Map by ^1hawkslayerr");
        player thread thankPlayer();
    }
}

initSplinterState()
{
    if (!isDefined(self.splinterFinished))
    {
        self.splinterFinished = [];
        self.splinterRoof = [];
    }
}

// The original's closing lines, three seconds apart.
thankPlayer()
{
    self endon("disconnect");
    lineSeconds = 3;
    wait lineSeconds;
    self iPrintLnBold("^7Thank you for playing ^1mp_splinter^7!");
    wait lineSeconds;
    self iPrintLnBold("Thanks to Treaxer, Toxic, Trickshot, Sard, Noobaim, Furi, Remix and everyone else who helped");
}
