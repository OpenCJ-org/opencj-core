main()
{
    level.mapChecks = 0;
    level.mapFailures = 0;
    wait 1;
    player = addTestClient();
    wait 0.3;
    check(isDefined(player), "isolated client connected");
    if (!isDefined(player))
    {
        finish();
        return;
    }
    player botStop();
    player.sessionTeam = "allies";
    player.sessionState = "playing";
    player.pers["team"] = "allies";
    player spawn((0, 0, 5000), (0, 90, 0));
    player.maxhealth = 100;
    player.health = 100;
    checkInvalidActors();
    player checkTeleports();
    player checkBoostImpulses();
    player checkInstalledTeleporter();
    player checkFinishes();
    if (getDvar("mapname") == "mp_race")
    {
        player checkRaceKeys();
    }
    if (getDvar("mapname") == "mp_glados")
    {
        player checkRideCleanup();
    }
    if (getDvar("mapname") == "mp_christmas")
    {
        checkChristmasJumpHeight();
    }
    // Allow delayed FX and map-owned mover threads to execute before checking logs.
    wait 2;
    finish();
}

// Exercise installed handlers, not mock copies of the map scripts.
checkInvalidActors()
{
    actor = spawn("script_origin", (0, 0, 5000));
    classes = strTok("trigger_multiple trigger_use trigger_use_touch trigger_once", " ");
    notifications = 0;
    for (i = 0; i < classes.size; i++)
    {
        triggers = getEntArray(classes[i], "classname");
        for (j = 0; j < triggers.size; j++)
        {
            triggers[j] notify("trigger", actor);
            notifications++;
        }
    }
    wait 0.2;
    check(notifications > 0, "installed map trigger handlers rejected non-player actors");
    actor delete();
}

// Contact, missing target, velocity reset, angle preservation and stale notifications.
checkTeleports()
{
    start = (0, 0, 5000);
    destination = spawn("script_origin", start + (1000, 0, 0));
    destination.angles = (0, 180, 0);
    trigger = spawn("trigger_radius", start, 0, 100, 100);
    self setOriginAndAngles(start, (0, 45, 0));
    self setVelocity((300, 200, 100));
    check(self isTouching(trigger), "test player touches teleport trigger");
    moved = trigger maps\mp\_opencj_map::teleportPlayer(self, destination, false);
    check(moved && distance(self.origin, destination.origin) < 1,
          "touching player reaches original destination");
    check(length(self getVelocity()) < 0.01, "teleport clears carried velocity");
    check(abs((self getPlayerAngles())[1] - 180) < 0.1, "destination yaw applied");
    self setOriginAndAngles(start, (0, 45, 0));
    moved = trigger maps\mp\_opencj_map::teleportPlayer(self, destination, true);
    check(moved && abs((self getPlayerAngles())[1] - 45) < 0.1,
          "Race-style teleport preserves view yaw");
    laterPosition = start + (2000, 0, 0);
    self setOriginAndAngles(laterPosition, (0, 90, 0));
    moved = trigger maps\mp\_opencj_map::teleportPlayer(self, destination, false);
    check(!moved && distance(self.origin, laterPosition) < 1,
          "departed player cannot be teleported by stale contact");
    self setOriginAndAngles(start, (0, 90, 0));
    moved = trigger maps\mp\_opencj_map::teleportPlayer(self, undefined, false);
    check(!moved && distance(self.origin, start) < 1, "missing target safely rejected");
    trigger thread maps\mp\_opencj_map::transporter(0.1, false, undefined, destination);
    wait 0.05;
    trigger notify("trigger", self);
    wait 0.05;
    self setOriginAndAngles(laterPosition, (0, 90, 0));
    wait 0.2;
    check(distance(self.origin, laterPosition) < 30,
          "later position load survives teleport cooldown");
    trigger delete();
    destination delete();
}

