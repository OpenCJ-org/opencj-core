#include openCJ\util;

main(time)
{
    self.bounceTime = time;
    rpgTiming = self openCJ\measurements::getRPGTiming(false, time);
    self openCJ\measurements::printRPGTiming(rpgTiming);
    self openCJ\jumpStats::onRPGTiming(rpgTiming);
    self openCJ\tutorialTasks::onRPGTiming(rpgTiming);

    self openCJ\huds\hudFpsHistory::onBounced();
    self openCJ\events\eventHandler::onBounced();
    self openCJ\measurements::onBounced();
}