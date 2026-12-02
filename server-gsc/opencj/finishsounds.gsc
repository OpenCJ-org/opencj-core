// Play one completion sound while this saved finish still owns the player's session.
onRunFinished(runID)
{
    self endon("disconnect");
    if(isDefined(self.finishSoundRun) && self.finishSoundRun == runID)
    {
        return;
    }
    runInstance = self openCJ\playerRuns::getRunInstanceNumber();
    ownerPlayerID = self openCJ\login::getPlayerID();
    if(!isDefined(runInstance) || !self finishStillCurrent(runID, runInstance, ownerPlayerID))
    {
        return;
    }

    self cancelPending();
    self endon("finishSoundStop");
    self.finishSoundRun = runID;
    self.finishSoundScope = "finish-sound:" + self getEntityNumber();
    result = self openCJ\mySQL::_request(
        podiumQuery(runID), level.sqlConstants.policyMenu, "", self.finishSoundScope,
        level.sqlConstants.defaultQueueWaitMs, true);
    self.finishSoundScope = undefined;
    if(!self finishStillCurrent(runID, runInstance, ownerPlayerID))
    {
        return;
    }

    rows = undefined;
    if(isDefined(result))
    {
        rows = result.rows;
    }
    self playLocalSound(soundForResult(rows));
}

finishStillCurrent(runID, runInstance, ownerPlayerID)
{
    if(!self openCJ\runStorage::isCurrent(runID, runInstance) ||
       !self openCJ\playerRuns::isRunFinished())
    {
        return false;
    }
    samePlayer = self openCJ\login::getPlayerID() == ownerPlayerID;
    return samePlayer && self.sessionState == "playing" && !self openCJ\demos::isPlayingDemo();
}

// Remove queued work and stop its waiter. An already-running read keeps its
// connection until completion within the pool's deadline; never free it early.
cancelPending()
{
    self notify("finishSoundStop");
    if(isDefined(self.finishSoundScope))
    {
        mysql_async_cancel(self.finishSoundScope, level.sqlConstants.scopeExact,
                           level.sqlConstants.retainCompletion);
        self.finishSoundScope = undefined;
    }
}

soundForResult(rows)
{
    // A failed ranking lookup still gets the ordinary completion sound.
    if(isDefined(rows) && rows.size && isDefined(rows[0][0]) && int(rows[0][0]))
    {
        return "opencj_route_record";
    }
    return "opencj_route_complete";
}

podiumQuery(runID)
{
    // Use the saved finish, not mutable player/menu settings after an async wait.
    // Mode inclusion and time/RPG tiebreaks match the route leaderboard.
    // Older run IDs win exact ties so repeating a record does not trigger fanfare.
    // Each player occupies only one place on each of the two boards.
    // Only three distinct players ahead can disqualify a podium place.
    // An older/better own run must still prevent repeat-record fanfare.
    return "WITH finished AS ( " +
        "SELECT r.*,c.finishRouteID AS routeID " +
        "FROM playerRuns r " +
        "JOIN checkpoints c " +
        "ON c.cpID=r.finishcpID " +
        "WHERE r.runID=" + runID + " " +
        "AND r.tutorial=0 " +
        "AND r.finishTimeStamp IS NOT NULL), " +
        "eligible AS ( " +
        "SELECT r.runID,r.playerID,s.timePlayed,s.explosiveJumps " +
        "FROM finished f " +
        "JOIN playerRuns r " +
        "ON r.mapID=f.mapID " +
        "AND r.ele<=f.ele " +
        "AND r.anyPct<=f.anyPct " +
        "AND r.hb<=f.hb " +
        "AND r.hardTAS<=f.hardTAS " +
        "AND r.oldschool<=f.oldschool " +
        "AND (r.FPSMode=f.FPSMode " +
        "OR r.FPSMode='125' " +
        "OR (f.FPSMode='hax' " +
        "AND r.FPSMode='mix')) " +
        "JOIN checkpoints c " +
        "ON c.cpID=r.finishcpID " +
        "AND c.finishRouteID=f.routeID " +
        "JOIN checkpointStatistics s " +
        "ON s.runID=r.runID " +
        "AND s.cpID=r.finishcpID " +
        "WHERE r.finishTimeStamp IS NOT NULL " +
        "AND r.tutorial=0) , " +
        "candidate AS ( " +
        "SELECT * " +
        "FROM eligible " +
        "WHERE runID=" + runID + ") , " +
        "timeAhead AS ( " +
        "SELECT e.playerID " +
        "FROM eligible e " +
        "JOIN candidate f " +
        "ON e.timePlayed<f.timePlayed " +
        "OR (e.timePlayed=f.timePlayed " +
        "AND e.explosiveJumps<f.explosiveJumps) " +
        "OR (e.timePlayed=f.timePlayed " +
        "AND e.explosiveJumps=f.explosiveJumps " +
        "AND e.runID<f.runID)) , " +
        "rpgAhead AS ( " +
        "SELECT e.playerID " +
        "FROM eligible e " +
        "JOIN candidate f " +
        "ON e.explosiveJumps<f.explosiveJumps " +
        "OR (e.explosiveJumps=f.explosiveJumps " +
        "AND e.timePlayed<f.timePlayed) " +
        "OR (e.explosiveJumps=f.explosiveJumps " +
        "AND e.timePlayed=f.timePlayed " +
        "AND e.runID<f.runID)) , " +
        "timePlayers AS ( " +
        "SELECT DISTINCT playerID " +
        "FROM timeAhead " +
        "LIMIT 3) , " +
        "rpgPlayers AS ( " +
        "SELECT DISTINCT playerID " +
        "FROM rpgAhead " +
        "LIMIT 3) " +
        "SELECT EXISTS( " +
        "SELECT 1 " +
        "FROM candidate f " +
        "WHERE (NOT EXISTS( " +
        "SELECT 1 " +
        "FROM timeAhead e " +
        "WHERE e.playerID=f.playerID) " +
        "AND ( " +
        "SELECT COUNT(*) " +
        "FROM timePlayers)<3) " +
        "OR (NOT EXISTS( " +
        "SELECT 1 " +
        "FROM rpgAhead e " +
        "WHERE e.playerID=f.playerID) " +
        "AND ( " +
        "SELECT COUNT(*) " +
        "FROM rpgPlayers)<3)) ";
}
