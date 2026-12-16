// mp_toxic's inter route: platforms that rise when touched, the rings and the jump pads.
// OpenCJ cleanup of the original script:
// - it no longer runs maps\mp\_load a second time; mp_toxic.gsc runs it before this;
// - a raised platform lowers again after 60 seconds without a player on its trigger, as
//   the mapper intended: the original read the players from level.players, which OpenCJ
//   does not set, so its waiting loop stopped with a script error and the platform stayed up;
// - platforms and jump pads ignore spectators, noclip and anything that is not a player;
// - the jump pads give the same upward pushes without leaving the player with millions
//   of health.
main()
{
    game["allies"] = "marines";
    game["axis"] = "opfor";
    game["attackers"] = "axis";
    game["defenders"] = "allies";
    game["allies_soldiertype"] = "desert";
    game["axis_soldiertype"] = "desert";

    thread inter_bm1();
    thread inter_bm2();
    thread inter_bm3();
    thread inter_bm4();
    thread inter_bm5();

    thread rings();

    thread jumppad("inter_pad", 9, (-90, 0, 0), true);
    thread jumppad("inter_pad2", 8, (-90, 0, 0), true);
}

// Waits until a player who may use the map touches the trigger.
waitForPlayer(trigger)
{
    for (;;)
    {
        trigger waittill("trigger", player);
        if (maps\mp\_opencj_map_players::canActivate(player))
        {
            return;
        }
    }
}

// Returns once no player has touched the platform's trigger for 60 seconds in a row.
waitUntilUntouched(trigger)
{
    idleSeconds = 60;
    idleTime = 0;
    while (idleTime < idleSeconds)
    {
        players = getEntArray("player", "classname");
        for (i = 0; i < players.size; i++)
        {
            while (isDefined(players[i]) && players[i] isTouching(trigger))
            {
                idleTime = 0;
                wait 1;
            }
        }
        idleTime++;
        wait 1;
    }
}

inter_bm1()
{
    trigger = getEnt("inter_bm1_trigger", "targetname");
    plat = getEnt("inter_plat1", "targetname");
    plat moveZ(-384, 5, 1, 2);
    plat waittill("movedone");

    while (true)
    {
        waitForPlayer(trigger);
        plat moveZ(384, 5, 1, 2);
        plat waittill("movedone");
        waitUntilUntouched(trigger);
        plat moveZ(-384, 5, 1, 2);
        plat waittill("movedone");
    }
}

inter_bm2()
{
    trigger = getEnt("inter_bm2_trigger", "targetname");
    plat = getEnt("rotate_plat1", "targetname");
    plat rotateYaw(90, 3, 1, 1);
    plat waittill("rotatedone");

    while (true)
    {
        waitForPlayer(trigger);
        plat rotateYaw(-90, 3, 1, 1);
        plat waittill("rotatedone");
        waitUntilUntouched(trigger);
        plat rotateYaw(90, 3, 1, 1);
        plat waittill("rotatedone");
    }
}

inter_bm3()
{
    trigger = getEnt("inter_bm3_trigger", "targetname");
    plat1 = getEnt("plat1", "targetname");
    plat2 = getEnt("plat2", "targetname");
    bounce = getEnt("inter_bounce", "targetname");
    bounce moveZ(-96, 2, 1, 1);
    bounce waittill("movedone");
    plat1 moveZ(-464, 2, 1, 1);
    plat1 waittill("movedone");
    plat2 moveZ(-464, 2, 1, 1);
    plat2 waittill("movedone");

    while (true)
    {
        waitForPlayer(trigger);
        bounce moveZ(96, 2, 1, 1);
        bounce waittill("movedone");
        plat2 moveZ(464, 2, 1, 1);
        plat2 waittill("movedone");
        plat1 moveZ(464, 2, 1, 1);
        plat1 waittill("movedone");
        waitUntilUntouched(trigger);
        bounce moveZ(-96, 2, 1, 1);
        bounce waittill("movedone");
        plat1 moveZ(-464, 2, 1, 1);
        plat1 waittill("movedone");
        plat2 moveZ(-464, 2, 1, 1);
        plat2 waittill("movedone");
    }
}

inter_bm4()
{
    trigger = getEnt("inter_bm4_trigger", "targetname");
    plat = getEnt("rotate_plat2", "targetname");
    plat rotateYaw(90, 3, 1, 1);
    plat waittill("rotatedone");

    while (true)
    {
        waitForPlayer(trigger);
        plat rotateYaw(-65, 3, 1, 1);
        plat waittill("rotatedone");
        waitUntilUntouched(trigger);
        plat rotateYaw(65, 3, 1, 1);
        plat waittill("rotatedone");
    }
}

inter_bm5()
{
    trigger = getEnt("inter_bm5_trigger", "targetname");
    plat = getEnt("inter_bounce2", "targetname");
    plat moveZ(-96, 3, 1, 2);
    plat waittill("movedone");

    while (true)
    {
        waitForPlayer(trigger);
        plat moveZ(96, 3, 1, 2);
        plat waittill("movedone");
        waitUntilUntouched(trigger);
        plat moveZ(-96, 3, 1, 2);
        plat waittill("movedone");
    }
}

rings()
{
    rings = getEntArray("ring", "targetname");
    for (i = 0; i < rings.size; i++)
    {
        rings[i] thread rotate(i);
    }
}

// Neighbouring rings turn in opposite directions at a random speed. The rotation is
// restarted every half second, as in the original.
rotate(ringIndex)
{
    turnSeconds = randomIntRange(5, 50);
    turnDegrees = 360;
    if (ringIndex % 2 == 0)
    {
        turnDegrees = -360;
    }

    while (true)
    {
        self rotateYaw(turnDegrees, turnSeconds);
        wait 0.5;
    }
}

// Upward damage pushes, as many as the pad's strength. checkGround limits the pad to
// players standing on it.
jumppad(which, strength, vector, checkGround)
{
    trigger = getEnt(which, "targetname");
    if (!isDefined(trigger))
    {
        return;
    }
    while (1)
    {
        trigger waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player))
        {
            wait 0.05;
            continue;
        }
        if (player isOnGround() || !checkGround)
        {
            player maps\mp\_opencj_map::damageBoost(strength, vector);
        }
        wait 0.05;
    }
}

