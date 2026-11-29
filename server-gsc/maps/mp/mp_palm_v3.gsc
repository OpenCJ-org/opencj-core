/*
	+		                                       __                      _____
	+	   ____ ___   ____          ____   ____ _ / /____ ___       _   __|__  /
	+	  / __ `__ \ / __ \        / __ \ / __ `// // __ `__ \     | | / / /_ <
	+	 / / / / / // /_/ /       / /_/ // /_/ // // / / / / /     | |/ /___/ /
	+	/_/ /_/ /_// .___/______ / .___/ \__,_//_//_/ /_/ /_/______|___//____/
	+	          /_/    /_____//_/                         /_____/
	+
*/

#include maps\mp\mp_palm_v3\motion;

main()
{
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
	maps\mp\_opencj_map_players::messageTriggers("credits_trigger", "^7Thanks to everyone who helped in the making of this map!", 1);
	maps\mp\_opencj_map_players::messageTriggers("info", "^2mp_palm_v3\n^7" + level.version + "\nReleased on " + level.release_date + "\nOriginally released on " + level.original_release_date + "\nCreated by ^2" + level.authors[0] + "^7, ^2" + level.authors[1] + "^7, ^2" + level.authors[2] + "^7 & ^2" + level.authors[3], 1);
	thread hologram("i", "hologram_small");
	thread hologram("v3", "hologram");

	// AMBIENT //

}

connectListener()
{
    while(true) {
        level waittill("connected", player);
		player.finishedRoutes = [];

        player thread onPlayerSpawned();
    }
}

onPlayerSpawned()
{
    self endon("disconnect");
    wait 8;
    self iPrintLn("^7Welcome to ^2mp_palm_v3^7! Created by ^2Funk, db, Furi & Sycotic^7.");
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
