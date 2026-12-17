#include openCJ\util;

// Real registry/handlers, editor mutations and draft files; the fixture observes
// chat replies and the route-opening handoff without opening a player session.
main()
{
    level.commandChecks = 0;
    level.commandFailures = 0;
    openCJ\commands_base::onInit();
    openCJ\checkpointCreation::onInit();
    wait 1;
    editor = spawnStruct();
    editor.name = "Command fixture";
    editor.login_playerID = 123456;
    editor.permissions = openCJ\permissions::permissionNamed("cpedit").flag;
    editor.settingsLoaded = true;
    editor.sessionState = "playing";
    editor.messages = [];
    editor.openRequests = [];
    editor prepareDraft();
    checkRegistrations();
    checkCheckpointNavigation(editor);
    checkAlternativeNavigation(editor);
    checkEditIntent(editor);
    checkDeleteAllAreas(editor);
    checkCornerAfterConfirm(editor);
    checkRestoredEdits(editor);
    checkAllowances(editor);
    checkTeleport(editor);
    checkCommandBoundaries(editor);
    checkDiscardDraft(editor);
    checkEmptyDraftNotKept(editor);
    checkLifecycle(editor);
    printf("CPC COMMANDS COMPLETE failures=" + level.commandFailures +
           " checks=" + level.commandChecks + "\n");
}

prepareDraft()
{
    self.cpc = spawnStruct();
    self.cpc.rows = [];
    self.cpc.history = [];
    self.cpc.selected = 0;
    self.cpc.testing = false;
    self.cpc.revision = 0;
    self.cpc.route = "command_test";
    self.cpc.routeHex = "#ff7777";
    self.cpc.path = "command_test";
    for (i = 0; i < 3; i++)
    {
        checkpoint = openCJ\checkpointCreation::_empty();
        checkpoint.points = area(i * 200);
        self.cpc.rows[i] = openCJ\checkpointCreation::_encode(checkpoint);
    }
    self.cpc.draft = openCJ\checkpointCreation::_decode(self.cpc.rows[0]);
}

area(x)
{
    points = [];
    points[0] = (x, 0, 0);
    points[1] = (x + 100, 0, 0);
    points[2] = (x + 100, 100, 0);
    points[3] = (x, 100, 0);
    return points;
}

