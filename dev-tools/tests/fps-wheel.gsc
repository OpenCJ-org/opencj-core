// FPS wheel strip setting in the engine's GSC VM, with a synthetic client and no database.
// gsc_fixture.py wraps the strip's client cvars so they can be read here, and replaces its three
// movement-key checks with fixtureMoveLeftPressed / fixtureMoveRightPressed /
// fixtureForwardPressed, because a test client presses no keys. This checks what the server sends
// and when, not that the client draws and scrolls the strip.
main()
{
    level.failures = 0;
    level.checks = 0;
    openCJ\settings::onInit();
    // The strip's width follows the field of view setting, which graphics.gsc registers.
    openCJ\settings::addSettingInt("fov", 13, 160, 90, "", undefined);
    openCJ\huds\hudFpsWheel::onInit();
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
    player openCJ\settings::onPlayerConnect();
    player.settingsLoaded = true;
    player openCJ\huds\hudFpsWheel::onPlayerConnect();
    player.sessionState = "playing";
    // No FPS mode yet: settings apply at login, before the first run sets it (as on a real join).

    player verifyOffByDefault();
    player verifyTurnOn();
    player.FPSMode = "mix";
    player verifyShownOnlyInAir();
    player verifyHiddenOutsideOwnStrafe();
    player verifyKeyModes();
    player verifyHaxStrips();
    player verifyFieldOfView();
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
    self openCJ\settings::setSettingByScript("fpswheel", "1");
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

// 16:9 horizontal field of view from cg_fov (4:3): 2 x atan(tan(fov / 2) x 4 / 3).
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

fixtureForwardPressed()
{
    return isDefined(self.fixtureForwardHeld) && self.fixtureForwardHeld;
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
