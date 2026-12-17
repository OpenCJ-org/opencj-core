// Login can answer before the later connection steps (events\playerConnected) have
// run. Applying the settings then ran halfBeat's update function before halfBeat
// had set up the player, and the server stopped with a script runtime error. Check
// that the settings wait for the connection steps and are applied once they end.
// The login report (events\playerLogin) is observed in this fixture's script copy
// (see gsc_fixture.py). The real connection steps, the database and the client
// are not exercised: this fixture runs halfBeat's step and sets the flag that
// events\playerConnected sets at its end.
main()
{
    if (getCvarInt("opencj_isolated_demo_test") != 1)
    {
        return;
    }
    level.settingsChecks = 0;
    level.settingsFailures = 0;
    openCJ\commands_base::onInit();
    openCJ\settings::onInit();
    openCJ\halfBeat::onInit();
    wait 1;

    player = addTestClient();
    wait 0.2;
    check(isDefined(player), "a test client is available");
    if (!isDefined(player))
    {
        finish();
        return;
    }
    // What events\playerConnect sets up while the player connects.
    player.connectionStepsDone = false;
    player openCJ\settings::onPlayerConnect();

    verifySettingsWaitForConnectionSteps(player);
    finish();
}

verifySettingsWaitForConnectionSteps(player)
{
    // A new account's login answers before halfBeat's connection step.
    player thread openCJ\settings::onNewAccount();
    wait 0.2;
    check(!player.settingsLoaded && !isDefined(player.testLoginReported),
          "settings are not applied before the connection steps end");

    player openCJ\halfBeat::onPlayerConnected();
    player.connectionStepsDone = true;
    wait 0.2;
    check(player.settingsLoaded, "settings are applied once the connection steps end");
    check(isDefined(player.testLoginReported), "the login is reported after the settings");
    check(isDefined(player.allowHalfBeat) && !player.allowHalfBeat,
          "the halfbeat setting is applied with its default");
}

// Installed only in the fixture copy in place of events\playerLogin::main.
recordLogin()
{
    self.testLoginReported = true;
}

check(passed, description)
{
    level.settingsChecks++;
    if (!isDefined(passed) || !passed)
    {
        level.settingsFailures++;
    }
    printf("SETTINGS AT LOGIN CHECK " + int(isDefined(passed) && passed) + ": " + description + "\n");
}

finish()
{
    printf("SETTINGS AT LOGIN COMPLETE failures=" + level.settingsFailures + " checks=" +
           level.settingsChecks + "\n");
}
