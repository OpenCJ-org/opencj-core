#include openCJ\util;

isPoolMap(mapName)
{
    return isDefined(level.poolMapNames) && isDefined(level.poolMapNames[toLower(mapName)]);
}

// The preview sheet that holds the map's picture when the client mod ships one,
// otherwise the generic map picture; a client draws the engine placeholder for a
// material it lacks. previewSelector() says which cell of the sheet to draw.
previewImage(mapName)
{
    previewCell = openCJ\mapPreviews::previewCell(toLower(mapName));
    if (!isDefined(previewCell))
    {
        return "opencj_map_generic";
    }
    return "opencj_map_previews_" + int(previewCell / openCJ\mapPreviews::cellsPerSheet());
}

// The value the menus pass in the preview's colour alpha, as (value + 0.25) / 255:
// the cell on previewImage()'s sheet counted from 1, or 255 for the generic picture,
// whose plain 2D material then draws at full opacity.
previewSelector(mapName)
{
    previewCell = openCJ\mapPreviews::previewCell(toLower(mapName));
    if (!isDefined(previewCell))
    {
        return level.genericPreviewSelector;
    }
    return previewCell % openCJ\mapPreviews::cellsPerSheet() + 1;
}

// Uber-admins may vote for any installed map; everyone else only for pool maps.
canVoteMap(mapName, permissionMask)
{
    mapName = toLower(mapName);
    if (!openCJ\permissions::isUberMask(permissionMask) && !isPoolMap(mapName))
    {
        return false;
    }
    return opencjMapExists(mapName);
}

onInit()
{
    level.genericPreviewSelector = 255;
    level.maps = [];
    level.mapNames = [];
    level.poolMapNames = [];
    level thread fetchAllMaps();
    openCJ\mapRoutes::onInit();
}

// !map add|remove <mapname>, for uber-admins: change the vote pool (mapids.inRotation).
// This server uses the new pool at once; servers sharing the database load it at their next map.
onPoolCommand(commandArguments)
{
    action = toLower(commandArguments[0]);
    if (action != "add" && action != "remove")
    {
        self sendLocalChatMessage("Usage: !map add|remove <mapname>", true);
        return;
    }
    mapName = toLower(commandArguments[1]);
    if (!isMapNameText(mapName))
    {
        self sendLocalChatMessage("A map name uses only letters, digits, _ and -.", true);
        return;
    }
    isAdding = action == "add";
    // Only an installed map can be played, so only an installed map may join the pool.
    if (isAdding && !opencjMapExists(mapName))
    {
        self sendLocalChatMessage(mapName + " is not installed on this server.", true);
        return;
    }
    poolState = self _readPoolState(mapName, isAdding);
    if (!isDefined(poolState))
    {
        self sendLocalChatMessage("Could not change the map pool; try again later.", true);
        return;
    }
    if (poolState.isInPool == isAdding)
    {
        self sendLocalChatMessage(mapName + " is already " + poolStateText(isAdding) + ".", true);
        return;
    }
    if (!self _writePoolState(mapName, poolState.mapID, isAdding))
    {
        self sendLocalChatMessage("Could not change the map pool; try again later.", true);
        return;
    }
    if (isAdding)
    {
        level.poolMapNames[mapName] = true;
    }
    else
    {
        level.poolMapNames[mapName] = undefined;
    }
    self _reportPoolChange(mapName, isAdding);
}

// Installed map folders use only these characters (a few, such as mp_manics-jumper-b2,
// carry a hyphen), so other text cannot name an installed map. The pool queries also
// escape the name; this check keeps odd text out of chat and Discord as well.
isMapNameText(mapName)
{
    allowedCharacters = "abcdefghijklmnopqrstuvwxyz0123456789_-";
    if (mapName == "")
    {
        return false;
    }
    for (i = 0; i < mapName.size; i++)
    {
        if (!isSubStr(allowedCharacters, mapName[i]))
        {
            return false;
        }
    }
    return true;
}

