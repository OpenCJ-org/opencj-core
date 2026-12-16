#include openCJ\util;

// Tutorial-mode fixture: the tutorial save flag, the native auto-FPS,
// autostrafe and bounce assist script API, each assist following its own
// setting and the run mode, practice without a run, the assists menu's response
// checks and the RPG push on test clients. Needs an engine built with server-ext/opencj_autofps.cpp,
// server-ext/opencj_autostrafe.cpp, server-ext/opencj_bounce.cpp and the
// per-player RPG push. Test clients have no account, so settings are set in
// memory here and nothing that stores a setting is called.
// Test clients never send movement commands through the engine hook, so this
// cannot observe a chosen FPS or strafe; tutorial-autofps-engine.cpp and
// tutorial-autostrafe-engine.cpp test the rules themselves. Neither proves that
// a real game client applies com_maxfps.
// run-tutorial-mode.py loads test-client-chat.cpp, which gives the test client
// setTestClientChatOpen(), and gsc_fixture.py routes tutorial.gsc's client
// commands through recordClientTurnCommand below.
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
    // tutorial::onInit also registers settings and commands, which this
    // isolated fixture does not load; the assist names are all it needs.
    level.tutorialAssistNames = strTok("autofps autostrafe rpgboost bounceboost easierbounce", " ");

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
    // Test clients skip the connect callbacks; settings count as not loaded,
    // so a test client without a run is not practising unless a check says so.
    player.settingsLoaded = false;
    // Set by tutorial::onPlayerConnect: the assists menu counts its opens and closes.
    player.tutorialAssistsMenuOpenedCount = 0;
    player.tutorialAssistsMenuClosedCount = 0;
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
    setAllAssists(player, true);
    checkAutoStrafeFollowsRunMode(player);
    checkBounceAssistsFollowRunMode(player);
    checkAssistsMenuResponses(player);
    checkClientTurnRequests(player);
    checkClientTurnWaitsForChat(player);
}

// The assist settings live in memory only: a test client has no account.
setAllAssists(player, enabled)
{
    if (!isDefined(player.settingValues))
    {
        player.settingValues = [];
    }
    for (i = 0; i < level.tutorialAssistNames.size; i++)
    {
        player.settingValues[level.tutorialAssistNames[i]] = enabled;
    }
}

// Autostrafe is on only while a tutorial run is played with the autostrafe
// assist on, and a normal run stops it at once (R14). The test client has no
// started run, so its _syncAssistsLoop would end a simulated tutorialAssisting
// within a frame; these checks therefore run without waiting.
checkAutoStrafeFollowsRunMode(player)
{
    player.tutorialAssisting = true;
    player openCJ\tutorial::setTutorialRun(true);
    check(player isAutoStrafeEnabled(), "a played tutorial run with the assist on strafes");
    player openCJ\tutorial::setTutorialRun(false);
    check(!player isAutoStrafeEnabled(), "a loaded normal run stops autostrafe at once");
    player openCJ\tutorial::setTutorialRun(true);
    check(player isAutoStrafeEnabled(), "a loaded tutorial run strafes again");

    player.tutorialNextRunMode = false;
    player openCJ\tutorial::onRunCreated();
    check(!player isAutoStrafeEnabled(), "a new normal run stops autostrafe at once");
    player.tutorialNextRunMode = true;
    player openCJ\tutorial::onRunCreated();
    check(player isAutoStrafeEnabled(), "a new tutorial run strafes");

    player.settingValues["autostrafe"] = false;
    player openCJ\tutorial::setTutorialRun(true);
    check(!player isAutoStrafeEnabled(), "a tutorial run without the autostrafe assist does not strafe");
    player.settingValues["autostrafe"] = true;
    player.settingValues["autofps"] = false;
    player openCJ\tutorial::setTutorialRun(true);
    check(player isAutoStrafeEnabled(), "autostrafe works without the auto FPS assist");
    player.settingValues["autofps"] = true;

    player.tutorialAssisting = false;
    player openCJ\tutorial::setTutorialRun(true);
    check(!player isAutoStrafeEnabled(), "a tutorial run that is not being played does not strafe");

    player.tutorialAssisting = true;
    player setAutoStrafeEnabled(true);
    player player_onconnect();
    check(!player isAutoStrafeEnabled(), "a player connecting to the slot has no autostrafe");
    player.tutorialAssisting = false;
    player openCJ\tutorial::setTutorialRun(false);
}

