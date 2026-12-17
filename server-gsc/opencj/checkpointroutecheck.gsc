#include openCJ\util;

// !cpc check: find problems that a run would hit and report them in chat, with the
// commands that fix each one where there are any. It never changes a checkpoint. In an
// open draft it checks the draft's confirmed checkpoints; without one, every published
// route. Floor checks trace the map, so a bounded number of checkpoints is checked per
// server frame.

// Each route reports at most this many problems in chat; the rest are counted.
maximumListedProblems()
{
    return 8;
}

// Checkpoints checked per server frame; each checks up to nine places on its area.
checkpointsPerFrame()
{
    return 16;
}

// Called as a thread: the floor traces of a large map take several server frames.
reportRoutes()
{
    self endon("disconnect");
    if (!self beginReport())
    {
        return;
    }
    checkpoints = level.checkpoints_checkpoints;
    if (!isDefined(checkpoints) || checkpoints.size == 0)
    {
        self sendLocalChatMessage("This map has no published checkpoints to check.");
        self.checkpointCheckRunning = undefined;
        return;
    }
    scene = checkScene();
    routeNames = [];
    problemsByRoute = [];
    for (i = 0; i < checkpoints.size; i++)
    {
        if (i > 0 && i % checkpointsPerFrame() == 0)
        {
            wait 0.05;
        }
        routeName = routeNameOf(checkpoints[i]);
        if (!isDefined(problemsByRoute[routeName]))
        {
            problemsByRoute[routeName] = [];
            routeNames[routeNames.size] = routeName;
        }
        routeProblems = problemsByRoute[routeName];
        foundProblems = publishedProblems(checkpoints[i], scene);
        for (j = 0; j < foundProblems.size; j++)
        {
            routeProblems[routeProblems.size] = foundProblems[j];
        }
        problemsByRoute[routeName] = routeProblems;
    }
    for (i = 0; i < routeNames.size; i++)
    {
        self reportRoute("Route " + routeNames[i], problemsByRoute[routeNames[i]],
                         "fix them in !cpc open " + routeNames[i]);
    }
    self.checkpointCheckRunning = undefined;
}

// The open draft's checkpoints as the editor shows them, numbered as it numbers them.
// Called as a thread; the rows are copied first, so editing meanwhile changes nothing.
reportDraft()
{
    self endon("disconnect");
    if (!self beginReport())
    {
        return;
    }
    shown = self rowsAsShown();
    routeName = self.cpc.route;
    if (shown.rows.size == 0)
    {
        self sendLocalChatMessage("The " + routeName + " draft has no checkpoints to check.");
        self.checkpointCheckRunning = undefined;
        return;
    }
    self reportRoute("The " + routeName + " draft",
                     draftProblems(shown.rows, shown.pendingIndex), undefined);
    self.checkpointCheckRunning = undefined;
}

// The checkpoints as the editor shows them: the confirmed rows with an unconfirmed
// selection in its place (replacing its checkpoint, inserted, or appended), so that
// the check matches the panel. pendingIndex is -1 when nothing is unconfirmed.
rowsAsShown()
{
    shown = spawnStruct();
    shown.rows = self.cpc.rows;
    shown.pendingIndex = -1;
    if (self.cpc.draft.points.size == 0 ||
        !self openCJ\checkpointCreation::hasPendingSelectionChanges())
    {
        return shown;
    }
    pendingRow = openCJ\checkpointCreation::_encode(self.cpc.draft);
    if (isDefined(self.cpc.insertAfter))
    {
        shown.pendingIndex = self.cpc.insertAfter + 1;
        rows = [];
        for (i = 0; i < shown.rows.size; i++)
        {
            if (i == shown.pendingIndex)
            {
                rows[rows.size] = pendingRow;
            }
            rows[rows.size] = shown.rows[i];
        }
        if (shown.pendingIndex >= shown.rows.size)
        {
            rows[rows.size] = pendingRow;
        }
        shown.rows = rows;
        return shown;
    }
    shown.pendingIndex = self.cpc.selected;
    shown.rows[shown.pendingIndex] = pendingRow;
    return shown;
}

