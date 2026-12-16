// Exercise the admin unlock with real engine clients: locked permissions, entering
// a code through the code window (the only way), lockouts, keeping an unlock
// across a map change and a reconnect, !admin lock, issuing codes and keeping codes
// out of chat. The database,
// the CoD4x player ID and the address are replaced in this fixture's script copy
// only (see gsc_fixture.py); the SQL functions are covered by admin-codes-sql.py.
main()
{
    level.adminChecks = 0;
    level.adminFailures = 0;
    level.recordedLines = [];
    level.engineCommands = 0;
    level.issueQueries = [];
    level.unlockQueries = 0;
    level.revokeQueries = [];
    level.fakeInstallationID = "installation-a";
    level.fakeAddress = "203.0.113.5";
    resetFakeCode();
    openCJ\mySQL::_initConstants();
    openCJ\AFK::onInit();
    openCJ\commands_base::onInit();
    openCJ\adminUnlock::onInit();
    wait 1;

    verifyHashAndFormat();
    admin = addTestClient();
    moderator = addTestClient();
    wait 0.2;
    check(isDefined(admin) && isDefined(moderator), "two isolated test clients connected");
    spawnpoints = getEntArray("mp_dm_spawn", "classname");
    check(spawnpoints.size > 0, "map provides a spawn for the test clients");
    if (!isDefined(admin) || !isDefined(moderator) || spawnpoints.size == 0)
    {
        finish();
        return;
    }
    spawnHeightUnits = 32;
    admin prepareClient(1, spawnpoints[0].origin + (0, 0, spawnHeightUnits));
    moderator prepareClient(2, spawnpoints[0].origin + (64, 0, spawnHeightUnits));
    setCvar("opencj_admin_unlock_" + admin getEntityNumber(), "");

    verifyLockedAdmin(admin, moderator);
    verifyWrongCodesAndLockout(admin);
    verifyCodeWindow(admin);
    verifyMapChange(admin);
    verifyDisconnectAndNoConsoleForm(admin);
    verifyReconnect(admin);
    verifyOwnLock(admin);
    verifyCodesStayOutOfChat(admin, moderator);
    verifyIssuing(admin, moderator);
    verifyGrantedPermissions(moderator);
    verifyRevoking(admin, moderator);
    verifyDevelopmentUnlock(admin);
    finish();
}

