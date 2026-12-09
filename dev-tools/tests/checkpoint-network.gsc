// Exercise section files and network publication using only the runner's owned resources.
main()
{
    level.networkChecks = 0;
    level.networkFailures = 0;
    openCJ\mySQL::onInit();
    level.mapid_mapID = 1;
    wait 1;
    editor = addTestClient();
    wait .2;
    editor.login_playerID = 1;
    editor.cpc = sectionDraft("net_opening", 1000, false);
    network = createNetwork(editor);
    if (isDefined(network))
    {
        checkNetworkPublication(editor, network);
        checkSnapshotFallback(editor, network);
        checkLostNetworkCommitReply(editor);
        checkSharedOpeningColor(editor);
        checkDamagedSectionPreservation(editor);
        checkMissingOpening(editor, network);
        checkMissingMergeOpening(editor);
        checkEditingCommands(editor);
        checkSplitWithConfirmedSelection(editor);
    }
    printf("NETWORK SELFTEST COMPLETE failures=" + level.networkFailures +
           " checks=" + level.networkChecks + "\n");
}

sectionDraft(routeName, offsetX, withFinish)
{
    draft = spawnStruct();
    draft.route = routeName;
    draft.routeHex = "#123456";
    draft.revision = 0;
    draft.rows = [];
    draft.rows[0] = row(offsetX, false);
    draft.rows[1] = row(offsetX + 200, withFinish);
    draft.selected = draft.rows.size;
    draft.draft = openCJ\checkpointCreation::_empty();
    return draft;
}

row(offsetX, finish)
{
    checkpoint = openCJ\checkpointCreation::_empty();
    checkpoint.points = [];
    checkpoint.points[0] = (offsetX, 0, 0);
    checkpoint.points[1] = (offsetX + 100, 0, 0);
    checkpoint.points[2] = (offsetX + 100, 100, 0);
    checkpoint.points[3] = (offsetX, 100, 0);
    checkpoint.finish = finish;
    return openCJ\checkpointCreation::_encode(checkpoint);
}

createNetwork(editor)
{
    if (!check(editor openCJ\checkpointNetwork::writeSection("net_opening", editor.cpc),
               "save shared opening draft"))
    {
        return undefined;
    }
    check(editor openCJ\checkpointNetwork::writeSection("net_a", sectionDraft("net_a", 1600, true)),
          "save first branch draft");
    check(editor openCJ\checkpointNetwork::writeSection("net_b", sectionDraft("net_b", 2000, true)),
          "save second branch draft");
    network = spawnStruct();
    network.root = "net_opening";
    network.revision = 0;
    network.paths = [];
    routeNames = [];
    routeNames[0] = "net_a";
    routeNames[1] = "net_b";
    for (i = 0; i < routeNames.size; i++)
    {
        routePath = spawnStruct();
        routePath.hex = "#123456";
        routePath.sections = [];
        routePath.sections[0] = network.root;
        routePath.sections[1] = routeNames[i];
        network.paths[routeNames[i]] = routePath;
    }
    if (!check(editor openCJ\checkpointNetwork::save(network), "save two-route network manifest"))
    {
        return undefined;
    }
    loaded = editor openCJ\checkpointNetwork::load();
    check(isDefined(loaded) && loaded.revision == 1, "read persisted network revision");
    check(openCJ\checkpointNetwork::members(loaded, "net_opening").size == 2,
          "both routes own the shared opening");
    editor openEditor("net_a");
    editor.cpc.network = loaded;
    return loaded;
}

checkNetworkPublication(editor, network)
{
    check(publishDraft(editor), "network publishes all route continuations");
    checkScalar("SELECT COUNT(*) FROM checkpointAreas", 6, "network shares opening without duplicate areas");
    checkScalar("SELECT COUNT(*) FROM checkpointSectionColors", 3, "network stores each section color");
    checkScalar("SELECT COUNT(*) FROM checkpointAreas WHERE sectionName='net_a'", 2,
                "first branch areas retain their section name");
    checkScalar("SELECT COUNT(*) FROM checkpointAreas WHERE sectionName='net_b'", 2,
                "second branch areas retain their section name");
    check(publishDraft(editor), "unchanged network publication succeeds");
    checkScalar("SELECT COUNT(*) FROM checkpointAreas", 6, "repeated network publication preserves IDs");
    selected = editor.cpc;
    pending = editor openCJ\checkpointNetwork::readSection("net_b");
    pending.draft = openCJ\checkpointCreation::_decode(row(2400, false));
    check(editor openCJ\checkpointNetwork::writeSection("net_b", pending), "save pending branch edit");
    check(!publishDraft(editor), "network rejects another section's pending edit");
    check(editor.cpc == selected, "rejected network publication restores active draft ownership");
    checkScalar("SELECT COUNT(*) FROM checkpointAreas", 6, "pending edit leaves published network intact");
    pending.draft = openCJ\checkpointCreation::_empty();
    check(editor openCJ\checkpointNetwork::writeSection("net_b", pending), "discard synthetic pending edit");
}

