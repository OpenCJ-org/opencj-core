#include openCJ\util;

// !cpc discard <route>: remove this account's current-map draft of one route.
// The path comes from the caller's own player ID and map, and _validName allows
// only [a-z0-9_+], so no other account's draft or other file can be reached.
// The draft snapshots are first copied to a backup beside them, so a mistaken
// discard can be recovered by the operator. Published checkpoints, records and
// other drafts are never changed. Returns true when the draft files are gone.
discard(routeName)
{
    if (!openCJ\checkpointCreation::_validName(routeName) || routeName == "network")
    {
        return self fail("Use !cpc discard <route> with the draft's route name.");
    }
    draftPath = self openCJ\checkpointNetwork::basePath() + routeName;
    isOpen = self openCJ\checkpointCreation::isEditing() && self.cpc.route == routeName;
    if (!isOpen && !FS_TestFile(draftPath + ".a") && !FS_TestFile(draftPath + ".b"))
    {
        return self fail("No " + routeName + " draft on this map; nothing discarded.");
    }
    // The engine cuts script file paths to 63 characters (MAX_QPATH 64 with its
    // terminator). A cut backup name would let the .a and .b copies, or a later
    // backup, overwrite each other. backupDraft numbers backups up to 9999.
    maximumScriptPathLength = 63;
    longestBackupSuffix = ".bak-9999.b";
    if ((draftPath + longestBackupSuffix).size > maximumScriptPathLength)
    {
        return self fail("The draft's file name is too long to back up safely; nothing discarded.");
    }
    refusal = self sharedDraftRefusal(routeName);
    if (refusal != "")
    {
        return self fail(refusal);
    }
    // Save the open draft first so the backup holds its unsaved edits too.
    if (isOpen && !self openCJ\checkpointCreation::_save())
    {
        return self fail("Could not save the open draft for its backup; nothing discarded.");
    }
    backupPath = openCJ\checkpointReset::backupDraft(draftPath, "bak");
    if (!isDefined(backupPath))
    {
        return self fail("Could not back up the draft; nothing discarded.");
    }
    if (isOpen)
    {
        self openCJ\checkpointCreation::_close();
    }
    removeSnapshot(draftPath + ".a");
    removeSnapshot(draftPath + ".b");
    if (FS_TestFile(draftPath + ".a") || FS_TestFile(draftPath + ".b"))
    {
        return self fail("Could not remove the draft files; backup kept at " + backupPath);
    }
    message = "Discarded the " + routeName + " draft; published checkpoints unchanged. Backup: " +
              backupPath;
    if (isOpen)
    {
        message += ". Reset your run before normal play";
    }
    self sendLocalChatMessage(message);
    return true;
}

// Other drafts can depend on this one: a network manifest lists it as a route or
// section, and a legacy branch draft names it as its shared opening. Removing it
// would break those drafts, so it is refused. Returns "" when nothing depends on it.
sharedDraftRefusal(routeName)
{
    manifestBasePath = self openCJ\checkpointNetwork::basePath() + "network";
    hasManifest = FS_TestFile(manifestBasePath + ".a") || FS_TestFile(manifestBasePath + ".b");
    network = self openCJ\checkpointNetwork::load();
    if (hasManifest && !isDefined(network))
    {
        return "Network draft files cannot be read; all drafts kept for recovery.";
    }
    if (isDefined(network) &&
        (isDefined(network.paths[routeName]) ||
         openCJ\checkpointNetwork::members(network, routeName).size > 0))
    {
        return routeName + " is part of a shared network draft; nothing discarded.";
    }
    // Keep the set in a variable: passing the method call straight to getArrayKeys
    // returned no keys in the GSC fixture.
    draftNameSet = self openCJ\checkpointList::draftRouteNames();
    draftNames = getArrayKeys(draftNameSet);
    for (i = 0; i < draftNames.size; i++)
    {
        if (draftNames[i] == routeName)
        {
            continue;
        }
        branchDraft = self openCJ\checkpointList::part(draftNames[i]);
        if (isDefined(branchDraft) && isDefined(branchDraft.sharedRoute) &&
            branchDraft.sharedRoute == routeName)
        {
            return "The " + draftNames[i] + " draft shares its opening with " + routeName +
                   "; nothing discarded.";
        }
    }
    return "";
}

removeSnapshot(snapshotPath)
{
    if (FS_TestFile(snapshotPath))
    {
        FS_Remove(snapshotPath);
    }
}

fail(message)
{
    self sendLocalChatMessage(message, true);
    return false;
}
