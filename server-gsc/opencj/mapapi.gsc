// OpenCJ's side of the mapper API. Map scripts cannot call this file (the engine
// refuses references from map scripts to OpenCJ's scripts); they call ocj\map, which
// calls these functions. State that decides runs and saves stays here, under
// OpenCJ's private field names.

// The sound OpenCJ plays for ocjTeleport's sound option. Nothing plays while the
// client mod does not ship it.
teleportSoundAlias()
{
    return "opencj_teleport";
}

// pm_flags bit that keeps a pushed player from ground friction for pm_time ms
// (PMF_TIME_KNOCKBACK, see iw3xo movement.cpp).
timeKnockbackFlag()
{
    return 256;
}

canActivate(player)
{
    if (!isDefined(player) || !isPlayer(player) || !isAlive(player))
    {
        return false;
    }
    if (player.sessionState != "playing")
    {
        return false;
    }
    if (player openCJ\noclip::hasNoclip())
    {
        return false;
    }
    return !(player openCJ\demos::isPlayingDemo());
}

// Whether a map may move this player now. Checkpoint editing (outside a dry run)
// and the end of the map also forbid it, unlike using a map mechanism such as a door.
canMapMovePlayer(player)
{
    if (!canActivate(player))
    {
        return false;
    }
    // A dry run follows the route as a run does, so map teleports move the player.
    if (player openCJ\checkpointCreation::isEditing() &&
        !player openCJ\checkpointCreation::isTesting())
    {
        return false;
    }
    return !openCJ\events\onMapEnded::hasMapEnded();
}

// Places a player for a map teleport in the same frame: no yield, so a later load
// always wins. Speed boosts end and the jump in progress is reported as it was,
// as for a position load. Returns false when the player may not be moved.
teleportPlayer(player, origin, angles, velocity)
{
    if (!canMapMovePlayer(player))
    {
        return false;
    }
    // Only the boost: a map teleport is not a travel boundary, so the map's own
    // position-load handler keeps its state (mp_toxic's return teleport needs that).
    player openCJ\mapBoost::cancelBoost();
    player openCJ\jumpStats::onLoadPosition();
    // Native placement unlinks and clears jump, sprint and carried velocity.
    player setOriginAndAngles(origin, angles);
    player openCJ\checkpointTrigger::noteMapMove();
    if (isDefined(velocity))
    {
        player setVelocity(velocity);
    }
    return true;
}

playTeleportSound(player)
{
    if (soundExists(teleportSoundAlias()))
    {
        player playLocalSound(teleportSoundAlias());
    }
}

// Queues a position load like the load key, so it runs inside the game frame.
requestLoadPosition(player)
{
    if (!canMapMovePlayer(player))
    {
        return false;
    }
    player openCJ\events\eventHandler::onLoadPositionRequest(0);
    return true;
}

addNoSaveZone(trigger)
{
    if (!isDefined(trigger))
    {
        return;
    }
    if (!isDefined(level.mapNoSaveZones))
    {
        level.mapNoSaveZones = [];
    }
    level.mapNoSaveZones[level.mapNoSaveZones.size] = trigger;
}

isInNoSaveZone()
{
    if (!isDefined(level.mapNoSaveZones))
    {
        return false;
    }
    for (i = 0; i < level.mapNoSaveZones.size; i++)
    {
        zone = level.mapNoSaveZones[i];
        if (isDefined(zone) && self isTouching(zone))
        {
            return true;
        }
    }
    return false;
}

// The map's handler for this player's next travel boundary (openCJ\mapBoost::cancel
// calls it). Stored under OpenCJ's private field name: a map can only set it here.
setPositionLoadHandler(player, function)
{
    player.mapPositionLoadHandler = function;
}

// Called at OpenCJ's travel boundary: a ride ends, then the map's handler runs. The
// handler stays set until the map clears it, as the cleaned map scripts expect. Map
// callbacks run under map rules, whoever calls them.
runPositionLoadHandler()
{
    endRide(self, true);
    if (!isDefined(self.mapPositionLoadHandler))
    {
        return;
    }
    self [[self.mapPositionLoadHandler]]();
}

// A map vehicle ride. The run pauses like noclip (openCJ\cheating): a load from before
// the ride makes it eligible again, as it does after noclip.
startRide(player, endFunction)
{
    if (!canMapMovePlayer(player) || isDefined(player.mapRideEnd) || !isDefined(endFunction))
    {
        return false;
    }
    player openCJ\cheating::setCheating(true);
    player.mapRideEnd = endFunction;
    return true;
}

// Ends a ride. At a travel boundary OpenCJ calls the map's end function first; when
// the map ends the ride itself it has already cleaned up. Cleared before the call, so
// an end function that ends the ride again does nothing.
endRide(player, callMapEnd)
{
    if (!isDefined(player.mapRideEnd))
    {
        return;
    }
    endFunction = player.mapRideEnd;
    player.mapRideEnd = undefined;
    if (callMapEnd)
    {
        player [[endFunction]]();
    }
    player openCJ\playerModels::setPlayerModel();
    player openCJ\camera::apply();
}

