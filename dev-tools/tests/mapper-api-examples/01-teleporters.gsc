// Title: Teleporters with the map's own targetnames
// Every trigger named teleport1 sends the player to the script_origin its target names,
// with the default options: the destination's view, speed cleared, a short cooldown.
#include ocj\map;

main()
{
    maps\mp\_load::main();
    ocjTeleporters("teleport1");
}