// One report per player at a time; a second request while one runs is refused.
beginReport()
{
    if (isDefined(self.checkpointCheckRunning))
    {
        self sendLocalChatMessage("A checkpoint check is still running.", true);
        return false;
    }
    self.checkpointCheckRunning = true;
    return true;
}

// pendingIndex marks the row that is not confirmed yet, or is -1.
draftProblems(rows, pendingIndex)
{
    scene = checkScene();
    problems = [];
    for (i = 0; i < rows.size; i++)
    {
        if (i > 0 && i % checkpointsPerFrame() == 0)
        {
            wait 0.05;
        }
        subject = spawnStruct();
        subject.number = i + 1;
        subject.label = "#" + subject.number;
        if (isDefined(pendingIndex) && i == pendingIndex)
        {
            subject.label += " (not confirmed)";
        }
        checkpoint = openCJ\checkpointCreation::_decode(rows[i]);
        if (!isDefined(checkpoint))
        {
            problems[problems.size] = subject.label + ": its saved form cannot be read";
            continue;
        }
        subject.platformRef = checkpoint.platformRef;
        subject.onGround = checkpoint.onGround;
        subject.heightAbove = checkpoint.heightAbove;
        subject.areas = [];
        subject.areas[0] = checkpoint.points;
        for (areaIndex = 0; areaIndex < checkpoint.alternatives.size; areaIndex++)
        {
            subject.areas[subject.areas.size] = checkpoint.alternatives[areaIndex];
        }
        foundProblems = checkpointProblems(subject, scene);
        for (j = 0; j < foundProblems.size; j++)
        {
            problems[problems.size] = foundProblems[j];
        }
    }
    return problems;
}

reportRoute(heading, problems, fixLocation)
{
    if (problems.size == 0)
    {
        self sendLocalChatMessage(heading + ": no problems found");
        return;
    }
    problemWord = "problems";
    if (problems.size == 1)
    {
        problemWord = "problem";
    }
    summary = heading + ": " + problems.size + " " + problemWord;
    if (isDefined(fixLocation))
    {
        summary += "; " + fixLocation;
    }
    self sendLocalChatMessage(summary, true);
    listedCount = min(problems.size, maximumListedProblems());
    for (i = 0; i < listedCount; i++)
    {
        self sendLocalChatMessage("  " + problems[i], true);
    }
    if (problems.size > listedCount)
    {
        self sendLocalChatMessage("  and " + (problems.size - listedCount) + " more", true);
    }
}

// A route's sections are reported under their own names, as the editor shows them.
routeNameOf(checkpoint)
{
    if (isDefined(checkpoint.routeInfo) && isDefined(checkpoint.routeInfo.name))
    {
        return checkpoint.routeInfo.name;
    }
    routeName = openCJ\checkpoints::getRouteNameForCheckpoint(checkpoint);
    if (isDefined(routeName))
    {
        return routeName;
    }
    return "(unnamed)";
}

// The map's triggers that matter to checkpoints, each with its box, collected once
// per report.
checkScene()
{
    scene = spawnStruct();
    scene.movers = playerMovingTriggers();
    scene.damage = triggersWithBounds(getEntArray("trigger_hurt", "classname"));
    return scene;
}

// Triggers known to move players.
playerMovingTriggers()
{
    movers = [];
    triggerClasses = openCJ\checkpointTrigger::linkableTriggerClasses();
    for (classIndex = 0; classIndex < triggerClasses.size; classIndex++)
    {
        triggers = getEntArray(triggerClasses[classIndex], "classname");
        for (triggerIndex = 0; triggerIndex < triggers.size; triggerIndex++)
        {
            if (openCJ\checkpointTrigger::movesPlayers(triggers[triggerIndex]))
            {
                movers[movers.size] = triggers[triggerIndex];
            }
        }
    }
    return triggersWithBounds(movers);
}

triggersWithBounds(triggers)
{
    withBounds = [];
    for (i = 0; i < triggers.size; i++)
    {
        bounds = openCJ\checkpointTrigger::worldBounds(triggers[i]);
        if (!isDefined(bounds))
        {
            continue;
        }
        entry = spawnStruct();
        entry.trigger = triggers[i];
        entry.bounds = bounds;
        withBounds[withBounds.size] = entry;
    }
    return withBounds;
}