// No real identity or database is used. Development access never becomes a
// remembered code unlock, and exact matching binds both account and installation.
verifyDevelopmentUnlock(admin)
{
    kickFlag = openCJ\permissions::permissionNamed("kick").flag;
    admin openCJ\adminUnlock::onPlayerDisconnect();
    // Leaving after the earlier code unlock remembers it; these checks need a new
    // connection without one.
    openCJ\adminUnlock::forgetReconnectUnlock(admin.login_playerID);
    level.fakeInstallationID = "installation-a";
    setCvar("opencj_dev_admins", "1:installation-a");
    setCvar("opencj_environment", "");
    admin openCJ\adminUnlock::onAccountPermissionsLoaded(kickFlag);
    check(admin.permissions == 0, "allowlist alone cannot unlock an ordinary server");
    setCvar("opencj_environment", "production");
    admin openCJ\adminUnlock::onAccountPermissionsLoaded(kickFlag);
    check(admin.permissions == 0, "production rejects the development allowlist");
    setCvar("opencj_environment", "development");
    setCvar("opencj_dev_admins", "");
    admin openCJ\adminUnlock::onAccountPermissionsLoaded(kickFlag);
    check(admin.permissions == 0, "development alone grants no access");
    setCvar("opencj_dev_admins", "11:installation-a 1:installation-ab 2:installation-a");
    admin openCJ\adminUnlock::onAccountPermissionsLoaded(kickFlag);
    check(admin.permissions == 0, "account and installation prefixes cannot match");
    setCvar("opencj_dev_admins", "2:installation-b 1:installation-a");
    queriesBefore = level.unlockQueries;
    admin openCJ\adminUnlock::onAccountPermissionsLoaded(kickFlag);
    check(admin.permissions == kickFlag && admin openCJ\adminUnlock::isUnlocked(),
          "approved development pair unlocks exactly the stored mask");
    check(!admin openCJ\permissions::isUberAdmin(), "development access never grants uber");
    check(level.unlockQueries == queriesBefore, "development unlock does not submit an admin code");
    check(getCvar("opencj_admin_unlock_" + admin getEntityNumber()) == "",
          "development access is not remembered as a code unlock");
    admin openCJ\adminUnlock::onPlayerDisconnect();
    check(getCvar(reconnectDvar(admin)) == "",
          "development access is not remembered for a reconnect");
    admin openCJ\adminUnlock::onAccountPermissionsLoaded(kickFlag);
    check(admin.permissions == kickFlag, "a map reload rechecks the approved development pair");
    setCvar("opencj_environment", "production");
    admin openCJ\adminUnlock::onAccountPermissionsLoaded(kickFlag);
    check(admin.permissions == 0, "development access cannot survive into production");
    setCvar("opencj_environment", "development");
    level.fakeInstallationID = "installation-b";
    admin openCJ\adminUnlock::onAccountPermissionsLoaded(kickFlag);
    check(admin.permissions == 0, "a copied account token on another installation stays locked");
    level.fakeInstallationID = "installation-a";
    admin openCJ\adminUnlock::onAccountPermissionsLoaded(0);
    check(admin.permissions == 0 && !admin openCJ\adminUnlock::isUnlocked(),
          "allowlisting an account without permissions grants nothing");
    admin openCJ\adminUnlock::onAccountPermissionsLoaded(kickFlag);
    admin openCJ\adminUnlock::onPermissionsChanged(0);
    check(admin.permissions == 0, "revoking held permissions takes effect immediately on development");
    admin openCJ\adminUnlock::onAccountPermissionsLoaded(kickFlag);
    admin openCJ\adminUnlock::_lockAgain();
    check(admin.permissions == 0 && !admin openCJ\adminUnlock::isUnlocked(),
          "code revocation still locks the current development connection");
    setCvar("opencj_dev_admins", "");
    admin openCJ\adminUnlock::onAccountPermissionsLoaded(kickFlag);
    check(admin.permissions == 0, "removing the pair prevents the next development unlock");
    setCvar("opencj_environment", "");
    admin openCJ\adminUnlock::onPlayerDisconnect();
}

// The game and the database must hash a code the same way. The expected value is
// SHA-256 of "00112233445566778899aabbccddeeff:7abcdefg", computed outside the game.
verifyHashAndFormat()
{
    check(openCJ\adminUnlock::codeHash("00112233445566778899aabbccddeeff", "7abcdefg") ==
              "ff7d36e193442d12ab8ea7bc23b1b9f8f07440e176ad0672687a0db0f12cadd3",
          "the game's code hash matches the reference value");
    check(openCJ\adminUnlock::isCodeFormat("7abcdefg"), "an issued code is recognised");
    check(!openCJ\adminUnlock::isCodeFormat("abcdefg7"), "a code must start with a digit");
    check(!openCJ\adminUnlock::isCodeFormat("7abcdef"), "a shorter text is not a code");
    check(!openCJ\adminUnlock::isCodeFormat("7abcdefo"),
          "easily confused characters are never part of a code");
    check(!openCJ\adminUnlock::isCodeFormat("save"), "an ordinary command is not a code");
}

// An uber-admin who has not entered a code has no powers, but keeps an
// uber-admin's protection against other moderators.
verifyLockedAdmin(admin, moderator)
{
    uberFlag = openCJ\permissions::permissionNamed("uber").flag;
    kickFlag = openCJ\permissions::permissionNamed("kick").flag;
    admin openCJ\adminUnlock::onAccountPermissionsLoaded(uberFlag);
    check(admin.permissions == 0 && admin openCJ\adminUnlock::isLocked(),
          "permissions loaded at login stay locked");
    check(!admin openCJ\permissions::isUberAdmin(), "a locked uber-admin has no uber powers");

    setupArguments = [];
    setupArguments[0] = "setup";
    setupArguments[1] = moderator.name;
    admin openCJ\adminUnlock::onAdminCommand(setupArguments);
    wait 0.1;
    check(level.issueQueries.size == 0, "a locked uber-admin cannot issue codes");

    moderator.permissions = kickFlag;
    target = spawnStruct();
    target.player = admin;
    target.playerID = admin.login_playerID;
    check(!moderator openCJ\moderation::canModerate(target),
          "a locked uber-admin still cannot be moderated by a moderator");
    moderator.permissions = 0;
}

