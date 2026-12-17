#include openCJ\util;

// Strafe trainer: in an air strafe, a strip under the crosshair like the FPS wheel. A white line is
// the aim; the strip is green where aiming gains the most speed right now, orange towards the
// way the player moves (turning the mouse too slowly: the push is cut short and gains nothing)
// and red beyond (turning too fast: nothing gained, or speed lost). One steady word above the
// aim line says the same (the strip slides with the mouse, so it carries no text). The engine
// measures the
// green range from the player's own speed, frame rate and keys every 50 ms
// (server-ext/opencj_strafetrainer.cpp).
// It shows information only and never changes inputs, FPS or movement, so runs with it on stay
// normal runs, like the FPS wheel.
//
// Drawing: the client's compass ticker tape scrolls the strip by the view every frame, so the
// strip follows the mouse without delay. The tape centres texture position
// (north - view yaw) / 360, so the server moves the green part by sending this player a north
// yaw (configstring 822) that puts the strip's green centre on the range's centre; it only
// changes as the path curves. The FPS wheel needs north at the map's value, so the two settings
// cannot be on together; the compass map, which turns with north, is hidden while the strip
// shows (hud.menu). Strips: client-mod/source/build_strafe_trainer.py.

onInit()
{
    // Client dvars read by hud.menu.
    level.strafeTrainerShownDvar = "opencj_strafetrainer_shown";
    level.strafeTrainerStripDvar = "opencj_strafetrainer_strip";
    level.strafeTrainerWordDvar = "opencj_strafetrainer_word";
    // Word values in hud.menu: turn faster, good, turn slower.
    level.strafeTrainerWords = [];
    level.strafeTrainerWords["faster"] = 1;
    level.strafeTrainerWords["good"] = 2;
    level.strafeTrainerWords["slower"] = 3;
    // "Your helpers" shows this strip: 16 degrees of green, turning left.
    level.strafeTrainerSampleStrip = 3;
    // A word stays at least this long, so a view on an edge does not flicker between two words.
    level.strafeTrainerWordHoldMs = 300;
    // Widths of the green part (degrees) in strip order, the same list as build_strafe_trainer.py.
    // The strip shown is the widest that fits inside the measured range, centred on it, so
    // green never covers a direction outside the range. Strips 0-5 turn left (A held), 6-11
    // right (D held).
    level.strafeTrainerGreenWidths = [];
    level.strafeTrainerGreenWidths[0] = 3;
    level.strafeTrainerGreenWidths[1] = 6;
    level.strafeTrainerGreenWidths[2] = 10;
    level.strafeTrainerGreenWidths[3] = 16;
    level.strafeTrainerGreenWidths[4] = 25;
    level.strafeTrainerGreenWidths[5] = 40;
    // The configstring the client reads its compass north yaw from (CG_NorthDirectionChanged).
    level.strafeTrainerNorthConfigString = 822;
    // Each north change is one reliable command; the range moves with the path, at most about 60
    // degrees per second, so one change per server frame of at least this much keeps up.
    level.strafeTrainerMinNorthChangeDegrees = 0.3;
    level.strafeTrainerMinNorthIntervalMs = 50;
    // A snapshot reaches the client up to one server frame after it was made, on top of the
    // ping; an estimate, to be checked in game.
    level.strafeTrainerSnapshotDelayMs = 50;
    // Between W+A and W+D the keys can leave no strafe side for a frame or two; the strip stays
    // up that long instead of flashing.
    level.strafeTrainerMissingRangeHoldMs = 200;
    // A spawn or load moves the player, and the ground check reads the first frames after the
    // move as airborne (see hudFpsWheel).
    level.strafeTrainerTeleportSettleMs = 200;

    openCJ\settings::addSettingBool("strafetrainer", false,
        "In the air, a strip under your crosshair shows if you turn your mouse too slowly " +
        "(orange), right (green) or too fast (red). Usage: !strafetrainer [on/off]",
        ::onSetting);
    // vid_restart resets the client dvars and the north yaw the strip needs.
    openCJ\settings::restoreAfterVidRestart("strafetrainer");
}

onPlayerConnect()
{
    self.strafeTrainerEnabled = false;
    self.strafeTrainerInAir = false;
    self.strafeTrainerShown = false;
    self.strafeTrainerStrip = -1;
    self.strafeTrainerWord = -1;
    self.strafeTrainerWordTime = 0;
    self.strafeTrainerSentNorth = undefined;
    self.strafeTrainerNorthTime = 0;
    self.strafeTrainerRangeTime = 0;
    self.strafeTrainerHiddenUntil = 0;
    self.strafeTrainerJumpedSinceTeleport = false;
    self.strafeTrainerSample = false;
}

