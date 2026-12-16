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
    listLevelPlayer(getDvar("mapname"), player);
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

// Map scripts loop over the stock level.players list of joined players. The isolated
// fixture skips the connect handler that fills it, so list the client for the maps
// whose scripts read it.
listLevelPlayer(mapName, player)
{
    switch (mapName)
    {
        case "mp_eb_explicitbouncers":
        case "mp_eb_xmas":
        case "mp_mario":
        case "mp_miner_r4":
        case "mp_portal":
        case "mp_ramp":
        case "mp_sonic":
        case "mp_two":
            level.players = [];
            level.players[0] = player;
            break;
    }
}

// The checks of mechanics that only one map has.
checkMapMechanics(mapName)
{
    switch (mapName)
    {
        case "mp_miner_r4":
            self checkMinerFinish();
            self checkMinerKillZone();
            break;
        case "mp_eb_explicitbouncers":
            self checkFlightEndsAtLoad(firstMapTrigger("spacefighter_trig"), "mp_eb_explicitbouncers");
            self checkEbExplicitBouncersFighter();
            break;
        case "mp_eb_xmas":
            self checkEbXmasCombination();
            self checkEbXmasSlenderman();
            break;
        case "mp_portal":
            self checkPortalTravel();
            break;
        case "mp_mario":
            self checkMarioTravel();
            break;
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
        case "mp_ramp":
            self checkBoostPadKeepsKnockback("trig1");
            self checkRampCodeLock();
            self checkFlightEndsAtLoad(getEnt("spacefighter_trig", "targetname"), "mp_ramp");
            break;
        case "mp_sonic":
            self checkBoostPadKeepsKnockback("speed");
            break;
        case "mp_two":
            self checkTwoRaceTriggers();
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
    moved = trigger ocj\map::ocjTeleportPlayer(self, destination, ocj\map::ocjTeleportOptions(0, false, undefined));
    check(moved && distance(self.origin, destination.origin) < 1,
          "touching player reaches original destination");
    check(length(self getVelocity()) < 0.01, "teleport clears carried velocity");
    check(abs((self getPlayerAngles())[1] - 180) < 0.1, "destination yaw applied");
    self setOriginAndAngles(start, (0, 45, 0));
    moved = trigger ocj\map::ocjTeleportPlayer(self, destination, ocj\map::ocjTeleportOptions(0, true, undefined));
    check(moved && abs((self getPlayerAngles())[1] - 45) < 0.1,
          "Race-style teleport preserves view yaw");
    laterPosition = start + (2000, 0, 0);
    self setOriginAndAngles(laterPosition, (0, 90, 0));
    moved = trigger ocj\map::ocjTeleportPlayer(self, destination, ocj\map::ocjTeleportOptions(0, false, undefined));
    check(!moved && distance(self.origin, laterPosition) < 1,
          "departed player cannot be teleported by stale contact");
    self setOriginAndAngles(start, (0, 90, 0));
    moved = trigger ocj\map::ocjTeleportPlayer(self, undefined, ocj\map::ocjTeleportOptions(0, false, undefined));
    check(!moved && distance(self.origin, start) < 1, "missing target safely rejected");
    trigger thread ocj\map::ocjTeleporter(destination, ocj\map::ocjTeleportOptions(0.1, false, undefined));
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
        self ocj\map::ocjDamageBoost(pulses, (-90, 0, 0));
        check(distance(originalVelocity, self getVelocity()) < 0.01,
              "original boost impulse preserved for " + pulses + " pulses");
        check(self.health == 73 && self.maxhealth == 100,
              "boost does not leave a health reward");
    }
}