// A published checkpoint area, named by its checkpoint's step from the route's start.
// Alternative areas are separate checkpoints here and are checked one by one.
publishedProblems(checkpoint, scene)
{
    subject = spawnStruct();
    subject.number = checkpoint.checkpointsFromStart;
    subject.label = "checkpoint ID " + checkpoint.id;
    if (isDefined(subject.number))
    {
        subject.label = "#" + subject.number;
    }
    subject.platformRef = checkpoint.platformRef;
    subject.onGround = checkpoint.onGround;
    subject.heightAbove = openCJ\checkpointHeight::above(checkpoint);
    subject.areas = [];
    if (isDefined(checkpoint.area))
    {
        subject.areas[0] = checkpoint.area;
    }
    return checkpointProblems(subject, scene);
}

// Everything wrong with one checkpoint, each problem with its fix where there is one.
// A checkpoint linked to a trigger or platform counts by that entity, so its area is
// not checked.
checkpointProblems(subject, scene)
{
    problems = [];
    select = selectCommand(subject);
    if (isDefined(subject.platformRef) && subject.platformRef != "")
    {
        if (!isDefined(openCJ\checkpointMoving::resolve(subject.platformRef)))
        {
            problems[0] = subject.label + ": its linked trigger or platform is not on the map. Fix: " +
                          select + "!cp unlink, or !cp link <name>";
        }
        return problems;
    }
    for (areaIndex = 0; areaIndex < subject.areas.size; areaIndex++)
    {
        foundProblems = areaProblems(subject, subject.areas[areaIndex], scene, select);
        for (i = 0; i < foundProblems.size; i++)
        {
            problems[problems.size] = foundProblems[i];
        }
        // Alternative areas usually share their problems; one report per checkpoint is enough.
        if (problems.size > 0)
        {
            return problems;
        }
    }
    return problems;
}

selectCommand(subject)
{
    if (!isDefined(subject.number))
    {
        return "";
    }
    return "!cp select " + subject.number + ", ";
}

areaProblems(subject, points, scene, select)
{
    problems = [];
    mover = coveringTrigger(scene.movers, points, subject.heightAbove);
    if (isDefined(mover))
    {
        problems[problems.size] = subject.label + ": in teleport trigger " +
                                  openCJ\checkpointTrigger::nameOf(mover) +
                                  " but not linked, so a run skips it. Fix: " + select + "!cp link";
    }
    damage = coveringTrigger(scene.damage, points, subject.heightAbove);
    if (isDefined(damage))
    {
        problems[problems.size] = subject.label + ": in damage trigger " +
                                  openCJ\checkpointTrigger::nameOf(damage) +
                                  "; damage there can load the player's last save";
    }
    floor = floorUnder(points, subject.heightAbove);
    if (!isDefined(floor))
    {
        return problems;
    }
    if (isDefined(floor.platform))
    {
        platformName = openCJ\checkpointTrigger::nameOf(floor.platform);
        problems[problems.size] = subject.label + ": on platform " + platformName +
                                  " but not linked, so it does not move with it. Fix: " + select +
                                  "!cp link " + platformName;
    }
    if (!subject.onGround)
    {
        return problems;
    }
    if (floor.kind == "above")
    {
        problems[problems.size] = subject.label + ": " + floor.distanceUnits +
                                  " units above the floor, so a grounded landing never counts. " +
                                  "Fix: " + editCommand(subject) + ", then Detect";
    }
    else if (floor.kind == "below")
    {
        problems[problems.size] = subject.label + ": " + floor.distanceUnits +
                                  " units below the floor above it. Fix: " + select + "!cp height " +
                                  floor.neededHeightUnits;
    }
    else if (floor.kind == "none")
    {
        problems[problems.size] = subject.label + ": no floor under it. Fix: " +
                                  editCommand(subject) + ", then Detect";
    }
    return problems;
}

