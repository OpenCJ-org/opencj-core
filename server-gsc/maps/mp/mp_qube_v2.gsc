// mp_qube_v2 by Calum (hard way) and Jac/< (easy way). OpenCJ cleanup of the original
// map scripts (mp_qube_v2.gsc and menus.gsc, which this file no longer loads):
// - the GUID list that announced chosen players joining is removed;
// - the GUID-only weapon buttons (gold Desert Eagle, Colt, USP), the external mod
//   promotion button and the menu button are removed, together with their "no" replies;
// - the menu responses that broadcast jokes about named players are removed;
// - finish messages only reach the player who finished, once per connection.
// The moving brush above those buttons and the breakfast button stay.
main()
{
    preCacheModel("prop_flag_russian");
    preCacheModel("prop_flag_american");
    maps\mp\_load::main();

    game["allies"] = "marines";
    game["axis"] = "opfor";
    game["attackers"] = "axis";
    game["defenders"] = "allies";
    game["allies_soldiertype"] = "desert";
    game["axis_soldiertype"] = "desert";

    thread moveMenuBrush();

    // The original refused further presses for two seconds, for every player at once.
    breakfastCooldownSeconds = 2;
    maps\mp\_opencj_map_players::messageTriggers("sean", "This is Seans Breakfast!",
        breakfastCooldownSeconds);

    thread finishMessage("text", "^1Has finished hard! Made By Calum!");
    thread finishMessage("jack", "^1Has finished easy! Made By Jac/<!");
}

moveMenuBrush()
{
    brush = getEnt("menu", "targetname");
    if (!isDefined(brush))
    {
        return;
    }
    for (;;)
    {
        brush moveZ(-4, 2);
        wait 2;
        brush moveZ(4, 2);
        wait 2;
    }
}

// OpenCJ already announces finishes to everyone; the map tells only the finishing player.
finishMessage(triggerName, message)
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
        if (!isDefined(player.qubeFinished))
        {
            player.qubeFinished = [];
        }
        if (isDefined(player.qubeFinished[triggerName]))
        {
            continue;
        }
        player.qubeFinished[triggerName] = true;
        player iPrintLnBold(player.name + " " + message);
    }
}

