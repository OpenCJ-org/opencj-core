#include openCJ\util;

// A route is an ordered list of section drafts. Merges reference one shared
// section file; they never copy its edits into several competing drafts.
basePath()
{
    return "checkpoints/drafts/" + self openCJ\login::getPlayerID() + "_" + getCvar("mapname") +
           "_";
}

readSection(sectionName)
{
    sectionPath = self basePath() + sectionName;
    snapshotA = openCJ\checkpointCreation::_read(sectionPath + ".a", sectionName);
    snapshotB = openCJ\checkpointCreation::_read(sectionPath + ".b", sectionName);
    if (isDefined(snapshotB) && (!isDefined(snapshotA) || snapshotB.revision > snapshotA.revision))
    {
        snapshotA = snapshotB;
    }
    return snapshotA;
}

// Own the file handle here so every parse failure closes it in one place.
readNetworkFile(filePath)
{
    file = FS_FOpen(filePath, "read");
    if (!file)
    {
        return undefined;
    }
    network = readNetworkContents(file);
    FS_FClose(file);
    return network;
}

// The caller owns the open file; only a complete header, paths and END record are accepted.
readNetworkContents(file)
{
    line = FS_ReadLine(file);
    if (!isDefined(line))
    {
        return undefined;
    }
    header = strTok(line, " ");
    if (header.size != 4 || header[0] != "CPN1" || !isValidInt(header[1]) ||
       !isValidInt(header[3]) || !openCJ\checkpointCreation::_validName(header[2]))
    {
        return undefined;
    }
    network = spawnStruct();
    network.revision = int(header[1]);
    if (network.revision < 0)
    {
        return undefined;
    }
    network.root = header[2];
    network.paths = [];
    minimumRouteCount = 2;
    maximumRouteCount = 16;
    routeCount = int(header[3]);
    if (routeCount < minimumRouteCount || routeCount > maximumRouteCount)
    {
        return undefined;
    }
    for (i = 0; i < routeCount; i++)
    {
        line = FS_ReadLine(file);
        if (!isDefined(line))
        {
            return undefined;
        }
        fields = strTok(line, " ");
        if (fields.size != 3 || !openCJ\checkpointCreation::_validName(fields[0]) ||
           !isDefined(openCJ\checkpointCreation::routeRGB(fields[1])))
        {
            return undefined;
        }
        routePath = spawnStruct();
        routePath.hex = fields[1];
        routePath.sections = strTok(fields[2], ",");
        minimumSectionCount = 2;
        maximumSectionCount = 64;
        if (routePath.sections.size < minimumSectionCount ||
           routePath.sections.size > maximumSectionCount || routePath.sections[0] != network.root ||
           isDefined(network.paths[fields[0]]))
        {
            return undefined;
        }
        for (j = 0; j < routePath.sections.size; j++)
        {
            if (!openCJ\checkpointCreation::_validName(routePath.sections[j]))
            {
                return undefined;
            }
        }
        network.paths[fields[0]] = routePath;
    }
    line = FS_ReadLine(file);
    if (!isDefined(line) || line != "END " + network.revision)
    {
        return undefined;
    }
    return network;
}

load()
{
    if (!isDefined(self.login_playerID))
    {
        return undefined;
    }
    manifestBasePath = self basePath() + "network";
    snapshotA = readNetworkFile(manifestBasePath + ".a");
    snapshotB = readNetworkFile(manifestBasePath + ".b");
    if (isDefined(snapshotB) && (!isDefined(snapshotA) || snapshotB.revision > snapshotA.revision))
    {
        return snapshotB;
    }
    return snapshotA;
}

// Alternate complete network snapshots; advance the revision only after every write succeeds.
save(network)
{
    minimumRouteCount = 2;
    maximumRouteCount = 16;
    minimumSectionCount = 2;
    maximumSectionCount = 64;
    routeNames = getArrayKeys(network.paths);
    if (routeNames.size < minimumRouteCount || routeNames.size > maximumRouteCount)
    {
        return false;
    }
    for (i = 0; i < routeNames.size; i++)
    {
        sections = network.paths[routeNames[i]].sections;
        if (sections.size < minimumSectionCount || sections.size > maximumSectionCount ||
           sections[0] != network.root)
        {
            return false;
        }
    }
    revision = network.revision + 1;
    suffix = ".a";
    if (revision % 2)
    {
        suffix = ".b";
    }
    file = FS_FOpen(self basePath() + "network" + suffix, "write");
    if (!file)
    {
        return false;
    }
    routeNames = getArrayKeys(network.paths);
    written = FS_WriteLine(file, "CPN1 " + revision + " " + network.root + " " + routeNames.size);
    for (i = 0; i < routeNames.size; i++)
    {
        routePath = network.paths[routeNames[i]];
        encodedSections = routePath.sections[0];
        for (j = 1; j < routePath.sections.size; j++)
        {
            encodedSections += "," + routePath.sections[j];
        }
        if (!FS_WriteLine(file, routeNames[i] + " " + routePath.hex + " " + encodedSections))
        {
            written = false;
        }
    }
    if (!FS_WriteLine(file, "END " + revision))
    {
        written = false;
    }
    FS_FClose(file);
    if (written)
    {
        network.revision = revision;
    }
    return written;
}

members(network, sectionName)
{
    routeNames = [];
    allRouteNames = getArrayKeys(network.paths);
    for (i = 0; i < allRouteNames.size; i++)
    {
        for (j = 0; j < network.paths[allRouteNames[i]].sections.size; j++)
        {
            if (network.paths[allRouteNames[i]].sections[j] == sectionName)
            {
                routeNames[routeNames.size] = allRouteNames[i];
                break;
            }
        }
    }
    return routeNames;
}

label(routeNames)
{
    routeLabel = "";
    for (i = 0; i < routeNames.size; i++)
    {
        if (i)
        {
            routeLabel += " + ";
        }
        routeLabel += routeNames[i];
    }
    return routeLabel;
}

// Called after the prior editor was saved/closed.
resolve(routeOrSectionName)
{
    network = self load();
    if (!isDefined(network))
    {
        manifestBasePath = self basePath() + "network";
        if (FS_TestFile(manifestBasePath + ".a") || FS_TestFile(manifestBasePath + ".b"))
        {
            return undefined;
        }
        return routeOrSectionName;
    }
    if (!isDefined(network.paths[routeOrSectionName]))
    {
        return routeOrSectionName;
    }
    sections = network.paths[routeOrSectionName].sections;
    return sections[sections.size - 1];
}

// Attach route membership, color and the prior section's travel destination to the editor.
opened()
{
    network = self load();
    if (!isDefined(network))
    {
        return;
    }
    routeNames = members(network, self.cpc.route);
    if (!routeNames.size)
    {
        return;
    }
    if (routeNames.size == 1 && network.paths[routeNames[0]].hex != self.cpc.routeHex)
    {
        network.paths[routeNames[0]].hex = self.cpc.routeHex;
        if (!self save(network))
        {
            self.cpc.status = "Could not save route color to network";
        }
    }
    self.cpc.network = network;
    self.cpc.displayRoutes = label(routeNames);
    if (routeNames.size > 1)
    {
        self.cpc.displayRoutes += " (shared)";
    }
    if (!isDefined(self.cpc.restoreOrigin))
    {
        sections = network.paths[routeNames[0]].sections;
        for (i = 1; i < sections.size; i++)
        {
            if (sections[i] == self.cpc.route)
            {
                previousSection = self readSection(sections[i - 1]);
                if (isDefined(previousSection))
                {
                    self.cpc.restoreOrigin =
                        openCJ\checkpointCreation::restoreOrigin(previousSection);
                }
                break;
            }
        }
    }
}

