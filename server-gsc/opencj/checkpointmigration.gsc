// Pure matching only. Returns which published checkpoint each new row continues,
// or undefined when the route's finish would lose its ID.
//
// Statistics, saves and records refer to checkpoint IDs, so every checkpoint that
// stays in the route keeps its ID. Rows are matched by place (geometry and
// alternatives, not height or requirements), so changing a checkpoint's height or
// flags keeps it. Between two matched places, an equal number of rows on both sides
// are the same checkpoints edited in place and keep their IDs; otherwise the old
// rows are retired and the new rows get new IDs. The finish must keep its ID:
// every completed run refers to it. The start may change like any other
// checkpoint; publication stores the new first checkpoint as the route's start.
plan(oldRows, newRows)
{
    // Drafts may predate precise float serialization. Compare canonical values,
    // not decimal spellings such as 2483.01 versus 2483.01001 (the same float).
    oldRows = canonicalRows(oldRows);
    newRows = canonicalRows(newRows);
    if(!isDefined(oldRows) || !isDefined(newRows) || oldRows.size == 0 || newRows.size == 0)
    {
        return undefined;
    }
    mapping = matchPlaces(placeKeys(oldRows), placeKeys(newRows));
    mapping = keepEditedPlaces(mapping, oldRows.size);
    if(mapping[newRows.size - 1] != oldRows.size - 1)
    {
        return undefined;
    }
    migrationPlan = spawnStruct();
    migrationPlan.mapping = mapping;
    return migrationPlan;
}

// A row's place: its encoding with every requirement reset to the default.
placeKeys(rows)
{
    keys = [];
    for(i = 0; i < rows.size; i++)
    {
        checkpoint = openCJ\checkpointCreation::_decode(rows[i]);
        checkpoint.finish = false;
        checkpoint.double = false;
        checkpoint.onGround = true;
        checkpoint.allowSave = true;
        checkpoint.allowEle = false;
        checkpoint.allowOldSchool = false;
        checkpoint.heightAbove = 0;
        checkpoint.bounceSpots = [];
        keys[i] = openCJ\checkpointCreation::_encode(checkpoint);
    }
    return keys;
}

// Match each new row to the published row with the same place, keeping route order.
// A place used by several published rows is ambiguous and matches nothing.
matchPlaces(oldPlaces, newPlaces)
{
    ambiguousPlace = -2;
    oldIndexByPlace = [];
    for(i = 0; i < oldPlaces.size; i++)
    {
        if(isDefined(oldIndexByPlace[oldPlaces[i]]))
        {
            oldIndexByPlace[oldPlaces[i]] = ambiguousPlace;
        }
        else
        {
            oldIndexByPlace[oldPlaces[i]] = i;
        }
    }
    mapping = [];
    lastMatchedOldIndex = -1;
    for(i = 0; i < newPlaces.size; i++)
    {
        mapping[i] = -1;
        oldIndex = oldIndexByPlace[newPlaces[i]];
        // A moved checkpoint matches only if it keeps its position in the order.
        if(isDefined(oldIndex) && oldIndex > lastMatchedOldIndex)
        {
            mapping[i] = oldIndex;
            lastMatchedOldIndex = oldIndex;
        }
    }
    return mapping;
}

// Between two matched places (and the route ends), equal-sized runs of unmatched
// rows are the same checkpoints with changed geometry: they keep their IDs in order.
// GSC passes arrays by value, so the completed mapping is returned.
keepEditedPlaces(mapping, oldRowCount)
{
    previousOldIndex = -1;
    previousNewIndex = -1;
    for(newIndex = 0; newIndex <= mapping.size; newIndex++)
    {
        oldIndex = oldRowCount;
        if(newIndex < mapping.size)
        {
            oldIndex = mapping[newIndex];
            if(oldIndex < 0)
            {
                continue;
            }
        }
        gapSize = newIndex - previousNewIndex - 1;
        if(gapSize > 0 && gapSize == oldIndex - previousOldIndex - 1)
        {
            for(offset = 1; offset <= gapSize; offset++)
            {
                mapping[previousNewIndex + offset] = previousOldIndex + offset;
            }
        }
        previousOldIndex = oldIndex;
        previousNewIndex = newIndex;
    }
    return mapping;
}

