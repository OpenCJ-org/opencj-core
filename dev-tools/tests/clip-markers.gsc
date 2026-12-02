// Isolated clip hologram and demo kind checks: nearby clips share a hologram,
// the hologram count stays bounded, the walk-in footprint matches the figure, and
// demo kind names resolve as !demo and !prefdemotype accept them. No database.
main()
{
    level.failures = 0;
    level.checks = 0;
    level.commands = [];
    // Without clip storage, onInit only registers the setting and its limits.
    level.clipStorageReady = false;
    openCJ\settings::onInit();
    openCJ\clipMarkers::onInit();
    check(isDefined(level.settings["showdemos"]), "!showdemos setting is registered");
    check(level.settings["showdemos"].defaultVal == false, "holograms are off by default");
    verifyMerging();
    verifyMarkerLimit();
    verifyWalkInFootprint();
    verifyDemoKindNames();
    printf("CLIP MARKERS COMPLETE failures=" + level.failures + " checks=" + level.checks + "\n");
}

// Database-shaped row: clipID, description, author, then origin X, Y and Z.
clipRow(clipID, x, y, z)
{
    row = [];
    row[0] = "" + clipID;
    row[1] = "Clip " + clipID;
    row[2] = "Author " + clipID;
    row[3] = "" + x;
    row[4] = "" + y;
    row[5] = "" + z;
    return row;
}

verifyMerging()
{
    rows = [];
    rows[0] = clipRow(11, 0, 0, 0);     // Most viewed: owns the shared spot.
    rows[1] = clipRow(12, 30, 0, 10);   // Within 48 units: merged into 11.
    rows[2] = clipRow(13, 0, 0, 100);   // Directly above, but a different floor.
    rows[3] = clipRow(14, 100, 0, 0);   // Separate spot.
    markers = openCJ\clipMarkers::buildMarkers(rows);
    check(markers.size == 3, "nearby clips share one hologram");
    check(markers[0].clipID == 11 && markers[0].otherClips == 1,
          "the most viewed clip owns a shared spot and counts the others");
    check(markers[0].description == "Clip 11" && markers[0].authorName == "Author 11",
          "description and author come from their columns");
    check(markers[1].clipID == 13 && markers[2].clipID == 14, "other spots keep row order");
    check(markers[1].origin == (0, 0, 100), "origin is decoded from X, Y and Z");
}

verifyMarkerLimit()
{
    rows = [];
    for(i = 0; i < 30; i++)
    {
        rows[i] = clipRow(100 + i, i * 200, 0, 0);
    }
    markers = openCJ\clipMarkers::buildMarkers(rows);
    check(markers.size == level.clipMarkerSettings.maxMarkers && markers.size == 24,
          "at most 24 holograms per map");
    check(markers[23].clipID == 123, "the most viewed clips are kept");
}

verifyWalkInFootprint()
{
    markers = openCJ\clipMarkers::buildMarkers(singleRow(clipRow(7, 0, 0, 0)));
    check(isDefined(footprint(markers, (10, 10, 0))), "walking into the figure triggers");
    check(!isDefined(footprint(markers, (20, 0, 0))), "passing beside the figure does not");
    check(!isDefined(footprint(markers, (0, 0, -20))), "a lower floor does not trigger");
    check(isDefined(footprint(markers, (0, 0, -12))), "a small step down still triggers");
    check(isDefined(footprint(markers, (0, 0, 59))), "jumping through the figure triggers");
    check(!isDefined(footprint(markers, (0, 0, 61))), "standing above its head does not");
}

singleRow(row)
{
    rows = [];
    rows[0] = row;
    return rows;
}

footprint(markers, origin)
{
    settings = level.clipMarkerSettings;
    return openCJ\clipMarkers::findMarkerNear(markers, origin, settings.triggerRadius,
                                              settings.triggerBelow, settings.triggerAbove);
}

verifyDemoKindNames()
{
    check(openCJ\demos::demoKindFromText("WT") == "walkthrough", "wt names a walkthrough");
    check(openCJ\demos::demoKindFromText("speedrun") == "speedrun", "full speedrun name");
    check(openCJ\demos::demoKindFromText("sr") == "speedrun", "sr names a speedrun");
    check(openCJ\demos::demoKindFromText("rpg") == "lowrpg", "rpg names low RPG");
    check(openCJ\demos::demoKindFromText("low") == "lowrpg", "low names low RPG");
    check(!isDefined(openCJ\demos::demoKindFromText("history")), "other names are rejected");
    check(openCJ\menus\leaderboard::demoKindForSort("rpgs") == "lowrpg", "RPG sort: low RPG");
    check(openCJ\menus\leaderboard::demoKindForSort("time") == "speedrun", "time sort: speedrun");
    check(openCJ\menus\leaderboard::demoKindForSort("loads") == "walkthrough",
          "load sort: walkthrough");
}

check(condition, message)
{
    level.checks++;
    if(!condition)
    {
        level.failures++;
    }
    printf("CLIP MARKERS CHECK " + int(condition) + ": " + message + "\n");
}