fail(message)
{
    self.cpc.status = message;
    self sendLocalChatMessage(message, true);
    return false;
}

newSection(sectionName, routeColor, pendingCheckpoint)
{
    // An unreadable snapshot still belongs to an existing draft and may be recoverable.
    sectionPath = self basePath() + sectionName;
    if (FS_TestFile(sectionPath + ".a") || FS_TestFile(sectionPath + ".b"))
    {
        return false;
    }
    activeDraft = self.cpc;
    draft = spawnStruct();
    draft.route = sectionName;
    draft.routeHex = routeColor;
    draft.path = self basePath() + sectionName;
    draft.rows = [];
    draft.selected = 0;
    draft.revision = 0;
    draft.draft = openCJ\checkpointCreation::_empty();
    if (isDefined(pendingCheckpoint))
    {
        draft.draft = pendingCheckpoint;
    }
    self.cpc = draft;
    saved = self openCJ\checkpointCreation::_save();
    self.cpc = activeDraft;
    return saved;
}

namesValid(commandArguments)
{
    minimumRouteNames = 2;
    maximumRouteNames = 16;
    // The first token is the split/merge command; the remaining tokens are route names.
    if (commandArguments.size < minimumRouteNames + 1 ||
       commandArguments.size > maximumRouteNames + 1)
    {
        return false;
    }
    for (i = 1; i < commandArguments.size; i++)
    {
        if (!openCJ\checkpointCreation::_validName(commandArguments[i]))
        {
            return false;
        }
        for (j = 1; j < i; j++)
        {
            if (commandArguments[i] == commandArguments[j])
            {
                return false;
            }
        }
    }
    return true;
}

// Save new approaches after a shared landing, then reopen the requested route.
split(commandArguments)
{
    if (!namesValid(commandArguments))
    {
        return self fail("Use !cpc split easy hard [more route names]");
    }
    network = self load();
    if (isDefined(network) && self.cpc.selected < self.cpc.rows.size)
    {
        return self splitExisting(commandArguments, network);
    }
    // A confirmed landing can stay selected; only an unapplied edit blocks the split.
    if (self.cpc.rows.size == 0 || pendingEdit(self.cpc))
    {
        return self fail("Confirm the last shared landing before splitting.");
    }
    lastCheckpoint = openCJ\checkpointCreation::_decode(self.cpc.rows[self.cpc.rows.size - 1]);
    if (lastCheckpoint.finish)
    {
        return self fail("A Finish cannot split. Unmark it first.");
    }
    if (!self openCJ\checkpointCreation::_save())
    {
        return false;
    }
    network = self load();
    isNewNetwork = !isDefined(network);
    network = self prepareSplitNetwork(commandArguments, network);
    if (!isDefined(network))
    {
        return false;
    }
    if (!self appendSplitSections(commandArguments, network, isNewNetwork))
    {
        return false;
    }
    if (!self save(network))
    {
        return self fail("Network save failed; section drafts retained.");
    }
    self openCJ\checkpointCreation::_close();
    self openCJ\checkpointCreation::_start(commandArguments[1]);
    self sendLocalChatMessage(
        "Split saved. Editing " + commandArguments[1] + "; !cpc open " + commandArguments[2] +
        " opens the other approach. Detect the common landing, then !cpc merge " +
        labelCommand(commandArguments) + ".");
    return true;
}

// Validate all requested routes before creating any new section files.
prepareSplitNetwork(commandArguments, network)
{
    isNewNetwork = !isDefined(network);
    if (isNewNetwork)
    {
        if (isDefined(self.cpc.sharedRoute))
        {
            self fail(
                "Legacy branch draft: finish or migrate it before creating a network.");
            return undefined;
        }
        network = spawnStruct();
        network.root = self.cpc.route;
        network.revision = 0;
        network.paths = [];
        for (i = 1; i < commandArguments.size; i++)
        {
            if (commandArguments[i] == network.root ||
               isDefined(self readSection(commandArguments[i])))
            {
                self fail("A requested name already has a draft; nothing changed.");
                return undefined;
            }
        }
    }
    else
    {
        routeOwners = members(network, self.cpc.route);
        if (routeOwners.size != commandArguments.size - 1)
        {
            self fail("List all routes sharing this section when splitting.");
            return undefined;
        }
        for (i = 1; i < commandArguments.size; i++)
        {
            if (!isDefined(network.paths[commandArguments[i]]))
            {
                self fail("A later split must use the original route names.");
                return undefined;
            }
            sections = network.paths[commandArguments[i]].sections;
            if (sections[sections.size - 1] != self.cpc.route)
            {
                self fail("Only the current end of a shared section can split.");
                return undefined;
            }
        }
    }
    return network;
}

// Prepare each branch file before the caller saves the updated manifest.
appendSplitSections(commandArguments, network, isNewNetwork)
{
    for (i = 1; i < commandArguments.size; i++)
    {
        routeName = commandArguments[i];
        sectionName = "section_" + (network.revision + 1) + "_" + i;
        if (isNewNetwork)
        {
            sectionName = routeName;
        }
        routeColor = openCJ\checkpointCreation::defaultRouteColor(routeName);
        if (!isNewNetwork)
        {
            routeColor = network.paths[routeName].hex;
        }
        if (!self newSection(sectionName, routeColor))
        {
            return self fail("Could not create section; existing network retained.");
        }
        if (isNewNetwork)
        {
            routePath = spawnStruct();
            routePath.hex = routeColor;
            routePath.sections = [];
            routePath.sections[0] = network.root;
            network.paths[routeName] = routePath;
        }
        routePath = network.paths[routeName];
        routePath.sections[routePath.sections.size] = sectionName;
    }
    return true;
}

labelCommand(commandArguments)
{
    routeArguments = commandArguments[1];
    for(i = 2; i < commandArguments.size; i++)
    {
        routeArguments += " " + commandArguments[i];
    }
    return routeArguments;
}

// Save one shared continuation after complete incoming approaches.
merge(commandArguments)
{
    if (!namesValid(commandArguments))
    {
        return self fail("Use !cpc merge easy hard [more route names]");
    }
    network = self load();
    if (!isDefined(network))
    {
        return self fail("Split the shared opening into routes first.");
    }
    openingDraft = self readSection(network.root);
    if (!isDefined(openingDraft) || openingDraft.rows.size == 0)
    {
        return self fail("Shared opening cannot be read; merge unchanged.");
    }
    self checkOverlap(true);
    if (isDefined(self.cpc.overlapSection))
    {
        return self mergeExisting(commandArguments, network, openingDraft);
    }
    if (self.cpc.selected != self.cpc.rows.size ||
       openCJ\checkpointMoving::valid(self.cpc.draft) != "")
    {
        return self fail(
            "Detect the first common landing without confirming it, then !cpc merge easy hard.");
    }
    if (!self validateMergeApproaches(commandArguments, network))
    {
        return false;
    }
    sharedSectionName = "shared_" + (network.revision + 1);
    if (!self newSection(sharedSectionName, openingDraft.routeHex, self.cpc.draft))
    {
        return self fail("Could not save the common landing; merge unchanged.");
    }
    for (i = 1; i < commandArguments.size; i++)
    {
        routePath = network.paths[commandArguments[i]];
        routePath.sections[routePath.sections.size] = sharedSectionName;
    }
    if (!self saveMerge(network))
    {
        return false;
    }
    self openCJ\checkpointCreation::_close();
    self openCJ\checkpointCreation::_start(sharedSectionName);
    self sendLocalChatMessage(
        "Merged " + labelCommand(commandArguments) +
        ". Confirm this common landing and continue once for all routes. Use !cpc split " +
        labelCommand(commandArguments) + " if they separate again.");
    return true;
}