canonicalRows(rows)
{
    canonical = [];
    for(i = 0; i < rows.size; i++)
    {
        checkpoint = openCJ\checkpointCreation::_decode(rows[i]);
        if(!isDefined(checkpoint))
        {
            return undefined;
        }
        canonical[i] = openCJ\checkpointCreation::_encode(checkpoint);
    }
    return canonical;
}

// With no historical references, arbitrary edits need no run migration. Reuse
// IDs by position so the route's start/color identity remains stable.
unusedPlan(oldRows, newRows)
{
    migrationPlan = spawnStruct();
    migrationPlan.mapping = [];
    for(i = 0; i < newRows.size; i++)
    {
        migrationPlan.mapping[i] = -1;
        if(i < oldRows.size)
        {
            migrationPlan.mapping[i] = i;
        }
    }
    return migrationPlan;
}

// Called while publication holds the map row lock. The caller commits or rolls back.
// Keep the recovery file before replacing any layout; historical records retain their IDs.
prepare(entries, existing)
{
    mapId = openCJ\mapID::getMapID();
    routeName = self.cpc.route;
    blocker = replacementBlocker();
    if(blocker != "")
    {
        return self fail(blocker);
    }
    // The checks must still hold when the transaction commits; see replacementsBlocker.
    self openCJ\checkpointOperation::noteReplacedRoute(routeName);
    published = self readPublishedDraft(mapId, routeName);
    if(!isDefined(published))
    {
        return undefined;
    }
    migrationPlan = self choosePlan(published, mapId, routeName);
    if(!isDefined(migrationPlan))
    {
        return undefined;
    }
    if(!self canReplaceRoute(published.checkpointIdsSql))
    {
        return undefined;
    }
    if(!self backUpPublishedDraft(routeName, published.rows))
    {
        return undefined;
    }
    retainedIdsSql = matchExistingAreas(entries, existing, published.groups, migrationPlan);
    migrationPlan.retiredTargets =
        retiredAreaTargets(migrationPlan.mapping, published.groups, existing, entries);
    if(!self replaceLayout(published.checkpointIdsSql, retainedIdsSql))
    {
        return undefined;
    }
    return migrationPlan;
}

// Return why a layout may not be replaced now, or "" when nothing blocks it. A demo
// being saved still writes its run's checkpoints. Players running the route do not
// block it: checkpointPublish::refreshGameplayRoutes moves them onto the new layout.
replacementBlocker()
{
    if(isDefined(level.demoPersisting) && level.demoPersisting > 0)
    {
        return "A demo is still saving; retry finalizing shortly";
    }
    return "";
}

// Repeat the replacement checks for every route this publication replaces. SQL replies
// take server frames, so a demo save or run may have started since prepare checked.
// The remaining window is the COMMIT round trip itself.
replacementsBlocker()
{
    if(self openCJ\checkpointOperation::replacedRoutes().size == 0)
    {
        return "";
    }
    return replacementBlocker();
}