// Setting callback, also run when settings load and after a vid_restart with the same value.
onSetting(enabled)
{
    // Both use the ticker tape and its north (see the top of this file), so the FPS wheel goes
    // off first, before this setting's own state is set (hudFpsWheel::onSetting explains the
    // order). The FPS wheel is never applied from inside its own callback here, so its stored
    // value is current; it can still be unloaded right after login.
    fpsWheelSetting = self openCJ\settings::getSetting("fpswheel");
    if (enabled && isDefined(fpsWheelSetting) && fpsWheelSetting)
    {
        self openCJ\settings::setSettingByScript("fpswheel", "0");
        self sendLocalChatMessage("The FPS wheel is off now: it shares its screen strip " +
            "with the strafe trainer.");
    }
    self.strafeTrainerEnabled = enabled;
    self setStrafeTrainerEnabled(enabled);
    // The client keeps its dvars across reconnects, while a new connection starts out believing
    // the strip is hidden, and a vid_restart resets them: send everything again.
    self _forceHidden();
    self.strafeTrainerStrip = -1;
    self.strafeTrainerWord = -1;
    self.strafeTrainerSentNorth = undefined;
    if (enabled)
    {
        self openCJ\huds\hudFpsWheel::updateTickerTapeWidth(self openCJ\settings::getSetting("fov"));
    }
    else if (!self.fpsWheelEnabled)
    {
        // Settings load and vid_restart restores run in any order.
        self openCJ\huds\hudFpsWheel::resetTickerTapeWidth();
    }
}