// Three wrong codes start a lockout, during which even the right code is refused.
verifyWrongCodesAndLockout(admin)
{
    level.engineCommands = 0;
    admin enterCode("7zzzzzzz");
    wait 0.1;
    check(admin openCJ\adminUnlock::isLocked() && level.fakeCode.failedAttempts == 1,
          "a wrong code is counted and unlocks nothing");
    check(level.engineCommands == 1 && level.recordedLines.size == 0,
          "of an entered code only the announcement reaches the engine, and nothing reaches chat");

    admin enterCode("7zzzzzzz");
    wait 0.1;
    admin enterCode("7zzzzzzz");
    wait 0.1;
    check(level.fakeCode.lockSeconds > 0, "the third wrong code starts a lockout");
    unlockQueriesBefore = level.unlockQueries;
    admin enterCode("7abcdefg");
    wait 0.1;
    check(admin openCJ\adminUnlock::isLocked() && level.unlockQueries == unlockQueriesBefore,
          "during a lockout the right code is not even checked");
    resetFakeCode();
}

// The code window announces the code, then sends it as a command of its own.
verifyCodeWindow(admin)
{
    uberFlag = openCJ\permissions::permissionNamed("uber").flag;
    level.engineCommands = 0;
    admin sendCommand1("7abcdefg");
    check(level.engineCommands == 1 && admin openCJ\adminUnlock::isLocked(),
          "a code-shaped command that was not announced is an ordinary command");

    // Whatever follows the announcement is the field's text, whatever it looks like.
    level.engineCommands = 0;
    unlockQueriesBefore = level.unlockQueries;
    admin enterCode("12345678");
    admin announceCode();
    admin sendCommand2("say", "7zzz");
    wait 0.1;
    check(level.engineCommands == 2 && level.recordedLines.size == 0,
          "text entered in the window is never run as a command or sent as chat");
    check(level.fakeCode.failedAttempts == 2 && level.unlockQueries == unlockQueriesBefore + 2 &&
              admin openCJ\adminUnlock::isLocked(),
          "entered text counts as a wrong attempt also when it cannot be a code");

    // An empty field sends nothing after the announcement.
    level.engineCommands = 0;
    admin announceCode();
    millisecondsPerSecond = 1000;
    marginSeconds = 0.2;
    wait openCJ\adminUnlock::codeWaitMs() / millisecondsPerSecond + marginSeconds;
    admin sendCommand1("score");
    check(level.engineCommands == 2,
          "after an empty field, a later command is an ordinary command again");
    admin announceCode();
    admin sendMenuResponse("fixture_other_response");
    admin sendCommand1("score");
    check(level.engineCommands == 5,
          "a menu response after the announcement is not taken as the field's text");

    level.engineCommands = 0;
    admin announceCode();
    admin sendCommand1("7abcdefg");
    wait 0.1;
    check(level.engineCommands == 1, "only the announcement reaches the engine, not the code");
    check(admin.permissions == uberFlag && admin openCJ\adminUnlock::isUnlocked(),
          "the right code from the code window unlocks the stored permissions");
    check(admin openCJ\permissions::isUberAdmin(), "an unlocked uber-admin has uber powers");
}

// A map change restarts the scripts; the same connection stays unlocked, but
// another installation or address in the same slot does not inherit the unlock.
verifyMapChange(admin)
{
    uberFlag = openCJ\permissions::permissionNamed("uber").flag;
    admin openCJ\adminUnlock::onAccountPermissionsLoaded(uberFlag);
    check(admin.permissions == uberFlag, "the same connection stays unlocked after a map change");

    level.fakeInstallationID = "installation-b";
    admin openCJ\adminUnlock::onAccountPermissionsLoaded(uberFlag);
    check(admin.permissions == 0 && admin openCJ\adminUnlock::isLocked(),
          "the same account from another installation in that slot is locked again");
    check(getCvar("opencj_admin_unlock_" + admin getEntityNumber()) == "",
          "the remembered unlock is discarded when the connection differs");
    level.fakeInstallationID = "installation-a";
}