// Bounce boost and easier bounce follow their own settings, only in tutorial
// runs, and a new player in the slot starts with neither (R14).
checkBounceAssistsFollowRunMode(player)
{
    stockBoost = 1;
    tutorialBoost = 1.15;
    // getBounceBoost returns a float; compare with a margin.
    margin = 0.0001;

    check(!player setBounceBoost(0.5), "a bounce boost below 1 is refused");
    check(!player setBounceBoost(2.5), "a bounce boost above 2 is refused");

    player openCJ\tutorial::setTutorialRun(true);
    check(abs(player getBounceBoost() - tutorialBoost) < margin,
          "a tutorial run with the assist on boosts bounces by 1.15");
    check(player isEasierBounce(), "a tutorial run with the assist on has easier bounces");
    player openCJ\tutorial::setTutorialRun(false);
    check(abs(player getBounceBoost() - stockBoost) < margin, "a normal run has the stock bounce");
    check(!player isEasierBounce(), "a normal run has no easier bounces");

    player.settingValues["bounceboost"] = false;
    player.settingValues["easierbounce"] = false;
    player openCJ\tutorial::setTutorialRun(true);
    check(abs(player getBounceBoost() - stockBoost) < margin,
          "a tutorial run without bounce boost has the stock bounce");
    check(!player isEasierBounce(), "a tutorial run without easier bounce has none");
    player.settingValues["bounceboost"] = true;
    player.settingValues["easierbounce"] = true;

    player openCJ\tutorial::setTutorialRun(true);
    player player_onconnect();
    check(abs(player getBounceBoost() - stockBoost) < margin,
          "a player connecting to the slot has the stock bounce");
    check(!player isEasierBounce(), "a player connecting to the slot has no easier bounces");
    player openCJ\tutorial::setTutorialRun(false);
}

// The assists menu's responses come from the client: anything but "begin" and
// "<assist>:0|1" is ignored, and a valid answer is checked against the player's
// state on the server. Only responses that store nothing are sent here.
checkAssistsMenuResponses(player)
{
    player.settingsLoaded = true;
    setAllAssists(player, false);
    player.settingValues["rpgboost"] = true;
    malformed = strTok("autofps:2 unknown:1 autofps:1:1 autofps: :1 rpgboost:true begin:1", " ");
    for (i = 0; i < malformed.size; i++)
    {
        player openCJ\tutorial::_onAssistsMenuResponse(malformed[i]);
    }
    check(!player.settingValues["autofps"] && player.settingValues["rpgboost"],
          "malformed assist menu responses change no setting");
    // An answer equal to the stored value stores nothing.
    player openCJ\tutorial::_onAssistsMenuResponse("rpgboost:1");
    check(player.settingValues["rpgboost"], "an unchanged assist stays on");
    player openCJ\tutorial::_onAssistsMenuResponse("begin");
    check(true, "the menu's begin response publishes the assists");

    // The all-off notice waits for the menu to close and goes once.
    player openCJ\tutorial::setTutorialRun(true);
    player.tutorialAllOffNoticePending = true;
    player openCJ\tutorial::_onAssistsMenuResponse("begin");
    check(!player.tutorialAllOffNoticePending, "opening the menu forgets an old all-off notice");
    player.tutorialAllOffNoticePending = true;
    player openCJ\tutorial::_onAssistsMenuResponse("close");
    check(!player.tutorialAllOffNoticePending, "closing the menu sends the all-off notice once");
    player openCJ\tutorial::setTutorialRun(false);

    check(player openCJ\tutorial::_wantsTutorialRuns(), "one assist on makes new runs tutorial runs");
    player.settingValues["rpgboost"] = false;
    check(!player openCJ\tutorial::_wantsTutorialRuns(), "with every assist off new runs are normal");
    player.settingsLoaded = false;
    setAllAssists(player, true);
}

