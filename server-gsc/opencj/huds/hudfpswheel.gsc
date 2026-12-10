#include openCJ\util;

// FPS wheel, drawn as a strip like other CJ tools: a band across the screen, shown in the air,
// coloured by the frame rate (333, 250, 200 with !hax on, 125) that gains the most horizontal
// speed in an air strafe when looking in each direction. 250 shows as 250+ (orange, all new
// speed) and 250- (light orange, where 250 also starts giving speed away). The client's compass ticker tape draws the strip and scrolls it by the view
// every frame, so the server only chooses which strip to show (by held keys and the player's
// allowhax setting) and how many degrees it spans (the player's field of view, so each sector sits
// over the direction it describes).
// It shows information only and never changes FPS or movement, so runs with it on stay normal
// runs: injected visual tools cannot be detected either (agreed 2026-12-09).
// Strips: client-mod/source/build_fps_wheel.py. They are drawn for north yaw 90, which
// graphics.gsc sets on every map.

onInit()
{
    // Client dvars read by hud.menu.
    level.fpsWheelEnabledDvar = "opencj_fpswheel";
    level.fpsWheelShownDvar = "opencj_fpswheel_shown";
    level.fpsWheelStripDvar = "opencj_fpswheel_strip";
    // Strip index: key mode, plus four while the allowhax setting is on (with 200). The order matches
    // the strip items in hud.menu.
    level.fpsWheelKeyModeStrips = [];
    level.fpsWheelKeyModeStrips["wa"] = 0;
    level.fpsWheelKeyModeStrips["wd"] = 1;
    level.fpsWheelKeyModeStrips["a"] = 2;
    level.fpsWheelKeyModeStrips["d"] = 3;
    level.fpsWheelHaxStripOffset = 4;
    // The ticker tape spans compassTickertapeStretch x 360 degrees; 0.5 is the game's default.
    level.fpsWheelDefaultTickerStretch = 0.5;
    // cg_fov is the horizontal field of view on a 4:3 screen; the strip assumes 16:9.
    level.fpsWheelWidescreenFactor = (16 / 9) / (4 / 3);
    // Each strip change is one reliable command to the client; however fast the keys change, at
    // most ten per second.
    level.fpsWheelMinSwapIntervalMs = 100;

    openCJ\settings::addSettingBool("fpswheel", false,
        "Show the FPS wheel in the air: its colours show the best FPS for each direction. " +
        "Usage: !fpswheel [on/off]", ::onSetting);
    // vid_restart resets the client dvars the strip needs.
    openCJ\settings::restoreAfterVidRestart("fpswheel");
}

onPlayerConnect()
{
    self.fpsWheelEnabled = false;
    self.fpsWheelShown = false;
    self.fpsWheelKeyMode = "wa";
    self.fpsWheelStrip = -1;
    self.fpsWheelSwapTime = 0;
}

// Setting callback, also run when settings load and after a vid_restart with the same value.
onSetting(enabled)
{
    self.fpsWheelEnabled = enabled;
    self setClientCvar(level.fpsWheelEnabledDvar, enabled);
    if (enabled)
    {
        self _sendStripWidth(self openCJ\settings::getSetting("fov"));
        self.fpsWheelStrip = -1;
        self _showStrip(self _wantedStrip());
    }
    else
    {
        self _setStripShown(false);
        self setClientCvar("compassTickertapeStretch", level.fpsWheelDefaultTickerStretch);
    }
}

// Called by graphics.gsc when the field of view setting changes.
onFieldOfViewChanged(fieldOfView)
{
    if (self.fpsWheelEnabled)
    {
        self _sendStripWidth(fieldOfView);
    }
}

onSpawnPlayer()
{
    self _setStripShown(false);
}

onSpawnSpectator()
{
    self _setStripShown(false);
}

// Called with the filtered ground state (events/onGroundChanged.gsc) at takeoff and landing.
onOnGround(isOnGround)
{
    if (!self.fpsWheelEnabled)
    {
        return;
    }
    inAir = !isOnGround;
    // The strip describes the player's own strafe; demos, the checkpoint editor, noclip and UFO
    // move them.
    if (self.sessionState != "playing" || self openCJ\demos::isPlayingDemo() ||
        self openCJ\checkpointCreation::isEditing() || self openCJ\noclip::hasNoclip())
    {
        inAir = false;
    }
    if (inAir)
    {
        self _showStrip(self _wantedStrip());
    }
    self _setStripShown(inAir);
}

// Per frame while playing: follow the held keys and the run's FPS mode while the strip is shown.
whileAlive()
{
    if (!self.fpsWheelShown)
    {
        return;
    }
    // Noclip and UFO start in the air without a landing; hide the strip until the next takeoff.
    if (self openCJ\noclip::hasNoclip())
    {
        self _setStripShown(false);
        return;
    }
    self _showStrip(self _wantedStrip());
}

// The strip for the held keys: W+A, W+D, A alone or D alone; with neither A nor D the last key
// mode stays. With the allowhax setting on (!hax), the strips include 200; with it off they do
// not, whatever FPS the run has already used.
_wantedStrip()
{
    forwardHeld = self forwardButtonPressed();
    if (self moveLeftButtonPressed())
    {
        self.fpsWheelKeyMode = "a";
        if (forwardHeld)
        {
            self.fpsWheelKeyMode = "wa";
        }
    }
    else if (self moveRightButtonPressed())
    {
        self.fpsWheelKeyMode = "d";
        if (forwardHeld)
        {
            self.fpsWheelKeyMode = "wd";
        }
    }
    strip = level.fpsWheelKeyModeStrips[self.fpsWheelKeyMode];
    // The setting can still be unloaded right after login.
    allowHax = self openCJ\settings::getSetting(level.allowHaxStr);
    if (isDefined(allowHax) && allowHax)
    {
        strip += level.fpsWheelHaxStripOffset;
    }
    return strip;
}

// Show this strip, at most once per minimum interval; a change inside the interval is sent by a
// later frame if it still applies.
_showStrip(strip)
{
    if (strip == self.fpsWheelStrip)
    {
        return;
    }
    if (getTime() - self.fpsWheelSwapTime < level.fpsWheelMinSwapIntervalMs)
    {
        return;
    }
    self.fpsWheelStrip = strip;
    self.fpsWheelSwapTime = getTime();
    self setClientCvar(level.fpsWheelStripDvar, strip);
}

// The strip spans the horizontal field of view, so a sector sits over its direction (exact at
// the centre; the ticker tape maps angles linearly while the view is a perspective projection).
_sendStripWidth(fieldOfView)
{
    halfWidthDegrees = atan(tan(fieldOfView / 2) * level.fpsWheelWidescreenFactor);
    stretch = 2 * halfWidthDegrees / 360;
    self setClientCvar("compassTickertapeStretch", stretch);
}

_setStripShown(shown)
{
    if (self.fpsWheelShown == shown)
    {
        return;
    }
    self.fpsWheelShown = shown;
    self setClientCvar(level.fpsWheelShownDvar, shown);
}