checkSnapshotFallback(editor, network)
{
    check(editor openCJ\checkpointNetwork::save(network), "save second network revision");
    path = editor openCJ\checkpointNetwork::basePath() + "network.a";
    check(writeText(path, "CPN1 truncated"), "truncate only the fixture's newest manifest");
    recovered = editor openCJ\checkpointNetwork::load();
    check(isDefined(recovered) && recovered.revision == 1,
          "invalid newest manifest falls back to the previous complete revision");
    check(editor openCJ\checkpointNetwork::save(recovered), "recover the alternate manifest slot");
    invalidPath = editor openCJ\checkpointNetwork::basePath() + "negative-revision.cpn";
    invalidManifest = "CPN1 -1 net_opening 2\n" +
                      "net_a #123456 net_opening,net_a\n" +
                      "net_b #123456 net_opening,net_b\nEND -1";
    check(writeText(invalidPath, invalidManifest), "prepare negative-revision network input");
    check(!isDefined(openCJ\checkpointNetwork::readNetworkFile(invalidPath)),
          "network parser rejects a negative revision");

}

checkDamagedSectionPreservation(editor)
{
    path = editor openCJ\checkpointNetwork::basePath() + "damaged_section.b";
    check(writeText(path, "damaged fixture draft"), "prepare damaged section snapshot");
    check(!editor openCJ\checkpointNetwork::newSection("damaged_section", "#123456"),
          "new section refuses an occupied unreadable snapshot");
    file = FS_FOpen(path, "read");
    firstLine = FS_ReadLine(file);
    FS_FClose(file);
    check(firstLine == "damaged fixture draft", "new section preserves damaged recovery bytes");
}

checkMissingOpening(editor, network)
{
    path = editor openCJ\checkpointNetwork::basePath() + network.root;
    if (FS_TestFile(path + ".a"))
    {
        FS_Remove(path + ".a");
    }
    if (FS_TestFile(path + ".b"))
    {
        FS_Remove(path + ".b");
    }
    check(!publishDraft(editor), "missing opening rejects network publication");
    checkScalar("SELECT COUNT(*) FROM checkpointAreas", 6, "missing draft leaves published geometry intact");
}

writeText(path, text)
{
    file = FS_FOpen(path, "write");
    if (!file)
    {
        return false;
    }
    written = FS_WriteLine(file, text);
    FS_FClose(file);
    return written;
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
    level.networkChecks++;
    if (!condition)
    {
        level.networkFailures++;
    }
    printf("NETWORK CHECK " + condition + ": " + label + "\n");
    return condition;
}

checkLostNetworkCommitReply(editor)
{
    network = editor openCJ\checkpointNetwork::load();
    network.paths["net_a"].hex = "#654321";
    check(editor openCJ\checkpointNetwork::save(network), "save changed route color before lost reply");
    level.hideNetworkCommitReply = true;
    check(!publishDraft(editor), "network does not claim success without commit reply");
    check(isSubStr(editor.cpc.status, "confirm"), "network reports uncertain commit outcome");
    checkScalar("SELECT colorRGB FROM routes WHERE routeName='net_a'", 6636321,
                "network commit may succeed even when its reply is missing");
    check(publishDraft(editor), "network retry reconciles committed route metadata");
    checkScalar("SELECT COUNT(*) FROM checkpointAreas", 6, "network retry does not duplicate areas");
}