// Save the approach without duplicating its joining checkpoint in the shared section.
// Until the manifest succeeds, keep the pending edit recoverable in its original approach.
saveMerge(network)
{
    pendingCheckpoint = self.cpc.draft;
    self.cpc.draft = openCJ\checkpointCreation::_empty();
    if (!self openCJ\checkpointCreation::_save())
    {
        self.cpc.draft = pendingCheckpoint;
        return false;
    }
    if (self save(network))
    {
        return true;
    }

    self.cpc.draft = pendingCheckpoint;
    if (!self openCJ\checkpointCreation::_save())
    {
        return self fail(
            "Merge failed; pending edit remains in memory. Retry !cpc save; shared draft retained.");
    }
    return self fail("Could not save merge; original paths and pending edit retained.");
}

// Every route sharing an incoming approach must participate, with no unfinished separate landing.
validateMergeApproaches(commandArguments, network)
{
    includesActiveSection = false;
    for (i = 1; i < commandArguments.size; i++)
    {
        if (!isDefined(network.paths[commandArguments[i]]))
        {
            return self fail("Unknown route " + commandArguments[i]);
        }
        sectionNames = network.paths[commandArguments[i]].sections;
        lastSectionName = sectionNames[sectionNames.size - 1];
        routeOwners = members(network, lastSectionName);
        for (j = 0; j < routeOwners.size; j++)
        {
            if (!hasName(commandArguments, routeOwners[j]))
            {
                return self fail("Include every route already sharing an incoming section.");
            }
        }
        sectionDraft = self readSection(lastSectionName);
        if (lastSectionName == self.cpc.route)
        {
            sectionDraft = self.cpc;
            includesActiveSection = true;
        }
        if (!isDefined(sectionDraft) || sectionDraft.rows.size == 0)
        {
            return self fail("Checkpoint " + commandArguments[i] +
                             " up to its last separate landing first.");
        }
        lastCheckpoint =
            openCJ\checkpointCreation::_decode(sectionDraft.rows[sectionDraft.rows.size - 1]);
        if (lastCheckpoint.finish)
        {
            return self fail(commandArguments[i] +
                             " ends in a Finish; remove that flag before merging.");
        }
        if (lastSectionName != self.cpc.route &&
           (sectionDraft.draft.points.size || sectionDraft.draft.alternatives.size))
        {
            return self fail("Confirm or discard the pending selection on " + commandArguments[i] +
                             " first.");
        }
    }
    if (!includesActiveSection)
    {
        return self fail("The route being edited must be included in the merge.");
    }
    return true;
}

// Validate every saved section before the transaction, then publish all routes together.
// The caller holds the editor operation, which keeps other editor code away while
// writeNetworkRoutes points self.cpc at each route's draft and waits for SQL.
publish()
{
    network = self load();
    if(!isDefined(network))
    {
        return self fail("Network draft cannot be read.");
    }
    routeDrafts = self prepareRouteDrafts(network);
    if(!isDefined(routeDrafts))
    {
        return false;
    }
    if(!self openCJ\checkpointOperation::openTransaction())
    {
        return self fail("Database busy; cannot begin network publication.");
    }
    errorMessage = self writeNetworkRoutes(routeDrafts);
    if(errorMessage == "")
    {
        errorMessage = self writeSectionColors(network);
    }
    if(errorMessage == "" && !isDefined(self openCJ\checkpointOperation::query(
           "CALL rebuildCheckpointRoutes(" + openCJ\mapID::getMapID() + ")")))
    {
        errorMessage = "Cannot rebuild route membership";
    }
    if(errorMessage != "")
    {
        self openCJ\checkpointOperation::rollback();
        return self fail("Network not published: " + errorMessage);
    }
    // A retry compares the saved graph; a lost reply does not prove it was rolled back.
    if(!self openCJ\checkpointPublish::commitPublication(
           "Cannot confirm network commit; drafts retained. Check the published routes."))
    {
        return self fail(self.cpc.status);
    }
    self.cpc.publishedLabel = label(getArrayKeys(network.paths));
    return true;
}

// Return complete logical routes without replacing the player's active section.
prepareRouteDrafts(network)
{
    openingDraft = self readSection(network.root);
    if(!isDefined(openingDraft) || openingDraft.rows.size == 0)
    {
        self fail("Complete the shared opening before finalizing the network.");
        return undefined;
    }
    routeNames = getArrayKeys(network.paths);
    routeDrafts = [];
    for(i = 0; i < routeNames.size; i++)
    {
        routeDraft = self flattenRoute(network, routeNames[i], openingDraft);
        if(!isDefined(routeDraft))
        {
            return undefined;
        }
        routeDrafts[i] = routeDraft;
    }
    return routeDrafts;
}

// Retain each row's section name while building the branch publisher's sequential input.
flattenRoute(network, routeName, openingDraft)
{
    routePath = network.paths[routeName];
    routeDraft = spawnStruct();
    routeDraft.route = routeName;
    routeDraft.routeHex = routePath.hex;
    routeDraft.sharedRoute = network.root;
    routeDraft.sharedHex = openingDraft.routeHex;
    routeDraft.sharedCount = openingDraft.rows.size;
    routeDraft.rows = [];
    routeDraft.sections = [];
    routeDraft.draft = openCJ\checkpointCreation::_empty();
    for(i = 0; i < routePath.sections.size; i++)
    {
        sectionName = routePath.sections[i];
        sectionDraft = self readSection(sectionName);
        if(!isDefined(sectionDraft) || sectionDraft.rows.size == 0)
        {
            self fail("Complete section " + sectionName + " before finalizing the network.");
            return undefined;
        }
        if(pendingEdit(sectionDraft))
        {
            self fail("Confirm the pending area in " + sectionName + " first.");
            return undefined;
        }
        for(j = 0; j < sectionDraft.rows.size; j++)
        {
            routeDraft.sections[routeDraft.rows.size] = sectionName;
            routeDraft.rows[routeDraft.rows.size] = sectionDraft.rows[j];
        }
    }
    validationMessage = openCJ\checkpointPublish::validationError(routeDraft.rows);
    if(validationMessage != "")
    {
        self fail(routeName + ": " + validationMessage);
        return undefined;
    }
    maximumLogicalCheckpoints = 256;
    if(routeDraft.rows.size > maximumLogicalCheckpoints)
    {
        self fail(routeName + " exceeds " + maximumLogicalCheckpoints + " checkpoints.");
        return undefined;
    }
    return routeDraft;
}

// The branch publisher reads self.cpc. Restore the original section before returning any error.
writeNetworkRoutes(routeDrafts)
{
    activeDraft = self.cpc;
    errorMessage = "";
    for(i = 0; i < routeDrafts.size; i++)
    {
        self.cpc = routeDrafts[i];
        if(!self openCJ\checkpointPublish::_writeRoute())
        {
            errorMessage = self.cpc.status;
            break;
        }
        errorMessage = self assignRouteSections();
        if(errorMessage != "")
        {
            break;
        }
    }
    self.cpc = activeDraft;
    return errorMessage;
}

