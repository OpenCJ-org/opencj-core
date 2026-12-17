/// @module ocj\map
/// The OpenCJ mapper API. Map scripts may call these functions, plus the engine
/// functions the mapper API allows. Add `#include ocj\map;` at the top of your map
/// script to call them by name.
///
/// Everything here follows OpenCJ's rules for runs: a player who is spectating,
/// in noclip, editing checkpoints or watching a demo is never moved, and every
/// teleport is treated as a teleport by OpenCJ (speed boosts end, jump statistics
/// do not count the move).

// The cooldown a trigger uses when the map gives none, in seconds. Long enough that
// one touch never fires twice, short enough that a player can use it again at once.
defaultCooldownSeconds()
{
    return 0.5;
}

/// @summary The options of a teleport, filled with the defaults. The three most used options can be given right away.
/// @param cooldownSeconds Optional: sets the cooldownSeconds option.
/// @param keepAngles Optional: sets the keepAngles option.
/// @param message Optional: sets the message option.
/// @returns A struct. Change only the options you need, then pass it on.
/// @option keepAngles false: the player looks where the destination faces. true: the player keeps looking where they looked.
/// @option keepSpeed false: the player arrives standing still. true: the player keeps their speed, turned with the view when keepAngles is false.
/// @option keepOffset false: the player arrives at the destination. true: the player keeps where they were inside the trigger; 20 units left of the trigger's centre arrives 20 units left of the destination.
/// @option requireGround false. true: only players standing on the ground are teleported.
/// @option requireStand false. true: only standing players are teleported, not crouching or lying ones.
/// @option maxGroundSpeed undefined. A number: only players moving slower than this on the ground (units per second) are teleported.
/// @option cooldownSeconds 0.5: how long the same trigger ignores the same player after teleporting them.
/// @option message undefined. Text: shown to the teleported player.
/// @option sound false. true: plays OpenCJ's teleport sound for the teleported player.
/// @example
///     options = ocjTeleportOptions();
///     options.keepAngles = true;
///     ocjTeleporters("teleport1", options);
ocjTeleportOptions(cooldownSeconds, keepAngles, message)
{
    options = spawnStruct();
    options.keepAngles = false;
    options.keepSpeed = false;
    options.keepOffset = false;
    options.requireGround = false;
    options.requireStand = false;
    options.maxGroundSpeed = undefined;
    options.cooldownSeconds = defaultCooldownSeconds();
    options.message = undefined;
    options.sound = false;
    // Set here, not by the caller: OpenCJ's own scripts (and tests) use private field
    // names and could not set these fields themselves.
    if (isDefined(cooldownSeconds))
    {
        options.cooldownSeconds = cooldownSeconds;
    }
    if (isDefined(keepAngles))
    {
        options.keepAngles = keepAngles;
    }
    if (isDefined(message))
    {
        options.message = message;
    }
    return options;
}

/// @summary Makes every trigger with this targetname a teleporter to the entity its target names.
/// @param targetName The triggers' targetname in Radiant.
/// @param options Optional, from ocjTeleportOptions().
/// @example
///     ocjTeleporters("teleport1");
ocjTeleporters(targetName, options)
{
    triggers = getEntArray(targetName, "targetname");
    for (i = 0; i < triggers.size; i++)
    {
        triggers[i] thread ocjTeleporter(undefined, options);
    }
}

/// @summary Makes one trigger a teleporter.
/// @call trigger
/// @param destination Optional: an entity or struct with origin and angles. Without it, the entity the trigger's target names.
/// @param options Optional, from ocjTeleportOptions().
/// @example
///     getEnt("secret_door", "targetname") ocjTeleporter(getEnt("secret_room", "targetname"));
ocjTeleporter(destination, options)
{
    self endon("death");
    if (!isDefined(options))
    {
        options = ocjTeleportOptions();
    }
    for (;;)
    {
        self waittill("trigger", player);
        self ocjTeleportPlayer(player, destination, options);
    }
}

