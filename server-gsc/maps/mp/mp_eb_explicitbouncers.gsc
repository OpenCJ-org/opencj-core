// mp_eb_explicitbouncers by ROTANT (Explicit Bouncers). OpenCJ cleanup of the original map script:
// - the VIP and admin privileges for listed GUIDs are removed: the weapons, endless ammo,
//   rank and player model at spawn, the admin zone teleport and the debug dvar lines;
// - the seven weapon vending machines no longer give weapons;
// - the welcome lines at spawn and the "Map By ROTANT" HUD are removed; the special thanks
//   to Rain and Rich now end the finish message, which keeps the creator credit;
// - the credit pads reach only the player who touches them, with a cooldown per player;
// - the earthquake machine shakes only the player who started it, with a cooldown per player;
// - teleports move only a player touching the trigger, at once, with a cooldown per player;
// - the spacefighters fly as before, but their cannons and their damage are removed, so a
//   pilot cannot hurt or shoot down other players (mp_eb_explicitbouncers_spacefighter.gsc).
main()
{
    level.fx_spacefighter_contrail = loadfx("spacefighter_contrail");
    level.fx_spacefighter_burner = loadfx("spacefighter_afterburner");
    level.fx_spacefighter_explosion = loadfx("spacefighter_explosion");

    maps\mp\_load::main();
    maps\mp\_door::main();
    maps\mp\mp_eb_explicitbouncers_spacefighter::main();

    maps\mp\_compass::setupMiniMap("compass_map_mp_explicitbouncers");

    ambientPlay("ambient_backlot_ext");

    game["allies"] = "marines";
    game["axis"] = "opfor";
    game["attackers"] = "axis";
    game["defenders"] = "allies";
    game["allies_soldiertype"] = "desert";
    game["axis_soldiertype"] = "desert";

    setdvar("r_specularcolorscale", "1");
    setdvar("r_glowbloomintensity0", ".25");
    setdvar("r_glowbloomintensity1", ".25");
    setdvar("r_glowskybleedintensity0", ".3");
    setdvar("compassmaxrange", "1800");

    thread slidingDoor("techdoor", "techswitch");
    thread earthMachine();
    thread quake();
    thread finishMessage();
    creditPads();
    teleports();
}

// The tech room door slides open while a player holds use on its switch.
slidingDoor(doorName, switchName)
{
    door = getEnt(doorName, "targetname");
    trigger = getEnt(switchName, "targetname");
    if (!isDefined(door) || !isDefined(trigger))
    {
        return;
    }
    for (;;)
    {
        trigger waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player) || !player useButtonPressed())
        {
            continue;
        }
        door moveY(100, 3, 0, 0);
        door waittill("movedone");
        wait 5;
        door moveY(-100, 3, 0, 0);
        door waittill("movedone");
        wait 5;
    }
}

// The earthquake machine rises while a player holds use on its switch, then drops back.
earthMachine()
{
    machine = getEnt("earthmachine", "targetname");
    trigger = getEnt("earthmachineswitch", "targetname");
    if (!isDefined(machine) || !isDefined(trigger))
    {
        return;
    }
    for (;;)
    {
        trigger waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player) || !player useButtonPressed())
        {
            continue;
        }
        machine moveZ(66, 6, 0, 0);
        machine waittill("movedone");
        wait 1;
        machine moveZ(-66, 0.1, 0, 0);
        machine waittill("movedone");
        wait 5;
    }
}

// Pressing use on the earthquake machine shakes the screen of the player who pressed it.
quake()
{
    trigger = getEnt("earthquake", "targetname");
    sound = getEnt("sound", "targetname");
    if (!isDefined(trigger) || !isDefined(sound))
    {
        return;
    }
    // The original allowed the next earthquake nine seconds after the last one.
    cooldownSeconds = 9;
    for (;;)
    {
        trigger waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player)
            || trigger maps\mp\_opencj_map_players::isCoolingDown(player))
        {
            continue;
        }
        trigger maps\mp\_opencj_map_players::startCooldown(player, cooldownSeconds);
        player iPrintLnBold("Earthquake sequence ^3initiated.");
        player thread shakeScreen();
    }
}