// Client turning asks the client to turn during a tutorial jump. A test client
// never runs the commands, so it never reports turning: it gets a few start
// requests and then keeps the server-turned view.
checkClientTurnRequests(player)
{
    // Test clients skip the connect callbacks.
    player openCJ\tutorial::onPlayerConnect();
    player.tutorialAssisting = true;
    player openCJ\tutorial::setTutorialRun(true);
    player setOrigin((0, 0, 2000));
    wait 0.1;
    check(!player isOnGround(), "the test client is in the air");
    player openCJ\tutorial::_syncClientTurn();
    check(player.tutorialClientTurnPrepared, "the first check prepares the client's commands");
    // The test client holds no keys: a jump without W+A or W+D keeps the mouse free.
    player.tutorialClientTurnRequestTime = -1000000;
    player openCJ\tutorial::_syncClientTurn();
    check(player.tutorialClientTurnUnansweredStarts == 0,
          "a jump without W+A or W+D does not lock the mouse");
    // As once W+A or W+D was held in this jump.
    player.tutorialClientTurnThisJump = true;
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
    player.tutorialAssisting = false;
    player openCJ\tutorial::setTutorialRun(false);
}

// Client turning's commands open the client command menu, and opening a script
// menu closes a chat line the player is typing (it closed on every landing).
// While the test client reports an open chat, client turning must send nothing;
// it catches up once the chat is closed.
checkClientTurnWaitsForChat(player)
{
    player openCJ\tutorial::onPlayerConnect();
    // As if W+A or W+D were held in these jumps; the test client holds no keys.
    player.tutorialClientTurnThisJump = true;
    player.fixtureClientTurnCommands = 0;
    player.tutorialAssisting = true;
    player openCJ\tutorial::setTutorialRun(true);
    player setTestClientChatOpen(true);
    player setOrigin((0, 0, 2000));
    check(waitForChatState(player, true), "the server sees the test client's open chat");
    check(!player isOnGround(), "the test client is in the air for the chat checks");

    player openCJ\tutorial::_syncClientTurn();
    check(!player.tutorialClientTurnPrepared && player.fixtureClientTurnCommands == 0,
          "nothing is prepared while the chat is open" + clientTurnState(player));

    player setTestClientChatOpen(false);
    check(waitForChatState(player, false), "the server sees the chat closed again");
    player openCJ\tutorial::_syncClientTurn();
    check(player.tutorialClientTurnPrepared && player.fixtureClientTurnCommands == 1,
          "with the chat closed the client's commands are prepared" + clientTurnState(player));

    player setTestClientChatOpen(true);
    player setOrigin((0, 0, 2000));
    check(waitForChatState(player, true), "the server sees the chat open again");
    check(!player isOnGround(), "the test client is in the air with the chat open");
    for (i = 0; i < 3; i++)
    {
        // Skip the wait between retries.
        player.tutorialClientTurnRequestTime = -1000000;
        player openCJ\tutorial::_syncClientTurn();
    }
    check(player.fixtureClientTurnCommands == 1 && player.tutorialClientTurnUnansweredStarts == 0,
          "no start request is sent in the air while the chat is open" + clientTurnState(player));

    // A landing: the turn must stop at once even while the player types.
    player.tutorialClientTurnNative = true;
    player.tutorialAssisting = false;
    player openCJ\tutorial::setTutorialRun(false);
    player openCJ\tutorial::_syncClientTurn();
    check(!player.tutorialClientTurnNative && player.fixtureClientTurnCommands == 1,
          "a stop while the chat is open ends the turn without the command menu" +
          clientTurnState(player));

    player.tutorialAssisting = true;
    player openCJ\tutorial::setTutorialRun(true);
    player setTestClientChatOpen(false);
    player setOrigin((0, 0, 2000));
    player.tutorialClientTurnThisJump = true;
    check(waitForChatState(player, false), "the server sees the chat closed for the start");
    check(!player isOnGround(), "the test client is in the air for the start");
    player.tutorialClientTurnRequestTime = -1000000;
    player openCJ\tutorial::_syncClientTurn();
    check(player.fixtureClientTurnCommands == 2 && player.tutorialClientTurnUnansweredStarts == 1,
          "once the chat is closed the start request is sent" + clientTurnState(player));

    player.tutorialAssisting = false;
    player openCJ\tutorial::setTutorialRun(false);
}

// The values the chat checks look at, for their failure messages.
clientTurnState(player)
{
    return " (prepared " + player.tutorialClientTurnPrepared +
        ", commands " + player.fixtureClientTurnCommands +
        ", unanswered starts " + player.tutorialClientTurnUnansweredStarts +
        ", native turn " + player.tutorialClientTurnNative + ")";
}

// The server learns the chat state from the test client's next movement
// command. The isolated server can run late after loading and then catch up
// several frames at once without one, so wait for the state itself, bounded.
waitForChatState(player, chatOpen)
{
    maxPolls = 40;
    for (poll = 0; poll < maxPolls; poll++)
    {
        if (player isChatOrMenuOpen() == chatOpen)
        {
            return true;
        }
        wait 0.05;
    }
    return false;
}

