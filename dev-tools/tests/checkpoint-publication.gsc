// Run real publication transactions against the runner's empty, restricted schema.
main()
{
    level.publicationChecks = 0;
    level.publicationFailures = 0;
    openCJ\mySQL::onInit();
    level.mapid_mapID = 1;
    wait 1;
    editor = addTestClient();
    wait .2;
    editor.login_playerID = 1;
    editor.cpc = routeDraft("fixture_route");
    checkInitialPublication(editor);
    checkBackupCapacity(editor);
    checkRouteMigration(editor);
    checkPartialWriteRollback(editor);
    checkInsertedCheckpoint(editor);
    checkUnusedRouteReplacement(editor);
    checkSharedBranches(editor);
    checkLoadedMetadata();
    checkGraphReload();
    checkInvalidGroupLinks();
    checkLostCommitReply(editor);
    checkPublicationLock(editor);
    checkFinalizationRun(editor);
    checkConfirmedSelectionPublishes(editor);
    checkStartChangesWithHistory(editor);
    // Last: the simulated disconnect ends the test client's waiting threads.
    checkDisconnectDuringPublication(editor);
    printf("PUBLICATION SELFTEST COMPLETE failures=" + level.publicationFailures +
           " checks=" + level.publicationChecks + "\n");
}

routeDraft(routeName)
{
    draft = spawnStruct();
    draft.route = routeName;
    draft.path = "checkpoint-publication/" + routeName;
    draft.routeHex = "#123456";
    draft.revision = 0;
    draft.rows = [];
    draft.rows[0] = row(0, false, false);
    draft.rows[1] = row(200, false, true);
    draft.rows[2] = row(400, true, false);
    draft.selected = draft.rows.size;
    draft.draft = openCJ\checkpointCreation::_empty();
    return draft;
}

row(offsetX, finish, alternative)
{
    checkpoint = openCJ\checkpointCreation::_empty();
    checkpoint.points = rectangle(offsetX, 0);
    checkpoint.finish = finish;
    if (alternative)
    {
        checkpoint.alternatives[0] = rectangle(offsetX, 200);
    }
    return openCJ\checkpointCreation::_encode(checkpoint);
}

rectangle(offsetX, offsetY)
{
    points = [];
    points[0] = (offsetX, offsetY, 0);
    points[1] = (offsetX + 100, offsetY, 0);
    points[2] = (offsetX + 100, offsetY + 100, 0);
    points[3] = (offsetX, offsetY + 100, 0);
    return points;
}

checkInitialPublication(editor)
{
    if (!check(publishDraft(editor), "new route publishes"))
    {
        return;
    }
    checkScalar("SELECT COUNT(*) FROM checkpointAreas", 4, "primary and alternative areas persist");
    checkScalar("SELECT COUNT(*) FROM checkpointBrothers", 1, "alternative has one leader");
    checkScalar("SELECT COUNT(*) FROM checkpointConnections", 4,
                "both alternatives connect to the preceding and following groups");
    checkScalar("SELECT COUNT(*) FROM checkpointRoutes", 4, "route memberships reach every area");
    checkScalar("SELECT colorRGB FROM routes WHERE routeName='fixture_route'", 1193046,
                "route color stores RGB bytes");
    publishedRows = openCJ\mySQL::mysqlSyncQuery(
        "SELECT cpID FROM checkpointAreas ORDER BY ordinal");
    level.publicationOriginalIds = [];
    for (i = 0; i < publishedRows.size; i++)
    {
        level.publicationOriginalIds[i] = int(publishedRows[i][0]);
    }
    check(publishDraft(editor), "unchanged publication succeeds");
    checkScalar("SELECT COUNT(*) FROM checkpoints", 4, "repeated publication does not duplicate IDs");
    checkScalar("SELECT COUNT(*) FROM checkpointConnections", 4,
                "repeated publication does not duplicate connections");

    editor.cpc.routeHex = "#654321";
    check(publishDraft(editor), "color-only publication succeeds");
    checkScalar("SELECT colorRGB FROM routes WHERE routeName='fixture_route'", 6636321,
                "color-only edit reaches the published route");
    checkScalar("SELECT COUNT(*) FROM checkpoints", 4, "color-only edit keeps checkpoint IDs");
    editor.cpc.routeHex = "invalid";
    check(!publishDraft(editor), "invalid color is rejected on an unchanged route");
    checkScalar("SELECT colorRGB FROM routes WHERE routeName='fixture_route'", 6636321,
                "rejected color keeps the previously published value");
    editor.cpc.routeHex = "#654321";
}

