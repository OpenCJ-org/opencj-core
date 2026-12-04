// The map browser reads the same published normal routes as gameplay.
onInit()
{
    level.mapRoutes = [];
    level.mapRoutesReady = false;
    level.mapRoutesRequest = 0;
    level thread refresh();
}

// Named difficulty routes precede custom names; row order resolves duplicate labels.
query()
{
    return "SELECT m.mapname, r.routeName, COALESCE(r.colorRGB, 16777215) " +
        "FROM routes r " +
        "JOIN mapids m ON m.mapID = r.mapID " +
        "WHERE r.routeType = 'normal' " +
        "AND r.routeName IS NOT NULL AND r.routeName <> '' " +
        "AND EXISTS (" +
            "SELECT 1 FROM checkpoints e " +
            "WHERE e.mapID = r.mapID AND e.retired = 0 AND e.finishRouteID = r.routeID" +
        ") " +
        "ORDER BY m.mapname, " + difficultyRankSql("r.routeName") + ", " +
            "LOWER(r.routeName), r.colorRGB IS NULL, r.routeID";
}

// Route names in difficulty order, easiest first; names in one entry share a rank.
// The map browser and the HUD's route choices both sort by this list. Other names
// follow these, alphabetically.
difficultyOrder()
{
    order = [];
    order[order.size] = "normal";
    order[order.size] = "basic";
    order[order.size] = "easy";
    order[order.size] = "inter";
    order[order.size] = "inter+";
    order[order.size] = "hard";
    order[order.size] = "hard+";
    order[order.size] = "adv,advanced";
    order[order.size] = "adv+,advanced+";
    return order;
}

difficultyRank(routeName)
{
    order = difficultyOrder();
    lowerName = toLower(routeName);
    for (rank = 0; rank < order.size; rank++)
    {
        names = strTok(order[rank], ",");
        for (i = 0; i < names.size; i++)
        {
            if (names[i] == lowerName)
            {
                return rank;
            }
        }
    }
    return order.size;
}

// The same ranking as difficultyRank, as an SQL expression over a route name column.
difficultyRankSql(routeNameColumn)
{
    order = difficultyOrder();
    expression = "CASE LOWER(" + routeNameColumn + ") ";
    for (rank = 0; rank < order.size; rank++)
    {
        names = strTok(order[rank], ",");
        for (i = 0; i < names.size; i++)
        {
            expression += "WHEN '" + names[i] + "' THEN " + rank + " ";
        }
    }
    return expression + "ELSE " + order.size + " END";
}

// Order route choices easiest first, then alphabetically; equal names keep their order.
sortByDifficulty(routes)
{
    sorted = [];
    for (i = 0; i < routes.size; i++)
    {
        route = routes[i];
        insertAt = sorted.size;
        while (insertAt > 0 && routePrecedes(route, sorted[insertAt - 1]))
        {
            sorted[insertAt] = sorted[insertAt - 1];
            insertAt--;
        }
        sorted[insertAt] = route;
    }
    return sorted;
}

routePrecedes(route, otherRoute)
{
    rank = difficultyRank(route.name);
    otherRank = difficultyRank(otherRoute.name);
    if (rank != otherRank)
    {
        return rank < otherRank;
    }
    return isBefore(toLower(route.name), toLower(otherRoute.name));
}

// GSC has no string comparison operator; compare character codes.
isBefore(text, otherText)
{
    for (i = 0; i < text.size && i < otherText.size; i++)
    {
        code = getAscii(text[i]);
        otherCode = getAscii(otherText[i]);
        if (code != otherCode)
        {
            return code < otherCode;
        }
    }
    return text.size < otherText.size;
}

// A later refresh owns publication even if an older database reply arrives last.
refresh()
{
    if(!isDefined(level.mapRoutesRequest))
    {
        level.mapRoutesRequest = 0;
    }
    level.mapRoutesRequest++;
    requestVersion = level.mapRoutesRequest;

    // Menu policy supplies scoped disposable reads; this owner is the level.
    // Cancel queued work and wake old callers. Running SQL keeps its bounded
    // connection lifetime, then discards the obsolete result.
    refreshScope = "map-routes";
    mysql_async_cancel(refreshScope, level.sqlConstants.scopeExact,
                       level.sqlConstants.retainCompletion);
    result = openCJ\mySQL::_request(
        query(), level.sqlConstants.policyMenu, "", refreshScope,
        level.sqlConstants.defaultQueueWaitMs, true);
    if(!isDefined(result) || requestVersion != level.mapRoutesRequest)
    {
        return;
    }
    applyRows(result.rows);
}

applyRows(rows)
{
    if(!loadRows(rows))
    {
        return false;
    }
    players = getEntArray("player", "classname");
    for(i = 0; i < players.size; i++)
    {
        if(isDefined(players[i].currentMenu) && players[i].currentMenu == "opencj_maplist")
        {
            players[i] openCJ\menus\mapList::_updateMapList(false);
        }
    }
    return true;
}

