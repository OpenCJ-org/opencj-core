// Title: A scare for one player
// The player who opens the crypt sees the screen shake and fade to black, nobody else.
#include ocj\map;

main()
{
    maps\mp\_load::main();
    crypt = getEnt("crypt_door", "targetname");
    if (isDefined(crypt))
    {
        crypt thread scare();
    }
}

scare()
{
    for (;;)
    {
        self waittill("trigger", player);
        if (!ocjCanActivate(player) || self ocjIsCoolingDown(player))
        {
            continue;
        }
        self ocjStartCooldown(player, 10);
        player ocjScreenShake(0.4, 1);
        player thread ocjFade(2);
    }
}
