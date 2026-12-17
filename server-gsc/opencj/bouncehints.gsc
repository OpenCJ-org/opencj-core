#include openCJ\util;

// Bounce hints: a small floating icon at each bounce spot that the jump into the
// player's next checkpoint should use. Route editors place the spots on the
// landing checkpoint with !cp bounce. Guidance only: nothing checks that a run
// used the bounce. Each icon is a world-space waypoint sprite in the route's
// color, created only while it is shown, so players without a bounce ahead use
// no HUD element for it. The checkpoint icon events refresh the hints too.

onInit()
{
    level.bounceHintShader = "opencj_bounce_hint";
    // A checkpoint keeps at most this many spots, and a route split shows the
    // spots of every next checkpoint: cap the HUD elements one player can use.
    level.maxBounceHints = 4;
    // Lift the icon off the face so it does not sink into the slope.
    level.bounceHintLiftUnits = 8;
    // Size in world units: up close the icon shrinks with distance like a real
    // object, about half a player's width. Beyond the distance where that size
    // would look smaller than at bounceHintFullSizeDistanceUnits, it grows again,
    // so far away it keeps that apparent size instead of vanishing.
    level.bounceHintSizeUnits = 16;
    level.bounceHintFullSizeDistanceUnits = 1000;
    level.bounceHintResizeIntervalSeconds = 0.1;
    if (getCodVersion() != 4)
    {
        return;
    }
    precacheShader(level.bounceHintShader);
    openCJ\settings::addSettingBool("bouncehints", true,
        "Show where the jump to your next checkpoint should bounce. Usage: !bouncehints [on/off]",
        ::_onSetting);
}

onPlayerConnect()
{
    self.bounceHints_huds = [];
}

onRunCreated()
{
    // The checkpoint-change callback shows the new run's hints after its graph is ready.
    self hideBounceHints();
}

onRunStopped()
{
    self hideBounceHints();
}

onSpawnSpectator()
{
    self hideBounceHints();
}

onPlayerKilled()
{
    self hideBounceHints();
}

onRunFinished()
{
    self hideBounceHints();
}

onCheckpointsChanged()
{
    self showBounceHints();
}

showBounceHints()
{
    if (getCodVersion() != 4 || !isDefined(self.bounceHints_huds))
    {
        return;
    }
    spots = self _nextBounceSpots();
    for (i = 0; i < spots.size; i++)
    {
        if (i >= self.bounceHints_huds.size)
        {
            self.bounceHints_huds[i] = self _createHintHud();
        }
        hud = self.bounceHints_huds[i];
        hud.bounceHintSizeUnits = level.bounceHintSizeUnits;
        hud _setHintShader(hud.bounceHintSizeUnits);
        hud.color = spots[i].color;
        hud.alpha = 1;
        position = spots[i].origin + vectorScale(spots[i].normal, level.bounceHintLiftUnits);
        hud.x = position[0];
        hud.y = position[1];
        hud.z = position[2];
    }
    self _removeHintsFrom(spots.size);
    if (spots.size > 0)
    {
        self thread _keepApparentSize();
    }
}

// Grow far icons so they never look smaller than at the full size distance.
// Sizes are whole units, so a HUD update is sent only when one changes.
_keepApparentSize()
{
    self endon("disconnect");
    self notify("bounce_hints_resize");
    self endon("bounce_hints_resize");
    unitsPerDistance = level.bounceHintSizeUnits / level.bounceHintFullSizeDistanceUnits;
    while (isDefined(self.bounceHints_huds) && self.bounceHints_huds.size > 0)
    {
        eyePosition = self getEyePos();
        for (i = 0; i < self.bounceHints_huds.size; i++)
        {
            hud = self.bounceHints_huds[i];
            iconDistance = distance(eyePosition, (hud.x, hud.y, hud.z));
            sizeUnits = int(max(level.bounceHintSizeUnits, iconDistance * unitsPerDistance) + 0.5);
            if (sizeUnits != hud.bounceHintSizeUnits)
            {
                hud.bounceHintSizeUnits = sizeUnits;
                hud _setHintShader(sizeUnits);
            }
        }
        wait level.bounceHintResizeIntervalSeconds;
    }
}

hideBounceHints()
{
    self notify("bounce_hints_resize");
    if (isDefined(self.bounceHints_huds))
    {
        self _removeHintsFrom(0);
    }
}

// The spots of the jumps into the player's next checkpoints, with each
// checkpoint's route color; empty when hints are off or no run is in play.
_nextBounceSpots()
{
    spots = [];
    // Undefined until the player's settings exist; tutorial mode shows the hints anyway.
    enabled = self openCJ\tutorial::showsHelper(self openCJ\settings::getSetting("bouncehints"));
    if (!enabled)
    {
        return spots;
    }
    if (self.sessionState != "playing" || self openCJ\checkpointCreation::isEditing() ||
       self openCJ\demos::isPlayingDemo() || !self openCJ\playerRuns::hasRunID() ||
       self openCJ\playerRuns::isRunFinished() || self openCJ\anyPct::hasAnyPct())
    {
        return spots;
    }
    nextCheckpoints = self openCJ\checkpoints::getCurrentChildCheckpoints();
    if (!isDefined(nextCheckpoints))
    {
        return spots;
    }
    for (i = 0; i < nextCheckpoints.size; i++)
    {
        checkpoint = nextCheckpoints[i];
        if (!isDefined(checkpoint.bounceSpots))
        {
            continue;
        }
        color = (1, 1, 1);
        if (isDefined(checkpoint.routeInfo))
        {
            color = checkpoint.routeInfo.color;
        }
        for (j = 0; j < checkpoint.bounceSpots.size && spots.size < level.maxBounceHints; j++)
        {
            spot = spawnStruct();
            spot.origin = checkpoint.bounceSpots[j].origin;
            spot.normal = checkpoint.bounceSpots[j].normal;
            spot.color = color;
            spots[spots.size] = spot;
        }
    }
    return spots;
}

// setShader makes the element a flat screen material again (the engine resets its
// type and value), so every size change must make it a waypoint again, or the
// icon disappears. Not constant size: the size is in world units. Without a
// second material the waypoint is a world-space sprite clipped by the view, not
// an icon clamped to the screen edge (see checkpointPointers).
_setHintShader(sizeUnits)
{
    self setShader(level.bounceHintShader, sizeUnits, sizeUnits);
    self setWaypoint(false);
}

_createHintHud()
{
    hud = newClientHudElem(self);
    // Let menus cover the icon, like the checkpoint icons.
    hud.foreground = false;
    hud.alignx = "center";
    hud.aligny = "middle";
    return hud;
}

_removeHintsFrom(firstUnusedIndex)
{
    for (i = self.bounceHints_huds.size - 1; i >= firstUnusedIndex; i--)
    {
        self.bounceHints_huds[i] destroy();
        self.bounceHints_huds[i] = undefined;
    }
}

// Applies the stored setting again, after tutorial mode changed.
applySetting()
{
    if (getCodVersion() != 4)
    {
        return;
    }
    self _onSetting(self openCJ\settings::getSetting("bouncehints"));
}

_onSetting(enabled)
{
    if (self openCJ\tutorial::showsHelper(enabled))
    {
        self showBounceHints();
    }
    else
    {
        self hideBounceHints();
    }
}
