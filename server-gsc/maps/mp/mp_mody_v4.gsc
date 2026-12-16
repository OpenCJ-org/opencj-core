// mp_mody_v4 by HaMoDy and Funk. OpenCJ cleanup of the original map script:
// - the welcome popup after spawning and the creator line every 15 minutes are removed;
//   the credits after the end teleports keep the creator credit;
// - the "noob" taunt shown to everyone and the map name, version and release date shown
//   when the sign next to the spawn is shot are removed;
// - finish messages only reach the player who finished, once per connection;
// - an end teleport no longer waits for one player's 13 seconds of credits before it
//   can teleport the next player; the credits play for each player on their own;
// - the node puzzle and the prize behind its door ignore spectators and noclip, and the
//   prize (the "Admin's Gravity Gun", a USP) no longer gives a weapon and just says
//   that the player found the secret.
main()
{
    maps\mp\_load::main();

    level.nodeCount = 0;

    level._effect["mody4_spotlight"] = loadfx("codjumper/mody4_spotlight");
    level._effect["mody4_spotlight2"] = loadfx("codjumper/mody4_spotlight2");
    level._effect["mody4_flame"] = loadfx("codjumper/mody4_flame");
    level._effect["mody4_fire1"] = loadfx("codjumper/mody4_fire1");
    level._effect["mody4_fire2"] = loadfx("codjumper/mody4_fire2");
    level._effect["mody4_fire3"] = loadfx("codjumper/mody4_fire3");
    level._effect["mody4_fire4"] = loadfx("codjumper/mody4_fire4");
    level._effect["mody4_beam"] = loadfx("codjumper/mody4_beam");

    game["allies"] = "marines";
    game["axis"] = "opfor";
    game["attackers"] = "axis";
    game["defenders"] = "allies";
    game["allies_soldiertype"] = "desert";
    game["axis_soldiertype"] = "desert";

    thread fx();

    thread bars1();
    thread bars2();

    // The original moved the player as soon as the trigger fired.
    teleportCooldownSeconds = 0;
    ocj\map::ocjTeleporters("spawntele", ocj\map::ocjTeleportOptions(teleportCooldownSeconds, false, undefined));
    ocj\map::ocjTeleporters("intertele", ocj\map::ocjTeleportOptions(teleportCooldownSeconds, false, undefined));
    ocj\map::ocjTeleporters("easytele", ocj\map::ocjTeleportOptions(teleportCooldownSeconds, false, undefined));
    ocj\map::ocjTeleporters("hardtele", ocj\map::ocjTeleportOptions(teleportCooldownSeconds, false, undefined));

    thread node("node1", (-5280, 5408, -6636), (270, 0, 0));
    thread node("node2", (-5280, 10976, -6636), (270, 0, 0));
    thread node("node3", (-12896, 10976, -6636), (270, 0, 0));
    thread node("node4", (-12896, 5408, -6636), (270, 0, 0));

    // The prize no longer gives the USP; the message still tells the player they found it.
    prizeMessageSeconds = 5;
    ocj\map::ocjMessageZones("gravgun", "^7You found the ^5secret^7!", prizeMessageSeconds);

    thread finishMessage("easy_end", "^7You finished ^2Easy^7!");
    thread finishMessage("inter_end", "^7You finished ^6Intermediate^7!");
    thread finishMessage("hard_end", "^7You finished ^1Hard^7!");

    endTeleports = getEntArray("teleport", "targetname");
    for (i = 0; i < endTeleports.size; i++)
    {
        endTeleports[i] thread endTeleport();
    }
}

// The four nodes are shared: the first player to touch a node lights it for everyone,
// and the fourth node opens the door to the prize for everyone.
node(triggerName, origin, angle)
{
    door = getEnt("door", "targetname");
    trigger = getEnt(triggerName, "targetname");
    if (!isDefined(trigger))
    {
        return;
    }
    for (;;)
    {
        trigger waittill("trigger", player);
        if (ocj\map::ocjCanActivate(player))
        {
            break;
        }
    }

    level.nodeCount++;
    triggerCustomFX("mody4_spotlight2", origin, angle, 0);
    player iPrintLn(level.nodeCount + " of 4 nodes actived!");

    if (level.nodeCount == 4 && isDefined(door))
    {
        door moveZ(144, 3, 1, 2);
        door waittill("movedone");
        // The player may have left during the three seconds the door takes to open.
        if (isDefined(player))
        {
            player iPrintLnBold("Now reach the top to receive a prize!");
        }
    }
}

// Each player sees a route's finish message once per connection; nobody else sees it.
finishMessage(targetName, message)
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
        if (!isDefined(player.modyV4Finished))
        {
            player.modyV4Finished = [];
        }
        if (isDefined(player.modyV4Finished[targetName]))
        {
            continue;
        }
        player.modyV4Finished[targetName] = true;
        player iPrintLnBold(message);
    }
}

// The end teleports send a finished player to the room below the spawn and then show the
// mapper's credits to that player.
endTeleport()
{
    // The original moved the player as soon as the trigger fired.
    teleportCooldownSeconds = 0;
    for (;;)
    {
        self waittill("trigger", player);
        if (self ocj\map::ocjTeleportPlayer(player, undefined, ocj\map::ocjTeleportOptions(teleportCooldownSeconds, false, undefined)))
        {
            player thread showFinishCredits();
        }
    }
}

