#include openCJ\util;

// Jump stats panel (HUD setting "jumpstats", also !jumpstats): after each landing
// or load, how close the jump came to what the movement allowed - strafe
// efficiency, bounce and RPG. The engine measures the movement for players who
// turned it on (server-ext/opencj_jumpstats.cpp); the RPG row comes from the
// script's RPG and bounce events. Display only, it never changes movement or runs.

onInit()
{
    if (getCodVersion() != 4)
    {
        return;
    }
    // Help is chat text, where a % turns into a dot, so it says "percent".
    openCJ\settings::addSettingBool("jumpstats", false,
        "Shown when a jump with a bounce lands or is loaded; a bunny hop chain is one " +
        "jump. " +
        "Strafes: how many strafes the jump had and their combined efficiency; longer " +
        "strafes count more. " +
        "Strafe percent: each strafe's speed gain as a share of the most possible at your " +
        "FPS and direction. " +
        "Bounce: your speed into the bounce face and the angle (90 is head-on, 0 along " +
        "the face). " +
        "Height: the share of the possible bounce height (at most takeoff height + 39); " +
        "max means you got all of it. " +
        "RPG: milliseconds between the RPG and the bounce (perfect is the same moment), " +
        "and your firing angle (perfect is straight down or ahead). " +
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
    self _collectReport();
    // RPGs since a landing without a new jump belong to no jump.
    self.jumpStatsRPG = undefined;
}

// A new run (also !reset), a restored run, a stopped run (!saverun) and the
// checkpoint editor start somewhere else, so the panel of the play before goes
// away. Noclip and the other cheating states keep it: players practise jumps there.
onRunCreated()
{
    self clearPanel();
}

onRunRestored()
{
    self clearPanel();
}

onRunStopped()
{
    self clearPanel();
}

// Hides the panel and drops every jump that has not been shown yet, so a report of
// the play before cannot appear afterwards. A restore's load has already taken its
// jump when this runs (restoreRun loads before it reports the restore).
clearPanel()
{
    if (getCodVersion() != 4)
    {
        return;
    }
    if (self _isOn())
    {
        self endJumpStats(false);
        self takeJumpStatsReport();
    }
    self.jumpStatsRPG = undefined;
    self.jumpStatsPendingReport = undefined;
    self.jumpStatsPendingRPG = undefined;
    self.jumpStatsShownMs = undefined;
    self _hidePanel();
}

// A spawn ends the jump in progress without showing it.
onSpawnPlayer()
{
    if (getCodVersion() != 4 || !self _isOn())
    {
        return;
    }
    self endJumpStats(false);
    self.jumpStatsRPG = undefined;
}

_isOn()
{
    return isDefined(self.jumpStatsOn) && self.jumpStatsOn;
}

// Runs when the stored setting loads and whenever it changes (menu or command).
// Tutorial mode shows jump stats whatever the setting says.
_onSetting(enabled)
{
    if (getCodVersion() != 4)
    {
        return;
    }
    if (self openCJ\tutorial::showsHelper(enabled))
    {
        self _turnOn();
    }
    else
    {
        self _turnOff();
    }
}

// Applies the stored setting again, after tutorial mode changed. Leaves a panel that
// is already on alone, so a jump report in progress is kept.
applySetting()
{
    if (getCodVersion() != 4)
    {
        return;
    }
    shown = self openCJ\tutorial::showsHelper(self openCJ\settings::getSetting("jumpstats"));
    if (shown == self _isOn())
    {
        return;
    }
    self _onSetting(shown);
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
    self.jumpStatsRPG = undefined;
    self.jumpStatsPendingReport = undefined;
    self.jumpStatsPendingRPG = undefined;
    self.jumpStatsShownMs = undefined;
    self setJumpStatsEnabled(false);
    self notify("jumpstats_restart");
    self _hidePanel();
}

// The newest RPG of the jump (its angle) and the newest RPG timing against a
// bounce, shown whatever the rpgtiming and rpgangle print settings are.
onRPGFired(angle)
{
    if (!self _isOn())
    {
        return;
    }
    // A jump that ended before this command must not get this RPG.
    self _collectReport();
    rpg = self _currentJumpRPG();
    rpg.angle = angle;
}

// timing: from openCJ\measurements::getRPGTiming(), undefined without a bounce pair.
onRPGTiming(timing)
{
    if (!self _isOn() || !isDefined(timing))
    {
        return;
    }
    self _collectReport();
    rpg = self _currentJumpRPG();
    rpg.timing = timing;
}

_currentJumpRPG()
{
    if (!isDefined(self.jumpStatsRPG))
    {
        self.jumpStatsRPG = spawnStruct();
    }
    return self.jumpStatsRPG;
}

rpgTimingText(kind, ms)
{
    return ms + "ms " + kind;
}

// Take the engine's newest ended jump, if there is one, together with that jump's
// RPGs. Runs every server frame and before each RPG event, so an RPG after a
// landing always counts for the next jump.
_collectReport()
{
    report = self takeJumpStatsReport();
    if (!isDefined(report))
    {
        return;
    }
    // Every jump's report, also those the panel does not show, checks tutorial tasks.
    self openCJ\tutorialTasks::onJumpReport(report);
    self.jumpStatsPendingReport = report;
    self.jumpStatsPendingRPG = self.jumpStatsRPG;
    self.jumpStatsRPG = undefined;
}

// The engine keeps only the newest ended jump. Each server frame takes it; a
// report waits only for the send interval or a backed-up reliable queue, and a
// newer report replaces it. The panel hides once no bounce jump was shown for
// panelTimeoutMs.
_showReports()
{
    self endon("disconnect");
    self endon("jumpstats_restart");
    // Landings or loads in quick succession (a load bind) must not flood the
    // client's reliable commands: at most one report per interval, none while the
    // queue is backed up, and only the newest report waits.
    minIntervalMs = 100;
    reliableBacklogLimit = 16;
    // An old jump's numbers mean nothing after a long time without bouncing
    // (user request, 2026-12-14).
    panelTimeoutMs = 5 * 60 * 1000;
    self.jumpStatsRPG = undefined;
    self.jumpStatsPendingReport = undefined;
    self.jumpStatsPendingRPG = undefined;
    self.jumpStatsShownMs = undefined;
    lastSentMs = 0;
    for (;;)
    {
        wait 0.05;
        if (isDefined(self.jumpStatsShownMs) && getTime() - self.jumpStatsShownMs >= panelTimeoutMs)
        {
            self.jumpStatsShownMs = undefined;
            self _hidePanel();
        }
        self _collectReport();
        if (!isDefined(self.jumpStatsPendingReport))
        {
            continue;
        }
        // The panel shows jumps that bounced; others leave it as it was.
        if (!_reportBounced(self.jumpStatsPendingReport))
        {
            self.jumpStatsPendingReport = undefined;
            self.jumpStatsPendingRPG = undefined;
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
        self _showReport(self.jumpStatsPendingReport, self.jumpStatsPendingRPG);
        self.jumpStatsPendingReport = undefined;
        self.jumpStatsPendingRPG = undefined;
        lastSentMs = getTime();
        self.jumpStatsShownMs = lastSentMs;
    }
}

// Send one report's numbers to the panel. Percent signs and colours are added by
// the menu: the network turns a sent % into a dot. Parentheses travel as dvar
// text, so the menu never needs them in its own strings. rpg: the jump's RPGs
// (see onRPGFired), undefined when it had none.
_showReport(report, rpg)
{
    if (!isDefined(report) || report.size != reportFieldCount())
    {
        return;
    }
    // RPG timing for the menu: 0 none, 1 perfect, 2 early, 3 late (coloured by
    // openCJ\measurements::getRPGLateBand).
    rpgTiming = 0;
    rpgLateBand = 0;
    rpgText = "";
    // RPG angle: 0 none, 1 a number, 2 perfect (straight down or straight ahead).
    rpgAngleKind = 0;
    rpgAngleText = "";
    if (isDefined(rpg) && isDefined(rpg.timing))
    {
        if (rpg.timing.kind == "perfect")
        {
            rpgTiming = 1;
        }
        else
        {
            rpgTiming = 2;
            if (rpg.timing.kind == "late")
            {
                rpgTiming = 3;
                rpgLateBand = openCJ\measurements::getRPGLateBand(rpg.timing.ms);
            }
            rpgText = rpgTimingText(rpg.timing.kind, rpg.timing.ms);
        }
    }
    if (isDefined(rpg) && isDefined(rpg.angle))
    {
        rpgAngleKind = 1;
        if (rpg.angle == 85 || rpg.angle == 0)
        {
            rpgAngleKind = 2;
        }
        rpgAngleText = floatToFixedDecimalString(rpg.angle, 2);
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
    bounceField = _reportBounceField();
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
        "opencj_js_rpg", rpgTiming,
        "opencj_js_rpg_band", rpgLateBand,
        "opencj_js_rpg_text", rpgText,
        "opencj_js_rpg_angle_kind", rpgAngleKind,
        "opencj_js_rpg_angle", rpgAngleText,
        "opencj_js_visible", 1);
}

// Index of the bounce flag: after the count, the efficiency, six strafe slots and
// the strafes not shown.
_reportBounceField()
{
    return 9;
}

_reportBounced(report)
{
    return isDefined(report) && report.size == reportFieldCount() && report[_reportBounceField()] != 0;
}

_hidePanel()
{
    self setClientCvar("opencj_js_visible", 0);
}