// A rejected COMMIT really rolls back; a hidden reply follows a real commit.
publicationCommit(transaction)
{
    if(isDefined(level.rejectNetworkCommit) && level.rejectNetworkCommit)
    {
        level.rejectNetworkCommit = false;
        self openCJ\mySQL::rollbackTransaction(transaction);
        return level.sqlConstants.outcomeError;
    }
    outcome = self openCJ\mySQL::commitTransaction(transaction);
    if(isDefined(level.hideNetworkCommitReply) && level.hideNetworkCommitReply)
    {
        level.hideNetworkCommitReply = false;
        return level.sqlConstants.outcomeUnknown;
    }
    return outcome;
}

// Hide the rename identity lookup's reply when a scenario asks for it.
publicationRead(query)
{
    rows = self openCJ\mySQL::mysqlAsyncRead(query);
    if(isSubStr(query, "SELECT routeName FROM routes WHERE routeID=") &&
       isDefined(level.hideRenameLookup) && level.hideRenameLookup)
    {
        level.hideRenameLookup = false;
        return undefined;
    }
    return rows;
}

// Publication runs inside an editor operation, as it does for !cpc finalize.
publishDraft(editor)
{
    if(!check(editor openCJ\checkpointOperation::begin(), "editor operation starts"))
    {
        return false;
    }
    published = editor openCJ\checkpointPublish::publish();
    editor openCJ\checkpointOperation::end();
    return published;
}

checkSharedOpeningColor(editor)
{
    opening = editor openCJ\checkpointNetwork::readSection("net_opening");
    opening.routeHex = "#abcdef";
    check(editor openCJ\checkpointNetwork::writeSection("net_opening", opening),
          "save a new shared opening color");
    check(publishDraft(editor), "shared color-only edit publishes");
    checkScalar("SELECT colorRGB FROM routes WHERE routeName='net_opening'", 11259375,
                "shared opening runtime color follows the draft");
    checkScalar("SELECT colorRGB FROM checkpointSectionColors WHERE sectionName='net_opening'",
                11259375, "shared section metadata uses the same color");
}

// Drive actual split/merge/rename commands. Only HUD reopening and graph refresh are observed.
checkEditingCommands(editor)
{
    arguments = prepareSplitApproaches(editor);
    if (!isDefined(arguments))
    {
        return;
    }
    arguments[0] = "merge";
    checkFailedMerge(editor, arguments, editor.cpc.path, "approach write");
    manifestPath = editor openCJ\checkpointNetwork::basePath() + "network";
    checkFailedMerge(editor, arguments, manifestPath, "manifest write");
    if (!checkMergeAndSplit(editor, arguments))
    {
        return;
    }
    if (!checkRejoin(editor, arguments))
    {
        return;
    }
    checkRouteRename(editor);
    checkLostRenameReply(editor);
    checkRenameRollback(editor);
    checkUnresolvedRename(editor);
    checkDamagedRenameDestination(editor);
}

// Confirm keeps the last shared landing selected; split must not take that
// confirmed geometry for an unapplied edit.
checkSplitWithConfirmedSelection(editor)
{
    editor.login_playerID = 3;
    editor.cpc = sectionDraft("browse_opening", 3000, false);
    lastIndex = editor.cpc.rows.size - 1;
    editor.cpc.selected = lastIndex;
    editor.cpc.draft = openCJ\checkpointCreation::_decode(editor.cpc.rows[lastIndex]);
    check(editor openCJ\checkpointNetwork::writeSection("browse_opening", editor.cpc),
          "save opening with its last landing selected");
    arguments = [];
    arguments[0] = "split";
    arguments[1] = "browse_easy";
    arguments[2] = "browse_hard";
    check(editor openCJ\checkpointNetwork::split(arguments),
          "split succeeds while the confirmed last landing stays selected");
}

prepareSplitApproaches(editor)
{
    editor.login_playerID = 2;
    editor.cpc = sectionDraft("edit_opening", 1000, false);
    check(editor openCJ\checkpointNetwork::writeSection("edit_opening", editor.cpc),
          "save editable opening");
    arguments = [];
    arguments[0] = "split";
    arguments[1] = "edit_easy";
    arguments[2] = "edit_hard";
    if (!check(editor openCJ\checkpointNetwork::split(arguments), "split creates two route approaches"))
    {
        return undefined;
    }
    network = editor openCJ\checkpointNetwork::load();
    check(editor.cpc.route == "edit_easy" && network.paths.size == 2,
          "split opens the first route and persists both paths");
    check(editor openCJ\checkpointNetwork::writeSection("edit_easy", sectionDraft("edit_easy", 3000, false)),
          "save first separate approach");
    check(editor openCJ\checkpointNetwork::writeSection("edit_hard", sectionDraft("edit_hard", 4000, false)),
          "save second separate approach");
    editor openEditor("edit_easy");
    editor.cpc.draft = openCJ\checkpointCreation::_decode(row(5000, false));
    return arguments;
}