// A push of speed units per second. The knockback time follows the engine's damage
// push: the engine pushes damage x g_knockback / 250 (4 x damage at the default
// 1000) and keeps friction off for 2 x damage ms, between 50 and 200.
knockback(player, direction, speed)
{
    player addVelocity(vectorScale(vectorNormalize(direction), speed));
    setKnockbackTime(player, int(speed / 2));
}

// The push of old maps that raised g_knockback and then damaged the player. Health
// is not changed.
damageKnockback(player, damage, direction, knockbackValue)
{
    // Stance is not taken into account; players who always crouch get the same push.
    // As in the engine, damage and the scaled damage are whole numbers, and a hit
    // without damage or with a scaled damage of 0 pushes nothing.
    damage = int(damage);
    if (damage <= 0)
    {
        return;
    }
    scaledDamage = int(damage * 0.3);
    if (scaledDamage > 60)
    {
        scaledDamage = 60;
    }
    if (scaledDamage == 0)
    {
        return;
    }
    speed = scaledDamage * knockbackValue / 250.0;
    player addVelocity(vectorScale(vectorNormalize(direction), speed));
    // pm_time counts whole milliseconds and setPMFlags refuses a fraction.
    setKnockbackTime(player, int(2 * scaledDamage));
}

setKnockbackTime(player, timeMs)
{
    if (player getPMTime() != 0)
    {
        return;
    }
    minimumTimeMs = 50;
    maximumTimeMs = 200;
    if (timeMs < minimumTimeMs)
    {
        timeMs = minimumTimeMs;
    }
    if (timeMs > maximumTimeMs)
    {
        timeMs = maximumTimeMs;
    }
    player setPMFlags(player getPMFlags() | timeKnockbackFlag(), timeMs);
}

// Damage is only an impulse mechanism here, not a permanent health reward.
damageBoost(player, pulseCount, direction)
{
    originalHealth = player.health;
    originalMaxHealth = player.maxhealth;
    boostHealthReserve = 1000000;
    for (i = 0; i < pulseCount; i++)
    {
        player.health = boostHealthReserve;
        player.maxhealth = boostHealthReserve;
        player finishPlayerDamage(player, player, 160, 0, "MOD_UNKNOWN", "bounce",
                                  player.origin, anglesToForward(direction), "none", 0);
    }
    player.maxhealth = originalMaxHealth;
    player.health = originalHealth;
}

// Protects name and, with indexes, name + firstIndex up to name + lastIndex.
protectMover(name, firstIndex, lastIndex)
{
    openCJ\cheating::addProtectedMovingPlatform(name);
    if (!isDefined(firstIndex) || !isDefined(lastIndex))
    {
        return;
    }
    for (i = firstIndex; i <= lastIndex; i++)
    {
        openCJ\cheating::addProtectedMovingPlatform(name + i);
    }
}

// Every frame for a playing player: tells the engine whether map scripts may move
// the player now, and treats a move an old map script made itself (setOrigin and
// similar) as a teleport, like ocj teleports do.
whileAlive()
{
    self setMapMovementAllowed(canMapMovePlayer(self));
    // A map may change its movement settings at any time, for example in one area.
    if (!isDefined(self.mapMovementSpeed) || self.mapMovementSpeed != mapSpeed())
    {
        self openCJ\speedMode::applySpeedMode();
    }
    if (!isDefined(self.mapMovementGravity) || self.mapMovementGravity != mapGravity())
    {
        self applyMapGravity();
    }
    movedByMap = self takeMapMovedFlag();
    if (movedByMap)
    {
        self openCJ\mapBoost::cancelBoost();
        self openCJ\jumpStats::onLoadPosition();
    }
    self openCJ\checkpointTrigger::afterMapMoveCheck(movedByMap);
}

// Every frame for a spectator: map scripts may not move spectators.
whileSpectating()
{
    self setMapMovementAllowed(false);
}

// The map's movement settings: g_speed and g_gravity from the map's own dvar store,
// applied to each player together with OpenCJ's own modes. A map that sets none, or a
// value OpenCJ does not accept, gets the server's own.
mapSpeed()
{
    return mapMovementValue("g_speed", level.speedMode["normal"], level.speedMode["minspeed"],
                            level.speedMode["maxspeed"]);
}

mapGravity()
{
    // The range the engine's setGravity accepts.
    return mapMovementValue("g_gravity", getDvarInt("g_gravity"), 1, 50000);
}

mapMovementValue(name, serverValue, minValue, maxValue)
{
    stored = getMapDvar(name);
    if (!isDefined(stored) || !isValidFloat(stored))
    {
        return serverValue;
    }
    value = int(float(stored));
    if (value < minValue || value > maxValue)
    {
        return serverValue;
    }
    return value;
}

// Called by speed mode with the speed it applies, so a change of the map's speed is
// noticed.
rememberMapSpeed()
{
    self.mapMovementSpeed = mapSpeed();
}

// The engine gives every spawning player the server's gravity.
applyMapGravity()
{
    self.mapMovementGravity = mapGravity();
    if (self.mapMovementGravity >= 1)
    {
        self setGravity(self.mapMovementGravity);
    }
}
