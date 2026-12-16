main()
{
    level.ownershipChecks = 0;
    level.ownershipFailures = 0;
    wait 1;
    first = addTestClient();
    second = addTestClient();
    wait 0.3;
    check(isDefined(first) && isDefined(second), "two isolated clients connected");
    if (!isDefined(first) || !isDefined(second))
    {
        finish();
        return;
    }
    first preparePlayer((0, 0, 5000));
    second preparePlayer((100, 0, 5000));
    checkCooldownOwnership(first, second);
    checkHintOwnership(first, second);
    checkMapTeleporter(first, second);
    mapName = getDvar("mapname");
    if (mapName == "mp_palm_v3")
    {
        checkPalmFinishes(first, second);
        checkRotations(8);
        checkRotations(2);
    }
    if (mapName == "mp_phoenix" || mapName == "mp_race")
    {
        checkRotations();
    }
    if (mapName == "mp_phoenix")
    {
        checkPhoenixPad(first, second);
    }
    if (mapName == "mp_qube_v3")
    {
        checkReconnect(second);
    }
    if (mapName == "mp_race")
    {
        checkSharedDoor(first, second);
    }
    finish();
}

preparePlayer(origin)
{
    self botStop();
    self.sessionTeam = "allies";
    self.sessionState = "playing";
    self.pers["team"] = "allies";
    self spawn(origin, (0, 0, 0));
    self.maxhealth = 100;
    self.health = 100;
    self.noclip = false;
    self.playingDemo = false;
    self.testHintCount = 0;
    ocj\testAccess::clearCooldowns(self);
}

// Real native placement with independent player and trigger identities.
checkCooldownOwnership(first, second)
{
    start = (0, 0, 5000);
    trigger = spawn("trigger_radius", start, 0, 150, 150);
    otherTrigger = spawn("trigger_radius", start, 0, 150, 150);
    destination = spawn("script_origin", start + (1000, 0, 0));
    destination.angles = (0, 180, 0);
    first setOriginAndAngles(start, (0, 0, 0));
    second setOriginAndAngles(start + (50, 0, 0), (0, 0, 0));
    check(trigger ocj\map::ocjTeleportPlayer(first, destination, ocj\map::ocjTeleportOptions(0.5, false, undefined)),
          "first player starts cooldown");
    check(trigger ocj\map::ocjTeleportPlayer(second, destination, ocj\map::ocjTeleportOptions(0.5, false, undefined)),
          "second player uses same trigger during first cooldown");
    first setOriginAndAngles(start, (0, 0, 0));
    check(!(trigger ocj\map::ocjTeleportPlayer(first, destination, ocj\map::ocjTeleportOptions(0.5, false, undefined))),
          "same player cannot repeat before expiry");
    check(otherTrigger ocj\map::ocjTeleportPlayer(first, destination, ocj\map::ocjTeleportOptions(0.5, false, undefined)),
          "one trigger does not consume another trigger's cooldown");
    wait 0.55;
    first setOriginAndAngles(start, (0, 0, 0));
    check(trigger ocj\map::ocjTeleportPlayer(first, destination, ocj\map::ocjTeleportOptions(0.5, false, undefined)),
          "same player can use trigger after expiry");
    ocj\testAccess::clearCooldowns(first);
    first setOriginAndAngles(start, (0, 0, 0));
    check(!(trigger ocj\map::ocjTeleportPlayer(first, undefined, ocj\map::ocjTeleportOptions(0.5, false, undefined))),
          "missing destination rejected");
    check(!(trigger ocj\map::ocjIsCoolingDown(first)),
          "invalid destination consumes no cooldown");
    first.noclip = true;
    check(!(trigger ocj\map::ocjTeleportPlayer(first, destination, ocj\map::ocjTeleportOptions(0.5, false, undefined))),
          "map teleport does not interrupt noclip");
    first.noclip = false;
    first.playingDemo = true;
    check(!(trigger ocj\map::ocjTeleportPlayer(first, destination, ocj\map::ocjTeleportOptions(0.5, false, undefined))),
          "map teleport does not interrupt demo playback");
    first.playingDemo = false;
    check(!(trigger ocj\map::ocjIsCoolingDown(first)),
          "excluded modes consume no cooldown");
    trigger ocj\map::ocjStartCooldown(second, 5);
    oldSlot = trigger getEntityNumber();
    oldCooldown = ocj\testAccess::cooldownEntry(second, oldSlot);
    trigger delete();
    replacement = spawn("trigger_radius", start, 0, 150, 150);
    // Reproduce a recycled slot with its previous lifetime entry still present.
    ocj\testAccess::setCooldownEntry(second, replacement getEntityNumber(), oldCooldown);
    second setOriginAndAngles(start, (0, 0, 0));
    check(replacement ocj\map::ocjTeleportPlayer(second, destination, ocj\map::ocjTeleportOptions(5, false, undefined)),
          "stale slot entry cannot block a new trigger");
    replacement delete();
    otherTrigger delete();
    destination delete();
}

