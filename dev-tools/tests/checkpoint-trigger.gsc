// Trigger-linked checkpoints on mp_dark, whose "enter" teleports move a player in the
// same frame they enter the trigger. Uses the map's real triggers and transporter script,
// a real bot's trigger contact and the production contact, editor and route-check code.
// It does not exercise a run's database scoring, chat output or a human client.
main()
{
    if (getCvarInt("opencj_isolated_demo_test") != 1)
    {
        return;
    }
    level.triggerChecks = 0;
    level.triggerFailures = 0;
    wait 2;
    // mp_qube has moving platforms and no teleports: it checks the platform report only.
    if (getDvar("mapname") == "mp_qube")
    {
        checkPlatformReport();
        reportCompletion();
        return;
    }
    triggers = getEntArray("enter", "targetname");
    check(triggers.size > 0, "mp_dark has its enter teleport triggers");
    if (triggers.size == 0)
    {
        reportCompletion();
        return;
    }
    trigger = triggers[0];
    area = areaInside(trigger);
    checkTriggerRecognition(trigger, area);
    runner = addTestClient();
    wait 0.2;
    check(isDefined(runner), "isolated runner is available");
    if (isDefined(runner))
    {
        runner.sessionTeam = "allies";
        runner.sessionState = "playing";
        runner spawn((0, 0, 1000), (0, 0, 0));
        // A script spawn leaves a test client without health; a real spawn gives it
        // full health, and map movement only applies to living players.
        runner.maxhealth = 100;
        runner.health = 100;
        check(isAlive(runner), "the runner is alive, as a spawned player is");
        runner checkContactThroughTeleport(trigger, area);
        runner checkLearning(trigger);
        runner checkEditor(trigger, area);
        runner checkTestMode(trigger, area);
        runner checkPendingReport(trigger, area);
    }
    checkRouteReport(trigger, area);
    checkFloorReport(trigger);
    reportCompletion();
}

// A small square in the middle of the trigger's floor, where a mapper would draw the
// checkpoint that the teleport covers.
areaInside(trigger)
{
    bounds = openCJ\checkpointTrigger::worldBounds(trigger);
    centre = vectorScale(bounds.mins + bounds.maxs, 0.5);
    halfSideUnits = 8;
    floorZ = bounds.mins[2];
    points = [];
    points[0] = (centre[0] - halfSideUnits, centre[1] - halfSideUnits, floorZ);
    points[1] = (centre[0] + halfSideUnits, centre[1] - halfSideUnits, floorZ);
    points[2] = (centre[0] + halfSideUnits, centre[1] + halfSideUnits, floorZ);
    points[3] = (centre[0] - halfSideUnits, centre[1] + halfSideUnits, floorZ);
    return points;
}

checkTriggerRecognition(trigger, area)
{
    check(openCJ\checkpointTrigger::isLinkableTrigger(trigger), "a touch trigger can be linked");
    damageTrigger = spawnStruct();
    damageTrigger.classname = "trigger_damage";
    check(!openCJ\checkpointTrigger::isLinkableTrigger(damageTrigger),
          "a damage trigger, fired by shooting from afar, cannot be linked");
    check(openCJ\checkpointTrigger::movesPlayers(trigger),
          "a trigger that targets a bare destination counts as a teleport");
    reference = openCJ\checkpointMoving::reference(trigger);
    check(isDefined(reference), "the trigger has a stable reference");
    check(isDefined(reference) && openCJ\checkpointMoving::resolve(reference) == trigger,
          "the reference resolves to the same trigger");
    check(openCJ\checkpointTrigger::coversArea(trigger, area, 0), "the trigger covers the area");
    found = openCJ\checkpointTrigger::findTriggerOver(area, 0, true);
    check(isDefined(found) && found == trigger, "the covering teleport is found for the area");
    farArea = [];
    for (i = 0; i < area.size; i++)
    {
        farArea[i] = area[i] + (0, 0, 5000);
    }
    check(!isDefined(openCJ\checkpointTrigger::findTriggerOver(farArea, 0, true)),
          "an area far above the trigger is not covered");
}

