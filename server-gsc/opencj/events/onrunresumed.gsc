// Resuming a run is done when the 'cheating' status is removed, typically by loading back
main()
{
    self openCJ\halfBeat::resetTracking();
    self openCJ\huds\hudRunInfo::onRunResumed();
    self openCJ\huds\hudProgressBar::onRunResumed();
    self openCJ\elevate::onRunResumed();
    self openCJ\oldSchool::onRunResumed();
    // Recheck FPS changed while mode detection was paused.
    self openCJ\fps::onSpawnPlayer();
}