checkHintOwnership(first, second)
{
    trigger = spawn("trigger_radius", (0, 0, 10000), 0, 50, 50);
    trigger thread ocj\map::ocjMessageZone("Fixture hint", 0.5);
    first.testHintCount = 0;
    second.testHintCount = 0;
    wait 0.05;
    // Separate engine dispatches while both events remain inside one cooldown.
    trigger notify("trigger", first);
    wait 0.05;
    trigger notify("trigger", second);
    wait 0.05;
    check(first.testHintCount == 1 && second.testHintCount == 1,
          "both players receive hints within one cooldown: " + first.testHintCount + "/" + second.testHintCount);
    trigger notify("trigger", first);
    wait 0.05;
    check(first.testHintCount == 1, "repeat hint is suppressed only for its player");
    actor = spawn("script_origin", (0, 0, 10000));
    trigger notify("trigger", actor);
    wait 0.05;
    actor delete();
    trigger delete();
}

// Observation hook replaces only the message sink in this fixture's private copy.
recordHint(message)
{
    self.testHintCount++;
    self iPrintLnBold(message);
}

checkMapTeleporter(first, second)
{
    mapName = getDvar("mapname");
    name = "enter";
    if (mapName == "mp_palm_v3" || mapName == "mp_qube_v3")
    {
        name = "entrance";
    }
    if (mapName == "mp_phoenix" || mapName == "mp_sunset_v2")
    {
        name = "teleport";
    }
    if (mapName == "mp_rift")
    {
        name = "easy_tp";
    }
    triggers = getEntArray(name, "targetname");
    check(triggers.size > 0, "original teleport trigger exists");
    if (!triggers.size)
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
    ocj\testAccess::clearCooldowns(first);
    ocj\testAccess::clearCooldowns(second);
    origin = getBrushModelCenter(trigger);
    first setOriginAndAngles(origin, (0, 0, 0));
    second setOriginAndAngles(origin, (0, 0, 0));
    trigger notify("trigger", first);
    trigger notify("trigger", second);
    wait 0.05;
    check(distance(first.origin, destination.origin) < 32,
          "first player uses installed map teleporter");
    check(distance(second.origin, destination.origin) < 32,
          "second player uses installed map teleporter in same frame");
    first setOriginAndAngles((0, 0, 5000), (0, 0, 0));
    second setOriginAndAngles((100, 0, 5000), (0, 0, 0));
}

checkPalmFinishes(first, second)
{
    noRoutes = [];
    ocj\testAccess::setMapField(first, "finishedRoutes", noRoutes);
    ocj\testAccess::setMapField(second, "finishedRoutes", noRoutes);
    triggers = getEntArray("end", "targetname");
    for (i = 0; i < triggers.size; i++)
    {
        trigger = triggers[i];
        trigger notify("trigger", first);
        wait 0.05;
        trigger notify("trigger", second);
        wait 0.05;
        route = trigger.script_noteworthy;
        check(isDefined(ocj\testAccess::mapField(first, "finishedRoutes")[route]) && isDefined(ocj\testAccess::mapField(second, "finishedRoutes")[route]),
              "both players finish Palm route: " + route);
    }
}

