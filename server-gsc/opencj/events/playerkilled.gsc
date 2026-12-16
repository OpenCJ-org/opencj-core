#include openCJ\util;

main(inflictor, attacker, damage, meansOfDeath, weapon, vDir, hitLoc, psOffsetTime, deathAnimDuration)
{
    self openCJ\mapBoost::cancel();
    self openCJ\shop::stopInspect();
    if(self openCJ\demos::isPlayingDemo())
    {
        return;
    }

    if(self.sessionTeam == "spectator")
        return;
    if(self openCJ\noclip::hasNoclip())
        return;

    obituary(self, attacker, weapon, meansOfDeath);
    killedByMap = !isDefined(self.suicideRequested);
    self.suicideRequested = undefined;

    self.sessionState = "dead";

    self openCJ\playerModels::onPlayerKilled(inflictor, attacker, damage, meansOfDeath, weapon, vDir, hitLoc, psOffsetTime, deathAnimDuration);
    self openCJ\healthRegen::onPlayerKilled(inflictor, attacker, damage, meansOfDeath, weapon, vDir, hitLoc, psOffsetTime, deathAnimDuration);
    self openCJ\checkpointPointers::onPlayerKilled(inflictor, attacker, damage, meansOfDeath, weapon, vDir, hitLoc, psOffsetTime, deathAnimDuration);
    self openCJ\bounceHints::onPlayerKilled();
    self openCJ\showRecords::onPlayerKilled(inflictor, attacker, damage, meansOfDeath, weapon, vDir, hitLoc, psOffsetTime, deathAnimDuration);
    self openCJ\huds\hudGrenadeTimers::onPlayerKilled(inflictor, attacker, damage, meansOfDeath, weapon, vDir, hitLoc, psOffsetTime, deathAnimDuration);
    self openCJ\huds\hudOnScreenKeyboard::onPlayerKilled(inflictor, attacker, damage, meansOfDeath, weapon, vDir, hitLoc, psOffsetTime, deathAnimDuration);
    self openCJ\huds\hudJumpSlowDown::onPlayerKilled(inflictor, attacker, damage, meansOfDeath, weapon, vDir, hitLoc, psOffsetTime, deathAnimDuration);
    self openCJ\huds\hudProgressBar::onPlayerKilled(inflictor, attacker, damage, meansOfDeath, weapon, vDir, hitLoc, psOffsetTime, deathAnimDuration);
    self openCJ\huds\hudRunInfo::onPlayerKilled(inflictor, attacker, damage, meansOfDeath, weapon, vDir, hitLoc, psOffsetTime, deathAnimDuration);
    self openCJ\events\eventHandler::onPlayerKilled(inflictor, attacker, damage, meansOfDeath, weapon, vDir, hitLoc, psOffsetTime, deathAnimDuration);

    if(getCodVersion() != 4)
    {
        self openCJ\playTime::addTimeUntil(getTime() + 5000);
    }
    self openCJ\playTime::pauseTimer();

    self thread _respawn(killedByMap);
}

// A death trigger respawns the player quickly (the respawn loads their last save);
// a death the player asked for keeps the old pause.
_respawn(killedByMap)
{
    requestedRespawnSeconds = 2;
    mapDeathRespawnSeconds = 0.5;
    respawnSeconds = requestedRespawnSeconds;
    if (killedByMap)
    {
        respawnSeconds = mapDeathRespawnSeconds;
        self iprintln("Death trigger");
    }
    wait respawnSeconds;
    if(isDefined(self) && self.sessionState == "dead")
        self openCJ\events\spawnPlayer::main();
}