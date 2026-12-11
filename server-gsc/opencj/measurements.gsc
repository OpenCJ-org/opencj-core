#include openCJ\util;

onInit()
{
    openCJ\commands_base::registerCommand(
        "measure",
        "Shoot two points to measure X, Y and Z distances. Use !measure again to cancel.",
        ::onCommandMeasure, 0, 0);

    heightCommand = openCJ\commands_base::registerCommand(
        "height", "Set a height goal", ::onCommandMeasureHeight, 0, 0);
    openCJ\commands_base::addAlias(heightCommand, "mb");

    gapCommand = openCJ\commands_base::registerCommand(
        "gap", "Measure a gap", ::onCommandMeasureGap, 0, 0);
    openCJ\commands_base::addAlias(gapCommand, "mg");

    openCJ\settings::addSettingBool(
        "rpgtiming", true, "Enable RPG timing prints", undefined);
    openCJ\settings::addSettingBool(
        "rpgangle", false, "Enable RPG angle prints", ::onCommandRPGAngle);
}

onCommandRPGAngle(val)
{
    if (val && !self openCJ\settings::getSetting("rpgtiming"))
    {
        self openCJ\settings::setSettingByScript("rpgtiming", true); // If you want angle information, you also get timing
    }
}

// RPG timing against a bounce less than half a second apart: "late" when the RPG
// came after the bounce, "early" before it, "perfect" when both have the same
// command time. Undefined without such a pair.
getRPGTiming(calledByRPGFired, eventTime)
{
    thresholdMs = 500;
    timing = undefined;
    if (calledByRPGFired)
    {
        // Bounce (already) occurred in last <thresholdMs> ms
        if (isDefined(self.bounceTime) && (self.bounceTime > (eventTime - thresholdMs)))
        {
            timing = spawnStruct();
            timing.kind = "late";
            timing.ms = eventTime - self.bounceTime;
            if (timing.ms == 0)
            {
                timing.kind = "perfect";
            }
        }
    }
    else if (isDefined(self.rpgTime) && (self.rpgTime > (eventTime - thresholdMs)))
    {
        // RPG was (already) fired in last <thresholdMs> ms
        timing = spawnStruct();
        timing.ms = eventTime - self.rpgTime;
        timing.kind = "early";
        if (timing.ms == 0)
        {
            timing.kind = "perfect";
        }
    }
    return timing;
}

// Colour band of a late RPG by how long after the bounce it came: 0 up to 16 ms,
// 1 up to 32, 2 up to 64, 3 later. A late push lifts less because vertical speed
// has dropped by then: about 0.064 units of height per ms at the stock push, the
// same at every FPS (1 unit at 16 ms, 4 at 64). An early push is lost in the
// bounce instead, which costs far more.
getRPGLateBand(ms)
{
    if (ms <= 16)
    {
        return 0;
    }
    if (ms <= 32)
    {
        return 1;
    }
    if (ms <= 64)
    {
        return 2;
    }
    return 3;
}

// Chat colour code of a late RPG's band; colour codes have no orange, so band 2
// prints yellow like band 1.
_rpgLateColour(ms)
{
    band = getRPGLateBand(ms);
    if (band == 0)
    {
        return "^2";
    }
    if (band == 3)
    {
        return "^1";
    }
    return "^3";
}

// Chat print of an RPG timing for players with the rpgtiming setting, with the
// angle when rpgangle is on too.
printRPGTiming(timing)
{
    if (!isDefined(timing) || !self openCJ\settings::getSetting("rpgtiming"))
    {
        return;
    }

    // Determine RPG angle string
    angleStr = undefined;
    if (self openCJ\settings::getSetting("rpgangle") && isDefined(self.rpgAngle))
    {
        if (self.rpgAngle == 85)
        {
            angleStr = "perfect";
        }
        else
        {
            angleStr = floatToFixedDecimalString(self.rpgAngle, 2);
        }
        angleStr = " (angle: " + angleStr + ")";
    }
    else
    {
        angleStr = "";
    }

    if (timing.kind == "late")
    {
        self iprintlnSpectators(_rpgLateColour(timing.ms) + "RPG was late by " + timing.ms + "ms" +
                                angleStr);
    }
    else if (timing.kind == "perfect")
    {
        self iprintlnSpectators("^6RPG timing was perfect" + angleStr);
    }
    else
    {
        self iprintlnSpectators("^1RPG was early by " + timing.ms + "ms" + angleStr);
    }
}

onCommandMeasureHeight(args)
{
    if (isDefined(self.heightGoal))
    {
        self.heightGoal = undefined;
        self sendLocalChatMessage("Cleared height goal", false);
    }
    else
    {
        self.heightGoal = self getOrigin()[2];
        self sendLocalChatMessage("Set height goal to: " + self.heightGoal, false);
    }
    self resetMaxHeight();
}

_measurement() // Call from thread
{
    self endon("disconnect");

    self iprintlnbold("Shoot at the first location");
    self waittill("measured", loc1);
    self iprintln("loc1: " + loc1);
    self iprintln("Shoot at the second location");
    self waittill("measured", loc2);
    self iprintln("loc2: " + loc2);

    useIdx = 0;
    xDiff = abs(loc1[0] - loc2[0]);
    yDiff = abs(loc1[1] - loc2[1]);
    zDiff = abs(loc1[2] - loc2[2]);
    if (yDiff > xDiff)
    {
        useIdx = 1;
    }
    if (zDiff > abs(loc1[useIdx] - loc2[useIdx]))
    {
        useIdx = 2;
    }

    diff = abs(loc1[useIdx] - loc2[useIdx]);
    self iprintlnBoldSpectators("Gap: " + diff);

    self.isMeasuringGap = undefined;
}

