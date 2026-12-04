// Exercise permission masks, moderation input parsing and target rules without SQL.
// The database rules themselves are covered by permissions-sql.py.
main()
{
    level.permissionChecks = 0;
    level.permissionFailures = 0;
    openCJ\mySQL::_initConstants();
    openCJ\commands_base::onInit();
    openCJ\commands::onInit();
    wait 1;

    verifyCatalogue();
    verifyMasks();
    verifyDurations();
    verifyRegistrations();

    player = addTestClient();
    otherPlayer = addTestClient();
    wait 0.2;
    check(isDefined(player) && isDefined(otherPlayer), "two isolated test clients connected");
    spawnpoints = getEntArray("mp_dm_spawn", "classname");
    check(spawnpoints.size > 0, "map provides a spawn for the test clients");
    if (isDefined(player) && isDefined(otherPlayer) && spawnpoints.size > 0)
    {
        spawnHeightUnits = 32;
        player prepareClient(1, spawnpoints[0].origin + (0, 0, spawnHeightUnits));
        otherPlayer prepareClient(2, spawnpoints[0].origin + (64, 0, spawnHeightUnits));
        player verifyReasons();
        player verifyTargets(otherPlayer);
        player verifyWorkshop(otherPlayer);
    }
    printf("PERMISSIONS COMPLETE failures=" + level.permissionFailures + " checks=" +
           level.permissionChecks + "\n");
}

verifyCatalogue()
{
    mute = openCJ\permissions::permissionNamed("MUTE");
    check(isDefined(mute) && mute.name == "mute" && mute.flag == 8,
          "permission names ignore case and bit 3 has value 8");
    check(openCJ\permissions::permissionNamed("uber").flag == 1, "uber is bit 0");
    check(!isDefined(openCJ\permissions::permissionNamed("namerules")),
          "name rules have no permission of their own");

    moderation = openCJ\permissions::grantableNamed("Moderation");
    expectedModerationMask = 8 + 16 + 128 + 256; // mute, names, kick and tempban.
    check(isDefined(moderation) && moderation.isGroup && moderation.name == "mod" &&
              moderation.mask == expectedModerationMask && moderation.memberNames.size == 4,
          "the moderation alias resolves to the mod group and its four members");
    kick = openCJ\permissions::grantableNamed("kick");
    check(isDefined(kick) && !kick.isGroup && kick.mask == 128 && kick.memberNames[0] == "kick",
          "a single permission resolves as a one-member grant");
    check(!isDefined(openCJ\permissions::grantableNamed("admins")),
          "unknown groups resolve to nothing");
    cpeditFlag = openCJ\permissions::permissionNamed("cpedit").flag;
    check(openCJ\permissions::describeMask(expectedModerationMask) == "mod",
          "a fully held group is shown by name");
    check(openCJ\permissions::describeMask(expectedModerationMask + cpeditFlag) == "mod, cpedit",
          "permissions outside the group are listed after it");
    check(openCJ\permissions::describeMask(8 + 128) == "mute, kick",
          "a partly held group lists its members");
}

verifyMasks()
{
    muteFlag = openCJ\permissions::permissionNamed("mute").flag;
    kickFlag = openCJ\permissions::permissionNamed("kick").flag;
    uberFlag = openCJ\permissions::permissionNamed("uber").flag;
    check(!openCJ\permissions::maskHasPermission(0, "mute"), "an empty mask grants nothing");
    check(!openCJ\permissions::maskHasPermission(undefined, "mute"),
          "a player without loaded permissions has none");
    check(openCJ\permissions::maskHasPermission(muteFlag, "mute"), "a held bit is granted");
    check(!openCJ\permissions::maskHasPermission(muteFlag, "kick"), "other bits stay denied");
    check(!openCJ\permissions::maskHasPermission(muteFlag, "notapermission"),
          "unknown permission names are never granted");
    check(openCJ\permissions::maskHasPermission(uberFlag, "tempban"), "uber implies every bit");
    check(openCJ\permissions::describeMask(0) == "none", "empty mask described as none");
    check(openCJ\permissions::describeMask(muteFlag + kickFlag) == "mute, kick",
          "held permissions listed in catalogue order");
    check(openCJ\permissions::describeMask(uberFlag) == "uber (all permissions)",
          "uber described as all permissions");
}

