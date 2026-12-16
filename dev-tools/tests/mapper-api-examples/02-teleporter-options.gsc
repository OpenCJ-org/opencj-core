// Title: A teleporter that keeps the view and only takes slow, standing players
// Only players standing on the ground and slower than 286 units per second are
// teleported; they keep looking where they looked.
#include ocj\map;

main()
{
    maps\mp\_load::main();
    options = ocjTeleportOptions();
    options.keepAngles = true;
    options.requireGround = true;
    options.requireStand = true;
    options.maxGroundSpeed = 286;
    options.message = "Route 2";
    ocjTeleporters("route2_start", options);
}