// Completed results retain their references; interrupted runs are archived after graph edits.
checkRouteMigration(editor)
{
    if (!isDefined(level.publicationOriginalIds))
    {
        check(false, "migration needs a successfully published route");
        return;
    }
    startId = level.publicationOriginalIds[0];
    middleId = level.publicationOriginalIds[1];
    alternativeId = level.publicationOriginalIds[2];
    finishId = level.publicationOriginalIds[3];
    check(isDefined(openCJ\mySQL::mysqlSyncQuery(
              "INSERT INTO playerRuns(runID,playerID,mapID,finishcpID,finishTimeStamp) VALUES" +
              "(1,1,1," + finishId + ",CURRENT_TIMESTAMP),(2,1,1,NULL,NULL)")),
          "seed completed and interrupted synthetic runs");
    check(isDefined(openCJ\mySQL::mysqlSyncQuery(
              "INSERT INTO checkpointStatistics" +
              "(runID,cpID,timePlayed,saveCount,loadCount,explosiveJumps,explosiveLaunches,doubleExplosives)" +
              " VALUES(1," + middleId + ",1000,0,0,0,0,0),(2," + middleId + ",1000,0,0,0,0,0)")),
          "seed historical checkpoint references");
    check(isDefined(openCJ\mySQL::mysqlSyncQuery(
              "INSERT INTO demoRuns" +
              "(runID,mapID,FPSMode,modeMask,timePlayed,explosiveJumps,frameCount,ready,routeID)" +
              " SELECT 1,1,'mix',0,1000,0,1,1,routeID FROM routes" +
              " WHERE routeName='fixture_route'")),
          "seed a playable demo of the completed run");
    editor.cpc.rows[1] = row(250, false, true);
    check(publishDraft(editor), "one changed checkpoint publishes with history");
    checkScalar("SELECT ready FROM demoRuns WHERE runID=1", 1,
                "in-place edit keeps the route's demo playable");
    checkScalar("SELECT cpID FROM checkpointAreas WHERE ordinal=1", middleId,
                "geometry replacement retains checkpoint identity");
    checkScalar("SELECT COUNT(*) FROM checkpointStatistics", 2, "migration preserves statistics");
    checkScalar("SELECT archived+0 FROM playerRuns WHERE runID=1", 0, "completed result stays active");
    checkScalar("SELECT archived+0 FROM playerRuns WHERE runID=2", 0,
                "an interrupted run stays active after a layout change");

    changedCheckpoint = openCJ\checkpointCreation::_decode(editor.cpc.rows[1]);
    changedCheckpoint.allowEle = true;
    editor.cpc.rows[1] = openCJ\checkpointCreation::_encode(changedCheckpoint);
    check(publishDraft(editor), "historical requirement change publishes");
    checkScalar("SELECT cpID FROM checkpointAreas WHERE ordinal=1", middleId,
                "requirement change keeps the checkpoint ID");
    checkScalar("SELECT elevate FROM checkpoints WHERE cpID=" + middleId, 1,
                "requirement change updates the same checkpoint");

    check(isDefined(openCJ\mySQL::mysqlSyncQuery(
              "INSERT INTO playerSaves" +
              "(runID,saveNumber,alpha,beta,gamma,explosiveJumps,doubleExplosives,checkpointID,flags,FPSMode)" +
              " VALUES(2,0,0,0,0,0,0," + middleId + ",0,'mix')")),
          "seed the interrupted run's save at the middle checkpoint");
    reducedRows = [];
    reducedRows[0] = editor.cpc.rows[0];
    reducedRows[1] = editor.cpc.rows[2];
    editor.cpc.rows = reducedRows;
    editor.cpc.selected = reducedRows.size;
    check(publishDraft(editor), "middle group can be retired with history");
    checkScalar("SELECT COUNT(*) FROM checkpointAreas", 2, "retired group leaves active layout");
    checkScalar("SELECT COUNT(*) FROM checkpoints WHERE retired=1", 2,
                "retired primary and alternative remain addressable");
    checkScalar("SELECT COUNT(*) FROM checkpointStatistics WHERE cpID=" + middleId, 2,
                "retired checkpoint keeps historical statistics");
    checkScalar("SELECT cpID FROM checkpointAreas WHERE ordinal=0", startId, "start ID survives deletion");
    checkScalar("SELECT cpID FROM checkpointAreas WHERE ordinal=1", finishId, "finish ID survives deletion");
    checkScalar("SELECT retired FROM checkpoints WHERE cpID=" + alternativeId, 1,
                "alternative retires with its group");
    checkScalar("SELECT ready FROM demoRuns WHERE runID=1", 1,
                "retiring a checkpoint keeps the route's demo playable");
    checkScalar("SELECT checkpointID FROM playerSaves WHERE runID=2", startId,
                "a save on a retired checkpoint moves to the checkpoint before it");
    checkScalar("SELECT archived+0 FROM playerRuns WHERE runID=2", 0,
                "the interrupted run stays active after a checkpoint is retired");
}

// Fail after earlier inserts, then verify the owner rolls back the complete transaction.
checkPartialWriteRollback(editor)
{
    editor.cpc = routeDraft("rejected_route");
    if (!check(isDefined(openCJ\mySQL::mysqlSyncQuery(
                   "CREATE TRIGGER fixture_reject_area BEFORE INSERT ON checkpointAreas " +
                   "FOR EACH ROW BEGIN IF NEW.ordinal=2 THEN " +
                   "SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='synthetic area failure'; END IF; END")),
               "install fixture-only failure trigger"))
    {
        return;
    }
    check(!publishDraft(editor), "partial publication reports failure");
    checkScalar("SELECT COUNT(*) FROM routes WHERE routeName='rejected_route'", 0,
                "failed transaction removes its route identity");
    checkScalar("SELECT COUNT(*) FROM checkpoints", 4, "failed transaction removes inserted checkpoints");
    checkScalar("SELECT COUNT(*) FROM checkpointAreas", 2, "failed transaction preserves old areas");
    check(isDefined(openCJ\mySQL::mysqlSyncQuery("DROP TRIGGER fixture_reject_area")),
          "remove synthetic failure trigger");
}

