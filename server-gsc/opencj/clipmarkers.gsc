#include openCJ\util;

// Optional clip markers: a translucent hologram stands where each available clip
// on this map starts, and walking into one plays that clip. Only players with
// !showdemos enabled receive the marker entities. A spectator following such a
// player sees them too, because the engine builds a follower's snapshot with the
// followed player's visibility mask. The marker name is a HUD-menu line driven by
// one client cvar, so it adds no HUD elements.

onInit()
{
    level.clipMarkers = [];
    level.clipMarkerRefreshVersion = 0;
    level.clipMarkerViewerKey = "";
    level.clipMarkerViewersDirty = false;

    settings = spawnStruct();
    settings.modelName = "opencj_clip_hologram";
    settings.maxMarkers = 24; // Entities and visibility updates stay bounded on busy maps.
    settings.candidateClips = 64; // Most viewed clips considered before merging nearby ones.
    settings.mergeRadius = 48; // Clips starting this close share one hologram.
    settings.mergeHeight = 64;
    settings.triggerRadius = 18; // About the hologram's own width.
    settings.triggerBelow = 16; // Feet slightly below the marker still count (slopes, steps).
    settings.triggerAbove = 60; // Standing on the hologram's head does not.
    settings.labelDistance = 256;
    settings.labelMinFacing = 0.8; // Cosine of the largest angle off the view direction.
    settings.refreshIntervalSeconds = 60; // Picks up permanent clips from other servers.
    settings.updateIntervalSeconds = 0.1;
    level.clipMarkerSettings = settings;

    showSetting = openCJ\settings::addSettingBool(
        "showdemos", false,
        "Show holograms where clips start; walk into one to play it. Usage: !showdemos [on/off]",
        ::onShowDemosSetting);
    openCJ\commands_base::addAlias(showSetting, "showclips");

    if(getCodVersion() != 4 || !level.clipStorageReady)
    {
        return;
    }
    precacheModel(settings.modelName);
    level thread markerLoop();
    level thread periodicRefresh();
}

onShowDemosSetting(enabled)
{
    level.clipMarkerViewersDirty = true;
    // A player who switches markers on while standing in one must leave it first.
    self.clipMarkerInsideID = undefined;
    if(enabled && self.sessionState == "playing")
    {
        marker = self markerAtFeet();
        if(isDefined(marker))
        {
            self.clipMarkerInsideID = marker.clipID;
        }
    }
    if(!enabled)
    {
        self setMarkerLabel("");
    }
}

// Clip changes on this server refresh at once; other servers' permanent clips
// arrive with the periodic refresh.
requestRefresh()
{
    if(getCodVersion() != 4 || !level.clipStorageReady)
    {
        return;
    }
    level thread refreshMarkers();
}

periodicRefresh()
{
    for(;;)
    {
        level thread refreshMarkers();
        wait level.clipMarkerSettings.refreshIntervalSeconds;
    }
}

// Only the newest refresh may replace the markers; a failed read keeps the old ones.
refreshMarkers()
{
    level.clipMarkerRefreshVersion++;
    refreshVersion = level.clipMarkerRefreshVersion;
    rows = openCJ\mySQL::mysqlAsyncRead(markerQuery());
    if(refreshVersion != level.clipMarkerRefreshVersion || !isDefined(rows))
    {
        return;
    }
    replaceMarkers(buildMarkers(rows));
}

markerQuery()
{
    return "SELECT c.clipID,c.description,p.playerName,c.originX,c.originY,c.originZ" +
           " FROM demoClips c JOIN playerDisplayNames p ON p.playerID=c.playerID" +
           " WHERE c.ready=1 AND c.mapID=" + openCJ\mapID::getMapID() +
           " AND " + openCJ\clips::scopeFilter() +
           " ORDER BY c.viewCount DESC,c.clipID DESC" +
           " LIMIT " + level.clipMarkerSettings.candidateClips;
}

