// mp_marble_v2. OpenCJ cleanup of the original map script:
// - the teleports use OpenCJ's checked placement at once instead of the map's generic
//   maps\mp\_teleport script, whose delayed teleport could undo a later position load.
// - the anti-halfbeat zones (trig_hb) are removed: OpenCJ detects halfbeat itself.
main()
{
    maps\mp\_load::main();
    // The original waited 0.1 seconds before and after each teleport.
    teleportCooldownSeconds = 0.1;
    ocj\map::ocjTeleporters("enter", ocj\map::ocjTeleportOptions(teleportCooldownSeconds, false, undefined));
    game["allies"] = "marines";
    game["axis"] = "opfor";
    game["attackers"] = "axis";
    game["defenders"] = "allies";
    game["allies_soldiertype"] = "desert";
    game["axis_soldiertype"] = "desert";
}
