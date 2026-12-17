#include openCJ\util;

// Checkpoints linked to a map trigger. A map often moves a player in the same frame
// that they enter its teleport trigger, before the per-frame checkpoint check can see
// them inside the checkpoint's area. A linked checkpoint therefore counts when the
// map's trigger fires for the player, wherever the map sends them afterwards.

// Touch and use triggers only. Damage and look-at triggers fire from a distance, so
// shooting at or looking at one must never reach a checkpoint.
linkableTriggerClasses()
{
    return strTok("trigger_multiple trigger_radius trigger_disk trigger_use trigger_use_touch", " ");
}

isLinkableTrigger(entity)
{
    if (!isDefined(entity) || !isDefined(entity.classname))
    {
        return false;
    }
    return isInArray(entity.classname, linkableTriggerClasses());
}

// A readable name for a trigger or platform: the map's targetname, or else its class.
nameOf(entity)
{
    if (isDefined(entity.targetname) && entity.targetname != "")
    {
        return entity.targetname;
    }
    return entity.classname;
}

// The trigger a checkpoint is linked to, or undefined for plain areas, moving
// platforms and triggers that the map no longer has.
linkedTrigger(checkpoint)
{
    if (!openCJ\checkpointMoving::hasEntityLink(checkpoint))
    {
        return undefined;
    }
    entity = openCJ\checkpointMoving::resolve(checkpoint.platformRef);
    if (!isLinkableTrigger(entity))
    {
        return undefined;
    }
    return entity;
}

// One listener per trigger entity, shared by every player: the cost grows with the
// triggers in use, not with the player count. A listener lasts until the map ends or
// the map deletes its trigger. Comparing the stored entity keeps a reused entity slot
// from being mistaken for the trigger that had it before.
ensureListener(trigger)
{
    if (!isLinkableTrigger(trigger))
    {
        return;
    }
    if (!isDefined(level.checkpointTriggerListeners))
    {
        level.checkpointTriggerListeners = [];
    }
    entityNumber = trigger getEntityNumber();
    listenedTrigger = level.checkpointTriggerListeners[entityNumber];
    if (isDefined(listenedTrigger) && listenedTrigger == trigger)
    {
        return;
    }
    level.checkpointTriggerListeners[entityNumber] = trigger;
    trigger thread recordFires(entityNumber);
}

// Called on a trigger. Stores, per player, when the trigger last fired for them. The
// engine wakes every waiting thread for one notify, so this runs even when the map's
// own thread has already teleported the player.
recordFires(entityNumber)
{
    self endon("death");
    while (true)
    {
        self waittill("trigger", player);
        if (!isDefined(player) || !isPlayer(player))
        {
            continue;
        }
        if (!isDefined(player.checkpointTriggerFiredMs))
        {
            player.checkpointTriggerFiredMs = [];
        }
        player.checkpointTriggerFiredMs[entityNumber] = getTime();
    }
}

// Listen to every linkable trigger on the map, once per map. An open editor needs
// this to learn which triggers move players and to dry-run linked draft checkpoints.
// The count is bounded by the map's entities.
listenToAllTriggers()
{
    if (isDefined(level.checkpointTriggersAllListened))
    {
        return;
    }
    level.checkpointTriggersAllListened = true;
    triggerClasses = linkableTriggerClasses();
    for (classIndex = 0; classIndex < triggerClasses.size; classIndex++)
    {
        triggers = getEntArray(triggerClasses[classIndex], "classname");
        for (triggerIndex = 0; triggerIndex < triggers.size; triggerIndex++)
        {
            ensureListener(triggers[triggerIndex]);
        }
    }
}

// Listen to the triggers that the loaded checkpoint graph is linked to.
listenToLinkedCheckpoints(checkpoints)
{
    for (i = 0; i < checkpoints.size; i++)
    {
        trigger = linkedTrigger(checkpoints[i]);
        if (isDefined(trigger))
        {
            ensureListener(trigger);
        }
    }
}