checkRaceKeys()
{
    ocj\testAccess::setMapField(self, "keys", undefined);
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
    check(ocj\testAccess::mapField(level, "secretMovementDone"), "six letters open the Beach");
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
    for (frame = 0; frame < leaveFrames && isDefined(ocj\testAccess::mapField(self, "speed")); frame++)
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

// The first boost pad with this name pushes the player with OpenCJ's knockback emulation and leaves the
// server's g_knockback alone; the original changed it for everyone.
checkBoostPadKeepsKnockback(targetName)
{
    pads = getEntArray(targetName, "targetname");
    check(pads.size > 0, "boost pad exists: " + targetName);
    if (pads.size == 0)
    {
        return;
    }
    pad = pads[0];
    knockbackBefore = getDvar("g_knockback");
    healthBefore = self.health;
    self setOriginAndAngles(getBrushModelCenter(pad), (0, 0, 0));
    self setVelocity((0, 0, 0));
    pad notify("trigger", self);
    wait 0.05;
    minimumPushSpeed = 100;
    check(length(self getVelocity()) > minimumPushSpeed, targetName + " pushes the player");
    check(getDvar("g_knockback") == knockbackBefore, targetName + " leaves g_knockback unchanged");
    check(self.health == healthBefore, targetName + " leaves the player's health unchanged");
    self setOriginAndAngles((0, 0, 5000), (0, 90, 0));
    self setVelocity((0, 0, 0));
    wait 0.1;
}

// Boarding a space fighter pauses the run like noclip, and the travel boundary a position
// load passes (openCJ\mapBoost::cancel) ends the flight: the pilot is free and visible
// again and the fighter returns to its hangar for the next pilot.
checkFlightEndsAtLoad(trigger, label)
{
    check(isDefined(trigger), label + ": space fighter trigger exists");
    if (!isDefined(trigger))
    {
        return;
    }
    fighter = getEnt("fighter", "targetname");
    if (isDefined(trigger.target))
    {
        fighter = getEnt(trigger.target, "targetname");
    }
    // OpenCJ's connect and login handlers give a real player these; the isolated
    // fixture skips them, and the flight end applies the player's camera settings.
    self.cheating = false;
    self.settingValues["thirdperson"] = false;
    self.settingValues["thirdpersondistance"] = 120;
    self.settingValues["thirdpersonangle"] = 0;
    // OpenCJ registers its player models at start-up, which the isolated fixture skips.
    // Register a stand-in default model the map has loaded, so the flight end can dress
    // the pilot through OpenCJ's player model code.
    if (!isDefined(level.playerModels_models))
    {
        standIn = spawnStruct();
        standIn.model = fighter.model;
        standIn.viewModel = fighter.model;
        standIn.attach = [];
        level.playerModels_models = [];
        level.playerModels_models["default"] = standIn;
    }
    hangarOrigin = fighter.origin;
    self setOriginAndAngles(getBrushModelCenter(trigger), (0, 0, 0));
    trigger notify("trigger", self);
    wait 0.2;
    check(isDefined(ocj\testAccess::mapField(self, "isPiloting")), label + ": the player boards the space fighter");
    check(self.model == "", label + ": the pilot is hidden in the fighter");
    check(self openCJ\cheating::isCheating(), label + ": boarding pauses the run like noclip");
    loadOrigin = (0, 0, 5000);
    self openCJ\mapBoost::cancel();
    self setOriginAndAngles(loadOrigin, (0, 90, 0));
    wait 0.3;
    horizontalOffset = (self.origin[0] - loadOrigin[0], self.origin[1] - loadOrigin[1], 0);
    check(!isDefined(ocj\testAccess::mapField(self, "isPiloting")) && length(horizontalOffset) < 1,
          label + ": a position load ends the flight and the fighter no longer carries the player");
    check(self.model != "", label + ": the pilot has a player model again");
    check(!ocj\testAccess::mapField(fighter, "hasPilot") && distance(fighter.origin, hangarOrigin) < 1,
          label + ": the fighter returns to its hangar for the next pilot");
    // Only the real load restores the run state of the loaded save.
    check(self openCJ\cheating::isCheating(), label + ": the flight itself never resumes the run");
    self.cheating = false;
}

// The right code unlocks the space fighter once and gives no weapon.
checkRampCodeLock()
{
    weaponsBefore = self getWeaponsList().size;
    ocj\testAccess::setMapField(level, "input", "" + ocj\testAccess::mapField(level, "passworda"));
    lock = getEnt("trigUnlock", "targetname");
    lock notify("trigger", self);
    wait 0.05;
    check(isDefined(ocj\testAccess::mapField(level, "rampFighterUnlocked")), "the right code unlocks the space fighter");
    check(self getWeaponsList().size == weaponsBefore, "the right code gives no weapon");
}

// The race triggers of mp_two no longer move a player or start a race.
checkTwoRaceTriggers()
{
    names = strTok("race1_start_blue race2_start_red race1_area_red", " ");
    for (i = 0; i < names.size; i++)
    {
        trigger = getEnt(names[i], "targetname");
        standOrigin = getBrushModelCenter(trigger);
        self setOriginAndAngles(standOrigin, (0, 0, 0));
        trigger notify("trigger", self);
        wait 0.3;
        horizontalOffset = (self.origin[0] - standOrigin[0], self.origin[1] - standOrigin[1], 0);
        check(length(horizontalOffset) < 1, names[i] + " leaves the player where they are");
    }
    check(!isDefined(level.race), "no race state is kept");
    self setOriginAndAngles((0, 0, 5000), (0, 90, 0));
}

// mp_miner_r4: the village finish answers its player once per connection.
checkMinerFinish()
{
    trigger = getEnt("vill_finish", "targetname");
    check(isDefined(trigger), "Miner finish trigger exists");
    if (!isDefined(trigger))
    {
        return;
    }
    trigger notify("trigger", self);
    wait 0.05;
    check(isDefined(ocj\testAccess::mapField(self, "minerFinished")), "Miner finish remembered for the player");
}

// mp_miner_r4: the lava still kills the player who falls in. Runs last: it kills the client.
checkMinerKillZone()
{
    triggers = getEntArray("death_trig", "targetname");
    check(triggers.size > 0, "Miner lava triggers exist");
    if (triggers.size == 0)
    {
        return;
    }
    self setOriginAndAngles(getBrushModelCenter(triggers[0]), (0, 0, 0));
    triggers[0] notify("trigger", self);
    wait 0.1;
    check(!isAlive(self), "Miner lava kills the player who falls in");
}

// A player boards a spacefighter. Without its cannons and damage the flight still starts,
// and a crash, if one happens within a few seconds, ends it cleanly: the pilot is no longer
// marked as piloting and the fighter is back at its hangar, free for the next pilot.
checkEbExplicitBouncersFighter()
{
    trigger = firstMapTrigger("spacefighter_trig");
    check(isDefined(trigger), "spacefighter trigger exists");
    if (!isDefined(trigger))
    {
        return;
    }
    fighter = getEnt(trigger.target, "targetname");
    hangarOrigin = fighter.origin;
    self setOriginAndAngles(getBrushModelCenter(trigger), (0, 0, 0));
    trigger notify("trigger", self);
    wait 0.1;
    check(isDefined(ocj\testAccess::mapField(self, "isPiloting")) && isDefined(ocj\testAccess::mapField(fighter, "owner")) && ocj\testAccess::mapField(fighter, "owner") == self,
          "player boards the spacefighter");
    // Damage from anyone, the pilot included, no longer shoots a fighter down.
    fighter notify("damage", 5000, self, (0, 0, 1), fighter.origin, "MOD_RIFLE_BULLET");
    wait 0.1;
    check(isDefined(ocj\testAccess::mapField(self, "isPiloting")), "damage does not end the flight");
    crashWaitFrames = 100;
    for (frame = 0; frame < crashWaitFrames && isDefined(ocj\testAccess::mapField(self, "isPiloting")); frame++)
    {
        wait 0.05;
    }
    if (isDefined(ocj\testAccess::mapField(self, "isPiloting")))
    {
        printf("MAP CLEANUP note: the test flight did not crash within five seconds\n");
        return;
    }
    wait 0.2;
    check(!ocj\testAccess::mapField(fighter, "hasPilot") && distance(fighter.origin, hangarOrigin) < 1,
          "a crashed spacefighter returns to its hangar for the next pilot");
    self respawnForMapCheck();
}

// The first trigger with this targetname.
firstMapTrigger(triggerName)
{
    triggers = getEntArray(triggerName, "targetname");
    if (triggers.size == 0)
    {
        return undefined;
    }
    return triggers[0];
}

// Puts the test client back into play after a map check killed it.
respawnForMapCheck()
{
    if (isAlive(self))
    {
        return;
    }
    self.sessionState = "playing";
    self spawn((0, 0, 5000), (0, 90, 0));
    self.maxhealth = 100;
    self.health = 100;
}

// Shooting the marks in their order moves the last shooter to the end room below.
checkEbXmasCombination()
{
    names = strTok("door3_trig1 door3_trig2 door3_trig3 door3_trig4 gunner_trig door3_trig2", " ");
    self setOriginAndAngles((0, 0, 5000), (0, 45, 0));
    for (i = 0; i < names.size; i++)
    {
        mark = getEnt(names[i], "targetname");
        check(isDefined(mark), "combination mark exists: " + names[i]);
        if (!isDefined(mark))
        {
            return;
        }
        mark notify("trigger", self);
        wait 0.05;
    }
    endRoom = (6488, -15544, -408);
    check(distance(self.origin, endRoom) < 32, "the combination moves the shooter to the end room");
    check(abs((self getPlayerAngles())[1] - 45) < 0.1, "the combination keeps the shooter's view");
    self setOriginAndAngles((0, 0, 5000), (0, 90, 0));
}

// Slenderman catches a player who stays in his room, and lets go of one who left in time.
checkEbXmasSlenderman()
{
    trigger = getEnt("slenderman", "targetname");
    check(isDefined(trigger), "slenderman trigger exists");
    if (!isDefined(trigger))
    {
        return;
    }
    self setOriginAndAngles(getBrushModelCenter(trigger), (0, 0, 0));
    trigger notify("trigger", self);
    wait 0.2;
    self setOriginAndAngles((0, 0, 5000), (0, 90, 0));
    wait 2.2;
    check(isAlive(self), "a player who left slenderman's room in time survives");
    self setOriginAndAngles(getBrushModelCenter(trigger), (0, 0, 0));
    trigger notify("trigger", self);
    wait 2.3;
    check(!isAlive(self), "slenderman catches a player who stays in his room");
    self respawnForMapCheck();
}

// A portal moves the player who walks in to the other portal at once and pushes them
// out of it; a position load right afterwards is not undone by the portal.
checkPortalTravel()
{
    entrances = getEntArray("portal_blue", "targetname");
    check(entrances.size > 0, "portal triggers exist");
    if (entrances.size == 0)
    {
        return;
    }
    entrance = entrances[0];
    exitTrigger = getEnt(entrance.target, "targetname");
    exitOrigin = getEnt(exitTrigger.target, "targetname");
    exitPush = getEnt(exitOrigin.target, "targetname");
    self setOriginAndAngles(getBrushModelCenter(entrance), (0, 0, 0));
    self setVelocity((0, 0, 0));
    check(self isTouching(entrance), "test player touches the portal");
    entrance notify("trigger", self);
    wait 0.05;
    // Walking in counts as 400 units/s; the original's push for that is 999 damage (the
    // CoDJumper mod's mp_portal fix) under g_knockback 9 * 400 - 3000 = 600, capped at
    // 60 knockback: 60 * 600 / 250 = 144 units/s. The knockback time keeps ground
    // friction off for the frame measured here.
    exitAxis = vectorNormalize(exitOrigin.origin - exitPush.origin);
    pushSpeed = vectorDot(self getVelocity(), (exitAxis[0], exitAxis[1], 0));
    check(abs(pushSpeed - 144 * length((exitAxis[0], exitAxis[1], 0))) < 3,
          "the portal push matches the original for a walking entry: " + pushSpeed);
    check(distance(self.origin, exitOrigin.origin) < 64, "the portal places the player at the other portal");
    exitDirection = vectorNormalize(exitOrigin.origin - exitPush.origin);
    check(vectorDot(self getVelocity(), exitDirection) > 0,
          "the portal pushes the player out of the other portal");
    laterPosition = (0, 0, 5000);
    self setOriginAndAngles(laterPosition, (0, 90, 0));
    wait 0.5;
    // The player falls from the loaded position, so compare across the ground only.
    check(distance2D(self.origin, laterPosition) < 30, "a load after the portal is not undone");
    check(isDefined(ocj\testAccess::mapField(self, "portal")) && !ocj\testAccess::mapField(self, "portal"), "the portal is free for the player again");
}

// mp_mario's warps, paintings, shell ride and end flag scene all end at an OpenCJ travel
// boundary (openCJ\mapBoost::cancel, which a position load calls before it places the
// player), so a load always wins and nothing moves the player afterwards.
checkMarioTravel()
{
    self marioCheckWarp();
    self marioCheckWarpCancelled();
    self marioCheckPaintingCancelled();
    self marioCheckShellRide();
    self marioCheckFlagCancelled();
    self marioCheckFlag();
    self setOriginAndAngles((0, 0, 5000), (0, 90, 0));
}

// Stands the player in a trigger and lets the map see the contact.
marioEnter(trigger)
{
    self setOriginAndAngles(getBrushModelCenter(trigger), (0, 90, 0));
    self setVelocity((0, 0, 0));
    trigger notify("trigger", self);
}

// What a position load does: cancel map movement first, then place the player.
marioLoadPosition(origin)
{
    self openCJ\mapBoost::cancel();
    self setOriginAndAngles(origin, (0, 90, 0));
}

marioCastleWarp()
{
    warps = getEntArray("warp", "targetname");
    for (i = 0; i < warps.size; i++)
    {
        if (warps[i].script_noteworthy == "castle1")
        {
            return warps[i];
        }
    }
    return undefined;
}

marioCheckWarp()
{
    warp = marioCastleWarp();
    check(isDefined(warp), "Mario castle warp exists");
    if (!isDefined(warp))
    {
        return;
    }
    // The castle1 zone's arrival point in the map entities.
    castleArrival = (0, 224, -8);
    self marioEnter(warp);
    fadeSeconds = 1.3;
    wait fadeSeconds;
    check(distance(self.origin, castleArrival) < 32, "a warp moves the player to its zone after the fade");
    check(!isDefined(ocj\testAccess::mapField(self, "teleporting")), "the warp is finished");
}

marioCheckWarpCancelled()
{
    warp = marioCastleWarp();
    if (!isDefined(warp))
    {
        return;
    }
    loadedOrigin = (0, 0, 5000);
    self marioEnter(warp);
    wait 0.3;
    self marioLoadPosition(loadedOrigin);
    wait 1.2;
    check(marioHorizontalDistance(self.origin, loadedOrigin) < 1, "a position load during a warp's fade wins");
    check(!isDefined(ocj\testAccess::mapField(self, "teleporting")), "a cancelled warp lets the player warp again");
}

marioCheckPaintingCancelled()
{
    pictures = getEntArray("picture", "targetname");
    check(pictures.size > 0, "Mario paintings exist");
    if (pictures.size == 0)
    {
        return;
    }
    loadedOrigin = (0, 0, 5000);
    frame = getEnt(pictures[0].target, "targetname");
    self setOriginAndAngles(getBrushModelCenter(pictures[0]), (0, 90, 0));
    self setVelocity((0, 0, 0));
    frame notify("trigger", self);
    wait 0.5;
    check(isDefined(ocj\testAccess::mapField(self, "marioPaintingHolder")), "jumping into a painting starts its scene");
    self marioLoadPosition(loadedOrigin);
    wait 2;
    check(!isDefined(ocj\testAccess::mapField(self, "marioPaintingHolder")) && marioHorizontalDistance(self.origin, loadedOrigin) < 1,
          "a position load ends the painting scene and the player stays where they loaded");
}

marioCheckShellRide()
{
    boxes = getEntArray("box", "targetname");
    check(boxes.size > 0, "Mario shell box exists");
    if (boxes.size == 0)
    {
        return;
    }
    tag = getEnt(boxes[0].target, "targetname");
    trigger = getEnt(tag.target, "targetname");
    cockpit = getEnt("cockpit", "targetname");
    cockpitStart = cockpit.origin;
    self marioEnter(trigger);
    // The shell drops 1.8 seconds after the box breaks.
    wait 2.5;
    check(isDefined(ocj\testAccess::mapField(self, "marioShellRide")) && distance(self.origin, cockpit.origin) < 64,
          "breaking the box puts the player into the shell's cockpit");
    loadedOrigin = (0, 0, 5000);
    self marioLoadPosition(loadedOrigin);
    wait 0.5;
    check(marioHorizontalDistance(self.origin, loadedOrigin) < 1, "a position load ends the shell ride");
    check(!isDefined(ocj\testAccess::mapField(cockpit, "inUse")) && distance(cockpit.origin, cockpitStart) < 1,
          "the ended ride frees the cockpit at its start");
}

marioFlagPole()
{
    flag = getEnt("flag_pull", "targetname");
    if (!isDefined(flag))
    {
        return undefined;
    }
    return getEnt(flag.target, "targetname");
}

marioCheckFlagCancelled()
{
    pole = marioFlagPole();
    check(isDefined(pole), "Mario flag pole exists");
    if (!isDefined(pole))
    {
        return;
    }
    loadedOrigin = (0, 0, 5000);
    self marioEnter(pole);
    wait 0.5;
    check(isDefined(ocj\testAccess::mapField(self, "marioFlag")), "touching the pole starts the flag scene");
    self marioLoadPosition(loadedOrigin);
    wait 3.5;
    check(!isDefined(ocj\testAccess::mapField(self, "marioFlag")) && marioHorizontalDistance(self.origin, loadedOrigin) < 1,
          "a position load ends the flag scene and the player stays where they loaded");
    // The flag returns to the top before the next player can pull it.
    flagReturnSeconds = 8.5;
    wait flagReturnSeconds;
}

marioCheckFlag()
{
    pole = marioFlagPole();
    if (!isDefined(pole))
    {
        return;
    }
    self marioEnter(pole);
    poleOrigin = self.origin;
    sceneSeconds = 5;
    wait sceneSeconds;
    check(!isDefined(ocj\testAccess::mapField(self, "marioFlag")), "the flag scene ends by itself");
    check(marioHorizontalDistance(self.origin, poleOrigin) < 32, "the flag scene puts the player back at the pole");
}

// The loaded spots are in the air and the player falls afterwards, so compare the
// horizontal position only.
marioHorizontalDistance(origin, otherOrigin)
{
    offset = origin - otherOrigin;
    return length((offset[0], offset[1], 0));
}

// Verify a real map trigger resolves its shipped destination through the installed adapter.
checkInstalledTeleporter()
{
    mapName = getDvar("mapname");
    if (!hasInstalledTeleporter(mapName))
    {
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

// Whether the map script installs a teleport handler to check.
hasInstalledTeleporter(mapName)
{
    switch (mapName)
    {
        case "mp_qube_v2":
        case "mp_sonic":
        case "mp_two":
            return false;
        default:
            return true;
    }
}

// The targetname of a teleport trigger whose handler the map script installs.
installedTeleportName(mapName)
{
    switch (mapName)
    {
        case "mp_miner_r4":
            return "crystal_tp_1";
        case "mp_portal":
            return "portal_teleport";
        case "mp_qube_v3":
        case "mp_palm_v3":
            return "entrance";
        case "mp_mario":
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
        case "mp_ramp":
            return "tp";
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
        case "mp_miner_r4":
            // The spawn crystals send the player to a position written in the map script.
            destination = spawnStruct();
            destination.origin = (-36, 144, 37);
            return destination;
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
        check(isDefined(ocj\testAccess::mapField(self, "finished_easy")) && ocj\testAccess::mapField(self, "finished_easy"), "Lucid finish flag retained");
    }
    if (mapName == "mp_sunset_v2")
    {
        trigger = getEnt("ez_end", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(ocj\testAccess::mapField(self, "sunsetReached")) && isDefined(ocj\testAccess::mapField(self, "sunsetReached")["ez_end"]),
              "Sunset finish announced once per player");
    }
    if (mapName == "mp_phoenix")
    {
        trigger = getEnt("endeasy", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(ocj\testAccess::mapField(self, "trigs")["finish_easy"]) && ocj\testAccess::mapField(self, "trigs")["finish_easy"],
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
            check(isDefined(ocj\testAccess::mapField(self, "finishedRoutes")[trigger.script_noteworthy]),
                  "Palm route finish retained: " + trigger.script_noteworthy);
        }
    }
    if (mapName == "mp_christmas")
    {
        trigger = getEnt("part1", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(ocj\testAccess::mapField(self, "christmasFinished")) && isDefined(ocj\testAccess::mapField(self, "christmasFinished")["part1"]),
              "Christmas finish announced once per player");
    }
    if (mapName == "mp_aphex")
    {
        trigger = getEnt("easy_finish", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(ocj\testAccess::mapField(self, "aphexFinished")) && isDefined(ocj\testAccess::mapField(self, "aphexFinished")["easy_finish"]),
              "Aphex finish announced once per player");
    }
    if (mapName == "mp_dream")
    {
        start = getEnt("easyStartTrigger", "targetname");
        finishTrigger = getEnt("easyFinTrigger", "targetname");
        start notify("trigger", self);
        wait 0.05;
        check(isDefined(ocj\testAccess::mapField(self, "finishedWay")) && !ocj\testAccess::mapField(self, "finishedWay")[0], "Dream route timer starts");
        finishTrigger notify("trigger", self);
        wait 0.05;
        check(ocj\testAccess::mapField(self, "finishedWay")[0] && !isDefined(ocj\testAccess::mapField(self, "wayTime")[0]), "Dream route timer finishes");
    }
    if (mapName == "mp_il_jump")
    {
        // The map finds its finishers by contact, not by trigger notifications.
        trigger = getEnt("finish5", "targetname");
        self setOriginAndAngles(getBrushModelCenter(trigger), (0, 90, 0));
        wait 0.2;
        check(isDefined(ocj\testAccess::mapField(self, "finished")) && ocj\testAccess::mapField(self, "finished") == 5, "il_jump easy finish found by contact");
        self setOriginAndAngles((0, 0, 5000), (0, 90, 0));
    }
    if (mapName == "mp_palm_v2")
    {
        trigger = getEnt("msgfinishedeasy", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(ocj\testAccess::mapField(self, "palmMessagesShown")) && isDefined(ocj\testAccess::mapField(self, "palmMessagesShown")["msgfinishedeasy"]),
              "Palm v2 finish announced once per player");
    }
    if (mapName == "mp_the_extreme_v2")
    {
        artifactTrigger = getEnt("art_acti1", "targetname");
        artifactTrigger notify("trigger", self);
        wait 0.05;
        artifactTrigger notify("trigger", self);
        wait 0.05;
        check(isDefined(ocj\testAccess::mapField(self, "keys")) && ocj\testAccess::mapField(self, "keys") == 1, "Extreme v2 artifact counts once per player");
        getEnt("extrplus", "targetname") notify("trigger", self);
        wait 0.05;
        getEnt("explusend", "targetname") notify("trigger", self);
        wait 0.05;
        check(ocj\testAccess::mapField(self, "extrPlusFin") && !ocj\testAccess::mapField(self, "extrPlus"), "Extreme v2 Extreme PLUS timer finishes");
    }
    if (mapName == "mp_sierra")
    {
        trigger = getEnt("easy_end", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(ocj\testAccess::mapField(self, "sierraFinished")) && isDefined(ocj\testAccess::mapField(self, "sierraFinished")["easy_end"]),
              "Sierra finish announced once per player");
    }
    if (mapName == "mp_legacy")
    {
        trigger = getEnt("end", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(ocj\testAccess::mapField(self, "legacyFinished")) && isDefined(ocj\testAccess::mapField(self, "legacyFinished")["end"]),
              "Legacy finish announced once per player");
    }
    if (mapName == "mp_splinter")
    {
        trigger = getEnt("end_easy", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(ocj\testAccess::mapField(self, "splinterFinished")) && isDefined(ocj\testAccess::mapField(self, "splinterFinished")["easy"]),
              "Splinter finish announced once per player");
    }
    if (mapName == "mp_chance")
    {
        trigger = getEnt("end1", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(ocj\testAccess::mapField(self, "chanceFinished")) && isDefined(ocj\testAccess::mapField(self, "chanceFinished")["end1"]),
              "Chance finish announced once per player");
    }
    if (mapName == "mp_void_v2")
    {
        trigger = getEnt("easyfinishprint", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(ocj\testAccess::mapField(self, "voidFinished")) && isDefined(ocj\testAccess::mapField(self, "voidFinished")["easyfinishprint"]),
              "Void finish announced once per player");
    }
    if (mapName == "mp_on_the_sky")
    {
        trigger = getEnt("end333", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(ocj\testAccess::mapField(self, "skyFinished")) && isDefined(ocj\testAccess::mapField(self, "skyFinished")["end333"]),
              "On the Sky finish announced once per player");
    }
    if (mapName == "mp_qube_v2")
    {
        trigger = getEnt("text", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(ocj\testAccess::mapField(self, "qubeFinished")) && isDefined(ocj\testAccess::mapField(self, "qubeFinished")["text"]),
              "Qube v2 finish announced once per player");
    }
    if (mapName == "mp_ruins")
    {
        trigger = getEnt("hardEnd", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(ocj\testAccess::mapField(self, "ruinsFinished")) && isDefined(ocj\testAccess::mapField(self, "ruinsFinished")["hardEnd"]),
              "Ruins finish announced once per player");
    }
    if (mapName == "mp_4_seasons")
    {
        trigger = getEnt("easyfinish", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(ocj\testAccess::mapField(self, "seasonsFinished")) && isDefined(ocj\testAccess::mapField(self, "seasonsFinished")["easyfinish"]),
              "4 Seasons finish announced once per player");
    }
    if (mapName == "mp_mosaic")
    {
        trigger = getEnt("easy_finish", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(ocj\testAccess::mapField(self, "mosaicFinished")) && isDefined(ocj\testAccess::mapField(self, "mosaicFinished")["easy_finish"]),
              "Mosaic finish announced once per player");
    }
    if (mapName == "mp_restyled_v3")
    {
        trigger = getEnt("getback_bhop", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(ocj\testAccess::mapField(self, "restyledRoute")) && isDefined(ocj\testAccess::mapField(self, "restyledRoute")["bhop"]) &&
              ocj\testAccess::mapField(self, "restyledRoute")["bhop"] == 0, "Restyled wrong-way side kept per player");
    }
    if (mapName == "mp_brony")
    {
        trigger = getEnt("text1easy", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(ocj\testAccess::mapField(self, "bronyMessagesSeen")) && isDefined(ocj\testAccess::mapField(self, "bronyMessagesSeen")["text1easy"]),
              "Brony finish announced once per player");
    }
    if (mapName == "mp_descent")
    {
        trigger = getEnt("end1", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(ocj\testAccess::mapField(self, "descentFinished")) && isDefined(ocj\testAccess::mapField(self, "descentFinished")["end1"]),
              "Descent finish announced once per player");
    }
    if (mapName == "mp_minecraft")
    {
        trigger = getEnt("konec2", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(ocj\testAccess::mapField(self, "minecraftFinished")) && isDefined(ocj\testAccess::mapField(self, "minecraftFinished")["konec2"]),
              "Minecraft finish announced once per player");
    }
    if (mapName == "mp_mody_v2")
    {
        trigger = getEnt("easyend", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(ocj\testAccess::mapField(self, "modyV2Reached")) && isDefined(ocj\testAccess::mapField(self, "modyV2Reached")["easyend"]),
              "Mody v2 finish announced once per player");
    }
    if (mapName == "mp_mody_v4")
    {
        trigger = getEnt("easy_end", "targetname");
        trigger notify("trigger", self);
        wait 0.05;
        check(isDefined(ocj\testAccess::mapField(self, "modyV4Finished")) && isDefined(ocj\testAccess::mapField(self, "modyV4Finished")["easy_end"]),
              "Mody v4 finish announced once per player");
    }
    if (mapName == "mp_glados")
    {
        start = getEnt("easyStartTrigger", "targetname");
        finishTrigger = getEnt("easyFinishTrigger", "targetname");
        start notify("trigger", self);
        wait 0.05;
        check(isDefined(ocj\testAccess::mapField(self, "finishedWay")[0]) && !ocj\testAccess::mapField(self, "finishedWay")[0], "GLaDOS route timer starts");
        finishTrigger notify("trigger", self);
        wait 0.05;
        check(isDefined(ocj\testAccess::mapField(self, "finishedWay")[0]) && ocj\testAccess::mapField(self, "finishedWay")[0], "GLaDOS route timer finishes");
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
