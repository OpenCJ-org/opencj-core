// FPS wheel strip setting in the engine's GSC VM, with a synthetic client and no database.
// gsc_fixture.py wraps the strip's client cvars so they can be read here, and replaces its three
// movement-key checks with fixtureMoveLeftPressed / fixtureMoveRightPressed /
// fixtureForwardPressed and its jump check with fixtureJumpPressed, because a test client presses
// no keys, its getVelocity with
// fixtureVelocity, because a test client does not move, and its getUserInfo with fixtureUserInfo,
// because a test client has no client game to report cg_fov and its screen. This checks what the
// server sends and when, not that the client draws and scrolls the strip or registers userinfo.
main()
{
    level.failures = 0;
    level.checks = 0;
    openCJ\settings::onInit();
    // The strip's width follows the field of view setting, which graphics.gsc registers.
    openCJ\settings::addSettingInt("fov", 13, 160, 90, "", undefined);
    openCJ\huds\hudFpsWheel::onInit();
    // The strafe trainer draws the same strip; turning one on turns the other off.
    openCJ\huds\hudStrafeTrainer::onInit();
    settingNames = getArrayKeys(level.settings);
    for (i = 0; i < settingNames.size; i++)
    {
        level.settings[settingNames[i]].sessionOnly = true;
    }
    wait 1;
    player = addTestClient();
    wait 0.2;
    check(isDefined(player), "test client connected");
    if (!isDefined(player))
    {
        finish();
        return;
    }
    // openCJ\fps::onInit names the allowhax setting in the game; this fixture skips it.
    level.allowHaxStr = "allowhax";
    player.fixtureCvars = [];
    player.fixtureCvarWrites = [];
    player.fixtureUserInfo = [];
    // Takeoffs below are jumps unless a check says otherwise.
    player.fixtureJumpHeld = true;
    player openCJ\settings::onPlayerConnect();
    player.settingsLoaded = true;
    player openCJ\huds\hudFpsWheel::onPlayerConnect();
    player openCJ\huds\hudStrafeTrainer::onPlayerConnect();
    player.sessionState = "playing";
    // No FPS mode yet: settings apply at login, before the first run sets it (as on a real join).

    player verifyOffByDefault();
    player verifyTurnOn();
    player.FPSMode = "mix";
    player verifyShownOnlyInAir();
    player verifyHiddenOutsideOwnStrafe();
    player verifyTeleports();
    player verifyJumpAfterTeleport();
    player verifyKeyModes();
    player verifyHaxStrips();
    player verifySpeedRanges();
    player verifyFieldOfView();
    player verifyReportedView();
    player verifyStrafeTrainerExclusive();
    player verifyBothStoredOn();
    player verifyTurnOff();
    finish();
}

verifyOffByDefault()
{
    check(!self.settingValues["fpswheel"], "the setting is off by default");
    self openCJ\huds\hudFpsWheel::onOnGround(false);
    check(!self.fpsWheelShown && !isDefined(self.fixtureCvars["opencj_fpswheel_strip"]),
          "while the setting is off, a takeoff shows and sends nothing");
}

verifyTurnOn()
{
    // The client kept "shown" from an earlier connection (a server restart while in the air).
    self.fixtureCvars["opencj_fpswheel_shown"] = "1";
    self openCJ\settings::setSettingByScript("fpswheel", "1");
    check(self.fixtureCvars["opencj_fpswheel_shown"] == "0",
          "turning it on, as at login, hides a strip the client still shows from before");
    check(self.fixtureCvars["opencj_fpswheel"] == "1", "turning it on enables the HUD");
    check(self.fixtureCvars["opencj_fpswheel_strip"] == "0",
          "turning it on selects the W+A strip");
    check(isDefined(self.fixtureCvars["compassTickertapeStretch"]),
          "turning it on sets the strip's width");
    check(!self.fpsWheelShown, "turning it on does not show the strip on the ground");
}