// The map's ID and whether it is in the stored pool, or undefined when the database did
// not answer. A map without a row has never been in the pool; adding creates its row.
_readPoolState(mapName, isAdding)
{
    if (isAdding)
    {
        // getMapID creates the row of a map that has never been played on this database.
        idRows = self openCJ\mySQL::mysqlAsyncWrite(
            "SELECT getMapID(" + dbStr(openCJ\mySQL::escapeString(mapName)) + ")",
            "map-pool:" + mapName);
        if (!hasResult(idRows))
        {
            return undefined;
        }
    }
    rows = self openCJ\mySQL::mysqlAsyncRead(
        "SELECT mapID, inRotation " +
        "FROM mapids " +
        "WHERE mapname=" + dbStr(openCJ\mySQL::escapeString(mapName)));
    if (!isDefined(rows))
    {
        return undefined;
    }
    poolState = spawnStruct();
    poolState.isInPool = false;
    if (rows.size == 0)
    {
        if (isAdding)
        {
            // getMapID just created the row, so a missing row means the reads disagree.
            return undefined;
        }
        return poolState;
    }
    poolState.mapID = int(rows[0][0]);
    poolState.isInPool = int(rows[0][1]) == 1;
    return poolState;
}

// The inRotation condition makes a repeated or overlapping request change nothing twice.
_writePoolState(mapName, mapID, isAdding)
{
    newRotationValue = 0;
    if (isAdding)
    {
        newRotationValue = 1;
    }
    rows = self openCJ\mySQL::mysqlAsyncWrite(
        "UPDATE mapids SET inRotation=" + newRotationValue + " WHERE mapID=" + mapID +
        " AND inRotation<>" + newRotationValue, "map-pool:" + mapName);
    return isDefined(rows);
}

// Tell the admin, the public Discord channel, and the moderation channel who changed the pool.
_reportPoolChange(mapName, isAdding)
{
    self sendLocalChatMessage(mapName + " is now " + poolStateText(isAdding) + ".");
    openCJ\discord::onMapPoolChanged(mapName, isAdding);
    poolActionText = "removed";
    poolDetailText = "from the map pool";
    if (isAdding)
    {
        poolActionText = "added";
        poolDetailText = "to the map pool";
    }
    self openCJ\moderation::reportAction(poolActionText, mapName, poolDetailText, "");
}

poolStateText(isInPool)
{
    if (isInPool)
    {
        return "in the map pool";
    }
    return "not in the map pool";
}

// One catalogue supplies map voting and browser metadata, including admin-only maps.
fetchAllMaps()
{
    query = "SELECT m.mapname, COALESCE(m.releaseDate, 'Unknown'), m.inRotation, " +
        "COALESCE(GROUP_CONCAT(a.name ORDER BY a.name SEPARATOR ', '), 'Unknown') " +
        "FROM mapids m " +
        "LEFT JOIN mapMappers mm ON mm.mapID = m.mapID " +
        "LEFT JOIN mappers a ON a.mapperID = mm.mapperID " +
        "GROUP BY m.mapID, m.mapname, m.releaseDate, m.inRotation " +
        "ORDER BY m.mapname ASC";
    rows = openCJ\mysql::mysqlAsyncRead(query);
    loadMapRows(rows);

    printf("[OpenCJ] Map catalogue: " + level.maps.size + " installed, " +
           voteMaps(0).size + " in pool\n");
    thread openCJ\menus\endMapVote::fillRandomMaps();
}