// Decode SQL columns once, then combine contiguous alternative areas into logical rows.
readPublishedDraft(mapId, routeName)
{
    areaRows = self openCJ\checkpointOperation::query(
        "SELECT a.cpID,b.bigBrotherID,c.finishRouteID,a.vertices,a.allowDoubleRPG," +
        "c.onGround,c.allowSave,c.elevate,a.platformRef,a.heightAbove,c.oldschool,a.bounceSpots " +
        "FROM checkpointAreas a " +
        "JOIN checkpoints c ON c.cpID=a.cpID " +
        "LEFT JOIN checkpointBrothers b ON b.cpID=a.cpID " +
        "WHERE a.mapID=" + mapId +
        " AND a.draftName=" + openCJ\util::dbStr(routeName) + " ORDER BY a.ordinal");
    if(!isDefined(areaRows) || !areaRows.size)
    {
        return self fail("Cannot read route for migration");
    }
    published = spawnStruct();
    published.rows = [];
    published.groups = [];
    published.checkpointIdsSql = "(";
    checkpointIds = [];
    for(i = 0; i < areaRows.size; i++)
    {
        checkpointId = int(areaRows[i][0]);
        leaderId = areaRows[i][1];
        finishRouteId = areaRows[i][2];
        vertices = areaRows[i][3];
        checkpoint = openCJ\checkpointCreation::_empty();
        checkpoint.points = openCJ\checkpointArea::decode(vertices);
        checkpoint.double = int(areaRows[i][4]);
        checkpoint.onGround = int(areaRows[i][5]);
        checkpoint.allowSave = int(areaRows[i][6]);
        checkpoint.allowEle = int(areaRows[i][7]);
        checkpoint.platformRef = areaRows[i][8];
        checkpoint.heightAbove = float(areaRows[i][9]);
        checkpoint.allowOldSchool = int(areaRows[i][10]);
        checkpoint.bounceSpots = openCJ\checkpointBounce::decodeSpots(areaRows[i][11]);
        if(!isDefined(checkpoint.bounceSpots))
        {
            return self fail("Stored bounce spots are invalid; draft retained");
        }
        checkpoint.finish = isDefined(finishRouteId);
        checkpointIds[i] = checkpointId;
        if(i)
        {
            published.checkpointIdsSql += ",";
        }
        published.checkpointIdsSql += checkpointId;
        if(!isDefined(leaderId))
        {
            group = [];
            group[0] = i;
            published.groups[published.groups.size] = group;
            published.rows[published.rows.size] = openCJ\checkpointCreation::_encode(checkpoint);
            continue;
        }
        groupIndex = published.groups.size - 1;
        if(groupIndex < 0 || int(leaderId) != checkpointIds[published.groups[groupIndex][0]])
        {
            return self fail("Complex alternative grouping; draft retained");
        }
        primary = openCJ\checkpointCreation::_decode(published.rows[groupIndex]);
        primary.alternatives[primary.alternatives.size] = checkpoint.points;
        if(!sameRequirements(checkpoint, primary))
        {
            return self fail("Alternative requirements differ; draft retained");
        }
        published.rows[groupIndex] = openCJ\checkpointCreation::_encode(primary);
        published.groups[groupIndex][published.groups[groupIndex].size] = i;
    }
    published.checkpointIdsSql += ")";
    // Migration statements repeat this list up to five times (canReplaceRoute), and the
    // SQL pool accepts at most 10 KiB per statement. Refuse clearly rather than letting
    // an oversized statement fail with an unrelated message (about 300 areas).
    maximumCheckpointIdListBytes = 1900;
    if(published.checkpointIdsSql.size > maximumCheckpointIdListBytes)
    {
        return self fail("Route has too many areas for automatic migration; draft retained");
    }
    return published;
}

