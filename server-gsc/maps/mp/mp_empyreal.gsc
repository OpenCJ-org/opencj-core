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
	thread bounces();
}

//******************************************************************************
// teleport
//******************************************************************************
teleport()
{
    maps\mp\_opencj_map_players::teleports("enter", 0.05, false);
}

//******************************************************************************
// rpgnorpg
//******************************************************************************

rpgnorpg()
{
    maps\mp\_opencj_map_players::messageTriggers("rpgnorpg", "Purple and Black = RPG way // Yellow and White = No Rpg way", 5);
}

//******************************************************************************
// bounces
//******************************************************************************

bounces()
{
    maps\mp\_opencj_map_players::messageTriggers("bounces", "Bounces made by Coldina. Designed by Enter1337", 5);
}