// Disconnecting forgets the unlock. No console command takes a code: typed
// without its slash, such a command would be sent as chat.
verifyDisconnectAndNoConsoleForm(admin)
{
    uberFlag = openCJ\permissions::permissionNamed("uber").flag;
    level.fakeCode.exists = false;
    admin enterCode("7abcdefg");
    wait 0.1;
    check(admin openCJ\adminUnlock::isLocked(),
          "without a code for this installation nothing unlocks");
    level.fakeCode.exists = true;

    unlockQueriesBefore = level.unlockQueries;
    admin sendCommand2("admin", "7abcdefg");
    wait 0.1;
    check(admin openCJ\adminUnlock::isLocked() && level.unlockQueries == unlockQueriesBefore,
          "a code given to a console command is not accepted");

    admin enterCode("7ABCDEFG");
    wait 0.1;
    check(admin.permissions == uberFlag, "a code entered in capitals unlocks too");
    check(getCvar("opencj_admin_unlock_" + admin getEntityNumber()) != "",
          "an unlock is remembered for the connection");
    admin openCJ\adminUnlock::onPlayerDisconnect();
    check(getCvar("opencj_admin_unlock_" + admin getEntityNumber()) == "",
          "disconnecting forgets the unlock for the slot");
    check(getCvar(reconnectDvar(admin)) != "",
          "disconnecting after a code unlock remembers it for a reconnect");

    // Unlock again with the code for the checks that follow.
    openCJ\adminUnlock::forgetReconnectUnlock(admin.login_playerID);
    admin openCJ\adminUnlock::onAccountPermissionsLoaded(uberFlag);
    check(admin.permissions == 0, "without the reconnect record a new connection is locked");
    admin enterCode("7abcdefg");
    wait 0.1;
}

// A code unlock comes back after a reconnect within 12 hours, only for the same
// account, installation and address, and only once per disconnect. Expects the
// admin unlocked with a code; leaves them unlocked with a code.
verifyReconnect(admin)
{
    uberFlag = openCJ\permissions::permissionNamed("uber").flag;
    slotDvar = "opencj_admin_unlock_" + admin getEntityNumber();

    admin openCJ\adminUnlock::onPlayerDisconnect();
    admin loginAgain(uberFlag);
    check(admin.permissions == uberFlag && admin openCJ\adminUnlock::isUnlocked(),
          "the same account, installation and address reconnecting is unlocked");
    check(getCvar(reconnectDvar(admin)) == "", "the reconnect record is used only once");
    admin loginAgain(uberFlag);
    check(admin.permissions == uberFlag, "an unlock after a reconnect survives a map change");

    admin openCJ\adminUnlock::onPlayerDisconnect();
    level.fakeAddress = "198.51.100.7";
    admin loginAgain(uberFlag);
    check(admin.permissions == 0 && admin openCJ\adminUnlock::isLocked(),
          "a reconnect from another address is locked");
    check(getCvar(reconnectDvar(admin)) == "",
          "a reconnect that does not match discards the record");
    level.fakeAddress = "203.0.113.5";
    admin loginAgain(uberFlag);
    check(admin.permissions == 0, "the original address cannot use the discarded record");

    admin unlockWithCode();
    admin openCJ\adminUnlock::onPlayerDisconnect();
    level.fakeInstallationID = "installation-b";
    admin loginAgain(uberFlag);
    check(admin.permissions == 0, "a reconnect from another installation is locked");
    level.fakeInstallationID = "installation-a";

    // Records written as onPlayerDisconnect would have, at chosen ages.
    allowedSeconds = openCJ\adminUnlock::reconnectUnlockSeconds();
    secondsPerMinute = 60;
    admin writeReconnectRecord(getRealTime() - allowedSeconds - secondsPerMinute);
    admin loginAgain(uberFlag);
    check(admin.permissions == 0, "a reconnect more than 12 hours after disconnecting is locked");
    admin writeReconnectRecord(getRealTime() + secondsPerMinute);
    admin loginAgain(uberFlag);
    check(admin.permissions == 0, "a record from the future is not trusted");
    admin writeReconnectRecord(getRealTime() - allowedSeconds + secondsPerMinute);
    admin loginAgain(uberFlag);
    check(admin.permissions == uberFlag, "a reconnect just under 12 hours later is unlocked");
    check(getCvar(slotDvar) != "", "the reconnect unlock is remembered for map changes");

    // Codes revoked on another server sharing the database, or a running lockout.
    admin openCJ\adminUnlock::onPlayerDisconnect();
    level.fakeCode.exists = false;
    admin loginAgain(uberFlag);
    check(admin.permissions == 0,
          "a reconnect stays locked when the account has no code for the installation");
    level.fakeCode.exists = true;
    admin writeReconnectRecord(getRealTime());
    level.fakeCode.lockSeconds = 120;
    admin loginAgain(uberFlag);
    check(admin.permissions == 0, "a reconnect stays locked during a code lockout");
    resetFakeCode();

    // Permissions that were all taken away must not come back from an old record.
    admin openCJ\adminUnlock::onPlayerDisconnect();
    admin loginAgain(0);
    admin loginAgain(uberFlag);
    check(admin.permissions == 0, "a login without permissions discards the record");
    admin unlockWithCode();
}

