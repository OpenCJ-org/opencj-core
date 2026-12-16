// Stand-in for stock maps\mp\gametypes\_gameobjects, for old map scripts.

// Compass objectives 0 to 7 stay free for OpenCJ; maps get 8 to 15.
getNextObjID()
{
    firstMapObjective = 8;
    lastObjective = 15;
    if (!isDefined(level.ocjNextMapObjective))
    {
        level.ocjNextMapObjective = firstMapObjective;
    }
    if (level.ocjNextMapObjective > lastObjective)
    {
        return lastObjective;
    }
    objective = level.ocjNextMapObjective;
    level.ocjNextMapObjective++;
    return objective;
}