// Start one contact check. Fires since the previous check of the same kind count, so
// a fire between two server frames is seen once the next check runs. Gameplay scoring
// and the editor's dry run keep separate windows.
beginContactCheck(checkKind)
{
    if (!isDefined(self.checkpointTriggerChecks))
    {
        self.checkpointTriggerChecks = [];
    }
    nowMs = getTime();
    previousCheckMs = self.checkpointTriggerChecks[checkKind];
    if (!isDefined(previousCheckMs))
    {
        previousCheckMs = nowMs;
    }
    self.checkpointTriggerChecks[checkKind] = nowMs;
    self.checkpointTriggerWindowStartMs = previousCheckMs;
}

// Whether the checkpoint's trigger fired for this player within the current check.
firedForCheckpoint(checkpoint)
{
    if (!isDefined(self.checkpointTriggerFiredMs) || !isDefined(self.checkpointTriggerWindowStartMs))
    {
        return false;
    }
    trigger = linkedTrigger(checkpoint);
    if (!isDefined(trigger))
    {
        return false;
    }
    firedMs = self.checkpointTriggerFiredMs[trigger getEntityNumber()];
    return isDefined(firedMs) && firedMs >= self.checkpointTriggerWindowStartMs;
}

// A load or spawn must not carry a fire from the old position into the new one.
forgetFires()
{
    self.checkpointTriggerFiredMs = [];
}

// The mapper API moves players from OpenCJ's own script, which the engine does not
// flag as a map move.
noteMapMove()
{
    self.checkpointTriggerMovedByMap = true;
}

// Called every frame for a playing player, after the engine's map-moved flag was
// taken. A trigger that fired for the player since the previous frame, and that the
// player no longer touches after the map moved them, is one that moves players:
// remember it for linking, and let a testing editor check what it skipped.
afterMapMoveCheck(movedByMap)
{
    if (isDefined(self.checkpointTriggerMovedByMap))
    {
        movedByMap = true;
        self.checkpointTriggerMovedByMap = undefined;
    }
    previousCheckMs = self.checkpointTriggerMoveCheckMs;
    self.checkpointTriggerMoveCheckMs = getTime();
    if (!movedByMap || !isDefined(previousCheckMs) || !isDefined(self.checkpointTriggerFiredMs))
    {
        return;
    }
    movers = [];
    entityNumbers = getArrayKeys(self.checkpointTriggerFiredMs);
    for (i = 0; i < entityNumbers.size; i++)
    {
        entityNumber = entityNumbers[i];
        if (self.checkpointTriggerFiredMs[entityNumber] < previousCheckMs)
        {
            continue;
        }
        trigger = level.checkpointTriggerListeners[entityNumber];
        if (!isDefined(trigger) || self isTouching(trigger))
        {
            continue;
        }
        rememberMover(trigger);
        movers[movers.size] = trigger;
    }
    if (movers.size > 0 && self openCJ\checkpointCreation::isTesting())
    {
        self openCJ\checkpointCreation::onTestMapMove(movers);
    }
}

rememberMover(trigger)
{
    if (!isDefined(level.checkpointMoverTriggers))
    {
        level.checkpointMoverTriggers = [];
    }
    level.checkpointMoverTriggers[trigger getEntityNumber()] = trigger;
}

// Whether the trigger moves players: seen doing so on this map, or targeting a bare
// destination as teleports do.
movesPlayers(trigger)
{
    if (isDefined(level.checkpointMoverTriggers))
    {
        learnedMover = level.checkpointMoverTriggers[trigger getEntityNumber()];
        if (isDefined(learnedMover) && learnedMover == trigger)
        {
            return true;
        }
    }
    return hasTeleportDestination(trigger);
}

// A trigger that targets a brush, a model or another trigger usually opens a door or
// starts a mover. A teleport targets a bare position, such as a script_origin.
hasTeleportDestination(trigger)
{
    if (!isDefined(trigger.target) || trigger.target == "")
    {
        return false;
    }
    destinations = getEntArray(trigger.target, "targetname");
    if (destinations.size != 1)
    {
        return false;
    }
    destinationClass = destinations[0].classname;
    if (destinationClass == "script_brushmodel" || destinationClass == "script_model")
    {
        return false;
    }
    return !isSubStr(destinationClass, "trigger_");
}

