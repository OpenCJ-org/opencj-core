// Opt-in player actions. The legacy helper remains unchanged for excluded maps.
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
    if (isDefined(player.noclip) && player.noclip)
    {
        return false;
    }
    return !(player openCJ\demos::isPlayingDemo());
}

// One entry per encountered entity slot; player fields disappear on disconnect.
isCoolingDown(player)
{
    if (!isDefined(player.mapTriggerCooldowns) || !isDefined(self.mapTriggerCooldownId))
    {
        return false;
    }
    triggerNumber = self getEntityNumber();
    cooldown = player.mapTriggerCooldowns[triggerNumber];
    if (!isDefined(cooldown) || cooldown.triggerId != self.mapTriggerCooldownId)
    {
        return false;
    }
    return getTime() < cooldown.untilMs;
}

startCooldown(player, seconds)
{
    if (!isDefined(player.mapTriggerCooldowns))
    {
        player.mapTriggerCooldowns = [];
    }
    // Entity numbers can be reused after deletion. Distinguish trigger lifetimes.
    if (!isDefined(self.mapTriggerCooldownId))
    {
        if (!isDefined(level.nextMapTriggerCooldownId))
        {
            level.nextMapTriggerCooldownId = 0;
        }
        level.nextMapTriggerCooldownId++;
        self.mapTriggerCooldownId = level.nextMapTriggerCooldownId;
    }
    triggerNumber = self getEntityNumber();
    cooldown = spawnStruct();
    cooldown.triggerId = self.mapTriggerCooldownId;
    cooldown.untilMs = getTime() + int(seconds * 1000);
    player.mapTriggerCooldowns[triggerNumber] = cooldown;
}

// No yield or queued relocation: invalid contacts never consume the cooldown.
teleportPlayer(player, cooldownSeconds, preserveAngles, destination)
{
    if (!canActivate(player) || isCoolingDown(player))
    {
        return false;
    }
    if (!(player isTouching(self)))
    {
        return false;
    }
    if (!isDefined(destination) && isDefined(self.target))
    {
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
    player openCJ\mapBoost::cancel();
    player setOriginAndAngles(destination.origin, angles);
    startCooldown(player, cooldownSeconds);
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
        if (teleportPlayer(player, cooldownSeconds, preserveAngles, destination) && isDefined(message))
        {
            player iPrintLnBold(message);
        }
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

// These are map hints for the touching player, not a player-to-player PM system.
messageLoop(message, cooldownSeconds)
{
    for (;;)
    {
        self waittill("trigger", player);
        if (!canActivate(player) || isCoolingDown(player))
        {
            continue;
        }
        startCooldown(player, cooldownSeconds);
        player iPrintLnBold(message);
    }
}