checkMergeAndSplit(editor, arguments)
{
    arguments[0] = "merge";
    if (!check(editor openCJ\checkpointNetwork::merge(arguments), "merge creates one shared continuation"))
    {
        return false;
    }
    sharedName = editor.cpc.route;
    check(editor.cpc.rows.size == 0 && editor.cpc.draft.points.size == 4,
          "merge retains the detected landing as a pending shared checkpoint");
    editor.cpc.rows[0] = openCJ\checkpointCreation::_encode(editor.cpc.draft);
    editor.cpc.rows[1] = row(5200, false);
    editor.cpc.rows[2] = row(5400, true);
    editor.cpc.selected = 0;
    editor.cpc.draft = openCJ\checkpointCreation::_decode(editor.cpc.rows[0]);
    check(editor openCJ\checkpointNetwork::writeSection(sharedName, editor.cpc),
          "save shared continuation with finish");
    arguments[0] = "split";
    if (!check(editor openCJ\checkpointNetwork::split(arguments), "split selected shared landing preserves continuation"))
    {
        return false;
    }
    network = editor openCJ\checkpointNetwork::load();
    retainedSections = network.paths["edit_easy"].sections;
    retainedTail = editor openCJ\checkpointNetwork::readSection(retainedSections[retainedSections.size - 1]);
    check(retainedTail.rows.size == 2 &&
          openCJ\checkpointCreation::_decode(retainedTail.rows[1]).finish,
          "first route retains its original finish");
    check(editor.cpc.rows.size == 0, "second route starts a new approach after the shared landing");
    editor.cpc.rows[0] = row(5100, false);
    editor.cpc.selected = 1;
    editor.cpc.draft = openCJ\checkpointCreation::_decode(row(5200, false));
    check(editor openCJ\checkpointNetwork::writeSection(editor.cpc.route, editor.cpc),
          "save an incoming approach to the existing continuation");
    return true;
}

checkRejoin(editor, arguments)
{
    arguments[0] = "merge";
    if (!check(editor openCJ\checkpointNetwork::merge(arguments), "merge rejoins the existing continuation"))
    {
        return false;
    }
    check(editor.cpc.rows.size == 2 && editor.cpc.selected == 0 &&
          openCJ\checkpointCreation::_decode(editor.cpc.rows[1]).finish,
          "rejoin preserves existing checkpoints and finish");
    check(isDefined(editor.cpc.restoreOrigin), "rejoin queues editor travel to the joining landing");
    check(publishDraft(editor), "edited network publishes its split and merged routes");
    return true;
}

checkRouteRename(editor)
{
    routeRows = openCJ\mySQL::mysqlSyncQuery("SELECT routeID FROM routes WHERE routeName='edit_hard'");
    if (!check(isDefined(routeRows) && routeRows.size == 1, "published route has a stable identity"))
    {
        return;
    }
    routeId = int(routeRows[0][0]);
    editor.route = "edit_hard";
    level.rejectNetworkActivation = true;
    level.networkActivationObserved = false;
    renamed = editor openCJ\checkpointNetwork::rename("edit_hard", "edit_steep");
    level.rejectNetworkActivation = false;
    check(renamed, "committed rename remains successful when gameplay refresh fails");
    check(level.networkActivationObserved && editor.route == "edit_hard",
          "failed rename refresh leaves player route caches on their current graph");
    editor.route = undefined;
    network = editor openCJ\checkpointNetwork::load();
    check(isDefined(network.paths["edit_steep"]) && !isDefined(network.paths["edit_hard"]),
          "renamed route is the active manifest entry");
    checkScalar("SELECT routeID FROM routes WHERE routeName='edit_steep'", routeId,
                "rename preserves route identity");
    checkScalar("SELECT COUNT(*) FROM checkpointAreas WHERE draftName='edit_steep'", 6,
                "rename preserves the route's checkpoint areas");
    oldPath = editor openCJ\checkpointNetwork::basePath() + "edit_hard";
    check(!FS_TestFile(oldPath + ".a") && !FS_TestFile(oldPath + ".b") &&
          (FS_TestFile(oldPath + ".renamed.a") || FS_TestFile(oldPath + ".renamed.b")),
          "rename retains an explicit recovery snapshot outside active draft names");
}

