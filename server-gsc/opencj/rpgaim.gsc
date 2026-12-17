#include openCJ\util;

// The Auto RPG assist ("autorpg"), "assisted" and up: the RPG fires at the
// right pitch and the view goes there with it. Two parts:
// - The shot: the engine fires the rocket and its push at getRPGAimPitch()
//   (85, straight down as far as the game allows, or level while facing away
//   from the motion) along the view's yaw, whatever the view's pitch
//   (setRPGAim, Ext_AimRPGShot in the engine). So the shot is right even when
//   the view below has not quite arrived.
// - The view: the RPG fires only once the player is fully aimed down the sight,
//   up to half a second after the click (the sight keeps rising to the shot
//   after a short click). In that time the client turns its own
//   view towards the aim's pitch, timed to arrive as the sight does, and after
//   the shot back to where it was, quickly at first and then slower, as a hand
//   would. The client holds +lookdown for as long as the assist works and the
//   server only changes cl_pitchspeed (negative turns up), so nothing is sent
//   through the client command menu around a shot. The mouse keeps working.
//
// At "full" the player's fire key is also pressed for them: a click, exactly
// as if they had clicked, so the sight, the shot, the animation and the
// movement are their own. A held aim key instead (+speed_throw) froze air
// acceleration for the whole sight, where a click's sight did not (demo
// rpg_ads_diff, 2026-12-17). The click is timed for the RPG to fire
// level.rpgAimFullShotDelayMs after the predicted bounce (predictBounceMs);
// the engine subtracts the sight's time and the measured time a click takes to
// reach it, and sends the click with the command that reaches that moment
// (setAutoRPGShot, onAutoRPGClick). The fire key is let go as soon as the
// server sees it: the sight keeps rising to the shot after a short click.
//
// assists.gsc decides when the assist works (sync) and reports shots
// (onRPGFired).

onInit()
{
    // weapons/mp/rpg_mp adsTransInTime: from the hip to fully aimed, in seconds.
    level.rpgAimSightSeconds = 0.5;
    // A rate change reaches the client with its next snapshot: up to one server
    // frame later. The view aims to arrive this much before the sight does.
    level.rpgAimRateLeadSeconds = 0.05;
    // Turn rates in degrees per second. The fastest is a quick but human flick.
    level.rpgAimMaxRate = 720;
    // After the shot the remaining difference shrinks with this time constant,
    // never slower than the minimum rate, so the end does not crawl.
    level.rpgAimReturnSeconds = 0.15;
    level.rpgAimReturnMinRate = 20;
    // Auto RPG full: the RPG fires this many milliseconds after the predicted
    // bounce. A shot in the bounce command meets the face again in the next one,
    // which turns part of the push into speed along it (measured on capped
    // bounces: a frame later gives 3-9 units more height); later shots lose
    // about 0.064 units per millisecond, while an early one loses 31-107 units.
    // Half a second ahead the prediction is off by -45 to +18 ms (5th to 95th
    // percentile on 21 recorded approaches to three bounces, 2026-12-17), so
    // the shot is planned this far after it.
    level.rpgAimFullShotDelayMs = 45;
    // The click is planned again every server frame while the bounce is further
    // away than this; within it the plan stands, so a strafe does not move it.
    level.rpgAimFullPlanFreezeMs = 150;
    // After a click, Full waits this long before planning the next one: one shot
    // per bounce.
    level.rpgAimFullClickCooldownMs = 1000;
    // Closer than this (degrees) counts as arrived.
    level.rpgAimArrivedDegrees = 1;
    // A turn that has not finished by then is given up (a held click without a
    // shot, a lost snapshot).
    level.rpgAimMaxPhaseSeconds = 1.5;
}

onPlayerConnect()
{
    self.rpgAimPrepared = false;
    self.rpgAimRequested = undefined;
    self.rpgAimRequestTime = 0;
    self.rpgAimPhase = "idle";
    self.rpgAimStartPitch = undefined;
    self.rpgAimPhaseTime = 0;
    self.rpgAimSentRate = 0;
    self.rpgAimLastADS = 0;
    self.rpgAimClickTime = 0;
    self.rpgAimClickOwned = false;
    self.rpgAimClickPressSeen = false;
    self.rpgAimClickReleaseTime = 0;
    self.rpgAimShotPlanned = false;
}

