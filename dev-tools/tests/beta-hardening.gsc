#include openCJ\util;

// Beta hardening: credential random numbers, CoD4 grenade cleanup, the account
// lookup without a database, run restarts that reuse unstored runs, speedometer
// hiding for spectators, archived progress-bar layers and the chat server ID.
main()
{
    if(getCvarInt("opencj_isolated_demo_test") != 1)
    {
        return;
    }
    level.hardeningChecks = 0;
    level.hardeningFailures = 0;
    // Shaders must be precached before the first wait.
    openCJ\huds\hudProgressBar::onInit();
    openCJ\mySQL::_initConstants();

    checkCredentialRandomNumbers();
    checkChatServerID();

    wait 1;
    player = addTestClient();
    wait .2;
    check(isDefined(player), "test client available");
    if(isDefined(player))
    {
        player.sessionTeam = "allies";
        player.sessionState = "playing";
        player.pers["team"] = "allies";
        player spawn((0, 0, 700), (0, 0, 0));
        player freezeControls(true);
        checkGrenadeCleanup(player);
        checkAccountLookupWithoutDatabase(player);
        checkRunRestartDecision(player);
        checkSpeedometerHiding(player);
        checkSpeedometerColors(player);
        checkSpeedNumbersShownSeparately(player);
        checkProgressBarLayers(player);
    }
    printf("BETA HARDENING COMPLETE failures=" + level.hardeningFailures +
           " checks=" + level.hardeningChecks + "\n");
}

// Account credentials need defined values from the secure source, and they must vary.
checkCredentialRandomNumbers()
{
    sampleCount = 16;
    firstValue = createRandomInt();
    check(isDefined(firstValue), "secure random source supplies a value");
    sawDifferentValue = false;
    for(i = 0; i < sampleCount; i++)
    {
        value = createRandomInt();
        check(isDefined(value), "secure random value " + i + " is defined");
        if(isDefined(value) && isDefined(firstValue) && value != firstValue)
        {
            sawDifferentValue = true;
        }
    }
    check(sawDifferentValue, "credential random values vary");
}

checkChatServerID()
{
    setCvar("opencj_server_id", "main-eu");
    check(openCJ\chat::getServerName() == "main-eu", "configured server ID names chat messages");
    setCvar("opencj_server_id", "");
    check(openCJ\chat::getServerName() == "cod4 " + getCvarInt("net_port"),
          "installations without an ID keep their previous chat name");
}

// Before this fix CoD4 reported every entity as thinking, so grenades were never removed.
checkGrenadeCleanup(player)
{
    olderGrenade = spawn("script_origin", player.origin);
    newerGrenade = spawn("script_origin", player.origin);
    check(!olderGrenade isThinking(), "an idle entity is not reported as thinking");
    newerGrenade.prevNade = olderGrenade;
    player.weapons_prevNade = newerGrenade;
    player openCJ\weapons::onRunCreated();
    check(!isDefined(olderGrenade) && !isDefined(newerGrenade),
          "a new run deletes the player's idle grenades");
    check(!isDefined(player.weapons_prevNade), "the grenade list is cleared");
}

// No database answer must never be treated as an unknown credential.
checkAccountLookupWithoutDatabase(player)
{
    storedCredential = [];
    storedCredential[0] = 1;
    storedCredential[1] = 2;
    storedCredential[2] = 3;
    storedCredential[3] = 4;
    lookup = player openCJ\login::_getPlayerInformation(storedCredential);
    check(lookup == "unavailable", "a lookup without a database is unavailable, got " + lookup);
    check(!player openCJ\login::isLoggedIn(), "an unavailable lookup logs nobody in");
}

checkRunRestartDecision(player)
{
    player.playerRuns_runID = 7;
    player.runInstanceNumber = 1;
    player.playerRuns_runFinished = false;
    player.cpc = undefined;

    player.playerRuns_progressStored = undefined;
    check(!player openCJ\playerRuns::_canRestartInPlace(),
          "a run with unknown storage state is archived");
    player.playerRuns_progressStored = false;
    check(player openCJ\playerRuns::_canRestartInPlace(),
          "a new run without stored data restarts in place");
    player openCJ\playerRuns::onProgressStored();
    check(!player openCJ\playerRuns::_canRestartInPlace(), "a run with stored data is archived");

    player.playerRuns_progressStored = false;
    player.cpc = spawnStruct();
    check(!player openCJ\playerRuns::_canRestartInPlace(), "the checkpoint editor keeps its path");
    player.cpc = undefined;
    player.playerRuns_runFinished = true;
    check(!player openCJ\playerRuns::_canRestartInPlace(), "a finished run is archived");
    player.playerRuns_runFinished = false;
    player.playerRuns_runID = undefined;
    check(!player openCJ\playerRuns::_canRestartInPlace(), "no run means nothing to reuse");
    player.runInstanceNumber = undefined;
}