checkScalar(query, expected, label)
{
    rows = openCJ\mySQL::mysqlSyncQuery(query);
    if (!isDefined(rows) || rows.size != 1 || !isDefined(rows[0][0]))
    {
        return check(false, label + " (expected one SQL value)");
    }
    actual = int(rows[0][0]);
    return check(actual == expected, label + " expected=" + expected + " actual=" + actual);
}

check(condition, label)
{
    level.publicationChecks++;
    if (!condition)
    {
        level.publicationFailures++;
    }
    printf("PUBLICATION CHECK " + condition + ": " + label + "\n");
    return condition;
}

// Simulate filename collisions without creating thousands of files or touching live drafts.
checkBackupCapacity(editor)
{
    originalPath = editor.cpc.path;
    originalRevision = editor.cpc.revision;
    level.forceMigrationBackupCollision = true;
    level.migrationBackupLookups = 0;
    saved = editor openCJ\checkpointMigration::backUpPublishedDraft(editor.cpc.route, editor.cpc.rows);
    level.forceMigrationBackupCollision = false;
    maximumBackupNames = 10000;
    check(!saved, "exhausted recovery names reject migration");
    check(level.migrationBackupLookups == maximumBackupNames, "recovery filename search is bounded");
    check(editor.cpc.path == originalPath && editor.cpc.revision == originalRevision,
          "exhausted backup names preserve the active draft");
    checkScalar("SELECT COUNT(*) FROM checkpointAreas", 4,
                "exhausted backup names preserve published geometry");
}

migrationBackupExists(path)
{
    if(isDefined(level.forceMigrationBackupCollision) && level.forceMigrationBackupCollision)
    {
        level.migrationBackupLookups++;
        return true;
    }
    return FS_TestFile(path);
}

// Either branch may publish first; the shared opening keeps one set of checkpoint IDs.
checkSharedBranches(editor)
{
    editor.cpc = routeDraft("branch_a");
    editor.cpc.sharedRoute = "shared_opening";
    editor.cpc.sharedHex = "#abcdef";
    editor.cpc.sharedCount = 2;
    check(publishDraft(editor), "first branch publishes its shared opening");
    checkScalar("SELECT COUNT(*) FROM checkpointAreas WHERE draftName='shared_opening'", 3,
                "shared opening includes primary and alternative areas");
    firstBranch = editor.cpc;
    editor.cpc = routeDraft("branch_b");
    editor.cpc.rows[2] = row(600, true, false);
    editor.cpc.sharedRoute = "shared_opening";
    editor.cpc.sharedHex = "#abcdef";
    editor.cpc.sharedCount = 2;
    check(publishDraft(editor), "second branch reuses the shared opening");
    checkScalar("SELECT COUNT(*) FROM checkpointAreas WHERE draftName='shared_opening'", 3,
                "second branch does not duplicate shared checkpoints");
    checkScalar(
        "SELECT COUNT(*) FROM checkpointConnections e " +
        "JOIN checkpointAreas p ON p.cpID=e.cpID JOIN checkpointAreas c ON c.cpID=e.childcpID " +
        "WHERE p.draftName='shared_opening' AND c.draftName IN ('branch_a','branch_b')",
        4, "both shared alternatives connect to both branch finishes");
    checkScalar(
        "SELECT COUNT(*) FROM checkpointRoutes cr " +
        "JOIN checkpointAreas a ON a.cpID=cr.cpID WHERE a.draftName='shared_opening'",
        6, "shared checkpoints belong to both reachable routes");
    check(publishDraft(editor), "repeated branch publication succeeds");
    checkScalar(
        "SELECT COUNT(*) FROM checkpointConnections e " +
        "JOIN checkpointAreas p ON p.cpID=e.cpID JOIN checkpointAreas c ON c.cpID=e.childcpID " +
        "WHERE p.draftName='shared_opening' AND c.draftName IN ('branch_a','branch_b')",
        4, "repeated branch publication does not duplicate shared connections");
    editor.cpc.rows[0] = row(50, false, false);
    check(!publishDraft(editor), "changed shared opening is rejected");
    checkScalar(
        "SELECT c.x FROM checkpoints c JOIN checkpointAreas a ON a.cpID=c.cpID " +
        "WHERE a.draftName='shared_opening' AND a.ordinal=0",
        50, "rejected shared edit leaves the original opening center");
    editor.cpc = firstBranch;
}

checkInsertedCheckpoint(editor)
{
    editor.cpc = routeDraft("fixture_route");
    editor.cpc.rows[1] = row(300, false, false);
    check(publishDraft(editor), "insertion allocates only the new checkpoint");
    checkScalar("SELECT COUNT(*) FROM checkpoints", 5, "insertion keeps retired checkpoints and adds one");
    checkScalar("SELECT cpID FROM checkpointAreas WHERE draftName='fixture_route' AND ordinal=0",
                level.publicationOriginalIds[0], "insertion keeps original start ID");
    checkScalar("SELECT cpID FROM checkpointAreas WHERE draftName='fixture_route' AND ordinal=2",
                level.publicationOriginalIds[3], "insertion keeps original finish ID");
    checkScalar("SELECT COUNT(*) FROM checkpointStatistics", 2, "insertion preserves historical statistics");
}

