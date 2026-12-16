// mp_unbelievable by Ultimate. OpenCJ cleanup of the original map scripts. This file
// replaces the map's maps\mp\texts, teleport, quake and jumper scripts, so those
// generic paths are not overridden for other maps:
// - r_fullbright is no longer forced on every connecting player;
// - the welcome near the spawn is gone; "Map created by Ultimate" follows every finish;
// - route, finish, roof, thank-you and end-room messages reach only the player who
//   touched them, once per connection;
// - jokes, taunts, the toilet joke on the Inter route and the clan adverts are removed;
// - teleports and the launcher work per player instead of one player at a time, and
//   the launcher deletes the mover it creates;
// - the earthquake shakes and tells only the player who started it, with a cooldown
//   per player instead of one earthquake at a time for the whole server.
main()
{
	maps\mp\_load::main();
	initMessages();
	initTeleports();
	thread quake();
	thread launcher();

	ambientPlay("ambient_backlot_ext");

	game["allies"] = "sas";
	game["axis"] = "opfor";
	game["attackers"] = "axis";
	game["defenders"] = "allies";
	game["allies_soldiertype"] = "woodland";
	game["axis_soldiertype"] = "woodland";

	setdvar( "r_specularcolorscale", "1" );

	setdvar("r_glowbloomintensity0",".25");
	setdvar("r_glowbloomintensity1",".25");
	setdvar("r_glowskybleedintensity0",".3");
	setdvar("compassmaxrange","1800");
}

initMessages()
{
	// Route choices.
	thread showOnce("hardtext", "You chose ^1Advanced Way!", "^5OS ^7Only, ^3Good Luck!");
	thread showOnce("eletext", "You chose ^3Elevator Way^7!", "^5OS ^7Only, ^3Good Luck!");
	thread showOnce("intertext", "You Chose ^4Inter Way^7!", "^5OS^3/^1Nos,^3Good Luck!");
	thread showOnce("easytext", "You Chose ^2Easy Way^7!", "^5OS ^7Only, ^3Good Luck!");

	// Finishes and roofs. OpenCJ announces every finish itself.
	thread showOnce("hardend", "You finished ^1Advanced ^7Way!", "Map created by ^3Ultimate");
	thread showOnce("elefin", "You finished ^3Elevator Way!", "Map created by ^3Ultimate");
	thread showOnce("interend", "You finished ^4Inter ^7Way!", "Map created by ^3Ultimate");
	thread showOnce("easyfin", "You finished ^2Easy ^7Way!", "Map created by ^3Ultimate^7, Try Under ^18min?");
	thread showOnce("hardroof", "You reached ^1Advanced ^5Roof!");
	thread showOnce("interroof", "You reached ^4Inter ^5Roof!");
	thread showOnce("easyroof", "You reached ^2Easy ^5Roof");

	// Thanks in the end rooms.
	thread showOnce("credit1", "^3 Thanks to ^1Lovely ^5Chusteen ^7For ^5Scripting Help^1<3");
	thread showOnce("credit2", "^3 Thanks to  ^5Asker  ^7For  ^3Elevator ^7Way Testing^1<3");
	thread showOnce("credit3", "^3 Thanks to  ^5Dan ^7For ^3Elevator ^7Way Testing^1<3");
	thread showOnce("credit4", "^3Thanks to ^5TrikX ^7 for scripting help^1<3");
	thread showOnce("credit5", "^3Thanks to ^5Pr!m3 ^7for keeping our ^5server ^7up^1<3");
	thread showOnce("credit6", "^3Thanks to ^5asdf ^7for the Great ^5Mod ^1<3");
	thread showOnce("credit7", "Thanks to ^6Nicki ^7for ^5Scripting help^1<3");
	thread showOnce("credit8", "^3Thanks to ^1Devilsyard ^7for the Great ^5Website ^1<3");
	thread showOnce("intercredit1", "^3 Thanks to  ^5Macrosss  ^7For  ^4Inter ^7Way Testing^1<3");
	thread showOnce("intercredit2", "^3 Thanks to  ^5Marno  ^7For  ^4Inter ^7Way Testing^1<3");
	thread showOnce("easycredit1", "Thanks to  ^5xTonzoxD ^7For ^2Easy ^7Way Testing^5:D ");

	// Other end-room lines.
	thread showOnce("easycredit2", "^2To Be ^5Continued^2?");
	thread showOnce("hardcredit6", "^3 To be ^5Continued^1?");
	thread showOnce("hardroofcredit3", "You are an ^6Elite");
	thread showOnce("hardcredit2", "You are ^3Unbelievable^1!");
	thread showOnce("hardcredit4", "Sir, You're a ^5Beast^1<3");
}