// Keep the last complete snapshot when a read fails; a successful empty read replaces it.
loadRows(rows)
{
    if(!isDefined(rows))
    {
        return false;
    }

    routesByMap = [];
    seenRoutes = [];
    for(i = 0; i < rows.size; i++)
    {
        mapName = toLower(rows[i][0]);
        routeName = rows[i][1];
        packedColor = rows[i][2];
        routeKey = mapName + ":" + toLower(routeName);
        if(routeName == "" || isDefined(seenRoutes[routeKey]))
        {
            continue;
        }
        seenRoutes[routeKey] = true;
        if(!isDefined(routesByMap[mapName]))
        {
            routesByMap[mapName] = [];
        }

        route = spawnStruct();
        route.name = routeName;
        route.label = label(routeName);
        route.color = unpackColor(packedColor);
        route.palette = paletteIndex(route.color);
        routesByMap[mapName][routesByMap[mapName].size] = route;
    }

    level.mapRoutes = routesByMap;
    level.mapRoutesReady = true;
    return true;
}

// Decode the database's packed 24-bit RGB into the engine's normalized channels.
unpackColor(packedColor)
{
    maximumPackedRgb = 16777215;
    if(!isDefined(packedColor))
    {
        return (1, 1, 1);
    }
    packedColor = int(packedColor);
    if(packedColor < 0 || packedColor > maximumPackedRgb)
    {
        return (1, 1, 1);
    }

    byteRadix = 256;
    maximumChannelValue = 255.0;
    red = int(packedColor / (byteRadix * byteRadix)) / maximumChannelValue;
    green = (int(packedColor / byteRadix) % byteRadix) / maximumChannelValue;
    blue = (packedColor % byteRadix) / maximumChannelValue;
    return (red, green, blue);
}

// Route labels must fit the menu row and cannot inject game color codes.
label(routeName)
{
    plainText = "";
    firstPrintableAscii = 32;
    lastPrintableAscii = 126;
    maximumLabelCharacters = 18;
    ellipsis = "...";

    for(i = 0; i < routeName.size; i++)
    {
        character = routeName[i];
        if(character == "^")
        {
            i++;
            continue;
        }
        asciiCode = getAscii(character);
        if(asciiCode < firstPrintableAscii || asciiCode > lastPrintableAscii)
        {
            continue;
        }
        plainText += character;
    }
    if(plainText.size > maximumLabelCharacters)
    {
        plainText = getSubStr(plainText, 0, maximumLabelCharacters - ellipsis.size) + ellipsis;
    }
    return plainText;
}

overview(mapName)
{
    view = spawnStruct();
    view.rows = [];
    view.total = 0;
    view.title = "";
    view.message = "";
    if(!isDefined(mapName))
    {
        return view;
    }
    view.title = "Routes";
    if(!isDefined(level.mapRoutesReady) || !level.mapRoutesReady)
    {
        view.message = "Routes unavailable";
        return view;
    }

    routes = level.mapRoutes[toLower(mapName)];
    if(!isDefined(routes) || !routes.size)
    {
        view.message = "No routes available";
        return view;
    }

    maximumVisibleRoutes = 10;
    view.total = routes.size;
    view.title = "Routes (" + view.total + ")";
    if(view.total > maximumVisibleRoutes)
    {
        view.title = "Routes (first " + maximumVisibleRoutes + " of " + view.total + ")";
    }
    for(i = 0; i < min(maximumVisibleRoutes, routes.size); i++)
    {
        view.rows[view.rows.size] = routes[i];
    }
    return view;
}

// CoD4 menus support dynamic alpha, not RGB. Palette slots match ROUTE_ROW in
// opencj_maplist.menu; custom colors select the nearest normalized RGB value.
paletteIndex(color)
{
    packedColors = [];
    packedColors[0] = 16777215;
    packedColors[1] = 255;
    packedColors[2] = 65535;
    packedColors[3] = 65280;
    packedColors[4] = 16776960;
    packedColors[5] = 16746496;
    packedColors[6] = 16742263;
    packedColors[7] = 11163135;
    packedColors[8] = 52479;
    packedColors[9] = 16711680;
    packedColors[10] = 11141120;
    packedColors[11] = 16744652;

    nearestPaletteIndex = 0;
    // The initial value exceeds any squared distance between normalized RGB colors (at most 3).
    nearestDistanceSquared = 999;
    for(i = 0; i < packedColors.size; i++)
    {
        paletteColor = unpackColor(packedColors[i]);
        candidateDistanceSquared = distanceSquared(color, paletteColor);
        if(candidateDistanceSquared < nearestDistanceSquared)
        {
            nearestDistanceSquared = candidateDistanceSquared;
            nearestPaletteIndex = i;
        }
    }
    return nearestPaletteIndex;
}
