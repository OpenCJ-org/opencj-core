main()
{
    level.failures = 0;
    level.checks = 0;
    openCJ\mySQL::_initConstants();
    openCJ\savePosition::onInit();
    // Records for another map reopen the leaderboard; menus are precached before the first wait.
    precacheMenu("opencj_leaderboard");
    wait 1;
    player = addTestClient();
    check(isDefined(player), "board client connects");
    if(isDefined(player))
    {
        wait 0.2;
        player prepareBoard();
        player verifyLeaderboardRows();
        player verifyFailedReadPreservesBoard();
        player verifyDemoButtons();
        player verifyOtherMapRecords();
        player verifyBoardListener();
        verifyFPSLabels();
        player verifyRunRows();
    }
    printf("BOARDS COMPLETE failures=" + level.failures + " checks=" + level.checks + "\n");
}

prepareBoard()
{
    self.currentMenu = "opencj_leaderboard";
    self.currentBoard = [];
    self.currentBoard["filter"]["route"] = 1;
    self.currentBoard["filter"]["ele"] = 1;
    self.currentBoard["filter"]["any"] = 1;
    self.currentBoard["filter"]["hb"] = 1;
    self.currentBoard["filter"]["tas"] = 1;
    self.currentBoard["filter"]["os"] = 1;
    self.currentBoard["filter"]["fps"] = "any";
    self.currentBoard["routes"][0] = "Fixture route";
    self.currentBoard["sortBy"] = "time";
    self.currentBoard["sort"] = 1;
    self.currentBoard["page"]["cur"] = 2;
    self.currentBoard["maxEntriesPerPage"] = 10;
    self.currentBoard["updateFunc"] = openCJ\menus\leaderboard::fetchUpdatedData;
    level.boardsDvarPrefix = "opencj_ui_board_";

    finish = spawnStruct();
    finish.id = 71;
    level.routeEnders["Fixture route"][0] = finish;
    self.fixtureRows = [];
}

// Return a database-shaped row with distinct values that expose column swaps.
leaderboardRow()
{
    row = [];
    row[0] = "13";                  // Total matching players.
    row[1] = "Fixture Player";
    row[2] = "123456";              // Elapsed milliseconds.
    row[3] = "2";                   // Explosive jumps.
    row[4] = "3";                   // Loads.
    row[5] = "2026-01-02 03:04:05";
    row[6] = "mix";
    row[7] = "1";                   // Elevate.
    row[8] = "0";                   // Any percent.
    row[9] = "1";                   // Halfbeat.
    row[10] = "0";                  // Hard TAS.
    row[11] = "901";                // Playback run ID.
    row[12] = "1";                  // Old school.
    return row;
}

// Replace only the SQL boundary; row conversion still runs in production code.
boardQuery(query, menu)
{
    if(!isDefined(self.fixtureQuery))
    {
        printf("BOARDS SQL " + query + "\n");
    }
    if(self.currentMenu == "opencj_runsboard" && !isDefined(self.fixtureRunsQuery))
    {
        printf("BOARDS RUNS SQL " + query + "\n");
        self.fixtureRunsQuery = query;
    }
    self.fixtureQuery = query;
    self.fixtureQueryMenu = menu;
    return self.fixtureRows;
}

// Replace the route read for another map's records; returns two finish checkpoints.
routeQuery(query)
{
    self.fixtureRouteQuery = query;
    rows = [];
    rows[0] = [];
    rows[0][0] = "Easy";
    rows[0][1] = "41";
    rows[1] = [];
    rows[1][0] = "Easy";
    rows[1][1] = "42";
    return rows;
}

// Native escaping needs a database connection; fixture map names need none.
escapeWithoutConnection(text)
{
    return text;
}

recordDemoSelection(runID, playFullRun, kind)
{
    self.fixtureDemoID = runID;
    self.fixtureDemoFromBoard = playFullRun;
    self.fixtureDemoKind = kind;
}