// Shows the lines to the touching player the first time they touch the trigger.
showOnce(targetName, firstLine, secondLine)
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
		if (!isDefined(player.unbelievableShown))
		{
			player.unbelievableShown = [];
		}
		if (isDefined(player.unbelievableShown[targetName]))
		{
			continue;
		}
		player.unbelievableShown[targetName] = true;
		player iPrintLnBold(firstLine);
		if (isDefined(secondLine))
		{
			player iPrintLnBold(secondLine);
		}
	}
}

initTeleports()
{
	teleport("hardstart1", "hardstart2");
	teleport("ebcmemberstart1", "ebcmemberstart2");
	teleport("ebcmemberstarttwo1", "ebcmemberstarttwo2");
	teleport("eletp1", "eletp2");
	teleport("secretteleport1", "secretteleport2");
	teleport("secretteleportwo1", "secretteleportwo2");
	teleport("bigslidetp1", "bigslidetp2");
	teleport("elesecret1", "elesecret2");
	teleport("eletptwo1", "eletptwo2");
	teleport("elefinish1", "elefinish2");
	teleport("phone1", "phone2");
	teleport("interstart1", "interstart2");
	teleport("intermiddle1", "intermiddle2");
	teleport("intermiddletwo1", "intermiddletwo2");
	teleport("easystart1", "easystart2");
	teleport("easymiddle1", "easymiddle2");
	teleport("interfin1", "interfin2");
	teleport("eletostart1", "eletostart2");
	teleport("easytostart1", "easytostart2");
	teleport("intersecret1", "intersecret2");
	teleport("elesecretfin1", "elesecretfin2");
	teleport("bigslidetpstart1", "bigslidetpstart2");
	teleport("bigslidetpfin1", "bigslidetpfin2");
	teleport("introof1", "introof2");
	teleport("hardfin1", "hardfin2");
	teleport("hard2fin1", "hard2fin2");
	teleport("hardtostart1", "hardtostart2");

	// Shooting these targets teleports the shooter.
	shotTeleport("phonetwo1", "phonetwo2");
	shotTeleport("quaketrigger1", "quaketrigger2");
	shotTeleport("quakesnipe1", "quakesnipe2");
}

// The original teleported on every touch and kept the player's view angles.
// One server frame of cooldown stops a repeat before the move has landed.
teleport(triggerName, destinationName)
{
	trigger = getEnt(triggerName, "targetname");
	destination = getEnt(destinationName, "targetname");
	if (!isDefined(trigger) || !isDefined(destination))
	{
		return;
	}
	teleportCooldownSeconds = 0.05;
	keepViewAngles = true;
	trigger thread maps\mp\_opencj_map_players::transporter(teleportCooldownSeconds, keepViewAngles, undefined, destination);
}

// A damage trigger is shot from a distance, so the shooter is not touching it and the
// contact check of the shared teleport does not apply.
shotTeleport(triggerName, destinationName)
{
	trigger = getEnt(triggerName, "targetname");
	destination = getEnt(destinationName, "targetname");
	if (!isDefined(trigger) || !isDefined(destination))
	{
		return;
	}
	trigger thread shotTeleportListener(destination);
}

shotTeleportListener(destination)
{
	shotCooldownSeconds = 0.05;
	for (;;)
	{
		self waittill("trigger", player);
		if (!maps\mp\_opencj_map_players::canActivate(player)
			|| maps\mp\_opencj_map_players::isCoolingDown(player))
		{
			continue;
		}
		maps\mp\_opencj_map_players::startCooldown(player, shotCooldownSeconds);
		player thread moveShooter(destination);
	}
}

// Damage can be reported while the engine handles the shooter's input, and
// setOriginAndAngles runs Pmove, which must run from the normal game frame
// (see opencj\buttonpress.gsc). So the move waits for the next frame.
moveShooter(destination)
{
	self endon("disconnect");
	wait 0.05;
	if (!maps\mp\_opencj_map_players::canActivate(self))
	{
		return;
	}
	self openCJ\mapBoost::cancel();
	self setOriginAndAngles(destination.origin, self getPlayerAngles());
}