checkUnusedRouteReplacement(editor)
{
    editor.cpc = routeDraft("unused_route");
    check(publishDraft(editor), "unused route baseline publishes");
    firstRows = openCJ\mySQL::mysqlSyncQuery(
        "SELECT cpID FROM checkpointAreas WHERE draftName='unused_route' ORDER BY ordinal");
    if (!check(isDefined(firstRows) && firstRows.size == 4, "unused route has four initial area IDs"))
    {
        return;
    }
    firstCheckpointId = int(firstRows[0][0]);
    editor.cpc.rows[0] = row(100, false, false);
    editor.cpc.rows[2] = row(700, true, false);
    checkpoint = openCJ\checkpointCreation::_decode(editor.cpc.rows[1]);
    checkpoint.allowEle = true;
    editor.cpc.rows[1] = openCJ\checkpointCreation::_encode(checkpoint);
    check(publishDraft(editor), "route without history permits endpoint and requirement changes");
    checkScalar("SELECT cpID FROM checkpointAreas WHERE draftName='unused_route' AND ordinal=0",
                firstCheckpointId, "unused route replacement preserves start identity");
    checkScalar("SELECT x FROM checkpoints WHERE cpID=" + firstCheckpointId, 150,
                "unused route replacement publishes the changed start");
}

// Metadata loading updates the runtime graph without changing its checkpoint identities.
checkLoadedMetadata()
{
    areaIds = openCJ\mySQL::mysqlSyncQuery("SELECT cpID FROM checkpointAreas ORDER BY cpID");
    if (!check(isDefined(areaIds) && areaIds.size > 0, "published metadata has checkpoint IDs"))
    {
        return;
    }
    level.checkpoints_checkpoints = [];
    for (i = 0; i < areaIds.size; i++)
    {
        checkpoint = spawnStruct();
        checkpoint.id = int(areaIds[i][0]);
        level.checkpoints_checkpoints[i] = checkpoint;
    }
    check(isDefined(openCJ\mySQL::mysqlSyncQuery(
              "UPDATE checkpointAreas SET heightAbove=24 WHERE draftName='fixture_route' AND ordinal=0")),
          "seed synthetic area height");
    openCJ\checkpointPublish::loadAreas();
    startCheckpoint = openCJ\checkpoints::getCheckpointByID(level.publicationOriginalIds[0]);
    check(isDefined(startCheckpoint.area) && startCheckpoint.area.size == 4,
          "area loader restores the stored polygon");
    check(startCheckpoint.heightAbove == 24, "area loader restores the stored height");
    check(isDefined(startCheckpoint.routeInfo) && startCheckpoint.routeInfo.hex == "#123456",
          "area loader attaches the current route color");
}

// The database commits normally; only its reply to the publisher is hidden.
checkLostCommitReply(editor)
{
    editor.cpc = routeDraft("lost_reply_route");
    level.hidePublicationCommitReply = true;
    check(!publishDraft(editor), "lost commit reply does not claim success");
    check(isSubStr(editor.cpc.status, "confirm"), "lost commit reply reports an uncertain outcome");
    checkScalar("SELECT COUNT(*) FROM checkpointAreas WHERE draftName='lost_reply_route'", 4,
                "lost reply can accompany a completed commit");
    check(publishDraft(editor), "retry reconciles the already-published route");
    checkScalar("SELECT COUNT(*) FROM checkpointAreas WHERE draftName='lost_reply_route'", 4,
                "retry after a lost commit reply keeps one set of areas");
    checkScalar("SELECT COUNT(*) FROM routes WHERE routeName='lost_reply_route'", 1,
                "retry after a lost commit reply keeps one route identity");
}

publicationQuery(query)
{
    if (isDefined(level.rejectedGraphQueryFragment) &&
        isSubStr(query, level.rejectedGraphQueryFragment))
    {
        return undefined;
    }
    result = openCJ\mySQL::mysqlSyncQuery(query);
    if (isDefined(level.invalidGroupLink) && isSubStr(query, "GROUP_CONCAT"))
    {
        result = corruptGroupLink(result, level.invalidGroupLink);
    }
    return result;
}

// The database commits normally; only the reply to the publisher is reported as lost.
publicationCommit(transaction)
{
    outcome = self openCJ\mySQL::commitTransaction(transaction);
    if (isDefined(level.hidePublicationCommitReply) && level.hidePublicationCommitReply)
    {
        level.hidePublicationCommitReply = false;
        return level.sqlConstants.outcomeUnknown;
    }
    return outcome;
}