closeEditor()
{
    self.cpc = undefined;
}

openEditor(routeName)
{
    sectionName = self openCJ\checkpointNetwork::resolve(routeName);
    self.cpc = self openCJ\checkpointNetwork::readSection(sectionName);
    // _read returns serialized content; _start normally supplies this editor identity.
    self.cpc.route = sectionName;
    self.cpc.path = self openCJ\checkpointNetwork::basePath() + sectionName;
    self.cpc.network = self openCJ\checkpointNetwork::load();
    self.cpc.testing = false;
}

recordActivation()
{
    level.networkActivationObserved = true;
    if (isDefined(level.rejectNetworkActivation) && level.rejectNetworkActivation)
    {
        return false;
    }
    return true;
}

// Reconcile the stable route ID before changing recovery manifests after a missing COMMIT reply.
checkLostRenameReply(editor)
{
    routeRows = openCJ\mySQL::mysqlSyncQuery("SELECT routeID FROM routes WHERE routeName='edit_steep'");
    if (!check(isDefined(routeRows) && routeRows.size == 1, "rename retry fixture has a stable route ID"))
    {
        return;
    }
    routeId = int(routeRows[0][0]);
    level.hideNetworkCommitReply = true;
    check(editor openCJ\checkpointNetwork::rename("edit_steep", "edit_precise"),
          "lost rename reply reconciles the committed route identity");
    network = editor openCJ\checkpointNetwork::load();
    check(isDefined(network.paths["edit_precise"]) && !isDefined(network.paths["edit_steep"]),
          "confirmed rename keeps the matching manifest names");
    checkScalar("SELECT routeID FROM routes WHERE routeName='edit_precise'", routeId,
                "lost rename reply preserves the same route identity");
}

checkRenameRollback(editor)
{
    level.rejectNetworkCommit = true;
    check(!editor openCJ\checkpointNetwork::rename("edit_precise", "edit_aborted"),
          "uncommitted rename reports rollback");
    network = editor openCJ\checkpointNetwork::load();
    check(isDefined(network.paths["edit_precise"]) && !isDefined(network.paths["edit_aborted"]),
          "verified rollback restores the old manifest entry");
    checkScalar("SELECT COUNT(*) FROM routes WHERE routeName='edit_precise'", 1,
                "verified rollback retains the old database name");
    checkScalar("SELECT COUNT(*) FROM routes WHERE routeName='edit_aborted'", 0,
                "verified rollback does not create a destination route");
}

checkUnresolvedRename(editor)
{
    level.hideNetworkCommitReply = true;
    level.hideRenameLookup = true;
    check(!editor openCJ\checkpointNetwork::rename("edit_precise", "edit_uncertain"),
          "unavailable identity lookup leaves rename outcome unconfirmed");
    check(isSubStr(editor.cpc.status, "confirm"), "unconfirmed rename asks for published-name verification");
    network = editor openCJ\checkpointNetwork::load();
    check(isDefined(network.paths["edit_uncertain"]) && !isDefined(network.paths["edit_precise"]),
          "unknown outcome does not falsely restore old manifest names");
    checkScalar("SELECT COUNT(*) FROM routes WHERE routeName='edit_uncertain'", 1,
                "unknown reply does not undo an already committed rename");
    oldPath = editor openCJ\checkpointNetwork::basePath() + "edit_precise";
    newPath = editor openCJ\checkpointNetwork::basePath() + "edit_uncertain";
    check(FS_TestFile(oldPath + ".a") || FS_TestFile(oldPath + ".b"),
          "unconfirmed rename retains original draft files");
    check(FS_TestFile(newPath + ".a") || FS_TestFile(newPath + ".b"),
          "unconfirmed rename retains destination draft files");
}