editCommand(subject)
{
    if (!isDefined(subject.number))
    {
        return "!cp edit <number>";
    }
    return "!cp edit " + subject.number;
}

coveringTrigger(triggers, points, heightAbove)
{
    for (i = 0; i < triggers.size; i++)
    {
        if (openCJ\checkpointTrigger::boundsCoverArea(triggers[i].bounds, points, heightAbove))
        {
            return triggers[i].trigger;
        }
    }
    return undefined;
}

// Where the floor is under a landing area, from traces at its centre and near its
// corners. kind is "ok" when a walkable surface lies within the area's contact height
// somewhere: 2 units below its plane up to 4 units plus the slope allowance and added
// height above it, as checkpointArea::contains measures. Otherwise "above" (the area
// floats over a floor, by distanceUnits), "below" (it lies under a floor, which
// neededHeightUnits of added height would reach) or "none". platform is a script brush
// or model that the floor belongs to. Undefined for areas that are not walkable planes.
floorUnder(points, heightAbove)
{
    minimumWalkableNormalZ = 0.7;
    belowContactUnits = 2;
    aboveContactUnits = 4;
    searchUnits = 512;
    buriedSearchUnits = 128;
    if (points.size < 3 || openCJ\checkpointArea::planeNormal(points)[2] < minimumWalkableNormalZ)
    {
        return undefined;
    }
    supportOffsetUnits = openCJ\checkpointArea::supportOffset(points);
    topUnits = aboveContactUnits + supportOffsetUnits + heightAbove;
    samples = areaSamples(points);
    floor = spawnStruct();
    floor.kind = "none";
    for (i = 0; i < samples.size; i++)
    {
        hit = walkableHit(samples[i] + (0, 0, topUnits),
                          samples[i] - (0, 0, belowContactUnits + 1));
        if (isDefined(hit))
        {
            floor.kind = "ok";
            floor.platform = platformOf(hit);
            return floor;
        }
    }
    for (i = 0; i < samples.size; i++)
    {
        hit = walkableHit(samples[i] + (0, 0, topUnits), samples[i] - (0, 0, searchUnits));
        if (isDefined(hit))
        {
            distanceUnits = int(samples[i][2] - hit["position"][2] + 0.5);
            if (floor.kind != "above" || distanceUnits < floor.distanceUnits)
            {
                floor.kind = "above";
                floor.distanceUnits = distanceUnits;
            }
        }
    }
    if (floor.kind == "above")
    {
        return floor;
    }
    for (i = 0; i < samples.size; i++)
    {
        // Close above only: a longer trace down could land on a roof over the floor.
        hit = walkableHit(samples[i] + (0, 0, buriedSearchUnits), samples[i]);
        if (isDefined(hit))
        {
            distanceUnits = int(hit["position"][2] - samples[i][2] + 0.5);
            floor.kind = "below";
            floor.distanceUnits = distanceUnits;
            neededHeight = hit["position"][2] - samples[i][2] - aboveContactUnits - supportOffsetUnits;
            floor.neededHeightUnits = int(neededHeight + 1);
            return floor;
        }
    }
    return floor;
}

// The trace result at the first walkable surface between the two positions, or undefined.
walkableHit(start, end)
{
    minimumWalkableNormalZ = 0.7;
    trace = bulletTrace(start, end, false, undefined);
    if (trace["fraction"] >= 1 || trace["normal"][2] < minimumWalkableNormalZ)
    {
        return undefined;
    }
    return trace;
}

platformOf(trace)
{
    entity = trace["entity"];
    if (!isDefined(entity) || isPlayer(entity))
    {
        return undefined;
    }
    if (entity.classname != "script_brushmodel" && entity.classname != "script_model")
    {
        return undefined;
    }
    return entity;
}

// The area's centre and its corners pulled a quarter of the way in, all on its plane.
areaSamples(points)
{
    centre = openCJ\checkpointTrigger::polygonCentre(points);
    samples = [];
    samples[0] = centre;
    for (i = 0; i < points.size; i++)
    {
        samples[samples.size] = centre + vectorScale(points[i] - centre, 0.75);
    }
    return samples;
}