// !admin lock locks the caller now and for the next reconnect; the code still works.
verifyOwnLock(admin)
{
    uberFlag = openCJ\permissions::permissionNamed("uber").flag;
    lockArguments = [];
    lockArguments[0] = "lock";
    admin writeReconnectRecord(getRealTime());
    admin openCJ\adminUnlock::onAdminCommand(lockArguments);
    check(admin.permissions == 0 && admin openCJ\adminUnlock::isLocked(),
          "!admin lock locks the player's permissions at once");
    check(getCvar("opencj_admin_unlock_" + admin getEntityNumber()) == "" &&
              getCvar(reconnectDvar(admin)) == "",
          "!admin lock forgets the unlock for map changes and reconnects");
    admin openCJ\adminUnlock::onPlayerDisconnect();
    admin loginAgain(uberFlag);
    check(admin.permissions == 0, "after !admin lock a reconnect needs the code");
    admin unlockWithCode();
    check(admin.permissions == uberFlag, "the code unlocks again after !admin lock");
}

// A code typed into chat by mistake is never shown to anyone.
verifyCodesStayOutOfChat(admin, moderator)
{
    unlockQueriesBefore = level.unlockQueries;
    level.recordedLines = [];
    admin sendCommand2("say", "7abcdefg");
    admin sendCommand3("say", "admn", "7abcdefg");
    admin sendCommand2("say", "!admn 7ABCDEFG");
    admin sendCommand2("say", "code:7abcdefg.");
    check(level.recordedLines.size == 0,
          "a line with a code-shaped word from an account with permissions is not sent");

    admin sendCommand3("say", "!admin", "7abcdefg");
    wait 0.1;
    check(level.recordedLines.size == 0 && level.unlockQueries == unlockQueriesBefore,
          "a code given to the chat command is neither shown nor accepted");

    admin sendCommand2("say", "hello everyone");
    check(level.recordedLines.size > 0, "ordinary chat from an admin is still sent");

    level.recordedLines = [];
    moderator sendCommand2("say", "7abcdefg");
    check(level.recordedLines.size > 0,
          "a player without permissions can say a code-shaped word");
}

// An unlocked uber-admin issues a code; the database decides and generates it.
verifyIssuing(admin, moderator)
{
    setupArguments = [];
    setupArguments[0] = "setup";
    setupArguments[1] = "" + moderator.login_playerID;
    admin openCJ\adminUnlock::onAdminCommand(setupArguments);
    wait 0.1;
    check(level.issueQueries.size == 1 &&
              isSubStr(level.issueQueries[0], "issueAdminCodeByAdmin(1, 2)"),
          "an unlocked uber-admin asks the database for a code for the player");

    setupArguments[1] = "999";
    admin openCJ\adminUnlock::onAdminCommand(setupArguments);
    wait 0.1;
    check(level.issueQueries.size == 1, "a code is only issued for a player who is online");
}