checkMissingMergeOpening(editor)
{
    priorSection = editor openCJ\checkpointNetwork::readSection("net_a");
    editor.cpc = sectionDraft("net_a", 1600, false);
    editor.cpc.revision = priorSection.revision;
    check(editor openCJ\checkpointNetwork::writeSection("net_a", editor.cpc),
          "prepare incoming section without a finish");
    priorSection = editor openCJ\checkpointNetwork::readSection("net_b");
    replacement = sectionDraft("net_b", 2000, false);
    replacement.revision = priorSection.revision;
    check(editor openCJ\checkpointNetwork::writeSection("net_b", replacement),
          "prepare second incoming section without a finish");
    arguments = [];
    arguments[0] = "merge";
    arguments[1] = "net_a";
    arguments[2] = "net_b";
    editor.cpc.draft = openCJ\checkpointCreation::_decode(row(2400, false));
    check(!editor openCJ\checkpointNetwork::merge(arguments), "new merge rejects a missing opening");
    check(editor.cpc.draft.points.size == 4, "rejected new merge retains detected geometry");
    editor.cpc.draft = openCJ\checkpointCreation::_decode(row(2000, false));
    check(!editor openCJ\checkpointNetwork::merge(arguments), "existing-section merge rejects a missing opening");
    check(editor.cpc.draft.points.size == 4, "rejected existing merge retains detected geometry");
}

checkDamagedRenameDestination(editor)
{
    targetPath = editor openCJ\checkpointNetwork::basePath() + "damaged_rename";
    check(writeText(targetPath + ".a", "damaged destination a") &&
          writeText(targetPath + ".b", "damaged destination b"), "prepare unreadable rename destination");
    check(!editor openCJ\checkpointNetwork::rename("edit_uncertain", "damaged_rename"),
          "rename refuses an occupied unreadable destination");
    checkScalar("SELECT COUNT(*) FROM routes WHERE routeName='edit_uncertain'", 1,
                "rejected rename leaves the source database name");
    checkScalar("SELECT COUNT(*) FROM routes WHERE routeName='damaged_rename'", 0,
                "rejected rename does not publish the unreadable destination");
}

checkFailedMerge(editor, arguments, failedPath, scenario)
{
    network = editor openCJ\checkpointNetwork::load();
    sharedName = "shared_" + (network.revision + 1);
    pendingCheckpoint = editor.cpc.draft;
    level.rejectDraftWritePath = failedPath;
    merged = editor openCJ\checkpointNetwork::merge(arguments);
    level.rejectDraftWritePath = undefined;
    check(!merged, scenario + " failure rejects merge");
    check(openCJ\checkpointCreation::_encode(editor.cpc.draft) ==
          openCJ\checkpointCreation::_encode(pendingCheckpoint),
          scenario + " failure keeps pending geometry in the editor");
    retained = editor openCJ\checkpointNetwork::readSection(sharedName);
    check(isDefined(retained) && retained.draft.points.size == 4,
          scenario + " failure keeps the prepared shared recovery draft");
    recoveredNetwork = editor openCJ\checkpointNetwork::load();
    check(recoveredNetwork.revision == network.revision,
          scenario + " failure keeps the prior manifest revision");
    if (failedPath == editor openCJ\checkpointNetwork::basePath() + "network")
    {
        savedApproach = editor openCJ\checkpointNetwork::readSection(editor.cpc.route);
        check(savedApproach.draft.points.size == 4,
              "manifest failure restores the saved pending approach");
    }
    // Reset only this synthetic scenario so the following normal merge can reuse its name.
    editor.cpc.draft = pendingCheckpoint;
    editor openCJ\checkpointNetwork::writeSection(editor.cpc.route, editor.cpc);
    sharedPath = editor openCJ\checkpointNetwork::basePath() + sharedName;
    if (FS_TestFile(sharedPath + ".a"))
    {
        FS_Remove(sharedPath + ".a");
    }
    if (FS_TestFile(sharedPath + ".b"))
    {
        FS_Remove(sharedPath + ".b");
    }
}

draftFileOpen(path, mode)
{
    if(mode == "write" && isDefined(level.rejectDraftWritePath) &&
       (path == level.rejectDraftWritePath + ".a" || path == level.rejectDraftWritePath + ".b"))
    {
        return 0;
    }
    return FS_FOpen(path, mode);
}
