// Shared safety boundary for opt-in map overrides. Route geometry stays map-owned.
isPlayerActor(player)
{
    return isDefined(player) && isPlayer(player);
}

// Validate contact and resolve placement without yielding, so a later load wins.
teleportPlayer(player, destination, preserveAngles)
{
    if (!isPlayerActor(player) || !isAlive(player) || !(player isTouching(self)))
    {
        return false;
    }
    if (!isDefined(destination))
    {
        if (!isDefined(self.target))
        {
            return false;
        }
        destination = getEnt(self.target, "targetname");
    }
    if (!isDefined(destination))
    {
        return false;
    }
    angles = destination.angles;
    if (isDefined(preserveAngles) && preserveAngles)
    {
        angles = player getPlayerAngles();
    }
    // Native placement unlinks and clears jump, sprint and carried velocity.
    player setOriginAndAngles(destination.origin, angles);
    return true;
}

teleports(targetName, cooldownSeconds, preserveAngles, message)
{
    triggers = getEntArray(targetName, "targetname");
    for (i = 0; i < triggers.size; i++)
    {
        triggers[i] thread transporter(cooldownSeconds, preserveAngles, message);
    }
}

transporter(cooldownSeconds, preserveAngles, message, destination)
{
    if (!isDefined(self))
    {
        return;
    }
    for (;;)
    {
        self waittill("trigger", player);
        if (teleportPlayer(player, destination, preserveAngles) && isDefined(message))
        {
            player iPrintLnBold(message);
        }
        wait cooldownSeconds;
    }
}

messageTriggers(targetName, message, cooldownSeconds)
{
    triggers = getEntArray(targetName, "targetname");
    for (i = 0; i < triggers.size; i++)
    {
        triggers[i] thread messageLoop(message, cooldownSeconds);
    }
}

messageLoop(message, cooldownSeconds)
{
    for (;;)
    {
        self waittill("trigger", player);
        if (!isPlayerActor(player))
        {
            continue;
        }
        player iPrintLnBold(message);
        wait cooldownSeconds;
    }
}

// Damage is only an impulse mechanism here, not a permanent health reward.
damageBoost(pulseCount, direction)
{
    originalHealth = self.health;
    originalMaxHealth = self.maxhealth;
    boostHealthReserve = 1000000;
    for (i = 0; i < pulseCount; i++)
    {
        self.health = boostHealthReserve;
        self.maxhealth = boostHealthReserve;
        self finishPlayerDamage(self, self, 160, 0, "MOD_UNKNOWN", "bounce",
                                self.origin, anglesToForward(direction), "none", 0);
    }
    self.maxhealth = originalMaxHealth;
    self.health = originalHealth;
}