verifyLeaderboardRows()
{
    self.fixtureRows[0] = leaderboardRow();
    self openCJ\menus\board_base::updateBoard();
    check(self.currentBoard["nrTotalEntries"] == 13 && self.currentBoard["nrEntriesThisPage"] == 1,
          "query total and visible row count remain distinct");
    check(self.currentBoard["page"]["max"] == 2, "total rows determine maximum page");
    check(self.currentBoard["cols"][0]["nr"] == 11, "second page starts at item eleven");
    check(self.currentBoard["cols"][0]["name"] == "^7Fixture Player^7",
          "player name keeps surrounding color reset");
    check(self.currentBoard["cols"][0]["time"] == 123456 &&
          self.currentBoard["cols"][0]["rpgs"] == 2 && self.currentBoard["cols"][0]["loads"] == 3,
          "time, explosive jumps and loads decode into their own columns");
    check(self.currentBoard["cols"][0]["date"] == "2026-01-02 03:04:05" &&
          self.currentBoard["cols"][0]["fps"] == "Standard", "date and FPS label decode");
    check(self.currentBoard["cols"][0]["ele"] == "X" && self.currentBoard["cols"][0]["any"] == "^7" &&
          self.currentBoard["cols"][0]["hb"] == "X" && self.currentBoard["cols"][0]["tas"] == "^7" &&
          self.currentBoard["cols"][0]["os"] == "X",
          "run classifications decode separately");
    check(isSubStr(self.fixtureQuery, " AND pr.oldschool <= 1"),
          "allowing old school in the filter includes old school runs");
    self.currentBoard["filter"]["os"] = 0;
    self.fixtureRows[0] = leaderboardRow();
    self openCJ\menus\board_base::updateBoard();
    check(isSubStr(self.fixtureQuery, " AND pr.oldschool <= 0"),
          "the default old school filter excludes old school runs");
    self.currentBoard["filter"]["os"] = 1;
    check(self.currentBoard["demoRunIDs"][0] == 901, "visible row retains its playback run ID");
    check(self.currentBoard["cols"][9]["nr"] == -1 && self.currentBoard["cols"][9]["name"] == "",
          "unused menu slots are cleared");
    check(self.fixtureQueryMenu == "board", "leaderboard query uses board ownership");

    clientValues = self openCJ\menus\board_base::buildBoardClientValues();
    check(clientValues["time"] == "00:02:03\n", "client time column rounds milliseconds to seconds");
    check(clientValues["name"] == "^7Fixture Player^7\n" && clientValues["count"] == 1,
          "client columns contain only the visible rows");
    check(clientValues["fps_icon1"] == "opencj_icon_fps_standard" &&
          clientValues["fps_icon10"] == "", "unused client icon slots are cleared");
    check(self.currentBoard["cols"][0]["time"] == 123456,
          "client time formatting leaves the source milliseconds intact");
}

verifyFailedReadPreservesBoard()
{
    self.fixtureRows = undefined;
    result = self openCJ\menus\leaderboard::fetchUpdatedData();
    check(isDefined(result) && !result, "unavailable query reports failure");
    check(self.currentBoard["demoRunIDs"][0] == 901 && self.currentBoard["nrTotalEntries"] == 13,
          "failed query preserves the last published board");

    self.fixtureRows = [];
    self openCJ\menus\leaderboard::fetchUpdatedData();
    check(self.currentBoard["nrTotalEntries"] == 0 && self.currentBoard["nrEntriesThisPage"] == 0 &&
          self.currentBoard["demoRunIDs"].size == 0, "successful empty query clears results and demo IDs");
    clientValues = self openCJ\menus\board_base::buildBoardClientValues();
    check(clientValues["count"] == 0 && clientValues["name"] == "" &&
          clientValues["fps_icon1"] == "", "empty board clears its client columns and icons");
}

verifyDemoButtons()
{
    self.currentBoard["nrEntriesThisPage"] = 1;
    self.currentBoard["demoRunIDs"][0] = 901;
    self.fixtureDemoID = undefined;
    self openCJ\menus\leaderboard::handleDemo("playdemo1junk");
    wait 0.05;
    check(!isDefined(self.fixtureDemoID), "numeric-prefix demo button is rejected");

    self.fixtureDemoID = undefined;
    self openCJ\menus\leaderboard::handleDemo("playdemo0");
    self openCJ\menus\leaderboard::handleDemo("playdemo2");
    wait 0.05;
    check(!isDefined(self.fixtureDemoID), "demo selection rejects slots outside visible rows");

    self.currentMenu = "opencj_runsboard";
    self openCJ\menus\leaderboard::handleDemo("playdemo1");
    wait 0.05;
    check(!isDefined(self.fixtureDemoID), "another board cannot select a leaderboard demo");

    self.currentMenu = "opencj_leaderboard";
    self openCJ\menus\leaderboard::handleDemo("playdemo1");
    wait 0.05;
    check(self.fixtureDemoID == 901 && self.fixtureDemoFromBoard,
          "valid demo slot forwards the published run ID and full-run flag");

    // The board's sort chooses the demo kind; time is this fixture's default sort.
    check(self.fixtureDemoKind == "speedrun", "time sort plays the run as a speedrun");
    self.currentBoard["sortBy"] = "rpgs";
    self openCJ\menus\leaderboard::handleDemo("playdemo1");
    wait 0.05;
    check(self.fixtureDemoKind == "lowrpg", "RPG sort plays the run as a low-RPG demo");
    self.currentBoard["sortBy"] = "loads";
    self openCJ\menus\leaderboard::handleDemo("playdemo1");
    wait 0.05;
    check(self.fixtureDemoKind == "walkthrough", "load sort plays the run as a walkthrough");
    self.currentBoard["sortBy"] = "date";
    self openCJ\menus\leaderboard::handleDemo("playdemo1");
    wait 0.05;
    check(self.fixtureDemoKind == "walkthrough", "date sort plays the run as a walkthrough");
    self.currentBoard["sortBy"] = "time";
}

