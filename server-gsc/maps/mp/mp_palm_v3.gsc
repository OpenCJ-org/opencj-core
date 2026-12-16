/*
	+		                                       __                      _____
	+	   ____ ___   ____          ____   ____ _ / /____ ___       _   __|__  /
	+	  / __ `__ \ / __ \        / __ \ / __ `// // __ `__ \     | | / / /_ <
	+	 / / / / / // /_/ /       / /_/ // /_/ // // / / / / /     | |/ /___/ /
	+	/_/ /_/ /_// .___/______ / .___/ \__,_//_//_/ /_/ /_/______|___//____/
	+	          /_/    /_____//_/                         /_____/
	+
*/

// mp_palm_v3 by Funk, db, Furi and Sycotic. OpenCJ cleanup of the original map scripts:
// - the forced client graphics settings, depth of field and the welcome HUD are removed;
//   decals stay on through ocjDecals, for players whose decal setting is Map;
// - the welcome line 8 seconds after connecting, the creator credit repeated every
//   20 minutes and the map name, version and creator board at spawn are removed;
//   each finish message names the creators instead;
// - finish messages, the end-room thanks and route entry messages reach only that player;
// - teleports and messages use the shared per-player helpers.
#include maps\mp\mp_palm_v3\motion;

main()
{
	ocj\map::ocjShadows(true); // The original forced dynamic shadows on.
	ocj\map::ocjDecals(true);
	// BACKGROUND //
	maps\mp\_load::main();
	maps\mp\mp_palm_v3_fx::main();
	maps\mp\mp_palm_v3\teleporter::main();
	maps\mp\mp_palm_v3\end::main();

	// REQUIRED //
	game["allies"] = "marines";
	game["axis"] = "opfor";
	game["attackers"] = "axis";
	game["defenders"] = "allies";
	game["allies_soldiertype"] = "desert";
	game["axis_soldiertype"] = "desert";

	// LEVEL VARIABLES //
	level.authors[0] = "Funk";
	level.authors[1] = "db";
	level.authors[2] = "Furi";
	level.authors[3] = "Sycotic";

	level.version = "v1.2";

	level.release_date = "2023-11-26";
	level.original_release_date = "2023-11-11";

	level.routes["training"] = "Training";
	level.routes["easy"] = "Easy";
	level.routes["intermediate"] = "Intermediate";
	level.routes["hard"] = "Hard";
	level.routes["advanced"] = "Advanced";
	level.routes["challenge"] = "Challenge";

	// FOG //
	SetExpFog(2000, 20000, 0.325, 0.225, 0.125, 0);

	// VISION //
	VisionSetNaked("mp_palm_v3", 0);

	// COMPASS //
	maps\mp\_compass::setupMiniMap("compass_map_mp_palm_v3");

	// THREADS //
	thread connectListener();
	thread ambientRotate("i", 2, "yaw", -360);
	thread ambientHover("i", 1, "z", 16, 0.5);
	thread ambientRotate("v3", 8, "yaw", -360);
	thread ambientHover("v3", 5, "z", 40, 2);
	ocj\map::ocjMessageZones("credits_trigger", "^7Thanks to everyone who helped in the making of this map!", 1);
	thread hologram("i", "hologram_small");
	thread hologram("v3", "hologram");

	// AMBIENT //

}

connectListener()
{
    while(true) {
        level waittill("connected", player);
		player.finishedRoutes = [];
    }
}

hologram(object, sound) {
	entity = GetEnt(object, "targetname");
	entity PlayLoopSound(sound);
	while(true) {
		wait(RandomFloatRange(0.10, 1.00));
		entity hide();
		entity StopLoopSound();
		wait(RandomFloatRange(0.10, 0.20));
		entity show();
		entity PlayLoopSound(sound);
	}
}