// The bug: the map moves the player before the per-frame check sees them in the area.
// The plain area misses the contact; the linked checkpoint gets it, once.
checkContactThroughTeleport(trigger, area)
{
    reference = openCJ\checkpointMoving::reference(trigger);
    linked = gameplayCheckpoint(area, reference);
    plain = gameplayCheckpoint(area, undefined);
    openCJ\checkpointTrigger::ensureListener(trigger);
    self openCJ\checkpointTrigger::forgetFires();
    self openCJ\checkpointTrigger::beginContactCheck("run");
    bounds = openCJ\checkpointTrigger::worldBounds(trigger);
    startOrigin = vectorScale(bounds.mins + bounds.maxs, 0.5);
    self setOrigin(startOrigin);
    wait 0.1;
    self openCJ\checkpointTrigger::beginContactCheck("run");
    check(distance(self.origin, startOrigin) > 100, "the map's teleport moved the runner away");
    check(!self openCJ\checkpoints::touchesArea(plain, true, undefined),
          "a plain area inside the teleport misses the contact (the reported bug)");
    check(self openCJ\checkpoints::touchesArea(linked, false, undefined),
          "the linked checkpoint counts the trigger's fire, in the air or not");
    wait 0.1;
    self openCJ\checkpointTrigger::beginContactCheck("run");
    check(!self openCJ\checkpoints::touchesArea(linked, false, undefined),
          "one fire counts in one contact check only");
    self openCJ\checkpointTrigger::forgetFires();
    self openCJ\checkpointTrigger::beginContactCheck("run");
    check(!self openCJ\checkpoints::touchesArea(linked, false, undefined),
          "a load forgets fires from before it");
}

gameplayCheckpoint(area, reference)
{
    checkpoint = spawnStruct();
    // Published checkpoints always have a database ID; the route check names them by it.
    checkpoint.id = 1;
    checkpoint.area = area;
    checkpoint.onGround = true;
    checkpoint.heightAbove = 0;
    checkpoint.platformRef = reference;
    return checkpoint;
}

// A trigger that fired since the previous frame and no longer touches the player after
// a map move is remembered as one that moves players.
checkLearning(trigger)
{
    entityNumber = trigger getEntityNumber();
    level.checkpointMoverTriggers = undefined;
    self.checkpointTriggerMoveCheckMs = getTime();
    self.checkpointTriggerFiredMs = [];
    self.checkpointTriggerFiredMs[entityNumber] = getTime();
    self openCJ\checkpointTrigger::afterMapMoveCheck(true);
    learned = level.checkpointMoverTriggers;
    check(isDefined(learned) && isDefined(learned[entityNumber]) && learned[entityNumber] == trigger,
          "a fire followed by a map move teaches that the trigger moves players");
    level.checkpointMoverTriggers = undefined;
    self.checkpointTriggerFiredMs[entityNumber] = getTime() - 1000;
    self openCJ\checkpointTrigger::afterMapMoveCheck(true);
    check(!isDefined(level.checkpointMoverTriggers), "an older fire teaches nothing");
}

prepareEditor()
{
    self.cpc = spawnStruct();
    self.cpc.route = "trigger_test";
    self.cpc.routeHex = "#00ff00";
    self.cpc.routeColor = (0, 1, 0);
    self.cpc.path = "trigger_test";
    self.cpc.revision = 0;
    self.cpc.history = [];
    self.cpc.rows = [];
    self.cpc.selected = 0;
    self.cpc.testing = false;
    self.cpc.testNext = 0;
    self.cpc.viewers = [];
    self.cpc.drawCommands = 0;
    self.cpc.status = "";
    self.cpc.draft = openCJ\checkpointCreation::_empty();
}