verifyShownOnlyInAir()
{
    self openCJ\huds\hudFpsWheel::onOnGround(false);
    check(self.fpsWheelShown && self.fixtureCvars["opencj_fpswheel_shown"] == "1",
          "a takeoff shows the strip");
    writes = self.fixtureCvarWrites["opencj_fpswheel_shown"];
    self openCJ\huds\hudFpsWheel::onOnGround(false);
    check(self.fixtureCvarWrites["opencj_fpswheel_shown"] == writes,
          "a repeated air state sends nothing again");
    self openCJ\huds\hudFpsWheel::onOnGround(true);
    check(!self.fpsWheelShown && self.fixtureCvars["opencj_fpswheel_shown"] == "0",
          "a landing hides the strip");
}

verifyHiddenOutsideOwnStrafe()
{
    self.cpc = spawnStruct();
    self openCJ\huds\hudFpsWheel::onOnGround(false);
    check(!self.fpsWheelShown, "the checkpoint editor keeps the strip hidden");
    self.cpc = undefined;
    self.playingDemo = true;
    self openCJ\huds\hudFpsWheel::onOnGround(false);
    check(!self.fpsWheelShown, "demo playback keeps the strip hidden");
    self.playingDemo = undefined;
    self.noclip = true;
    self openCJ\huds\hudFpsWheel::onOnGround(false);
    check(!self.fpsWheelShown, "noclip and UFO keep the strip hidden");
    self.noclip = false;
    self openCJ\huds\hudFpsWheel::onOnGround(false);
    check(self.fpsWheelShown, "leaving noclip, a takeoff shows the strip again");
    self.noclip = true;
    self openCJ\huds\hudFpsWheel::whileAlive();
    check(!self.fpsWheelShown, "starting noclip in the air hides a shown strip");
    self.noclip = false;
    self openCJ\huds\hudFpsWheel::onOnGround(false);
    self openCJ\huds\hudFpsWheel::onSpawnSpectator();
    check(!self.fpsWheelShown && self.fixtureCvars["opencj_fpswheel_shown"] == "0",
          "spectating hides a shown strip");
}

// A load (G+G) or spawn moves the player, and the ground check reads the first frames after the
// move as airborne; neither may show the strip.
verifyTeleports()
{
    self openCJ\huds\hudFpsWheel::onOnGround(false);
    check(self.fpsWheelShown, "a takeoff shows the strip before a load");
    self openCJ\huds\hudFpsWheel::onLoadPosition();
    check(!self.fpsWheelShown && self.fixtureCvars["opencj_fpswheel_shown"] == "0",
          "a load hides the strip");
    self openCJ\huds\hudFpsWheel::onOnGround(false);
    check(!self.fpsWheelShown, "the airborne reading right after a load does not show the strip");
    self openCJ\huds\hudFpsWheel::onOnGround(true);
    self.fixtureCvars["opencj_fpswheel_shown"] = "1";
    self openCJ\huds\hudFpsWheel::onSpawnPlayer();
    check(self.fixtureCvars["opencj_fpswheel_shown"] == "0",
          "a spawn sends hidden even when the server already thinks it is hidden");
    self openCJ\huds\hudFpsWheel::onOnGround(false);
    check(!self.fpsWheelShown, "the airborne reading right after a spawn does not show the strip");
    wait 0.25;
    self openCJ\huds\hudFpsWheel::onOnGround(true);
    self openCJ\huds\hudFpsWheel::onOnGround(false);
    check(self.fpsWheelShown, "a real takeoff 250 ms after a load or spawn shows the strip");
    self openCJ\huds\hudFpsWheel::onOnGround(true);
}

