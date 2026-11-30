#include openCJ\util;

// Event functions

onInit()
{
    level.statisticsStrings_secondsPlayed = "secondsPlayed";
    level.statisticsStrings_saveCount = "saveCount";
    level.statisticsStrings_loadCount = "loadCount";
    level.statisticsStrings_explosiveLaunches = "explosiveLaunches";
    level.statisticsStrings_explosiveJumps = "explosiveJumps";
    level.statisticsStrings_doubleExplosives = "doubleExplosives";
    level.statisticsStrings_jumpCount = "jumpCount";
    level.statisticsStrings_lastExplosiveFiredTime = "lastExplosiveFiredTime";
    level.statisticsStrings_lastJumpTime = "lastJumpTime";
    level.statisticsStrings_usedEle = "usedEle";
    level.statisticsStrings_usedAnyPct = "usedAnyPct";
    level.statisticsStrings_usedTAS = "usedTAS";
    level.statisticsStrings_route = "route";
    level.statisticsStrings_progress = "progress";
    level.statisticsStrings_routeChoices = "routeChoices";
    level.statisticsStrings_FPSMode = "FPSMode";
}

onPlayerConnect()
{
    self.statistics = [];
    clear(); // Initialize the variables
}

onRunCreated()
{
    clear(); // Marks statistics as needing to be updated
}

onRunStopped()
{
    clear(); // Marks statistics as needing to be updated
}

onSpectatorClientChanged(newClient)
{
    self.shouldStatisticsBeUpdated = true;
}

onSpawnPlayer()
{
    self.shouldStatisticsBeUpdated = true;
}

clear()
{
    self.statistics[level.statisticsStrings_secondsPlayed] = 0;
    self.statistics[level.statisticsStrings_saveCount] = 0;
    self.statistics[level.statisticsStrings_loadCount] = 0;
    self.statistics[level.statisticsStrings_explosiveLaunches] = 0;
    self.statistics[level.statisticsStrings_explosiveJumps] = 0;
    self.statistics[level.statisticsStrings_doubleExplosives] = 0;
    self.statistics[level.statisticsStrings_jumpCount] = 0;
    self.statistics[level.statisticsStrings_lastExplosiveFiredTime] = 0;
    self.statistics[level.statisticsStrings_lastJumpTime] = 0;
    self.statistics[level.statisticsStrings_usedEle] = false;
    self.statistics[level.statisticsStrings_usedAnyPct] = false;
    self.statistics[level.statisticsStrings_usedTAS] = false;
    self.statistics[level.statisticsStrings_route] = "";
    self.statistics[level.statisticsStrings_progress] = "";
    self.statistics[level.statisticsStrings_routeChoices] = [];
    self.statistics[level.statisticsStrings_FPSMode] = "";

    self.shouldStatisticsBeUpdated = true;
}

whileAlive()
{
    if(self isOnGround())
    {
        self.statistics[level.statisticsStrings_lastJumpTime] = undefined;
    }

    // Time
    secondsPlayed = self.statistics[level.statisticsStrings_secondsPlayed];
    self.statistics[level.statisticsStrings_secondsPlayed] = self openCJ\playTime::getSecondsPlayed();
    if (self.statistics[level.statisticsStrings_secondsPlayed] != secondsPlayed)
    {
        self.shouldStatisticsBeUpdated = true;
    }

    // FPS
    FPSMode = self.statistics[level.statisticsStrings_FPSMode];
    self.statistics[level.statisticsStrings_FPSMode] = openCJ\fps::getCurrentFPSMode();
    if (self.statistics[level.statisticsStrings_FPSMode] != FPSMode)
    {
        self.shouldStatisticsBeUpdated = true;
    }

    // Ele, any%, TAS
    hasUsedEle = self.statistics[level.statisticsStrings_usedEle];
    hasUsedAnyPct = self.statistics[level.statisticsStrings_usedAnyPct];
    hasUsedHardTAS = self.statistics[level.statisticsStrings_usedTAS];
    self.statistics[level.statisticsStrings_usedEle] = self openCJ\elevate::hasUsedEle();
    self.statistics[level.statisticsStrings_usedAnyPct] = self openCJ\anyPct::hasAnyPct();
    self.statistics[level.statisticsStrings_usedTAS] = self openCJ\tas::hasHardTAS();

    if ((self.statistics[level.statisticsStrings_usedEle] != hasUsedEle) || (self.statistics[level.statisticsStrings_usedAnyPct] != hasUsedAnyPct) || (self.statistics[level.statisticsStrings_usedTAS] != hasUsedHardTAS))
    {
        self.shouldStatisticsBeUpdated = true;
    }
}

