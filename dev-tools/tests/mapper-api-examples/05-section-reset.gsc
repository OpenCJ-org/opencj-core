// Title: A door that closes again when the player loads
// The secret door opens for the player who found the switch, and closes again for
// them when they load a position, respawn or restart their run.
#include ocj\map;

main()
{
    maps\mp\_load::main();
    switchTrigger = getEnt("secret_switch", "targetname");
    if (isDefined(switchTrigger))
    {
        switchTrigger thread secretSwitch();
    }
}

secretSwitch()
{
    for (;;)
    {
        self waittill("trigger", player);
        if (!ocjCanActivate(player) || isDefined(player.foundSecret))
        {
            continue;
        }
        player.foundSecret = true;
        player iPrintLnBold("You found the secret!");
        player ocjOnPositionLoad(::forgetSecret);
    }
}

forgetSecret()
{
    self.foundSecret = undefined;
    self ocjOnPositionLoad(undefined);
}