// Rows arrive most viewed first, so each merged spot shows its most watched clip.
buildMarkers(rows)
{
    settings = level.clipMarkerSettings;
    markers = [];
    for(i = 0; i < rows.size; i++)
    {
        row = rows[i];
        origin = (float(row[3]), float(row[4]), float(row[5]));
        existing = findMarkerNear(markers, origin, settings.mergeRadius, settings.mergeHeight,
                                  settings.mergeHeight);
        if(isDefined(existing))
        {
            existing.otherClips++;
            continue;
        }
        if(markers.size >= settings.maxMarkers)
        {
            continue;
        }
        marker = spawnStruct();
        marker.clipID = int(row[0]);
        marker.description = row[1];
        marker.authorName = row[2];
        marker.origin = origin;
        marker.otherClips = 0;
        markers[markers.size] = marker;
    }
    return markers;
}

findMarkerNear(markers, origin, horizontalRadius, maxBelow, maxAbove)
{
    bestMarker = undefined;
    bestDistanceSquared = horizontalRadius * horizontalRadius;
    for(i = 0; i < markers.size; i++)
    {
        marker = markers[i];
        heightAboveMarker = origin[2] - marker.origin[2];
        if(heightAboveMarker < 0 - maxBelow || heightAboveMarker > maxAbove)
        {
            continue;
        }
        deltaX = origin[0] - marker.origin[0];
        deltaY = origin[1] - marker.origin[1];
        distanceSquared = deltaX * deltaX + deltaY * deltaY;
        if(distanceSquared <= bestDistanceSquared)
        {
            bestDistanceSquared = distanceSquared;
            bestMarker = marker;
        }
    }
    return bestMarker;
}

// Keep entities of markers that did not move, so a refresh does not restart them.
replaceMarkers(newMarkers)
{
    oldMarkers = level.clipMarkers;
    for(i = 0; i < newMarkers.size; i++)
    {
        newMarker = newMarkers[i];
        for(j = 0; j < oldMarkers.size; j++)
        {
            oldMarker = oldMarkers[j];
            if(isDefined(oldMarker.entity) && oldMarker.clipID == newMarker.clipID &&
               oldMarker.origin == newMarker.origin)
            {
                newMarker.entity = oldMarker.entity;
                oldMarker.entity = undefined;
                break;
            }
        }
        if(!isDefined(newMarker.entity))
        {
            newMarker.entity = spawnMarkerEntity(newMarker.origin);
        }
    }
    for(i = 0; i < oldMarkers.size; i++)
    {
        if(isDefined(oldMarkers[i].entity))
        {
            oldMarkers[i].entity delete();
        }
    }
    level.clipMarkers = newMarkers;
    // New entities start hidden from everyone and need the current viewers.
    level.clipMarkerViewersDirty = true;
}

spawnMarkerEntity(origin)
{
    entity = spawn("script_model", origin);
    entity setModel(level.clipMarkerSettings.modelName);
    entity hide();
    entity thread spinMarker();
    return entity;
}

// One rotation is a single client-interpolated move, not a per-frame update.
spinMarker()
{
    self endon("death");
    secondsPerTurn = 8;
    for(;;)
    {
        self rotateYaw(360, secondsPerTurn);
        wait secondsPerTurn;
    }
}

markerLoop()
{
    for(;;)
    {
        players = getEntArray("player", "classname");
        updateMarkerVisibility(players);
        for(i = 0; i < players.size; i++)
        {
            player = players[i];
            if(player.sessionState == "playing")
            {
                player updatePlayingViewer();
            }
            else if(player.sessionState == "spectator")
            {
                player updateSpectatorLabel();
            }
        }
        wait level.clipMarkerSettings.updateIntervalSeconds;
    }
}

wantsMarkers()
{
    if(!self isPlayerReady(false))
    {
        return false;
    }
    return self openCJ\settings::getSetting("showdemos");
}

// hide() resets the whole visibility mask, so any change to the viewer set
// reapplies it for every viewer. Players reusing a slot change the key too.
updateMarkerVisibility(players)
{
    viewers = [];
    viewerKey = "";
    for(i = 0; i < players.size; i++)
    {
        if(players[i] wantsMarkers())
        {
            viewers[viewers.size] = players[i];
            viewerKey += players[i] getEntityNumber() + ",";
        }
    }
    if(viewerKey == level.clipMarkerViewerKey && !level.clipMarkerViewersDirty)
    {
        return;
    }
    level.clipMarkerViewerKey = viewerKey;
    level.clipMarkerViewersDirty = false;
    for(i = 0; i < level.clipMarkers.size; i++)
    {
        entity = level.clipMarkers[i].entity;
        entity hide();
        for(j = 0; j < viewers.size; j++)
        {
            entity showToPlayer(viewers[j]);
        }
    }
}