// Routes with history keep the ID of their finish. Unused routes may be rebuilt.
choosePlan(published, mapId, routeName)
{
    migrationPlan = plan(published.rows, self.cpc.rows);
    if(isDefined(migrationPlan))
    {
        return migrationPlan;
    }
    checkpointIdsSql = published.checkpointIdsSql;
    historyRows = self openCJ\checkpointOperation::query(
        "SELECT EXISTS(SELECT 1 FROM playerRuns WHERE finishcpID IN " + checkpointIdsSql + ")" +
        "+EXISTS(SELECT 1 FROM checkpointStatistics WHERE cpID IN " + checkpointIdsSql + ")" +
        "+EXISTS(SELECT 1 FROM playerSaves WHERE checkpointID IN " + checkpointIdsSql + ")" +
        "+EXISTS(SELECT 1 FROM demoRuns WHERE mapID=" + mapId +
        " AND routeID IN (SELECT routeID FROM routes WHERE mapID=" + mapId +
        " AND routeName=" + openCJ\util::dbStr(routeName) + "))");
    if(!isDefined(historyRows) || historyRows.size != 1)
    {
        return self fail("Cannot check route history; draft retained");
    }
    referenceCount = int(historyRows[0][0]);
    if(referenceCount != 0)
    {
        return self fail("This route has recorded runs, so its finish must stay: edit it in " +
                         "place instead of removing or replacing it. Draft kept.");
    }
    return unusedPlan(published.rows, self.cpc.rows);
}

// Do not detach shared graphs.
canReplaceRoute(checkpointIdsSql)
{
    outsideConnections = self openCJ\checkpointOperation::query(
        "SELECT cpID FROM checkpointConnections " +
        "WHERE (cpID IN " + checkpointIdsSql +
        " AND childcpID NOT IN " + checkpointIdsSql + ")" + " OR (childcpID IN " +
        checkpointIdsSql + " AND cpID NOT IN " + checkpointIdsSql + ")" +
        " UNION SELECT cpID FROM checkpointBrothers " +
        "WHERE bigBrotherID IN " +
        checkpointIdsSql + " AND cpID NOT IN " + checkpointIdsSql + " LIMIT 1");
    if(!isDefined(outsideConnections) || outsideConnections.size)
    {
        self fail("Shared route connections require manual migration; draft retained");
        return false;
    }
    return true;
}

// _save writes through self.cpc; restore the active draft even when the backup fails.
backUpPublishedDraft(routeName, oldRows)
{
    activeDraft = self.cpc;
    backup = spawnStruct();
    backup.route = routeName;
    backup.rows = oldRows;
    backup.selected = oldRows.size;
    backup.draft = openCJ\checkpointCreation::_empty();
    backup.revision = 0;
    backup.routeHex = activeDraft.routeHex;
    basePath = activeDraft.path + ".before-migration-" + getTime();
    backup.path = basePath;
    // Match reset's collision budget; never overwrite an earlier recovery snapshot.
    maximumBackupNames = 10000;
    for(suffix = 0; suffix < maximumBackupNames && FS_TestFile(backup.path + ".b"); suffix++)
    {
        backup.path = basePath + "-" + suffix;
    }
    if(suffix == maximumBackupNames)
    {
        self fail("No free migration backup filename; draft and published route retained");
        return false;
    }
    self.cpc = backup;
    saved = self openCJ\checkpointCreation::_save();
    self.cpc = activeDraft;
    if(!saved)
    {
        self fail("Cannot back up finalized geometry; migration cancelled");
    }
    return saved;
}

// Each new area reuses its matching old group/area ID, or has an empty insertion slot.
matchExistingAreas(entries, existing, groups, migrationPlan)
{
    migrationPlan.existing = [];
    retainedIdsSql = "(";
    for(i = 0; i < entries.size; i++)
    {
        existingArea = spawnStruct();
        oldGroupIndex = migrationPlan.mapping[entries[i].group];
        areaIndex = i - entries[i].leader;
        if(oldGroupIndex >= 0 && areaIndex < groups[oldGroupIndex].size)
        {
            existingArea = existing[groups[oldGroupIndex][areaIndex]];
            checkpointId = existingArea.id;
            if(retainedIdsSql != "(")
            {
                retainedIdsSql += ",";
            }
            retainedIdsSql += checkpointId;
        }
        migrationPlan.existing[i] = existingArea;
    }
    retainedIdsSql += ")";
    return retainedIdsSql;
}