// The console commands run on the client. Start saves the player's cl_pitchspeed
// in an archived dvar, sets it to 0 and holds +lookdown; stop gives it back.
// Start runs the restore first, so a repeated start never saves 0 as the
// player's value, and every connection runs it once, which repairs a game
// closed with the assist on. Userinfo opencj_pitch: 2 holding, 1 not.
_idleCommand()
{
    return "setu opencj_pitch 1";
}

_stopCommand()
{
    return "-lookdown; " +
        "setfromdvar cl_pitchspeed opencj_pitch_saved_speed; " +
        "setfromdvar opencj_pitch_restore opencj_pitch_idle; " +
        "setu opencj_pitch 1";
}

_startCommand()
{
    return "vstr opencj_pitch_restore; " +
        "seta opencj_pitch_saved_speed 0; " +
        "setfromdvar opencj_pitch_saved_speed cl_pitchspeed; " +
        "seta opencj_pitch_restore 0; " +
        "setfromdvar opencj_pitch_restore opencj_pitch_stop; " +
        "set cl_pitchspeed 0; " +
        "+lookdown; " +
        "setu opencj_pitch 2";
}

// Called every server frame (50 ms). working: the assist is on and may act.
sync(working)
{
    if (isDefined(self.clientInitPending) && self.clientInitPending)
    {
        return;
    }
    if (!self.rpgAimPrepared)
    {
        if (self isChatOrMenuOpen())
        {
            return;
        }
        self setClientCvar("opencj_pitch_idle", _idleCommand());
        self setClientCvar("opencj_pitch_stop", _stopCommand());
        self setClientCvar("opencj_pitch_start", _startCommand());
        self execClientCmd("vstr opencj_pitch_restore");
        self.rpgAimPrepared = true;
        return;
    }
    reported = self getUserInfo("opencj_pitch");
    holding = isDefined(reported) && reported == "2";
    self _syncAutoClick(working);
    if (working && holding)
    {
        self _steer();
    }
    else
    {
        self _endTurn();
    }
    self _requestHold(working, holding);
}

// The shot came out: turn back to the pitch from before the click.
onRPGFired()
{
    if (self.rpgAimPhase != "down")
    {
        return;
    }
    self.rpgAimPhase = "back";
    self.rpgAimPhaseTime = getTime();
}

// Sends the start or stop commands until userinfo shows the wanted state. Not
// while chat, the console or a menu has the keyboard: the client command menu
// would close a chat line being typed.
_requestHold(wanted, holding)
{
    if (wanted == holding)
    {
        self.rpgAimRequested = undefined;
        return;
    }
    if (self isChatOrMenuOpen())
    {
        return;
    }
    retryMs = 300;
    if (isDefined(self.rpgAimRequested) && self.rpgAimRequested == wanted &&
        getTime() - self.rpgAimRequestTime < retryMs)
    {
        return;
    }
    self.rpgAimRequested = wanted;
    self.rpgAimRequestTime = getTime();
    if (wanted)
    {
        self execClientCmd("vstr opencj_pitch_start");
    }
    else
    {
        self execClientCmd("vstr opencj_pitch_restore");
    }
}

_steer()
{
    pitch = _viewPitch();
    sight = self playerADS();
    lastSight = self.rpgAimLastADS;
    self.rpgAimLastADS = sight;
    holdsRPG = self openCJ\weapons::isRPG(self getCurrentWeapon());
    if (self.rpgAimPhase == "idle")
    {
        // The click starts the sight, which keeps rising to the shot even when the
        // key is let go at once; the aim key alone (aiming without a shot) does not
        // count.
        sightRising = sight < 1 && (sight > lastSight || self attackButtonPressed());
        if (!holdsRPG || !sightRising || self adsButtonPressed())
        {
            return;
        }
        self.rpgAimPhase = "down";
        self.rpgAimStartPitch = pitch;
        self.rpgAimPhaseTime = getTime();
    }
    if (getTime() - self.rpgAimPhaseTime > level.rpgAimMaxPhaseSeconds * 1000)
    {
        self _endTurn();
        return;
    }
    if (self.rpgAimPhase == "down")
    {
        // The sight went back down before the shot (or the weapon changed): go back.
        if (!holdsRPG || sight < lastSight)
        {
            self.rpgAimPhase = "back";
            self.rpgAimPhaseTime = getTime();
        }
        else
        {
            remainingSeconds = (1 - sight) * level.rpgAimSightSeconds -
                level.rpgAimRateLeadSeconds;
            remainingSeconds = max(remainingSeconds, level.rpgAimRateLeadSeconds);
            self _turnTowards(pitch, self getRPGAimPitch(), remainingSeconds, 0);
            return;
        }
    }
    difference = self.rpgAimStartPitch - pitch;
    if (abs(difference) < level.rpgAimArrivedDegrees)
    {
        self _endTurn();
        return;
    }
    self _turnTowards(pitch, self.rpgAimStartPitch, level.rpgAimReturnSeconds,
        level.rpgAimReturnMinRate);
}