// Reopening retains earlier pending edits and gives the new session one Undo
// back to the confirmed selection, without changing confirmed rows on open.
checkRestoredEdits(editor)
{
    editor prepareDraft();
    editor.cpc.path = "restored_area_deletion";
    original = openCJ\checkpointCreation::_decode(editor.cpc.rows[1]);
    original.alternatives[0] = area(600);
    original.alternatives[1] = area(800);
    original.alternatives[2] = area(1000);
    editor.cpc.rows[1] = openCJ\checkpointCreation::_encode(original);
    editor.cpc.selected = 1;
    editor.cpc.draft = openCJ\checkpointCreation::_decode(editor.cpc.rows[1]);
    editor openCJ\checkpointCreation::_action("deletearea");
    editor openCJ\checkpointCreation::_action("deletearea");
    revision = editor.cpc.revision;
    editor.cpc.history = [];
    check(editor openCJ\checkpointCreation::restoreDraftSnapshots(editor.cpc.route),
          "reopen reads the saved pending area deletions");
    check(editor.cpc.selected == 1 && editor.cpc.draft.alternatives.size == 1 &&
          editor.cpc.rows.size == 3 && editor.cpc.revision == revision,
          "opening preserves the recovered two-area selection without confirming or writing");
    check(editor.cpc.history.size == 1 && getSubStr(editor.cpc.status, 0, 8) == "Restored",
          "recovered edits are announced and have an actual Undo choice");
    check(openCJ\checkpointNetwork::sameCheckpoint(
              openCJ\checkpointCreation::_decode(editor.cpc.rows[1]), original),
          "opening preserves all four confirmed areas");
    editor openCJ\checkpointCreation::_action("undo");
    check(editor.cpc.selected == 1 && editor.cpc.rows.size == 3 &&
          openCJ\checkpointNetwork::sameCheckpoint(editor.cpc.draft, original),
          "Undo after reopen restores all confirmed areas without deleting a checkpoint");
    check(editor openCJ\checkpointCreation::detectionStartsNewCheckpoint(),
          "Undo recovered changes returns to browsing for crosshair selection");
    editor openCJ\checkpointCreation::_action("area");
    editor.cpc.history = [];
    editor openCJ\checkpointCreation::restoreDraftSnapshots(editor.cpc.route);
    check(editor.cpc.history.size == 0 && !editor openCJ\checkpointCreation::hasPendingSelectionChanges(),
          "reopening a cycled confirmed alternative does not invent pending changes");
    editor.cpc.editExisting = true;
    editor openCJ\checkpointCreation::_save();
    editor.cpc.history = [];
    editor openCJ\checkpointCreation::restoreDraftSnapshots(editor.cpc.route);
    check(editor.cpc.editExisting && editor.cpc.history.size == 0,
          "restored explicit Edit without changes is not reported as unapplied work");
    editor.cpc.path = "restored_property_only";
    editor.cpc.revision = 0;
    editor.cpc.selected = editor.cpc.rows.size;
    editor.cpc.draft = openCJ\checkpointCreation::_empty();
    editor.cpc.draft.allowSave = false;
    editor.cpc.editExisting = undefined;
    editor openCJ\checkpointCreation::_save();
    editor.cpc.history = [];
    editor openCJ\checkpointCreation::restoreDraftSnapshots(editor.cpc.route);
    check(editor.cpc.history.size == 1 && !editor.cpc.draft.allowSave,
          "empty append slot with a saved property change is recovered as pending");
    editor openCJ\checkpointCreation::_action("undo");
    check(editor.cpc.selected == 3 && editor.cpc.draft.allowSave && editor.cpc.draft.points.size == 0,
          "Undo pending append properties restores an empty slot and retains confirmed rows");
    editor.cpc.path = "restored_insertion";
    editor.cpc.revision = 0;
    editor.cpc.selected = 3;
    editor.cpc.insertAfter = -1;
    editor.cpc.draft = openCJ\checkpointCreation::_empty();
    editor.cpc.draft.points = area(-200);
    editor openCJ\checkpointCreation::_save();
    editor.cpc.history = [];
    editor openCJ\checkpointCreation::restoreDraftSnapshots(editor.cpc.route);
    check(editor.cpc.history.size == 1 && editor.cpc.insertAfter == -1,
          "unfinished insertion survives reopening with one Undo available");
    editor openCJ\checkpointCreation::_action("undo");
    check(editor.cpc.selected == 0 && !isDefined(editor.cpc.insertAfter) && editor.cpc.rows.size == 3,
          "Undo recovered presert selects its anchor without removing confirmed rows");
    editor prepareDraft();
}

checkRegistrations()
{
    check(level.commands["cp"].name == "cp" && level.commands["cpc"].name == "cpc",
          "checkpoint and creation commands have separate registry entries");
    check(level.commands["checkpoint"].cmd == level.commands["cp"],
          "full checkpoint alias remains a checkpoint operation");
    check(level.commands["cp"].requiredPermission == "cpedit" &&
          level.commands["cpc"].requiredPermission == "cpedit",
          "both namespaces retain cpedit access");
    entries = openCJ\commands_base::availableCommands(4, "");
    found = 0;
    for (i = 0; i < entries.size; i++)
    {
        if (entries[i].name == "cp" || entries[i].name == "cpc")
        {
            found++;
        }
    }
    check(found == 2, "command browser discovers both namespaces independently");
}