// While publication waits for SQL, the editor refuses commands and travel, and no other
// transaction can open until the publication has finished.
checkPublicationLock(editor)
{
    editor.cpc = routeDraft("locked_route");
    lockedDraft = editor.cpc;
    level.backgroundPublication = undefined;
    editor thread publishInBackground();
    check(editor openCJ\checkpointOperation::isBusy(), "publication holds the editor operation");
    check(!editor openCJ\checkpointOperation::begin(), "a second editor operation is refused");
    stopArguments = [];
    stopArguments[0] = "stop";
    editor openCJ\checkpointCreation::creationCommand(stopArguments);
    check(isDefined(editor.cpc) && editor.cpc == lockedDraft,
          "editor commands wait for the publication");
    check(!editor openCJ\checkpointCreation::loadPosition(0),
          "editor travel waits for the publication");
    check(mysql_async_session_begin() == 0 - level.sqlConstants.outcomeBusy,
          "another transaction cannot open while the publication runs");
    publicationWaitSeconds = 10;
    for (waited = 0; waited < publicationWaitSeconds && !isDefined(level.backgroundPublication);
         waited += 0.05)
    {
        wait 0.05;
    }
    check(isDefined(level.backgroundPublication) && level.backgroundPublication,
          "locked publication succeeds");
    check(!editor openCJ\checkpointOperation::isBusy(),
          "publication releases the editor operation");
    checkScalar("SELECT COUNT(*) FROM checkpointAreas WHERE draftName='locked_route'", 4,
                "locked publication stores its areas");
}

// The disconnect callback runs before the player's threads end, here while the branch
// publisher points self.cpc at its shared opening and waits for SQL.
checkDisconnectDuringPublication(editor)
{
    editor.cpc = routeDraft("abandoned_branch");
    editor.cpc.sharedRoute = "abandoned_opening";
    editor.cpc.sharedHex = "#abcdef";
    editor.cpc.sharedCount = 2;
    branchDraft = editor.cpc;
    level.backgroundPublication = undefined;
    editor thread publishInBackground();
    check(editor.cpc != branchDraft, "branch publication temporarily replaces the editor draft");
    editor openCJ\checkpointOperation::onDisconnect();
    editor notify("disconnect");
    check(editor.cpc == branchDraft && !editor openCJ\checkpointOperation::isBusy(),
          "disconnect restores the editor's own draft");
    transaction = openCJ\mySQL::beginTransaction();
    check(isDefined(transaction), "abandoned publication releases its transaction");
    if (isDefined(transaction))
    {
        openCJ\mySQL::rollbackTransaction(transaction);
    }
    checkScalar("SELECT COUNT(*) FROM checkpointAreas " +
                "WHERE draftName IN ('abandoned_branch','abandoned_opening')", 0,
                "abandoned publication writes nothing");
    check(!isDefined(level.backgroundPublication), "disconnect ends the publishing thread");
}

// Like finalize, the thread's own frame ends the whole publication on disconnect.
publishInBackground()
{
    self endon("disconnect");
    level.backgroundPublication = publishDraft(self);
}

// Publication runs inside an editor operation, as it does for !cpc finalize.
publishDraft(editor)
{
    if (!check(editor openCJ\checkpointOperation::begin(), "editor operation starts"))
    {
        return false;
    }
    published = editor openCJ\checkpointPublish::publish();
    editor openCJ\checkpointOperation::end();
    return published;
}