updatePlayingViewer()
{
    if(!self wantsMarkers())
    {
        self setMarkerLabel("");
        return;
    }
    // Playback moves the player with the recording; keep the walk-in state as it was.
    if(self openCJ\demos::isPlayingDemo())
    {
        self setMarkerLabel("");
        return;
    }
    self setMarkerLabel(self labelForView());
    marker = self markerAtFeet();
    if(!isDefined(marker))
    {
        self.clipMarkerInsideID = undefined;
        return;
    }
    // Trigger once per entry; returning to the spot after playback does not replay it.
    if(isDefined(self.clipMarkerInsideID) && self.clipMarkerInsideID == marker.clipID)
    {
        return;
    }
    self.clipMarkerInsideID = marker.clipID;
    if(self canAutoPlay())
    {
        self thread openCJ\clips::play(marker.clipID, false);
    }
}

// Quiet checks only: walking through a marker must not spam refusal messages.
// clips::play() repeats the authoritative playback checks.
canAutoPlay()
{
    if(isDefined(self.clipRecording) || isDefined(self.clipEdit) || isDefined(self.demoPendingId))
    {
        return false;
    }
    if(self openCJ\checkpointCreation::isEditing())
    {
        return false;
    }
    if(isDefined(self.playerRuns_runFinishing) && self.playerRuns_runFinishing)
    {
        return false;
    }
    return isDefined(self openCJ\login::getPlayerID());
}

markerAtFeet()
{
    settings = level.clipMarkerSettings;
    return findMarkerNear(level.clipMarkers, self.origin, settings.triggerRadius,
                          settings.triggerBelow, settings.triggerAbove);
}

// The nearest marker roughly in front of the viewer, within reading distance.
labelForView()
{
    settings = level.clipMarkerSettings;
    eyeOrigin = self getEyePos();
    viewDirection = anglesToForward(self getPlayerAngles());
    bestMarker = undefined;
    bestDistance = settings.labelDistance;
    hologramChestHeight = 40; // The figure is about 72 units tall.
    for(i = 0; i < level.clipMarkers.size; i++)
    {
        marker = level.clipMarkers[i];
        markerCenter = marker.origin + (0, 0, hologramChestHeight);
        distanceToMarker = distance(eyeOrigin, markerCenter);
        if(distanceToMarker > bestDistance || distanceToMarker < 1)
        {
            continue;
        }
        directionToMarker = (markerCenter - eyeOrigin) * (1 / distanceToMarker);
        if(vectorDot(viewDirection, directionToMarker) < settings.labelMinFacing)
        {
            continue;
        }
        bestDistance = distanceToMarker;
        bestMarker = marker;
    }
    if(!isDefined(bestMarker))
    {
        return "";
    }
    label = "^1CLIP^7 " + bestMarker.description + " ^7by " + bestMarker.authorName +
            "^7 - walk in to play";
    if(bestMarker.otherClips > 0)
    {
        label += " (+" + bestMarker.otherClips + " here: !clipdemo)";
    }
    return label;
}

// Followers copy their target's line; free spectators read their own view.
updateSpectatorLabel()
{
    label = "";
    if(self.spectatorClient >= 0)
    {
        target = getEntByNum(self.spectatorClient);
        if(isDefined(target) && isDefined(target.clipMarkerLabel))
        {
            label = target.clipMarkerLabel;
        }
    }
    else if(self wantsMarkers())
    {
        label = self labelForView();
    }
    self setMarkerLabel(label);
}

setMarkerLabel(label)
{
    if(isDefined(self.clipMarkerLabel) && self.clipMarkerLabel == label)
    {
        return;
    }
    self.clipMarkerLabel = label;
    self setClientCvar("opencj_clipmarker_label", label);
}