checkCheckpointNavigation(editor)
{
    commands = strTok("next prev previous next 3 last", " ");
    expected = strTok("1 0 2 0 2 2", " ");
    for (i = 0; i < commands.size; i++)
    {
        editor execute("!cp select " + commands[i]);
        check(editor.cpc.selected == int(expected[i]), "checkpoint selector " + commands[i]);
    }
    editor.cpc.selected = 3;
    editor.cpc.draft = openCJ\checkpointCreation::_empty();
    editor execute("!cp select next");
    check(editor.cpc.selected == 0, "next from the append slot selects first checkpoint");
    editor.cpc.selected = 3;
    editor.cpc.draft = openCJ\checkpointCreation::_empty();
    editor execute("!cp select prev");
    check(editor.cpc.selected == 2, "previous from append selects last checkpoint");
    editor execute("!checkpoint select NEXT");
    check(editor.cpc.selected == 0, "alias and mixed-case selector reach the same navigation");
    editor execute("!cp next");
    editor execute("!cp previous");
    check(editor.cpc.selected == 0, "existing next and previous binds remain compatible");
    editor.cpc.draft.double = true;
    editor execute("!cp select next");
    editor execute("!cp undo");
    check(editor.cpc.selected == 0 && editor.cpc.draft.double,
          "Undo recovers the pending selection after navigation");
    editor.cpc.rows = [];
    editor.cpc.selected = 0;
    editor rejectWithoutEdit("!cp select next", "no confirmed checkpoints");
    editor rejectWithoutEdit("!cp select previous", "no confirmed checkpoints");
    editor prepareDraft();
}

checkAlternativeNavigation(editor)
{
    editor.cpc.draft.alternatives[0] = area(200);
    editor.cpc.draft.alternatives[1] = area(400);
    editor.cpc.draft.double = true;
    editor.cpc.draft.allowEle = true;
    editor.cpc.draft.onGround = false;
    confirmedRow = editor.cpc.rows[0];
    editor execute("!cp area next");
    check(openCJ\checkpointArea::contains(editor.cpc.draft.points, (250, 50, 0), true),
          "next alternative selects the following landing");
    editor execute("!cp area prev");
    check(openCJ\checkpointArea::contains(editor.cpc.draft.points, (50, 50, 0), true),
          "previous alternative reverses next");
    editor execute("!cp area previous");
    check(openCJ\checkpointArea::contains(editor.cpc.draft.points, (450, 50, 0), true),
          "previous alternative wraps backward");
    editor execute("!cp area");
    check(openCJ\checkpointArea::contains(editor.cpc.draft.points, (50, 50, 0), true),
          "bare area retains forward cycling and wraps");
    check(editor.cpc.selected == 0 && editor.cpc.rows[0] == confirmedRow &&
          editor.cpc.draft.alternatives.size == 2 && editor.cpc.draft.double &&
          editor.cpc.draft.allowEle && !editor.cpc.draft.onGround,
          "area cycling preserves checkpoint identity properties and confirmed geometry");
    editor execute("!cp area PREV");
    editor execute("!cp undo");
    check(openCJ\checkpointArea::contains(editor.cpc.draft.points, (50, 50, 0), true),
          "Undo restores the previous active alternative");
    editor execute("!cp confirm");
    saved = openCJ\checkpointCreation::_decode(editor.cpc.rows[0]);
    check(saved.alternatives.size == 2 && saved.double && saved.allowEle && !saved.onGround,
          "confirmation retains alternatives and their shared properties");
    editor execute("!cp select 1");
    editor execute("!cp area prev");
    restored = openCJ\checkpointCreation::_read(editor.cpc.path + ".a", editor.cpc.route);
    if (editor.cpc.revision % 2)
    {
        restored = openCJ\checkpointCreation::_read(editor.cpc.path + ".b", editor.cpc.route);
    }
    check(isDefined(restored) && restored.selected == 0 &&
          restored.draft.points[0] == editor.cpc.draft.points[0],
          "active alternative survives draft save and reload");
    editor prepareDraft();
    editor.cpc.draft.alternatives[0] = area(200);
    editor execute("!cp area prev");
    check(openCJ\checkpointArea::contains(editor.cpc.draft.points, (250, 50, 0), true),
          "previous works with only two landing areas");
    editor prepareDraft();
    editor execute("!cp area prev");
    check(editor.cpc.draft.alternatives.size == 0 && editor.cpc.draft.points[0] == (0, 0, 0),
          "a checkpoint without alternatives keeps its only landing");
}

