// mp_mosaic by hawkslayerr. OpenCJ cleanup of the original map script; an earlier
// cleanup had already removed the GUID join announcement and the taunt teleport:
// - the client graphics settings forced on connect and every spawn are removed;
// - the welcome message and the "Map by hawkslayerr" line every 1000 seconds are
//   removed; the credit now ends each finish message;
// - the map's own speedrun timer and its hidden timer checkpoints are removed:
//   OpenCJ times runs;
// - finish messages only reach the player who finished, once per connection;
// - teleports and route choices only act on a playing player who touches them, and
//   the final room credits no longer hold up other players for ten seconds.
main()
{
    maps\mp\_load::main();

    game["allies"] = "sas";
    game["axis"] = "opfor";
    game["attackers"] = "axis";
    game["defenders"] = "allies";
    game["allies_soldiertype"] = "woodland";
    game["axis_soldiertype"] = "woodland";

    routeTeleport("trigger_teleport4", "origin_teleport4", "You have chosen the ^2Easy ^7route");
    routeTeleport("trigger_teleport2", "origin_teleport2",
        "You have chosen the ^5Intermediate ^7route");
    routeTeleport("trigger_teleport8", "origin_teleport8",
        "You have chosen the ^4Intermediate + ^7route");
    routeTeleport("trigger_teleport1", "origin_teleport1", "You have chosen the ^1Hard ^7route");
    routeTeleport("trigger_teleport7", "origin_teleport7", "You have chosen the ^6Speedrun ^7route");

    // Teleports inside the routes, to the final rooms and back to the spawn.
    routeTeleport("trigger_teleport3", "origin_teleport3", undefined);
    routeTeleport("trigger_teleport5", "origin_teleport5", undefined);
    routeTeleport("trigger_teleport13", "origin_teleport5", undefined);
    routeTeleport("trigger_teleport6", "origin_teleport6", undefined);
    routeTeleport("trigger_teleport9", "origin_teleport9", undefined);
    routeTeleport("trigger_teleport10", "origin_teleport10", undefined);
    routeTeleport("trigger_teleport11", "origin_teleport11", undefined);
    routeTeleport("trigger_teleportbonus", "origin_teleportbonus", undefined);
    routeTeleport("trigger_teleport12", "origin_teleport12", undefined);
    for (i = 1; i <= 5; i++)
    {
        routeTeleport("trigger_teleport_end" + i, "origin_finalroom", undefined);
    }
    routeTeleport("trigger_teleport_end6", "origin_finalroom2", undefined);
    routeTeleport("trigger_teleportSpawn", "origin_teleportSpawn", undefined);
    routeTeleport("trigger_teleportSpawn2", "origin_teleportSpawn", undefined);

    thread finishMessage("easy_finish", "^2Easy ^7way!");
    thread finishMessage("inter_finish", "^5Inter ^7way!");
    thread finishMessage("inter_plus_finish", "^4Inter+ ^7way!");
    thread finishMessage("hard_finish", "^1Hard ^7way!");
    thread finishMessage("speedrun_finish", "^6Speedrun ^7way!");
    thread finishMessage("speedrun_secret_finish", "the ^6Speedrun Secret^7!");

    thread finalRoom("finalroom1",
        "Thanks to Spirit, Sycotic, Saajmon, Trickshot, Remix, Skazy, Lob, Pain, Steel, Nao & IKOA",
        "Special thanks to ^1Terry^7, ^1Sard^7, ^1Funk^7, ^1Baddy^7, ^1Toxic^7, ^1Alter^7 & ^1Noob^7 " +
        "for testing and helping");
    thread finalRoom("finalroom2",
        "Thanks to Spirit, Sycotic, Toxic, Saajmon, Trickshot, Remix, Skazy, Lob, Pain, Steel, Nao & IKOA",
        "Special thanks to ^1Terry^7, ^1Sard^7, ^1Funk^7, ^1Alter^7 & ^1Noob^7 for testing and helping");
}

// The original teleported without any delay; the cooldown only stops a second
// contact in the same moment from repeating the route choice message.
routeTeleport(triggerName, destinationName, message)
{
    trigger = getEnt(triggerName, "targetname");
    destination = getEnt(destinationName, "targetname");
    if (!isDefined(trigger) || !isDefined(destination))
    {
        return;
    }
    cooldownSeconds = 0.1;
    trigger thread maps\mp\_opencj_map_players::transporter(cooldownSeconds, false, message,
        destination);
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
        if (!isDefined(player.mosaicFinished))
        {
            player.mosaicFinished = [];
        }
        if (isDefined(player.mosaicFinished[triggerName]))
        {
            continue;
        }
        player.mosaicFinished[triggerName] = true;
        player iPrintLnBold("^7You finished " + routeName + " Map by ^1hawkslayerr");
    }
}

// Both final rooms share one flag, so a player sees the credits once per connection.
finalRoom(triggerName, thanks, specialThanks)
{
    trigger = getEnt(triggerName, "targetname");
    if (!isDefined(trigger))
    {
        return;
    }
    for (;;)
    {
        trigger waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player) || isDefined(player.finalroom))
        {
            continue;
        }
        player.finalroom = true;
        player thread showFinalRoomCredits(thanks, specialThanks);
    }
}

showFinalRoomCredits(thanks, specialThanks)
{
    self endon("disconnect");

    creditPauseSeconds = 5;
    self iPrintLnBold("^7Thank you for playing ^1mp_mosaic^7!");
    wait creditPauseSeconds;
    self iPrintLn(thanks);
    wait creditPauseSeconds;
    self iPrintLnBold(specialThanks);
}