// After the opening, keep one logical continuation per route so records survive later merges.
assignRouteSections()
{
    entries = self openCJ\checkpointPublish::_entries();
    areaIdRows = self openCJ\checkpointOperation::query(
        "SELECT cpID FROM checkpointAreas " +
        "WHERE mapID=" + openCJ\mapID::getMapID() +
        " AND draftName=" + dbStr(self.cpc.route) + " ORDER BY ordinal");
    sharedAreaCount = 0;
    for(i = 0; i < entries.size; i++)
    {
        if(entries[i].group < self.cpc.sharedCount)
        {
            sharedAreaCount++;
        }
    }
    if(!isDefined(areaIdRows) || areaIdRows.size != entries.size - sharedAreaCount)
    {
        return "Cannot read published section IDs";
    }
    statements = [];
    for(i = sharedAreaCount; i < entries.size; i++)
    {
        sectionName = self.cpc.sections[entries[i].group];
        checkpointId = int(areaIdRows[i - sharedAreaCount][0]);
        statements[statements.size] = openCJ\checkpointOperation::statement(
            "UPDATE checkpointAreas SET sectionName=" + dbStr(sectionName) +
            " WHERE cpID=" + checkpointId,
            "Cannot assign checkpoint section");
    }
    if(!isDefined(self openCJ\checkpointOperation::batch(statements)))
    {
        return "Cannot assign checkpoint section";
    }
    return "";
}

sectionNames(network)
{
    uniqueSections = [];
    routeNames = getArrayKeys(network.paths);
    for(i = 0; i < routeNames.size; i++)
    {
        routeSections = network.paths[routeNames[i]].sections;
        for(j = 0; j < routeSections.size; j++)
        {
            uniqueSections[routeSections[j]] = true;
        }
    }
    return getArrayKeys(uniqueSections);
}

// Persist each authored section's color once, regardless of how many routes share it.
writeSectionColors(network)
{
    names = sectionNames(network);
    statements = [];
    for(i = 0; i < names.size; i++)
    {
        sectionDraft = self readSection(names[i]);
        if(!isDefined(sectionDraft))
        {
            return "Cannot read section color";
        }
        sectionColor = openCJ\checkpointCreation::routeRGB(sectionDraft.routeHex);
        if(!isDefined(sectionColor))
        {
            return "Invalid section color";
        }
        packedColor = openCJ\checkpointPublish::packRouteColor(sectionColor);
        statements[statements.size] = openCJ\checkpointOperation::statement(
            "INSERT INTO checkpointSectionColors(mapID,sectionName,colorRGB) " +
            "VALUES (" + openCJ\mapID::getMapID() + "," + dbStr(names[i]) + "," + packedColor + ") " +
            "ON DUPLICATE KEY UPDATE colorRGB=VALUES(colorRGB)",
            "Cannot save section color");
    }
    if(!isDefined(self openCJ\checkpointOperation::batch(statements)))
    {
        return "Cannot save section color";
    }
    return "";
}



// Find the first overlapping confirmed area in another authored section.
checkOverlap(quiet)
{
    self.cpc.overlap = undefined;
    self.cpc.overlapSection = undefined;
    self.cpc.overlapIndex = undefined;
    if(openCJ\checkpointMoving::valid(self.cpc.draft) != "")
    {
        return;
    }
    network = self load();
    if(!isDefined(network))
    {
        return;
    }
    authoredSections = sectionNames(network);
    for(i = 0; i < authoredSections.size; i++)
    {
        sectionName = authoredSections[i];
        if(sectionName == self.cpc.route)
        {
            continue;
        }
        sectionDraft = self readSection(sectionName);
        if(!isDefined(sectionDraft))
        {
            continue;
        }
        for(j = 0; j < sectionDraft.rows.size; j++)
        {
            candidateCheckpoint = openCJ\checkpointCreation::_decode(sectionDraft.rows[j]);
            if(!overlapsCheckpoint(self.cpc.draft, candidateCheckpoint))
            {
                continue;
            }
            self.cpc.overlap = candidateCheckpoint;
            self.cpc.overlapSection = sectionName;
            self.cpc.overlapIndex = j;
            self.cpc.status = "Overlaps " + label(members(network, sectionName)) +
                              " section " + sectionName + " #" + (j + 1);
            if(!isDefined(quiet) || !quiet)
            {
                self sendLocalChatMessage(
                    self.cpc.status +
                    ". Use !cpc merge <routes> at the first common landing; use !cpc split <routes> where they separate again. Do not confirm duplicate platforms.",
                    true);
            }
            return;
        }
    }
}

// Test primary and alternative geometry in the same order used by the editor.
overlapsCheckpoint(candidate, confirmed)
{
    if(areaOverlap(candidate, confirmed, confirmed.points))
    {
        return true;
    }
    for(i = 0; i < confirmed.alternatives.size; i++)
    {
        if(areaOverlap(candidate, confirmed, confirmed.alternatives[i]))
        {
            return true;
        }
    }
    return false;
}

// At a section boundary, show the separate incoming approaches in their colors.
drawConnections(checkpoint)
{
    if(!isDefined(self.cpc.network) || self.cpc.selected > 0 || checkpoint.points.size == 0)
    {
        return;
    }
    network = self.cpc.network;
    routeNames = members(network, self.cpc.route);
    drawnSections = [];
    for(i = 0; i < routeNames.size; i++)
    {
        previousName = previousSectionName(network.paths[routeNames[i]].sections, self.cpc.route);
        if(!isDefined(previousName) || isDefined(drawnSections[previousName]))
        {
            continue;
        }
        drawnSections[previousName] = true;
        sectionDraft = self readSection(previousName);
        if(!isDefined(sectionDraft) || sectionDraft.rows.size == 0)
        {
            continue;
        }
        previousCheckpoint = openCJ\checkpointCreation::_decode(
            sectionDraft.rows[sectionDraft.rows.size - 1]);
        connectionColor = openCJ\checkpointCreation::_vec(
                              openCJ\checkpointCreation::routeRGB(sectionDraft.routeHex)) + " 1";
        self openCJ\checkpointCreation::_outlineGroup(previousCheckpoint, connectionColor);
        self openCJ\checkpointCreation::_line(
            openCJ\checkpointCreation::_center(openCJ\checkpointMoving::points(previousCheckpoint)),
            openCJ\checkpointCreation::_center(openCJ\checkpointMoving::points(checkpoint)),
            connectionColor);
    }
}

previousSectionName(routeSections, currentSection)
{
    // The opening at index zero has no incoming section.
    for(i = 1; i < routeSections.size; i++)
    {
        if(routeSections[i] == currentSection)
        {
            return routeSections[i - 1];
        }
    }
    return undefined;
}

hasName(commandArguments, routeName)
{
    for(i = 1; i < commandArguments.size; i++)
    {
        if(commandArguments[i] == routeName)
        {
            return true;
        }
    }
    return false;
}

sectionIndex(sectionNames, sectionName)
{
    for(i = 0; i < sectionNames.size; i++)
    {
        if(sectionNames[i] == sectionName)
        {
            return i;
        }
    }
    return -1;
}

