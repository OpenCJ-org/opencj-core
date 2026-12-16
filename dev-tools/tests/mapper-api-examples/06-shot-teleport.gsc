// Title: Teleport the player who shoots a target
// A teleport started by the map's own logic instead of a touch.
#include ocj\map;

main()
{
    maps\mp\_load::main();
    target = getEnt("shoot_me", "targetname");
    destination = getEnt("shot_destination", "targetname");
    if (isDefined(target) && isDefined(destination))
    {
        target thread teleportShooter(destination);
    }
}

teleportShooter(destination)
{
    for (;;)
    {
        self waittill("damage", damage, attacker);
        if (isPlayer(attacker))
        {
            attacker ocjTeleport(destination);
        }
    }
}
