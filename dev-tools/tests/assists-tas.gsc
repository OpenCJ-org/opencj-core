#include openCJ\util;

// Assists fixture: the assists (assists.gsc) mark runs TAS (tas.gsc) and never
// steer a run that is not marked, play without a run, the native auto-FPS and
// autostrafe script API, the assists menu's response checks, client turning
// with an open chat, old tutorial saves and the stock RPG push with every assist
// on, and the !assists command forms. Needs an engine built with
// server-ext/opencj_autofps.cpp and server-ext/opencj_autostrafe.cpp. Test
// clients have no account, so settings are set in memory here and the command
// checks make the assist settings session-only, so nothing is stored; a run is
// the playerRuns fields that hasRunID and hasRunStarted read, not a stored run.
// Test clients never send movement commands through the engine hook, so this
// cannot observe a chosen FPS or strafe; tutorial-autofps-engine.cpp and
// tutorial-autostrafe-engine.cpp test the rules themselves. Neither proves that
// a real game client applies com_maxfps.
// run-assists-tas.py loads test-client-chat.cpp, which gives the test client
// setTestClientChatOpen(), and gsc_fixture.py routes assists.gsc's client
// commands through recordClientTurnCommand below, and the private replies of
// assists.gsc and commands_base.gsc through recordCommandMessage.
main()
{
    if (getCvarInt("opencj_isolated_demo_test") != 1)
    {
        return;
    }
    level.assistsChecks = 0;
    level.assistsFailures = 0;
    // Weapons and menus can only be precached before the first wait.
    precacheItem("rpg_mp");
    // Client turning sends its commands through the client command menu.
    if (!isDefined(level.menu))
    {
        level.menu = [];
    }
    level.menu["clientcmd"] = "openCJ_clientcmd";
    precacheMenu(level.menu["clientcmd"]);
    // The real registration of the assist settings and !assists, which the
    // command checks use. tas::onInit is not loaded; its setting name is all
    // this fixture needs.
    openCJ\settings::onInit();
    openCJ\commands_base::onInit();
    openCJ\assists::onInit();
    level.tasAutoSettingName = "tasauto";

    checkSaveFlags();
    wait 1;
    checkAssistsOnTestClient();
    checkStockRPGPush();

    printf("ASSISTS TAS COMPLETE failures=" + level.assistsFailures +
           " checks=" + level.assistsChecks + "\n");
}

// Assisted saves use the TAS flag; old tutorial saves keep their own flag.
checkSaveFlags()
{
    openCJ\savePosition::onInit();
    check(level.saveFlags[level.saveFlagName_tas] == 256, "TAS save flag uses bit 256");
    check(level.saveFlags[level.saveFlagName_tutorial] == 512, "old tutorial save flag stays bit 512");

    save = spawnStruct();
    save.flags = 512 | 256 | 1;
    check(openCJ\savePosition::isTutorialRun(save), "tutorial flag read among other flags");
    save.flags = 256 | 128 | 64 | 32 | 8 | 4 | 2 | 1;
    check(!openCJ\savePosition::isTutorialRun(save), "other flags do not mean tutorial");
    check(openCJ\savePosition::getUsedTAS(save), "TAS flag read among other flags");
}

checkAssistsOnTestClient()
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
    // Test clients skip the connect callbacks.
    player openCJ\assists::onPlayerConnect();
    player openCJ\tutorial::onPlayerConnect();
    // Settings count as not loaded, so a test client without a run is not playing
    // with assists unless a check says so.
    player.settingsLoaded = false;
    player.settingValues = [];
    player.settingValues[level.tasAutoSettingName] = false;
    setAllAssists(player, false);
    player spawn((0, 0, 700), (0, 0, 0));
    wait 0.05;

    checkNativeAPI(player);
    checkAssistsMarkRuns(player);
    checkUnmarkedRunIsNeverAssisted(player);
    checkPlayWithoutRun(player);
    checkAutoFPSKeepsRunMode(player);
    checkOldTutorialSaves(player);
    checkAssistsMenuResponses(player);
    checkAssistsCommands(player);
    checkClientTurnRequests(player);
    checkClientTurnWaitsForChat(player);
}

checkNativeAPI(player)
{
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
}

// The assist settings live in memory only: a test client has no account.
setAllAssists(player, enabled)
{
    for (i = 0; i < level.assistNames.size; i++)
    {
        player.settingValues[level.assistNames[i]] = enabled;
    }
}

