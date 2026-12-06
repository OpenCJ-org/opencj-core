// The client restarted its video (vid_restart, also run by video option menus).
// That reloads its client game module, which forgets the Esc menu name and
// resets cheat-protected dvars such as bg_bobMax. Send that state again.
main()
{
    self endon("disconnect");
    level endon("game_ended");
    // Several restarts in a row send one batch of client commands, at most once
    // per interval, so repeated "vdr" commands cannot flood the player's
    // reliable command buffer.
    self notify("vid_restart_reapply");
    self endon("vid_restart_reapply");
    minimumIntervalMs = 1000;
    waitMs = 50;
    if(isDefined(self.vidRestartReappliedTime))
    {
        remainingIntervalMs = self.vidRestartReappliedTime + minimumIntervalMs - getTime();
        if(remainingIntervalMs > waitMs)
        {
            waitMs = remainingIntervalMs;
        }
    }
    wait waitMs / 1000;

    self.vidRestartReappliedTime = getTime();
    self openCJ\menus::restoreScriptMainMenu();
    self openCJ\settings::applyVidRestartSettings();
}