// Compare native damage impulses against the shipped loop, not a copied formula.
checkBoostImpulses()
{
    strengths = [];
    strengths[0] = 6;
    strengths[1] = 13;
    for (trial = 0; trial < strengths.size; trial++)
    {
        pulses = strengths[trial];
        self setOriginAndAngles((0, 0, 5000), (0, 0, 0));
        self.health = 1000000;
        self.maxhealth = 1000000;
        for (i = 0; i < pulses; i++)
        {
            self.health += 1000000;
            self.maxhealth += 1000000;
            self finishPlayerDamage(self, self, 160, 0, "MOD_UNKNOWN", "bounce",
                                    self.origin, anglesToForward((-90, 0, 0)), "none", 0);
        }
        originalVelocity = self getVelocity();
        self setOriginAndAngles((0, 0, 5000), (0, 0, 0));
        self.health = 73;
        self.maxhealth = 100;
        self maps\mp\_opencj_map::damageBoost(pulses, (-90, 0, 0));
        check(distance(originalVelocity, self getVelocity()) < 0.01,
              "original boost impulse preserved for " + pulses + " pulses");
        check(self.health == 73 && self.maxhealth == 100,
              "boost does not leave a health reward");
    }
}

checkRaceKeys()
{
    self.keys = undefined;
    check(self maps\mp\mp_race::countkeys() == 0, "uninitialized key slots count as zero");
    for (i = 1; i <= 5; i++)
    {
        trigger = getEnt("key" + i, "targetname");
        check(isDefined(trigger), "original secret key exists");
        if (!isDefined(trigger))
        {
            continue;
        }
        trigger notify("trigger", self);
        wait 0.05;
        check(self maps\mp\mp_race::countkeys() == i, "collecting a key advances secret gate");
        trigger notify("trigger", self);
        wait 0.05;
        check(self maps\mp\mp_race::countkeys() == i, "repeated key does not advance gate");
    }
    secret = getEnt("secret", "targetname");
    secret notify("trigger", self);
    wait 0.05;
    check(!isDefined(secret), "five-key secret completes and deletes its one-shot trigger");
}

// A position load must not let the old ride detach a newer linked object.
checkRideCleanup()
{
    trigger = spawn("trigger_radius", (0, 0, 5000), 0, 100, 100);
    waypoints = [];
    for (i = 0; i < 4; i++)
    {
        waypoints[i] = (100 * (i + 1), 0, 5000);
    }
    self setOriginAndAngles((0, 0, 5000), (0, 0, 0));
    beforeCount = getEntArray("script_model", "classname").size;
    trigger thread maps\mp\mp_glados_advanced::ride(self, waypoints);
    wait 0.1;
    check(getEntArray("script_model", "classname").size == beforeCount + 1,
          "ride owns one temporary mover");
    self setOriginAndAngles((1000, 0, 5000), (0, 0, 0));
    newerMover = spawn("script_model", self.origin);
    self linkTo(newerMover);
    wait 4.2;
    check(getEntArray("script_model", "classname").size == beforeCount + 1,
          "old ride mover deleted after final leg");
    newerMover moveTo((1100, 0, 5000), 0.1);
    wait 0.2;
    check(distance(self.origin, (1100, 0, 5000)) < 2,
          "old ride cannot unlink player from newer mover");
    newerMover delete();
    self setOriginAndAngles((0, 0, 5000), (0, 0, 0));
    trigger thread maps\mp\mp_glados_advanced::ride(self, waypoints);
    wait 4.15;
    check(distance(self.origin, waypoints[3]) < 16,
          "completed ride reaches final waypoint before detaching");
    check(getEntArray("script_model", "classname").size == beforeCount,
          "completed ride leaves no temporary mover");
    trigger delete();
}

check(passed, message)
{
    level.mapChecks++;
    if (!passed)
    {
        level.mapFailures++;
    }
    printf("MAP CLEANUP " + passed + ": " + message + "\n");
}

finish()
{
    printf("MAP CLEANUP COMPLETE failures=" + level.mapFailures +
           " checks=" + level.mapChecks + "\n");
}