// Switches one assist like the settings do: the update function runs first and
// the value is stored after it.
switchAssist(player, name, enabled)
{
    if (name == "autofps")
    {
        player openCJ\assists::_onSettingAutoFPS(enabled);
    }
    else
    {
        player openCJ\assists::_onSettingAutoStrafe(enabled);
    }
    player.settingValues[name] = enabled;
}

// A started, unfinished run as playerRuns describes it.
setStartedRun(player)
{
    player.playerRuns_runID = 1;
    player.runInstanceNumber = 1;
    player.playerRuns_runStarted = true;
    player.playerRuns_runFinished = false;
}

clearRun(player)
{
    player.playerRuns_runID = undefined;
    player.runInstanceNumber = undefined;
    player.playerRuns_runStarted = undefined;
    player.playerRuns_runFinished = undefined;
}

// Any assist on marks the current run TAS before it can steer, and every run the
// player starts or loads while one is on (R14: assisted play never counts as a
// normal run). Turning every assist off keeps the current run's mark.
checkAssistsMarkRuns(player)
{
    player.settingsLoaded = true;
    setAllAssists(player, false);
    setStartedRun(player);
    player openCJ\tas::onRunCreated();
    check(!player openCJ\tas::isTASRun(), "a new run with every assist off is not TAS");

    switchAssist(player, "autostrafe", true);
    check(player openCJ\tas::isTASRun(), "switching an assist on marks the current run TAS");
    check(player isAutoStrafeEnabled(), "the marked run strafes at once");
    check(player openCJ\tas::isTASAfterLoad(false),
          "with an assist on, loading an unmarked save marks the run");
    player openCJ\tas::onRunCreated();
    check(player openCJ\tas::isTASRun(), "with an assist on, a new run is TAS");
    player openCJ\tas::setTASRun(false);
    player openCJ\tas::onRunRestored();
    check(player openCJ\tas::isTASRun(), "with an assist on, a restored run is TAS");

    switchAssist(player, "autostrafe", false);
    check(!player isAutoStrafeEnabled(), "switching autostrafe off stops it at once");
    check(player openCJ\tas::isTASRun(), "switching every assist off keeps the run's mark");
    check(!player openCJ\tas::isTASAfterLoad(false),
          "with every assist off, an unmarked save loads unmarked");
    player openCJ\tas::onRunCreated();
    check(!player openCJ\tas::isTASRun(), "with every assist off, a new run is not TAS");

    // A finished run keeps the category it was stored with.
    player.playerRuns_runFinished = true;
    switchAssist(player, "autofps", true);
    check(!player openCJ\tas::isTASRun(), "an assist switched on does not mark a finished run");
    check(!player openCJ\assists::_canAssist(), "a finished unmarked run is not assisted");
    switchAssist(player, "autofps", false);

    clearRun(player);
    player.settingsLoaded = false;
}

// The steering assists check the mark themselves, so even a run that somehow
// lost it is never assisted, and a run that has not started is not either.
checkUnmarkedRunIsNeverAssisted(player)
{
    player.settingsLoaded = true;
    setStartedRun(player);
    setAllAssists(player, true);
    player openCJ\tas::setTASRun(false);
    player openCJ\assists::_applyAssists();
    check(!player isAutoStrafeEnabled(), "an unmarked run never strafes, whatever the settings");
    check(!player isRPGAim() && !player isAutoRPG(), "an unmarked run never aims or fires the RPG");

    player openCJ\tas::setTASRun(true);
    player.playerRuns_runStarted = false;
    player openCJ\assists::_applyAssists();
    check(!player isAutoStrafeEnabled(), "a marked run that has not started does not strafe");

    player.playerRuns_runStarted = true;
    player openCJ\assists::_applyAssists();
    check(player isAutoStrafeEnabled(), "a started marked run with the assist on strafes");
    check(player isRPGAim() && !player isAutoRPG(), "Auto RPG on (assisted) aims the RPG but does not fire");
    player.settingValues["autorpg"] = 2;
    player openCJ\assists::_applyAssists();
    check(player isRPGAim() && player isAutoRPG(), "Auto RPG full aims and fires");
    player.settingValues["autofps"] = false;
    player openCJ\assists::_applyAssists();
    check(player isAutoStrafeEnabled(), "autostrafe works without the auto FPS assist");
    player.settingValues["autostrafe"] = false;
    player openCJ\assists::_applyAssists();
    check(!player isAutoStrafeEnabled(), "a marked run without the autostrafe assist does not strafe");

    player.settingValues["autostrafe"] = true;
    player.noclip = true;
    player openCJ\assists::_applyAssists();
    check(!player isAutoStrafeEnabled(), "noclip stops autostrafe");
    player.noclip = undefined;

    player openCJ\assists::_applyAssists();
    player player_onconnect();
    check(!player isAutoStrafeEnabled(), "a player connecting to the slot has no autostrafe");
    check(!player isRPGAim() && !player isAutoRPG(), "a player connecting to the slot has no Auto RPG");

    player openCJ\tas::setTASRun(false);
    setAllAssists(player, false);
    clearRun(player);
    player.settingsLoaded = false;
}