uniqueSection(network)
{
    maximumSectionNameAttempts = 1024;
    for(i = 0; i < maximumSectionNameAttempts; i++)
    {
        sectionName = "part_" + (network.revision + 1) + "_" + i;
        if(!FS_TestFile(self basePath() + sectionName + ".a") &&
           !FS_TestFile(self basePath() + sectionName + ".b"))
        {
            return sectionName;
        }
    }
    return undefined;
}

writeSection(sectionName, sectionDraft)
{
    activeDraft = self.cpc;
    sectionDraft.route = sectionName;
    sectionDraft.path = self basePath() + sectionName;
    self.cpc = sectionDraft;
    saved = self openCJ\checkpointCreation::_save();
    self.cpc = activeDraft;
    return saved;
}

// Save a new section containing the selected row range without modifying its source.
sliceSection(network, sourceSection, startRowIndex, endRowIndex, routeColor)
{
    sectionName = self uniqueSection(network);
    if(!isDefined(sectionName))
    {
        return undefined;
    }
    sectionDraft = spawnStruct();
    sectionDraft.rows = [];
    sectionDraft.routeHex = routeColor;
    sectionDraft.revision = 0;
    for(i = startRowIndex; i < endRowIndex; i++)
    {
        sectionDraft.rows[sectionDraft.rows.size] = sourceSection.rows[i];
    }
    sectionDraft.selected = sectionDraft.rows.size;
    sectionDraft.draft = openCJ\checkpointCreation::_empty();
    if(!self writeSection(sectionName, sectionDraft))
    {
        return undefined;
    }
    return sectionName;
}

// Replace references in every route while keeping all unaffected section order.
replaceSection(network, previousName, firstName, secondName)
{
    routeNames = getArrayKeys(network.paths);
    for(i = 0; i < routeNames.size; i++)
    {
        previousSections = network.paths[routeNames[i]].sections;
        replacementSections = [];
        for(j = 0; j < previousSections.size; j++)
        {
            if(previousSections[j] != previousName)
            {
                replacementSections[replacementSections.size] = previousSections[j];
                continue;
            }
            if(isDefined(firstName))
            {
                replacementSections[replacementSections.size] = firstName;
            }
            if(isDefined(secondName))
            {
                replacementSections[replacementSections.size] = secondName;
            }
        }
        network.paths[routeNames[i]].sections = replacementSections;
    }
}

// Rejoin an existing continuation while retaining its later branches and finish.
mergeExisting(commandArguments, network, openingDraft)
{
    sourceSectionName = self.cpc.route;
    targetSectionName = self.cpc.overlapSection;
    overlapIndex = self.cpc.overlapIndex;
    if(targetSectionName == network.root)
    {
        return self fail(
            "This is the shared opening, not a later merge. Select the actual joining landing.");
    }
    if(self.cpc.selected != self.cpc.rows.size || self.cpc.rows.size == 0)
    {
        return self fail("Merge from a new detected landing after your last separate checkpoint.");
    }
    mergePlan = self planExistingMerge(commandArguments, network,
                                       sourceSectionName, targetSectionName);
    if(!isDefined(mergePlan))
    {
        return false;
    }
    incomingNames = mergePlan.incomingNames;
    continuation = mergePlan.continuation;
    continuationStartIndex = mergePlan.continuationStartIndex;
    targetSection = self readSection(targetSectionName);
    if(!isDefined(targetSection) || pendingEdit(targetSection))
    {
        return self fail("Confirm or discard the existing route's pending edit before merging.");
    }
    prefixSectionName = undefined;
    if(overlapIndex > 0)
    {
        prefixSectionName =
            self sliceSection(network, targetSection, 0, overlapIndex, targetSection.routeHex);
        if(!isDefined(prefixSectionName))
        {
            return self fail("Could not save existing approach; original retained.");
        }
    }
    sharedSectionName = self sliceSection(network, targetSection, overlapIndex,
                                          targetSection.rows.size, openingDraft.routeHex);
    if(!isDefined(sharedSectionName))
    {
        return self fail("Could not save shared continuation; original retained.");
    }
    self replaceSection(network, targetSectionName, prefixSectionName, sharedSectionName);
    continuationSections = [];
    continuationSections[0] = sharedSectionName;
    for(j = continuationStartIndex + 1; j < continuation.size; j++)
    {
        continuationSections[continuationSections.size] = continuation[j];
    }
    for(i = 0; i < incomingNames.size; i++)
    {
        routePath = network.paths[incomingNames[i]];
        for(j = 0; j < continuationSections.size; j++)
        {
            routePath.sections[routePath.sections.size] = continuationSections[j];
        }
    }
    if(!self saveMerge(network))
    {
        return false;
    }
    self openCJ\checkpointCreation::_close();
    self openCJ\checkpointCreation::_start(sharedSectionName);
    self selectAndTeleport(0);
    self sendLocalChatMessage(
        "Merged " + labelCommand(commandArguments) +
        " here. Existing checkpoints and Finish are preserved. Select the last shared checkpoint and !cpc split <keep existing route> <new branch route> if they separate later.");
    return true;
}

// Validate the selected source and target owners before inspecting other incoming routes.
validateMergeOwners(commandArguments, network, sourceSectionName, targetSectionName)
{
    sourceOwners = members(network, sourceSectionName);
    targetOwners = members(network, targetSectionName);
    for(i = 0; i < sourceOwners.size; i++)
    {
        sectionNames = network.paths[sourceOwners[i]].sections;
        if(sectionNames[sectionNames.size - 1] != sourceSectionName ||
           sectionIndex(sectionNames, targetSectionName) >= 0)
        {
            return self fail(
                "Split the existing continuation first; merge from the end of a new approach.");
        }
    }
    for(i = 0; i < sourceOwners.size; i++)
    {
        if(!hasName(commandArguments, sourceOwners[i]))
        {
            return self fail("Include every route on the incoming approach.");
        }
    }
    for(i = 0; i < targetOwners.size; i++)
    {
        if(!hasName(commandArguments, targetOwners[i]))
        {
            return self fail("Include every route already using the detected landing.");
        }
    }
    return true;
}

// Select the first existing route's continuation and validate every new incoming approach.
planExistingMerge(commandArguments, network, sourceSectionName, targetSectionName)
{
    if(!self validateMergeOwners(commandArguments, network, sourceSectionName, targetSectionName))
    {
        return undefined;
    }
    incomingNames = [];
    continuationRouteName = undefined;
    for(i = 1; i < commandArguments.size; i++)
    {
        if(!isDefined(network.paths[commandArguments[i]]))
        {
            self fail("Unknown route " + commandArguments[i]);
            return undefined;
        }
        sections = network.paths[commandArguments[i]].sections;
        if(sectionIndex(sections, targetSectionName) >= 0)
        {
            if(!isDefined(continuationRouteName))
            {
                continuationRouteName = commandArguments[i];
            }
            continue;
        }
        lastSectionName = sections[sections.size - 1];
        routeOwners = members(network, lastSectionName);
        for(j = 0; j < routeOwners.size; j++)
        {
            if(!hasName(commandArguments, routeOwners[j]))
            {
                self fail("Include every route sharing an incoming approach.");
                return undefined;
            }
        }
        sectionDraft = self readSection(lastSectionName);
        if(lastSectionName == sourceSectionName)
        {
            sectionDraft = self.cpc;
        }
        if(!isDefined(sectionDraft) || !sectionDraft.rows.size)
        {
            self fail("Complete the separate approach for " + commandArguments[i] +
                             " first.");
            return undefined;
        }
        lastCheckpoint =
            openCJ\checkpointCreation::_decode(sectionDraft.rows[sectionDraft.rows.size - 1]);
        if(lastCheckpoint.finish ||
           (lastSectionName != sourceSectionName && pendingEdit(sectionDraft)))
        {
            self fail("Confirm the approach for " + commandArguments[i] +
                             " without a Finish before merging.");
            return undefined;
        }
        incomingNames[incomingNames.size] = commandArguments[i];
    }
    if(!isDefined(continuationRouteName) || !incomingNames.size)
    {
        self fail("Choose an incoming route and an existing continuation.");
        return undefined;
    }
    // The first named existing route supplies the continuation for new arrivals.
    // Other existing routes keep their own later divergences untouched.
    continuation = network.paths[continuationRouteName].sections;
    continuationStartIndex = sectionIndex(continuation, targetSectionName);
    if(mergeCreatesCycle(network, incomingNames, continuation, continuationStartIndex))
    {
        self fail("Merge would create a cycle; draft unchanged.");
        return undefined;
    }
    mergePlan = spawnStruct();
    mergePlan.incomingNames = incomingNames;
    mergePlan.continuation = continuation;
    mergePlan.continuationStartIndex = continuationStartIndex;
    return mergePlan;
}