// With history only the finish is fixed: checkpoints may be inserted before the first
// one, and the first one may be removed, keeping completed runs and statistics.
checkStartChangesWithHistory(editor)
{
    editor.cpc = routeDraft("start_route");
    check(publishDraft(editor), "start route publishes");
    startId = areaCheckpointId("start_route", 0);
    finishId = areaCheckpointId("start_route", 3);
    check(isDefined(openCJ\mySQL::mysqlSyncQuery(
              "INSERT INTO playerRuns(runID,playerID,mapID,finishcpID,finishTimeStamp) VALUES" +
              "(11,1,1," + finishId + ",CURRENT_TIMESTAMP)")),
          "seed a completed run on the start route");
    check(isDefined(openCJ\mySQL::mysqlSyncQuery(
              "INSERT INTO checkpointStatistics" +
              "(runID,cpID,timePlayed,saveCount,loadCount,explosiveJumps,explosiveLaunches,doubleExplosives)" +
              " VALUES(11," + startId + ",500,0,0,0,0,0)")),
          "seed a statistic at the start route's first checkpoint");
    check(isDefined(openCJ\mySQL::mysqlSyncQuery(
              "INSERT INTO playerRuns(runID,playerID,mapID,finishcpID,finishTimeStamp) VALUES" +
              "(12,1,1,NULL,NULL)")),
          "seed an unfinished run on the start route");
    check(isDefined(openCJ\mySQL::mysqlSyncQuery(
              "INSERT INTO playerSaves" +
              "(runID,saveNumber,alpha,beta,gamma,explosiveJumps,doubleExplosives,checkpointID,flags,FPSMode)" +
              " VALUES(12,0,0,0,0,0,0," + startId + ",0,'mix')")),
          "seed the unfinished run's save at the first checkpoint");

    insertedRows = [];
    insertedRows[0] = row(-400, false, false);
    for (i = 0; i < editor.cpc.rows.size; i++)
    {
        insertedRows[i + 1] = editor.cpc.rows[i];
    }
    editor.cpc.rows = insertedRows;
    editor.cpc.selected = insertedRows.size;
    check(publishDraft(editor), "a checkpoint inserted before the first publishes with history");
    newStartId = areaCheckpointId("start_route", 0);
    checkScalar("SELECT cpID FROM checkpointAreas WHERE draftName='start_route' AND ordinal=1",
                startId, "the old first checkpoint keeps its ID after an insertion before it");
    checkScalar("SELECT cpID FROM routes WHERE routeName='start_route'", newStartId,
                "the route's start moves to the inserted checkpoint");
    checkScalar("SELECT finishcpID FROM playerRuns WHERE runID=11", finishId,
                "the completed run keeps its finish");

    withoutOldStart = [];
    withoutOldStart[0] = editor.cpc.rows[0];
    for (i = 2; i < editor.cpc.rows.size; i++)
    {
        withoutOldStart[i - 1] = editor.cpc.rows[i];
    }
    editor.cpc.rows = withoutOldStart;
    editor.cpc.selected = withoutOldStart.size;
    // A player online at the old first checkpoint while it is removed. Only spawned
    // clients are listed as players, as everyone running a route is.
    runner = addTestClient();
    wait 0.2;
    if (!check(isDefined(runner), "a second test client is available"))
    {
        return;
    }
    runner.sessionTeam = "allies";
    runner.sessionState = "playing";
    runner spawn((0, 0, 1000), (0, 0, 0));
    // Gameplay connect callbacks are off in this fixture. A connected client has a
    // pointer list, which the refresh clears; nothing is drawn here, so it is empty.
    runner.checkpointPointers_huds = [];
    onlineCheckpoint = spawnStruct();
    onlineCheckpoint.id = startId;
    runner.checkpoints_checkpoint = onlineCheckpoint;
    runner.checkpoints_passed = [];
    check(publishDraft(editor), "the old first checkpoint can be removed with history");
    check(openCJ\checkpointPublish::refreshGameplayRoutes(), "the graph reloads after the removal");
    check(isDefined(runner.checkpoints_checkpoint.id) && runner.checkpoints_checkpoint.id == newStartId,
          "a player online at the removed checkpoint continues from its replacement");
    kick(runner getEntityNumber());
    checkScalar("SELECT checkpointID FROM playerSaves WHERE runID=12", newStartId,
                "the unfinished run's save moves to the new first checkpoint");
    checkScalar("SELECT archived+0 FROM playerRuns WHERE runID=12", 0,
                "the unfinished run on the start route stays active");
    check(openCJ\checkpoints::liveCheckpointForID(startId) ==
              openCJ\checkpoints::getCheckpointByID(newStartId),
          "a save taken during the change still finds the replacement");
    checkScalar("SELECT retired FROM checkpoints WHERE cpID=" + startId, 1,
                "the removed first checkpoint is retired");
    checkScalar("SELECT COUNT(*) FROM checkpointStatistics WHERE cpID=" + startId, 1,
                "the removed first checkpoint keeps its statistics");
    checkScalar("SELECT cpID FROM routes WHERE routeName='start_route'", newStartId,
                "the route's start stays on the new first checkpoint");

    // The middle checkpoint becomes the finish, so the published finish leaves the route.
    withoutFinish = [];
    withoutFinish[0] = editor.cpc.rows[0];
    withoutFinish[1] = row(200, true, true);
    editor.cpc.rows = withoutFinish;
    editor.cpc.selected = withoutFinish.size;
    check(!publishDraft(editor) && isSubStr(editor.cpc.status, "its finish must stay"),
          "removing the finish of a route with history is still refused");
}

areaCheckpointId(routeName, ordinal)
{
    rows = openCJ\mySQL::mysqlSyncQuery("SELECT cpID FROM checkpointAreas WHERE draftName='" +
                                        routeName + "' AND ordinal=" + ordinal);
    if (!isDefined(rows) || rows.size != 1)
    {
        return -1;
    }
    return int(rows[0][0]);
}

// Confirm keeps the confirmed finish selected, so its geometry stays in the draft.
// That is not an unapplied edit; a changed selection still is.
checkConfirmedSelectionPublishes(editor)
{
    editor.cpc = routeDraft("confirmed_selection");
    finishIndex = editor.cpc.rows.size - 1;
    editor.cpc.selected = finishIndex;
    editor.cpc.draft = openCJ\checkpointCreation::_decode(editor.cpc.rows[finishIndex]);
    editor.cpc.draft.points = rectangle(800, 0);
    check(!publishDraft(editor) && isSubStr(editor.cpc.status, "Confirm your current edit"),
          "a changed selected checkpoint still blocks finalize");
    editor.cpc.draft = openCJ\checkpointCreation::_decode(editor.cpc.rows[finishIndex]);
    check(publishDraft(editor), "finalize succeeds while the confirmed finish stays selected");
}