// Pressing use near the spawn shakes the screen of the player who pressed it for eight
// seconds and tells only that player.
quake()
{
	trigger = getEnt("earthquake", "targetname");
	if (!isDefined(trigger))
	{
		return;
	}
	// The original allowed the next earthquake three seconds after the last one.
	cooldownSeconds = 3;
	for (;;)
	{
		trigger waittill("trigger", player);
		if (!maps\mp\_opencj_map_players::canActivate(player)
			|| trigger maps\mp\_opencj_map_players::isCoolingDown(player))
		{
			continue;
		}
		trigger maps\mp\_opencj_map_players::startCooldown(player, cooldownSeconds);
		player thread shakeScreen();
	}
}

// The engine's earthquake has no player argument: every client within its radius of the
// source shakes, scaled down with its distance, and the client measures that distance
// again every frame. So a short quake is started at this player's eyes every tenth of a
// second with a small radius, fading as the original eight-second quake did. Another
// player standing within that radius of this player shakes too, more weakly.
shakeScreen()
{
	self notify("unbelievable_quake");
	self endon("unbelievable_quake");
	self endon("disconnect");
	// The original waited a second before the earthquake started.
	wait 1;
	if (!maps\mp\_opencj_map_players::canActivate(self))
	{
		return;
	}
	self iPrintLnBold("^1Unleashed The ^5Ultimates ^1FURY!!!");
	self playLocalSound("elm_quake_sub_rumble");
	quakeScale = 0.7;
	quakeSeconds = 8;
	refreshSeconds = 0.1;
	// Each short quake outlasts the next refresh, so the shake does not drop out between them.
	pieceSeconds = 0.5;
	// Large enough for the distance between the player's own view and the server's eye
	// position until the next refresh, small enough to leave other players out.
	quakeRadius = 128;
	for (elapsedSeconds = 0; elapsedSeconds < quakeSeconds; elapsedSeconds += refreshSeconds)
	{
		remainingScale = quakeScale * (1 - elapsedSeconds / quakeSeconds);
		earthquake(remainingScale, pieceSeconds, self getEye(), quakeRadius);
		wait refreshSeconds;
	}
}

// The launch pad on the Inter route carries the player through four points.
launcher()
{
	trigger = getEnt("jump", "targetname");
	glow = getEnt("glow", "targetname");
	if (!isDefined(trigger) || !isDefined(glow))
	{
		return;
	}
	level._effect["beacon_glow"] = loadfx("misc/ui_pickup_available");
	glowRepeatSeconds = 3;
	maps\mp\_fx::loopfx("beacon_glow", glow.origin, glowRepeatSeconds, glow.origin + (0, 0, 90));

	waypoints = [];
	for (i = 1; i <= 4; i++)
	{
		point = getEnt("air" + i, "targetname");
		if (!isDefined(point))
		{
			return;
		}
		waypoints[waypoints.size] = point.origin;
	}
	// The original ignored every player for the four seconds of a ride and pause.
	rideCooldownSeconds = 4;
	for (;;)
	{
		trigger waittill("trigger", player);
		if (!maps\mp\_opencj_map_players::canActivate(player)
			|| !(player isTouching(trigger))
			|| maps\mp\_opencj_map_players::isCoolingDown(player))
		{
			continue;
		}
		maps\mp\_opencj_map_players::startCooldown(player, rideCooldownSeconds);
		trigger thread ride(player, waypoints);
	}
}

// Keeps the original legs and timing: every move is given a second, but the second
// and third are replaced after half a second. The mover owns cleanup: deleting it
// releases the player only if a load has not already moved them off it.
ride(player, waypoints)
{
	mover = spawn("script_model", player.origin);
	mover.angles = player.angles;
	player linkTo(mover);
	legSeconds = 1;
	mover moveTo(waypoints[0], legSeconds);
	wait 1;
	mover moveTo(waypoints[1], legSeconds);
	wait 0.5;
	mover moveTo(waypoints[2], legSeconds);
	wait 0.5;
	mover moveTo(waypoints[3], legSeconds);
	mover waittill("movedone");
	// One server frame applies the final linked transform before detaching.
	wait 0.05;
	mover delete();
}