// Selecting/browsing never arms replacement; explicit Edit survives Undo and
// saved drafts, then Confirm or another selection returns to safe browsing.
checkEditIntent(editor)
{
    editor prepareDraft();
    editor execute("!cp edit 2");
    check(editor.cpc.selected == 1 && editor.cpc.editExisting &&
          !(editor openCJ\checkpointCreation::detectionStartsNewCheckpoint()),
          "explicit Edit enables detection replacement");
    editor execute("!cp select next");
    check(editor.cpc.selected == 2 && (editor openCJ\checkpointCreation::detectionStartsNewCheckpoint()),
          "directional selection returns to confirmed browsing");
    editor execute("!cp undo");
    check(editor.cpc.selected == 1 && editor.cpc.editExisting,
          "Undo navigation restores explicit editing intent");
    editor execute("!cp confirm");
    check(editor.cpc.selected == 1 && (editor openCJ\checkpointCreation::detectionStartsNewCheckpoint()),
          "Confirm keeps selection and ends explicit editing intent");
    editor execute("!cp edit 2");
    editor.cpc.heightTarget = "upper";
    editor execute("!cp select 2");
    check(!isDefined(editor.cpc.heightTarget) &&
          (editor openCJ\checkpointCreation::detectionStartsNewCheckpoint()),
          "numbered selection clears old edit and height modes");
    editor execute("!cp insert");
    check(editor.cpc.insertAfter == 1, "insert command starts after the selected checkpoint");
    editor execute("!cp discard");
    editor prepareDraft();
}

checkDeleteAllAreas(editor)
{
    editor prepareDraft();
    editor.cpc.draft.alternatives[0] = area(600);
    editor.cpc.draft.double = true;
    editor.cpc.draft.allowEle = true;
    editor.cpc.rows[0] = openCJ\checkpointCreation::_encode(editor.cpc.draft);
    editor execute("!cp delete areas");
    check(editor.cpc.selected == 0 && editor.cpc.rows.size == 3 &&
          editor.cpc.draft.points.size == 0 && editor.cpc.draft.alternatives.size == 0 &&
          editor.cpc.draft.double && editor.cpc.draft.allowEle,
          "delete areas clears all geometry while retaining checkpoint identity and properties");
    confirmed = openCJ\checkpointCreation::_decode(editor.cpc.rows[0]);
    check(confirmed.points.size == 4 && confirmed.alternatives.size == 1,
          "delete areas leaves confirmed geometry intact until replacement is applied");
    check(!(editor openCJ\checkpointCreation::detectionStartsNewCheckpoint()),
          "detection after deleting all areas edits the same checkpoint");
    editor execute("!cp undo");
    check(editor.cpc.draft.points.size == 4 && editor.cpc.draft.alternatives.size == 1,
          "one Undo restores all cleared areas");
    editor execute("!cp new");
    editor.cpc.draft.points = area(800);
    editor.cpc.draft.double = true;
    editor execute("!cp delete areas");
    check(editor.cpc.selected == 3 && editor.cpc.rows.size == 3 &&
          editor.cpc.draft.points.size == 0 && editor.cpc.draft.double,
          "delete areas also clears pending new geometry without resetting properties");
    editor prepareDraft();
}

// A corner while browsing a confirmed checkpoint starts the next checkpoint, as
// Detect does; it must not reshape the confirmed area. Explicit Edit still does.
checkCornerAfterConfirm(editor)
{
    editor prepareDraft();
    editor.cpc.selected = 2;
    editor.cpc.draft = openCJ\checkpointCreation::_decode(editor.cpc.rows[2]);
    confirmedRow = editor.cpc.rows[2];
    editor openCJ\checkpointCreation::addCorner((1000, 0, 0));
    check(editor.cpc.selected == 3 && editor.cpc.rows.size == 3 &&
          editor.cpc.rows[2] == confirmedRow && editor.cpc.draft.points.size == 1 &&
          editor.cpc.draft.points[0] == (1000, 0, 0),
          "corner after confirm starts a new checkpoint and keeps the confirmed one");

    editor prepareDraft();
    editor.cpc.selected = 1;
    editor.cpc.draft = openCJ\checkpointCreation::_decode(editor.cpc.rows[1]);
    editor.cpc.editExisting = true;
    editor openCJ\checkpointCreation::addCorner((250, 150, 0));
    check(editor.cpc.selected == 1 && editor.cpc.draft.points.size == 5,
          "corner during explicit edit still changes the selected checkpoint");
    editor.cpc.editExisting = undefined;
    editor prepareDraft();
}

