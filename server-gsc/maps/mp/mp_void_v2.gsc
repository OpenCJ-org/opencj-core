// mp_void_v2 by Terry. OpenCJ cleanup of the original map script:
// - the client graphics settings forced on every spawn are removed, as are the
//   server-wide speed, gravity, sprint and player blocking settings: OpenCJ owns those;
// - the welcome message and the "Map by Terry" credit every 20 minutes are removed; the
//   credit now ends each finish message, and the tester thanks of the Hard and Advanced
//   ways moved from their start to their finish;
// - the map's own route timer and its hidden timer checkpoints are removed: OpenCJ times runs;
// - route teleports move the touching player at once instead of after a frozen, hidden
//   2.5 second stop in the teleporter room; they keep the original standing check;
// - finish and roof messages only reach the player who reached them.
main()
{
    ocj\map::ocjSpecular(true); // The original forced specular on.
    maps\mp\_load::main();
    maps\mp\mp_void_v2_fx::main();

    game["allies"] = "marines";
    game["axis"] = "opfor";
    game["attackers"] = "allies";
    game["defenders"] = "axis";
    game["allies_soldiertype"] = "desert";
    game["axis_soldiertype"] = "desert";

    setDvar("jump_slowdownenable", 0);
    setDvar("bg_fallDamageMaxHeight", 9999);
    setDvar("bg_fallDamageMinHeight", 9998);

    thread rotateTerry();
    thread gameMusic();
    thread yeahBoi();
    thread welcomeSounds();

    startRoute("ezstarttele", "ezstartorigin", "easyfinishprint", "easy",
        "^7You chose the ^2Easy ^7way!\nThis route is ^2NO RPG\n^7Goodluck!");
    startRoute("interbegintele", "interbeginorigin", "interfinishprint", "inter",
        "^7You chose the ^5Inter ^7way!\nThis route is ^5NO RPG\n^7Goodluck!");
    startRoute("interplusbegintele", "interplusbeginorigin", "interplusfinishprint", "interplus",
        "^7You chose the ^1Inter+ ^7way!\nThis route is ^1NO RPG\n^7Goodluck!");
    startRoute("hardbegintele", "hardbeginteleorigin", "hardfinishprint", "hard",
        "^7You chose the ^6Hard ^7way!\nThis route uses ^6333^7,^6250^7,^6125 ^7only and " +
        "^6Fullbeat ^7intended ^6;)\n^7Goodluck!");
    startRoute("advstarttele", "advstartorigin", "advfinishprint", "adv",
        "^7You chose the ^3Advanced ^7way!\nThis route uses ^3333^7,^3250^7,^3125 ^7only and " +
        "^3Fullbeat ^7intended ^3;)\n^7Goodluck!");
    thread startBotChallenge();

    endNames = strTok("easyendtele interendtele interplusendtele hardendtele advendtele", " ");
    for (i = 0; i < endNames.size; i++)
    {
        thread finishTeleport(endNames[i]);
    }
    thread botChallengeEndTeleport();

    finishMessage("easyfinishprint", "^2Easy", undefined);
    finishMessage("interfinishprint", "^5Inter", undefined);
    finishMessage("interplusfinishprint", "^1Inter+", undefined);
    finishMessage("hardfinishprint", "^6Hard",
        "^7Big thanks to ^6Sep^7, ^6Straub ^7and ^6Wilhelm ^7for testing ^6Hard Way^7!");
    finishMessage("advfinishprint", "^3Advanced",
        "^7Big thanks to ^3Straub^7, ^3Wilhelm ^7and ^3Sep ^7for testing ^3Advanced Way^7!");
    finishMessage("botchallengefinishprint", "the Secret Bot Challenge", undefined);

    roofMessage("easyroofprint", "^2Easy ^7roof!");
    roofMessage("interroofprint", "^5Inter ^7roof!");
    roofMessage("interplusroofprint", "^1Inter+ ^7roof!");
    roofMessage("hardroofprint", "^6Hard ^7roof!");
    roofMessage("advroofprint", "^3Advanced ^7roof!");
    roofMessage("botchallengeroofprint", "Secret Bot Challenge roof!");
}

gameMusic()
{
    wait 2;
    ambientPlay("void1");
}

// Replacing the rotation every frame is how the mapper drives this brush; keep it as it was.
rotateTerry()
{
    brush = getEnt("terry", "targetname");
    if (!isDefined(brush))
    {
        return;
    }
    for (;;)
    {
        brush rotateYaw(360, 8);
        wait 0.05;
    }
}

// The mapper's greeting sound on the first spawn stays; its welcome text is removed.
welcomeSounds()
{
    for (;;)
    {
        level waittill("connected", player);
        player thread playWelcomeSound();
    }
}

playWelcomeSound()
{
    self endon("disconnect");

    self waittill("spawned_player");
    wait 0.1;
    self playLocalSound("welcomevoid");
}

yeahBoi()
{
    trigger = getEnt("yeboi", "targetname");
    if (!isDefined(trigger))
    {
        return;
    }
    for (;;)
    {
        trigger waittill("trigger", player);
        if (!ocj\map::ocjCanActivate(player) || isDefined(player.yeahboi))
        {
            continue;
        }
        player.yeahboi = true;
        player playLocalSound("heheboi");
    }
}

