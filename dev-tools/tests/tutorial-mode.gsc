#include openCJ\util;

// Tutorial-mode fixture: the tutorial save flag, the native auto-FPS and
// autostrafe script API and the RPG push on test clients. Needs an engine built
// with server-ext/opencj_autofps.cpp, server-ext/opencj_autostrafe.cpp and the
// per-player RPG push.
// Test clients never send movement commands through the engine hook, so this
// cannot observe a chosen FPS or strafe; tutorial-autofps-engine.cpp and
// tutorial-autostrafe-engine.cpp test the rules themselves. Neither proves that
// a real game client applies com_maxfps.
main()
{
    if (getCvarInt("opencj_isolated_demo_test") != 1)
    {
        return;
    }
    level.tutorialChecks = 0;
    level.tutorialFailures = 0;
    // Weapons and menus can only be precached before the first wait.
    precacheItem("rpg_mp");
    // Client turning sends its commands through the client command menu.
    if (!isDefined(level.menu))
    {
        level.menu = [];
    }
    level.menu["clientcmd"] = "openCJ_clientcmd";
    precacheMenu(level.menu["clientcmd"]);

    checkSaveFlag();
    wait 1;
    checkAutoFPSOnTestClient();
    checkRPGPush();

    printf("TUTORIAL MODE COMPLETE failures=" + level.tutorialFailures +
           " checks=" + level.tutorialChecks + "\n");
}

checkSaveFlag()
{
    openCJ\savePosition::onInit();
    check(level.saveFlags[level.saveFlagName_tutorial] == 512, "tutorial save flag uses bit 512");

    save = spawnStruct();
    save.flags = 512 | 256 | 1;
    check(openCJ\savePosition::isTutorialRun(save), "tutorial flag read among other flags");
    save.flags = 256 | 128 | 64 | 32 | 8 | 4 | 2 | 1;
    check(!openCJ\savePosition::isTutorialRun(save), "other flags do not mean tutorial");
}

checkAutoFPSOnTestClient()
{
    player = addTestClient();
    wait 0.2;
    check(isDefined(player), "test client available");
    if (!isDefined(player))
    {
        return;
    }

    player.sessionTeam = "allies";
    player.sessionState = "playing";
    player.pers["team"] = "allies";
    player spawn((0, 0, 700), (0, 0, 0));
    wait 0.05;

    check(player getAutoFPS() == 0, "auto FPS is off by default");
    check(player setAutoFPSEnabled(true), "enabling auto FPS succeeds");
    wait 0.15;
    // Nothing is sent before the client's first movement command.
    check(player getAutoFPS() == 0, "enabled auto FPS has sent nothing yet");
    check(player notifyAutoFPSRPGFired(), "RPG shot notification accepted");
    check(player setAutoFPSEnabled(false), "disabling auto FPS succeeds");
    check(player getAutoFPS() == 0, "disabled auto FPS reports 0");

    check(!player isAutoStrafeEnabled(), "autostrafe is off by default");
    check(player setAutoStrafeEnabled(true), "enabling autostrafe succeeds");
    check(player isAutoStrafeEnabled(), "enabled autostrafe reports on");
    check(player setAutoStrafeEnabled(false), "disabling autostrafe succeeds");
    check(!player isAutoStrafeEnabled(), "disabled autostrafe reports off");
    checkCheckpointProjection(player);
    checkAutoStrafeFollowsRunMode(player);
    checkSkipLoadWaitsAFrame(player);
    checkClientTurnRequests(player);
}

// Autostrafe is on only while auto-FPS runs for a tutorial run, and a normal
// run stops it at once (R14). The test client has no started run, so its
// _syncAutoFPSLoop would stop a simulated auto-FPS within a frame; these checks
// therefore run without waiting.
checkAutoStrafeFollowsRunMode(player)
{
    player openCJ\tutorial::setTutorialRun(true);
    player.tutorialAutoFPSActive = true;
    player setAutoStrafeEnabled(true);
    player openCJ\tutorial::setTutorialRun(false);
    check(!player isAutoStrafeEnabled(), "a loaded normal run stops autostrafe at once");
    player openCJ\tutorial::setTutorialRun(true);
    check(player isAutoStrafeEnabled(), "a loaded tutorial run with auto-FPS on strafes again");

    player.tutorialNextRunMode = false;
    player openCJ\tutorial::onRunCreated();
    check(!player isAutoStrafeEnabled(), "a new normal run stops autostrafe at once");
    player.tutorialNextRunMode = true;
    player openCJ\tutorial::onRunCreated();
    check(player isAutoStrafeEnabled(), "a new tutorial run with auto-FPS on strafes");

    player openCJ\tutorial::_stopAutoFPS();
    check(!player isAutoStrafeEnabled(), "stopping auto-FPS stops autostrafe");
    player openCJ\tutorial::setTutorialRun(true);
    check(!player isAutoStrafeEnabled(), "a tutorial run alone does not start autostrafe");

    player.tutorialAutoFPSActive = true;
    player setAutoStrafeEnabled(true);
    player player_onconnect();
    check(!player isAutoStrafeEnabled(), "a player connecting to the slot has no autostrafe");
    player openCJ\tutorial::setTutorialRun(false);
}