// Records for another map: only maps this player may see, read from the database,
// filtered by that map's finish checkpoints and without demo playback.
verifyOtherMapRecords()
{
    rows = [];
    rows[0] = mapRow("mp_killhouse", 1);
    rows[1] = mapRow("mp_crash", 1);
    rows[2] = mapRow("mp_bog", 0);
    openCJ\maps::loadMapRows(rows);
    self.permissions = 0;

    self.fixtureRouteQuery = undefined;
    self openCJ\menus\leaderboard::openForMap("mp_bog");
    check(!isDefined(self.fixtureRouteQuery) && !isDefined(self.boardPendingMap),
          "a non-pool map's records are refused before any query");

    self openCJ\menus\leaderboard::openForMap("mp_crash");
    check(isDefined(self.fixtureRouteQuery) && isSubStr(self.fixtureRouteQuery, "'mp_crash'"),
          "a pool map's routes are read from the database");
    pending = self.boardPendingMap;
    check(isDefined(pending) && pending.mapName == "mp_crash" && pending.routes.size == 1 &&
          pending.finishCheckpointIDs["Easy"] == "41, 42",
          "finish checkpoints are grouped per route");

    self.fixtureRouteQuery = undefined;
    self.permissions = openCJ\permissions::permissionNamed("uber").flag;
    self openCJ\menus\leaderboard::openForMap("mp_bog");
    check(isDefined(self.fixtureRouteQuery), "an uber-admin may see a non-pool map's records");
    self.permissions = 0;
    self.boardPendingMap = undefined;

    self.currentMenu = "opencj_leaderboard";
    self.currentBoard["otherMap"] = pending;
    self.currentBoard["routes"][0] = "Easy";
    self.currentBoard["filter"]["route"] = 1;
    self.fixtureRows = [];
    self.fixtureQuery = undefined;
    self openCJ\menus\leaderboard::fetchUpdatedData();
    check(isDefined(self.fixtureQuery) && isSubStr(self.fixtureQuery, "cs.cpID IN (41, 42)"),
          "another map's board filters by its own finish checkpoints");

    self.currentBoard["nrEntriesThisPage"] = 1;
    self.currentBoard["demoRunIDs"][0] = 901;
    self.fixtureDemoID = undefined;
    self openCJ\menus\leaderboard::handleDemo("playdemo1");
    wait 0.05;
    check(!isDefined(self.fixtureDemoID), "another map's demos do not play here");
    self.currentBoard["otherMap"] = undefined;
    self.currentBoard["routes"][0] = "Fixture route";
}

mapRow(mapName, inRotation)
{
    row = [];
    row[0] = mapName;
    row[1] = "Unknown";
    row[2] = inRotation;
    row[3] = "Fixture Author";
    return row;
}

verifyBoardListener()
{
    self.fixtureDemoID = undefined;
    self thread openCJ\menus\board_base::onMenuResponse();
    self notify("menuresponse", "unrelated_menu", "click_playdemo1");
    wait 0.05;
    check(!isDefined(self.fixtureDemoID), "unrelated menu response cannot select a board demo");

    self.fixtureDemoID = undefined;
    self notify("menuresponse", self.currentMenu, "click_playdemo1");
    wait 0.05;
    check(self.fixtureDemoID == 901, "current board response selects its visible demo");
    self notify("disconnect");
}

verifyFPSLabels()
{
    check(openCJ\menus\board_base::dbFPSToFullName("125") == "Classic", "125 maps to Classic");
    check(openCJ\menus\board_base::dbFPSToFullName("mix") == "Standard", "mix maps to Standard");
    check(openCJ\menus\board_base::dbFPSToFullName("hax") == "Any" &&
          openCJ\menus\board_base::dbFPSToFullName("unknown") == "Any", "existing FPS fallback remains Any");
    check(openCJ\menus\board_base::fpsNameToIcon("Classic") == "opencj_icon_fps_classic" &&
          openCJ\menus\board_base::fpsNameToIcon("Standard") == "opencj_icon_fps_standard",
          "competitive FPS labels select their menu materials");
    check(openCJ\menus\board_base::fpsNameToIcon("Tutorial") == "opencj_icon_fps_tutorial" &&
          openCJ\menus\board_base::fpsNameToIcon("") == "", "tutorial and empty FPS slots remain distinct");
}