checkEditor(trigger, area)
{
    reference = openCJ\checkpointMoving::reference(trigger);
    self prepareEditor();
    self openCJ\checkpointCreation::selectDetectedGeometry(area, undefined);
    check(isDefined(self.cpc.draft.platformRef) && self.cpc.draft.platformRef == reference,
          "a detected area inside a teleport is linked automatically");
    check(openCJ\checkpointMoving::isTriggerLink(self.cpc.draft) &&
          !openCJ\checkpointMoving::isMoving(self.cpc.draft),
          "a trigger link is not a moving platform");
    round = openCJ\checkpointCreation::_decode(openCJ\checkpointCreation::_encode(self.cpc.draft));
    check(isDefined(round) && isDefined(round.platformRef) && round.platformRef == reference &&
          round.points.size == area.size,
          "the draft keeps both the trigger link and the landing area");
    panelText = self openCJ\checkpointCreation::propertyPanelText(self.cpc.draft);
    check(isSubStr(panelText, "Linked trigger: enter [!cp unlink]"),
          "the panel names the linked trigger");
    check(longestLine(panelText) <= 44, "every panel line fits the panel frame");
    self openCJ\checkpointCreation::_action("unlink");
    check(!isDefined(self.cpc.draft.platformRef) && self.cpc.draft.points.size == area.size,
          "unlink keeps the area and drops the trigger");
    self openCJ\checkpointCreation::autoLinkTrigger();
    check(!isDefined(self.cpc.draft.platformRef), "an unlinked area is not linked again automatically");
    self openCJ\checkpointCreation::_action("link");
    check(isDefined(self.cpc.draft.platformRef) && self.cpc.draft.platformRef == reference,
          "!cp link links the covering trigger");
    self.cpc.draft.platformRef = undefined;
    self.cpc.linkRequestName = "enter";
    self openCJ\checkpointCreation::_action("link");
    check(isDefined(self.cpc.draft.platformRef) && self.cpc.draft.platformRef == reference,
          "!cp link enter picks the covering one of the triggers named enter");
    self.cpc.draft.platformRef = undefined;
    self.cpc.linkRequestName = "no_such_entity";
    self openCJ\checkpointCreation::_action("link");
    check(!isDefined(self.cpc.draft.platformRef) &&
          isSubStr(self.cpc.status, "No trigger or platform is named"),
          "!cp link with an unknown name links nothing and says so");
    self.cpc.linkRequestName = trigger.target;
    self openCJ\checkpointCreation::_action("link");
    check(!isDefined(self.cpc.draft.platformRef),
          "!cp link refuses a named entity that is neither a trigger nor a platform");
    self.cpc.draft.platformRef = reference;
    self.cpc.draft.alternatives[0] = area;
    check(openCJ\checkpointMoving::valid(self.cpc.draft) != "",
          "a trigger-linked checkpoint refuses alternative areas");
}

longestLine(text)
{
    lines = strTok(text, "\n");
    longest = 0;
    for (i = 0; i < lines.size; i++)
    {
        longest = max(longest, lines[i].size);
    }
    return longest;
}

checkTestMode(trigger, area)
{
    self prepareEditor();
    check(!openCJ\mapApi::canMapMovePlayer(self), "maps cannot move an editor outside test mode");
    self.cpc.testing = true;
    check(openCJ\mapApi::canMapMovePlayer(self), "maps move a tester, as in a run");
    plain = openCJ\checkpointCreation::_empty();
    plain.points = area;
    self.cpc.rows[0] = openCJ\checkpointCreation::_encode(plain);
    movers = [];
    movers[0] = trigger;
    self openCJ\checkpointCreation::onTestMapMove(movers);
    check(isSubStr(self.cpc.status, "!cp select 1, !cp link"),
          "test mode reports the skipped checkpoint and its fix");
    linked = openCJ\checkpointCreation::_empty();
    linked.points = area;
    linked.platformRef = openCJ\checkpointMoving::reference(trigger);
    self.cpc.rows[0] = openCJ\checkpointCreation::_encode(linked);
    self.cpc.status = "";
    self openCJ\checkpointCreation::onTestMapMove(movers);
    check(self.cpc.status == "", "a linked checkpoint is not reported");
    self.cpc = undefined;
}