// Finalization must leave editor mode before the normal run-creation gate can accept it.
checkFinalizationRun(editor)
{
    editor.cpc = routeDraft("finalize_route");
    editor.cpc.routeColor = (0, 1, 0);
    editor openCJ\checkpointCreation::createEditorHuds();
    checkpointHud = editor.cpc.huds["checkpoint"];
    actionsHud = editor.cpc.huds["actions"];
    routeHud = editor.cpc.huds["route"];
    check(isDefined(checkpointHud) && isDefined(actionsHud) && isDefined(routeHud),
          "editor allocates its three named HUD panels");
    editor.cpc.positions = [];
    level.finalizeActivations = 0;
    level.finalizeRunCreated = 0;
    editor.cpc.routeHex = "invalid";
    editor openCJ\checkpointCreation::finalize();
    check(isDefined(editor.cpc) && !editor openCJ\checkpointOperation::isBusy(),
          "rejected finalization retains the editable draft");
    check(!editor openCJ\playerRuns::hasRunID() && level.finalizeActivations == 0,
          "rejected publication does not start gameplay or refresh the graph");
    editor.cpc.routeHex = "#123456";
    level.forwardGraphActivation = true;
    level.rejectedGraphQueryFragment = "GROUP_CONCAT";
    editor openCJ\checkpointCreation::finalize();
    level.rejectedGraphQueryFragment = undefined;
    level.forwardGraphActivation = false;
    check(isDefined(editor.cpc) && !editor openCJ\checkpointOperation::isBusy(),
          "failed gameplay refresh retains the published draft for retry");
    check(!editor openCJ\playerRuns::hasRunID() && isSubStr(editor.cpc.status, "Published"),
          "failed refresh reports committed publication without starting a run");
    checkScalar("SELECT COUNT(*) FROM checkpointAreas WHERE draftName='finalize_route'", 4,
                "failed gameplay refresh does not undo committed publication");
    level.finalizeActivations = 0;
    editor openCJ\checkpointCreation::finalize();
    check(!isDefined(editor.cpc), "successful finalization closes the editor");
    check(!isDefined(checkpointHud) && !isDefined(actionsHud) && !isDefined(routeHud),
          "closing the editor releases all three HUD panels");
    checkScalar("SELECT COUNT(*) FROM checkpointAreas WHERE draftName='finalize_route'", 4,
                "finalization publishes the route before returning to gameplay");
    check(level.finalizeActivations == 1, "finalization requests one graph refresh");
    check(editor openCJ\playerRuns::hasRunID(), "finalization creates a fresh gameplay run");
    check(level.finalizeRunCreated == 1, "fresh run reaches the gameplay spawn callback");
    newRunId = editor openCJ\playerRuns::getRunID();
    if (isDefined(newRunId))
    {
        checkScalar("SELECT COUNT(*) FROM playerRuns WHERE runID=" + newRunId +
                    " AND playerID=1 AND archived=0", 1,
                    "finalization stores one active synthetic run");
    }
    else
    {
        check(false, "finalization stores one active synthetic run");
    }
}

recordActivation()
{
    level.finalizeActivations++;
    if (isDefined(level.forwardGraphActivation) && level.forwardGraphActivation)
    {
        return self openCJ\checkpointPublish::activate();
    }
    return true;
}

recordHudRefresh()
{
}

recordPointerRefresh()
{
}

recordRunCreated()
{
    level.finalizeRunCreated++;
}

// A failed refresh must not replace the currently playable graph with incomplete state.
checkGraphReload()
{
    openCJ\checkpoints::onInit();
    check(level.checkpoints_checkpoints.size > 0, "real graph loader connects published checkpoints");
    checkLoadedGraphRoutes();
    previousStart = level.checkpoints_startCheckpoint;
    previousCheckpoint = level.checkpoints_checkpoints[0];
    previousRoute = level.checkpointRoutes["fixture_route"];
    previousRouteEnder = level.routeEnders["fixture_route"][0];
    previousEpoch = level.checkpointLayoutEpoch;
    failedQueries = [];
    failedQueries[0] = "GROUP_CONCAT";
    failedQueries[1] = "SHOW TABLES LIKE 'checkpointAreas'";
    failedQueries[2] = "SHOW COLUMNS FROM routes LIKE 'colorRGB'";
    failedQueries[3] = "FROM routes r JOIN checkpoints c";
    failedQueries[4] = "SHOW COLUMNS FROM checkpointAreas LIKE 'sectionName'";
    failedQueries[5] = "LEFT JOIN checkpointSectionColors";
    for (i = 0; i < failedQueries.size; i++)
    {
        level.rejectedGraphQueryFragment = failedQueries[i];
        reloaded = openCJ\checkpoints::onInit();
        level.rejectedGraphQueryFragment = undefined;
        check(!reloaded, "unavailable graph query rejects refresh: " + failedQueries[i]);
        check(level.checkpoints_startCheckpoint == previousStart &&
              level.checkpoints_checkpoints[0] == previousCheckpoint,
              "failed query preserves current graph objects: " + failedQueries[i]);
        check(level.checkpointRoutes["fixture_route"] == previousRoute &&
              level.routeEnders["fixture_route"][0] == previousRouteEnder,
              "failed query preserves route metadata: " + failedQueries[i]);
        check(level.checkpointLayoutEpoch == previousEpoch,
              "failed query keeps the current layout epoch: " + failedQueries[i]);
    }

    // Simulate the first map load, where there is no earlier playable graph.
    level.checkpoints_startCheckpoint = undefined;
    level.checkpoints_checkpoints = [];
    level.checkpointRoutes = [];
    level.routeEnders = [];
    level.checkpointLayoutEpoch = undefined;
    level.rejectedGraphQueryFragment = "GROUP_CONCAT";
    reloaded = openCJ\checkpoints::onInit();
    level.rejectedGraphQueryFragment = undefined;
    check(!reloaded && isDefined(level.checkpoints_startCheckpoint),
          "failed initial load leaves an explicit empty start checkpoint");
    check(level.checkpoints_startCheckpoint.childs.size == 0 &&
          level.checkpoints_checkpoints.size == 0 && !isDefined(level.checkpointLayoutEpoch),
          "failed initial load has no partial graph or successful-layout epoch");
    check(openCJ\checkpoints::onInit() && level.checkpoints_checkpoints.size > 0,
          "initial load can recover after the database becomes available");
}

