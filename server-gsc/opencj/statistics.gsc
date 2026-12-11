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
    level.statisticsStrings_allowedExceptions = "allowedExceptions";

    // Advances in pixels of CoD4's fonts/normalFont (16 px high), read from
    // localized_code_post_gfx_mp.ff. Characters not listed advance 7 px, the most
    // common width; the double quote and backslash (4 px) are counted as 7.
    level.statisticsGlyphWidths = [];
    level.statisticsGlyphWidths[2] = " '";
    level.statisticsGlyphWidths[3] = ",.:;I_ijl|";
    level.statisticsGlyphWidths[4] = "!-/frt";
    level.statisticsGlyphWidths[5] = "()*T[]{}";
    level.statisticsGlyphWidths[6] = "ACEFJLVXYZacegkosvxz";
    level.statisticsGlyphWidths[8] = "#HNw";
    level.statisticsGlyphWidths[9] = "&MW";
    level.statisticsGlyphWidths[10] = "@m";
    level.statisticsDefaultGlyphWidth = 7;
    // hud.menu draws the statistics text at x = 6 with textscale 0.25. The engine scales
    // a 16 px font by 0.25 * 48 / 16, so one font pixel is 0.75 screen units.
    level.statisticsTextX = 6;
    level.statisticsUnitsPerFontPixel = 0.75;
    // Space kept between the route line and the first run mode icon, in screen units.
    level.statisticsIconMargin = 4;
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
    self.statistics[level.statisticsStrings_allowedExceptions] = "";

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
    hasUsedTAS = self.statistics[level.statisticsStrings_usedTAS];
    self.statistics[level.statisticsStrings_usedEle] = self openCJ\elevate::hasUsedEle();
    self.statistics[level.statisticsStrings_usedAnyPct] = self openCJ\anyPct::hasAnyPct();
    self.statistics[level.statisticsStrings_usedTAS] = self openCJ\tas::isTASRun();

    if ((self.statistics[level.statisticsStrings_usedEle] != hasUsedEle) || (self.statistics[level.statisticsStrings_usedAnyPct] != hasUsedAnyPct) || (self.statistics[level.statisticsStrings_usedTAS] != hasUsedTAS))
    {
        self.shouldStatisticsBeUpdated = true;
    }

    // Exceptions of the next section. Polled rather than updated from events, because
    // a checkpoint pass, load, pause, resume, finish and the editor all change them.
    allowedExceptions = self openCJ\checkpoints::allowedExceptionsLine();
    if (self.statistics[level.statisticsStrings_allowedExceptions] != allowedExceptions)
    {
        self.statistics[level.statisticsStrings_allowedExceptions] = allowedExceptions;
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
            // Allowed only on the way to the allowing checkpoint; the next checkpoint decides.
            if (self openCJ\checkpoints::nextAllowsDoubleRPG() ||
                self openCJ\checkpoints::splitAllowsException("rpg"))
            {
                self openCJ\splitExceptions::setPending("rpg");
            }
            else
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

// The width in font pixels of text without color codes, as fonts/normalFont draws it.
hudTextWidth(text)
{
    width = 0;
    widths = getArrayKeys(level.statisticsGlyphWidths);
    for (i = 0; i < text.size; i++)
    {
        glyphWidth = level.statisticsDefaultGlyphWidth;
        for (j = 0; j < widths.size; j++)
        {
            if (isSubStr(level.statisticsGlyphWidths[widths[j]], text[i]))
            {
                glyphWidth = widths[j];
                break;
            }
        }
        width += glyphWidth;
    }
    return width;
}

// The widest route line in font pixels: from the statistics text to just before the
// first run mode icon (hudruninfo.gsc), which sits beside the route and progress lines.
routeLineWidthLimit()
{
    availableUnits = level.firstIconX - level.statisticsTextX - level.statisticsIconMargin;
    return availableUnits / level.statisticsUnitsPerFontPixel;
}

// Lay out route choices as at most two lines that each end before the run mode icons.
// Color codes take no width. Names that do not fit are counted as "+N"; on the last
// line, room for that count is kept while more names follow.
routeChoiceLines(choices)
{
    maximumWidth = routeLineWidthLimit();
    maximumLines = 2;
    lines = [];
    text = "Route: ";
    width = hudTextWidth(text);
    namesOnLine = 0;
    for (i = 0; i < choices.size; i++)
    {
        name = toUpper(getSubStr(choices[i].name, 0, 1)) + getSubStr(choices[i].name, 1);
        separator = "";
        if (namesOnLine > 0)
        {
            separator = " / ";
        }
        isLastLine = lines.size + 1 >= maximumLines;
        reservedWidth = 0;
        if (isLastLine && i + 1 < choices.size)
        {
            reservedWidth = hudTextWidth(" +" + (choices.size - i - 1));
        }
        fits = width + hudTextWidth(separator + name) + reservedWidth <= maximumWidth;
        if (!fits && namesOnLine > 0)
        {
            if (isLastLine)
            {
                lines[lines.size] = text + " +" + (choices.size - i);
                return lines;
            }
            lines[lines.size] = text;
            text = "";
            width = 0;
            namesOnLine = 0;
            separator = "";
        }
        text += separator + routeColorCode(choices[i].color) + name + "^7";
        width += hudTextWidth(separator + name);
        namesOnLine++;
    }
    lines[lines.size] = text;
    return lines;
}

// Text can only use CoD4's fixed color codes; pick the one nearest the route color,
// which also tints that route's markers. Routes without an authored color stay white.
routeColorCode(color)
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

// The run HUD's "Allowed" line for the current section; empty when there is none.
getAllowedExceptions()
{
    return self.statistics[level.statisticsStrings_allowedExceptions];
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