/// @summary From your own trigger loop: teleports a player who touches this trigger, with this trigger's cooldown.
/// @call trigger
/// @param player The player who touched the trigger.
/// @param destination Optional: an entity or struct with origin and angles. Without it, the entity the trigger's target names.
/// @param options Optional, from ocjTeleportOptions().
/// @returns true if the player was teleported, false if a rule refused it.
/// @example
///     self waittill("trigger", player);
///     if (player.hasKey)
///     {
///         self ocjTeleportPlayer(player);
///     }
ocjTeleportPlayer(player, destination, options)
{
    if (!isDefined(player) || !isPlayer(player) || !(player isTouching(self)))
    {
        return false;
    }
    if (!isDefined(options))
    {
        options = ocjTeleportOptions();
    }
    target = destination;
    if (!isDefined(target) && isDefined(self.target))
    {
        // getEnt stops the script when several entities share the name; use the first.
        targets = getEntArray(self.target, "targetname");
        if (targets.size > 0)
        {
            target = targets[0];
        }
    }
    if (!isDefined(target))
    {
        return false;
    }
    return player teleportFromSource(target.origin, target.angles, options, self);
}

/// @summary Teleports the player now, from the map's own logic, for example after a shot or a puzzle.
/// @call player
/// @param destination An entity or struct with origin and angles.
/// @param options Optional, from ocjTeleportOptions(). keepOffset has no trigger here and is ignored.
/// @returns true if the player was teleported, false if a rule refused it.
/// @example
///     attacker ocjTeleport(getEnt("shot_destination", "targetname"));
ocjTeleport(destination, options)
{
    if (!isDefined(destination))
    {
        return false;
    }
    if (!isDefined(options))
    {
        options = ocjTeleportOptions();
    }
    return self teleportFromSource(destination.origin, destination.angles, options, undefined);
}

/// @summary Moves the player by a fixed distance, for example into a copy of the same room.
/// @call player
/// @param offset How far to move the player, as a vector.
/// @param options Optional, from ocjTeleportOptions(). Set keepSpeed and keepAngles to make the move invisible.
/// @returns true if the player was moved, false if a rule refused it.
/// @example
///     options = ocjTeleportOptions();
///     options.keepSpeed = true;
///     options.keepAngles = true;
///     player ocjTeleportBy((0, 2048, 0), options);
ocjTeleportBy(offset, options)
{
    if (!isDefined(offset))
    {
        return false;
    }
    if (!isDefined(options))
    {
        options = ocjTeleportOptions();
    }
    angles = self getPlayerAngles();
    return self teleportFromSource(self.origin + offset, angles, options, undefined);
}

// Shared by every teleport form: gates, cooldown, placement through OpenCJ.
teleportFromSource(origin, angles, options, source)
{
    if (!ocjCanActivate(self) || !self passesTeleportGates(options))
    {
        return false;
    }
    if (isDefined(source) && source ocjIsCoolingDown(self))
    {
        return false;
    }
    destinationOrigin = origin;
    if (isDefined(source) && options.keepOffset)
    {
        destinationOrigin = origin + (self.origin - triggerCentre(source));
    }
    destinationAngles = angles;
    if (!isDefined(destinationAngles) || options.keepAngles)
    {
        destinationAngles = self getPlayerAngles();
    }
    velocity = undefined;
    if (options.keepSpeed)
    {
        velocity = self getVelocity();
        if (!options.keepAngles)
        {
            velocity = turnHorizontally(velocity, destinationAngles[1] - self getPlayerAngles()[1]);
        }
    }
    if (!openCJ\mapApi::teleportPlayer(self, destinationOrigin, destinationAngles, velocity))
    {
        return false;
    }
    if (isDefined(source))
    {
        source ocjStartCooldown(self, options.cooldownSeconds);
    }
    if (isDefined(options.message))
    {
        self iPrintLnBold(options.message);
    }
    if (options.sound)
    {
        openCJ\mapApi::playTeleportSound(self);
    }
    return true;
}

