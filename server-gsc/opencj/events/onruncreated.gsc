#include openCJ\util;

main()
{
    self openCJ\saveposition::onRunCreated();
    self openCJ\weapons::onRunCreated();
    self openCJ\statistics::onRunCreated();
    self openCJ\healthRegen::onRunCreated();
    self openCJ\shellShock::onRunCreated();
    self openCJ\checkpoints::onRunCreated();
    self openCJ\showRecords::onRunCreated();
    self openCJ\cheating::onRunCreated();
    self openCJ\checkpointPointers::onRunCreated();
    self openCJ\bounceHints::onRunCreated();
    self openCJ\speedMode::onRunCreated();
    self openCJ\noclip::onRunCreated();
    self openCJ\elevate::onRunCreated();
    self openCJ\splitExceptions::clear();
    self openCJ\anyPct::onRunCreated();
    self openCJ\tas::onRunCreated();
    self openCJ\oldSchool::onRunCreated();
    self openCJ\tutorial::onRunCreated();
    // After tas.gsc, which marks the run while an assist is on.
    self openCJ\assists::onRunCreated();
    self openCJ\playTime::onRunCreated();
    self openCJ\huds\hudRunInfo::onRunCreated();
    self openCJ\huds\hudStatistics::onRunCreated();
    self openCJ\jumpStats::onRunCreated();

    self openCJ\events\spawnPlayer::main();
}