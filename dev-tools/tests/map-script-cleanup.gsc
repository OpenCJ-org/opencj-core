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
    player checkMapMechanics(getDvar("mapname"));
    // Allow delayed FX and map-owned mover threads to execute before checking logs.
    wait 2;
    finish();
}

// The checks of mechanics that only one map has.
checkMapMechanics(mapName)
{
    switch (mapName)
    {
        case "mp_christmas":
            checkChristmasJumpHeight();
            break;
        case "mp_glados":
            self checkRideCleanup();
            self checkBeachLetters();
            break;
        case "mp_legacy":
            self checkLegacyRide();
            break;
        case "mp_qube":
            self checkQubeSetTeleport();
            self checkQubeBoost();
            break;
        case "mp_race":
            self checkRaceKeys();
            break;
        case "mp_toxic":
            self checkToxicShortcuts();
            self checkToxicPlatform();
            break;
        case "mp_unbelievable":
            self checkShotTeleport();
            self checkLauncherCleanup();
            break;
        case "mp_void_v2":
            self checkVoidRouteStart();
            break;
    }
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

// The six GLaDOS letters open the Beach entrance; before that it does nothing.
checkBeachLetters()
{
    entrance = getEnt("glados_secret_trig", "targetname");
    destination = getEnt("glados_secret", "targetname");
    check(isDefined(entrance) && isDefined(destination), "original Beach entrance exists");
    if (!isDefined(entrance) || !isDefined(destination))
    {
        return;
    }
    origin = getBrushModelCenter(entrance);
    self setOriginAndAngles(origin, (0, 0, 0));
    entrance notify("trigger", self);
    wait 0.05;
    // The player may drop a little inside the trigger; the Beach is far away.
    check(distance(self.origin, destination.origin) > 1000, "closed Beach entrance does not teleport");
    // Leave the entrance, or the engine's own touch would use it as soon as it opens.
    self setOriginAndAngles((0, 0, 5000), (0, 90, 0));
    letterCount = 6;
    for (i = 0; i < letterCount; i++)
    {
        letter = getEnt("letter_" + i, "targetname");
        check(isDefined(letter), "original letter exists: " + i);
        if (isDefined(letter))
        {
            letter notify("trigger", self);
        }
        wait 0.05;
    }
    // The floor takes three seconds to open.
    wait 3.2;
    check(level.secretMovementDone, "six letters open the Beach");
    self setOriginAndAngles(origin, (0, 0, 0));
    entrance notify("trigger", self);
    wait 0.05;
    check(distance(self.origin, destination.origin) < 32, "open Beach entrance teleports to the Beach");
    self setOriginAndAngles((0, 0, 5000), (0, 90, 0));
}

// The catapult's mover belongs to its ride: a load during the ride keeps the newer link,
// and a finished ride leaves the player at the last air point with no mover behind.
checkLegacyRide()
{
    trigger = spawn("trigger_radius", (0, 0, 5000), 0, 100, 100);
    waypoints = [];
    for (i = 0; i < 4; i++)
    {
        waypoints[i] = (100 * (i + 1), 0, 5000);
    }
    // Legs start at 0, 1, 1.5 and 2 seconds and each takes one second.
    rideSeconds = 3.05;
    self setOriginAndAngles((0, 0, 5000), (0, 0, 0));
    beforeCount = getEntArray("script_model", "classname").size;
    trigger thread maps\mp\mp_legacy::ride(self, waypoints);
    wait 0.1;
    check(getEntArray("script_model", "classname").size == beforeCount + 1,
          "Legacy catapult owns one temporary mover");
    self setOriginAndAngles((1000, 0, 5000), (0, 0, 0));
    newerMover = spawn("script_model", self.origin);
    self linkTo(newerMover);
    wait rideSeconds;
    check(getEntArray("script_model", "classname").size == beforeCount + 1,
          "old Legacy catapult mover deleted after its last leg");
    newerMover moveTo((1100, 0, 5000), 0.1);
    wait 0.2;
    check(distance(self.origin, (1100, 0, 5000)) < 2,
          "old Legacy catapult cannot unlink player from newer mover");
    newerMover delete();
    self setOriginAndAngles((0, 0, 5000), (0, 0, 0));
    trigger thread maps\mp\mp_legacy::ride(self, waypoints);
    wait rideSeconds + 0.1;
    check(distance(self.origin, waypoints[3]) < 16,
          "completed Legacy catapult ride reaches the last air point");
    check(getEntArray("script_model", "classname").size == beforeCount,
          "completed Legacy catapult ride leaves no temporary mover");
    trigger delete();
}

// A position load must not let the old launcher ride detach a newer linked object,
// and a finished ride must reach its last point and delete its mover.
checkLauncherCleanup()
{
    waypoints = [];
    for (i = 0; i < 4; i++)
    {
        waypoints[i] = (100 * (i + 1), 0, 5000);
    }
    rideSeconds = 3.2;
    self setOriginAndAngles((0, 0, 5000), (0, 0, 0));
    beforeCount = getEntArray("script_model", "classname").size;
    level thread maps\mp\mp_unbelievable::ride(self, waypoints);
    wait 0.1;
    check(getEntArray("script_model", "classname").size == beforeCount + 1,
          "launcher ride owns one temporary mover");
    self setOriginAndAngles((1000, 0, 5000), (0, 0, 0));
    newerMover = spawn("script_model", self.origin);
    self linkTo(newerMover);
    wait rideSeconds;
    check(getEntArray("script_model", "classname").size == beforeCount + 1,
          "old launcher mover deleted after its last leg");
    newerMover moveTo((1100, 0, 5000), 0.1);
    wait 0.2;
    check(distance(self.origin, (1100, 0, 5000)) < 2,
          "old launcher ride cannot unlink player from newer mover");
    newerMover delete();
    self setOriginAndAngles((0, 0, 5000), (0, 0, 0));
    level thread maps\mp\mp_unbelievable::ride(self, waypoints);
    wait rideSeconds;
    check(distance(self.origin, waypoints[3]) < 16,
          "completed launcher ride reaches its last point before detaching");
    check(getEntArray("script_model", "classname").size == beforeCount,
          "completed launcher ride leaves no temporary mover");
    self setOriginAndAngles((0, 0, 5000), (0, 90, 0));
}

// Shooting an Unbelievable target teleports the shooter, who is not touching it.
checkShotTeleport()
{
    trigger = getEnt("quakesnipe1", "targetname");
    destination = getEnt("quakesnipe2", "targetname");
    check(isDefined(trigger) && isDefined(destination), "original shot teleport exists");
    if (!isDefined(trigger) || !isDefined(destination))
    {
        return;
    }
    self setOriginAndAngles((0, 0, 5000), (0, 45, 0));
    check(!(self isTouching(trigger)), "shooter stands away from the target");
    trigger notify("trigger", self);
    wait 0.2;
    check(distance(self.origin, destination.origin) < 1, "shot teleport moves the shooter");
    check(abs((self getPlayerAngles())[1] - 45) < 0.1, "shot teleport keeps the view yaw");
    self setOriginAndAngles((0, 0, 5000), (0, 90, 0));
}

// Qube's long jump sets move a touching player to the next set at once and keep the
// player's view, as the original setOrigin did.
checkQubeSetTeleport()
{
    trigger = getEnt("1set", "targetname");
    destination = getEnt("1settp", "targetname");
    check(isDefined(trigger) && isDefined(destination), "Qube long jump set and its next start exist");
    if (!isDefined(trigger) || !isDefined(destination))
    {
        return;
    }
    self setOriginAndAngles(getBrushModelCenter(trigger), (0, 45, 0));
    trigger notify("trigger", self);
    wait 0.05;
    check(distance(self.origin, destination.origin) < 32, "Qube long jump set moves the touching player");
    check(abs((self getPlayerAngles())[1] - 45) < 0.1, "Qube long jump set keeps the player's view");
    self setOriginAndAngles((0, 0, 5000), (0, 90, 0));
}

// The Void route teleporters keep their original condition: only a player standing on
// the ground starts a route. The second part uses the engine's own trigger contact.
checkVoidRouteStart()
{
    trigger = getEnt("ezstarttele", "targetname");
    destination = getEnt("ezstartorigin", "targetname");
    check(isDefined(trigger) && isDefined(destination), "Void Easy start teleport exists");
    if (!isDefined(trigger) || !isDefined(destination))
    {
        return;
    }
    center = getBrushModelCenter(trigger);
    self setOriginAndAngles(center, (0, 0, 0));
    trigger notify("trigger", self);
    wait 0.05;
    check(distance(self.origin, destination.origin) > 100,
          "Void route start ignores an airborne player");
    floor = bulletTrace(center, center - (0, 0, 1000), false, self);
    self setOriginAndAngles(floor["position"] + (0, 0, 1), (0, 0, 0));
    wait 0.5;
    check(distance(self.origin, destination.origin) < 32,
          "standing player starts the Void Easy way by touching its trigger");
    self setOriginAndAngles((0, 0, 5000), (0, 90, 0));
}

// The hard route's shortcut returns a player who started that section and touches its
// shortcut. A notification for a player elsewhere leaves them where they are. Each section
// keeps its own state, and a position load forgets it.
checkToxicShortcuts()
{
    start = getEnt("antirig_hard1_start", "targetname");
    shortcut = getEnt("antirig_hard1_rig", "targetname");
    otherStart = getEnt("antirig_hard2_start", "targetname");
    otherShortcut = getEnt("antirig_hard2_rig", "targetname");
    check(isDefined(start) && isDefined(shortcut) && isDefined(otherStart) && isDefined(otherShortcut),
          "Toxic shortcut triggers exist");
    if (!isDefined(start) || !isDefined(shortcut) || !isDefined(otherStart) || !isDefined(otherShortcut))
    {
        return;
    }
    position = (0, 0, 5000);
    self setOriginAndAngles(position, (0, 45, 0));
    start notify("trigger", self);
    shortcut notify("trigger", self);
    wait 0.2;
    check(distance(self.origin, position) < 32, "Toxic shortcut return needs contact with the shortcut");
    // Points inside each shortcut, measured on the map.
    standOffset = (-128, 768, 0);
    otherStandOffset = (-64, 0, -64);
    self checkToxicShortcutTouch(shortcut, standOffset, start, true,
                                 "Toxic shortcut returns a player who started its section");
    start notify("trigger", self);
    self checkToxicShortcutTouch(otherShortcut, otherStandOffset, otherStart, false,
                                 "the other section's shortcut ignores a player who started only this one");
    start notify("trigger", self);
    // Let the map handle the start before the load, as when a player loads later on.
    wait 0.05;
    // Every position load passes this travel boundary (events/loadposition.gsc).
    self openCJ\mapBoost::cancel();
    self checkToxicShortcutTouch(shortcut, standOffset, start, false,
                                 "a position load forgets the started section");
    self setOriginAndAngles((0, 0, 5000), (0, 90, 0));
}

// Stand in a shortcut, so the engine's own contact reaches the map, and check whether the
// player was returned to the section's start. Toxic's shortcuts are made of several brushes
// around an empty centre, so the player stands at a measured offset from the centre.
checkToxicShortcutTouch(shortcut, standOffset, start, expectReturn, description)
{
    self setOriginAndAngles(getBrushModelCenter(shortcut) + standOffset, (0, 45, 0));
    touching = self isTouching(shortcut);
    check(touching, "player stands in the shortcut: " + description);
    if (!touching)
    {
        return;
    }
    wait 0.2;
    returned = distance(self.origin, start.origin) < 32;
    check(returned == expectReturn, description);
}

// Qube's boosts still push a player at their origin and still give nothing to a touch far
// from it; the control freeze the original added there cannot be observed by a script.
checkQubeBoost()
{
    boosts = getEntArray("speed", "targetname");
    check(boosts.size > 0, "Qube boosts exist");
    if (boosts.size == 0)
    {
        return;
    }
    boost = boosts[0];
    self setOriginAndAngles(boost.origin, (0, 0, 0));
    self setVelocity((0, 0, 0));
    boost notify("trigger", self);
    wait 0.1;
    check(length(self getVelocity()) > 100, "Qube boost pushes a player at its origin");
    // The boost ignores the player until they have left it.
    self setOriginAndAngles(boost.origin + (0, 0, 2000), (0, 0, 0));
    leaveFrames = 20;
    for (frame = 0; frame < leaveFrames && isDefined(self.speed); frame++)
    {
        wait 0.05;
    }
    self setVelocity((0, 0, 0));
    boost notify("trigger", self);
    wait 0.1;
    velocity = self getVelocity();
    check(length((velocity[0], velocity[1], 0)) < 1 && velocity[2] <= 0,
          "Qube boost gives nothing to a touch far from its origin");
    self setOriginAndAngles((0, 0, 5000), (0, 90, 0));
}

// A raised inter platform keeps waiting for players without a script error; the original
// read level.players, which OpenCJ does not set.
checkToxicPlatform()
{
    trigger = getEnt("inter_bm5_trigger", "targetname");
    platform = getEnt("inter_bounce2", "targetname");
    // The platform first lowers itself for 3 seconds at map start.
    wait 2;
    loweredHeight = platform.origin[2];
    trigger notify("trigger", self);
    wait 3.5;
    check(abs(platform.origin[2] - (loweredHeight + 96)) < 1, "Toxic inter platform rises when touched");
}

// The original script raised the server-wide jump_height to the old school 64.
checkChristmasJumpHeight()
{
    stockJumpHeight = 39;
    check(getCvarInt("jump_height") == stockJumpHeight,
          "Christmas leaves the server jump height at " + stockJumpHeight);
}

// Verify a real map trigger resolves its shipped destination through the installed adapter.
checkInstalledTeleporter()
{
    mapName = getDvar("mapname");
    if (mapName == "mp_qube_v2")
    {
        // This map has no teleports.
        return;
    }
    triggers = getEntArray(installedTeleportName(mapName), "targetname");
    check(triggers.size > 0, "original map teleport exists");
    if (triggers.size == 0)
    {
        return;
    }
    trigger = triggers[0];
    destination = installedTeleportDestination(mapName, trigger);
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

// The targetname of a teleport trigger whose handler the map script installs.
installedTeleportName(mapName)
{
    switch (mapName)
    {
        case "mp_qube_v3":
        case "mp_palm_v3":
            return "entrance";
        case "mp_brony":
        case "mp_brony_v2":
        case "mp_cyber":
        case "mp_dream":
        case "mp_glados":
        case "mp_il_jump":
        case "mp_mody_v2":
        case "mp_mody_v4":
        case "mp_phoenix":
        case "mp_ruins":
        case "mp_sierra":
        case "mp_sunset_v2":
        case "mp_the_extreme_v2":
            return "teleport";
        case "mp_restyled_v3":
        case "mp_toxic":
            return "enter_easy";
        case "mp_4_seasons":
            return "coolteleporter";
        case "mp_descent":
            return "teleport1";
        case "mp_descent_v3":
            return "spawntp0";
        case "mp_mosaic":
            return "trigger_teleport4";
        case "mp_rift":
            return "easy_tp";
        case "mp_splinter":
            return "trigger_teleport_easy";
        case "mp_swift":
            return "easy_stp";
        case "mp_unbelievable":
            return "easystart1";
        case "mp_void_v2":
            return "botchallengeendtele";
        default:
            return "enter";
    }
}

// Where that teleport sends the player: its target, unless the map script names another place.
installedTeleportDestination(mapName, trigger)
{
    switch (mapName)
    {
        case "mp_palm_v3":
            return getEnt(trigger.script_noteworthy + "_start", "targetname");
        case "mp_mosaic":
            return getEnt("origin_teleport4", "targetname");
        case "mp_rift":
            return getEnt("easy_origin", "targetname");
        case "mp_splinter":
            return getEnt("origin_teleport_easy", "targetname");
        case "mp_swift":
            return getEnt("easy_stp_o", "targetname");
        case "mp_unbelievable":
            return getEnt("easystart2", "targetname");
        case "mp_void_v2":
            return getEnt("endorigin", "targetname");
        case "mp_descent":
            // The end-room teleport has a destination written in the map script.
            destination = spawnStruct();
            destination.origin = (1568, -2944, 2656);
            return destination;
        case "mp_descent_v3":
            // The teleports back to the spawn have a destination written in the map script.
            destination = spawnStruct();
            destination.origin = (16410, 4880, 26696);
            return destination;
        default:
            return getEnt(trigger.target, "targetname");
    }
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
        check(isDefined(self.sunsetReached) && isDefined(self.sunsetReached["ez_end"]),
              "Sunset finish announced once per player");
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
    if (mapName == "mp_dream")
    {
        start = getEnt("easyStartTrigger", "targetname");
        finishTrigger = getEnt("easyFinTrigger", "targetname");
        start notify("trigger", self);
        wait 0.05;
        check(isDefined(self.FinishedWay) && !self.FinishedWay[0], "Dream route timer starts");
        finishTrigger notify("trigger", self);
        wait 0.05;
        check(self.FinishedWay[0] && !isDefined(self.waytime[0]), "Dream route timer finishes");
    }
    if (mapName == "mp_il_jump")
    {
        // The map finds its finishers by contact, not by trigger notifications.
        trigger = getEnt("finish5", "targetname");
        self setOriginAndAngles(getBrushModelCenter(trigger), (0, 90, 0));
        wait 0.2;
        check(isDefined(self.finished) && self.finished == 5, "il_jump easy finish found by contact");
        self setOriginAndAngles((0, 0, 5000), (0, 90, 0));
    }
    if (mapName == "mp_palm_v2")
    {
        trigger = getEnt("msgfinishedeasy", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(self.palmMessagesShown) && isDefined(self.palmMessagesShown["msgfinishedeasy"]),
              "Palm v2 finish announced once per player");
    }
    if (mapName == "mp_the_extreme_v2")
    {
        artifactTrigger = getEnt("art_acti1", "targetname");
        artifactTrigger notify("trigger", self);
        wait 0.05;
        artifactTrigger notify("trigger", self);
        wait 0.05;
        check(isDefined(self.keys) && self.keys == 1, "Extreme v2 artifact counts once per player");
        getEnt("extrplus", "targetname") notify("trigger", self);
        wait 0.05;
        getEnt("explusend", "targetname") notify("trigger", self);
        wait 0.05;
        check(self.extrplusfin && !self.extrplus, "Extreme v2 Extreme PLUS timer finishes");
    }
    if (mapName == "mp_sierra")
    {
        trigger = getEnt("easy_end", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(self.sierraFinished) && isDefined(self.sierraFinished["easy_end"]),
              "Sierra finish announced once per player");
    }
    if (mapName == "mp_legacy")
    {
        trigger = getEnt("end", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(self.legacyFinished) && isDefined(self.legacyFinished["end"]),
              "Legacy finish announced once per player");
    }
    if (mapName == "mp_splinter")
    {
        trigger = getEnt("end_easy", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(self.splinterFinished) && isDefined(self.splinterFinished["easy"]),
              "Splinter finish announced once per player");
    }
    if (mapName == "mp_chance")
    {
        trigger = getEnt("end1", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(self.chanceFinished) && isDefined(self.chanceFinished["end1"]),
              "Chance finish announced once per player");
    }
    if (mapName == "mp_void_v2")
    {
        trigger = getEnt("easyfinishprint", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(self.voidFinished) && isDefined(self.voidFinished["easyfinishprint"]),
              "Void finish announced once per player");
    }
    if (mapName == "mp_on_the_sky")
    {
        trigger = getEnt("end333", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(self.skyFinished) && isDefined(self.skyFinished["end333"]),
              "On the Sky finish announced once per player");
    }
    if (mapName == "mp_qube_v2")
    {
        trigger = getEnt("text", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(self.qubeFinished) && isDefined(self.qubeFinished["text"]),
              "Qube v2 finish announced once per player");
    }
    if (mapName == "mp_ruins")
    {
        trigger = getEnt("hardEnd", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(self.ruinsFinished) && isDefined(self.ruinsFinished["hardEnd"]),
              "Ruins finish announced once per player");
    }
    if (mapName == "mp_4_seasons")
    {
        trigger = getEnt("easyfinish", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(self.seasonsFinished) && isDefined(self.seasonsFinished["easyfinish"]),
              "4 Seasons finish announced once per player");
    }
    if (mapName == "mp_mosaic")
    {
        trigger = getEnt("easy_finish", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(self.mosaicFinished) && isDefined(self.mosaicFinished["easy_finish"]),
              "Mosaic finish announced once per player");
    }
    if (mapName == "mp_restyled_v3")
    {
        trigger = getEnt("getback_bhop", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(self.restyledRoute) && isDefined(self.restyledRoute["bhop"]) &&
              self.restyledRoute["bhop"] == 0, "Restyled wrong-way side kept per player");
    }
    if (mapName == "mp_brony")
    {
        trigger = getEnt("text1easy", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(self.bronyMessagesSeen) && isDefined(self.bronyMessagesSeen["text1easy"]),
              "Brony finish announced once per player");
    }
    if (mapName == "mp_descent")
    {
        trigger = getEnt("end1", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(self.descentFinished) && isDefined(self.descentFinished["end1"]),
              "Descent finish announced once per player");
    }
    if (mapName == "mp_minecraft")
    {
        trigger = getEnt("konec2", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(self.minecraftFinished) && isDefined(self.minecraftFinished["konec2"]),
              "Minecraft finish announced once per player");
    }
    if (mapName == "mp_mody_v2")
    {
        trigger = getEnt("easyend", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(self.modyV2Reached) && isDefined(self.modyV2Reached["easyend"]),
              "Mody v2 finish announced once per player");
    }
    if (mapName == "mp_mody_v4")
    {
        trigger = getEnt("easy_end", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(self.modyV4Finished) && isDefined(self.modyV4Finished["easy_end"]),
              "Mody v4 finish announced once per player");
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