passesTeleportGates(options)
{
    if (options.requireGround && !self isOnGround())
    {
        return false;
    }
    if (options.requireStand && self getStance() != "stand")
    {
        return false;
    }
    if (isDefined(options.maxGroundSpeed))
    {
        velocity = self getVelocity();
        groundSpeed = length((velocity[0], velocity[1], 0));
        if (groundSpeed >= options.maxGroundSpeed)
        {
            return false;
        }
    }
    return true;
}

// The centre of a trigger: a radius trigger's origin, otherwise its brush's centre
// (a brush trigger's own origin is often the world origin).
triggerCentre(trigger)
{
    if (trigger.classname == "trigger_radius")
    {
        return trigger.origin;
    }
    return getBrushModelCenter(trigger);
}

turnHorizontally(velocity, yawDegrees)
{
    cosine = cos(yawDegrees);
    sine = sin(yawDegrees);
    return (velocity[0] * cosine - velocity[1] * sine,
            velocity[0] * sine + velocity[1] * cosine,
            velocity[2]);
}

/// @summary Makes every trigger with this targetname a no-save zone: players cannot save while they touch it. Loading still works.
/// @param targetName The triggers' targetname in Radiant.
/// @example
///     ocjNoSaveZones("lava_area");
ocjNoSaveZones(targetName)
{
    triggers = getEntArray(targetName, "targetname");
    for (i = 0; i < triggers.size; i++)
    {
        triggers[i] ocjNoSaveZone();
    }
}

/// @summary Makes one trigger a no-save zone.
/// @call trigger
ocjNoSaveZone()
{
    openCJ\mapApi::addNoSaveZone(self);
}

/// @summary Makes every trigger with this targetname a load zone: touching it loads the player's last save, like the load key. Use it instead of kill triggers.
/// @param targetName The triggers' targetname in Radiant.
/// @example
///     ocjLoadZones("lava");
ocjLoadZones(targetName)
{
    triggers = getEntArray(targetName, "targetname");
    for (i = 0; i < triggers.size; i++)
    {
        triggers[i] thread ocjLoadZone();
    }
}

/// @summary Makes one trigger a load zone.
/// @call trigger
ocjLoadZone()
{
    self endon("death");
    for (;;)
    {
        self waittill("trigger", player);
        if (!isPlayer(player) || self ocjIsCoolingDown(player))
        {
            continue;
        }
        if (player ocjLoadPosition())
        {
            self ocjStartCooldown(player, defaultCooldownSeconds());
        }
    }
}

/// @summary Loads the player's last save, as if they pressed the load key. Without a save, the player goes back to the start like a normal load.
/// @call player
/// @returns true if the load was requested, false if the player cannot be moved now.
/// @example
///     player ocjLoadPosition();
ocjLoadPosition()
{
    return openCJ\mapApi::requestLoadPosition(self);
}

/// @summary Shows a message to each player who touches a trigger with this targetname.
/// @param targetName The triggers' targetname in Radiant.
/// @param text The message.
/// @param cooldownSeconds Optional: how long a trigger waits before showing the message to the same player again. Default 2.
/// @example
///     ocjMessageZones("hint", "Strafe left here");
ocjMessageZones(targetName, text, cooldownSeconds)
{
    triggers = getEntArray(targetName, "targetname");
    for (i = 0; i < triggers.size; i++)
    {
        triggers[i] thread ocjMessageZone(text, cooldownSeconds);
    }
}

