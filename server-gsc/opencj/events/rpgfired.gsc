#include openCJ\util;

main(rpg, name, angle, time)
{
    rpg hide();
    rpg showToPlayer(self);

    if (!self openCJ\playerRuns::hasRunStarted() && !self openCJ\demos::isPlayingDemo())
    {
        self openCJ\playerRuns::startRun();
    }

    if(self openCJ\weapons::isRPG(name))
    {
        self.rpgTime = time;
        self.rpgAngle = angle;
        self openCJ\jumpStats::onRPGFired(angle);
        rpgTiming = self openCJ\measurements::getRPGTiming(true, time);
        self openCJ\measurements::printRPGTiming(rpgTiming);
        self openCJ\jumpStats::onRPGTiming(rpgTiming);
        self openCJ\tutorialTasks::onRPGTiming(rpgTiming);

        self openCJ\AFK::onRPGFired(rpg, name);
        self openCJ\weapons::onRPGFired(rpg, name);
        self openCJ\statistics::onRPGFired(rpg, name);
        self openCJ\assists::onRPGFired();
        self openCJ\events\eventHandler::onRPGFired(rpg, name);
    }
    else
    {
        rpg delete();
    }
}