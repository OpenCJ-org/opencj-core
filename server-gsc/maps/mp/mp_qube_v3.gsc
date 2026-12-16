main()
{
	// The original forced decals on; OpenCJ keeps them on for players whose decal
	// setting is Map. Its other forced graphics settings are removed.
	ocj\map::ocjDecals(true);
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

	ocj\map::ocjTeleporters("entrance", ocj\map::ocjTeleportOptions(0.1, false, "^0The Div Route"));
}