// The original teleporters only take a player who stands upright on the ground
// and moves slower than 286 units per second.
isReadyToTeleport(player)
{
    velocity = player getVelocity();
    groundSpeed = length((velocity[0], velocity[1], 0));
    return player isOnGround() && groundSpeed < 286 && player getStance() == "stand";
}

// The player has left the trigger once teleported; the cooldown only stops a second
// contact in the same moment from starting the route again.
teleportCooldownSeconds()
{
    return 0.1;
}

// A new start of a route lets its finish message show again, as the original timer did.
startRoute(triggerName, destinationName, finishTriggerName, soundAlias, message)
{
    trigger = getEnt(triggerName, "targetname");
    destination = getEnt(destinationName, "targetname");
    if (!isDefined(trigger) || !isDefined(destination))
    {
        return;
    }
    trigger thread routeStartLoop(destination, finishTriggerName, soundAlias, message);
}

routeStartLoop(destination, finishTriggerName, soundAlias, message)
{
    for (;;)
    {
        self waittill("trigger", player);
        if (!ocj\map::ocjCanActivate(player) || !isReadyToTeleport(player))
        {
            continue;
        }
        if (!(self ocj\map::ocjTeleportPlayer(player, destination, ocj\map::ocjTeleportOptions(teleportCooldownSeconds(), false, undefined))))
        {
            continue;
        }
        if (isDefined(player.voidFinished))
        {
            player.voidFinished[finishTriggerName] = undefined;
        }
        player iPrintLnBold(message);
        player playLocalSound(soundAlias);
    }
}

// The secret route's start only asks the player to stand on the ground.
startBotChallenge()
{
    trigger = getEnt("bottelebegin", "targetname");
    destination = getEnt("botteleorigin", "targetname");
    if (!isDefined(trigger) || !isDefined(destination))
    {
        return;
    }
    for (;;)
    {
        trigger waittill("trigger", player);
        if (!ocj\map::ocjCanActivate(player) || !(player isOnGround()))
        {
            continue;
        }
        if (trigger ocj\map::ocjTeleportPlayer(player, destination, ocj\map::ocjTeleportOptions(teleportCooldownSeconds(), false, undefined)))
        {
            player iPrintLnBold("^7Secret Bot Challenge!\nGoodluck!");
        }
    }
}

// After a finish the player is taken back to the hub.
finishTeleport(triggerName)
{
    trigger = getEnt(triggerName, "targetname");
    destination = getEnt("endorigin", "targetname");
    if (!isDefined(trigger) || !isDefined(destination))
    {
        return;
    }
    for (;;)
    {
        trigger waittill("trigger", player);
        if (!ocj\map::ocjCanActivate(player) || !isReadyToTeleport(player))
        {
            continue;
        }
        if (trigger ocj\map::ocjTeleportPlayer(player, destination, ocj\map::ocjTeleportOptions(teleportCooldownSeconds(), false, undefined)))
        {
            player playLocalSound("voidtelelink");
        }
    }
}

botChallengeEndTeleport()
{
    trigger = getEnt("botchallengeendtele", "targetname");
    destination = getEnt("endorigin", "targetname");
    if (!isDefined(trigger) || !isDefined(destination))
    {
        return;
    }
    trigger thread ocj\map::ocjTeleporter(destination, ocj\map::ocjTeleportOptions(teleportCooldownSeconds(), false, undefined));
}

// OpenCJ already announces finishes to everyone; the map tells only the finishing player.
finishMessage(triggerName, routeName, testerThanks)
{
    trigger = getEnt(triggerName, "targetname");
    if (!isDefined(trigger))
    {
        return;
    }
    trigger thread finishMessageLoop(triggerName, routeName, testerThanks);
}

finishMessageLoop(triggerName, routeName, testerThanks)
{
    for (;;)
    {
        self waittill("trigger", player);
        if (!showOnce(player, triggerName))
        {
            continue;
        }
        player iPrintLnBold("^7You completed " + routeName + "^7! Map by ^5Terry");
        if (isDefined(testerThanks))
        {
            player iPrintLn(testerThanks);
        }
    }
}

// Landing on a roof above a finish is shown once per connection, only to that player.
roofMessage(triggerName, roofName)
{
    trigger = getEnt(triggerName, "targetname");
    if (!isDefined(trigger))
    {
        return;
    }
    trigger thread roofMessageLoop(triggerName, roofName);
}

roofMessageLoop(triggerName, roofName)
{
    for (;;)
    {
        self waittill("trigger", player);
        if (showOnce(player, triggerName))
        {
            player iPrintLnBold("^7You landed the " + roofName);
        }
    }
}

// Returns true the first time an eligible player reaches this message trigger.
showOnce(player, triggerName)
{
    if (!ocj\map::ocjCanActivate(player))
    {
        return false;
    }
    if (!isDefined(player.voidFinished))
    {
        player.voidFinished = [];
    }
    if (isDefined(player.voidFinished[triggerName]))
    {
        return false;
    }
    player.voidFinished[triggerName] = true;
    return true;
}