mergeCreatesCycle(network, incomingNames, continuation, continuationStartIndex)
{
    for(i = 0; i < incomingNames.size; i++)
    {
        incomingSections = network.paths[incomingNames[i]].sections;
        for(j = continuationStartIndex; j < continuation.size; j++)
        {
            if(sectionIndex(incomingSections, continuation[j]) >= 0)
            {
                return true;
            }
        }
    }
    return false;
}

selectAndTeleport(checkpointIndex)
{
    self.cpc.selected = checkpointIndex;
    self.cpc.draft = openCJ\checkpointCreation::_decode(self.cpc.rows[checkpointIndex]);
    self.cpc.overlap = undefined;
    self.cpc.overlapSection = undefined;
    // Consume travel on the game update, replacing the draft-opening destination.
    self.cpc.restoreOrigin = openCJ\checkpointCreation::restoreOrigin(self.cpc);
    self openCJ\checkpointCreation::_save();
}

// Compare requirements and ordered geometry without depending on decimal serialization.
sameCheckpoint(firstCheckpoint, secondCheckpoint)
{
    if(!openCJ\checkpointHeight::same(firstCheckpoint, secondCheckpoint))
    {
        return false;
    }
    firstMoving = openCJ\checkpointMoving::isMoving(firstCheckpoint);
    secondMoving = openCJ\checkpointMoving::isMoving(secondCheckpoint);
    if(firstMoving != secondMoving)
    {
        return false;
    }
    // A trigger link changes contact, so linking or unlinking one is a real change.
    firstLinked = openCJ\checkpointMoving::hasEntityLink(firstCheckpoint);
    if(firstLinked != openCJ\checkpointMoving::hasEntityLink(secondCheckpoint) ||
       (firstLinked && firstCheckpoint.platformRef != secondCheckpoint.platformRef))
    {
        return false;
    }
    if(firstCheckpoint.allowEle != secondCheckpoint.allowEle ||
       firstCheckpoint.allowOldSchool != secondCheckpoint.allowOldSchool ||
       firstCheckpoint.allowSave != secondCheckpoint.allowSave ||
       firstCheckpoint.onGround != secondCheckpoint.onGround)
    {
        return false;
    }
    if(firstCheckpoint.finish != secondCheckpoint.finish ||
       firstCheckpoint.double != secondCheckpoint.double ||
       !openCJ\checkpointBounce::sameSpots(firstCheckpoint.bounceSpots, secondCheckpoint.bounceSpots))
    {
        return false;
    }
    if(firstMoving)
    {
        return firstCheckpoint.platformRef == secondCheckpoint.platformRef;
    }
    if(firstCheckpoint.alternatives.size != secondCheckpoint.alternatives.size ||
       !sameOrderedPoints(firstCheckpoint.points, secondCheckpoint.points))
    {
        return false;
    }
    for(i = 0; i < firstCheckpoint.alternatives.size; i++)
    {
        if(!sameOrderedPoints(firstCheckpoint.alternatives[i], secondCheckpoint.alternatives[i]))
        {
            return false;
        }
    }
    return true;
}

sameOrderedPoints(firstPoints, secondPoints)
{
    maximumPointDifferenceSquared = 0.0001;
    if(firstPoints.size != secondPoints.size)
    {
        return false;
    }
    for(i = 0; i < firstPoints.size; i++)
    {
        if(distanceSquared(firstPoints[i], secondPoints[i]) > maximumPointDifferenceSquared)
        {
            return false;
        }
    }
    return true;
}

// Keep the first route's continuation and give the other routes new approaches.
splitExisting(commandArguments, network)
{
    routeOwners = members(network, self.cpc.route);
    if(routeOwners.size != commandArguments.size - 1)
    {
        return self fail("List every route sharing the selected section.");
    }
    for(i = 0; i < routeOwners.size; i++)
    {
        if(!hasName(commandArguments, routeOwners[i]))
        {
            return self fail("List every route sharing the selected section.");
        }
    }
    checkpointIndex = self.cpc.selected;
    confirmedCheckpoint = openCJ\checkpointCreation::_decode(self.cpc.rows[checkpointIndex]);
    if(!sameCheckpoint(confirmedCheckpoint, self.cpc.draft))
    {
        return self fail("Confirm or undo changes to the selected checkpoint before splitting.");
    }
    if(confirmedCheckpoint.finish)
    {
        return self fail("Select the last shared landing before the Finish.");
    }
    if(self.cpc.route == network.root)
    {
        return self fail("The opening already has a split; select a later merged section.");
    }
    // First argument keeps the existing continuation; other routes receive a
    // new approach from this landing, without changing their earlier history.
    retainedRouteName = commandArguments[1];
    retainedSections = network.paths[retainedRouteName].sections;
    selectedSectionIndex = sectionIndex(retainedSections, self.cpc.route);
    if(selectedSectionIndex < 0)
    {
        return self fail("The retained route does not use this section.");
    }
    prefixSectionName =
        self sliceSection(network, self.cpc, 0, checkpointIndex + 1, self.cpc.routeHex);
    if(!isDefined(prefixSectionName))
    {
        return self fail("Could not save split boundary; original retained.");
    }
    suffixSectionName = undefined;
    if(checkpointIndex + 1 < self.cpc.rows.size)
    {
        suffixSectionName =
            self sliceSection(network, self.cpc, checkpointIndex + 1, self.cpc.rows.size,
                              network.paths[retainedRouteName].hex);
        if(!isDefined(suffixSectionName))
        {
            return self fail("Could not preserve existing continuation; original retained.");
        }
    }
    previousSectionName = self.cpc.route;
    self replaceSection(network, previousSectionName, prefixSectionName, suffixSectionName);
    if(!isDefined(suffixSectionName) && selectedSectionIndex == retainedSections.size - 1)
    {
        branchSectionName = self uniqueSection(network);
        if(!isDefined(branchSectionName) ||
           !self newSection(branchSectionName, network.paths[retainedRouteName].hex))
        {
            return self fail("Could not create retained route's new section.");
        }
        routePath = network.paths[retainedRouteName];
        routePath.sections[routePath.sections.size] = branchSectionName;
    }
    for(i = 2; i < commandArguments.size; i++)
    {
        routeName = commandArguments[i];
        previousSections = network.paths[routeName].sections;
        splitSectionIndex = sectionIndex(previousSections, prefixSectionName);
        branchSectionName = self uniqueSection(network);
        if(!isDefined(branchSectionName) ||
           !self newSection(branchSectionName, network.paths[routeName].hex))
        {
            return self fail("Could not create branch; original network retained.");
        }
        replacementSections = [];
        for(j = 0; j <= splitSectionIndex; j++)
        {
            replacementSections[replacementSections.size] = previousSections[j];
        }
        replacementSections[replacementSections.size] = branchSectionName;
        network.paths[routeName].sections = replacementSections;
    }
    if(!self save(network))
    {
        return self fail("Could not save split; original network retained.");
    }
    self openCJ\checkpointCreation::_close();
    self openCJ\checkpointCreation::_start(commandArguments[2]);
    self sendLocalChatMessage(
        "Split saved: " + retainedRouteName + " keeps its existing continuation. Editing " +
        commandArguments[2] +
        " from the selected landing; other branches can rejoin using !cpc merge.");
    return true;
}