// After a load or spawn the strip waits for a jump: G+G against a wall and falling down is no
// strafe. Once jumped, walk-offs, slides and bhops show it again until the next load.
verifyJumpAfterTeleport()
{
    self openCJ\huds\hudFpsWheel::onLoadPosition();
    wait 0.25;
    self.fixtureJumpHeld = false;
    self openCJ\huds\hudFpsWheel::onOnGround(false);
    check(!self.fpsWheelShown, "falling after a load without jumping does not show the strip");
    self openCJ\huds\hudFpsWheel::onOnGround(true);
    self.fixtureJumpHeld = true;
    self openCJ\huds\hudFpsWheel::whileAlive();
    self.fixtureJumpHeld = false;
    self openCJ\huds\hudFpsWheel::onOnGround(false);
    check(self.fpsWheelShown, "after a jump since the load, a walk-off or slide shows the strip");
    self openCJ\huds\hudFpsWheel::onOnGround(true);
    self openCJ\huds\hudFpsWheel::onOnGround(false);
    check(self.fpsWheelShown, "later takeoffs (bhops) keep showing it until the next load");
    self openCJ\huds\hudFpsWheel::onOnGround(true);
    self openCJ\huds\hudFpsWheel::onSpawnPlayer();
    wait 0.25;
    self.fixtureJumpHeld = true;
    self openCJ\huds\hudFpsWheel::onOnGround(false);
    check(self.fpsWheelShown, "the first jump after a spawn shows the strip at its own takeoff");
    self openCJ\huds\hudFpsWheel::onOnGround(true);
}

// Held keys go through the real per-frame step (whileAlive), as in play.
verifyKeyModes()
{
    self openCJ\huds\hudFpsWheel::onOnGround(false);
    wait 0.15;
    self.fixtureForwardHeld = true;
    self.fixtureHeldKey = "d";
    self openCJ\huds\hudFpsWheel::whileAlive();
    check(self.fixtureCvars["opencj_fpswheel_strip"] == "1", "W+D selects the W+D strip");
    writes = self.fixtureCvarWrites["opencj_fpswheel_strip"];
    self.fixtureHeldKey = "a";
    self openCJ\huds\hudFpsWheel::whileAlive();
    check(self.fixtureCvarWrites["opencj_fpswheel_strip"] == writes,
          "a second change within 100 ms waits");
    wait 0.15;
    self openCJ\huds\hudFpsWheel::whileAlive();
    check(self.fixtureCvars["opencj_fpswheel_strip"] == "0",
          "the waiting change is sent after 100 ms while W+A is still held");
    wait 0.15;
    self.fixtureForwardHeld = false;
    self openCJ\huds\hudFpsWheel::whileAlive();
    check(self.fixtureCvars["opencj_fpswheel_strip"] == "2", "A alone selects the A strip");
    wait 0.15;
    self.fixtureHeldKey = "d";
    self openCJ\huds\hudFpsWheel::whileAlive();
    check(self.fixtureCvars["opencj_fpswheel_strip"] == "3", "D alone selects the D strip");
    writes = self.fixtureCvarWrites["opencj_fpswheel_strip"];
    wait 0.15;
    self openCJ\huds\hudFpsWheel::whileAlive();
    check(self.fixtureCvarWrites["opencj_fpswheel_strip"] == writes,
          "holding the same keys sends nothing");
    self.fixtureHeldKey = undefined;
    self openCJ\huds\hudFpsWheel::whileAlive();
    check(self.fixtureCvarWrites["opencj_fpswheel_strip"] == writes,
          "without A or D the last strip stays");
    self openCJ\huds\hudFpsWheel::onOnGround(true);
    wait 0.15;
    self.fixtureHeldKey = "a";
    self.fixtureForwardHeld = true;
    self openCJ\huds\hudFpsWheel::whileAlive();
    check(self.fixtureCvarWrites["opencj_fpswheel_strip"] == writes,
          "on the ground a key change swaps nothing");
    self.fixtureHeldKey = undefined;
}

verifyHaxStrips()
{
    self openCJ\huds\hudFpsWheel::onOnGround(false);
    wait 0.15;
    // The allowhax setting decides, not the FPS the run has used.
    self.FPSMode = "mix";
    self.settingValues["allowhax"] = true;
    self.fixtureHeldKey = "a";
    self.fixtureForwardHeld = true;
    self openCJ\huds\hudFpsWheel::whileAlive();
    check(self.fixtureCvars["opencj_fpswheel_strip"] == "4",
          "allowhax on gets the W+A strip with 200 even in a standard run");
    wait 0.15;
    self.FPSMode = "hax";
    self.settingValues["allowhax"] = false;
    self openCJ\huds\hudFpsWheel::whileAlive();
    check(self.fixtureCvars["opencj_fpswheel_strip"] == "0",
          "allowhax off gets the strip without 200 even after hax FPS was used");
    self.fixtureHeldKey = undefined;
    self openCJ\huds\hudFpsWheel::onOnGround(true);
}