// The engine's earthquake has no player argument: every client within its radius of the
// source shakes. So a short quake is started at this player's eyes every tenth of a second
// with a small radius, fading as the original eight-second quake did (as on mp_unbelievable).
shakeScreen()
{
    self notify("explicitbouncers_quake");
    self endon("explicitbouncers_quake");
    self endon("disconnect");
    // The original started the earthquake seven seconds after the button was pressed.
    wait 7;
    if (!maps\mp\_opencj_map_players::canActivate(self))
    {
        return;
    }
    self playLocalSound("elm_quake_sub_rumble");
    quakeScale = 0.7;
    quakeSeconds = 8;
    refreshSeconds = 0.1;
    // Each short quake outlasts the next refresh, so the shake does not drop out between them.
    pieceSeconds = 0.5;
    // Large enough for the player's movement until the next refresh, small enough to leave
    // other players out.
    quakeRadius = 128;
    for (elapsedSeconds = 0; elapsedSeconds < quakeSeconds; elapsedSeconds += refreshSeconds)
    {
        remainingScale = quakeScale * (1 - elapsedSeconds / quakeSeconds);
        earthquake(remainingScale, pieceSeconds, self getEye(), quakeRadius);
        wait refreshSeconds;
    }
}

// Each player sees their own finish message once per connection. OpenCJ already
// announces finishes to everyone.
finishMessage()
{
    trigger = getEnt("end", "targetname");
    if (!isDefined(trigger))
    {
        return;
    }
    for (;;)
    {
        trigger waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player) || isDefined(player.explicitBouncersFinished))
        {
            continue;
        }
        player.explicitBouncersFinished = true;
        player iPrintLnBold("Weldone ^6" + player.name + "^7, you have completed the map!");
        player iPrintLnBold("Map by ^1ROTANT ^6- ^1E^6xplicit ^1B^6ouncers");
        player iPrintLnBold("Special thanks to ^6Rain ^7and ^6Rich");
    }
}

// The pads in the room with the former weapon vending machines credit the mappers.
creditPads()
{
    // The original pads waited four seconds after each message.
    messageSeconds = 4;
    credits = [];
    credits["square1"] = "^6Explicit Bouncers ^7 - Created by ^6ROTANT^7 & ^6prime";
    credits["square2"] = "^6pr!m3 ^7is a ^6god^7!!!";
    credits["square3"] = "^6ROTANT ^7is a ^6GOD^7!!!";
    credits["square4"] = "^7ALL HAIL ^6ROTANT ^7AND ^6PR!M3";
    credits["square5"] = "^7ADMINS ARE ^6GODS^7!!!";
    credits["square6"] = "^7MAP CREATED BY ^6ROTANT";
    names = getArrayKeys(credits);
    for (i = 0; i < names.size; i++)
    {
        maps\mp\_opencj_map_players::messageTriggers(names[i], credits[names[i]], messageSeconds);
    }
}

teleports()
{
    // The original teleporter waited 0.1 seconds before and after each teleport.
    teleportCooldownSeconds = 0.1;
    maps\mp\_opencj_map_players::teleports("enter", teleportCooldownSeconds, false);

    // The ship pads at the spawn lead to the two spacefighter zones. They keep the
    // player's view, as the original did.
    blueZone = spawnStruct();
    blueZone.origin = (-3612, 2624, -10560);
    shipPad("ship_blue", blueZone, "You have gained acces to the ^4Blue^7 spacefighter zone.");
    redZone = spawnStruct();
    redZone.origin = (8588, -2552, -10560);
    shipPad("ship_red", redZone, "You have gained acces to the ^1Red ^7spacefighter zone.");
}

shipPad(targetName, destination, message)
{
    trigger = getEnt(targetName, "targetname");
    if (!isDefined(trigger))
    {
        return;
    }
    teleportCooldownSeconds = 0.1;
    keepAngles = true;
    trigger thread maps\mp\_opencj_map_players::transporter(teleportCooldownSeconds, keepAngles,
                                                           message, destination);
}