pendingEdit(sectionDraft)
{
    if(isDefined(sectionDraft.insertAfter))
    {
        return true;
    }
    if(sectionDraft.selected >= sectionDraft.rows.size)
    {
        return sectionDraft.draft.points.size > 0 || sectionDraft.draft.alternatives.size > 0;
    }
    // An empty replacement of an existing checkpoint is still an unapplied edit.
    return !sameCheckpoint(sectionDraft.draft, openCJ\checkpointCreation::_decode(
                                                   sectionDraft.rows[sectionDraft.selected]));
}

// Rename a route or section. The editor operation is held while SQL replies are pending.
rename(previousName, newName)
{
    // An endon in a helper ends only that helper and returns to its caller, so the
    // operation's own frame ends it on disconnect. checkpointOperation::onDisconnect
    // has already restored the draft and released the transaction.
    self endon("disconnect");
    if(!self openCJ\checkpointOperation::begin())
    {
        return false;
    }
    renamed = self renameDraftAndRoute(previousName, newName);
    self openCJ\checkpointOperation::end();
    return renamed;
}

// Prepare renamed draft copies before changing the manifest and published names.
renameDraftAndRoute(previousName, newName)
{
    if(!openCJ\checkpointCreation::_validName(previousName) ||
       !openCJ\checkpointCreation::_validName(newName) || previousName == newName ||
       newName == "network")
    {
        return self fail("Use !cpc rename <currentName> <newName> with distinct route names.");
    }
    if(!self openCJ\checkpointCreation::_save())
    {
        return false;
    }
    network = self load();
    previousNetwork = self load();
    previousSection = self readSection(previousName);
    targetPath = self basePath() + newName;
    renamesRoute = isDefined(network) && isDefined(network.paths[previousName]);
    if(!isDefined(previousSection) && !renamesRoute)
    {
        return self fail("No route or section named " + previousName);
    }
    // Unreadable snapshots are occupied recovery files, not available destination names.
    if(FS_TestFile(targetPath + ".a") || FS_TestFile(targetPath + ".b") ||
       (isDefined(network) && isDefined(network.paths[newName])))
    {
        return self fail("The new name is already used; nothing overwritten.");
    }
    if(isDefined(previousSection) && isDefined(previousSection.sharedRoute))
    {
        return self fail(
            "Rename legacy branches after converting their shared-opening references.");
    }
    mapID = openCJ\mapID::getMapID();
    // An early check avoids writing draft copies. If another editor publishes this name
    // before the rename commits, the routes table's unique name rejects the rename.
    collisionRows =
        self openCJ\mySQL::mysqlAsyncRead("SELECT cpID FROM checkpointAreas WHERE mapID=" + mapID +
                                          " AND draftName=" + dbStr(newName) +
                                          " UNION SELECT routeID FROM routes WHERE mapID=" + mapID +
                                          " AND routeName=" + dbStr(newName) + " LIMIT 1");
    if(!isDefined(collisionRows) || collisionRows.size)
    {
        return self fail("That name is already published; nothing overwritten.");
    }
    if(isDefined(previousSection))
    {
        if(!self writeSection(newName, previousSection))
        {
            return self fail("Could not save renamed draft; original retained.");
        }
        if(isDefined(network))
        {
            self replaceSection(network, previousName, newName, undefined);
            if(network.root == previousName)
            {
                network.root = newName;
            }
        }
    }
    if(renamesRoute)
    {
        network.paths[newName] = network.paths[previousName];
        network.paths[previousName] = undefined;
    }
    if(!self publishRename(mapID, previousName, newName, network, previousNetwork))
    {
        return false;
    }
    self archiveRenamedDraft(previousSection, previousName);
    activeSectionName = self.cpc.route;
    if(activeSectionName == previousName)
    {
        activeSectionName = newName;
    }
    self openCJ\checkpointCreation::_close();
    refreshed = self openCJ\checkpointPublish::activate();
    self openCJ\checkpointCreation::_start(activeSectionName);
    if(!refreshed)
    {
        self sendLocalChatMessage(
            "Rename saved, but gameplay refresh failed. Retry !cpc finalize to refresh the routes.",
            true);
        return true;
    }
    refreshRenamedRoute(previousName, newName);
    self sendLocalChatMessage(
        "Renamed " + previousName + " to " + newName +
        ". Colors, checkpoint IDs and records retained; separately named branches are unchanged.");
    return true;
}

// Keep the manifest and SQL rename together, and settle uncertain replies before restoring names.
publishRename(mapID, previousName, newName, network, previousNetwork)
{
    if(!self openCJ\checkpointOperation::openTransaction())
    {
        return self fail("Database busy; cannot begin rename. Original retained.");
    }
    renameFailure = "Rename failed; existing database records unchanged. New draft copy retained.";
    statements = [];
    statements[0] = openCJ\checkpointOperation::statement(
        "SELECT mapID FROM mapids WHERE mapID=" + mapID + " FOR UPDATE", renameFailure);
    // Read identity after the map lock, before any rename updates.
    statements[1] = openCJ\checkpointOperation::statement(
        "SELECT routeID FROM routes " +
        "WHERE mapID=" + mapID + " AND routeName=" + dbStr(previousName),
        "Cannot read route identity; original names retained.");
    statements[2] = openCJ\checkpointOperation::statement(
        "UPDATE checkpointAreas SET draftName=" + dbStr(newName) +
        " WHERE mapID=" + mapID + " AND draftName=" + dbStr(previousName), renameFailure);
    statements[3] = openCJ\checkpointOperation::statement(
        "UPDATE routes SET routeName=" + dbStr(newName) + " WHERE mapID=" + mapID +
        " AND routeName=" + dbStr(previousName), renameFailure);
    statements[4] = openCJ\checkpointOperation::statement(
        "UPDATE checkpointAreas SET sectionName=" + dbStr(newName) +
        " WHERE mapID=" + mapID + " AND sectionName=" + dbStr(previousName), renameFailure);
    statements[5] = openCJ\checkpointOperation::statement(
        "UPDATE checkpointSectionColors SET sectionName=" + dbStr(newName) +
        " WHERE mapID=" + mapID + " AND sectionName=" + dbStr(previousName), renameFailure);
    rowsets = self openCJ\checkpointOperation::batch(statements);
    if(!isDefined(rowsets))
    {
        self openCJ\checkpointOperation::rollback();
        return self fail(self.cpc.status);
    }
    renamedRouteId = undefined;
    routeRows = rowsets[1];
    if(routeRows.size == 1)
    {
        renamedRouteId = int(routeRows[0][0]);
    }
    if(isDefined(network) && !self save(network))
    {
        self openCJ\checkpointOperation::rollback();
        return self fail("Cannot save renamed network; original retained.");
    }
    commitOutcome = self openCJ\checkpointOperation::commit();
    if(commitOutcome != level.sqlConstants.outcomeOK)
    {
        // Only a lost reply leaves the result open; other failures were rolled back.
        outcome = "rolled_back";
        if(commitOutcome == level.sqlConstants.outcomeUnknown)
        {
            outcome = self renameCommitOutcome(renamedRouteId, previousName, newName);
        }
        if(outcome == "rolled_back")
        {
            if(isDefined(previousNetwork))
            {
                previousNetwork.revision = network.revision;
                if(!self save(previousNetwork))
                {
                    return self fail(
                        "Database rename rolled back; manifest recovery failed. Both draft names retained.");
                }
            }
            return self fail("Database rename rolled back; original names retained.");
        }
        if(outcome != "committed")
        {
            // Keep both draft copies and both manifest slots when identity cannot settle the write.
            return self fail(
                "Cannot confirm rename; recovery drafts retained. Check published names before retrying.");
        }
    }
    return true;
}

