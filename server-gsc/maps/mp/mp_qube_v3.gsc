main()
{
	// BACKGROUND //
	maps\mp\_load::main();

	// REQUIRED //
	game["allies"] = "marines";
	game["axis"] = "opfor";
	game["attackers"] = "axis";
	game["defenders"] = "allies";
	game["allies_soldiertype"] = "desert";
	game["axis_soldiertype"] = "desert";

	// FOG //

	// VISION //
	VisionSetNaked("mp_qube_v3", 0);

	// THREADS //

	maps\mp\_opencj_map_players::teleports("entrance", 0.1, false, "^0The Div Route");
}
