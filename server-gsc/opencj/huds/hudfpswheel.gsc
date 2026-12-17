#include openCJ\util;

// FPS wheel, drawn as a strip like other CJ tools: a band across the screen, shown in the air,
// coloured by the frame rate (333, 250, 200 with !hax on, 125) that gains the most horizontal
// speed in an air strafe when looking in each direction. 250 shows as 250+ (orange, all new
// speed) and 250- (light orange, where 250 also starts giving speed away). The client's compass
// ticker tape draws the strip and scrolls it by the view every frame, so the server only chooses
// which strip to show (by held keys, the player's allowhax setting and speed) and how many
// degrees it spans (the player's real field of view, so each sector sits over the direction it
// describes).
// It shows information only and never changes FPS or movement, so runs with it on stay normal
// runs: injected visual tools cannot be detected either (agreed 2026-12-09).
// Strips: client-mod/source/build_fps_wheel.py, from zones measured with the engine
// (dev-tools/tests/run-fps-wheel-zones.py). They are drawn for north yaw 90, which graphics.gsc
// sets on every map.

onInit()
{
    // Client dvars read by hud.menu.
    level.fpsWheelEnabledDvar = "opencj_fpswheel";
    level.fpsWheelShownDvar = "opencj_fpswheel_shown";
    level.fpsWheelStripDvar = "opencj_fpswheel_strip";
    // Strip index: key mode, plus four while the allowhax setting is on (with 200), plus eight in
    // the fast speed range. The order matches the strip items in hud.menu.
    level.fpsWheelKeyModeStrips = [];
    level.fpsWheelKeyModeStrips["wa"] = 0;
    level.fpsWheelKeyModeStrips["wd"] = 1;
    level.fpsWheelKeyModeStrips["a"] = 2;
    level.fpsWheelKeyModeStrips["d"] = 3;
    level.fpsWheelHaxStripOffset = 4;
    level.fpsWheelFastStripOffset = 8;
    // Above about 700 u/s 125 stays fastest up to 10 degrees longer, so the fast strips (drawn
    // for 1000 u/s) take over there. The gap keeps a speed near the boundary from swapping strips
    // back and forth.
    level.fpsWheelFastRangeEnterUps = 725;
    level.fpsWheelFastRangeLeaveUps = 675;
    // The ticker tape spans compassTickertapeStretch x 360 degrees; 0.5 is the game's default.
    level.fpsWheelDefaultTickerStretch = 0.5;
    // The client's cg_fov range; the FOV setting reaches beyond it through cg_fovScale.
    level.fpsWheelMinClientFov = 65;
    level.fpsWheelMaxClientFov = 80;
    // r_aspectRatio values; "auto" uses the resolution's shape. The view is the 4:3 field of view
    // widened for wider screens; a reported shape that cannot be read counts as 16:9.
    level.fpsWheelStandardAspect = 4 / 3;
    level.fpsWheelScreenAspects = [];
    level.fpsWheelScreenAspects["standard"] = level.fpsWheelStandardAspect;
    level.fpsWheelScreenAspects["wide 16:10"] = 16 / 10;
    level.fpsWheelScreenAspects["wide 16:9"] = 16 / 9;
    level.fpsWheelDefaultAspect = 16 / 9;
    // Each strip change is one reliable command to the client; however fast the keys change, at
    // most ten per second.
    level.fpsWheelMinSwapIntervalMs = 100;
    // A spawn or load moves the player, and the ground check reads the first frames after the
    // move as airborne: without this wait every G+G flashed the strip.
    level.fpsWheelTeleportSettleMs = 200;

    openCJ\settings::addSettingBool("fpswheel", false,
        "Show the FPS wheel in the air: its colours show the best FPS for each direction. " +
        "Usage: !fpswheel [on/off]", ::onSetting);
    // vid_restart resets the client dvars the strip needs.
    openCJ\settings::restoreAfterVidRestart("fpswheel");
}

onPlayerConnect()
{
    self.fpsWheelEnabled = false;
    self.fpsWheelSample = false;
    self.fpsWheelShown = false;
    self.fpsWheelKeyMode = "wa";
    self.fpsWheelFastRange = false;
    self.fpsWheelStrip = -1;
    self.fpsWheelSwapTime = 0;
    self.fpsWheelTickerStretch = undefined;
    self.fpsWheelHiddenUntil = 0;
    self.fpsWheelJumpedSinceTeleport = false;
}