// The fast strips (index + 8) from 725 u/s until the speed drops below 675 u/s.
verifySpeedRanges()
{
    self openCJ\huds\hudFpsWheel::onOnGround(false);
    wait 0.15;
    self.fixtureHeldKey = "a";
    self.fixtureForwardHeld = true;
    self.fixtureVelocity = (600, 500, -300);
    self openCJ\huds\hudFpsWheel::whileAlive();
    check(self.fixtureCvars["opencj_fpswheel_strip"] == "8",
          "781 u/s horizontally (vertical speed ignored) selects the fast W+A strip (got " +
          self.fixtureCvars["opencj_fpswheel_strip"] + ")");
    wait 0.15;
    self.fixtureVelocity = (700, 0, 0);
    self openCJ\huds\hudFpsWheel::whileAlive();
    check(self.fixtureCvars["opencj_fpswheel_strip"] == "8",
          "slowing to 700 u/s keeps the fast strip");
    wait 0.15;
    self.fixtureVelocity = (670, 0, 0);
    self openCJ\huds\hudFpsWheel::whileAlive();
    check(self.fixtureCvars["opencj_fpswheel_strip"] == "0",
          "below 675 u/s the slow strip returns");
    wait 0.15;
    self.fixtureVelocity = (720, 0, 0);
    self openCJ\huds\hudFpsWheel::whileAlive();
    check(self.fixtureCvars["opencj_fpswheel_strip"] == "0",
          "speeding up to 720 u/s keeps the slow strip");
    wait 0.15;
    self.fixtureVelocity = (730, 0, 0);
    self.settingValues["allowhax"] = true;
    self openCJ\huds\hudFpsWheel::whileAlive();
    check(self.fixtureCvars["opencj_fpswheel_strip"] == "12",
          "at 730 u/s with allowhax the fast strip with 200");
    self.settingValues["allowhax"] = false;
    self.fixtureVelocity = undefined;
    self.fixtureHeldKey = undefined;
    self openCJ\huds\hudFpsWheel::onOnGround(true);
}

// Without a report from the client: the field of view setting on a 16:9 screen,
// 2 x atan(tan(fov / 2) x (16 / 9) / (4 / 3)).
verifyFieldOfView()
{
    self openCJ\huds\hudFpsWheel::onFieldOfViewChanged(90);
    stretch = float(self.fixtureCvars["compassTickertapeStretch"]);
    check(stretch > 0.2950 && stretch < 0.2955,
          "a 90 degree field of view spans 106.3 degrees of the strip (got " + stretch + ")");
    self openCJ\huds\hudFpsWheel::onFieldOfViewChanged(65);
    stretch = float(self.fixtureCvars["compassTickertapeStretch"]);
    check(stretch > 0.2240 && stretch < 0.2244,
          "a 65 degree field of view spans 80.7 degrees of the strip (got " + stretch + ")");
}

