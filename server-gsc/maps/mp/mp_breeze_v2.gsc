// mp_breeze_v2. OpenCJ cleanup of the original map script:
// - teleports use the shared helper, which moves only a player touching the trigger,
//   clears the speed they carried and gives each player their own short cooldown
//   instead of making every player wait.
main()
{
    maps\mp\_load::main();

    game["allies"] = "marines";
    game["axis"] = "opfor";
    game["attackers"] = "allies";
    game["defenders"] = "axis";
    game["allies_soldiertype"] = "desert";
    game["axis_soldiertype"] = "desert";

    setdvar("r_specularcolorscale", "8");

    // The original waited one server frame after each teleport.
    teleportCooldownSeconds = 0.05;
    maps\mp\_opencj_map_players::teleports("enter", teleportCooldownSeconds, false);
}
