// Stand-in for stock maps\mp\gametypes\_shellshock, for old map scripts. A barrel
// shakes only the player who blew it up, so nobody can shake other players with it.

barrel_earthQuake()
{
    if (isDefined(self.damageOwner) && isPlayer(self.damageOwner))
    {
        self.damageOwner ocj\map::ocjScreenShake(0.4, 0.5);
    }
}