_updateProgress()
{
    currentCheckpoint = self openCJ\checkpoints::getCurrentCheckpoint();
    shouldClear = false;
    if (!self openCJ\anyPct::hasAnyPct() && self openCJ\playerRuns::hasRunStarted() && isDefined(currentCheckpoint))
    {
        route = openCJ\checkpoints::getRouteNameForCheckpoint(currentCheckpoint);
        ends = openCJ\checkpoints::getEndCheckpoints(currentCheckpoint);
        if (!isDefined(route) && ends.size > 1)
        {
            route = "Shared";
        }
        routeChoices = [];
        if (!self openCJ\playerRuns::isRunFinished())
        {
            routeChoices = self openCJ\checkpointPointers::nextRouteChoices();
        }
        // The map's virtual start has no route and is not marked as a branch, so the
        // check above misses it, yet its first checkpoints can already split into routes.
        if (!isDefined(route) && routeChoices.size > 1)
        {
            route = "Shared";
        }
        if(isDefined(route))
        {
            // Route
            self.statistics[level.statisticsStrings_route] = route;
            self.statistics[level.statisticsStrings_routeChoices] = routeChoices;

            // Progress
            if (self openCJ\playerRuns::isRunFinished())
            {
                self.statistics[level.statisticsStrings_progress] = "Finished";
            }
            else
            {
                currentCp = self openCJ\checkpoints::getCurrentCheckpoint();
                nrPassedCps = 0;
                nrRemainingCps = undefined;
                if (isDefined(currentCp))
                {
                    nrPassedCps = openCJ\checkpoints::getPassedCheckpointCount(currentCp);
                    nrRemainingCps = openCJ\checkpoints::getRemainingCheckpointCount(currentCp);
                    if (isDefined(nrRemainingCps))
                    {
                        nrTotalCps = nrPassedCps + nrRemainingCps;
                        percentage = int((nrPassedCps / (nrPassedCps + nrRemainingCps)) * 100);
                        self.statistics[level.statisticsStrings_progress] = nrPassedCps + " / " + nrTotalCps + " (" + percentage + "'/.)";
                    }
                    else
                    {
                        self.statistics[level.statisticsStrings_progress] = nrPassedCps + " / ?";
                    }
                }
            }
        }
        else
        {
            shouldClear = true;
        }
    }
    else
    {
        shouldClear = true;
    }

    if (shouldClear)
    {
        self.statistics[level.statisticsStrings_route] = undefined;
        self.statistics[level.statisticsStrings_progress] = undefined;
        self.statistics[level.statisticsStrings_routeChoices] = [];
    }
    self.shouldStatisticsBeUpdated = true;
}

increaseAndGetSaveCount()
{
    if(self openCJ\checkpointCreation::isEditing() || self openCJ\playerRuns::isRunFinished())
    {
        return -1;
    }

    self.statistics[level.statisticsStrings_saveCount]++;
    self.shouldStatisticsBeUpdated = true;
    return self.statistics[level.statisticsStrings_saveCount];
}

onRunFinished()
{
    self _updateProgress(); // Marks statistics as needing to be updated
}

onRunStarted()
{
    self _updateProgress(); // Marks statistics as needing to be updated
}

onCheckpointsChanged()
{
    self _updateProgress(); // Marks statistics as needing to be updated
}

onLoadPosition()
{
    if(self openCJ\checkpointCreation::isEditing() || self openCJ\playerRuns::isRunFinished())
    {
        return;
    }

    self.statistics[level.statisticsStrings_loadCount]++;
    self _updateProgress(); // Marks statistics as needing to be updated
}

onPlayerDamage(inflictor, attacker, damage, flags, meansOfDeath, weapon, vPoint, vDir, hitLoc, psOffsetTime)
{
    if(self openCJ\checkpointCreation::isEditing() || self openCJ\playerRuns::isRunFinished())
    {
        return;
    }

    if(self openCJ\weapons::isGrenade(weapon) && !self isOnGround())
    {
        self.statistics[level.statisticsStrings_explosiveJumps]++;
        self.shouldStatisticsBeUpdated = true;
    }
}

