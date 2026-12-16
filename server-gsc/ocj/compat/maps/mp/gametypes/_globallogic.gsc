// Stand-in for stock maps\mp\gametypes\_globallogic, for old map scripts.

// Old maps called the game mode's damage handler to launch players (with a raised
// g_knockback) or to hurt them.
callback_playerDamage(inflictor, attacker, damage, flags, meansOfDeath, weapon, point, direction, hitLocation, offsetTime)
{
    self finishPlayerDamage(inflictor, attacker, damage, flags, meansOfDeath, weapon, point, direction, hitLocation, offsetTime);
}

finishPlayerDamageWrapper(inflictor, attacker, damage, flags, meansOfDeath, weapon, point, direction, hitLocation, offsetTime)
{
    self finishPlayerDamage(inflictor, attacker, damage, flags, meansOfDeath, weapon, point, direction, hitLocation, offsetTime);
}

// Milliseconds since the map started; old maps time their own routes with it.
getTimePassed()
{
    return getTime();
}
