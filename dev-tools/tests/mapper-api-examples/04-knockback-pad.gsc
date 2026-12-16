// Title: A bounce pad
// Each player who touches the pad is pushed up and forward.
#include ocj\map;

main()
{
    maps\mp\_load::main();
    pads = getEntArray("bounce_pad", "targetname");
    for (i = 0; i < pads.size; i++)
    {
        pads[i] thread bouncePad();
    }
}

bouncePad()
{
    for (;;)
    {
        self waittill("trigger", player);
        if (!ocjCanActivate(player) || self ocjIsCoolingDown(player))
        {
            continue;
        }
        self ocjStartCooldown(player, 0.5);
        player ocjKnockback((0.3, 0, 1), 900);
    }
}
