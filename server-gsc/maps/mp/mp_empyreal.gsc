// mp_empyreal. OpenCJ cleanup of the original map script:
// - teleports and the RPG route hint only reach the player who touches them;
// - the "Bounces made by Coldina. Designed by Enter1337" credit at the start of the
//   extra route now follows each route finish instead.
main()
{
	maps\mp\_load::main();

	game["allies"] = "marines";
	game["axis"] = "opfor";
	game["attackers"] = "allies";
	game["defenders"] = "axis";
	game["allies_soldiertype"] = "desert";
	game["axis_soldiertype"] = "desert";

	setdvar( "r_specularcolorscale", "8" );

	thread teleport();
	thread rpgnorpg();
}

//******************************************************************************
// teleport
//******************************************************************************
teleport()
{
	// The original waited 0.05 seconds after each teleport.
	teleportCooldownSeconds = 0.05;
	credit = "Bounces made by Coldina. Designed by Enter1337";
	triggers = getEntArray("enter", "targetname");
	for (i = 0; i < triggers.size; i++)
	{
		message = undefined;
		if (isFinishTeleport(triggers[i]))
		{
			message = credit;
		}
		triggers[i] thread ocj\map::ocjTeleporter(undefined, ocj\map::ocjTeleportOptions(teleportCooldownSeconds, false, message));
	}
}

// Every route ends in a teleport back to the spawn room.
isFinishTeleport(trigger)
{
	finishTargets = strTok("easyend interend hardend extraend1 extraend2 2055end uniqend", " ");
	for (i = 0; i < finishTargets.size; i++)
	{
		if (isDefined(trigger.target) && trigger.target == finishTargets[i])
		{
			return true;
		}
	}
	return false;
}

//******************************************************************************
// rpgnorpg
//******************************************************************************

rpgnorpg()
{
    ocj\map::ocjMessageZones("rpgnorpg", "Purple and Black = RPG way // Yellow and White = No Rpg way", 5);
}
