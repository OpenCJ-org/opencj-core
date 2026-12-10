#include openCJ\util;

// The map loading screen (client-mod ui_mp/connect.menu) shows one of OpenCJ's own
// backgrounds, the map totals and mapper in a header, and one column per route with its
// record. A loading client cannot ask the server for anything, so the values travel as
// systeminfo cvars in the game state, which every client receives before it loads the map.
// They name their map; the menu hides them for any other map, such as a map change whose
// values could not be read in time.

onInit()
{
    level.loadingScreenRequest = 0;
    level.loadingScreenMapChanging = false;
    // connect.menu has four route columns and a fifth for "+N more routes"; five columns
    // fill the 4:3 area.
    level.loadingScreenRouteColumns = 4;
    // A record holder shares a column line with the finish count: "Zyrox - 288 finished".
    // 18 characters plus " - 1,234 finished" still fit a column at its text scale.
    level.loadingScreenMaximumNameCharacters = 18;
    // Systeminfo drops a key whose value is empty, so clients would keep the old value
    // (such as the previous map's "No routes yet"). Empty values travel as this instead;
    // connect.menu treats it as empty.
    level.loadingScreenEmptyText = "-";
    // The mapper sits beside the map totals in the header.
    level.loadingScreenMaximumMapperCharacters = 22;
    // connect.menu draws opencj_loading_1 to opencj_loading_5.
    level.loadingScreenBackgroundCount = 5;
    level.loadingScreenBackground = 0;
    publishBackground();
    level thread publishForMap(getCvar("mapname"));
}

// A new finish can change a record or a count; later joiners see the new values.
onRunFinished()
{
    if(level.loadingScreenMapChanging)
    {
        return;
    }
    level thread publishForMap(getCvar("mapname"));
}

// Give the next map's text to the clients that are about to load it. Waits for the
// read at most a few seconds so a slow database cannot hold up the map change.
prepareMapChange(mapName)
{
    maximumWaitSeconds = 2;
    level.loadingScreenMapChanging = true;
    publishBackground();
    level thread _notifyPreparedAfter(maximumWaitSeconds);
    level thread _publishThenNotifyPrepared(mapName);
    level waittill("loading_screen_prepared");
}

_notifyPreparedAfter(waitSeconds)
{
    wait waitSeconds;
    level notify("loading_screen_prepared");
}

_publishThenNotifyPrepared(mapName)
{
    publishForMap(mapName);
    level notify("loading_screen_prepared");
}

// A joining player has already received the background in the game state, so the next
// one to join, or this player reconnecting, gets another. During a map change the
// background prepared for the next map stays.
onPlayerConnect()
{
    if(level.loadingScreenMapChanging)
    {
        return;
    }
    publishBackground();
}

// Players loading the next map see a different background from the one shown before.
// It does not depend on the database, so it is published even when the text cannot be read.
publishBackground()
{
    level.loadingScreenBackground = nextBackground(level.loadingScreenBackground, level.loadingScreenBackgroundCount);
    _setText("variant", "" + level.loadingScreenBackground);
}

// A random background number from 1 to backgroundCount, never previousBackground again.
// A previousBackground outside that range (0 before the first pick) allows every background.
nextBackground(previousBackground, backgroundCount)
{
    if(backgroundCount <= 1)
    {
        return 1;
    }
    if(previousBackground < 1 || previousBackground > backgroundCount)
    {
        return randomInt(backgroundCount) + 1;
    }
    // Draw from the other backgrounds and step over the previous one.
    candidate = randomInt(backgroundCount - 1) + 1;
    if(candidate >= previousBackground)
    {
        candidate++;
    }
    return candidate;
}