// One run of the credits per player at a time; finishing again while they play does not
// start a second copy.
showFinishCredits()
{
    self endon("disconnect");
    if (isDefined(self.modyV4CreditsPlaying))
    {
        return;
    }
    self.modyV4CreditsPlaying = true;
    wait 1;
    self iPrintLnBold("^7Congratulations on finishing ^3mp_mody_v4^7");
    wait 3;
    self iPrintLnBold("^7Make sure to try the other ways as well!");
    wait 3;
    self iPrintLnBold("^7Map created by ^1HaMoDy ^7& ^1Funk^7!");
    wait 3;
    self iPrintLnBold("^7Thanks to all testers!");
    wait 3;
    self iPrintLnBold("^7Thanks for playing!");
    self iPrintLn("^7Try to find the secrets as well!");
    self.modyV4CreditsPlaying = undefined;
}

fx()
{
    triggerCustomFX("mody4_spotlight", (7488, -11840, 25872), (270, 0, 0), 0);
    triggerCustomFX("mody4_spotlight", (7872, -11840, 25968), (270, 0, 0), 0);
    triggerCustomFX("mody4_spotlight", (8256, -11840, 26064), (270, 0, 0), 0);
    triggerCustomFX("mody4_spotlight", (8640, -11840, 26160), (270, 0, 0), 0);
    triggerCustomFX("mody4_spotlight", (9024, -11840, 26256), (270, 0, 0), 0);
    triggerCustomFX("mody4_spotlight", (9408, -11840, 26352), (270, 0, 0), 0);

    triggerCustomFX("mody4_flame", (10384, -11840, 26272), (270, 0, 0), 0);

    triggerCustomFX("mody4_fire1", (17280, -11392, 26368), (270, 0, 0), 0);

    triggerCustomFX("mody4_fire2", (23936, -8256, 25664), (270, 0, 0), 0);

    triggerCustomFX("mody4_fire3", (-3712, 4608, 3296), (270, 0, 0), 0);
    triggerCustomFX("mody4_fire3", (-3712, 11776, 3296), (270, 0, 0), 0);
    triggerCustomFX("mody4_fire3", (-14720, 11776, 3296), (270, 0, 0), 0);
    triggerCustomFX("mody4_fire3", (-14720, 4608, 3296), (270, 0, 0), 0);

    triggerCustomFX("mody4_fire4", (-14736, 9096, 672), (270, 0, 0), 0);

    triggerCustomFX("mody4_beam", (-3114, -11589, 31300), (270, 0, 0), 0);
    triggerCustomFX("mody4_beam", (-3114, -11613, 31300), (270, 0, 0), 0);
    triggerCustomFX("mody4_beam", (-3114, -11637, 31300), (270, 0, 0), 0);
    triggerCustomFX("mody4_beam", (-3114, -11661, 31300), (270, 0, 0), 0);
    triggerCustomFX("mody4_beam", (-3114, -11685, 31300), (270, 0, 0), 0);
    triggerCustomFX("mody4_beam", (-3098, -11589, 31300), (270, 0, 0), 0);
    triggerCustomFX("mody4_beam", (-3098, -11613, 31300), (270, 0, 0), 0);
    triggerCustomFX("mody4_beam", (-3098, -11637, 31300), (270, 0, 0), 0);
    triggerCustomFX("mody4_beam", (-3098, -11661, 31300), (270, 0, 0), 0);
    triggerCustomFX("mody4_beam", (-3098, -11685, 31300), (270, 0, 0), 0);

    triggerCustomFX("mody4_beam", (-3114, -11589, 28616), (-270, 0, 0), 0);
    triggerCustomFX("mody4_beam", (-3114, -11613, 28616), (-270, 0, 0), 0);
    triggerCustomFX("mody4_beam", (-3114, -11637, 28616), (-270, 0, 0), 0);
    triggerCustomFX("mody4_beam", (-3114, -11661, 28616), (-270, 0, 0), 0);
    triggerCustomFX("mody4_beam", (-3114, -11685, 28616), (-270, 0, 0), 0);
    triggerCustomFX("mody4_beam", (-3098, -11589, 28616), (-270, 0, 0), 0);
    triggerCustomFX("mody4_beam", (-3098, -11613, 28616), (-270, 0, 0), 0);
    triggerCustomFX("mody4_beam", (-3098, -11637, 28616), (-270, 0, 0), 0);
    triggerCustomFX("mody4_beam", (-3098, -11661, 28616), (-270, 0, 0), 0);
    triggerCustomFX("mody4_beam", (-3098, -11685, 28616), (-270, 0, 0), 0);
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

    level.fx = spawnFx(level._effect[fxid], origin, forward, up);
    triggerFx(level.fx);
}

// The two bars move in opposite directions on the same use trigger; each runs one
// complete cycle at a time for everyone.
bars1()
{
    trigger = getEnt("bars_trigger", "targetname");
    object = getEnt("bars1", "targetname");
    while (1)
    {
        trigger waittill("trigger", player);
        object moveZ(-56, 3, 1, 2);
        object waittill("movedone");
        wait 3;
        object moveZ(56, 3, 1, 2);
        object waittill("movedone");
        wait 1;
    }
}

bars2()
{
    trigger = getEnt("bars_trigger", "targetname");
    object = getEnt("bars2", "targetname");
    while (1)
    {
        trigger waittill("trigger", player);
        object moveZ(56, 3, 1, 2);
        object waittill("movedone");
        wait 3;
        object moveZ(-56, 3, 1, 2);
        object waittill("movedone");
        wait 1;
    }
}