// A skipped checkpoint is found inside the engine's movement callback, where
// loading a save crashes the engine; the load must wait for the next frame.
checkSkipLoadWaitsAFrame(player)
{
    player openCJ\tutorial::setTutorialRun(true);
    player.tutorialSkipLoadPending = false;
    player openCJ\tutorial::onCheckpointSkipped();
    check(player openCJ\tutorial::isSkipLoadPending(), "a skipped checkpoint does not load at once");
    player openCJ\tutorial::setTutorialRun(false);
    wait 0.1;
    check(!player openCJ\tutorial::isSkipLoadPending(),
          "a skip load ends without loading once the run is no longer a tutorial run");
}

// Client turning asks the client to turn during a tutorial jump. A test client
// never runs the commands, so it never reports turning: it gets a few start
// requests and then keeps the server-turned view.
checkClientTurnRequests(player)
{
    // Test clients skip the connect callbacks.
    player openCJ\tutorial::onPlayerConnect();
    player openCJ\tutorial::setTutorialRun(true);
    player.tutorialAutoFPSActive = true;
    player setAutoStrafeEnabled(true);
    player setOrigin((0, 0, 2000));
    wait 0.1;
    check(!player isOnGround(), "the test client is in the air");
    player openCJ\tutorial::_syncClientTurn();
    check(player.tutorialClientTurnPrepared, "the first check prepares the client's commands");
    maxUnansweredStarts = 5;
    for (i = 0; i < maxUnansweredStarts + 3; i++)
    {
        // Skip the wait between retries.
        player.tutorialClientTurnRequestTime = -1000000;
        player openCJ\tutorial::_syncClientTurn();
    }
    check(player.tutorialClientTurnUnansweredStarts == maxUnansweredStarts,
          "a client that never answers gets five start requests");
    check(!player.tutorialClientTurnNative, "without an answer the server keeps turning the view");
    player openCJ\tutorial::_stopAutoFPS();
    player openCJ\tutorial::setTutorialRun(false);
}

// Tutorial runs push harder when the RPG fires (64 units/s stock, 85 in tutorial
// runs). A test client standing on the ground fires the real RPG; its velocity on
// the firing frame is compared with the push speed. Test clients keep a level
// view, so this measures the horizontal push; looking down uses the same engine
// code with a different aim direction.
checkRPGPush()
{
    player = addTestClient();
    wait 0.2;
    check(isDefined(player), "RPG test client available");
    if (!isDefined(player))
    {
        return;
    }
    spawnpoints = getEntArray("mp_dm_spawn", "classname");
    check(spawnpoints.size > 0, "stock map provides a player spawn");
    if (spawnpoints.size == 0)
    {
        return;
    }
    spawnHeightUnits = 32;
    groundOrigin = spawnpoints[0].origin + (0, 0, spawnHeightUnits);

    player.sessionTeam = "allies";
    player.sessionState = "playing";
    player.pers["team"] = "allies";
    player spawn(groundOrigin, (0, 0, 0));
    player botStop();
    player takeAllWeapons();
    player giveWeapon("rpg_mp");
    player giveMaxAmmo("rpg_mp");
    player setSpawnWeapon("rpg_mp");
    player botWeapon("rpg_mp");
    // Controls stay unfrozen so the test client's fire button reaches the weapon.
    player freezeControls(false);
    raiseSeconds = 2;
    wait raiseSeconds;

    checkPushMeasurement(player, groundOrigin);
    checkPushLimits(player);
    checkPushFollowsRunMode(player);
}

checkPushMeasurement(player, groundOrigin)
{
    // Speeds are whole units/s after the engine's velocity rounding; allow for
    // float printing, not for a different push.
    toleranceUnitsPerSecond = 0.5;

    check(player getRPGPushSpeed() == 64, "a new player starts with the stock RPG push");
    pushed = player measureRPGPush(groundOrigin);
    check(abs(pushed - 64) < toleranceUnitsPerSecond,
          "stock push moves the shooter back 64 units/s (measured " + pushed + ")");

    check(player setRPGPushSpeed(85), "push speed 85 is accepted");
    pushed = player measureRPGPush(groundOrigin);
    check(abs(pushed - 85) < toleranceUnitsPerSecond,
          "push speed 85 moves the shooter back 85 units/s (measured " + pushed + ")");
}