// Allowances change only through !cp allow <name>; the old one-word commands are gone.
checkAllowances(editor)
{
    editor prepareDraft();
    editor execute("!cp allow ele");
    check(editor.cpc.draft.allowEle, "!cp allow ele toggles the elevator allowance");
    editor execute("!cp allow os");
    check(editor.cpc.draft.allowOldSchool, "!cp allow os toggles the old school allowance");
    editor execute("!cp allow oldschool");
    check(!editor.cpc.draft.allowOldSchool, "!cp allow oldschool toggles it back");
    editor execute("!cp allow rpg");
    check(editor.cpc.draft.double, "!cp allow rpg toggles the double RPG allowance");
    editor execute("!cp allow doublerpg");
    check(!editor.cpc.draft.double, "!cp allow doublerpg toggles it back");

    editor prepareDraft();
    editor rejectWithoutEdit("!cp allow", "!cp allow <ele|os|rpg>");
    editor rejectWithoutEdit("!cp allow sideways", "!cp allow <ele|os|rpg>");
    editor rejectWithoutEdit("!cp allow ele extra", "!cp allow <ele|os|rpg>");
    editor rejectWithoutEdit("!cp double", "Unknown !cp action");
    editor rejectWithoutEdit("!cp ele", "Unknown !cp action");
    editor rejectWithoutEdit("!cp os", "Unknown !cp action");
}

// Teleport queues the move for the game frame and selects the checkpoint it goes to.
checkTeleport(editor)
{
    editor prepareDraft();
    editor rejectWithoutEdit("!cp teleport", "!cp teleport <number>");
    editor rejectWithoutEdit("!cp teleport two", "!cp teleport <number>");
    editor rejectWithoutEdit("!cp teleport 0", "Choose a confirmed checkpoint, 1-3");
    editor rejectWithoutEdit("!cp teleport 4", "Choose a confirmed checkpoint, 1-3");
    check(!isDefined(editor.cpc.restoreOrigin), "rejected teleports queue no move");

    editor.messages = [];
    editor execute("!cp teleport 2");
    target = editor.cpc.restoreOrigin;
    // area(200) spans x 200-300 and y 0-100 at height 0.
    check(isDefined(target) && target[0] == 250 && target[1] == 50 && target[2] >= 0 &&
              target[2] < 16,
          "!cp teleport 2 queues a move to the middle of checkpoint 2, just above it");
    check(editor.cpc.selected == 1, "!cp teleport 2 selects checkpoint 2");

    // A pending edit stays selected; the player still travels to look at the checkpoint.
    editor prepareDraft();
    editor execute("!cp allow ele");
    editor execute("!cp teleport 3");
    check(isDefined(editor.cpc.restoreOrigin) && editor.cpc.selected == 0 &&
              editor.cpc.draft.allowEle,
          "teleport keeps a pending edit selected");
    editor.cpc.restoreOrigin = undefined;
}