// Compare current map loops against the shipped command cadence across wraparound.
checkRotations(palmDuration)
{
    mapName = getDvar("mapname");
    duration = 5;
    oldCadence = 0.5;
    amount = 360;
    if (mapName == "mp_palm_v3")
    {
        duration = palmDuration;
        oldCadence = 0.05;
        amount = -360;
    }
    if (mapName == "mp_race")
    {
        duration = 10;
        oldCadence = 9;
    }
    original = spawn("script_model", (0, 0, 10000));
    candidate = spawn("script_model", (0, 0, 10000));
    original.angles = (0, 0, 0);
    candidate.angles = (0, 0, 0);
    original thread originalRotation(amount, duration, oldCadence);
    candidate thread currentRotation(mapName, amount, duration);
    maxError = 0;
    sampleSeconds = 0.05;
    for (i = 0; i < int((duration + 0.5) / sampleSeconds); i++)
    {
        wait sampleSeconds;
        difference = abs(original.angles[1] - candidate.angles[1]);
        while (difference >= 360)
        {
            difference -= 360;
        }
        if (difference > 180)
        {
            difference = 360 - difference;
        }
        if (difference > maxError)
        {
            maxError = difference;
        }
    }
    check(maxError < 0.1, "rotation trajectory retained; max yaw error=" + maxError);
    original notify("ownership_done");
    candidate notify("ownership_done");
    original delete();
    candidate delete();
}

originalRotation(amount, duration, cadence)
{
    self endon("ownership_done");
    for (;;)
    {
        self rotateYaw(amount, duration);
        wait cadence;
    }
}

currentRotation(mapName, amount, duration)
{
    self endon("ownership_done");
    if (mapName == "mp_phoenix")
    {
        maps\mp\mp_phoenix::spin();
    }
    else if (mapName == "mp_palm_v3")
    {
        maps\mp\mp_palm_v3\motion::rotate(amount, duration, "yaw");
    }
    else
    {
        maps\mp\mp_race::rotateBrush();
    }
}

checkPhoenixPad(first, second)
{
    origin = (0, 0, 10000);
    trigger = spawn("trigger_radius", origin, 0, 150, 150);
    first preparePlayer(origin);
    second preparePlayer(origin + (50, 0, 0));
    check(!(trigger maps\mp\mp_phoenix::activateJumpPad(first, 6, (-90, 0, 0), true)),
          "airborne pad touch is rejected when ground contact is required");
    check(!(trigger ocj\map::ocjIsCoolingDown(first)),
          "airborne rejection does not consume pad cooldown");
    check(trigger maps\mp\mp_phoenix::activateJumpPad(first, 6, (-90, 0, 0), false),
          "eligible first player receives real pad impulse");
    check(trigger maps\mp\mp_phoenix::activateJumpPad(second, 6, (-90, 0, 0), false),
          "eligible second player receives real pad impulse in same frame");
    check(!(trigger maps\mp\mp_phoenix::activateJumpPad(first, 6, (-90, 0, 0), false)),
          "repeat pad activation is suppressed for its player");
    check((first getVelocity())[2] > 0 && (second getVelocity())[2] > 0,
          "both pad activations apply native upward velocity");
    trigger delete();
}

checkReconnect(player)
{
    trigger = spawn("trigger_radius", (0, 0, 10000), 0, 150, 150);
    trigger ocj\map::ocjStartCooldown(player, 30);
    slot = player getEntityNumber();
    kick(slot);
    wait 0.3;
    replacement = addTestClient();
    wait 0.3;
    check(isDefined(replacement), "replacement client reconnects");
    if (isDefined(replacement))
    {
        check(replacement getEntityNumber() == slot, "reconnect reuses the client slot");
        check(!ocj\testAccess::hasCooldowns(replacement), "reconnect inherits no cooldown state");
    }
    trigger delete();
}

checkSharedDoor(first, second)
{
    ocj\testAccess::giveDoorKeys(first, 5);
    ocj\testAccess::giveDoorKeys(second, 5);
    door = getEnt("keydoor", "targetname");
    trigger = getEnt("keydoortrig", "targetname");
    closed = door.origin;
    trigger notify("trigger", first);
    trigger notify("trigger", second);
    wait 2.1;
    check(abs(door.origin[2] - (closed[2] - 180)) < 1,
          "shared door moves once for concurrent players");
    wait 4.1;
    check(distance(door.origin, closed) < 1, "shared door completes one serialized cycle");
}

check(passed, message)
{
    level.ownershipChecks++;
    if (!passed)
    {
        level.ownershipFailures++;
    }
    printf("MAP OWNERSHIP " + passed + ": " + message + "\n");
}

finish()
{
    printf("MAP OWNERSHIP COMPLETE failures=" + level.ownershipFailures +
           " checks=" + level.ownershipChecks + "\n");
}