// Setting callback, also run when settings load and after a vid_restart with the same value.
onSetting(enabled)
{
    // The strafe trainer scrolls the same ticker tape by its own north (hudStrafeTrainer), so it
    // goes off first, before this setting's own state is set. Settings store a value only after
    // their callback returns, so this reads the trainer's live state: a callback that applies this
    // setting again from inside the trainer's would otherwise still see it on and loop until the
    // stack overflows (dev crash, 2026-12-17, with tutorial mode re-applying the FPS wheel).
    if (enabled && self.strafeTrainerEnabled)
    {
        self openCJ\settings::setSettingByScript("strafetrainer", "0");
        self sendLocalChatMessage("The strafe trainer is off now: it shares its screen strip " +
            "with the FPS wheel.");
    }
    self.fpsWheelEnabled = enabled;
    self setClientCvar(level.fpsWheelEnabledDvar, enabled);
    if (enabled)
    {
        // A vid_restart resets the client's ticker width too.
        self.fpsWheelTickerStretch = undefined;
        self _updateStripWidth(self openCJ\settings::getSetting("fov"));
        self.fpsWheelStrip = -1;
        self _showStrip(self _wantedStrip());
        self _forceStripHidden();
    }
    else
    {
        self _setStripShown(false);
        // Settings load and vid_restart restores run in any order.
        if (!self.strafeTrainerEnabled)
        {
            self resetTickerTapeWidth();
        }
    }
}

// The ticker tape spans the real field of view, also for the strafe trainer's strip.
updateTickerTapeWidth(settingFov)
{
    self _updateStripWidth(settingFov);
}

// The game's default ticker tape width, once neither strip uses it.
resetTickerTapeWidth()
{
    self.fpsWheelTickerStretch = undefined;
    self setClientCvar("compassTickertapeStretch", level.fpsWheelDefaultTickerStretch);
}

// Called by graphics.gsc when the field of view setting changes, before the setting stores it.
onFieldOfViewChanged(fieldOfView)
{
    if (self.fpsWheelEnabled)
    {
        self _updateStripWidth(fieldOfView);
    }
}

onSpawnPlayer()
{
    self _hideAfterTeleport();
}

// Called by events/loadPosition.gsc after the player is moved to the save.
onLoadPosition()
{
    self _hideAfterTeleport();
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
    if (getTime() < self.fpsWheelHiddenUntil)
    {
        inAir = false;
    }
    // After a spawn or load the strip waits for a jump: falling or sliding off a wall after a load
    // is not a strafe. A jump held at this takeoff counts too, since whileAlive samples less often.
    if (inAir && self jumpButtonPressed())
    {
        self.fpsWheelJumpedSinceTeleport = true;
    }
    if (!self.fpsWheelJumpedSinceTeleport)
    {
        inAir = false;
    }
    if (inAir)
    {
        // Every takeoff picks up a cg_fov or screen change the client has reported since.
        self _updateStripWidth(self openCJ\settings::getSetting("fov"));
        self _showStrip(self _wantedStrip());
    }
    self _setStripShown(inAir);
}

// Per frame while playing: follow the held keys, the allowhax setting and speed while the strip
// is shown.
whileAlive()
{
    if (self.fpsWheelSample)
    {
        return;
    }
    if (self.fpsWheelEnabled && !self.fpsWheelJumpedSinceTeleport && self jumpButtonPressed())
    {
        self.fpsWheelJumpedSinceTeleport = true;
    }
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
// not, whatever FPS the run has already used. Fast strips above the speed boundary.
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
    self _updateSpeedRange();
    if (self.fpsWheelFastRange)
    {
        strip += level.fpsWheelFastStripOffset;
    }
    return strip;
}