check(condition, message)
{
    level.checks++;
    if(!condition)
    {
        level.failures++;
    }
    printf("BOARDS CHECK " + int(condition) + ": " + message + "\n");
}

// Match the database SELECT order while keeping distinct values for every field.
runRow(runID, label, flags)
{
    row = [];
    row[0] = "13"; // Total unfinished runs.
    row[1] = runID;
    row[2] = label;
    row[3] = "123456"; // Played milliseconds.
    row[4] = "2"; // Explosive jumps.
    row[5] = "3"; // Loads.
    row[6] = "2026-01-02 03:04:05";
    row[7] = "125";
    row[8] = flags;
    return row;
}

verifyRunRows()
{
    self prepareBoard();
    self.currentMenu = "opencj_runsboard";
    self.currentBoard["updateFunc"] = openCJ\menus\runsboard::fetchUpdatedData;
    self.login_playerID = 7;
    level.mapid_mapID = 1;
    self.fixtureRows[0] = runRow("901", "Fixture run", 160); // Elevate and halfbeat.
    self.fixtureRows[1] = runRow("902", "", 1856); // Tutorial, any percent, hard TAS, old school.
    self openCJ\menus\board_base::updateBoard();

    check(self.currentBoard["nrTotalEntries"] == 13 && self.currentBoard["nrEntriesThisPage"] == 2,
          "run query total and visible count remain distinct");
    check(self.currentBoard["page"]["max"] == 2, "run total determines maximum page");
    check(self.currentBoard["cols"][0]["nr"] == 901 && self.currentBoard["cols"][1]["nr"] == 902,
          "restore columns contain run IDs rather than page item numbers");
    check(self.currentBoard["cols"][0]["name"] == "^7Fixture run^7",
          "named run keeps surrounding color reset");
    check(self.currentBoard["cols"][1]["name"] == "^7^5[Tutorial]^7 (Unnamed run)^7",
          "unnamed tutorial run receives its badge and fallback label");
    check(self.currentBoard["cols"][0]["time"] == 123456
          && self.currentBoard["cols"][0]["rpgs"] == 2
          && self.currentBoard["cols"][0]["loads"] == 3, "run numeric columns decode separately");
    check(self.currentBoard["cols"][0]["date"] == "2026-01-02 03:04:05",
          "run start date survives conversion");
    check(self.currentBoard["cols"][0]["fps"] == "Classic"
          && self.currentBoard["cols"][1]["fps"] == "Tutorial",
          "tutorial badge replaces the server-chosen FPS category");
    check(self.currentBoard["cols"][0]["ele"] == "X"
          && self.currentBoard["cols"][0]["hb"] == "X"
          && self.currentBoard["cols"][0]["any"] == "^7"
          && self.currentBoard["cols"][0]["tas"] == "^7"
          && self.currentBoard["cols"][0]["os"] == "^7",
          "ordinary run flags decode independently");
    check(self.currentBoard["cols"][1]["ele"] == "^7"
          && self.currentBoard["cols"][1]["hb"] == "^7"
          && self.currentBoard["cols"][1]["any"] == "X"
          && self.currentBoard["cols"][1]["tas"] == "X"
          && self.currentBoard["cols"][1]["os"] == "X",
          "tutorial run retains its other classifications");
    check(self.currentBoard["cols"][9]["nr"] == -1 && self.currentBoard["cols"][9]["name"] == "",
          "unused run slots are cleared");
    check(self.fixtureQueryMenu == "board", "run query uses board ownership");
    check(isSubStr(self.fixtureQuery, "(a.flags & 1024) <= 1024"),
          "runs board filter reads the old school save flag");

    self.fixtureRows = undefined;
    result = self openCJ\menus\runsboard::fetchUpdatedData();
    check(isDefined(result) && !result, "unavailable run read reports failure");
    check(self.currentBoard["nrTotalEntries"] == 13 && self.currentBoard["cols"][0]["nr"] == 901,
          "unavailable run read keeps the last published page");

    self.fixtureRows = [];
    self openCJ\menus\runsboard::fetchUpdatedData();
    check(self.currentBoard["nrTotalEntries"] == 0 && self.currentBoard["nrEntriesThisPage"] == 0,
          "successful empty run read clears counts");
    check(self.currentBoard["cols"][0]["nr"] == -1
          && self.currentBoard["cols"][0]["fps"] == "",
          "successful empty run read clears restore IDs and badges");
}