// Without a run (after !saverun, in the jump workshop) the assists work where the
// player is; nothing is recorded there, and its saves carry the TAS flag.
checkPlayWithoutRun(player)
{
    clearRun(player);
    setAllAssists(player, true);
    player.settingsLoaded = false;
    check(!player openCJ\assists::isAssistedPractice(), "settings still loading are not practice");

    player.settingsLoaded = true;
    check(player openCJ\assists::isAssistedPractice(), "assists on without a run is practice");
    player openCJ\assists::onRunStopped();
    check(player isAutoStrafeEnabled(), "practice strafes without a run");

    setStartedRun(player);
    check(!player openCJ\assists::isAssistedPractice(), "a run ends practice");
    player openCJ\tas::onRunCreated();
    player openCJ\assists::onRunCreated();
    check(player openCJ\tas::isTASRun(), "a run started from practice with assists on is TAS");

    clearRun(player);
    setAllAssists(player, false);
    player openCJ\assists::onRunStopped();
    check(!player openCJ\assists::isAssistedPractice(), "no run and every assist off is not practice");
    check(!player isAutoStrafeEnabled(), "no run and every assist off does not strafe");
    player openCJ\tas::setTASRun(false);
    player.settingsLoaded = false;
}

// While Auto FPS sets the FPS, the run takes the FPS mode of its rates instead
// of loading the player back for the FPS settings.
checkAutoFPSKeepsRunMode(player)
{
    player.assistAutoFPSActive = true;
    check(player openCJ\assists::isSettingFPS(), "running auto FPS reports that it sets the FPS");
    check(!player openCJ\fps::userSettingsPreventFPSMode("125", "mix"),
          "the FPS settings never load an Auto FPS run back");
    player.assistAutoFPSActive = false;
}

// Runs continued from saves of old tutorial runs stay tutorial runs; new runs
// never are.
checkOldTutorialSaves(player)
{
    setStartedRun(player);
    player openCJ\tutorial::onSaveLoaded(true);
    check(player openCJ\tutorial::isTutorialRun(), "an old tutorial save loaded into a run marks it");
    player openCJ\tutorial::onSaveLoaded(false);
    check(!player openCJ\tutorial::isTutorialRun(), "a normal save loaded into a run unmarks it");
    player openCJ\tutorial::onSaveLoaded(true);
    player openCJ\tutorial::onRunCreated();
    check(!player openCJ\tutorial::isTutorialRun(), "a new run is never a tutorial run");
    clearRun(player);
    player openCJ\tutorial::onSaveLoaded(true);
    check(!player openCJ\tutorial::isTutorialRun(), "a load without a run takes no tutorial mode");
}