// Delete active old filenames only after their recovery snapshot was saved.
archiveRenamedDraft(previousSection, previousName)
{
    // Keep an explicit recovery snapshot outside the active draft names.
    if(isDefined(previousSection))
    {
        activeDraft = self.cpc;
        previousSection.route = previousName;
        previousSection.path = self basePath() + previousName + ".renamed";
        self.cpc = previousSection;
        backupSaved = self openCJ\checkpointCreation::_save();
        self.cpc = activeDraft;
        if(backupSaved)
        {
            if(FS_TestFile(self basePath() + previousName + ".a"))
            {
                FS_Remove(self basePath() + previousName + ".a");
            }
            if(FS_TestFile(self basePath() + previousName + ".b"))
            {
                FS_Remove(self basePath() + previousName + ".b");
            }
        }
    }

}

// A named route has a stable ID even after its public name changes. Section-only
// renames or an unavailable connection cannot be settled by this lookup.
renameCommitOutcome(routeId, previousName, newName)
{
    if(!isDefined(routeId))
    {
        return "unknown";
    }
    rows = self openCJ\mySQL::mysqlAsyncRead(
        "SELECT routeName FROM routes WHERE routeID=" + routeId +
        " AND mapID=" + openCJ\mapID::getMapID());
    if(!isDefined(rows) || rows.size != 1)
    {
        return "unknown";
    }
    publishedName = rows[0][0];
    if(publishedName == newName)
    {
        return "committed";
    }
    if(publishedName == previousName)
    {
        return "rolled_back";
    }
    return "unknown";
}

followingShared()
{
    return isDefined(self.cpc.network) && members(self.cpc.network, self.cpc.route).size > 1 &&
           self.cpc.selected < self.cpc.rows.size;
}

selectDetectedShared()
{
    if(isDefined(self.cpc.insertAfter))
    {
        return false;
    }
    network = self load();
    if(!isDefined(network) || members(network, self.cpc.route).size < 2)
    {
        return false;
    }
    for(i = 0; i < self.cpc.rows.size; i++)
    {
        confirmedCheckpoint = openCJ\checkpointCreation::_decode(self.cpc.rows[i]);
        if(overlapsCheckpoint(self.cpc.draft, confirmedCheckpoint))
        {
            self.cpc.selected = i;
            self.cpc.draft = confirmedCheckpoint;
            self.cpc.status = "Shared landing " + (i + 1) + " selected";
            return true;
        }
    }
    if(self followingShared())
    {
        // Detection is navigation here, not permission to overwrite a shared landing.
        self.cpc.draft = openCJ\checkpointCreation::_decode(self.cpc.rows[self.cpc.selected]);
        self.cpc.status = "Outside shared path: split from the last shared landing first";
        self sendLocalChatMessage(
            "This landing is not in the shared section. Last shared checkpoint stays selected. Use !cpc split <keep route> <new branch> (e.g. !cpc split easy hard), then detect this landing again.",
            true);
    }
    return false;
}

// Observe all existing landings, not just the next one. Never replace pending edits.
trackSharedLanding(origin, grounded)
{
    if (self.cpc.testing || !isDefined(self.cpc.network) ||
       members(self.cpc.network, self.cpc.route).size < 2 || !grounded)
    {
        return;
    }
    checkpointIndex = -1;
    for (i = 0; i < self.cpc.rows.size; i++)
    {
        confirmedCheckpoint = openCJ\checkpointCreation::_decode(self.cpc.rows[i]);
        if (self openCJ\checkpointCreation::contains(confirmedCheckpoint, origin, true))
        {
            checkpointIndex = i;
            break;
        }
    }
    if (isDefined(self.cpc.sharedPresence) && self.cpc.sharedPresence == checkpointIndex)
    {
        return;
    }
    self.cpc.sharedPresence = checkpointIndex;
    if (checkpointIndex < 0 || pendingEdit(self.cpc))
    {
        return;
    }
    self.cpc.selected = checkpointIndex;
    self.cpc.draft = openCJ\checkpointCreation::_decode(self.cpc.rows[checkpointIndex]);
    self.cpc.overlap = undefined;
    self.cpc.overlapSection = undefined;
    self.cpc.status = "";
    self openCJ\checkpointCreation::_save();
}

// Moving objects may cross stationary floors without sharing a checkpoint.
areaOverlap(candidateCheckpoint, confirmedCheckpoint, confirmedPoints)
{
    candidateMoving = openCJ\checkpointMoving::isMoving(candidateCheckpoint);
    confirmedMoving = openCJ\checkpointMoving::isMoving(confirmedCheckpoint);
    if (candidateMoving || confirmedMoving)
    {
        return candidateMoving && confirmedMoving &&
               candidateCheckpoint.platformRef == confirmedCheckpoint.platformRef;
    }
    return openCJ\checkpointHeight::overlap(candidateCheckpoint, candidateCheckpoint.points,
                                            confirmedCheckpoint, confirmedPoints);
}

// Names cached by an already-open board are presentation data, never identity.
refreshRenamedRoute(previousName, newName)
{
    players = getEntArray("player", "classname");
    for(i = 0; i < players.size; i++)
    {
        player = players[i];
        if(isDefined(player.currentBoard) && isDefined(player.currentBoard["routes"]))
        {
            for(j = 0; j < player.currentBoard["routes"].size; j++)
            {
                if(player.currentBoard["routes"][j] == previousName)
                {
                    player.currentBoard["routes"][j] = newName;
                }
            }
            if(isDefined(player.currentMenu) && (player.currentMenu == "opencj_leaderboard" ||
                                                 player.currentMenu == "opencj_runsboard"))
            {
                player openCJ\menus\board_base::updateRoutes();
                player thread openCJ\menus\board_base::updateBoard();
            }
        }
        if(isDefined(player.currentMenu) && player.currentMenu == "opencj_challenges")
        {
            player thread openCJ\challenges::show();
        }
    }
}