checkPushLimits(player)
{
    check(!player setRPGPushSpeed(-1), "a negative push speed is refused");
    check(!player setRPGPushSpeed(1001), "a push speed above 1000 is refused");
    check(player getRPGPushSpeed() == 85, "refused speeds keep the previous push");
}

// Every run mode change sets the push at once, and a new player in the slot
// never keeps the previous player's push.
checkPushFollowsRunMode(player)
{
    player openCJ\tutorial::setTutorialRun(false);
    check(player getRPGPushSpeed() == 64, "a loaded normal run uses the stock push");
    player openCJ\tutorial::setTutorialRun(true);
    check(player getRPGPushSpeed() == 85, "a loaded tutorial run uses the stronger push");

    player.tutorialNextRunMode = false;
    player openCJ\tutorial::onRunCreated();
    check(player getRPGPushSpeed() == 64, "switching to a new normal run restores the stock push");
    player.tutorialNextRunMode = true;
    player openCJ\tutorial::onRunCreated();
    check(player getRPGPushSpeed() == 85, "a new tutorial run gets the stronger push");

    player player_onconnect();
    check(player getRPGPushSpeed() == 64, "a player connecting to the slot gets the stock push");
}

// Fires one rocket while standing still and returns the shooter's speed against
// the view direction on the frame the rocket leaves (units/s). Ground friction
// only acts from the next movement frame on.
measureRPGPush(groundOrigin)
{
    settleSeconds = 1;
    fireTimeoutMs = 2000;
    pollSeconds = 0.05;

    self setOrigin(groundOrigin);
    self setVelocity((0, 0, 0));
    self setWeaponAmmoClip("rpg_mp", 1);
    wait settleSeconds;

    aimForward = anglesToForward(self getPlayerAngles());
    self botAction("+fire");
    deadlineMs = getTime() + fireTimeoutMs;
    while (self getWeaponAmmoClip("rpg_mp") > 0 && getTime() < deadlineMs)
    {
        wait pollSeconds;
    }
    velocity = self getVelocity();
    self botAction("-fire");
    return -1 * vectorDot(velocity, aimForward);
}

check(passed, label)
{
    level.tutorialChecks++;
    if (passed)
    {
        printf("TUTORIAL MODE PASS: " + label + "\n");
        return;
    }
    level.tutorialFailures++;
    printf("TUTORIAL MODE FAIL: " + label + "\n");
}

// Check the landing target through the production checkpoint selection helper.
checkCheckpointProjection(player)
{
    checkpoint = spawnStruct();
    checkpoint.origin = (10, 20, 30);
    point = player openCJ\tutorial::_nearestCheckpointPoint(checkpoint);
    check(point == checkpoint.origin, "checkpoint without an area uses its origin");

    checkpoint.area = [];
    checkpoint.area[0] = (0, 0, 50);
    checkpoint.area[1] = (100, 0, 50);
    checkpoint.area[2] = (100, 100, 50);
    checkpoint.area[3] = (0, 100, 50);
    player setOrigin((-20, 30, 200));
    point = player openCJ\tutorial::_nearestCheckpointPoint(checkpoint);
    check(distanceSquared(point, (0, 30, 50)) < 0.001,
          "outside player aims at the nearest edge");

    reversedArea = [];
    for(i = 0; i < checkpoint.area.size; i++)
    {
        reversedArea[i] = checkpoint.area[checkpoint.area.size - 1 - i];
    }
    checkpoint.area = reversedArea;
    point = player openCJ\tutorial::_nearestCheckpointPoint(checkpoint);
    check(distanceSquared(point, (0, 30, 50)) < 0.001,
          "reversed polygon keeps the same landing target");

    player setOrigin((40, 60, 200));
    point = player openCJ\tutorial::_nearestCheckpointPoint(checkpoint);
    check(distanceSquared(point, (40, 60, 50)) < 0.001,
          "player above the area keeps its horizontal position");

    checkpoint.area[0] = (0, 0, 0);
    checkpoint.area[1] = (100, 0, 100);
    checkpoint.area[2] = (100, 100, 100);
    checkpoint.area[3] = (0, 100, 0);
    player setOrigin((50, -20, 200));
    point = player openCJ\tutorial::_nearestCheckpointPoint(checkpoint);
    check(distanceSquared(point, (50, 0, 50)) < 0.001,
          "sloped edge interpolates the landing height");

    point = openCJ\tutorial::_nearestPointOnCheckpointEdge(
        (20, 30, 100), (1, 2, 3), (1, 2, 3));
    check(point == (1, 2, 3), "zero-length edge avoids division");
}
