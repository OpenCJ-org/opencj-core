// mp_il_jump. OpenCJ cleanup of the original map script:
// - teleports place the player at once while they still touch the trigger, instead of
//   0.3 seconds later wherever the player is by then, and no longer hold the trigger
//   for everyone; each player waits 0.3 seconds before using a teleport again;
// - finish messages still go only to the finishing player, now only while playing.
main()
{
    maps\mp\_load::main();

    teleportCooldownSeconds = 0.3;
    ocj\map::ocjTeleporters("teleport", ocj\map::ocjTeleportOptions(teleportCooldownSeconds, false, undefined));
    thread finish();
}

// The map checks the finish areas itself every frame. finish1 is the hardest way and
// finish5 the easiest; a player is told again only after finishing a harder way.
finish()
{
    triggers = [];
    finishCount = 5;
    for (i = 1; i <= finishCount; i++)
    {
        triggers[i] = getEnt("finish" + i, "targetname");
        if (!isDefined(triggers[i]))
        {
            logPrint("Ridgepig > Could not find {finish" + i + "}");
            break;
        }
    }

    for (;;)
    {
        players = getEntArray("player", "classname");
        for (j = 0; j < players.size; j++)
        {
            if (!ocj\map::ocjCanActivate(players[j]))
            {
                continue;
            }
            for (way = 1; way <= finishCount; way++)
            {
                if (isDefined(triggers[way]) && players[j] isTouching(triggers[way]))
                {
                    if (!isDefined(players[j].finished))
                    {
                        players[j].finished = 999;
                    }
                    if (players[j].finished > way)
                    {
                        players[j] finishWay(way);
                    }
                    break;
                }
            }
        }
        wait 0.05;
    }
}

finishWay(way)
{
    self.finished = way;

    wayName = "";
    if (way == 1)
    {
        wayName = "^1Noobaim Advanced^7";
    }
    else if (way == 2)
    {
        wayName = "^1Vanille Advanced^7";
    }
    else if (way == 3)
    {
        wayName = "^5Test Way";
    }
    else if (way == 4)
    {
        wayName = "^3Intermediate^7";
    }
    else if (way == 5)
    {
        wayName = "^2Easy^7";
    }

    self iPrintLnBold("Congratulations, " + self.name + "! You have finished " + wayName + "!");
}