onGrenadeThrow(nade, name)
{
    if(self openCJ\checkpointCreation::isEditing() || self openCJ\playerRuns::isRunFinished())
    {
        return;
    }

    self.statistics[level.statisticsStrings_explosiveLaunches]++;
    self.shouldStatisticsBeUpdated = true;
}

onJump()
{
    if(self openCJ\checkpointCreation::isEditing() || self openCJ\playerRuns::isRunFinished())
    {
        return;
    }

    self.statistics[level.statisticsStrings_jumpCount]++;
    self.statistics[level.statisticsStrings_lastJumpTime] = getTime();
    self.shouldStatisticsBeUpdated = true;
}

onRPGFired(rpg, name)
{
    if(self openCJ\checkpointCreation::isEditing() || self openCJ\playerRuns::isRunFinished())
    {
        return;
    }

    // An RPG was fired
    self.statistics[level.statisticsStrings_explosiveLaunches]++;

    if(!self isOnGround())
    {
        // Check if a second RPG was fired
        if(isDefined(self.statistics[level.statisticsStrings_lastJumpTime]) && isDefined(self.statistics[level.statisticsStrings_lastExplosiveFiredTime]) &&
            (self.statistics[level.statisticsStrings_lastExplosiveFiredTime] >= self.statistics[level.statisticsStrings_lastJumpTime]))
        {
            self.statistics[level.statisticsStrings_doubleExplosives]++;
            if (!self openCJ\checkpoints::nextAllowsDoubleRPG())
            {
                self iprintlnbold("^1Double rpg detected");
                self openCJ\cheating::setCheating(true);
            }
        }

        // We aren't on ground, so this counts as an RPG jump
        self.statistics[level.statisticsStrings_explosiveJumps]++;
        self.statistics[level.statisticsStrings_lastExplosiveFiredTime] = getTime();
    }
    self.shouldStatisticsBeUpdated = true;
}

// Logic functions

haveStatisticsChanged()
{
    return self.shouldStatisticsBeUpdated;
}

setHasUpdatedStatistics()
{
    self.shouldStatisticsBeUpdated = false;
}

// Getters/setters

getRouteAndProgress()
{
    str = "";
    choices = self.statistics[level.statisticsStrings_routeChoices];
    if (isDefined(choices) && choices.size > 1)
    {
        // Name the routes ahead instead of "Shared". A second line, when needed,
        // takes the progress line's place until the player has chosen.
        choiceLines = routeChoiceLines(choices);
        str += choiceLines[0] + "\n";
        if (choiceLines.size > 1)
        {
            str += choiceLines[1];
        }
        else if (isDefined(self.statistics[level.statisticsStrings_progress]))
        {
            str += "Progress: " + self.statistics[level.statisticsStrings_progress];
        }
        return str;
    }
    if (isDefined(self.statistics[level.statisticsStrings_route]) && (self.statistics[level.statisticsStrings_route] != ""))
    {
        str += "Route: " + self.statistics[level.statisticsStrings_route] + "\n";
        if (isDefined(self.statistics[level.statisticsStrings_progress]))
        {
            str += "Progress: " + self.statistics[level.statisticsStrings_progress];
        }
    }
    return str;
}

// Lay out route choices as at most two lines, each within the width of the statistics
// column. The run mode icons start beside the last two lines; the widest text designed
// for that gap is "Progress: 25 / 25 (100%)" (24 characters), so stay below it.
// Color codes take no width. Names that do not fit are counted as "+N".
routeChoiceLines(choices)
{
    maximumVisibleCharacters = 22;
    maximumLines = 2;
    lines = [];
    text = "Route: ";
    visibleLength = text.size;
    namesOnLine = 0;
    for (i = 0; i < choices.size; i++)
    {
        name = toUpper(getSubStr(choices[i].name, 0, 1)) + getSubStr(choices[i].name, 1);
        separator = "";
        if (namesOnLine > 0)
        {
            separator = " / ";
        }
        fits = visibleLength + separator.size + name.size <= maximumVisibleCharacters;
        if (!fits && namesOnLine > 0)
        {
            if (lines.size + 1 >= maximumLines)
            {
                lines[lines.size] = text + " +" + (choices.size - i);
                return lines;
            }
            lines[lines.size] = text;
            text = "";
            visibleLength = 0;
            namesOnLine = 0;
            separator = "";
        }
        text += separator + _routeColorCode(choices[i].color) + name + "^7";
        visibleLength += separator.size + name.size;
        namesOnLine++;
    }
    lines[lines.size] = text;
    return lines;
}