// Current and max speed have separate settings: each hides only its own number,
// and a spectator sees only the numbers the followed player shows.
checkSpeedometerHiding(player)
{
    player openCJ\huds\hudSpeedometer::onPlayerConnect();
    showSpeedometerHud(player);
    player.showSpeedometer = true;
    player.showMaxSpeed = true;
    player openCJ\huds\hudSpeedometer::_onCommandSpeedometer(false);
    check(!player.showSpeedometer && speedHudHidden(player, "curr") &&
          !speedHudHidden(player, "max"),
          "turning the speedometer off hides current speed at once and leaves max speed");
    player openCJ\huds\hudSpeedometer::_onCommandMaxSpeed(false);
    check(!player.showMaxSpeed && speedHudHidden(player, "max"),
          "turning max speed off hides it at once");

    followedPlayer = spawnStruct();
    followedPlayer.showSpeedometer = false;
    followedPlayer.showMaxSpeed = false;
    showSpeedometerHud(player);
    player openCJ\huds\hudSpeedometer::onSpectatorClientChanged(followedPlayer);
    check(speedometerHidden(player), "following a player without speed numbers hides both");

    followedPlayer.showSpeedometer = true;
    showSpeedometerHud(player);
    player openCJ\huds\hudSpeedometer::onSpectatorClientChanged(followedPlayer);
    check(!speedHudHidden(player, "curr") && speedHudHidden(player, "max"),
          "following a player with only current speed hides max speed");

    followedPlayer.showMaxSpeed = true;
    showSpeedometerHud(player);
    player openCJ\huds\hudSpeedometer::onSpectatorClientChanged(followedPlayer);
    check(!speedHudHidden(player, "curr") && !speedHudHidden(player, "max"),
          "following a player with both numbers leaves them to them");

    player openCJ\huds\hudSpeedometer::onSpectatorClientChanged(undefined);
    check(speedometerHidden(player), "free spectating hides the speedometer");
}

// The per-frame update shows only the numbers whose setting is on.
checkSpeedNumbersShownSeparately(player)
{
    player openCJ\huds\hudSpeedometer::onPlayerConnect();
    player setVelocity((250, 0, 0));

    player openCJ\huds\hudSpeedometer::_hideSpeedometer();
    player.showSpeedometer = false;
    player.showMaxSpeed = true;
    player openCJ\huds\hudSpeedometer::whileAlive();
    check(speedHudHidden(player, "curr") && !speedHudHidden(player, "max"),
          "max speed alone shows only max speed");

    player openCJ\huds\hudSpeedometer::_hideSpeedometer();
    player.showSpeedometer = true;
    player.showMaxSpeed = false;
    player openCJ\huds\hudSpeedometer::whileAlive();
    check(!speedHudHidden(player, "curr") && speedHudHidden(player, "max"),
          "the speedometer alone shows only current speed");

    player openCJ\huds\hudSpeedometer::_hideSpeedometer();
    player.showSpeedometer = false;
    player.showMaxSpeed = false;
    player openCJ\huds\hudSpeedometer::whileAlive();
    check(speedometerHidden(player), "with both off the update shows nothing");

    player setVelocity((0, 0, 0));
}

// Current speed reads green while it rises and red while it holds or drops;
// max speed keeps a colour of its own. Speeds come from the player's real
// velocity through the per-frame update.
checkSpeedometerColors(player)
{
    player openCJ\huds\hudSpeedometer::onPlayerConnect();
    player.showSpeedometer = true;
    player.showMaxSpeed = true;
    maxColor = player.hudSpeed["max"].color;

    // Half a unit: less than the whole number the HUD shows.
    player setVelocity((300, 0, 0));
    player openCJ\huds\hudSpeedometer::whileAlive();
    player setVelocity((300.5, 0, 0));
    player openCJ\huds\hudSpeedometer::whileAlive();
    gainingColor = player.hudSpeed["curr"].color;
    check(isGreenish(gainingColor), "a small speed gain shows green, got " + gainingColor);

    player openCJ\huds\hudSpeedometer::whileAlive();
    holdingColor = player.hudSpeed["curr"].color;
    check(isReddish(holdingColor), "holding speed shows red, got " + holdingColor);

    player setVelocity((0, 200, 0));
    player openCJ\huds\hudSpeedometer::whileAlive();
    droppingColor = player.hudSpeed["curr"].color;
    check(isReddish(droppingColor), "losing speed shows red, got " + droppingColor);
    check(player.hudSpeed["max"].color == maxColor &&
          maxColor != gainingColor && maxColor != droppingColor,
          "max speed keeps its own colour, got " + player.hudSpeed["max"].color);

    player setVelocity((0, 0, 0));
    player.showSpeedometer = false;
    player.showMaxSpeed = false;
}

isGreenish(color)
{
    return color[1] > color[0] && color[1] > color[2];
}

isReddish(color)
{
    return color[0] > color[1] && color[0] > color[2];
}

showSpeedometerHud(player)
{
    player.hudSpeed["curr"].alpha = 1;
    player.hudSpeed["max"].alpha = 1;
}

speedometerHidden(player)
{
    return speedHudHidden(player, "curr") && speedHudHidden(player, "max");
}

speedHudHidden(player, name)
{
    return player.hudSpeed[name].alpha == 0;
}

// Spectators following a player receive that player's archived HUD elements from
// the engine; a free spectator only has their own, which spectating hides.
checkProgressBarLayers(player)
{
    player openCJ\huds\hudProgressBar::onPlayerConnect();
    check(player.progressBarTrack.archived && player.progressBar.archived,
          "both progress-bar layers are archived for followers");
    player.progressBarTrack.alpha = 1;
    player.progressBar.alpha = 1;
    player openCJ\huds\hudProgressBar::onSpawnSpectator();
    check(player.progressBarTrack.alpha == 0 && player.progressBar.alpha == 0,
          "a spectator's own progress bar is hidden");
}

check(condition, description)
{
    level.hardeningChecks++;
    if(!condition)
    {
        level.hardeningFailures++;
        printf("BETA HARDENING FAILURE: " + description + "\n");
    }
}