// The client reports cg_fov and its screen shape; cg_fovScale comes from the setting (90: 1.125).
verifyReportedView()
{
    self.settingValues["fov"] = 90;
    self.fixtureUserInfo["cg_fov"] = "70";
    self openCJ\huds\hudFpsWheel::onOnGround(false);
    stretch = float(self.fixtureCvars["compassTickertapeStretch"]);
    check(stretch > 0.2641 && stretch < 0.2645,
          "a takeoff applies a reported cg_fov 70 at fov setting 90: 78.75, 95.2 degrees (got " +
          stretch + ")");
    writes = self.fixtureCvarWrites["compassTickertapeStretch"];
    self openCJ\huds\hudFpsWheel::onOnGround(true);
    self openCJ\huds\hudFpsWheel::onOnGround(false);
    check(self.fixtureCvarWrites["compassTickertapeStretch"] == writes,
          "a takeoff with an unchanged view sends no width");
    self openCJ\huds\hudFpsWheel::onOnGround(true);

    self.settingValues["fov"] = 80;
    self.fixtureUserInfo["cg_fov"] = "abc";
    self.fixtureUserInfo["opencj_screen_aspect"] = "wide 16:10";
    self openCJ\huds\hudFpsWheel::onOnGround(false);
    stretch = float(self.fixtureCvars["compassTickertapeStretch"]);
    check(stretch > 0.2509 && stretch < 0.2513,
          "an unreadable cg_fov falls back to the setting; 16:10 at 80 spans 90.4 degrees (got " +
          stretch + ")");
    self openCJ\huds\hudFpsWheel::onOnGround(true);

    self.fixtureUserInfo["cg_fov"] = "120";
    self.fixtureUserInfo["opencj_screen_aspect"] = "standard";
    self openCJ\huds\hudFpsWheel::onOnGround(false);
    stretch = float(self.fixtureCvars["compassTickertapeStretch"]);
    check(stretch > 0.2220 && stretch < 0.2224,
          "a cg_fov outside 65-80 is ignored; a 4:3 screen spans the field of view itself (got " +
          stretch + ")");
    self openCJ\huds\hudFpsWheel::onOnGround(true);

    self.fixtureUserInfo["cg_fov"] = undefined;
    self.fixtureUserInfo["opencj_screen_aspect"] = "auto";
    self.fixtureUserInfo["opencj_screen_mode"] = "1680x1050";
    self openCJ\huds\hudFpsWheel::onOnGround(false);
    stretch = float(self.fixtureCvars["compassTickertapeStretch"]);
    check(stretch > 0.2509 && stretch < 0.2513,
          "aspect auto at 1680x1050 counts as 16:10 (got " + stretch + ")");
    self openCJ\huds\hudFpsWheel::onOnGround(true);

    self.fixtureUserInfo["opencj_screen_mode"] = "2560x1080";
    self openCJ\huds\hudFpsWheel::onOnGround(false);
    stretch = float(self.fixtureCvars["compassTickertapeStretch"]);
    check(stretch > 0.2676 && stretch < 0.2680,
          "aspect auto at 2560x1080 counts as the widest shape, 16:9 (got " + stretch + ")");
    self openCJ\huds\hudFpsWheel::onOnGround(true);

    self.fixtureUserInfo["opencj_screen_mode"] = "garbage";
    self openCJ\huds\hudFpsWheel::onOnGround(false);
    stretch = float(self.fixtureCvars["compassTickertapeStretch"]);
    check(stretch > 0.2676 && stretch < 0.2680,
          "an unreadable resolution counts as 16:9 (got " + stretch + ")");
    self openCJ\huds\hudFpsWheel::onOnGround(true);
    self.fixtureUserInfo = [];
}

// The strafe trainer scrolls the same ticker tape by its own north, so the two settings are never
// on together, and the one turned off leaves the other's strip width alone.
verifyStrafeTrainerExclusive()
{
    self openCJ\settings::setSettingByScript("strafetrainer", "1");
    check(!self.settingValues["fpswheel"] && !self.fpsWheelEnabled &&
          self.fixtureCvars["opencj_fpswheel"] == "0",
          "turning the strafe trainer on turns the FPS wheel off");
    check(self.fixtureCvars["compassTickertapeStretch"] != "0.5",
          "the strafe trainer keeps the strip width the field of view gives");
    self openCJ\settings::setSettingByScript("fpswheel", "1");
    check(!self.settingValues["strafetrainer"] && !self.strafeTrainerEnabled &&
          self.fpsWheelEnabled,
          "turning the FPS wheel on turns the strafe trainer off");
    check(self.fixtureCvars["compassTickertapeStretch"] != "0.5",
          "the FPS wheel keeps its strip width when the strafe trainer turns off");
}