// The assists menu's responses come from the client: anything but "begin",
// "close" and "<assist>:0|1" is ignored, removed assists included. Only
// responses that store nothing are sent here.
checkAssistsMenuResponses(player)
{
    player.settingsLoaded = true;
    setAllAssists(player, false);
    player.settingValues["autostrafe"] = true;
    malformed = strTok("autofps:2 unknown:1 autofps:1:1 autofps: :1 autostrafe:true begin:1 " +
                       "rpgboost:1 bounceboost:1 easierbounce:1 autorpg:3 autorpg:true", " ");
    for (i = 0; i < malformed.size; i++)
    {
        player openCJ\assists::_onAssistsMenuResponse(malformed[i]);
    }
    check(!player.settingValues["autofps"] && player.settingValues["autostrafe"],
          "malformed assist menu responses change no setting");
    check(!isDefined(player.settingValues["rpgboost"]), "a removed assist is not stored");
    // An answer equal to the stored value stores nothing.
    player openCJ\assists::_onAssistsMenuResponse("autostrafe:1");
    check(player.settingValues["autostrafe"], "an unchanged assist stays on");

    openedBefore = player.assistsMenuOpenedCount;
    closedBefore = player.assistsMenuClosedCount;
    player openCJ\assists::_onAssistsMenuResponse("begin");
    player openCJ\assists::_onAssistsMenuResponse("close");
    check(player.assistsMenuOpenedCount == openedBefore + 1 &&
          player.assistsMenuClosedCount == closedBefore + 1,
          "the menu counts its opens and closes");

    check(player openCJ\assists::isAnyAssistOn(), "one assist on counts as assists on");
    player.settingValues["autostrafe"] = false;
    check(!player openCJ\assists::isAnyAssistOn(), "every assist off counts as off");
    player.settingsLoaded = false;
}

// !assists typed in chat, through the command dispatcher: one assist by its
// setting name or short name with its value words, the state of one assist,
// every assist at once, no commands of the assists' own, a run marked TAS by the
// command, and malformed words, which must change nothing and get the usage.
// These commands change no movement state, so calling the dispatcher from this
// level thread stands in for the engine's client command path; chat-commands.gsc
// tests that path. The fake player ID only lets the dispatcher see a logged-in
// player; with the settings session-only nothing is stored for it.
checkAssistsCommands(player)
{
    for (i = 0; i < level.assistNames.size; i++)
    {
        level.settings[level.assistNames[i]].sessionOnly = true;
    }
    fixturePlayerID = -1;
    player.login_playerID = fixturePlayerID;
    player.settingsLoaded = true;
    clearRun(player);
    player openCJ\tas::setTASRun(false);
    setAllAssists(player, false);
    player.settingValues["autorpg"] = level.assistAutoRPGOff;

    checkAssistValueWords(player);
    checkMalformedAssistCommands(player);
    checkAssistQueries(player);
    checkEveryAssistCommand(player);
    checkNoOwnAssistCommands(player);
    checkAssistCommandMarksRun(player);

    clearRun(player);
    player openCJ\tas::setTASRun(false);
    setAllAssists(player, false);
    player openCJ\assists::_applyAssists();
    player.login_playerID = undefined;
    player.settingsLoaded = false;
}

// Each case is <assist word>:<value word>:<setting>:<expected stored value>.
checkAssistValueWords(player)
{
    cases = strTok("rpg:full:autorpg:2 RPG:Assist:autorpg:1 autorpg:0:autorpg:0 " +
                   "rpg:2:autorpg:2 rpg:on:autorpg:1 rpg:off:autorpg:0 autoRPG:1:autorpg:1 " +
                   "rpg:FULL:autorpg:2 rpg:assisted:autorpg:1 rpg:0:autorpg:0 " +
                   "fps:on:autofps:1 strafe:yes:autostrafe:1 autofps:off:autofps:0 " +
                   "autostrafe:false:autostrafe:0 FPS:TRUE:autofps:1 strafe:0:autostrafe:0 " +
                   "fps:no:autofps:0 autoStrafe:1:autostrafe:1 strafe:off:autostrafe:0", " ");
    for (i = 0; i < cases.size; i++)
    {
        caseParts = strTok(cases[i], ":");
        line = "!assists " + caseParts[0] + " " + caseParts[1];
        settingName = caseParts[2];
        expected = int(caseParts[3]);
        typeCommand(player, line);
        stored = int(player.settingValues[settingName]);
        check(stored == expected && player.fixtureReplies.size == 1,
              line + " sets " + settingName + " to " + expected + " (stored " + stored +
              ", replies " + player.fixtureReplies.size + ")");
    }
    typeCommand(player, "!assists rpg full");
    check(repliesContain(player, "Auto RPG is on (full). Your runs are TAS runs."),
          "!assists rpg full says that Auto RPG is full" + replyText(player));
    typeCommand(player, "!assists rpg off");
    check(repliesContain(player, "Auto RPG is off."),
          "!assists rpg off says that Auto RPG is off" + replyText(player));
}