// Verify a real map trigger resolves its shipped destination through the installed adapter.
checkInstalledTeleporter()
{
    mapName = getDvar("mapname");
    targetName = "enter";
    if (mapName == "mp_qube_v3" || mapName == "mp_palm_v3")
    {
        targetName = "entrance";
    }
    if (mapName == "mp_glados" || mapName == "mp_phoenix" || mapName == "mp_sunset_v2")
    {
        targetName = "teleport";
    }
    if (mapName == "mp_rift")
    {
        targetName = "easy_tp";
    }
    triggers = getEntArray(targetName, "targetname");
    check(triggers.size > 0, "original map teleport exists");
    if (triggers.size == 0)
    {
        return;
    }
    trigger = triggers[0];
    if (mapName == "mp_rift")
    {
        destination = getEnt("easy_origin", "targetname");
    }
    else if (mapName == "mp_palm_v3")
    {
        destination = getEnt(trigger.script_noteworthy + "_start", "targetname");
    }
    else
    {
        destination = getEnt(trigger.target, "targetname");
    }
    check(isDefined(destination), "original map teleport destination exists");
    if (!isDefined(destination))
    {
        return;
    }
    origin = getBrushModelCenter(trigger);
    self setOriginAndAngles(origin, (0, 45, 0));
    check(self isTouching(trigger), "test player touches original brush trigger");
    trigger notify("trigger", self);
    wait 0.05;
    check(distance(self.origin, destination.origin) < 32,
          "installed map handler places player at shipped destination");
    self setOriginAndAngles((0, 0, 5000), (0, 90, 0));
}

checkFinishes()
{
    mapName = getDvar("mapname");
    if (mapName == "mp_lucid")
    {
        trigger = getEnt("easycong", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(self.finished_easy) && self.finished_easy, "Lucid finish flag retained");
    }
    if (mapName == "mp_sunset_v2")
    {
        trigger = getEnt("ez_end", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(self.sunFinishedEasy) && self.sunFinishedEasy, "Sunset finish flag retained");
    }
    if (mapName == "mp_phoenix")
    {
        trigger = getEnt("endeasy", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(self.trigs["finish_easy"]) && self.trigs["finish_easy"],
              "Phoenix finish flag retained");
        check(isDefined(getEnt("bullseye", "targetname")),
              "non-player cannot unlock Phoenix secret pad");
    }
    if (mapName == "mp_palm_v3")
    {
        triggers = getEntArray("end", "targetname");
        for (i = 0; i < triggers.size; i++)
        {
            trigger = triggers[i];
            trigger notify("trigger", self);
            wait 0.05;
            check(isDefined(self.finishedRoutes[trigger.script_noteworthy]),
                  "Palm route finish retained: " + trigger.script_noteworthy);
        }
    }
    if (mapName == "mp_christmas")
    {
        trigger = getEnt("part1", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(self.christmasFinished) && isDefined(self.christmasFinished["part1"]),
              "Christmas finish announced once per player");
    }
    if (mapName == "mp_aphex")
    {
        trigger = getEnt("easy_finish", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(self.aphexFinished) && isDefined(self.aphexFinished["easy_finish"]),
              "Aphex finish announced once per player");
    }
    if (mapName == "mp_glados")
    {
        start = getEnt("easyStartTrigger", "targetname");
        finishTrigger = getEnt("easyFinishTrigger", "targetname");
        start notify("trigger", self);
        wait 0.05;
        check(isDefined(self.FinishedWay[0]) && !self.FinishedWay[0], "GLaDOS route timer starts");
        finishTrigger notify("trigger", self);
        wait 0.05;
        check(isDefined(self.FinishedWay[0]) && self.FinishedWay[0], "GLaDOS route timer finishes");
    }
}

// The original script raised the server-wide jump_height to the old school 64.
checkChristmasJumpHeight()
{
    stockJumpHeight = 39;
    check(getCvarInt("jump_height") == stockJumpHeight,
          "Christmas leaves the server jump height at " + stockJumpHeight);
}