checkRouteReport(trigger, area)
{
    movers = openCJ\checkpointRouteCheck::playerMovingTriggers();
    foundTrigger = false;
    for (i = 0; i < movers.size; i++)
    {
        if (movers[i].trigger == trigger)
        {
            foundTrigger = true;
        }
    }
    check(foundTrigger, "the route check lists the teleport trigger");
    scene = openCJ\checkpointRouteCheck::checkScene();
    plain = gameplayCheckpoint(area, undefined);
    plain.checkpointsFromStart = 3;
    problems = openCJ\checkpointRouteCheck::publishedProblems(plain, scene);
    check(problemWith(problems, "#3", "not linked") && problemWith(problems, "#3", "!cp select 3, !cp link"),
          "the route check reports an unlinked checkpoint inside a teleport, with its fix");
    linked = gameplayCheckpoint(area, openCJ\checkpointMoving::reference(trigger));
    check(openCJ\checkpointRouteCheck::publishedProblems(linked, scene).size == 0,
          "the route check accepts the linked checkpoint");
    missing = gameplayCheckpoint(area, "b999999");
    missing.checkpointsFromStart = 4;
    problems = openCJ\checkpointRouteCheck::publishedProblems(missing, scene);
    check(problemWith(problems, "#4", "not on the map"),
          "the route check reports a link the map does not have");

    // A draft is checked by its own numbering: the second row here is the problem. The
    // first lies far above the map and does not need ground contact, so it is clean.
    farArea = [];
    for (i = 0; i < area.size; i++)
    {
        farArea[i] = area[i] + (0, 0, 5000);
    }
    clean = openCJ\checkpointCreation::_empty();
    clean.points = farArea;
    clean.onGround = false;
    inside = openCJ\checkpointCreation::_empty();
    inside.points = area;
    rows = [];
    rows[0] = openCJ\checkpointCreation::_encode(clean);
    rows[1] = openCJ\checkpointCreation::_encode(inside);
    problems = openCJ\checkpointRouteCheck::draftProblems(rows);
    check(problemWith(problems, "#2", "not linked") && !problemWith(problems, "#1", ""),
          "the draft check names the draft's checkpoint number");
    inside.platformRef = openCJ\checkpointMoving::reference(trigger);
    rows[1] = openCJ\checkpointCreation::_encode(inside);
    check(openCJ\checkpointRouteCheck::draftProblems(rows).size == 0,
          "the draft check finds nothing once the checkpoint is linked");
}

// The reported case: the confirmed checkpoint is linked, but an unconfirmed !cp unlink
// shows it unlinked. The check follows what the editor shows and says it is unconfirmed.
checkPendingReport(trigger, area)
{
    self prepareEditor();
    linked = openCJ\checkpointCreation::_empty();
    linked.points = area;
    linked.platformRef = openCJ\checkpointMoving::reference(trigger);
    self.cpc.rows[0] = openCJ\checkpointCreation::_encode(linked);
    self.cpc.selected = 0;
    self.cpc.draft = openCJ\checkpointCreation::_decode(self.cpc.rows[0]);
    shown = self openCJ\checkpointRouteCheck::rowsAsShown();
    check(shown.pendingIndex == -1 &&
          openCJ\checkpointRouteCheck::draftProblems(shown.rows, shown.pendingIndex).size == 0,
          "an unchanged confirmed link has no problem");
    self openCJ\checkpointCreation::_action("unlink");
    shown = self openCJ\checkpointRouteCheck::rowsAsShown();
    problems = openCJ\checkpointRouteCheck::draftProblems(shown.rows, shown.pendingIndex);
    check(problemWith(problems, "#1 (not confirmed)", "not linked"),
          "an unconfirmed unlink is checked as shown and marked not confirmed");
    self.cpc = undefined;
}

// Whether one of the problems starts with the label and contains the text.
problemWith(problems, label, text)
{
    for (i = 0; i < problems.size; i++)
    {
        if (getSubStr(problems[i], 0, label.size + 1) == label + ":" && isSubStr(problems[i], text))
        {
            return true;
        }
    }
    return false;
}