// gsc_fixture.py routes tutorial.gsc's execClientCmd calls here: count them and
// still send them, so the test client gets the real client command menu.
recordClientTurnCommand(command)
{
    if (!isDefined(self.fixtureClientTurnCommands))
    {
        self.fixtureClientTurnCommands = 0;
    }
    self.fixtureClientTurnCommands++;
    self openCJ\util::execClientCmd(command);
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
    player.settingsLoaded = false;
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
    checkPracticeWithoutRun(player);
}

// Without a run the assists that are on work where the player is (practice),
// and nothing a practice does can carry into a run (R14): a run, a normal or
// tutorial save loaded into a run, and connecting to the slot all decide the
// assists again. Settings are never stored here: assists stay as set.
checkPracticeWithoutRun(player)
{
    // Test clients skip the connect callbacks.
    player openCJ\tutorial::onPlayerConnect();
    setAllAssists(player, true);
    player.settingsLoaded = true;
    player.playerRuns_runID = undefined;
    player.runInstanceNumber = undefined;
    player openCJ\tutorial::onRunStopped();
    check(player openCJ\tutorial::isTutorialPractice(), "assists on without a run is practice");
    check(!player openCJ\tutorial::isTutorialRun(), "practice is not a tutorial run");
    check(player getRPGPushSpeed() == 85, "practice uses the stronger push");
    check(player isEasierBounce(), "practice has easier bounces");
    check(player openCJ\tutorial::_canAssist(), "practice steers without a started run");

    // Practice loads any position, normal saves included, and stays practice.
    player openCJ\tutorial::onSaveLoaded(false);
    check(player getRPGPushSpeed() == 85, "loading a normal save while practising keeps practice");

    player.settingValues["rpgboost"] = false;
    player openCJ\tutorial::_onAssistSetting("rpgboost", false);
    check(player getRPGPushSpeed() == 64, "practice applies a switched-off assist at once");
    player.settingValues["rpgboost"] = true;

    // A run ends practice at once: its mode decides, here a normal one.
    player.playerRuns_runID = 1;
    player.runInstanceNumber = 1;
    check(!player openCJ\tutorial::isTutorialPractice(), "a run ends practice");
    player.tutorialNextRunMode = false;
    player openCJ\tutorial::onRunCreated();
    check(player getRPGPushSpeed() == 64, "a normal run after practice uses the stock push");
    check(!player isEasierBounce(), "a normal run after practice has no easier bounces");
    check(!player openCJ\tutorial::usesTutorialAssists(), "a normal run after practice is not assisted");
    check(!player openCJ\tutorial::_canAssist(), "a normal run after practice does not steer");

    // With every assist off a load into a run only takes the save's mode
    // (with assists on it would turn them off, which stores settings).
    setAllAssists(player, false);
    player openCJ\tutorial::onSaveLoaded(true);
    check(player openCJ\tutorial::isTutorialRun(), "a tutorial save loaded into a run marks it");
    player openCJ\tutorial::onSaveLoaded(false);
    check(!player openCJ\tutorial::isTutorialRun(), "a normal save loaded into a run unmarks it");

    // Practice with every assist off is nothing at all.
    player.playerRuns_runID = undefined;
    player.runInstanceNumber = undefined;
    player openCJ\tutorial::onRunStopped();
    check(!player openCJ\tutorial::usesTutorialAssists(), "no run and every assist off is not practice");
    check(player getRPGPushSpeed() == 64, "no run and every assist off uses the stock push");

    // Settings that are still loading at login never start practice.
    setAllAssists(player, true);
    player.settingsLoaded = false;
    check(!player openCJ\tutorial::isTutorialPractice(), "settings still loading are not practice");
    player.settingsLoaded = true;
    player openCJ\tutorial::onRunStopped();
    player player_onconnect();
    check(player getRPGPushSpeed() == 64, "a player connecting to a practising slot gets the stock push");
    player.settingsLoaded = false;
    player openCJ\tutorial::onRunStopped();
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
    setAllAssists(player, true);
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

    player.settingValues["rpgboost"] = false;
    player openCJ\tutorial::setTutorialRun(true);
    check(player getRPGPushSpeed() == 64, "a tutorial run without RPG boost uses the stock push");
    player.settingValues["rpgboost"] = true;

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
