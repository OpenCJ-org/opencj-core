// mp_descent by =.VaRtaZiaN.=. OpenCJ cleanup of the original map script:
// - finish messages only reach the player who finished, with the mapper credit; each
//   route's message shows once per connection, where the original showed only the
//   first finish of either route;
// - end-room credits only reach the touching player, with a cooldown per player instead
//   of one shared wait; the outdated Xfire contact and the "is better than you" taunt
//   shown to everyone are removed;
// - the end-room teleport happens on contact through the shared helper and keeps the
//   player's view angles, as the original did.
main()
{
    maps\mp\_load::main();

    game["allies"] = "marines";
    game["axis"] = "opfor";
    game["attackers"] = "axis";
    game["defenders"] = "allies";
    game["allies_soldiertype"] = "desert";
    game["axis_soldiertype"] = "desert";

    setdvar("r_specularcolorscale", "9");

    setdvar("r_glowbloomintensity0", ".25");
    setdvar("r_glowbloomintensity1", ".25");
    setdvar("r_glowskybleedintensity0", ".3");
    setdvar("compassmaxrange", "1800");

    credit = "Map created by ^1=.VaRtaZiaN.=";
    thread finishMessage("end", "Congratulations, you have completed ^5mp_descent!", credit);
    thread finishMessage("end1",
        "Congratulations, you have completed EZ way of ^5mp_descent!! ^7Now go try the real one! ;)",
        credit);

    // The original blocked every end-room message for 2 seconds after any of them.
    messageSeconds = 2;
    maps\mp\_opencj_map_players::messageTriggers("message2", "^4 Map by: ^1=.VaRtaZiaN.=",
                                                 messageSeconds);
    maps\mp\_opencj_map_players::messageTriggers("message4",
        "Thanks to ^5Hustle ^7for compiling this map!", messageSeconds);
    maps\mp\_opencj_map_players::messageTriggers("message5",
        "Thanks to ^1Paragon^7, ^3Hustle^7 and ^8Fishy ^7for testing!", messageSeconds);

    // The original's angle argument matched none of its cases, so the view never turned.
    destination = spawnStruct();
    destination.origin = (1568, -2944, 2656);
    destination.angles = (0, 0, 0);
    trigger = getEnt("teleport1", "targetname");
    if (isDefined(trigger))
    {
        teleportCooldownSeconds = 0.05;
        keepViewAngles = true;
        trigger thread maps\mp\_opencj_map_players::transporter(teleportCooldownSeconds,
            keepViewAngles, undefined, destination);
    }
}

// Each player sees a route's finish message once per connection; nobody else sees it.
finishMessage(targetName, message, credit)
{
    trigger = getEnt(targetName, "targetname");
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
        if (!isDefined(player.descentFinished))
        {
            player.descentFinished = [];
        }
        if (isDefined(player.descentFinished[targetName]))
        {
            continue;
        }
        player.descentFinished[targetName] = true;
        player iPrintLnBold(message);
        player iPrintLnBold(credit);
    }
}

