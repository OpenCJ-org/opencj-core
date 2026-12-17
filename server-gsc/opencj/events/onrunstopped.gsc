main()
{
    self openCJ\halfBeat::disableCorrection();
    self openCJ\playTime::pauseTimer();
    self openCJ\elevate::_updateAllowEle();
    self openCJ\oldSchool::onRunStopped();
    self openCJ\splitExceptions::clear();
    self openCJ\statistics::onRunStopped();
    self openCJ\checkpointPointers::onRunStopped();
    self openCJ\bounceHints::onRunStopped();
    self openCJ\huds\hudStatistics::onRunStopped();
    self openCJ\huds\hudRunInfo::onRunStopped();
    self openCJ\huds\hudProgressBar::onRunStopped();
    self openCJ\showRecords::onRunStopped();
    self openCJ\jumpStats::onRunStopped();
    self openCJ\tutorial::onRunStopped();
    self openCJ\assists::onRunStopped();
}