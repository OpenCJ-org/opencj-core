// Exercise real button inputs and linked-origin displacement in an isolated VM.
main()
{
    if(getCvarInt("opencj_isolated_demo_test") != 1)
    {
        return;
    }
    level.noclipChecks = 0;
    level.noclipFailures = 0;
    precacheItem("deserteagle_mp");
    wait 1;
    player = addTestClient();
    check(isDefined(player), "isolated client is available");
    if(!isDefined(player))
    {
        reportCompletion();
        return;
    }
    wait 0.2;
    spawnpoints = getEntArray("mp_dm_spawn", "classname");
    check(spawnpoints.size > 0, "map provides a spawnpoint");
    if(spawnpoints.size == 0)
    {
        reportCompletion();
        return;
    }
    player.sessionTeam = "allies";
    player.sessionState = "playing";
    player.pers["team"] = "allies";
    player spawn(spawnpoints[0].origin + (0, 0, 128), (0, 0, 0));
    player.health = 100;
    player botStop();
    player takeAllWeapons();
    player giveWeapon("deserteagle_mp");
    player setSpawnWeapon("deserteagle_mp");
    player botWeapon("deserteagle_mp");
    player freezeControls(false);
    player openCJ\noclip::onPlayerConnect();
    player openCJ\cheating::onPlayerConnected();
    player openCJ\noclip::enableNoclip();
    check(player.noclip && player.cheating && player.noclip_speed == 20,
          "enabling noclip keeps its base speed and marks assisted travel");
    wait 0.5;

    player checkVerticalModifiers();
    player checkForwardModifiers();
    player checkUfoAndLifecycle();
    player checkCheatingMarkWhileNoclip();
    player checkSetOrigin();
    reportCompletion();
}

// A clean load clears the cheating mark; it must not do so while noclip still flies.
checkCheatingMarkWhileNoclip()
{
    self openCJ\noclip::enableNoclip();
    self openCJ\cheating::setCheating(false);
    check(self.cheating, "clearing the cheating mark is refused while noclip is on");
    self openCJ\noclip::disableNoclip();
    self openCJ\cheating::setCheating(false);
    check(!self.cheating, "the mark clears once noclip is off");
}

// Noclip keeps the player linked to an anchor, which would undo a bare origin change.
checkSetOrigin()
{
    self openCJ\noclip::enableNoclip();
    target = (int(self.origin[0]) + 256, int(self.origin[1]) - 128, int(self.origin[2]) + 64);
    self openCJ\commands::_onCmdSetOrigin(teleportArguments(target, "90"));
    wait 0.2;
    check(distance(self.origin, target) < 1,
          "!setorigin moves a noclipping player (expected " + target + ", got " + self.origin + ")");
    check(self hasNoclipAt(target), "noclip continues from the new position");
    check(abs(self getPlayerAngles()[1] - 90) < 1, "!setorigin applies the optional yaw");

    self openCJ\noclip::disableNoclip();
    second = target + (-64, 32, 0);
    self openCJ\commands::_onCmdSetOrigin(teleportArguments(second, "-90"));
    // The engine lifts a teleported player one unit so they do not start inside the floor.
    check(distance(self.origin, second) < 2,
          "!setorigin still moves a player without noclip (expected " + second + ", got " + self.origin + ")");
    check(abs(self getPlayerAngles()[1] + 90) < 1, "yaw also applies without noclip");

    before = self.origin;
    self openCJ\commands::_onCmdSetOrigin(teleportArguments(target, "east"));
    check(self.origin == before, "a yaw that is not an integer leaves the player in place");
}

hasNoclipAt(origin)
{
    return self openCJ\noclip::hasNoclip() && distance(self.noclip_linkto.origin, origin) < 1;
}

teleportArguments(origin, yawText)
{
    arguments = [];
    arguments[0] = "" + int(origin[0]);
    arguments[1] = "" + int(origin[1]);
    arguments[2] = "" + int(origin[2]);
    arguments[3] = yawText;
    return arguments;
}