/// @summary Shows a message to each player who touches this trigger.
/// @call trigger
/// @param text The message.
/// @param cooldownSeconds Optional. Default 2.
ocjMessageZone(text, cooldownSeconds)
{
    self endon("death");
    messageCooldownSeconds = 2;
    if (isDefined(cooldownSeconds))
    {
        messageCooldownSeconds = cooldownSeconds;
    }
    for (;;)
    {
        self waittill("trigger", player);
        if (!ocjCanActivate(player) || self ocjIsCoolingDown(player))
        {
            continue;
        }
        self ocjStartCooldown(player, messageCooldownSeconds);
        player iPrintLnBold(text);
    }
}

/// @summary Calls your function each time OpenCJ moves this player back: a position load, respawn, run restart, death, spectating, noclip, a demo or checkpoint editing. Use it to reset the player's map progress, such as a section they entered or a vehicle they fly. Map teleports do not call it. It stays set until you pass undefined.
/// @call player
/// @param function A function of your map script, called as player [[function]](), or undefined.
/// @example
///     player ocjOnPositionLoad(::leaveShortcutSection);
ocjOnPositionLoad(function)
{
    openCJ\mapApi::setPositionLoadHandler(self, function);
}

/// @summary Pushes the player in a direction.
/// @call player
/// @param direction The direction of the push, as a vector.
/// @param speed The push in units per second.
/// @example
///     player ocjKnockback((0, 0, 1), 600);
ocjKnockback(direction, speed)
{
    openCJ\mapApi::knockback(self, direction, speed);
}

/// @summary Pushes the player the way damage with a raised g_knockback did in old maps. The damage counts 30 percent (at most 60), so the push is 0.3 times damage times knockback divided by 250 units per second.
/// @call player
/// @param damage The damage the old map dealt.
/// @param direction The direction of the push, as a vector.
/// @param knockback The value the old map set g_knockback to.
ocjDamageKnockback(damage, direction, knockback)
{
    openCJ\mapApi::damageKnockback(self, damage, direction, knockback);
}

/// @summary Launches the player with repeated damage pushes, like the damage launchers of old maps, without hurting them.
/// @call player
/// @param pulseCount How many pushes.
/// @param direction The direction of the pushes, as angles.
ocjDamageBoost(pulseCount, direction)
{
    openCJ\mapApi::damageBoost(self, pulseCount, direction);
}

/// @summary Speeds the player up while they stay on the ground, for ramps and boost pads. Ends when they leave the ground or load.
/// @call player
/// @param scale How much faster, for example 1.5.
ocjSpeedBoost(scale)
{
    self thread openCJ\mapBoost::start(scale);
}

/// @summary Plays a music track for this player only, if their map music setting is on. For a jukebox or music room; music every player hears uses musicPlay. Switching map music off stops it.
/// @call player
/// @param alias The track's sound alias.
/// @example
///     player ocjPlayMusic("my_map_track1");
ocjPlayMusic(alias)
{
    if (!isPlayer(self))
    {
        return;
    }
    self playMapMusicForPlayer(alias);
}

/// @summary Stops the music ocjPlayMusic plays for this player.
/// @call player
/// @example
///     player ocjStopMusic();
ocjStopMusic()
{
    if (!isPlayer(self))
    {
        return;
    }
    self stopMapMusicForPlayer();
}

/// @summary Turns decals on or off for players whose decal setting is Map, the default. For maps that draw with decals, such as mp_portal's portals; players can still choose Off or On. Call it in main().
/// @param enabled true to draw decals, false to hide them.
/// @example
///     ocjDecals(true);
ocjDecals(enabled)
{
    openCJ\graphics::setMapGraphicsChoice("gfx_decals", enabled);
}

/// @summary Turns specular shine on or off for players whose specular setting is Map. Without this call those players see no specular, so call ocjSpecular(true) in main() for a map made to shine.
/// @param enabled true for the map's specular shine, false for none.
/// @example
///     ocjSpecular(true);
ocjSpecular(enabled)
{
    openCJ\graphics::setMapGraphicsChoice("gfx_specular", enabled);
}