// Both saved as on (a login applies every stored value): each callback turns the other off. While
// the strafe trainer's callback also applied the FPS wheel again (tutorial mode, since removed),
// reading the other's stored value looped until the script stack overflowed and the server shut
// down (dev, 2026-12-17).
verifyBothStoredOn()
{
    // Login applies settings in no fixed order (settings.gsc applySettingValues).
    order = [];
    order[0] = "fpswheel";
    order[1] = "strafetrainer";
    for (first = 0; first < 2; first++)
    {
        self.settingValues["fpswheel"] = true;
        self.settingValues["strafetrainer"] = true;
        for (i = 0; i < 2; i++)
        {
            name = order[(first + i) % 2];
            self [[level.settings[name].updateFunc]](self.settingValues[name]);
        }
        fpsWheelOn = self.settingValues["fpswheel"] && self.fpsWheelEnabled;
        strafeTrainerOn = self.settingValues["strafetrainer"] && self.strafeTrainerEnabled;
        check(fpsWheelOn != strafeTrainerOn,
              "both saved as on, applying them (" + order[first] + " first) leaves exactly one on");
        check(self.settingValues["fpswheel"] == self.fpsWheelEnabled &&
              self.settingValues["strafetrainer"] == self.strafeTrainerEnabled,
              "both saved as on (" + order[first] + " first), each state matches its setting");
    }
    // Back to the FPS wheel alone for the checks after this one.
    self openCJ\settings::setSettingByScript("fpswheel", "1");
}

verifyTurnOff()
{
    self openCJ\huds\hudFpsWheel::onOnGround(false);
    self openCJ\settings::setSettingByScript("fpswheel", "0");
    check(self.fixtureCvars["opencj_fpswheel"] == "0" && !self.fpsWheelShown &&
          self.fixtureCvars["opencj_fpswheel_shown"] == "0",
          "turning it off hides the strip");
    check(self.fixtureCvars["compassTickertapeStretch"] == "0.5",
          "turning it off restores the ticker tape's default width");
    writes = self.fixtureCvarWrites["opencj_fpswheel_shown"];
    self openCJ\huds\hudFpsWheel::onFieldOfViewChanged(100);
    self openCJ\huds\hudFpsWheel::onOnGround(false);
    check(!self.fpsWheelShown && self.fixtureCvarWrites["opencj_fpswheel_shown"] == writes &&
          self.fixtureCvars["compassTickertapeStretch"] == "0.5",
          "after turning it off, takeoffs and field of view changes send nothing");
}

// Replace the movement-key checks in the isolated copy of huds/hudfpswheel.gsc.
fixtureMoveLeftPressed()
{
    return isDefined(self.fixtureHeldKey) && self.fixtureHeldKey == "a";
}

fixtureMoveRightPressed()
{
    return isDefined(self.fixtureHeldKey) && self.fixtureHeldKey == "d";
}

fixtureJumpPressed()
{
    return isDefined(self.fixtureJumpHeld) && self.fixtureJumpHeld;
}

fixtureForwardPressed()
{
    return isDefined(self.fixtureForwardHeld) && self.fixtureForwardHeld;
}

// Replaces getVelocity in the isolated copy of huds/hudfpswheel.gsc.
fixtureVelocity()
{
    if (isDefined(self.fixtureVelocity))
    {
        return self.fixtureVelocity;
    }
    return (0, 0, 0);
}

// Replaces getUserInfo; like the engine, a missing field reads as "".
fixtureUserInfo(key)
{
    if (isDefined(self.fixtureUserInfo[key]))
    {
        return self.fixtureUserInfo[key];
    }
    return "";
}

// Replaces setClientCvar in the isolated copy of huds/hudfpswheel.gsc.
recordClientCvar(name, value)
{
    self.fixtureCvars[name] = "" + value;
    if (!isDefined(self.fixtureCvarWrites[name]))
    {
        self.fixtureCvarWrites[name] = 0;
    }
    self.fixtureCvarWrites[name]++;
}

check(passed, label)
{
    level.checks++;
    if (!passed)
    {
        level.failures++;
    }
    printf("FPS WHEEL " + label + ": " + passed + "\n");
}

finish()
{
    printf("FPS WHEEL COMPLETE failures=" + level.failures + " checks=" + level.checks + "\n");
}