checkCommandBoundaries(editor)
{
    editor rejectWithoutEdit("!cp", "Edit checkpoints");
    editor rejectWithoutEdit("!cpc", "Manage checkpoint drafts");
    editor rejectWithoutEdit("!cp help", "Edit checkpoints");
    editor rejectWithoutEdit("!cpc help", "Manage checkpoint drafts");
    editor rejectWithoutEdit("!cp hard", "Unknown !cp action");
    editor rejectWithoutEdit("!cpc hard", "Unknown !cpc action");
    editor rejectWithoutEdit("!cpc opne hard", "Unknown !cpc action");
    editor rejectWithoutEdit("!cp detect|corner", "Unknown !cp action");
    editor rejectWithoutEdit("!cpc open|list", "Unknown !cpc action");
    editor rejectWithoutEdit("!cp open hard", "!cpc open");
    editor rejectWithoutEdit("!cp close", "!cpc close");
    editor rejectWithoutEdit("!cp finalize", "!cpc finalize");
    editor rejectWithoutEdit("!cpc select next", "!cp select");
    editor rejectWithoutEdit("!cpc confirm", "!cp confirm");
    editor rejectWithoutEdit("!cpc area prev", "!cp area");
    editor rejectWithoutEdit("!cp select", "!cp select");
    editor rejectWithoutEdit("!cp select nonsense", "!cp select");
    editor rejectWithoutEdit("!cp select next extra", "!cp select");
    editor rejectWithoutEdit("!cp select 9", "Choose 1-3");
    editor rejectWithoutEdit("!cp area sideways", "!cp area");
    editor rejectWithoutEdit("!cp area next extra", "!cp area");
    editor rejectWithoutEdit("!cp delete area extra", "!cp delete");
    editor rejectWithoutEdit("!cp finish extra", "!cp finish");
    editor rejectWithoutEdit("!cpc open", "!cpc open");
    editor rejectWithoutEdit("!cpc open hard #ffffff extra", "!cpc open");
    editor.cpc.testing = true;
    editor rejectWithoutEdit("!cp select next", "!cpc dryrun");
    editor.cpc.testing = false;
    editor.cpc.insertAfter = 0;
    editor rejectWithoutEdit("!cp select prev", "Confirm or discard");
    editor.cpc.insertAfter = undefined;
    editor.cpcOperation = spawnStruct();
    editor rejectWithoutEdit("!cpc open hard", "database work is still running");
    editor rejectWithoutEdit("!cp select next", "database work is still running");
    editor rejectWithoutEdit("!cp area prev", "database work is still running");
    editor.cpcOperation = undefined;
    editor.permissions = 0;
    editor rejectWithoutEdit("!cpc open hard", "sufficient permissions");
    editor rejectWithoutEdit("!cp area prev", "sufficient permissions");
    editor.permissions = 4;
    level.openCJBuilderCanEdit = true;
    editor rejectWithoutEdit("!cpc open hard", "disabled on this jump workshop");
    editor rejectWithoutEdit("!cp select next", "disabled on this jump workshop");
    level.openCJBuilderCanEdit = undefined;
}

checkLifecycle(editor)
{
    editor execute("!CPC OPEN HARD #FFFFFF");
    check(editor.openRequests.size == 1 && editor.openRequests[0][0] == "hard" &&
          editor.openRequests[0][1] == "#FFFFFF", "explicit open reaches create/resume with route and color");
    editor execute("!cpc open reset");
    check(editor.openRequests.size == 2 && editor.openRequests[1][0] == "reset",
          "route names no longer conflict with action names after open");
    editor execute("!cpc dryrun");
    check(editor.cpc.testing, "draft dryrun command enters the dry run");
    editor execute("!cpc dryrun");
    check(!editor.cpc.testing, "draft dryrun command returns to editing");
    messageCount = editor.messages.size;
    editor execute("!cpc check");
    check(!editor.cpc.testing && editor.messages.size > messageCount &&
          isSubStr(editor.messages[editor.messages.size - 1], "draft"),
          "draft check command reports on the draft without entering a mode");
    messageCount = editor.messages.size;
    editor execute("!cpc test");
    check(!editor.cpc.testing && editor.messages.size > messageCount &&
          isSubStr(editor.messages[editor.messages.size - 1], "!cpc check"),
          "the old test command points to check and dryrun");
    revision = editor.cpc.revision;
    editor execute("!cpc save");
    check(editor.cpc.revision == revision + 1, "draft save writes through the existing writer");
    editor.cpc = undefined;
    editor.messages = [];
    editor execute("!cp select next");
    check(!isDefined(editor.cpc) && isSubStr(editor.messages[0], "!cpc open"),
          "checkpoint command requires an explicitly open draft");
}