verifyDurations()
{
    check(openCJ\moderation::parseDurationSeconds("30m") == 30 * 60, "minutes parsed");
    check(openCJ\moderation::parseDurationSeconds("12h") == 12 * 60 * 60, "hours parsed");
    check(openCJ\moderation::parseDurationSeconds("7D") == 7 * 24 * 60 * 60,
          "days parsed, unit case ignored");
    invalidDurations = [];
    invalidDurations[0] = "0m";
    invalidDurations[1] = "m";
    invalidDurations[2] = "10x";
    invalidDurations[3] = "-5m";
    invalidDurations[4] = "1.5h";
    invalidDurations[5] = "99999d";
    invalidDurations[6] = "";
    for (i = 0; i < invalidDurations.size; i++)
    {
        check(!isDefined(openCJ\moderation::parseDurationSeconds(invalidDurations[i])),
              "malformed duration rejected: '" + invalidDurations[i] + "'");
    }
    check(openCJ\moderation::formatDuration(24 * 60 * 60 + 60 * 60 + 60) == "1d 1h 1m",
          "durations format as days, hours and minutes");
    check(openCJ\moderation::formatDuration(59) == "1m", "under a minute shows as one minute");
}

verifyRegistrations()
{
    check(level.commands["sqlstats"].requiredPermission == "uber", "!sqlstats is uber-only");
    check(level.commands["setorigin"].requiredPermission == "mapdebug",
          "!setorigin needs mapdebug");
    check(!isDefined(level.commands["ban"]), "the old placeholder !ban is gone");
}

verifyReasons()
{
    commandArguments = [];
    commandArguments[0] = "target";
    commandArguments[1] = "   ";
    check(!isDefined(self openCJ\moderation::readReason(commandArguments, 1)),
          "a blank reason is refused");
    commandArguments[1] = "^1";
    check(!isDefined(self openCJ\moderation::readReason(commandArguments, 1)),
          "a reason made only of colour codes is refused");
    commandArguments = [];
    commandArguments[0] = "target";
    check(!isDefined(self openCJ\moderation::readReason(commandArguments, 1)),
          "a missing reason is refused");
    commandArguments[1] = "bad";
    commandArguments[2] = "words";
    check(self openCJ\moderation::readReason(commandArguments, 1) == "bad words",
          "reason words are joined");
    longReason = "";
    for (i = 0; i < 16; i++)
    {
        longReason += "0123456789";
    }
    commandArguments[1] = longReason;
    check(!isDefined(self openCJ\moderation::readReason(commandArguments, 1)),
          "a reason over 150 characters is refused");
}

verifyTargets(otherPlayer)
{
    offlineTarget = self openCJ\moderation::resolveTarget("12345");
    check(isDefined(offlineTarget) && offlineTarget.playerID == 12345 &&
              !isDefined(offlineTarget.player),
          "a playerID resolves without the player being online");
    onlineTarget = self openCJ\moderation::resolveTarget("2");
    check(isDefined(onlineTarget) && isDefined(onlineTarget.player) &&
              onlineTarget.player == otherPlayer,
          "a playerID finds the online player");
    exactMatches = openCJ\moderation::matchOnlinePlayers(otherPlayer.name);
    check(exactMatches.size == 1 && exactMatches[0] == otherPlayer,
          "an exact name match wins over partial matches");

    selfTarget = self openCJ\moderation::resolveTarget("1");
    check(!self openCJ\moderation::canModerate(selfTarget), "nobody moderates themselves");
    otherPlayer.permissions = openCJ\permissions::permissionNamed("uber").flag;
    check(!self openCJ\moderation::canModerate(onlineTarget),
          "a non-uber moderator cannot act on an uber-admin");
    self.permissions = openCJ\permissions::permissionNamed("uber").flag;
    check(self openCJ\moderation::canModerate(onlineTarget),
          "an uber-admin may act on another uber-admin");
    self.permissions = 0;
    otherPlayer.permissions = 0;
    check(self openCJ\moderation::canModerate(onlineTarget),
          "ordinary players can be moderated");
}