// Auto RPG full: plans the click from the predicted bounce while the RPG is in
// hand and the player in the air, and lets go of the fire key once the server
// has seen it pressed.
_syncAutoClick(working)
{
    self _releaseAutoClick();
    full = working && self isAutoRPG() && self openCJ\weapons::isRPG(self getCurrentWeapon());
    coolingDown = getTime() - self.rpgAimClickTime < level.rpgAimFullClickCooldownMs;
    if (!full || self isOnGround() || coolingDown || self attackButtonPressed())
    {
        self _cancelAutoShot();
        return;
    }
    bounceMs = self predictBounceMs();
    if (bounceMs < 0)
    {
        self _cancelAutoShot();
        return;
    }
    if (self.rpgAimShotPlanned && bounceMs <= level.rpgAimFullPlanFreezeMs)
    {
        return;
    }
    // -1: no click, the bounce was found too late for a shot near it.
    clickInMs = self setAutoRPGShot(bounceMs + level.rpgAimFullShotDelayMs);
    self.rpgAimShotPlanned = clickInMs >= 0;
}

_cancelAutoShot()
{
    if (self.rpgAimShotPlanned)
    {
        self setAutoRPGShot(-1);
        self.rpgAimShotPlanned = false;
    }
}

// Called by the engine with the command at which Auto RPG full clicks.
onAutoRPGClick()
{
    self.rpgAimShotPlanned = false;
    self.rpgAimClickTime = getTime();
    self.rpgAimClickOwned = true;
    self.rpgAimClickPressSeen = false;
    self execClientCmd("+attack");
}

// Lets go of the clicked fire key once the server has seen it down, again every
// 150 ms until it is up: a command can be lost or replaced by another menu.
// Gives up after the cooldown, so the player's own key is never fought.
_releaseAutoClick()
{
    if (!self.rpgAimClickOwned)
    {
        return;
    }
    pressed = self attackButtonPressed();
    if (pressed)
    {
        self.rpgAimClickPressSeen = true;
    }
    overdue = getTime() - self.rpgAimClickTime > level.rpgAimFullClickCooldownMs;
    if (overdue || (self.rpgAimClickPressSeen && !pressed))
    {
        self.rpgAimClickOwned = false;
        return;
    }
    retryMs = 150;
    if (!pressed || self isChatOrMenuOpen() || getTime() - self.rpgAimClickReleaseTime < retryMs)
    {
        return;
    }
    self.rpgAimClickReleaseTime = getTime();
    self execClientCmd("-attack");
}

// Sets the client's turn rate so the view covers the difference in about
// seconds (positive pitch is down), within the rate limits.
_turnTowards(pitch, targetPitch, seconds, minRate)
{
    difference = targetPitch - pitch;
    rate = 0;
    if (abs(difference) >= level.rpgAimArrivedDegrees)
    {
        rate = difference / seconds;
        if (abs(rate) < minRate)
        {
            rate = minRate;
            if (difference < 0)
            {
                rate = 0 - minRate;
            }
        }
        if (abs(rate) > level.rpgAimMaxRate)
        {
            rate = rate / abs(rate) * level.rpgAimMaxRate;
        }
    }
    self _sendRate(rate);
}

_endTurn()
{
    self.rpgAimPhase = "idle";
    self.rpgAimStartPitch = undefined;
    self _sendRate(0);
}

// cl_pitchspeed in whole degrees per second, only when it changes.
_sendRate(rate)
{
    rate = int(rate);
    if (rate == self.rpgAimSentRate)
    {
        return;
    }
    self.rpgAimSentRate = rate;
    self setClientCvar("cl_pitchspeed", rate);
}

// The view's pitch in degrees, -90 to 90, positive looking down.
_viewPitch()
{
    pitch = self getPlayerAngles()[0];
    if (pitch > 180)
    {
        pitch -= 360;
    }
    return pitch;
}
