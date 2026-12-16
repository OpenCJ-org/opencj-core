// mp_phoenix by Furi. OpenCJ cleanup of the original map script:
// - the weapon pickups, the credit advert repeated every 15 minutes and the welcome
//   messages after spawning are removed; the mapper, helper and sky credits now follow
//   each finish message;
// - finish messages and the credit room jokes reach only the player who touches them;
// - teleports, the jump pad and the music menu act only for the touching player.
main()
{
	maps\mp\mp_phoenix_effects::main();

	teles = GetEntArray("teleport", "targetname");
    for(i = 0; i < teles.size; i++)
    {
        teles[i] thread teleporter();
    }

	maps\mp\_load::main();

	game["allies"] = "marines";
	game["axis"] = "opfor";
	game["attackers"] = "axis";
	game["defenders"] = "allies";
	game["allies_soldiertype"] = "desert";
	game["axis_soldiertype"] = "desert";
	game["menu_music"] = "musicmenu";

    precacheMenu(game["menu_music"]);

	thread setupends();
	thread setupscreen();
	thread jumppad("pad1", 6, (-90,0,0), true);
	thread rotate();
	thread ThreadMenu();
	thread playerMessage("credit1", false, "^5Sycotic ^7is Great!");
	thread playerMessage("credit2", false, "^2Trickshot ^7married an elevator!");
	thread playerMessage("credit3", false, "^6Toxic ^7is just Toxic!");
	thread playerMessage("credit4", false, "^3Funk's ^7mapping blows!");
	thread playerMessage("credit5", false, "^1Skazy ^7is a Toblerone");
	thread playerMessage("credit6", false, "^2Mapper ^7chases potatoes!");
}

playerMessage(entity, showAll, message)
{
    maps\mp\_opencj_map_players::messageTriggers(entity, message, 5);
}

rotate()
{
  _fan = getentarray("rotate","targetname");

   for(i=0; i < _fan.size; i++)
   {
    _fan[i] thread spin();
   }
}

spin()
{
    while(true)
    {
        self rotateYaw(360,5);
        wait 5;
    }
}

ThreadMenu()
{
	trig = getEnt("musictrigger", "targetname");

	while(1)
	{
		trig waittill ( "trigger", player );
        if (!maps\mp\_opencj_map::isPlayerActor(player))
        {
            continue;
        }

		player thread MusicMenu(player);
	}
}

MusicMenu(player)
{
    // Re-entry replaces this player's listener instead of accumulating handlers.
    self notify("phoenix_music_menu");
    self endon("phoenix_music_menu");
    self endon("disconnect");
    self endon("death");
    self endon("spectator");
    self openMenu("musicmenu");
    for (;;)
    {
        self waittill("menuresponse", menu, response);
        if (menu != "musicmenu")
        {
            continue;
        }
        switch (response)
        {
            case "song1":
            case "song2":
            case "song3":
            case "song4":
            case "song5":
                self playLocalSound(response);
                break;
        }
        self closeMenu();
        return;
    }
}

setupscreen()
{
    thread setuparray("tv_trigger","rotate",10);
}

setuparray(trigname,tname,counts)
{
    i = 0;
    sarray = [];
    while(i!=counts)
    {
        numstr = i + 1;
        var_name = "";
        var_name = tname + numstr;
        sarray[i] = getent(var_name,"targetname");
        sarray[i] hide();
        i = i+1;
    }
    thread doscreen(trigname,sarray,counts);
}

doscreen(triggerName, screens, count)
{
    trigger = getEnt(triggerName, "targetname");
    if (!isDefined(trigger) || count < 1 || screens.size != count)
    {
        return;
    }
    // All players see the same screen; retain one shared selection/cooldown.
    current = 0;
    for (;;)
    {
        trigger waittill("trigger", player);
        if (!maps\mp\_opencj_map::isPlayerActor(player))
        {
            continue;
        }
        screens[current] hide();
        current = (current + 1) % count;
        screens[current] show();
        wait 2;
    }
}

teleporter()
{
    maps\mp\_opencj_map_players::transporter(0.05, false);
}

setupends()
{
    getent("endeasy", "targetname") thread doend("finish_easy", "^2Easy");
    getent("endinter", "targetname") thread doend("finish_inter", "^3Inter");
    getent("endhard", "targetname") thread doend("finish_hard", "^6Hard");
    getent("endadv", "targetname") thread doend("finish_adv", "^5Advanced");
    getent("endbhop", "targetname") thread doend("finish_bhop", "^4Bhop");
    getent("endfun", "targetname") thread doend("finish_fun", "^6Fun");
    getent("endsecret", "targetname") thread doend("finish_secret", "^1Secret");
}

addtrigger(triggerName)
{
    if (!isDefined(self.trigs))
    {
        self.trigs = [];
    }
    self.trigs[triggerName] = true;
}

hastrigger(trig)
{
	if(!isdefined(self.trigs))
	{
	    return false;
	}
	if(!isdefined(self.trigs[trig]))
	{
	    return false;
	}
	return true;
}

// OpenCJ announces every finish itself; the map's message and the credits that the
// original showed after spawning go to the finishing player only, once per route.
doend(item, routeName)
{
    while(true)
    {
        self waittill("trigger", player);
        if (!maps\mp\_opencj_map::isPlayerActor(player))
        {
            continue;
        }
        if(!player hastrigger(item))
        {
            player addtrigger(item);
            player iPrintLnBold("Congrats " + player.name + " You've finished " + routeName + " ^7way!");
            player iPrintLnBold("Map created by ^1Furi^7!");
            player iPrintLn("Special thanks to ^2Funk^7, ^2Sycotic^7, ^2Skazy^7 for all the help!");
            player iPrintLn("Credit to ^3AlterEgo^7 for creating the custom sky!");
        }
    }
}

jumppad(which, strength, direction, checkGround)
{
    trigger = getEnt(which, "targetname");
    bullseye = getEnt("bullseye", "targetname");
    if (!isDefined(trigger) || !isDefined(bullseye))
    {
        return;
    }
    // The bullseye still unlocks the secret pad for the whole map.
    for (;;)
    {
        bullseye waittill("trigger", player);
        if (!maps\mp\_opencj_map::isPlayerActor(player))
        {
            continue;
        }
        if (isAlive(player)
            && player isTouching(bullseye))
        {
            break;
        }
    }
    bullseye delete();
    for (;;)
    {
        trigger waittill("trigger", player);
        trigger activateJumpPad(player, strength, direction, checkGround);
    }
}

activateJumpPad(player, strength, direction, checkGround)
{
    if (!maps\mp\_opencj_map_players::canActivate(player)
        || !(player isTouching(self)) || (checkGround && !(player isOnGround()))
        || maps\mp\_opencj_map_players::isCoolingDown(player))
    {
        return false;
    }
    maps\mp\_opencj_map_players::startCooldown(player, 0.05);
    player maps\mp\_opencj_map::damageBoost(strength, direction);
    return true;
}
