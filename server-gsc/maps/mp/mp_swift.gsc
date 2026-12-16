// mp_swift. OpenCJ cleanup of the original map script:
// - the server-wide g_speed and the deathrun mod's dr_jumpers_speed settings are
//   removed; OpenCJ owns movement speed;
// - teleports only move the player who touches them, with a one-second cooldown for
//   that player instead of blocking every player for a second;
// - the mapper's commented-out experiments are not carried over.
main()
{
	maps\mp\_load::main();

	game["allies"] = "marines";
	game["axis"] = "opfor";
	game["attackers"] = "axis";
	game["defenders"] = "allies";
	game["allies_soldiertype"] = "desert";
	game["axis_soldiertype"] = "desert";

	setdvar( "r_specularcolorscale", "1" );

	setdvar("r_glowbloomintensity0",".1");
	setdvar("r_glowbloomintensity1",".1");
	setdvar("r_glowskybleedintensity0",".1");

	hideBrushes();

	teleport("easy_stp", "easy_stp_o");
	teleport("easy_s2", "easy_s2_o");
	teleport("ttp_inter_start", "otp_inter1");
	teleport("ttp_inter_stage2", "otp_inter2");
	teleport("ending_t_i", "ending_o");
	teleport("interplus_stp", "interplus_so");
	teleport("s2_t_iplus", "s2_o_iplus");
	teleport("ending_t_iplus", "ending_o");
	teleport("trig_hard_tp", "origin_hard_tp");
	teleport("trig_s2_h", "orig_s2_h");
	teleport("virgin_tp", "virgin_o");
/*
easy bounce count = 0 , goal 65
inter bounce count = 0 , goal 55
inter+ bounce count = 0 , goal 55
//
hard bounce count = 20 , goal 40-50

daily-5 [1.= 6/50] [2.= ] [3.= ] [4.= ] [5.= ] [6.= ] [7.= ] [8.= ] [9.= ] [10.= ] yeye sure its been 20days and i made 20 only lmao
//
*/
}

// The original hides these brushes at map start: three hard-route blocks, which are
// also made passable, and the pieces of two animations it had commented out.
hideBrushes()
{
	for (i = 1; i <= 3; i++)
	{
		hideBrush("hard_no" + i, true);
	}
	for (i = 1; i <= 16; i++)
	{
		hideBrush("h_stage2_r" + i, false);
	}
	for (i = 1; i <= 10; i++)
	{
		hideBrush("rbw" + i + "_a", false);
	}
}

hideBrush(targetName, makePassable)
{
	brush = getEnt(targetName, "targetname");
	if (!isDefined(brush))
	{
		return;
	}
	brush hide();
	if (makePassable)
	{
		brush notsolid();
	}
}

teleport(triggerName, destinationName)
{
	trigger = getEnt(triggerName, "targetname");
	destination = getEnt(destinationName, "targetname");
	if (!isDefined(trigger) || !isDefined(destination))
	{
		return;
	}
	// The original ignored every player for a second after each teleport.
	cooldownSeconds = 1;
	trigger thread ocj\map::ocjTeleporter(destination, ocj\map::ocjTeleportOptions(cooldownSeconds, false, undefined));
}