// Exercise the real chat and console dispatch. The map callback records what
// crossed the authorization boundary without requiring the optional custom map.
verifyWorkshop(otherPlayer)
{
    self.settingsLoaded = true;
    otherPlayer.settingsLoaded = true;
    self.noclip = false;
    otherPlayer.noclip = false;
    openCJ\checkpointCreation::onInit();
    self openCJ\permissions::setPermissions(4);
    check(self openCJ\checkpointCreation::hasEditorAccess(), "ordinary maps retain cpedit access to CPC");
    openCJ\jumpBuilder::onInit("mp_killhouse");
    check(!isDefined(level.commands["builder"]) && !isDefined(level.openCJBuilderCanEdit),
          "ordinary maps have no workshop command or access callback");
    check(!self openCJ\jumpBuilder::onConsoleCommand(strTok("builder", " ")),
          "ordinary maps keep their console dispatch");

    openCJ\jumpBuilder::onInit("mp_ocj_builder");
    check(isDefined(level.openCJBuilderCanEdit) && isDefined(level.commands["builder"]),
          "the workshop registers its command and edit access check");
    level.openCJBuilderCommand = ::recordWorkshopCommand;
    level.openCJBuilderLeave = ::recordWorkshopLeave;
    level.workshopActions = 0;
    self.adminStoredPermissions = 1;
    self.adminUnlocked = false;
    self openCJ\permissions::setPermissions(0);
    self openCJ\events\playerCommand::main(strTok("builder landing 4 0 0", " "));
    check(level.workshopActions == 0, "holding a locked uber account cannot edit");
    self openCJ\events\playerCommand::main(strTok("say !builder status", " "));
    check(level.workshopActions == 1 && level.workshopVerb == "status", "a ready non-editor can request read-only seat status");
    otherPlayer.adminUnlocked = true;
    otherPlayer openCJ\permissions::setPermissions(openCJ\permissions::permissionNamed("kick").flag);
    otherPlayer openCJ\events\playerCommand::main(strTok("say !builder landing up 32", " "));
    check(level.workshopActions == 1, "an unrelated unlocked permission does not allow edits");
    self.adminUnlocked = true;
    self openCJ\permissions::setPermissions(openCJ\permissions::permissionNamed("cpedit").flag);
    self openCJ\events\playerCommand::main(strTok("builder landing 4 0 0", " "));
    check(level.workshopActions == 2 && level.workshopVerb == "builder" && level.workshopArgs[1] == "4",
          "the console uses the same unlocked cpedit action and forwards its coordinates");
    self openCJ\events\playerCommand::main(strTok("say !builder landing up 32", " "));
    check(level.workshopActions == 3 && level.workshopVerb == "builder" && level.workshopArgs[1] == "up",
          "authorized chat edits reach the same map hook with the requested direction");
    check(isDefined(self.builderEntryHintShown), "an eligible playing editor gets an entry hint on unlock");

    self.workshopReleases = 0;
    self openCJ\adminUnlock::onPermissionsChanged(0);
    check(self.workshopReleases == 1 && !self [[level.openCJBuilderCanEdit]](),
          "revoking cpedit immediately releases ownership and invalidates a delayed action");
    self openCJ\permissions::setPermissions(1);
    check(self [[level.openCJBuilderCanEdit]](), "an unlocked uber can edit without an explicit cpedit bit");
    self.login_playerID = undefined;
    check(!self [[level.openCJBuilderCanEdit]](), "an account login is required even with an effective mask");
    self.login_playerID = 1;
    self verifyWorkshopCpc(otherPlayer);
    self.sessionState = "spectator";
    check(!self [[level.openCJBuilderCanEdit]](), "spectators cannot edit geometry");
    self.sessionState = "playing";
    otherPlayer.noclip = true;
    check(!otherPlayer [[level.openCJBuilderCanRecover]](), "noclip users are left alone below the workshop");
    otherPlayer.noclip = false;
    check(otherPlayer [[level.openCJBuilderCanRecover]](), "ordinary players can recover a fall without editing");

    level.mapid_mapID = 230;
    self openCJ\playerRuns::_createRunID();
    self openCJ\playerRuns::restoreRun(12345);
    check(!isDefined(self.playerRuns_runID), "a map ID does not enable creation or restoration of workshop runs");
    self.playerRuns_runID = 12345;
    self.runInstanceNumber = 1;
    check(!self openCJ\playerRuns::hasRunID() && !self openCJ\playerRuns::onRunFinished(0),
          "even a pre-existing run identity cannot rank a workshop finish");
    self openCJ\jumpBuilder::leave();
    check(self.workshopReleases == 2, "leaving the player lifecycle calls the map cleanup hook");
    level.mapEnded = true;
    check(!self [[level.openCJBuilderCanEdit]](), "the end-map vote blocks delayed edits");
}