onCommandMeasureGap(args)
{
    if (!isDefined(self.isMeasuringGap))
    {
        self.isMeasuringGap = true;
        self thread _measurement();
    }
}

onOnGround(isOnGround)
{
    if (!isOnGround)
    {
        return;
    }

    self _handleHeightDiff();
}

onWeaponFired() // Call from thread. Firing weapon is used to measure gaps
{
    if (!isDefined(self.isMeasuringGap) && !isDefined(self.measureHud))
    {
        return;
    }

    maxTraceDistanceUnits = 10000;
    eyePosition = self getEyePos();
    aimDirection = anglesToForward(self getPlayerAngles());
    traceEnd = eyePosition + vectorScale(aimDirection, maxTraceDistanceUnits);
    trace = bulletTrace(eyePosition, traceEnd, false, self);
    if (isDefined(self.measureHud))
    {
        self acceptMeasureTrace(trace);
    }
    if (!isDefined(self.isMeasuringGap))
    {
        return;
    }
    if (isDefined(trace) && isDefined(trace["position"]))
    {
        self notify("measured", trace["position"]);
    }
    else
    {
        self sendLocalChatMessage("Failed to measure, try again", true);
    }
}

onBounced()
{
    self.heightGoalBounced = true;
}

onSavePosition()
{
    self resetMaxHeight();
}

_handleHeightDiff()
{
    if (!isDefined(self.heightGoal))
    {
        return;
    }

    if (isDefined(self.heightGoalBounced) && self.heightGoalBounced)
    {
        maxReachedHeight = self getMaxHeight();
        diff = maxReachedHeight - self.heightGoal;
        diffAbsStr = floatToFixedDecimalString(abs(diff), 3);
        if (diff >= 0)
        {
            aboveStr = diffAbsStr + " units ^2above^7";

            // Check if player is on ground above height goal level. If not, they probably loaded as even though they had enough height, they did not land
            if (self getOrigin()[2] >= self.heightGoal)
            {
                // Player landed the bounce, auto-clear
                self.heightGoal = undefined;
                self iprintlnSpectators(aboveStr + ", cleared goal");
            }
            else
            {
                self iprintlnSpectators(aboveStr);
            }
        }
        else
        {
            self iprintlnSpectators(diffAbsStr + " units ^1below");
        }
        self.heightGoalBounced = false;
    }
    self resetMaxHeight();
}

// Absolute world-axis distances, in game units; independent of !gap.
onCommandMeasure(args)
{
    if (isDefined(self.measureHud))
    {
        self stopMeasure();
        self sendLocalChatMessage("Measuring cancelled", false);
        return;
    }
    if (self.sessionState != "playing")
    {
        self sendLocalChatMessage("Spawn before measuring", true);
        return;
    }
    self.measureFirst = undefined;
    self.measureHud = newClientHudElem(self);
    self.measureHud.alignx = "center";
    self.measureHud.aligny = "middle";
    self.measureHud.horzalign = "center";
    self.measureHud.vertalign = "middle";
    self.measureHud.y = 80;
    self.measureHud.fontscale = 1.6;
    self.measureHud.foreground = true;
    // Normal gameplay nearly fills the 31-element current HUD pool.
    self.measureHud.archived = true;
    self.measureHud.alpha = 1;
    self.measureHud.sort = 1;
    self.measureHud.hideWhenInMenu = true;
    self.measureHud setText("Shoot at the first point");
    self sendLocalChatMessage("Shoot at the first point", false);
    self thread stopMeasureOn("disconnect");
    self thread stopMeasureOn("death");
    self thread stopMeasureOn("spawned");
    self thread stopMeasureOn("spawned_spectator");
}

// Finishing one measurement also stops its other lifecycle listeners.
stopMeasureOn(eventName)
{
    self endon("measure_finished");
    self waittill(eventName);
    self stopMeasure();
}

stopMeasure()
{
    if (isDefined(self.measureHud))
    {
        self.measureHud destroy();
    }
    self.measureHud = undefined;
    self.measureFirst = undefined;
    self notify("measure_finished");
}

// A missed shot keeps the current point; a second hit reports and releases the HUD.
acceptMeasureTrace(trace)
{
    if (!isDefined(trace) || !isDefined(trace["position"]) || !isDefined(trace["fraction"]) ||
        trace["fraction"] >= 1)
    {
        self sendLocalChatMessage("No surface hit. Aim at a surface and shoot again.", true);
        return;
    }
    if (!isDefined(self.measureFirst))
    {
        self.measureFirst = trace["position"];
        self.measureHud setText("Shoot at the second point");
        self sendLocalChatMessage("Shoot at the second point", false);
        return;
    }
    result = measureResult(self.measureFirst, trace["position"]);
    self stopMeasure();
    self sendLocalChatMessage(result, false);
    self iprintlnbold(result);
}

measureResult(firstPoint, secondPoint)
{
    return "Distance (units): X: " + measureDecimal(abs(secondPoint[0] - firstPoint[0])) +
           "  Y: " + measureDecimal(abs(secondPoint[1] - firstPoint[1])) +
           "  Z: " + measureDecimal(abs(secondPoint[2] - firstPoint[2]));
}

measureDecimal(distanceUnits)
{
    // Axis distances are nonnegative. Round instead of truncating, retaining a trailing .0.
    roundedTenths = int(distanceUnits * 10 + 0.5);
    wholeUnits = int(roundedTenths / 10);
    return "" + wholeUnits + "." + (roundedTenths - wholeUnits * 10);
}