// For every area that the new layout retires: the new logical checkpoint whose progress
// it stands for, so that unfinished runs continue. A retired alternative area stands for
// its own checkpoint when that stays. A retired checkpoint stands for the last new
// checkpoint before the next published checkpoint that stays: the player had passed it,
// so whatever replaced it in that stretch counts as passed too. -1 means the start.
retiredAreaTargets(mapping, groups, existing, entries)
{
    newIndexOfOld = [];
    for(newIndex = 0; newIndex < mapping.size; newIndex++)
    {
        if(mapping[newIndex] >= 0)
        {
            newIndexOfOld[mapping[newIndex]] = newIndex;
        }
    }
    newAreaCounts = [];
    for(i = 0; i < entries.size; i++)
    {
        groupIndex = entries[i].group;
        if(!isDefined(newAreaCounts[groupIndex]))
        {
            newAreaCounts[groupIndex] = 0;
        }
        newAreaCounts[groupIndex]++;
    }
    targets = [];
    for(oldIndex = 0; oldIndex < groups.size; oldIndex++)
    {
        keptAreaCount = 0;
        newGroup = newIndexOfOld[oldIndex];
        if(isDefined(newGroup))
        {
            keptAreaCount = newAreaCounts[newGroup];
        }
        else
        {
            newGroup = newGroupBeforeNextKept(newIndexOfOld, oldIndex, groups.size);
        }
        for(areaIndex = keptAreaCount; areaIndex < groups[oldIndex].size; areaIndex++)
        {
            target = spawnStruct();
            target.oldId = existing[groups[oldIndex][areaIndex]].id;
            target.newGroup = newGroup;
            targets[targets.size] = target;
        }
    }
    return targets;
}

newGroupBeforeNextKept(newIndexOfOld, oldIndex, oldGroupCount)
{
    for(laterIndex = oldIndex + 1; laterIndex < oldGroupCount; laterIndex++)
    {
        if(isDefined(newIndexOfOld[laterIndex]))
        {
            return newIndexOfOld[laterIndex] - 1;
        }
    }
    // Without a kept later checkpoint (an unused route rebuilt from scratch) the progress
    // has no place in the new layout; the start never grants unearned progress.
    return -1;
}

// Replace the layout inside the owner's transaction, keeping every historical record.
// Runs, saves and demos stay: finished runs stay ranked with their demos, and
// unfinished runs continue on the new layout (see retiredAreaTargets).
replaceLayout(checkpointIdsSql, retainedIdsSql)
{
    queries = [];
    queries[queries.size] = "UPDATE checkpoints SET retired=1 " +
                            "WHERE cpID IN " +
                            checkpointIdsSql + " AND cpID NOT IN " + retainedIdsSql;
    queries[queries.size] = "DELETE FROM checkpointConnections " +
                            "WHERE cpID IN " +
                            checkpointIdsSql + " AND childcpID IN " + checkpointIdsSql;
    queries[queries.size] = "DELETE FROM checkpointBrothers WHERE cpID IN " + checkpointIdsSql;
    queries[queries.size] = "DELETE FROM checkpointAreas WHERE cpID IN " + checkpointIdsSql;
    statements = [];
    for(i = 0; i < queries.size; i++)
    {
        statements[i] = openCJ\checkpointOperation::statement(
            queries[i], "Migration failed; transaction rolled back and draft retained");
    }
    return isDefined(self openCJ\checkpointOperation::batch(statements));
}

sameRequirements(first, second)
{
    if(!openCJ\checkpointHeight::same(first, second) || first.double != second.double ||
       first.allowEle != second.allowEle || first.allowOldSchool != second.allowOldSchool)
    {
        return false;
    }
    if(!openCJ\checkpointBounce::sameSpots(first.bounceSpots, second.bounceSpots))
    {
        return false;
    }
    return first.allowSave == second.allowSave && first.onGround == second.onGround &&
           first.finish == second.finish;
}

fail(message)
{
    self.cpc.status = message;
    return undefined;
}