// A later request owns publication even if an older database reply arrives last.
// A failed read keeps the previous values; the map name in them decides visibility.
publishForMap(mapName)
{
    level.loadingScreenRequest++;
    requestVersion = level.loadingScreenRequest;

    mapRows = openCJ\mySQL::mysqlAsyncRead(mapQuery(mapName));
    if(!isDefined(mapRows) || requestVersion != level.loadingScreenRequest)
    {
        return;
    }
    routeRows = openCJ\mySQL::mysqlAsyncRead(routeQuery(mapName));
    if(!isDefined(routeRows) || requestVersion != level.loadingScreenRequest)
    {
        return;
    }

    mapInfo = decodeMapRow(mapRows);
    routes = decodeRouteRows(routeRows);
    header = headerFields(mapInfo, routes);
    columns = routeColumns(routes);

    // The map name goes last: until it matches, the menu shows none of the new values.
    _setText("mapper", mapInfo.mappers);
    _setText("notice", header.notice);
    _setText("players", header.players);
    _setText("finishes", header.finishes);
    _setText("record", header.record);
    for(slot = 1; slot <= level.loadingScreenRouteColumns; slot++)
    {
        column = columnForSlot(columns.routes, slot);
        _setText("name" + slot, column.name);
        _setText("time" + slot, column.time);
        _setText("holder" + slot, column.holder);
    }
    _setText("more", columns.more);
    _setText("columns", "" + columns.count);
    // The menu compares this with the mapname dvar, so keep the engine's spelling.
    _setText("map", mapName);
}

// The header shows three totals, or one notice instead when there is nothing to count:
// "312" players, "4,871" finishes, newest record "6 days ago" ("none" without one).
headerFields(mapInfo, routes)
{
    header = spawnStruct();
    header.notice = "";
    header.players = "";
    header.finishes = "";
    header.record = "";
    if(!routes.size)
    {
        header.notice = "No routes yet";
        return header;
    }
    if(!mapInfo.playerCount)
    {
        header.notice = "No finishes yet - be the first";
        return header;
    }
    header.players = groupThousands(mapInfo.playerCount);
    header.finishes = groupThousands(mapInfo.finishCount);
    newestRecordAgeDays = undefined;
    for(i = 0; i < routes.size; i++)
    {
        if(!isDefined(routes[i].recordAgeDays))
        {
            continue;
        }
        if(!isDefined(newestRecordAgeDays) || routes[i].recordAgeDays < newestRecordAgeDays)
        {
            newestRecordAgeDays = routes[i].recordAgeDays;
        }
    }
    header.record = "none";
    if(isDefined(newestRecordAgeDays))
    {
        header.record = ageText(newestRecordAgeDays);
    }
    return header;
}

// One column per route, easiest first, up to the menu's route columns. When there are more
// routes, the columns hold the first ones and a last column counts the rest.
// Returns routes (the column texts), more ("+2 more routes" or "") and count (columns used).
routeColumns(routes)
{
    columns = spawnStruct();
    columns.routes = [];
    columns.more = "";
    shownCount = routes.size;
    if(shownCount > level.loadingScreenRouteColumns)
    {
        shownCount = level.loadingScreenRouteColumns;
    }
    for(i = 0; i < shownCount; i++)
    {
        columns.routes[i] = routeColumn(routes[i]);
    }
    hiddenCount = routes.size - shownCount;
    if(hiddenCount > 0)
    {
        columns.more = "+" + hiddenCount + " more " + plural(hiddenCount, "route", "routes");
    }
    columns.count = shownCount;
    if(hiddenCount > 0)
    {
        columns.count++;
    }
    return columns;
}

// "EASY" in the route's color, "0:58.312" and "Zyrox - 288 finished". A route without a
// record shows "no record yet" and, if anyone finished it in an easier mode, that count.
routeColumn(route)
{
    column = spawnStruct();
    column.name = openCJ\statistics::routeColorCode(route.color) + toUpper(route.name) + "^7";
    column.time = "no record yet";
    column.holder = "";
    finishedText = "";
    if(route.playerCount > 0)
    {
        finishedText = groupThousands(route.playerCount) + " finished";
    }
    if(isDefined(route.recordTimeMs))
    {
        column.time = formatTimeString(route.recordTimeMs, false);
        column.holder = route.recordHolder;
        if(finishedText != "")
        {
            column.holder += " - " + finishedText;
        }
    }
    else
    {
        column.holder = finishedText;
    }
    return column;
}

