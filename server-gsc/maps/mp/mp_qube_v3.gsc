main()
{
	// The original forced decals on and dynamic shadows off; OpenCJ keeps both for
	// players whose settings are Map. Its other forced graphics settings are removed.
	ocj\map::ocjDecals(true);
	ocj\map::ocjShadows(false);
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
