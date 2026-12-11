#include openCJ\util;

// Jump stats panel (HUD setting "jumpstats", also !jumpstats): after each landing
// or load, how close the jump came to what the movement allowed - strafe
// efficiency and bounce. The engine measures it for players who turned it on
// (server-ext/opencj_jumpstats.cpp); display only, it never changes movement or runs.

onInit()
{
    if (getCodVersion() != 4)
    {
        return;
    }
    // Help is chat text, where a % turns into a dot, so it says "percent".
    openCJ\settings::addSettingBool("jumpstats", false,
        "Show a jump stats panel after each landing or load. " +
        "Strafes: how many strafes the jump had and their average efficiency over the " +
        "whole jump, time between strafes included. " +
        "Strafe percent: each strafe's speed gain as a share of the most the engine " +
        "allowed at your FPS and direction. " +
        "Bounce: your speed into the bounce face and the angle (90 is head-on, 0 along " +
        "the face). " +
        "Height: how much of the possible height the bounce gave. A bounce lifts you at " +
        "most to takeoff height + 39; max means you got all of it, and the u/s shown is " +
        "the extra upward speed the cap threw away. " +
        "Usage: !jumpstats [on/off]", ::_onSetting);
}

// Fields of takeJumpStatsReport(), documented at Gsc_JumpStats_TakeReport: the
// strafe count, the jump's efficiency, six strafe slots, the strafes not shown,
// then five bounce fields.
reportFieldCount()
{
    return 14;
}

onPlayerConnected()
{
    if (getCodVersion() != 4)
    {
        return;
    }
    self.jumpStatsOn = false;
    self _hidePanel();
}

// The panel shows the player's own jumps; hide it while spectating.
onSpawnSpectator()
{
    if (getCodVersion() != 4)
    {
        return;
    }
    self _hidePanel();
}

// A load ends the jump in progress and shows it, landed or not. Called before
// the load moves the player.
onLoadPosition()
{
    if (getCodVersion() != 4 || !self _isOn())
    {
        return;
    }
    self endJumpStats(true);
}

// A spawn ends the jump in progress without showing it.
onSpawnPlayer()
{
    if (getCodVersion() != 4 || !self _isOn())
    {
        return;
    }
    self endJumpStats(false);
}

_isOn()
{
    return isDefined(self.jumpStatsOn) && self.jumpStatsOn;
}

// Runs when the stored setting loads and whenever it changes (menu or command).
_onSetting(enabled)
{
    if (getCodVersion() != 4)
    {
        return;
    }
    if (enabled)
    {
        self _turnOn();
    }
    else
    {
        self _turnOff();
    }
}

_turnOn()
{
    self.jumpStatsOn = true;
    self setJumpStatsEnabled(true);
    self notify("jumpstats_restart");
    self thread _showReports();
}

_turnOff()
{
    self.jumpStatsOn = false;
    self setJumpStatsEnabled(false);
    self notify("jumpstats_restart");
    self _hidePanel();
}

// The engine keeps only the newest ended jump. Each server frame takes it; a
// report waits only for the send interval or a backed-up reliable queue, and a
// newer report replaces it.
_showReports()
{
    self endon("disconnect");
    self endon("jumpstats_restart");
    // Landings or loads in quick succession (a load bind) must not flood the
    // client's reliable commands: at most one report per interval, none while the
    // queue is backed up, and only the newest report waits.
    minIntervalMs = 100;
    reliableBacklogLimit = 16;
    pendingReport = undefined;
    lastSentMs = 0;
    for (;;)
    {
        wait 0.05;
        report = self takeJumpStatsReport();
        if (isDefined(report))
        {
            pendingReport = report;
        }
        if (!isDefined(pendingReport))
        {
            continue;
        }
        if (getTime() - lastSentMs < minIntervalMs)
        {
            continue;
        }
        if (self getQueuedReliableMessages() > reliableBacklogLimit)
        {
            continue;
        }
        self _showReport(pendingReport);
        pendingReport = undefined;
        lastSentMs = getTime();
    }
}

// Send one report's numbers to the panel. Percent signs and colours are added by
// the menu: the network turns a sent % into a dot. Parentheses travel as dvar
// text, so the menu never needs them in its own strings.
_showReport(report)
{
    if (!isDefined(report) || report.size != reportFieldCount())
    {
        return;
    }
    firstStrafeField = 2;
    strafeSlots = 6;
    strafeCount = report[0];
    notShownCount = report[firstStrafeField + strafeSlots];
    notShownText = "";
    if (notShownCount > 0)
    {
        notShownText = "(+" + notShownCount + ")";
    }
    bounceField = firstStrafeField + strafeSlots + 1;
    self setClientCvars(
        "opencj_js_count", strafeCount,
        "opencj_js_strafes", strafeCount + " (avg ",
        "opencj_js_close", ")",
        "opencj_js_eff", report[1],
        "opencj_js_s0", report[2],
        "opencj_js_s1", report[3],
        "opencj_js_s2", report[4],
        "opencj_js_s3", report[5],
        "opencj_js_s4", report[6],
        "opencj_js_s5", report[7],
        "opencj_js_more", notShownText,
        "opencj_js_bounce", report[bounceField],
        "opencj_js_bspeed", report[bounceField + 1],
        "opencj_js_bangle", report[bounceField + 2],
        "opencj_js_bheight", report[bounceField + 3],
        "opencj_js_bover", report[bounceField + 4],
        "opencj_js_visible", 1);
}

_hidePanel()
{
    self setClientCvar("opencj_js_visible", 0);
}
