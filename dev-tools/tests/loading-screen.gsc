// Isolated engine fixture: loading-screen text layout and its systeminfo publication.
// No database: the rows below are synthetic.
main()
{
    level.failures = 0;
    level.checks = 0;
    openCJ\statistics::onInit();
    level.loadingScreenRequest = 0;
    level.loadingScreenMapChanging = false;
    level.loadingScreenRouteColumns = 4;
    level.loadingScreenMaximumNameCharacters = 18;
    level.loadingScreenEmptyText = "-";
    checkNumbers();
    checkPlainText();
    checkHeader();
    checkColumns();
    checkBackgrounds();
    checkNative();
    finish();
}

checkNumbers()
{
    check(openCJ\loadingScreen::groupThousands(7) == "7", "small numbers stay ungrouped");
    check(openCJ\loadingScreen::groupThousands(1240) == "1,240", "thousands are grouped");
    check(openCJ\loadingScreen::groupThousands(1234567) == "1,234,567", "millions are grouped");
    check(openCJ\loadingScreen::groupThousands(100000) == "100,000", "group boundary");
    check(openCJ\loadingScreen::ageText(0) == "today", "record set today");
    check(openCJ\loadingScreen::ageText(1) == "yesterday", "record set yesterday");
    check(openCJ\loadingScreen::ageText(3) == "3 days ago", "record days");
    check(openCJ\loadingScreen::ageText(90) == "3 months ago", "record months");
    check(openCJ\loadingScreen::ageText(800) == "2 years ago", "record years");
}

// Each map load gets a background from 1 to the count, never the one shown just before.
checkBackgrounds()
{
    backgroundCount = 5;
    trials = 400;
    seen = [];
    previous = 0;
    inRange = true;
    repeated = false;
    for(trial = 0; trial < trials; trial++)
    {
        next = openCJ\loadingScreen::nextBackground(previous, backgroundCount);
        if(next < 1 || next > backgroundCount)
        {
            inRange = false;
        }
        if(next == previous)
        {
            repeated = true;
        }
        seen[next] = true;
        previous = next;
    }
    check(inRange, "backgrounds stay between 1 and " + backgroundCount);
    check(!repeated, "the same background never shows twice in a row");
    for(background = 1; background <= backgroundCount; background++)
    {
        check(isDefined(seen[background]), "background " + background + " is chosen within " + trials + " loads");
    }
    check(openCJ\loadingScreen::nextBackground(0, 1) == 1, "a single background is always chosen");
    first = openCJ\loadingScreen::nextBackground(0, backgroundCount);
    check(first >= 1 && first <= backgroundCount, "the first pick may be any background: " + first);
}

// Systeminfo cannot carry backslashes, quotes or semicolons.
checkPlainText()
{
    plain = openCJ\loadingScreen::plainText("^1Bad\\Na\"me;^7!", 24);
    check(plain == "BadName!", "names lose colors and unsafe characters: " + plain);
    long = openCJ\loadingScreen::plainText("ABCDEFGHIJKLMNOPQRSTUVWXYZ", 10);
    check(long == "ABCDEFG...", "long names are shortened: " + long);
}

// The header shows three totals, or a notice when there is nothing to count.
checkHeader()
{
    mapInfo = spawnStruct();
    mapInfo.mappers = "";
    mapInfo.playerCount = 0;
    mapInfo.finishCount = 0;
    header = openCJ\loadingScreen::headerFields(mapInfo, []);
    check(header.notice == "No routes yet", "map without routes: " + header.notice);
    check(header.players == "" && header.finishes == "" && header.record == "", "no totals without routes");

    routes = [];
    routes[0] = route("easy", (0, 1, 0), 0, undefined, "", undefined);
    header = openCJ\loadingScreen::headerFields(mapInfo, routes);
    check(header.notice == "No finishes yet - be the first", "map without finishes: " + header.notice);

    mapInfo.playerCount = 84;
    mapInfo.finishCount = 1240;
    routes[1] = route("hard", (1, 0, 0), 3, 178100, "PlayerC", 9);
    routes[2] = route("inter", (1, 1, 0), 40, 112000, "PlayerB", 3);
    header = openCJ\loadingScreen::headerFields(mapInfo, routes);
    check(header.notice == "", "a map with finishes has no notice: " + header.notice);
    check(header.players == "84", "player total: " + header.players);
    check(header.finishes == "1,240", "finish total: " + header.finishes);
    check(header.record == "3 days ago", "the newest record of all routes: " + header.record);

    // Finished only in easier modes: totals but no record.
    unrecorded = [];
    unrecorded[0] = route("easy", (0, 1, 0), 5, undefined, "", undefined);
    header = openCJ\loadingScreen::headerFields(mapInfo, unrecorded);
    check(header.record == "none", "no record on any route: " + header.record);
}