// !cpc discard <route> removes a closed draft's files after backing them up, leaves
// the open draft of another route alone, refuses a draft that a branch shares and
// handles draft paths longer than the engine's former 63-character limit.
checkDiscardDraft(editor)
{
    editor prepareDraft();
    openRows = editor.cpc.rows.size;
    draftPath = editor openCJ\checkpointNetwork::basePath() + "discard_test";
    writeFixtureDraft(editor, "discard_test", undefined);
    editor.messages = [];
    editor execute("!cpc discard DISCARD_TEST");
    backupPath = draftPath + ".bak-0";
    backup = openCJ\checkpointCreation::_read(backupPath + ".b", "discard_test");
    check(!FS_TestFile(draftPath + ".a") && !FS_TestFile(draftPath + ".b"),
          "discard removes both draft snapshots");
    check(isDefined(backup) && backup.rows.size == 3,
          "discard keeps the newest snapshot as a readable backup");
    check(isDefined(editor.cpc) && editor.cpc.route == "command_test" &&
          editor.cpc.rows.size == openRows,
          "discarding another route leaves the open draft unchanged");
    check(editor.messages.size == 1 && isSubStr(editor.messages[0], "Discarded the discard_test"),
          "discard reports the removed draft and its backup");
    editor.messages = [];
    editor execute("!cpc discard discard_test");
    check(editor.messages.size == 1 && isSubStr(editor.messages[0], "nothing discarded"),
          "a repeated discard finds no draft and changes nothing");
    removeFixtureFiles(backupPath);

    writeFixtureDraft(editor, "discard_open", undefined);
    writeFixtureDraft(editor, "discard_branch", "discard_open");
    openingPath = editor openCJ\checkpointNetwork::basePath() + "discard_open";
    editor.messages = [];
    editor execute("!cpc discard discard_open");
    check(FS_TestFile(openingPath + ".b") && !FS_TestFile(openingPath + ".bak-0.b") &&
          editor.messages.size == 1 && isSubStr(editor.messages[0], "shares its opening"),
          "a shared opening used by a branch draft is refused and kept");
    removeFixtureFiles(openingPath);
    removeFixtureFiles(editor openCJ\checkpointNetwork::basePath() + "discard_branch");

    // Older engines cut script file paths to 63 characters, so the .a and .b
    // snapshots of a long name, and their backups, landed in one file on disk.
    longRouteName = "discard_long_route1";
    longPath = editor openCJ\checkpointNetwork::basePath() + longRouteName;
    writeFixtureDraft(editor, longRouteName, undefined);
    longSnapshotA = openCJ\checkpointCreation::_read(longPath + ".a", longRouteName);
    longSnapshotB = openCJ\checkpointCreation::_read(longPath + ".b", longRouteName);
    check((longPath + ".bak-0.a").size > 63 && isDefined(longSnapshotA) &&
          isDefined(longSnapshotB) && longSnapshotA.revision == 2 &&
          longSnapshotB.revision == 1,
          "a long route name keeps two separate draft snapshots");
    editor.messages = [];
    editor execute("!cpc discard " + longRouteName);
    longBackupA = openCJ\checkpointCreation::_read(longPath + ".bak-0.a", longRouteName);
    longBackupB = openCJ\checkpointCreation::_read(longPath + ".bak-0.b", longRouteName);
    check(!FS_TestFile(longPath + ".a") && !FS_TestFile(longPath + ".b") &&
          isDefined(longBackupA) && isDefined(longBackupB) &&
          longBackupA.revision == 2 && longBackupB.revision == 1,
          "a long draft is discarded with both snapshots backed up separately");
    removeFixtureFiles(longPath + ".bak-0");

    // A path longer than the engine's 256-character OS path fails to open
    // instead of stopping the server.
    overlongPath = "checkpoints/drafts/";
    while (overlongPath.size < 300)
    {
        overlongPath += "overlong_";
    }
    check(!FS_FOpen(overlongPath, "write") && !FS_TestFile(overlongPath),
          "an overlong script path fails without a fatal error");

    editor rejectWithoutEdit("!cpc discard", "!cpc discard <route>");
    editor rejectWithoutEdit("!cpc discard hard extra", "!cpc discard <route>");
    editor rejectWithoutEdit("!cp discard hard", "!cp discard");
}