// Words that name no assist or no value for it, and extra words: each is answered
// with a usage and changes no assist.
checkMalformedAssistCommands(player)
{
    typeCommand(player, "!assists fps on");
    typeCommand(player, "!assists strafe off");
    typeCommand(player, "!assists rpg full");
    lines = strTok("!assists rpg 3|!assists rpg -1|!assists rpg 1.5|!assists rpg true|" +
                   "!assists rpg fulll|!assists fps 2|!assists fps assisted|" +
                   "!assists strafe full|!assists bogus on|!assists bogus|!assists on fps|" +
                   "!assists rpg:2|!assists rpgx 1|!assists fps on extra|!assists 2|" +
                   "!assists autorpgs full", "|");
    for (i = 0; i < lines.size; i++)
    {
        typeCommand(player, lines[i]);
        unchanged = player.settingValues["autofps"] && !player.settingValues["autostrafe"] &&
            player.settingValues["autorpg"] == level.assistAutoRPGFull;
        check(unchanged && repliesContain(player, "Usage: !assists"),
              lines[i] + " changes no assist and shows the usage" + replyText(player));
    }
}

// One word reports that assist, what it does and how to change it, and changes
// nothing.
checkAssistQueries(player)
{
    typeCommand(player, "!assists fps");
    check(repliesContain(player, "Auto FPS is on. The server sets your FPS") &&
          repliesContain(player, "Usage: !assists fps [on/off]") &&
          player.settingValues["autofps"],
          "!assists fps reports and describes Auto FPS on" + replyText(player));
    typeCommand(player, "!assists Strafe");
    check(repliesContain(player, "Auto strafe is off.") && !player.settingValues["autostrafe"],
          "!assists Strafe reports Auto strafe off" + replyText(player));
    typeCommand(player, "!assists autorpg");
    check(repliesContain(player, "Auto RPG is on (full).") &&
          repliesContain(player, "Usage: !assists rpg [off/assisted/full]") &&
          player.settingValues["autorpg"] == level.assistAutoRPGFull,
          "!assists autorpg reports Auto RPG full" + replyText(player));
}

checkEveryAssistCommand(player)
{
    typeCommand(player, "!assists off");
    check(!player.settingValues["autofps"] && !player.settingValues["autostrafe"] &&
          player.settingValues["autorpg"] == level.assistAutoRPGOff,
          "!assists off switches every assist off");
    typeCommand(player, "!assists on");
    check(player.settingValues["autofps"] && player.settingValues["autostrafe"] &&
          player.settingValues["autorpg"] == level.assistAutoRPGAssisted,
          "!assists on switches every assist on, Auto RPG assisted");
    typeCommand(player, "!assists off");
}

// The assists have no commands of their own: !autofps and the others are
// unknown commands that change nothing, and the browser lists only !assists.
checkNoOwnAssistCommands(player)
{
    typeCommand(player, "!assists off");
    oldLines = strTok("!autofps on|!autostrafe|!autostrafe on|!autorpg 2|!autorpg full", "|");
    for (i = 0; i < oldLines.size; i++)
    {
        typeCommand(player, oldLines[i]);
        everyAssistOff = !player.settingValues["autofps"] && !player.settingValues["autostrafe"] &&
            player.settingValues["autorpg"] == level.assistAutoRPGOff;
        check(everyAssistOff && repliesContain(player, "Command not found"),
              oldLines[i] + " is not a command and changes nothing" + replyText(player));
    }

    listed = openCJ\commands_base::availableCommands(0, "");
    listedNames = [];
    for (i = 0; i < listed.size; i++)
    {
        listedNames[listedNames.size] = listed[i].name;
    }
    check(isInArray("assists", listedNames), "the command browser lists !assists");
    check(!isInArray("autofps", listedNames) && !isInArray("autostrafe", listedNames) &&
          !isInArray("autorpg", listedNames),
          "the command browser leaves out the old assist commands");
    check(openCJ\commands_base::availableCommands(0, "autorpg").size == 0,
          "searching the browser for autorpg finds nothing");
}