// Permissions granted in game stay locked until the player enters a code.
verifyGrantedPermissions(moderator)
{
    kickFlag = openCJ\permissions::permissionNamed("kick").flag;
    moderator openCJ\adminUnlock::onAccountPermissionsLoaded(0);
    check(moderator.permissions == 0 && !moderator openCJ\adminUnlock::isLocked(),
          "an account without permissions is not locked");
    moderator openCJ\adminUnlock::onPermissionsChanged(kickFlag);
    check(moderator.permissions == 0 && moderator openCJ\adminUnlock::isLocked() &&
              moderator openCJ\adminUnlock::storedPermissions() == kickFlag,
          "newly granted permissions are held but locked");
    moderator openCJ\adminUnlock::onPermissionsChanged(0);
    check(moderator.permissions == 0 && !moderator openCJ\adminUnlock::isLocked(),
          "revoking everything leaves nothing to unlock");
}

// Revoking a player's codes locks them again at once; nobody revokes their own.
verifyRevoking(admin, moderator)
{
    kickFlag = openCJ\permissions::permissionNamed("kick").flag;
    moderatorDvar = "opencj_admin_unlock_" + moderator getEntityNumber();
    moderator openCJ\adminUnlock::onAccountPermissionsLoaded(kickFlag);
    moderator enterCode("7abcdefg");
    wait 0.1;
    check(moderator.permissions == kickFlag && getCvar(moderatorDvar) != "",
          "the moderator unlocked their permissions");

    revokeArguments = [];
    revokeArguments[0] = "revoke";
    revokeArguments[1] = "" + admin.login_playerID;
    admin openCJ\adminUnlock::onAdminCommand(revokeArguments);
    wait 0.1;
    check(level.revokeQueries.size == 0, "an uber-admin cannot revoke their own codes");

    revokeArguments[1] = "" + moderator.login_playerID;
    moderator openCJ\adminUnlock::onAdminCommand(revokeArguments);
    wait 0.1;
    check(level.revokeQueries.size == 0, "a moderator cannot revoke codes");

    // As if the moderator also had a recent unlock from an earlier connection.
    moderator writeReconnectRecord(getRealTime());
    admin openCJ\adminUnlock::onAdminCommand(revokeArguments);
    wait 0.1;
    check(level.revokeQueries.size == 1 &&
              isSubStr(level.revokeQueries[0], "revokeAdminCodesByAdmin(1, 2)"),
          "an unlocked uber-admin asks the database to revoke the player's codes");
    check(moderator.permissions == 0 && moderator openCJ\adminUnlock::isLocked() &&
              getCvar(moderatorDvar) == "",
          "the online player is locked again at once and the unlock is forgotten");
    check(getCvar(reconnectDvar(moderator)) == "",
          "revoking codes also forgets the unlock for a reconnect");
    check(moderator openCJ\adminUnlock::storedPermissions() == kickFlag,
          "revoking codes leaves the stored permissions untouched");
}

// Send a command as the engine callback would: the name, then its arguments.
sendCommand1(name)
{
    commandArguments = [];
    commandArguments[0] = name;
    self openCJ\events\playerCommand::main(commandArguments);
}

sendCommand2(name, firstArgument)
{
    commandArguments = [];
    commandArguments[0] = name;
    commandArguments[1] = firstArgument;
    self openCJ\events\playerCommand::main(commandArguments);
}

sendCommand3(name, firstArgument, secondArgument)
{
    commandArguments = [];
    commandArguments[0] = name;
    commandArguments[1] = firstArgument;
    commandArguments[2] = secondArgument;
    self openCJ\events\playerCommand::main(commandArguments);
}

// The menu response opencj_admin.menu sends before the code: mr <server> <menu> <response>.
announceCode()
{
    self sendMenuResponse("admin_code_follows");
}

sendMenuResponse(response)
{
    commandArguments = [];
    commandArguments[0] = "mr";
    commandArguments[1] = "0";
    commandArguments[2] = "0";
    commandArguments[3] = response;
    self openCJ\events\playerCommand::main(commandArguments);
}

// What the code window does on Unlock: the announcement, then the field's text.
enterCode(fieldText)
{
    self announceCode();
    self sendCommand1(fieldText);
}