// Draft, network/reset commands and saved keypad commands share the CPC access checks. Direct draft/respawn hooks must stop before doing work.
verifyWorkshopCpc(otherPlayer)
{
    self.adminUnlocked = true;
    self openCJ\permissions::setPermissions(4);
    otherPlayer.adminUnlocked = true;
    otherPlayer openCJ\permissions::setPermissions(1);
    check(!self openCJ\checkpointCreation::hasEditorAccess() &&
          !otherPlayer openCJ\checkpointCreation::hasEditorAccess(),
          "workshop CPC is disabled for both an unlocked cpedit player and an uber");
    aliases = strTok("checkpoint cp cpc", " ");
    for (index = 0; index < aliases.size; index++)
    {
        command = aliases[index];
        self openCJ\events\playerCommand::main(strTok("say !" + command + " easy", " "));
        otherPlayer openCJ\events\playerCommand::main(strTok(command + " finalize", " "));
    }
    self openCJ\events\playerCommand::main(strTok("say !cpc open easy", " "));
    self openCJ\events\playerCommand::main(strTok("say !cpc reset easy", " "));
    self openCJ\events\playerCommand::main(strTok("say !cp confirm", " "));
    self openCJ\checkpointCreation::_start("inherited");
    check(!isDefined(self.cpc) && !isDefined(otherPlayer.cpc) &&
          !self openCJ\checkpointOperation::begin(),
          "aliases, raw binds, reset, finalization and internal draft start cannot open workshop CPC");

    self.cpc = spawnStruct();
    self.cpc.suspended = true;
    self openCJ\checkpointCreation::_resume();
    check(!self openCJ\checkpointCreation::isEditing() && self.cpc.suspended,
          "a stale suspended draft cannot resume or consume checkpoint editor input");
    self.cpc = undefined;
}

recordWorkshopCommand(verb, arguments)
{
    level.workshopActions++;
    level.workshopVerb = verb;
    level.workshopArgs = arguments;
}

recordWorkshopLeave(disconnecting)
{
    if (isDefined(self.workshopReleases))
    {
        self.workshopReleases++;
    }
}

// Only spawned clients appear in the player array that target lookups search.
prepareClient(playerID, spawnOrigin)
{
    self.sessionTeam = "allies";
    self.sessionState = "playing";
    self spawn(spawnOrigin, (0, 0, 0));
    self freezeControls(true);
    self.login_playerID = playerID;
    self.permissions = 0;
}

check(condition, message)
{
    level.permissionChecks++;
    if (!condition)
    {
        level.permissionFailures++;
    }
    printf("PERMISSIONS CHECK " + int(condition) + ": " + message + "\n");
}