// The column texts for a menu slot, empty for an unused slot so old values disappear.
columnForSlot(routeTexts, slot)
{
    if(slot <= routeTexts.size)
    {
        return routeTexts[slot - 1];
    }
    empty = spawnStruct();
    empty.name = "";
    empty.time = "";
    empty.holder = "";
    return empty;
}

plural(count, singular, pluralWord)
{
    if(count == 1)
    {
        return singular;
    }
    return pluralWord;
}

_setText(field, text)
{
    if(text == "")
    {
        text = level.loadingScreenEmptyText;
    }
    if(!setLoadingScreenText("opencj_load_" + field, text))
    {
        printf("WARNING: loading screen text for " + field + " was refused\n");
    }
}

// Mappers and totals of all non-tutorial finishes of the map, in any category.
mapQuery(mapName)
{
    escapedMapName = openCJ\mySQL::escapeString(toLower(mapName));
    return "SELECT " +
            "(SELECT GROUP_CONCAT(a.name ORDER BY a.name SEPARATOR ', ') " +
                "FROM mapMappers mm " +
                "JOIN mappers a ON a.mapperID = mm.mapperID " +
                "WHERE mm.mapID = m.mapID), " +
            "COUNT(DISTINCT pr.playerID), " +
            "COUNT(pr.runID) " +
        "FROM mapids m " +
        "LEFT JOIN playerRuns pr " +
            "ON pr.mapID = m.mapID " +
            "AND pr.finishcpID IS NOT NULL " +
            "AND pr.finishTimeStamp IS NOT NULL " +
            "AND pr.tutorial = 0 " +
        "WHERE m.mapname = " + dbStr(escapedMapName) + " " +
        "GROUP BY m.mapID";
}

// One row per published normal route, easiest first: players who finished it in any
// non-tutorial category, then the record as the default leaderboard ranks it: fastest
// time over every FPS mode without easier modes, oldest run first on equal times.
routeQuery(mapName)
{
    escapedMapName = openCJ\mySQL::escapeString(toLower(mapName));
    return "WITH finishes AS (" +
            "SELECT " +
                "c.finishRouteID AS routeID, " +
                "pr.playerID, " +
                "pr.finishTimeStamp, " +
                "cs.timePlayed, " +
                "cs.runID, " +
                "cs.cpID, " +
                "(pr.ele = 0 AND pr.anyPct = 0 AND pr.hb = 0 AND pr.hardTAS = 0 " +
                    "AND pr.oldschool = 0) AS isCompetitive " +
            "FROM mapids m " +
            "JOIN checkpoints c " +
                "ON c.mapID = m.mapID " +
                "AND c.retired = 0 " +
                "AND c.finishRouteID IS NOT NULL " +
            "JOIN playerRuns pr ON pr.finishcpID = c.cpID " +
            "JOIN checkpointStatistics cs ON cs.runID = pr.runID AND cs.cpID = pr.finishcpID " +
            "WHERE m.mapname = " + dbStr(escapedMapName) + " " +
                "AND pr.finishTimeStamp IS NOT NULL " +
                "AND pr.tutorial = 0" +
        "), " +
        "records AS (" +
            "SELECT " +
                "f.routeID, " +
                "f.playerID, " +
                "f.timePlayed, " +
                "f.finishTimeStamp, " +
                "ROW_NUMBER() OVER (" +
                    "PARTITION BY f.routeID " +
                    "ORDER BY f.timePlayed ASC, f.runID ASC, f.cpID ASC) AS recordRank " +
            "FROM finishes f " +
            "WHERE f.isCompetitive" +
        ") " +
        "SELECT " +
            "r.routeName, " +
            "COALESCE(r.colorRGB, 16777215), " +
            "(SELECT COUNT(DISTINCT f.playerID) FROM finishes f WHERE f.routeID = r.routeID), " +
            "rec.timePlayed, " +
            "n.playerName, " +
            "TIMESTAMPDIFF(DAY, rec.finishTimeStamp, NOW()) " +
        "FROM routes r " +
        "JOIN mapids m ON m.mapID = r.mapID " +
        "LEFT JOIN records rec ON rec.routeID = r.routeID AND rec.recordRank = 1 " +
        "LEFT JOIN playerDisplayNames n ON n.playerID = rec.playerID " +
        "WHERE m.mapname = " + dbStr(escapedMapName) + " " +
            "AND r.routeType = 'normal' " +
            "AND r.routeName IS NOT NULL " +
            "AND r.routeName <> '' " +
            "AND EXISTS (" +
                "SELECT 1 FROM checkpoints e " +
                "WHERE e.mapID = r.mapID AND e.retired = 0 AND e.finishRouteID = r.routeID" +
            ") " +
        "ORDER BY " + openCJ\mapRoutes::difficultyRankSql("r.routeName") + ", " +
            "LOWER(r.routeName), r.routeID";
}