// A draft without checkpoints is removed when the editor saves it; pending
// geometry or a confirmed checkpoint keeps it.
checkEmptyDraftNotKept(editor)
{
    openDraft = editor.cpc;
    routeName = "empty_test";
    draftPath = editor openCJ\checkpointNetwork::basePath() + routeName;
    writeFixtureDraft(editor, routeName, undefined);
    editor prepareDraft();
    editor.cpc.route = routeName;
    editor.cpc.path = draftPath;
    editor.cpc.revision = 2;
    editor.cpc.rows = [];
    editor.cpc.selected = 0;
    editor.cpc.draft = openCJ\checkpointCreation::_empty();
    editor.cpc.draft.points = area(0);
    check(editor openCJ\checkpointCreation::saveEditorDraft() && FS_TestFile(draftPath + ".b"),
          "a draft with only pending geometry is kept");
    editor.cpc.draft = openCJ\checkpointCreation::_empty();
    check(editor openCJ\checkpointCreation::saveEditorDraft() &&
          !FS_TestFile(draftPath + ".a") && !FS_TestFile(draftPath + ".b"),
          "an empty draft's files are removed instead of saved");
    editor.cpc.rows[0] = openDraft.rows[0];
    check(editor openCJ\checkpointCreation::saveEditorDraft() &&
          (FS_TestFile(draftPath + ".a") || FS_TestFile(draftPath + ".b")),
          "a draft with a confirmed checkpoint is saved");
    removeFixtureFiles(draftPath);
    editor.cpc = openDraft;
}

// Write two snapshots of a three-checkpoint draft under the fixture account's
// real draft path; sharedRouteName makes it a legacy branch of that opening.
writeFixtureDraft(editor, routeName, sharedRouteName)
{
    openDraft = editor.cpc;
    editor prepareDraft();
    editor.cpc.route = routeName;
    editor.cpc.path = editor openCJ\checkpointNetwork::basePath() + routeName;
    if (isDefined(sharedRouteName))
    {
        editor.cpc.sharedRoute = sharedRouteName;
        editor.cpc.sharedCount = 1;
    }
    // Each save writes the other snapshot slot and advances the revision.
    check(editor openCJ\checkpointCreation::_save(), routeName + " fixture revision 1 saved");
    check(editor openCJ\checkpointCreation::_save(), routeName + " fixture revision 2 saved");
    editor.cpc = openDraft;
}

removeFixtureFiles(basePath)
{
    suffixes = strTok(".a .b", " ");
    for (i = 0; i < suffixes.size; i++)
    {
        if (FS_TestFile(basePath + suffixes[i]))
        {
            FS_Remove(basePath + suffixes[i]);
        }
    }
}

rejectWithoutEdit(command, messagePart)
{
    selected = self.cpc.selected;
    revision = self.cpc.revision;
    historyCount = self.cpc.history.size;
    pending = openCJ\checkpointCreation::_encode(self.cpc.draft);
    openCount = self.openRequests.size;
    self.messages = [];
    self execute(command);
    unchanged = isDefined(self.cpc) && self.cpc.selected == selected &&
                self.cpc.revision == revision && self.cpc.history.size == historyCount;
    check(unchanged && openCJ\checkpointCreation::_encode(self.cpc.draft) == pending &&
          self.openRequests.size == openCount && self.messages.size == 1 &&
          isSubStr(self.messages[0], messagePart), command + " reports help without altering draft");
}

execute(command)
{
    self openCJ\commands_base::onPlayerCommand(strTok("say " + command, " "));
}

recordCommandMessage(message, isError)
{
    self.messages[self.messages.size] = message;
}

recordOpenRoute(arguments)
{
    self.openRequests[self.openRequests.size] = arguments;
}

check(condition, description)
{
    level.commandChecks++;
    if (!condition)
    {
        level.commandFailures++;
        printf("CPC COMMANDS FAIL " + description + "\n");
    }
    else
    {
        printf("CPC COMMANDS PASS " + description + "\n");
    }
}