// Switching an assist on with the command marks the current run TAS like the
// menu does (R14: an assisted run never counts as a normal run), and switching
// the last one off keeps the mark and says so.
checkAssistCommandMarksRun(player)
{
    setStartedRun(player);
    player openCJ\tas::setTASRun(false);
    typeCommand(player, "!assists strafe on");
    check(player openCJ\tas::isTASRun() && repliesContain(player, "Your runs are TAS runs."),
          "!assists strafe on marks the current run TAS" + replyText(player));
    typeCommand(player, "!assists strafe off");
    check(player openCJ\tas::isTASRun() && repliesContain(player, "Your current run stays TAS"),
          "!assists strafe off keeps the run's mark and says so" + replyText(player));
    player openCJ\tas::setTASRun(false);
    clearRun(player);
}

// Hands a typed chat line to the command dispatcher as the chat callback does
// and collects the private replies.
typeCommand(player, line)
{
    player.fixtureReplies = [];
    player openCJ\commands_base::onPlayerCommand(strTok("say " + line, " "));
}

repliesContain(player, text)
{
    for (i = 0; i < player.fixtureReplies.size; i++)
    {
        if (isSubStr(player.fixtureReplies[i], text))
        {
            return true;
        }
    }
    return false;
}

// The replies, for failure messages.
replyText(player)
{
    text = " (replies:";
    for (i = 0; i < player.fixtureReplies.size; i++)
    {
        text += " \"" + player.fixtureReplies[i] + "\"";
    }
    return text + ")";
}

// gsc_fixture.py routes the private replies of assists.gsc and commands_base.gsc
// here.
recordCommandMessage(message, isError)
{
    if (!isDefined(self.fixtureReplies))
    {
        self.fixtureReplies = [];
    }
    self.fixtureReplies[self.fixtureReplies.size] = message;
}

// A marked, started run with autostrafe on, as client turning needs it.
startAssistedRun(player)
{
    player.settingsLoaded = true;
    setStartedRun(player);
    player.settingValues["autostrafe"] = true;
    player openCJ\tas::setTASRun(true);
    player openCJ\assists::_applyAssists();
}

endAssistedRun(player)
{
    player.settingValues["autostrafe"] = false;
    player openCJ\assists::_applyAssists();
    player openCJ\tas::setTASRun(false);
    clearRun(player);
    player.settingsLoaded = false;
}

// Client turning asks the client to turn during an assisted jump. A test client
// never runs the commands, so it never reports turning: it gets a few start
// requests and then keeps the server-turned view.
checkClientTurnRequests(player)
{
    player openCJ\assists::onPlayerConnect();
    startAssistedRun(player);
    player setOrigin((0, 0, 2000));
    wait 0.1;
    check(!player isOnGround(), "the test client is in the air");
    player openCJ\assists::_syncClientTurn();
    check(player.assistClientTurnPrepared, "the first check prepares the client's commands");
    // The test client holds no keys: a jump without W+A or W+D keeps the mouse free.
    player.assistClientTurnRequestTime = -1000000;
    player openCJ\assists::_syncClientTurn();
    check(player.assistClientTurnUnansweredStarts == 0,
          "a jump without W+A or W+D does not lock the mouse");
    // As once W+A or W+D was held in this jump.
    player.assistClientTurnThisJump = true;
    maxUnansweredStarts = 5;
    for (i = 0; i < maxUnansweredStarts + 3; i++)
    {
        // Skip the wait between retries.
        player.assistClientTurnRequestTime = -1000000;
        player openCJ\assists::_syncClientTurn();
    }
    check(player.assistClientTurnUnansweredStarts == maxUnansweredStarts,
          "a client that never answers gets five start requests");
    check(!player.assistClientTurnNative, "without an answer the server keeps turning the view");
    endAssistedRun(player);
}

