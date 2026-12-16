// mp_two (race map, Xfire contact flamingtoaster in the original header). OpenCJ cleanup
// of the original map script:
// - the two-player race mode is removed: it froze a lone entrant until a challenger
//   arrived, teleported players who entered a lane they had not joined, broadcast
//   entries, countdowns, halfway and finish times to everyone, ended both racers'
//   runs by teleporting them to the spawn and cleared the old CJ mod's saves.
//   The courses stay open to everyone, as the mapper's own practice mode left them;
//   OpenCJ times the runs;
// - the per-player practice mode loop and its join messages are removed with it;
// - the "restart" menu response for a hard-coded GUID or a mod rank, which reset
//   both races and teleported and unfroze every player, is removed;
// - the unused bot spawner, the spectator respawn and the bot pick-up tool that
//   moved other players are removed.
main()
{
    maps\mp\_load::main();

    game["allies"] = "marines";
    game["axis"] = "opfor";
    game["attackers"] = "axis";
    game["defenders"] = "allies";
    game["allies_soldiertype"] = "desert";
    game["axis_soldiertype"] = "desert";
}