// The linkable trigger that covers a landing area, or undefined. Triggers that move
// players win over others; with onlyMovers the others are not considered at all.
// Among equals, the trigger nearest to the area's centre wins.
findTriggerOver(points, heightAbove, onlyMovers)
{
    areaCentre = polygonCentre(points);
    bestTrigger = undefined;
    bestIsMover = false;
    bestDistanceSquared = 0;
    triggerClasses = linkableTriggerClasses();
    for (classIndex = 0; classIndex < triggerClasses.size; classIndex++)
    {
        triggers = getEntArray(triggerClasses[classIndex], "classname");
        for (triggerIndex = 0; triggerIndex < triggers.size; triggerIndex++)
        {
            trigger = triggers[triggerIndex];
            isMover = movesPlayers(trigger);
            if (onlyMovers && !isMover)
            {
                continue;
            }
            bounds = worldBounds(trigger);
            if (!isDefined(bounds) || !boundsCoverArea(bounds, points, heightAbove))
            {
                continue;
            }
            boundsCentre = vectorScale(bounds.mins + bounds.maxs, 0.5);
            candidateDistanceSquared = distanceSquared(areaCentre, boundsCentre);
            if (!isDefined(bestTrigger))
            {
                betterCandidate = true;
            }
            else if (isMover != bestIsMover)
            {
                betterCandidate = isMover;
            }
            else
            {
                betterCandidate = candidateDistanceSquared < bestDistanceSquared;
            }
            if (betterCandidate)
            {
                bestTrigger = trigger;
                bestIsMover = isMover;
                bestDistanceSquared = candidateDistanceSquared;
            }
        }
    }
    return bestTrigger;
}

// The entity among the given ones whose box covers the area, nearest to the area's
// centre, or undefined when none covers it.
nearestCovering(entities, points, heightAbove)
{
    areaCentre = polygonCentre(points);
    nearestEntity = undefined;
    nearestDistanceSquared = 0;
    for (i = 0; i < entities.size; i++)
    {
        bounds = worldBounds(entities[i]);
        if (!isDefined(bounds) || !boundsCoverArea(bounds, points, heightAbove))
        {
            continue;
        }
        candidateDistanceSquared =
            distanceSquared(areaCentre, vectorScale(bounds.mins + bounds.maxs, 0.5));
        if (!isDefined(nearestEntity) || candidateDistanceSquared < nearestDistanceSquared)
        {
            nearestEntity = entities[i];
            nearestDistanceSquared = candidateDistanceSquared;
        }
    }
    return nearestEntity;
}

// Whether the trigger reaches the space of a player standing on the area.
coversArea(trigger, points, heightAbove)
{
    bounds = worldBounds(trigger);
    if (!isDefined(bounds))
    {
        return false;
    }
    return boundsCoverArea(bounds, points, heightAbove);
}

// A standing player is 30 units wide and 72 tall, and touches a trigger as soon as
// their box meets it, so the trigger's box grows by half a player's width.
boundsCoverArea(bounds, points, heightAbove)
{
    playerHalfWidthUnits = 15;
    standingHeightUnits = 72;
    if (points.size < 3)
    {
        return false;
    }
    lowestAreaZ = points[0][2];
    highestAreaZ = points[0][2];
    for (i = 1; i < points.size; i++)
    {
        lowestAreaZ = min(lowestAreaZ, points[i][2]);
        highestAreaZ = max(highestAreaZ, points[i][2]);
    }
    if (bounds.maxs[2] < lowestAreaZ ||
        bounds.mins[2] > highestAreaZ + standingHeightUnits + heightAbove)
    {
        return false;
    }
    playerMargin = (playerHalfWidthUnits, playerHalfWidthUnits, 0);
    return polygonMeetsBox2d(points, bounds.mins - playerMargin, bounds.maxs + playerMargin);
}