// These route lengths come from the synthetic layouts above, independently of loader traversal.
checkLoadedGraphRoutes()
{
    start = openCJ\checkpoints::getCheckpointByID(level.publicationOriginalIds[0]);
    finish = openCJ\checkpoints::getCheckpointByID(level.publicationOriginalIds[3]);
    check(start.childs.size == 1 && start.childs[0].childs.size == 1 &&
          start.childs[0].childs[0] == finish, "migrated route links opening, inserted step and finish");
    check(start.checkpointsFromStart == 1 && start.childs[0].checkpointsFromStart == 2 &&
          finish.checkpointsFromStart == 3, "loaded route counts steps from its opening");
    check(start.checkpointsTillEnd == 2 && start.childs[0].checkpointsTillEnd == 1 &&
          finish.checkpointsTillEnd == 0, "loaded route counts steps to its finish");
    check(openCJ\checkpoints::getRouteNameForCheckpoint(start) == "fixture_route",
          "single-route opening resolves its finish name");

    sharedIds = openCJ\mySQL::mysqlSyncQuery(
        "SELECT cpID FROM checkpointAreas WHERE draftName='shared_opening' ORDER BY ordinal");
    if (!check(isDefined(sharedIds) && sharedIds.size == 3,
               "shared fixture contains an opening and two alternative areas"))
    {
        return;
    }
    sharedStart = openCJ\checkpoints::getCheckpointByID(int(sharedIds[0][0]));
    sharedNext = openCJ\checkpoints::filterOutBrothers(sharedStart.childs);
    check(sharedStart.childs.size == 2 && sharedNext.size == 1,
          "both alternative areas resolve to one next checkpoint group");
    check(sharedNext[0].childs.size == 2 && openCJ\checkpoints::getContactAreas(sharedNext[0]).size == 2,
          "shared group retains its two branch finishes and two contact areas");
    check(sharedStart.endCheckpoints.size == 2 &&
          !isDefined(openCJ\checkpoints::getRouteNameForCheckpoint(sharedStart)),
          "shared opening keeps both reachable routes without choosing one");
    check(graphHasNoSelfReferences(),
          "no checkpoint lists itself, so a replaced graph can be freed");
}

// Script structs are freed by reference count only; a checkpoint that refers to itself
// keeps the whole replaced graph alive after every publication.
graphHasNoSelfReferences()
{
    checkpoints = openCJ\checkpoints::getAllCheckpoints();
    for (i = 0; i < checkpoints.size; i++)
    {
        checkpoint = checkpoints[i];
        if (isDefined(checkpoint.contactAreas))
        {
            return false;
        }
        if (isDefined(checkpoint.endCheckpoints) &&
            openCJ\util::isInArray(checkpoint, checkpoint.endCheckpoints))
        {
            return false;
        }
    }
    return true;
}

// Corrupt only the fixture's returned row; the stored synthetic graph remains unchanged.
corruptGroupLink(rows, linkKind)
{
    for (i = 0; i < rows.size; i++)
    {
        groupLeaderId = rows[i][10];
        if (!isDefined(groupLeaderId))
        {
            continue;
        }
        if (linkKind == "missing")
        {
            rows[i][10] = "2147483000";
        }
        else if (linkKind == "self")
        {
            rows[i][10] = rows[i][0];
        }
        else
        {
            for (j = 0; j < rows.size; j++)
            {
                if (rows[j][0] == groupLeaderId)
                {
                    // Make the leader point back to its alternative, creating a two-node cycle.
                    rows[j][10] = rows[i][0];
                    break;
                }
            }
        }
        return rows;
    }
    check(false, "synthetic graph contains an alternative to corrupt");
    return rows;
}

checkInvalidGroupLinks()
{
    previousStart = level.checkpoints_startCheckpoint;
    previousEpoch = level.checkpointLayoutEpoch;
    linkKinds = [];
    linkKinds[0] = "missing";
    linkKinds[1] = "self";
    linkKinds[2] = "cycle";
    for (i = 0; i < linkKinds.size; i++)
    {
        level.invalidGroupLink = linkKinds[i];
        reloaded = openCJ\checkpoints::onInit();
        level.invalidGroupLink = undefined;
        check(!reloaded, "invalid alternative leader rejects refresh: " + linkKinds[i]);
        check(level.checkpoints_startCheckpoint == previousStart &&
              level.checkpointLayoutEpoch == previousEpoch,
              "invalid alternative leader preserves playable graph: " + linkKinds[i]);
    }
}