// Called by graphics.gsc when the field of view setting changes, before the setting stores it.
onFieldOfViewChanged(fieldOfView)
{
    if (self.strafeTrainerEnabled)
    {
        self openCJ\huds\hudFpsWheel::updateTickerTapeWidth(fieldOfView);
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
    self.strafeTrainerInAir = false;
    self _hide();
}

// Called with the filtered ground state (events/onGroundChanged.gsc) at takeoff and landing.
onOnGround(isOnGround)
{
    self.strafeTrainerInAir = !isOnGround;
    // A jump held at this takeoff counts too, since whileAlive samples less often.
    if (self.strafeTrainerInAir && self jumpButtonPressed())
    {
        self.strafeTrainerJumpedSinceTeleport = true;
    }
    if (!self.strafeTrainerEnabled)
    {
        return;
    }
    if (self.strafeTrainerInAir)
    {
        // Every takeoff picks up a cg_fov or screen change the client has reported since.
        self openCJ\huds\hudFpsWheel::updateTickerTapeWidth(self openCJ\settings::getSetting("fov"));
    }
    else
    {
        self _hide();
    }
}

// Per server frame while playing: follow the measured range, or hide the strip.
whileAlive()
{
    if (!self.strafeTrainerEnabled || self.strafeTrainerSample)
    {
        return;
    }
    if (!self.strafeTrainerJumpedSinceTeleport && self jumpButtonPressed())
    {
        self.strafeTrainerJumpedSinceTeleport = true;
    }
    if (!self _isOwnStrafe())
    {
        self _hide();
        return;
    }
    range = self getStrafeTrainerRange(self getPing() + level.strafeTrainerSnapshotDelayMs);
    if (!isDefined(range))
    {
        // No A or D held, or no direction gains at this frame rate.
        if (getTime() - self.strafeTrainerRangeTime > level.strafeTrainerMissingRangeHoldMs)
        {
            self _hide();
        }
        return;
    }
    self.strafeTrainerRangeTime = getTime();
    nearYaw = range[0];
    farYaw = range[1];
    side = range[2];
    rangeWidth = abs(angleDifference(farYaw, nearYaw));
    centreYaw = nearYaw + angleDifference(farYaw, nearYaw) / 2;
    self _showStrip(side, rangeWidth);
    // The strip's green centre is texture position 0.5, shown while the view is north - 180.
    self _sendNorth(normalizeDegrees(centreYaw + 180));
    self _updateWord();
    self _setShown(true);
}

// The word above the aim line: the view of the newest command against the range measured for
// it, without the strip's lead (the strip is drawn ahead to where the client will be; the word
// judges what the player just did).
_updateWord()
{
    range = self getStrafeTrainerRange(0);
    if (!isDefined(range))
    {
        return;
    }
    viewYaw = self getPlayerAngles()[1];
    side = range[2];
    // Positive: the view is past that edge in the strafe's turning direction.
    pastNearEdge = side * angleDifference(viewYaw, range[0]);
    pastFarEdge = side * angleDifference(viewYaw, range[1]);
    word = level.strafeTrainerWords["good"];
    if (pastNearEdge < 0)
    {
        word = level.strafeTrainerWords["faster"];
    }
    else if (pastFarEdge > 0)
    {
        word = level.strafeTrainerWords["slower"];
    }
    self _showWord(word);
}

_showWord(word)
{
    if (word == self.strafeTrainerWord)
    {
        return;
    }
    // A strip that was hidden shows its first word at once.
    if (self.strafeTrainerShown && getTime() - self.strafeTrainerWordTime < level.strafeTrainerWordHoldMs)
    {
        return;
    }
    self.strafeTrainerWord = word;
    self.strafeTrainerWordTime = getTime();
    self setClientCvar(level.strafeTrainerWordDvar, word);
}

// The signed difference first - second, in degrees from -180 to 180.
angleDifference(firstDegrees, secondDegrees)
{
    return normalizeDegrees(firstDegrees - secondDegrees + 180) - 180;
}

// An angle in degrees from 0 to below 360.
normalizeDegrees(angleDegrees)
{
    // int() rounds towards zero, so a negative angle needs one more turn.
    normalized = angleDegrees - 360 * int(angleDegrees / 360);
    if (normalized < 0)
    {
        normalized += 360;
    }
    return normalized;
}

// The lines describe the player's own strafe after a jump: not on the ground, before the first
// jump after a spawn or load (falling after a load is not a strafe), or while a demo, the
// checkpoint editor, noclip or UFO moves them.
_isOwnStrafe()
{
    if (!self.strafeTrainerInAir || !self.strafeTrainerJumpedSinceTeleport)
    {
        return false;
    }
    if (getTime() < self.strafeTrainerHiddenUntil)
    {
        return false;
    }
    if (self.sessionState != "playing" || self openCJ\demos::isPlayingDemo() ||
        self openCJ\checkpointCreation::isEditing() || self openCJ\noclip::hasNoclip())
    {
        return false;
    }
    return true;
}

// The strip for the strafe's side with the widest green part inside the range.
_showStrip(side, rangeWidthDegrees)
{
    widthIndex = 0;
    for (i = 1; i < level.strafeTrainerGreenWidths.size; i++)
    {
        if (level.strafeTrainerGreenWidths[i] <= rangeWidthDegrees)
        {
            widthIndex = i;
        }
    }
    strip = widthIndex;
    // StrafeTrainerSide: 1 turns left (A), -1 right (D).
    if (side < 0)
    {
        strip += level.strafeTrainerGreenWidths.size;
    }
    if (strip == self.strafeTrainerStrip)
    {
        return;
    }
    self.strafeTrainerStrip = strip;
    self setClientCvar(level.strafeTrainerStripDvar, strip);
}

// Sends the north yaw when it moved enough, at most once per server frame.
_sendNorth(northYaw)
{
    if (isDefined(self.strafeTrainerSentNorth))
    {
        change = abs(angleDifference(northYaw, self.strafeTrainerSentNorth));
        if (change < level.strafeTrainerMinNorthChangeDegrees)
        {
            return;
        }
        if (getTime() - self.strafeTrainerNorthTime < level.strafeTrainerMinNorthIntervalMs)
        {
            return;
        }
    }
    self.strafeTrainerSentNorth = northYaw;
    self.strafeTrainerNorthTime = getTime();
    self _sendNorthConfigString(northYaw);
}

// The map's north again, for the compass map and the FPS wheel.
_restoreNorth()
{
    if (!isDefined(self.strafeTrainerSentNorth))
    {
        return;
    }
    self.strafeTrainerSentNorth = undefined;
    self _sendNorthConfigString(getNorthYaw());
}

_sendNorthConfigString(northYaw)
{
    self SV_GameSendServerCommand("d " + level.strafeTrainerNorthConfigString + " " + northYaw, true);
}

_hide()
{
    self _setShown(false);
    self _restoreNorth();
}

_hideAfterTeleport()
{
    self.strafeTrainerHiddenUntil = getTime() + level.strafeTrainerTeleportSettleMs;
    self.strafeTrainerJumpedSinceTeleport = false;
    self _hide();
}

// Sends hidden whatever this connection last sent (see onSetting).
_forceHidden()
{
    self.strafeTrainerShown = false;
    self setClientCvar(level.strafeTrainerShownDvar, false);
    self _restoreNorth();
}

_setShown(shown)
{
    if (self.strafeTrainerShown == shown)
    {
        return;
    }
    self.strafeTrainerShown = shown;
    self setClientCvar(level.strafeTrainerShownDvar, shown);
}

// "Your helpers" (tutorialhelpers.gsc): a sample strip, green under the aim, and the word
// "good", also with the setting off. hud.menu shows it while that menu shows this helper.
showSample(viewYaw)
{
    self.strafeTrainerSample = true;
    self openCJ\huds\hudFpsWheel::updateTickerTapeWidth(self openCJ\settings::getSetting("fov"));
    self setClientCvars(
        level.strafeTrainerStripDvar, level.strafeTrainerSampleStrip,
        level.strafeTrainerWordDvar, level.strafeTrainerWords["good"]);
    // The strip's green centre shows while the view is north - 180.
    self _sendNorthConfigString(normalizeDegrees(viewYaw + 180));
}

// Back to the trainer's own state: hidden until its next air strafe, north at the map's.
endSample()
{
    if (!self.strafeTrainerSample)
    {
        return;
    }
    self.strafeTrainerSample = false;
    self.strafeTrainerStrip = -1;
    self.strafeTrainerWord = -1;
    self.strafeTrainerSentNorth = undefined;
    self _forceHidden();
    self _sendNorthConfigString(getNorthYaw());
    if (!self.strafeTrainerEnabled && !self.fpsWheelEnabled)
    {
        self openCJ\huds\hudFpsWheel::resetTickerTapeWidth();
    }
}
