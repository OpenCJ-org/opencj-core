// mp_cyber. OpenCJ cleanup of the original map script:
// - teleports use the shared OpenCJ teleport instead of the map's bundled
//   maps\mp\_teleport, which moved the player 0.1 seconds after the touch even if
//   they had left the trigger, and ignored every other player meanwhile.
main()
{
	maps\mp\_load::main();

	game["allies"] = "marines";
	game["axis"] = "german";
	game["attackers"] = "axis";
	game["defenders"] = "allies";
	game["allies_soldiertype"] = "german";
	game["axis_soldiertype"] = "german";

	// The original waited another 0.1 seconds after each teleport.
	teleportCooldownSeconds = 0.1;
	ocj\map::ocjTeleporters("teleport", ocj\map::ocjTeleportOptions(teleportCooldownSeconds, false, undefined));
}