// A new login of the same client, as after a reconnect or a map change. The fake
// database answers at once; the wait covers the reconnect check's thread anyway.
loginAgain(storedMask)
{
    self openCJ\adminUnlock::onAccountPermissionsLoaded(storedMask);
    wait 0.1;
}

unlockWithCode()
{
    self enterCode("7abcdefg");
    wait 0.1;
}

reconnectDvar(player)
{
    return "opencj_admin_reconnect_" + player.login_playerID;
}

// The record a disconnect leaves for this player's current fake installation and
// address: "<disconnect time> <account>:<installation>:<address>".
writeReconnectRecord(disconnectSeconds)
{
    identity = self.login_playerID + ":" + level.fakeInstallationID + ":" + level.fakeAddress;
    setCvar(reconnectDvar(self), disconnectSeconds + " " + identity);
}

prepareClient(playerID, spawnOrigin)
{
    self.sessionTeam = "allies";
    self.sessionState = "playing";
    self.pers["team"] = "allies";
    self spawn(spawnOrigin, (0, 0, 0));
    self freezeControls(true);
    self.login_playerID = playerID;
    self.permissions = 0;
    self.settingsLoaded = true;
    self.ignoreList = [];
    self.muted = false;
    // Already active, so chat only refreshes the idle timer.
    self.isAFK = false;
}

// The stand-in for the adminCodes row: the right code is "7abcdefg".
resetFakeCode()
{
    level.fakeCode = spawnStruct();
    level.fakeCode.exists = true;
    level.fakeCode.salt = "00112233445566778899aabbccddeeff";
    level.fakeCode.hash = "ff7d36e193442d12ab8ea7bc23b1b9f8f07440e176ad0672687a0db0f12cadd3";
    level.fakeCode.failedAttempts = 0;
    level.fakeCode.lockSeconds = 0;
}

// Observation hooks installed by gsc_fixture.py in this fixture's script copies.

codeStateRead(query)
{
    rows = [];
    if (!level.fakeCode.exists)
    {
        return rows;
    }
    rows[0] = [];
    rows[0][0] = level.fakeCode.salt;
    rows[0][1] = "" + level.fakeCode.lockSeconds;
    return rows;
}

// Answers issueAdminCodeByAdmin, revokeAdminCodesByAdmin (migration 041) and
// tryAdminUnlock (migration 033) as those functions would.
adminWrite(query, key)
{
    rows = [];
    rows[0] = [];
    if (isSubStr(query, "issueAdminCode"))
    {
        level.issueQueries[level.issueQueries.size] = query;
        rows[0][0] = "7abcdefg";
        return rows;
    }
    if (isSubStr(query, "revokeAdminCodes"))
    {
        level.revokeQueries[level.revokeQueries.size] = query;
        rows[0][0] = "1";
        return rows;
    }
    level.unlockQueries++;
    if (isSubStr(query, "'" + level.fakeCode.hash + "'"))
    {
        level.fakeCode.failedAttempts = 0;
        rows[0][0] = "1";
        return rows;
    }
    level.fakeCode.failedAttempts++;
    if (level.fakeCode.failedAttempts % 3 == 0)
    {
        level.fakeCode.lockSeconds = 120;
    }
    rows[0][0] = "0";
    return rows;
}

installationID()
{
    return level.fakeInstallationID;
}

address()
{
    return level.fakeAddress;
}

recordEngineCommand()
{
    level.engineCommands++;
}

recordChatLine(text)
{
    level.recordedLines[level.recordedLines.size] = text;
}

recordChatWrite(query)
{
}

recordBackground(query, key)
{
}

relayQuery(query)
{
    rows = [];
    return rows;
}

muteWrite(query, key)
{
    rows = [];
    return rows;
}

escapeText(text)
{
    return text;
}

check(condition, message)
{
    level.adminChecks++;
    if (!condition)
    {
        level.adminFailures++;
    }
    printf("ADMIN UNLOCK CHECK " + int(condition) + ": " + message + "\n");
}

finish()
{
    printf("ADMIN UNLOCK COMPLETE failures=" + level.adminFailures + " checks=" +
           level.adminChecks + "\n");
}