// Text can only use CoD4's fixed color codes; pick the one nearest the route color,
// which also tints that route's markers. Routes without an authored color stay white.
_routeColorCode(color)
{
    if (!isDefined(color))
    {
        return "^7";
    }
    codes = [];
    codeColors = [];
    codes[0] = "^1";
    codeColors[0] = (1, 0, 0);
    codes[1] = "^2";
    codeColors[1] = (0, 1, 0);
    codes[2] = "^3";
    codeColors[2] = (1, 1, 0);
    codes[3] = "^4";
    codeColors[3] = (0, 0, 1);
    codes[4] = "^5";
    codeColors[4] = (0, 1, 1);
    codes[5] = "^6";
    codeColors[5] = (1, 0, 1);
    codes[6] = "^7";
    codeColors[6] = (1, 1, 1);
    nearestIndex = 6;
    nearestDistanceSquared = distanceSquared(color, codeColors[6]);
    for (i = 0; i < codes.size; i++)
    {
        colorDistanceSquared = distanceSquared(color, codeColors[i]);
        if (colorDistanceSquared < nearestDistanceSquared)
        {
            nearestDistanceSquared = colorDistanceSquared;
            nearestIndex = i;
        }
    }
    return codes[nearestIndex];
}

setJumpCount(val)
{
    self.statistics[level.statisticsStrings_jumpCount] = val;
    self.shouldStatisticsBeUpdated = true;
}

getJumpCount()
{
    return self.statistics[level.statisticsStrings_jumpCount];
}

setLoadCount(value)
{
    self.statistics[level.statisticsStrings_loadCount] = value;
    self.shouldStatisticsBeUpdated = true;
}

getLoadCount()
{
    return self.statistics[level.statisticsStrings_loadCount];
}

setSaveCount(value)
{
    self.statistics[level.statisticsStrings_saveCount] = value;
    self.shouldStatisticsBeUpdated = true;
}

getSaveCount()
{
    return self.statistics[level.statisticsStrings_saveCount];
}

setExplosiveJumps(amount) // RPG jumps, nade jumps
{
    if(self openCJ\checkpointCreation::isEditing() || self openCJ\playerRuns::isRunFinished())
    {
        return;
    }

    self.statistics[level.statisticsStrings_explosiveJumps] = amount;
    self.shouldStatisticsBeUpdated = true;
}

getExplosiveJumps()
{
    return self.statistics[level.statisticsStrings_explosiveJumps];
}

setExplosiveLaunches(value) // RPG shots, nade throws
{
    self.statistics[level.statisticsStrings_explosiveLaunches] = value;
    self.shouldStatisticsBeUpdated = true;
}

getExplosiveLaunches()
{
    return self.statistics[level.statisticsStrings_explosiveLaunches];
}

setDoubleExplosives(amount) // Double RPGs
{
    if(self openCJ\checkpointCreation::isEditing() || self openCJ\playerRuns::isRunFinished())
    {
        return;
    }

    self.statistics[level.statisticsStrings_doubleExplosives] = amount;
    self.shouldStatisticsBeUpdated = true;
}

getDoubleExplosives()
{
    return self.statistics[level.statisticsStrings_doubleExplosives];
}

setFPSMode(mode)
{
    self.statistics[level.statisticsStrings_FPSMode] = mode;
    self.shouldStatisticsBeUpdated = true;
}

getFPSMode()
{
    return self.statistics[level.statisticsStrings_FPSMode];
}

getUsedEle()
{
    return self.statistics[level.statisticsStrings_usedEle];
}

getUsedAnyPct()
{
    return self.statistics[level.statisticsStrings_usedAnyPct];
}

getUsedTAS()
{
    return self.statistics[level.statisticsStrings_usedTAS];
}
