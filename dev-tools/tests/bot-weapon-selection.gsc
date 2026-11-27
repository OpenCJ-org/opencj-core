// Exercise script weapon selection through real synthetic-client movement ticks.
// The isolated GSC runner disables gameplay database callbacks.
main()
{
    if(getCvarInt("opencj_isolated_demo_test") != 1)
    {
        return;
    }
    level.botWeaponChecks = 0;
    level.botWeaponFailures = 0;
    precacheItem("deserteagle_mp");
    precacheItem("rpg_mp");
    wait 1;

    player = addTestClient();
    check(isDefined(player), "isolated bot is available");
    if(!isDefined(player))
    {
        reportCompletion();
        return;
    }
    wait 0.2;

    spawnpoints = getEntArray("mp_dm_spawn", "classname");
    check(spawnpoints.size > 0, "stock map provides a player spawn");
    if(spawnpoints.size == 0)
    {
        reportCompletion();
        return;
    }
    player.sessionTeam = "allies";
    player.sessionState = "playing";
    player.pers["team"] = "allies";
    spawnHeightUnits = 32;
    player spawn(spawnpoints[0].origin + (0, 0, spawnHeightUnits), (0, 0, 0));
    player botStop();
    player takeAllWeapons();
    player giveWeapon("deserteagle_mp");
    player giveWeapon("rpg_mp");
    // Controls must remain unfrozen so the bot's usercmd drives weapon selection.
    player freezeControls(false);

    player verifySwitchToWeapon();
    player verifySetSpawnWeapon();
    reportCompletion();
}

verifySwitchToWeapon()
{
    // Seed the opposing AI choice explicitly; the operation under test must update it.
    self setSpawnWeapon("deserteagle_mp");
    self botWeapon("deserteagle_mp");
    check(self waitForWeapon("deserteagle_mp"), "switch starts with Desert Eagle selected");

    accepted = self switchToWeapon("rpg_mp");
    check(accepted, "switchToWeapon accepts the owned RPG");
    check(self waitForWeapon("rpg_mp"), "bot movement applies switchToWeapon RPG selection");
    retentionSeconds = 1;
    wait retentionSeconds;
    check(self getCurrentWeapon() == "rpg_mp", "RPG selection survives subsequent bot ticks");
}

verifySetSpawnWeapon()
{
    // Establish the opposite AI choice independently of the preceding scenario.
    self setSpawnWeapon("rpg_mp");
    self botWeapon("rpg_mp");
    check(self waitForWeapon("rpg_mp"), "spawn selection starts with RPG selected");

    self setSpawnWeapon("deserteagle_mp");
    check(self getCurrentWeapon() == "deserteagle_mp", "setSpawnWeapon changes player state immediately");
    // The old code passes the immediate check, then bot input switches back to RPG.
    retentionSeconds = 2;
    wait retentionSeconds;
    check(self getCurrentWeapon() == "deserteagle_mp",
          "spawn weapon survives subsequent bot input and weapon animation");
}

// Weapon raising/lowering spans multiple server frames; never wait indefinitely.
waitForWeapon(weaponName)
{
    selectionTimeoutMs = 4000;
    pollIntervalSeconds = 0.05;
    deadlineMs = getTime() + selectionTimeoutMs;
    while(getTime() < deadlineMs)
    {
        if(self getCurrentWeapon() == weaponName)
        {
            return true;
        }
        wait pollIntervalSeconds;
    }
    return self getCurrentWeapon() == weaponName;
}

check(passed, label)
{
    level.botWeaponChecks++;
    if(!isDefined(passed) || !passed)
    {
        level.botWeaponFailures++;
        printf("BOT WEAPON FAIL " + label + "\n");
    }
}

reportCompletion()
{
    printf("BOT WEAPON COMPLETE failures=" + level.botWeaponFailures +
           " checks=" + level.botWeaponChecks + "\n");
}
