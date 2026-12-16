// mp_ruins by Rextrus. OpenCJ cleanup of the original map script:
// - the GUID list whose players had their view turned at random is removed; the
//   forced decals stay on through ocjDecals, for players whose decal setting is Map;
// - the welcome, Steam, Discord and website lines after connecting and on every spawn
//   are removed; "Map by Rextrus" and the thanks to remix for the advanced way now
//   follow the finish messages;
// - the Coco Desert Eagle given by the end teleports and the street sign weapon are
//   removed, with the "docking" broadcast; OpenCJ owns equipment;
// - finish and roof messages only reach the player who reached them, once per connection.
main()
{
    ocj\map::ocjDecals(true);
    maps\mp\_load::main();

    game["allies"] = "marines";
    game["axis"] = "opfor";
    game["attackers"] = "allies";
    game["defenders"] = "axis";
    game["allies_soldiertype"] = "desert";
    game["axis_soldiertype"] = "desert";

    setdvar("r_specularcolorscale", "1");
    setdvar("r_glowbloomintensity0", ".25");
    setdvar("r_glowbloomintensity1", ".25");
    setdvar("r_glowskybleedintensity0", ".3");
    setdvar("compassmaxrange", "2200");

    level._effect["torch_fire"] = loadfx("fire/firelp_med_pm");

    // The original teleported without any delay; the cooldown only stops a second
    // contact in the same moment.
    teleportCooldownSeconds = 0.1;
    ocj\map::ocjTeleporters("teleport", ocj\map::ocjTeleportOptions(teleportCooldownSeconds, false, undefined));

    thread initTorchEffect();
    thread finishMessage("hardEnd", "^7You have finished ^1Hard ^7way", undefined);
    thread finishMessage("easyEnd", "^7You have finished ^2Easy ^7way", undefined);
    thread finishMessage("interEnd", "^7You have finished ^5Inter ^7way", undefined);
    thread finishMessage("advEnd", "^7You have finished ^1Advanced ^7way",
        "Special Thanks to ^1remix^7 for co-creating ^1advanced ^7way");
    thread roofMessage("easyRoof", "^7You have landed ^4Easy ^7roof");
    thread roofMessage("interRoof", "^7You have landed ^5Inter ^7roof");
    thread roofMessage("hardRoof", "^7You have landed ^1Hard ^7roof");
}

// The original started the torches five seconds after the map.
initTorchEffect()
{
    wait 5;
    placement = getEntArray("torch", "targetname");
    for (i = 0; i < placement.size; i++)
    {
        thread triggerCustomFX("torch_fire", placement[i].origin, (0, 0, 0), 0);
    }
}

triggerCustomFX(fxid, origin, angle, delay)
{
    wait 0.05;
    if (delay > 0)
    {
        wait delay;
    }

    up = AnglesToUp(angle);
    forward = AnglesToForward(angle);

    level.fx = SpawnFX(level._effect[fxid], origin, forward, up);
    TriggerFX(level.fx);
}

// OpenCJ already announces finishes to everyone; the map tells only the finishing player.
finishMessage(triggerName, message, thanks)
{
    trigger = getEnt(triggerName, "targetname");
    if (!isDefined(trigger))
    {
        return;
    }
    for (;;)
    {
        trigger waittill("trigger", player);
        if (!showOnce(player, triggerName))
        {
            continue;
        }
        player iPrintLnBold(message);
        player iPrintLnBold("Map by ^5Rextrus");
        if (isDefined(thanks))
        {
            player iPrintLnBold(thanks);
        }
    }
}

roofMessage(triggerName, message)
{
    trigger = getEnt(triggerName, "targetname");
    if (!isDefined(trigger))
    {
        return;
    }
    for (;;)
    {
        trigger waittill("trigger", player);
        if (showOnce(player, triggerName))
        {
            player iPrintLnBold(message);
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
    if (!isDefined(player.ruinsFinished))
    {
        player.ruinsFinished = [];
    }
    if (isDefined(player.ruinsFinished[triggerName]))
    {
        return false;
    }
    player.ruinsFinished[triggerName] = true;
    return true;
}