// One column per route up to four; a fifth column counts the rest.
checkColumns()
{
    routes = [];
    routes[0] = route("easy", (0, 1, 0), 288, 58312, "Zyrox", 6);
    columns = openCJ\loadingScreen::routeColumns(routes);
    check(columns.count == 1 && columns.routes.size == 1, "one route, one column: " + columns.count);
    check(columns.more == "", "no overflow column for one route");
    first = columns.routes[0];
    check(first.name == "^2EASY^7", "route name in its color: " + first.name);
    check(first.time == "0:58.312", "record time: " + first.time);
    check(first.holder == "Zyrox - 288 finished", "holder and finishers: " + first.holder);

    secret = openCJ\loadingScreen::routeColumn(route("secret", undefined, 0, undefined, "", undefined));
    check(secret.name == "^7SECRET^7", "uncoloured route stays white: " + secret.name);
    check(secret.time == "no record yet", "route without a record: " + secret.time);
    check(secret.holder == "", "nobody finished it: " + secret.holder);
    easier = openCJ\loadingScreen::routeColumn(route("hard", (1, 0, 0), 2, undefined, "", undefined));
    check(easier.time == "no record yet" && easier.holder == "2 finished",
          "finished only in easier modes: " + easier.time + " / " + easier.holder);

    check(openCJ\loadingScreen::routeColumns([]).count == 0, "no routes, no columns");

    many = [];
    for (i = 0; i < 7; i++)
    {
        many[i] = route("route" + i, (1, 1, 1), 1, 60000, "Player" + i, 1);
    }
    columns = openCJ\loadingScreen::routeColumns(many);
    check(columns.routes.size == level.loadingScreenRouteColumns, "four route columns: " + columns.routes.size);
    check(columns.count == level.loadingScreenRouteColumns + 1, "plus the overflow column: " + columns.count);
    check(columns.more == "+3 more routes", "overflow count: " + columns.more);
    many[5] = undefined;
    many[6] = undefined;
    columns = openCJ\loadingScreen::routeColumns(many);
    check(columns.more == "+1 more route", "one hidden route is singular: " + columns.more);

    unused = openCJ\loadingScreen::columnForSlot(columns.routes, 5);
    check(unused.name == "" && unused.time == "" && unused.holder == "", "an unused slot is cleared");
    for (i = 0; i < columns.routes.size; i++)
    {
        column = columns.routes[i];
        check(column.name.size + column.time.size + column.holder.size <= 255, "column " + i + " fits systeminfo");
    }
}

checkNative()
{
    check(setLoadingScreenText("opencj_load_test", "Easy 0:41.620"), "loading-screen name accepted");
    check(getCvar("opencj_load_test") == "Easy 0:41.620", "value is stored");
    check(!setLoadingScreenText("cl_allowdownload", "0"), "other dvars are refused");
    check(!setLoadingScreenText("opencj_load_", "x"), "bare prefix is refused");
    check(!setLoadingScreenText("opencj_load_Upper", "x"), "upper case names are refused");
    check(!setLoadingScreenText("opencj_load_test", "a\\b"), "backslash is refused");
    check(!setLoadingScreenText("opencj_load_test", "a\"b"), "quote is refused");
    check(!setLoadingScreenText("opencj_load_test", "a;b"), "semicolon is refused");
    longText = "";
    for (i = 0; i < 256; i++)
    {
        longText += "x";
    }
    check(!setLoadingScreenText("opencj_load_test", longText), "overlong text is refused");
    check(getCvar("opencj_load_test") == "Easy 0:41.620", "refused values change nothing");
    // An empty value would drop the key from systeminfo and leave clients with the old one.
    openCJ\loadingScreen::_setText("test", "");
    check(getCvar("opencj_load_test") == "-", "an empty value is sent as the placeholder: " + getCvar("opencj_load_test"));
}

route(name, color, playerCount, recordTimeMs, recordHolder, recordAgeDays)
{
    routeInfo = spawnStruct();
    routeInfo.name = name;
    routeInfo.color = color;
    routeInfo.playerCount = playerCount;
    routeInfo.recordTimeMs = recordTimeMs;
    routeInfo.recordHolder = recordHolder;
    routeInfo.recordAgeDays = recordAgeDays;
    return routeInfo;
}

check(condition, label)
{
    level.checks++;
    if (!condition)
    {
        level.failures++;
        printf("LOADING SCREEN FAIL " + label + "\n");
    }
}

finish()
{
    printf("LOADING SCREEN COMPLETE failures=" + level.failures + " checks=" + level.checks + "\n");
}