// Discovery yields, so publish all three indexes only after the snapshot is complete.
loadMapRows(rows)
{
    catalogue = spawnStruct();
    catalogue.maps = [];
    catalogue.mapNames = [];
    catalogue.poolMapNames = [];
    rowBatchSize = 100;
    scanPauseSeconds = 0.05;

    if (isDefined(rows))
    {
        for (i = 0; i < rows.size; i++)
        {
            mapName = toLower(rows[i][0]);
            releaseDate = rows[i][1];
            inRotation = rows[i][2];
            author = rows[i][3];
            _addMap(catalogue, mapName, releaseDate, inRotation, author);
            if (i % rowBatchSize == rowBatchSize - 1)
            {
                wait scanPauseSeconds;
            }
        }
    }

    _addUsermaps(catalogue, getCvar("fs_basepath") + "/usermaps");
    _addUsermaps(catalogue, getCvar("fs_homepath") + "/usermaps");
    _addStockMaps(catalogue, getCvar("fs_basepath") + "/zone");
    _addStockMaps(catalogue, getCvar("fs_homepath") + "/zone");

    // Installed files alone grant no pool access when database metadata is unavailable.
    level.maps = catalogue.maps;
    level.mapNames = catalogue.mapNames;
    level.poolMapNames = catalogue.poolMapNames;
}

_addUsermaps(catalogue, directoryPath)
{
    entries = opencjScanDir(directoryPath);
    if (!isDefined(entries))
    {
        return;
    }

    entryBatchSize = 100;
    scanPauseSeconds = 0.05;
    for (i = 0; i < entries.size; i++)
    {
        _addMap(catalogue, toLower(entries[i]), undefined, undefined, undefined);
        if (i % entryBatchSize == entryBatchSize - 1)
        {
            wait scanPauseSeconds;
        }
    }
}

// Language folders can differ; the native check decides which candidates are loadable.
_addStockMaps(catalogue, directoryPath)
{
    languageDirectories = opencjScanDir(directoryPath);
    if (!isDefined(languageDirectories))
    {
        return;
    }

    mapPrefix = "mp_";
    fastfileExtension = ".ff";
    minimumFilenameLength = mapPrefix.size + 1 + fastfileExtension.size;
    entryBatchSize = 100;
    scanPauseSeconds = 0.05;

    for (i = 0; i < languageDirectories.size; i++)
    {
        entries = opencjScanDir(directoryPath + "/" + languageDirectories[i]);
        if (!isDefined(entries))
        {
            continue;
        }
        for (j = 0; j < entries.size; j++)
        {
            filename = toLower(entries[j]);
            if (filename.size < minimumFilenameLength ||
                getSubStr(filename, 0, mapPrefix.size) != mapPrefix ||
                getSubStr(filename, filename.size - fastfileExtension.size) != fastfileExtension)
            {
                continue;
            }

            mapName = getSubStr(filename, 0, filename.size - fastfileExtension.size);
            _addMap(catalogue, mapName, undefined, undefined, undefined);
            if (j % entryBatchSize == entryBatchSize - 1)
            {
                wait scanPauseSeconds;
            }
        }
    }
}

// Database rows are added first, so file discovery cannot overwrite their metadata.
_addMap(catalogue, mapName, releaseDate, inRotation, author)
{
    if (isDefined(catalogue.mapNames[mapName]) || !opencjMapExists(mapName))
    {
        return;
    }

    entry = [];
    entry["name"] = mapName;
    entry["date"] = "Unknown";
    if (isDefined(releaseDate))
    {
        entry["date"] = releaseDate;
    }
    entry["desc"] = "";
    entry["author"] = "Unknown";
    if (isDefined(author) && author != "")
    {
        entry["author"] = author;
    }
    catalogue.maps[catalogue.maps.size] = entry;
    catalogue.mapNames[mapName] = true;
    if (isDefined(inRotation) && int(inRotation) == 1)
    {
        catalogue.poolMapNames[mapName] = true;
    }
}

voteMaps(permissionMask)
{
    eligibleMaps = [];
    if (!isDefined(level.maps))
    {
        return eligibleMaps;
    }
    for (i = 0; i < level.maps.size; i++)
    {
        if (canVoteMap(level.maps[i]["name"], permissionMask))
        {
            eligibleMaps[eligibleMaps.size] = level.maps[i];
        }
    }
    return eligibleMaps;
}
