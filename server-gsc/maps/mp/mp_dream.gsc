// mp_dream by Rextrus. OpenCJ cleanup of the original map script:
// - the welcome line and the website contact printed 10 seconds after connecting are
//   removed; the mapper credit now follows each route's finish time;
// - route finish times go only to the finishing player instead of everyone;
// - teleports act only while the player touches them and use per-player cooldowns
//   instead of holding the trigger for everyone. The section teleports still move the
//   player by the mapper's offset and keep their view and speed.
main()
{
    maps\mp\_load::main();

    game["allies"] = "marines";
    game["axis"] = "opfor";
    game["attackers"] = "allies";
    game["defenders"] = "axis";
    game["allies_soldiertype"] = "desert";
    game["axis_soldiertype"] = "desert";

    setdvar("compassmaxrange", "2200");
    setdvar("jump_slowdownenable", "0");
    setDvar("bg_fallDamageMaxHeight", 9999);
    setDvar("bg_fallDamageMinHeight", 9998);

    level._effect["laser_small_orange_big"] = loadfx("glados/laser_small_orange_big");

    level.portal_adv_way = getEnt("circle_adv_way", "targetname");

    if (isDefined(level.portal_adv_way))
    {
        thread triggerCustomFX("laser_small_orange_big", level.portal_adv_way.origin, (0, 90, 0), 0);
    }

    sectionTeleports();

    // The original let a player use these teleports again after 1.5 seconds.
    teleportCooldownSeconds = 1.5;
    maps\mp\_opencj_map_players::teleports("teleport", teleportCooldownSeconds, false);
    maps\mp\_opencj_map_players::teleports("teleport2", teleportCooldownSeconds, true);

    thread interRotatingSpiral();

    thread startWay("easyStartTrigger", "^2Easy", 0);
    thread finishWay("easyFinTrigger", "^2Easy", 0);
    thread startWay("ChallStartTrigger", "^1Challenge", 1);
    thread finishWay("ChallFinTrigger", "^1Challenge", 1);
    thread startWay("HardStartTrigger", "^1Hard", 2);
    thread finishWay("HardFinTrigger", "^1Hard", 2);
    thread startWay("InterStartTrigger", "^5Inter", 3);
    thread finishWay("InterFinTrigger", "^5Inter", 3);
    thread startWay("HybridHardStartTrigger", "^5Hybrid ^1Hard", 4);
    thread finishWay("HybridHardFinTrigger", "^5Hybrid ^1Hard", 4);
    thread startWay("SrStartTrigger", "^6Speedrun", 5);
    thread finishWay("SrFinTrigger", "^6Speedrun", 5);
}

// Route state for the map's own timers. Triggers can fire before the player's
// connection is handled, so every handler makes sure the state exists.
ensureRouteState()
{
    if (isDefined(self.FinishedWay))
    {
        return;
    }
    self.FinishedWay = [];
    self.waytime = [];
    routeCount = 6;
    for (i = 0; i < routeCount; i++)
    {
        self.FinishedWay[i] = true;
    }
}

sectionTeleports()
{
    sectionTeleport("teleportEasyOne", "originEasyOne", "targetEasyOne");
    sectionTeleport("teleportEasyTwo", "originEasyTwo", "targetEasyTwo");
    sectionTeleport("teleportEasyThree", "originEasyThree", "targetEasyThree");
    sectionTeleport("teleportInterOne", "originInterOne", "targetInterOne");
    sectionTeleport("teleportInterTwo", "originInterTwo", "targetInterTwo");
    sectionTeleport("teleportHardOne", "originHardOne", "targetHardOne");
    sectionTeleport("teleportHardTwo", "originHardTwo", "targetHardTwo");
    sectionTeleport("teleportHardThree", "originHardThree", "targetHardThree");
}

// The mapper placed an origin and a target per section; the player moves by their
// difference, so the jump continues seamlessly in the next section.
sectionTeleport(triggerName, originName, targetName)
{
    trigger = getEnt(triggerName, "targetname");
    sectionOrigin = getEnt(originName, "targetname");
    sectionTarget = getEnt(targetName, "targetname");
    if (!isDefined(trigger) || !isDefined(sectionOrigin) || !isDefined(sectionTarget))
    {
        return;
    }
    trigger thread sectionTeleportLoop(sectionTarget.origin - sectionOrigin.origin);
}

sectionTeleportLoop(offset)
{
    // The original let a player use a section teleport again after 0.5 seconds.
    cooldownSeconds = 0.5;
    for (;;)
    {
        self waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player)
            || maps\mp\_opencj_map_players::isCoolingDown(player))
        {
            continue;
        }
        if (!(player isTouching(self)))
        {
            continue;
        }
        maps\mp\_opencj_map_players::startCooldown(player, cooldownSeconds);
        player openCJ\mapBoost::cancel();
        // setOrigin keeps the player's speed and view, as the original did.
        player setOrigin(player.origin + offset);
    }
}

triggerCustomFX(fxid, origin, angle, delay)
{
    wait 0.05;
    if (delay > 0)
    {
        wait delay;
    }

    up = anglesToUp(angle);
    forward = anglesToForward(angle);

    level.fx = spawnFX(level._effect[fxid], origin, forward, up);
    triggerFX(level.fx);
}

interRotatingSpiral()
{
    brush = getEnt("interRotatingSpiral", "targetname");
    if (!isDefined(brush))
    {
        return;
    }

    turnSeconds = 24;
    wait 1;
    for (;;)
    {
        brush rotateYaw(360, turnSeconds);
        wait turnSeconds;
    }
}

startWay(triggerName, routeName, routeIndex)
{
    level endon("game_ended");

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
        player ensureRouteState();
        if (player.FinishedWay[routeIndex])
        {
            player iPrintLn("You have chosen " + routeName + "^7 way");
            player iPrintLn("Have ^5Fun^7");
            player.waytime[routeIndex] = getTime();
            player.FinishedWay[routeIndex] = false;
        }
    }
}

// OpenCJ announces every finish itself; the map's time and credit go to the player only.
finishWay(triggerName, routeName, routeIndex)
{
    level endon("game_ended");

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
        player ensureRouteState();
        if (player.FinishedWay[routeIndex] || !isDefined(player.waytime[routeIndex]))
        {
            continue;
        }
        elapsedMs = getTime() - player.waytime[routeIndex];
        player iPrintLnBold("^5" + player.name + " ^7has finished " + routeName + " ^7way in ^5" + realtime(elapsedMs));
        player iPrintLnBold("^7Map by ^5Rextrus");
        player.FinishedWay[routeIndex] = true;
        player.waytime[routeIndex] = undefined;
    }
}

realtime(elapsedMs)
{
    seconds = int(elapsedMs / 1000);
    hours = int(seconds / 3600);
    seconds = seconds % 3600;
    minutes = int(seconds / 60);
    seconds = seconds % 60;

    if (seconds <= 9)
    {
        seconds = "0" + seconds;
    }
    if (minutes <= 9)
    {
        minutes = "0" + minutes;
    }
    if (hours <= 9)
    {
        hours = "0" + hours;
    }

    return "" + hours + ":" + minutes + ":" + seconds;
}