// A floor found by a trace near the teleport's destination, where players stand. The
// same area on it is clean, 40 units up it floats, and 40 units down it lies under it.
checkFloorReport(trigger)
{
    destination = getEnt(trigger.target, "targetname");
    floorTrace = bulletTrace(destination.origin + (0, 0, 16), destination.origin - (0, 0, 256),
                             false, undefined);
    check(floorTrace["fraction"] < 1 && floorTrace["normal"][2] > 0.7,
          "a floor lies under the teleport destination");
    floorPoint = floorTrace["position"];
    scene = openCJ\checkpointRouteCheck::checkScene();
    onFloor = gameplayCheckpoint(squareAt(floorPoint), undefined);
    onFloor.checkpointsFromStart = 5;
    check(!problemWith(openCJ\checkpointRouteCheck::publishedProblems(onFloor, scene), "#5", "floor"),
          "an area on the floor has no floor problem");
    floating = gameplayCheckpoint(squareAt(floorPoint + (0, 0, 40)), undefined);
    floating.checkpointsFromStart = 6;
    check(problemWith(openCJ\checkpointRouteCheck::publishedProblems(floating, scene), "#6",
                      "40 units above the floor"),
          "an area 40 units over the floor is reported with its distance");
    floating.heightAbove = 0;
    floating.onGround = false;
    check(!problemWith(openCJ\checkpointRouteCheck::publishedProblems(floating, scene), "#6", "floor"),
          "an area without the ground rule has no floor problem");
    buried = gameplayCheckpoint(squareAt(floorPoint - (0, 0, 40)), undefined);
    buried.checkpointsFromStart = 7;
    problems = openCJ\checkpointRouteCheck::publishedProblems(buried, scene);
    check(problemWith(problems, "#7", "below the floor") && problemWith(problems, "#7", "!cp height 37"),
          "an area 40 units under the floor suggests the added height that reaches it");
    buried.heightAbove = 37;
    check(!problemWith(openCJ\checkpointRouteCheck::publishedProblems(buried, scene), "#7", "floor"),
          "the suggested added height clears the floor problem");
}

squareAt(centre)
{
    halfSideUnits = 8;
    points = [];
    points[0] = centre + (0 - halfSideUnits, 0 - halfSideUnits, 0);
    points[1] = centre + (halfSideUnits, 0 - halfSideUnits, 0);
    points[2] = centre + (halfSideUnits, halfSideUnits, 0);
    points[3] = centre + (0 - halfSideUnits, halfSideUnits, 0);
    return points;
}

// mp_qube: an area drawn on top of a moving platform without a link is reported with the
// command that links it.
checkPlatformReport()
{
    platforms = getEntArray("script_brushmodel", "classname");
    check(platforms.size > 0, "mp_qube has script brush platforms");
    if (platforms.size == 0)
    {
        return;
    }
    bounds = openCJ\checkpointTrigger::worldBounds(platforms[0]);
    top = ((bounds.mins[0] + bounds.maxs[0]) / 2, (bounds.mins[1] + bounds.maxs[1]) / 2, bounds.maxs[2]);
    onPlatform = gameplayCheckpoint(squareAt(top), undefined);
    onPlatform.checkpointsFromStart = 2;
    problems = openCJ\checkpointRouteCheck::publishedProblems(onPlatform,
                                                            openCJ\checkpointRouteCheck::checkScene());
    check(problemWith(problems, "#2", "on platform") && problemWith(problems, "#2", "!cp link"),
          "an unlinked area on a script brush is reported with the link command");
}

check(passed, label)
{
    level.triggerChecks++;
    if (isDefined(passed) && passed)
    {
        printf("CPC TRIGGER PASS " + label + "\n");
    }
    else
    {
        level.triggerFailures++;
        printf("CPC TRIGGER FAIL " + label + "\n");
    }
}

reportCompletion()
{
    printf("CPC TRIGGER COMPLETE failures=" + level.triggerFailures + " checks=" +
           level.triggerChecks + "\n");
}