/// @summary Turns dynamic shadows on or off for players whose shadow setting is Map. Without this call those players see none, so call ocjShadows(true) in main() for a map made with them.
/// @param enabled true for the map's dynamic shadows, false for none.
/// @example
///     ocjShadows(true);
ocjShadows(enabled)
{
    openCJ\graphics::setMapGraphicsChoice("gfx_shadows", enabled);
}

/// @summary Shakes this player's screen, and nobody else's.
/// @call player
/// @param strength How strong, as for earthquake(): 0.1 is light, 0.5 strong.
/// @param seconds How long.
/// @example
///     player ocjScreenShake(0.3, 1);
ocjScreenShake(strength, seconds)
{
    if (!isPlayer(self))
    {
        return;
    }
    self shakeScreenForPlayer(strength, seconds);
}

/// @summary Fades this player's screen to black and back, for scares and scene changes. Safe for players sensitive to flashes.
/// @call player
/// @param seconds How long the whole fade lasts.
/// @example
///     player ocjFade(2);
ocjFade(seconds)
{
    self endon("disconnect");
    if (isDefined(self.ocjFadeOverlay))
    {
        self.ocjFadeOverlay destroy();
    }
    fadeSeconds = seconds / 3;
    overlay = newClientHudElem(self);
    overlay.x = 0;
    overlay.y = 0;
    overlay.horzAlign = "fullscreen";
    overlay.vertAlign = "fullscreen";
    overlay.sort = -1;
    overlay.alpha = 0;
    overlay setShader("black", 640, 480);
    self.ocjFadeOverlay = overlay;
    overlay fadeOverTime(fadeSeconds);
    overlay.alpha = 1;
    wait fadeSeconds * 2;
    if (!isDefined(overlay))
    {
        return;
    }
    overlay fadeOverTime(fadeSeconds);
    overlay.alpha = 0;
    wait fadeSeconds;
    if (isDefined(overlay))
    {
        overlay destroy();
    }
}

/// @summary Starts a ride: the player flies or drives a map vehicle. While riding, the player cannot pass checkpoints, finish or save (as in noclip), until they load a position from before the ride. OpenCJ ends the ride when the player loads, respawns, dies, spectates or edits checkpoints: it calls your end function, then gives the player back their model and camera.
/// @call player
/// @param endFunction A function of your map script that removes the vehicle and frees the player, called as player [[endFunction]]().
/// @returns true if the ride started, false if the player cannot ride now.
/// @example
///     if (pilot ocjStartRide(::endFlight))
///     {
///         pilot linkTo(fighter);
///     }
ocjStartRide(endFunction)
{
    return openCJ\mapApi::startRide(self, endFunction);
}

/// @summary Ends the player's ride when your map ends it itself, for example on landing. Your end function is not called; OpenCJ gives the player back their model and camera.
/// @call player
ocjEndRide()
{
    openCJ\mapApi::endRide(self, false);
}

/// @summary Protects moving platforms against players standing inside them and blocking them.
/// @param name The platform's targetname.
/// @param firstIndex Optional: with lastIndex, also protects name + firstIndex up to name + lastIndex.
/// @param lastIndex Optional, see firstIndex.
/// @example
///     ocjProtectMover("lift", 1, 3); // lift, lift1, lift2, lift3
ocjProtectMover(name, firstIndex, lastIndex)
{
    openCJ\mapApi::protectMover(name, firstIndex, lastIndex);
}

/// @summary Whether a player may use a map mechanism now: alive, playing, not in noclip and not watching a demo.
/// @param player The player to check.
ocjCanActivate(player)
{
    return openCJ\mapApi::canActivate(player);
}