// Client turning's commands open the client command menu, and opening a script
// menu closes a chat line the player is typing (it closed on every landing).
// While the test client reports an open chat, client turning must send nothing;
// it catches up once the chat is closed.
checkClientTurnWaitsForChat(player)
{
    player openCJ\assists::onPlayerConnect();
    // As if W+A or W+D were held in these jumps; the test client holds no keys.
    player.assistClientTurnThisJump = true;
    player.fixtureClientTurnCommands = 0;
    startAssistedRun(player);
    player setTestClientChatOpen(true);
    player setOrigin((0, 0, 2000));
    check(waitForChatState(player, true), "the server sees the test client's open chat");
    check(!player isOnGround(), "the test client is in the air for the chat checks");

    player openCJ\assists::_syncClientTurn();
    check(!player.assistClientTurnPrepared && player.fixtureClientTurnCommands == 0,
          "nothing is prepared while the chat is open" + clientTurnState(player));

    player setTestClientChatOpen(false);
    check(waitForChatState(player, false), "the server sees the chat closed again");
    player openCJ\assists::_syncClientTurn();
    check(player.assistClientTurnPrepared && player.fixtureClientTurnCommands == 1,
          "with the chat closed the client's commands are prepared" + clientTurnState(player));

    player setTestClientChatOpen(true);
    player setOrigin((0, 0, 2000));
    check(waitForChatState(player, true), "the server sees the chat open again");
    check(!player isOnGround(), "the test client is in the air with the chat open");
    for (i = 0; i < 3; i++)
    {
        // Skip the wait between retries.
        player.assistClientTurnRequestTime = -1000000;
        player openCJ\assists::_syncClientTurn();
    }
    check(player.fixtureClientTurnCommands == 1 && player.assistClientTurnUnansweredStarts == 0,
          "no start request is sent in the air while the chat is open" + clientTurnState(player));

    // A landing: the turn must stop at once even while the player types.
    player.assistClientTurnNative = true;
    endAssistedRun(player);
    player openCJ\assists::_syncClientTurn();
    check(!player.assistClientTurnNative && player.fixtureClientTurnCommands == 1,
          "a stop while the chat is open ends the turn without the command menu" +
          clientTurnState(player));

    startAssistedRun(player);
    player setTestClientChatOpen(false);
    player setOrigin((0, 0, 2000));
    player.assistClientTurnThisJump = true;
    check(waitForChatState(player, false), "the server sees the chat closed for the start");
    check(!player isOnGround(), "the test client is in the air for the start");
    player.assistClientTurnRequestTime = -1000000;
    player openCJ\assists::_syncClientTurn();
    check(player.fixtureClientTurnCommands == 2 && player.assistClientTurnUnansweredStarts == 1,
          "once the chat is closed the start request is sent" + clientTurnState(player));

    endAssistedRun(player);
}

// The values the chat checks look at, for their failure messages.
clientTurnState(player)
{
    return " (prepared " + player.assistClientTurnPrepared +
        ", commands " + player.fixtureClientTurnCommands +
        ", unanswered starts " + player.assistClientTurnUnansweredStarts +
        ", native turn " + player.assistClientTurnNative + ")";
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

// gsc_fixture.py routes assists.gsc's execClientCmd calls here: count them and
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

// The assists never change physics: with every assist on, in a TAS run, the RPG
// still pushes the stock 64 units/s. A test client standing on the ground fires
// the real RPG; its velocity on the firing frame is compared with the push. Test
// clients keep a level view, so this measures the horizontal push.
checkStockRPGPush()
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
    player openCJ\assists::onPlayerConnect();
    player.settingsLoaded = true;
    player.settingValues = [];
    player.settingValues[level.tasAutoSettingName] = false;
    setAllAssists(player, true);
    // Auto RPG aims the shot, and with it the stock push; measured below.
    player.settingValues["autorpg"] = 0;
    setStartedRun(player);
    player openCJ\tas::setTASRun(true);
    player openCJ\assists::_applyAssists();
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

    // Speeds are whole units/s after the engine's velocity rounding; allow for
    // float printing, not for a different push.
    toleranceUnitsPerSecond = 0.5;
    stockPushUnitsPerSecond = 64;
    pushed = player measureRPGPush(groundOrigin);
    check(abs(pushed - stockPushUnitsPerSecond) < toleranceUnitsPerSecond,
          "with every assist on the RPG pushes the stock 64 units/s (measured " + pushed + ")");

    // Auto RPG assisted fires along its own aim (pitch 85, along the view's yaw):
    // the stock push along that aim leaves 64 * cos(85) units/s across.
    player.settingValues["autorpg"] = 1;
    player openCJ\assists::_applyAssists();
    aimedAcross = stockPushUnitsPerSecond * cos(player getRPGAimPitch());
    pushed = player measureRPGPush(groundOrigin);
    check(abs(pushed - aimedAcross) < toleranceUnitsPerSecond,
          "Auto RPG aims the stock push: " + aimedAcross + " units/s across (measured " + pushed + ")");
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
    level.assistsChecks++;
    if (passed)
    {
        printf("ASSISTS TAS PASS: " + label + "\n");
        return;
    }
    level.assistsFailures++;
    printf("ASSISTS TAS FAIL: " + label + "\n");
}