checkVerticalModifiers()
{
    self botAction("+leanright");
    // A newly connected bot may not deliver usercmds until its spawn handshake finishes.
    inputDeadlineMs = getTime() + 4000;
    while(!self leanRightButtonPressed() && getTime() < inputDeadlineMs)
    {
        wait 0.05;
    }
    check(self leanRightButtonPressed(), "first native input arrives within the startup deadline");
    self checkStep(20, "normal vertical movement uses the base speed");
    self botAction("+gocrouch");
    self checkStep(2, "held Crouch uses ten percent speed");
    check(self isCrouching(), "native crouch input reaches the linked player");
    self botAction("+sprint");
    self checkStep(2, "Crouch takes priority over Sprint");
    self botAction("-gocrouch");
    self checkStep(160, "releasing Crouch while holding Sprint gives eight times speed");
    check(self sprintButtonPressed(), "native sprint input works during vertical flight");
    self botAction("-sprint");
    self checkStep(20, "releasing Sprint immediately restores normal speed");
    self botAction("+ads");
    wait 0.5;
    check(self aimButtonPressed(), "native Aim input is active");
    self checkStep(20, "Aim adds no speed boost");
    self botAction("+gocrouch");
    self checkStep(2, "Aim does not interfere with precision speed");
    self botAction("-gocrouch");
    self botAction("+sprint");
    self checkStep(160, "Aim does not change Sprint travel speed");
    self botAction("-ads");
    self botAction("-leanright");
    self checkStep(0, "releasing movement stops displacement even with Sprint held");
    self botAction("-sprint");
    self botAction("+leanleft");
    self botAction("+gocrouch");
    before = self.noclip_linkto.origin;
    self checkStep(2, "descending also supports precision speed");
    check(self.noclip_linkto.origin[2] < before[2], "lean-left still moves downward");
    self botAction("-leanleft");
    self botAction("-gocrouch");
    check(self.noclip_speed == 20 && self.cheating,
          "modifier changes neither mutate the base speed nor clear assisted status");
}

checkForwardModifiers()
{
    self setPlayerAngles((0, 0, 0));
    self botMoveTo(self.origin + (4096, 0, 0));
    self checkStep(20, "forward movement uses the same normal speed");
    check(self forwardButtonPressed() && !self leftButtonPressed() && !self rightButtonPressed(),
          "fixture drives only forward movement");
    self botAction("+sprint");
    self checkStep(160, "forward Sprint uses eight times speed");
    self botAction("+gocrouch");
    self checkStep(2, "forward Crouch overrides Sprint");
    self botStop();
    self checkStep(0, "forward movement stops without residual displacement");
}

checkUfoAndLifecycle()
{
    self openCJ\noclip::disableNoclip();
    check(!self.noclip && !isDefined(self.noclip_linkto) && self.cheating,
          "disabling noclip removes its link without making assisted travel eligible");
    self openCJ\noclip::whileAlive();
    arguments = [];
    self openCJ\noclip::_onCmdUfo(arguments);
    check(self.noclip && self.noclip_speed == 40, "UFO retains its higher base speed");
    self botAction("+leanright");
    self checkStep(40, "UFO normal speed uses its own base");
    self botAction("+gocrouch");
    self checkStep(4, "UFO Crouch uses ten percent of its base");
    self botAction("-gocrouch");
    self botAction("+sprint");
    self checkStep(320, "UFO Sprint uses eight times its base");
    self openCJ\noclip::onRunCreated();
    check(!self.noclip && !isDefined(self.noclip_linkto),
          "starting a run disables noclip even while Sprint is held");
    self openCJ\noclip::whileAlive();
    self openCJ\noclip::enableNoclip();
    self openCJ\noclip::onRunRestored();
    check(!self.noclip && !isDefined(self.noclip_linkto),
          "restoring a run disables noclip even while Sprint is held");
    self botStop();
}

// Wait only for native usercmd delivery; measure one production update directly.
checkStep(expectedUnits, label)
{
    wait 0.15;
    before = self.noclip_linkto.origin;
    self openCJ\noclip::whileAlive();
    actualUnits = distance(before, self.noclip_linkto.origin);
    positionToleranceUnits = 0.02;
    check(abs(actualUnits - expectedUnits) < positionToleranceUnits,
          label + " (expected " + expectedUnits + ", got " + actualUnits + ")");
}

check(passed, label)
{
    level.noclipChecks++;
    if(isDefined(passed) && passed)
    {
        printf("NOCLIP PASS " + label + "\n");
    }
    else
    {
        level.noclipFailures++;
        printf("NOCLIP FAIL " + label + "\n");
    }
}

reportCompletion()
{
    printf("NOCLIP COMPLETE failures=" + level.noclipFailures + " checks=" + level.noclipChecks + "\n");
}