/// @summary Whether this trigger still ignores the player after ocjStartCooldown.
/// @call trigger
/// @param player The player.
ocjIsCoolingDown(player)
{
    if (!isDefined(player.ocjCooldowns) || !isDefined(self.ocjCooldownId))
    {
        return false;
    }
    cooldown = player.ocjCooldowns[self getEntityNumber()];
    if (!isDefined(cooldown) || cooldown.triggerId != self.ocjCooldownId)
    {
        return false;
    }
    return getTime() < cooldown.untilMs;
}

/// @summary Makes this trigger ignore the player for a time.
/// @call trigger
/// @param player The player.
/// @param seconds How long.
ocjStartCooldown(player, seconds)
{
    if (!isDefined(player.ocjCooldowns))
    {
        player.ocjCooldowns = [];
    }
    // Entity numbers are reused after deletion; the id tells trigger lifetimes apart.
    if (!isDefined(self.ocjCooldownId))
    {
        if (!isDefined(level.ocjNextCooldownId))
        {
            level.ocjNextCooldownId = 0;
        }
        level.ocjNextCooldownId++;
        self.ocjCooldownId = level.ocjNextCooldownId;
    }
    cooldown = spawnStruct();
    cooldown.triggerId = self.ocjCooldownId;
    cooldown.untilMs = getTime() + int(seconds * 1000);
    player.ocjCooldowns[self getEntityNumber()] = cooldown;
}

// Called by OpenCJ's game mode before the map's main(), while assets can still be
// precached. Provides the level fields stock CoD4 game modes give map scripts: this
// module compiles with the map scripts' field names, and OpenCJ's own copies are
// private, so a map changing these cannot mislead OpenCJ. Also precaches what the
// ocj functions draw.
prepareMapScripts()
{
    level.script = toLower(getDvar("mapname"));
    // Read by CoD4's stock HUD helpers (_hud, _hud_message), which OpenCJ starts.
    level.splitscreen = false;
    // ocjFade's overlay.
    precacheShader("black");
}

// Called by OpenCJ at map start: triggers named ocj_teleport, ocj_nosave, ocj_load
// and ocj_message work without any map script.
setupNamedTriggers()
{
    teleporters = getEntArray("ocj_teleport", "targetname");
    for (i = 0; i < teleporters.size; i++)
    {
        teleporters[i] thread ocjTeleporter(undefined, teleportOptionsFromKeys(teleporters[i]));
    }
    ocjNoSaveZones("ocj_nosave");
    ocjLoadZones("ocj_load");
    messages = getEntArray("ocj_message", "targetname");
    for (i = 0; i < messages.size; i++)
    {
        if (isDefined(messages[i].script_noteworthy))
        {
            messages[i] thread ocjMessageZone(messages[i].script_noteworthy);
        }
    }
}

// Reads teleport options from a trigger's script_noteworthy, for example
// "keepangles keepspeed maxspeed=286 cooldown=0.1".
teleportOptionsFromKeys(trigger)
{
    options = ocjTeleportOptions();
    if (!isDefined(trigger.script_noteworthy))
    {
        return options;
    }
    words = strTok(trigger.script_noteworthy, " ");
    for (i = 0; i < words.size; i++)
    {
        parts = strTok(words[i], "=");
        // A word that is only "=", as in "cooldown = 0.1", has no key.
        if (parts.size == 0)
        {
            continue;
        }
        key = toLower(parts[0]);
        switch (key)
        {
            case "keepangles":
                options.keepAngles = true;
                break;
            case "keepspeed":
                options.keepSpeed = true;
                break;
            case "keepoffset":
                options.keepOffset = true;
                break;
            case "ground":
                options.requireGround = true;
                break;
            case "stand":
                options.requireStand = true;
                break;
            case "sound":
                options.sound = true;
                break;
            case "maxspeed":
                if (parts.size > 1)
                {
                    options.maxGroundSpeed = float(parts[1]);
                }
                break;
            case "cooldown":
                if (parts.size > 1)
                {
                    options.cooldownSeconds = float(parts[1]);
                }
                break;
        }
    }
    return options;
}