// The entity's box in world coordinates, from its local bounds and current placement.
worldBounds(entity)
{
    entityInfo = platformEntityInfo(entity getEntityNumber());
    if (!isDefined(entityInfo))
    {
        return undefined;
    }
    localMins = entityInfo[1];
    localMaxs = entityInfo[2];
    forward = anglesToForward(entity.angles);
    right = anglesToRight(entity.angles);
    up = anglesToUp(entity.angles);
    bounds = spawnStruct();
    for (cornerIndex = 0; cornerIndex < 8; cornerIndex++)
    {
        // The three low bits pick the minimum or maximum on each axis.
        localX = localMins[0];
        localY = localMins[1];
        localZ = localMins[2];
        if (cornerIndex & 1)
        {
            localX = localMaxs[0];
        }
        if (cornerIndex & 2)
        {
            localY = localMaxs[1];
        }
        if (cornerIndex & 4)
        {
            localZ = localMaxs[2];
        }
        corner = entity.origin + vectorScale(forward, localX) - vectorScale(right, localY) +
                 vectorScale(up, localZ);
        if (cornerIndex == 0)
        {
            bounds.mins = corner;
            bounds.maxs = corner;
            continue;
        }
        bounds.mins = (min(bounds.mins[0], corner[0]), min(bounds.mins[1], corner[1]),
                       min(bounds.mins[2], corner[2]));
        bounds.maxs = (max(bounds.maxs[0], corner[0]), max(bounds.maxs[1], corner[1]),
                       max(bounds.maxs[2], corner[2]));
    }
    return bounds;
}

polygonCentre(points)
{
    sum = (0, 0, 0);
    for (i = 0; i < points.size; i++)
    {
        sum += points[i];
    }
    return vectorScale(sum, 1.0 / points.size);
}

// Whether a polygon and an axis-aligned box overlap seen from above: a corner of one
// lies inside the other, or their edges cross.
polygonMeetsBox2d(points, boxMins, boxMaxs)
{
    for (i = 0; i < points.size; i++)
    {
        if (points[i][0] >= boxMins[0] && points[i][0] <= boxMaxs[0] &&
            points[i][1] >= boxMins[1] && points[i][1] <= boxMaxs[1])
        {
            return true;
        }
    }
    boxCorners = [];
    boxCorners[0] = (boxMins[0], boxMins[1], 0);
    boxCorners[1] = (boxMaxs[0], boxMins[1], 0);
    boxCorners[2] = (boxMaxs[0], boxMaxs[1], 0);
    boxCorners[3] = (boxMins[0], boxMaxs[1], 0);
    for (i = 0; i < boxCorners.size; i++)
    {
        if (polygonContains2d(points, boxCorners[i]))
        {
            return true;
        }
    }
    for (edgeIndex = 0; edgeIndex < points.size; edgeIndex++)
    {
        edgeStart = points[edgeIndex];
        edgeEnd = points[(edgeIndex + 1) % points.size];
        for (boxEdgeIndex = 0; boxEdgeIndex < boxCorners.size; boxEdgeIndex++)
        {
            boxEdgeEnd = boxCorners[(boxEdgeIndex + 1) % boxCorners.size];
            if (segmentsCross2d(edgeStart, edgeEnd, boxCorners[boxEdgeIndex], boxEdgeEnd))
            {
                return true;
            }
        }
    }
    return false;
}

// Even-odd ray cast towards +x, ignoring height.
polygonContains2d(points, position)
{
    inside = false;
    previousIndex = points.size - 1;
    for (i = 0; i < points.size; i++)
    {
        current = points[i];
        previous = points[previousIndex];
        previousIndex = i;
        if ((current[1] > position[1]) == (previous[1] > position[1]))
        {
            continue;
        }
        crossingX = current[0] + (position[1] - current[1]) * (previous[0] - current[0]) /
                    (previous[1] - current[1]);
        if (position[0] < crossingX)
        {
            inside = !inside;
        }
    }
    return inside;
}

// Whether two segments cross seen from above. Touching ends do not count; the corner
// tests above already catch a corner lying on the other shape.
segmentsCross2d(firstStart, firstEnd, secondStart, secondEnd)
{
    sideOfSecondStart = turnDirection2d(firstStart, firstEnd, secondStart);
    sideOfSecondEnd = turnDirection2d(firstStart, firstEnd, secondEnd);
    sideOfFirstStart = turnDirection2d(secondStart, secondEnd, firstStart);
    sideOfFirstEnd = turnDirection2d(secondStart, secondEnd, firstEnd);
    return sideOfSecondStart * sideOfSecondEnd < 0 && sideOfFirstStart * sideOfFirstEnd < 0;
}

// Positive when point lies left of the line from lineStart to lineEnd, negative when
// right, zero on the line.
turnDirection2d(lineStart, lineEnd, point)
{
    return (lineEnd[0] - lineStart[0]) * (point[1] - lineStart[1]) -
           (lineEnd[1] - lineStart[1]) * (point[0] - lineStart[0]);
}