// A map the database does not know yet has no mappers and no finishes.
decodeMapRow(rows)
{
    mapInfo = spawnStruct();
    mapInfo.mappers = "";
    mapInfo.playerCount = 0;
    mapInfo.finishCount = 0;
    if(!rows.size)
    {
        return mapInfo;
    }
    if(isDefined(rows[0][0]))
    {
        mapInfo.mappers = plainText(rows[0][0], level.loadingScreenMaximumMapperCharacters);
    }
    mapInfo.playerCount = int(rows[0][1]);
    mapInfo.finishCount = int(rows[0][2]);
    return mapInfo;
}

decodeRouteRows(rows)
{
    routes = [];
    for(i = 0; i < rows.size; i++)
    {
        route = spawnStruct();
        route.name = openCJ\mapRoutes::label(rows[i][0]);
        route.color = openCJ\mapRoutes::unpackColor(rows[i][1]);
        route.playerCount = int(rows[i][2]);
        route.recordTimeMs = intOrUndefined(rows[i][3]);
        route.recordHolder = "";
        if(isDefined(rows[i][4]))
        {
            route.recordHolder = plainText(rows[i][4], level.loadingScreenMaximumNameCharacters);
        }
        route.recordAgeDays = intOrUndefined(rows[i][5]);
        if(route.name != "")
        {
            routes[routes.size] = route;
        }
    }
    return routes;
}

// 1240 -> "1,240"
groupThousands(number)
{
    digitsText = "" + number;
    grouped = "";
    for(i = 0; i < digitsText.size; i++)
    {
        digitsRemaining = digitsText.size - i;
        if(i > 0 && digitsRemaining % 3 == 0)
        {
            grouped += ",";
        }
        grouped += digitsText[i];
    }
    return grouped;
}

ageText(ageDays)
{
    daysPerMonth = 30;
    daysPerYear = 365;
    if(ageDays <= 0)
    {
        return "today";
    }
    if(ageDays == 1)
    {
        return "yesterday";
    }
    if(ageDays < 2 * daysPerMonth)
    {
        return ageDays + " days ago";
    }
    if(ageDays < 2 * daysPerYear)
    {
        return int(ageDays / daysPerMonth) + " months ago";
    }
    return int(ageDays / daysPerYear) + " years ago";
}

// Names without color codes and without characters that systeminfo cannot carry
// (backslash, quote, semicolon) or the font cannot draw.
plainText(text, maximumCharacters)
{
    firstPrintableAscii = 32;
    lastPrintableAscii = 126;
    ellipsis = "...";
    plain = "";
    text = stripColors(text);
    for(i = 0; i < text.size; i++)
    {
        character = text[i];
        asciiCode = getAscii(character);
        if(asciiCode < firstPrintableAscii || asciiCode > lastPrintableAscii)
        {
            continue;
        }
        if(character == "\\" || character == "\"" || character == ";")
        {
            continue;
        }
        plain += character;
    }
    if(plain.size > maximumCharacters)
    {
        plain = getSubStr(plain, 0, maximumCharacters - ellipsis.size) + ellipsis;
    }
    return plain;
}