_updateSpeedRange()
{
    velocity = self getVelocity();
    horizontalSpeed = length((velocity[0], velocity[1], 0));
    if (horizontalSpeed >= level.fpsWheelFastRangeEnterUps)
    {
        self.fpsWheelFastRange = true;
    }
    else if (horizontalSpeed < level.fpsWheelFastRangeLeaveUps)
    {
        self.fpsWheelFastRange = false;
    }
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
// the centre and the screen edges; the ticker tape maps angles linearly while the view is a
// perspective projection). Sends the width only when it changed.
_updateStripWidth(settingFov)
{
    stretch = 2 * self _viewHalfWidthDegrees(settingFov) / 360;
    if (isDefined(self.fpsWheelTickerStretch) && self.fpsWheelTickerStretch == stretch)
    {
        return;
    }
    self.fpsWheelTickerStretch = stretch;
    self setClientCvar("compassTickertapeStretch", stretch);
}

// Half the horizontal field of view in degrees: the 4:3 field of view (cg_fov x cg_fovScale),
// widened for a wider screen as the client game does.
_viewHalfWidthDegrees(settingFov)
{
    standardHalfWidth = self _clientFieldOfView(settingFov) / 2;
    aspect = self _screenAspect();
    if (aspect <= level.fpsWheelStandardAspect)
    {
        return standardHalfWidth;
    }
    return atan(tan(standardHalfWidth) * aspect / level.fpsWheelStandardAspect);
}

// The 4:3 field of view. cg_fovScale is cheat-protected, so only the FOV setting sets it
// (graphics.gsc: setting / 80 above 80, setting / 65 below 65, else 1). cg_fov is the player's
// own (65-80): the client reports it in userinfo (OPENCJ_REGISTER_VIEW in
// opencj_fps_registration.inc); before a report arrives, the value the setting sent counts.
_clientFieldOfView(settingFov)
{
    clientFov = settingFov;
    fovScale = 1;
    if (settingFov > level.fpsWheelMaxClientFov)
    {
        clientFov = level.fpsWheelMaxClientFov;
        fovScale = settingFov / level.fpsWheelMaxClientFov;
    }
    else if (settingFov < level.fpsWheelMinClientFov)
    {
        clientFov = level.fpsWheelMinClientFov;
        fovScale = settingFov / level.fpsWheelMinClientFov;
    }
    reported = self getUserInfo("cg_fov");
    if (isDefined(reported) && reported != "")
    {
        // float() of text that is not a number is 0, outside the client's range.
        reportedFov = float(reported);
        if (reportedFov >= level.fpsWheelMinClientFov && reportedFov <= level.fpsWheelMaxClientFov)
        {
            clientFov = reportedFov;
        }
    }
    return clientFov * fovScale;
}

// Screen width over height, from the reported r_aspectRatio and r_mode ("2560x1440").
_screenAspect()
{
    aspectName = self getUserInfo("opencj_screen_aspect");
    if (isDefined(aspectName) && isDefined(level.fpsWheelScreenAspects[aspectName]))
    {
        return level.fpsWheelScreenAspects[aspectName];
    }
    mode = self getUserInfo("opencj_screen_mode");
    if (!isDefined(mode))
    {
        return level.fpsWheelDefaultAspect;
    }
    size = strTok(mode, "x");
    if (size.size != 2 || !isValidInt(size[0]) || !isValidInt(size[1]) || int(size[1]) <= 0)
    {
        return level.fpsWheelDefaultAspect;
    }
    return _nearestScreenAspect(int(size[0]) / int(size[1]));
}

// "auto" picks the listed shape closest to the resolution's.
_nearestScreenAspect(resolutionAspect)
{
    shapes = getArrayKeys(level.fpsWheelScreenAspects);
    nearest = level.fpsWheelDefaultAspect;
    for (i = 0; i < shapes.size; i++)
    {
        aspect = level.fpsWheelScreenAspects[shapes[i]];
        if (abs(aspect - resolutionAspect) < abs(nearest - resolutionAspect))
        {
            nearest = aspect;
        }
    }
    return nearest;
}

_hideAfterTeleport()
{
    self.fpsWheelHiddenUntil = getTime() + level.fpsWheelTeleportSettleMs;
    self.fpsWheelJumpedSinceTeleport = false;
    if (self.fpsWheelEnabled)
    {
        self _forceStripHidden();
    }
}

// Sends hidden whatever this connection last sent: the client keeps its dvar across reconnects
// and server restarts, while a new connection starts out believing the strip is hidden.
_forceStripHidden()
{
    self.fpsWheelShown = false;
    self setClientCvar(level.fpsWheelShownDvar, false);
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

// "Your helpers" (tutorialhelpers.gsc): the W+D strip as a sample, also with the setting off.
// hud.menu shows it while that menu shows this helper.
showSample()
{
    self.fpsWheelSample = true;
    self _updateStripWidth(self openCJ\settings::getSetting("fov"));
    self setClientCvar(level.fpsWheelStripDvar, level.fpsWheelKeyModeStrips["wd"]);
}

// The wheel sends its own strip again on its next air strafe.
endSample()
{
    if (!self.fpsWheelSample)
    {
        return;
    }
    self.fpsWheelSample = false;
    self.fpsWheelStrip = -1;
    self setClientCvar(level.fpsWheelStripDvar, -1);
    if (!self.fpsWheelEnabled && !self.strafeTrainerEnabled)
    {
        self resetTickerTapeWidth();
    }
}
