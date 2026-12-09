#include openCJ\util;

// Real collision and editor operations on synthetic accounts in an isolated VM.
main()
{
    if (getCvarInt("opencj_isolated_demo_test") != 1)
    {
        return;
    }
    precacheItem("deserteagle_mp");
    precacheItem("rpg_mp");
    precacheItem("usp_mp");
    level.weapons_loadouts = [];
    level.weapons_loadouts["default"] = "deserteagle_mp";
    level.shotFailures = 0;
    level.shotChecks = 0;
    level.checkpoints_checkpoints = [];
    wait 2;
    editor = addTestClient();
    wait .2;
    check(isDefined(editor), "test client available");
    if (isDefined(editor))
    {
        prepare(editor);
        if (getCvar("mapname") == "mp_qube")
        {
            checkMovingSelection(editor);
        }
        else
        {
            checkSelection(editor);
            checkExistingSelection(editor);
            checkUnavailableStates(editor);
            checkStandingDetection(editor);
            checkInputLoop(editor);
        }
    }
    printf("CPC SHOT COMPLETE failures=" + level.shotFailures + " checks=" + level.shotChecks + "\n");
}

prepare(editor)
{
    editor.sessionTeam = "allies";
    editor.sessionState = "playing";
    editor spawn((0, 0, 700), (0, 0, 0));
    editor freezeControls(true);
    editor.login_playerID = 123456;
    editor.settingsLoaded = true;
    editor.eventQueue = [];
    openCJ\permissions::loadCatalogue();
    editor.permissions = level.permissionCatalogue["cpedit"].flag;
    editor.cpc = spawnStruct();
    editor.cpc.rows = [];
    editor.cpc.history = [];
    editor.cpc.selected = 0;
    editor.cpc.testing = false;
    editor.cpc.revision = 0;
    editor.cpc.route = "shot_test";
    editor.cpc.path = "shot_test";
    editor.cpc.routeHex = "#ff7777";
    editor.cpc.draft = openCJ\checkpointCreation::_empty();
}

checkSelection(editor)
{
    firstLanding = (4392.528320, 4160.322266, -735.972107);
    secondLanding = (-4947.176758, -987.563171, -535.875);
    thirdLanding = (-554.897949, -46.286156, -697.875);
    down = (90, 0, 0);
    editor openCJ\checkpointCreation::selectAimedCheckpoint("detect", firstLanding + (0, 0, 128), down);
    check(editor.cpc.draft.points.size >= 3 &&
          openCJ\checkpointArea::contains(editor.cpc.draft.points, firstLanding, true),
          "airborne crosshair detects the targeted landing");
    check(editor.cpc.rows.size == 0, "shot selection waits for Confirm");
    editor openCJ\checkpointCreation::_action("double");
    editor openCJ\checkpointCreation::_action("ground");
    editor openCJ\checkpointCreation::_action("allowsave");
    original = openCJ\checkpointCreation::_encode(editor.cpc.draft);
    editor openCJ\checkpointCreation::selectAimedCheckpoint("alternative", (0, 0, 120000), (-90, 0, 0));
    check(openCJ\checkpointCreation::_encode(editor.cpc.draft) == original,
          "a missed alternative preserves geometry and properties");
    editor openCJ\checkpointCreation::selectAimedCheckpoint("alternative", secondLanding + (0, 0, 128), down);
    check(editor.cpc.draft.alternatives.size == 1 && editor.cpc.rows.size == 0,
          "Alternative input adds an unconfirmed alternative to the pending checkpoint");
    check(openCJ\checkpointArea::contains(editor.cpc.draft.points, secondLanding, true) &&
          openCJ\checkpointArea::contains(editor.cpc.draft.alternatives[0], firstLanding, true),
          "new and original landing remain separate areas");
    check(editor.cpc.draft.double && !editor.cpc.draft.onGround && !editor.cpc.draft.allowSave,
          "property keys still apply to the entire checkpoint");
    editor openCJ\checkpointCreation::_action("undo");
    check(openCJ\checkpointCreation::_encode(editor.cpc.draft) == original,
          "one Undo reverses the complete aimed alternative");
    editor openCJ\checkpointCreation::_action("confirm");
    confirmed = editor.cpc.rows[0];
    editor openCJ\checkpointCreation::selectAimedCheckpoint("alternative", (0, 0, 120000), (-90, 0, 0));
    check(editor.cpc.selected == 0 && editor.cpc.draft.points.size >= 3 && editor.cpc.rows[0] == confirmed,
          "miss after Confirm preserves the confirmed checkpoint selection");
    editor openCJ\checkpointCreation::selectAimedCheckpoint("alternative", secondLanding + (0, 0, 128), down);
    check(editor.cpc.selected == 0 && editor.cpc.draft.alternatives.size == 1 &&
          editor.cpc.rows[0] == confirmed, "Alternative input edits the retained checkpoint without committing its alternative");
    editor openCJ\checkpointCreation::_action("confirm");
    restored = openCJ\checkpointCreation::_decode(editor.cpc.rows[0]);
    check(editor.cpc.rows.size == 1 && restored.alternatives.size == 1,
          "Confirm commits both areas as one checkpoint");
    editor openCJ\checkpointCreation::_action("alternative");
    editor openCJ\checkpointCreation::selectAimedCheckpoint("alternative", thirdLanding + (0, 0, 128), down);
    check(editor.cpc.draft.alternatives.size == 2 && editor.cpc.draft.points.size >= 3,
          "Alternative input fills an alternative already opened with Num slash");
    editor openCJ\checkpointCreation::_action("confirm");
    saved = editor openCJ\checkpointCreation::_read(editor.cpc.path + ".a", editor.cpc.route);
    if (editor.cpc.revision % 2)
    {
        saved = editor openCJ\checkpointCreation::_read(editor.cpc.path + ".b", editor.cpc.route);
    }
    check(isDefined(saved) && saved.rows.size == 1 && saved.selected == 0 &&
          saved.draft.alternatives.size == 2, "aimed draft reload retains confirmed selection");
    if (isDefined(saved))
    {
        savedCheckpoint = openCJ\checkpointCreation::_decode(saved.rows[0]);
        check(savedCheckpoint.alternatives.size == 2 && savedCheckpoint.double &&
              !savedCheckpoint.onGround && !savedCheckpoint.allowSave &&
              openCJ\checkpointArea::contains(savedCheckpoint.points, thirdLanding, true) &&
              openCJ\checkpointArea::contains(savedCheckpoint.alternatives[0], firstLanding, true) &&
              openCJ\checkpointArea::contains(savedCheckpoint.alternatives[1], secondLanding, true),
              "draft reload retains all aimed geometry and checkpoint properties");
    }
    editor openCJ\checkpointCreation::selectAimedCheckpoint("detect", firstLanding + (0, 0, 128), down);
    check(editor.cpc.selected == 0 && editor.cpc.rows.size == 1 &&
          editor.cpc.draft.alternatives.size == 2 && editor.cpc.draft.double &&
          openCJ\checkpointArea::contains(editor.cpc.draft.points, firstLanding, true),
          "Crosshair input on a confirmed area selects that alternative without creating a duplicate");
    editor openCJ\checkpointCreation::_action("undo");
    check(editor.cpc.selected == 0 && editor.cpc.draft.alternatives.size == 2,
          "Undo next detection restores the confirmed selection and alternatives");
    editor openCJ\checkpointCreation::_action("area");
    check(editor openCJ\checkpointCreation::detectionStartsNewCheckpoint(),
          "browsing alternatives does not arm replacement detection");
    editor openCJ\checkpointCreation::selectAimedCheckpoint("detect", (0, 0, 120000), (-90, 0, 0));
    check(editor.cpc.selected == 0 && editor.cpc.draft.alternatives.size == 2,
          "miss while browsing does not enter the next slot");
    activePoints = editor.cpc.draft.points;
    editor openCJ\checkpointCreation::command(strTok("edit 1", " "));
    check(editor.cpc.editExisting && sameArea(activePoints, editor.cpc.draft.points),
          "explicit Edit keeps the currently selected alternative and arms replacement");
    suffix = ".a";
    if (editor.cpc.revision % 2)
    {
        suffix = ".b";
    }
    savedEdit = openCJ\checkpointCreation::_read(editor.cpc.path + suffix, editor.cpc.route);
    check(isDefined(savedEdit) && savedEdit.editExisting,
          "explicit Edit intent survives draft save and reload");
    editor openCJ\checkpointCreation::selectAimedCheckpoint("detect", thirdLanding + (0, 0, 128), down);
    check(editor.cpc.selected == 0 && editor.cpc.rows.size == 1 && editor.cpc.draft.double &&
          editor.cpc.draft.alternatives.size == 2,
          "detection in explicit Edit retains checkpoint identity alternatives and properties");
    editor openCJ\checkpointCreation::_action("confirm");
    check(editor openCJ\checkpointCreation::detectionStartsNewCheckpoint(),
          "Confirm exits explicit Edit while retaining selection");
    editor openCJ\checkpointCreation::_action("double");
    editor openCJ\checkpointCreation::selectAimedCheckpoint("detect", secondLanding + (0, 0, 128), down);
    check(editor.cpc.selected == 0 && !editor.cpc.draft.double && editor.cpc.draft.alternatives.size == 2,
          "unapplied property change keeps detection on the edited checkpoint");
    editor openCJ\checkpointCreation::_action("new");
    editor openCJ\checkpointCreation::selectAimedCheckpoint("detect", firstLanding + (0, 0, 128), down);
    check(editor.cpc.selected == 1 && editor.cpc.rows.size == 1 &&
          editor.cpc.draft.alternatives.size == 0, "an empty New slot detects an area no longer in the checkpoint");
    // The existing shared-opening guard must also protect the new input path.
    editor.cpc.selected = 0;
    editor.cpc.draft = restored;
    editor.cpc.sharedCount = 1;
    original = openCJ\checkpointCreation::_encode(restored);
    editor openCJ\checkpointCreation::selectAimedCheckpoint("detect", thirdLanding + (0, 0, 128), down);
    check(openCJ\checkpointCreation::_encode(editor.cpc.draft) == original,
          "aimed detection cannot replace a protected shared opening");
    editor.cpc.draft = openCJ\checkpointCreation::_decode(editor.cpc.rows[0]);
    editor openCJ\checkpointCreation::selectAimedCheckpoint("detect", thirdLanding + (0, 0, 128), down);
    check(editor.cpc.selected == 0 && editor.cpc.rows.size == 1,
          "shot can browse a confirmed shared opening without editing its row");
    editor openCJ\checkpointCreation::command(strTok("edit 1", " "));
    revision = editor.cpc.revision;
    editor openCJ\checkpointCreation::selectAimedCheckpoint("detect", secondLanding + (0, 0, 128), down);
    check(editor.cpc.selected == 0 && editor.cpc.revision == revision,
          "explicit Edit cannot bypass shared-opening protection");
    editor.cpc.sharedCount = undefined;
}

// Select two real collision landings and an alternative by their hit positions.
// All blocking cases assert that the pending draft and revision survive intact.
checkExistingSelection(editor)
{
    prepare(editor);
    first = (4392.528320, 4160.322266, -735.972107);
    second = (-4947.176758, -987.563171, -535.875);
    third = (-554.897949, -46.286156, -697.875);
    down = (90, 0, 0);
    firstHit = openCJ\checkpointPlatform::detectAimedLanding(first + (0, 0, 128), down, editor);
    secondHit = openCJ\checkpointPlatform::detectAimedLanding(second + (0, 0, 128), down, editor);
    thirdHit = openCJ\checkpointPlatform::detectAimedLanding(third + (0, 0, 128), down, editor);
    firstCheckpoint = openCJ\checkpointCreation::_empty();
    firstCheckpoint.points = firstHit.points;
    firstCheckpoint.alternatives[0] = secondHit.points;
    firstCheckpoint.double = true;
    secondCheckpoint = openCJ\checkpointCreation::_empty();
    secondCheckpoint.points = thirdHit.points;
    editor.cpc.rows[0] = openCJ\checkpointCreation::_encode(firstCheckpoint);
    editor.cpc.rows[1] = openCJ\checkpointCreation::_encode(secondCheckpoint);
    editor.cpc.selected = 2;
    editor openCJ\checkpointCreation::selectAimedCheckpoint("detect", third + (0, 0, 128), down);
    check(editor.cpc.selected == 1 && editor.cpc.rows.size == 2,
          "shot from an empty append slot selects the checkpoint hit");
    editor openCJ\checkpointCreation::selectAimedCheckpoint("detect", second + (0, 0, 128), down);
    check(editor.cpc.selected == 0 && editor.cpc.draft.double &&
          sameArea(editor.cpc.draft.points, secondHit.points),
          "shot switches checkpoint and activates the hit alternative with its properties");
    check(editor openCJ\checkpointCreation::detectionStartsNewCheckpoint(),
          "shot selection remains browsing rather than an armed edit");
    editor openCJ\checkpointCreation::_action("undo");
    check(editor.cpc.selected == 1 && sameArea(editor.cpc.draft.points, thirdHit.points),
          "Undo restores the checkpoint selected before the shot");
    editor openCJ\checkpointCreation::_action("double");
    revision = editor.cpc.revision;
    editor openCJ\checkpointCreation::selectAimedCheckpoint("detect", first + (0, 0, 128), down);
    check(editor.cpc.revision == revision && editor.cpc.selected == 1 && editor.cpc.draft.double,
          "shot to an existing checkpoint preserves a pending property change");
    editor openCJ\checkpointCreation::_action("new");
    editor.cpc.draft.points = thirdHit.points;
    revision = editor.cpc.revision;
    editor openCJ\checkpointCreation::selectAimedCheckpoint("detect", first + (0, 0, 128), down);
    check(editor.cpc.revision == revision && editor.cpc.selected == 2 &&
          sameArea(editor.cpc.draft.points, thirdHit.points),
          "shot navigation cannot discard a pending new checkpoint");
    editor openCJ\checkpointCreation::_action("new");
    editor.cpc.draft.allowSave = false;
    revision = editor.cpc.revision;
    editor openCJ\checkpointCreation::selectAimedCheckpoint("detect", first + (0, 0, 128), down);
    check(editor.cpc.revision == revision && !editor.cpc.draft.allowSave,
          "an empty slot with changed properties is still pending work");
    editor openCJ\checkpointCreation::command(strTok("select 2", " "));
    editor openCJ\checkpointCreation::_action("presert");
    revision = editor.cpc.revision;
    editor openCJ\checkpointCreation::selectAimedCheckpoint("detect", first + (0, 0, 128), down);
    check(editor.cpc.revision == revision && isDefined(editor.cpc.insertAfter) &&
          editor.cpc.draft.points.size == 0, "shot selection cannot abandon a pending insertion");
    editor openCJ\checkpointCreation::_action("undo");
    editor openCJ\checkpointCreation::command(strTok("edit 2", " "));
    editor openCJ\checkpointCreation::selectAimedCheckpoint("detect", first + (0, 0, 128), down);
    check(editor.cpc.selected == 1 && sameArea(editor.cpc.draft.points, firstHit.points) &&
          sameArea(openCJ\checkpointCreation::_decode(editor.cpc.rows[1]).points, thirdHit.points),
          "explicit Edit replaces its area without switching or committing");
    editor openCJ\checkpointCreation::command(strTok("select 2", " "));
    editor openCJ\checkpointCreation::_action("deleteareas");
    editor openCJ\checkpointCreation::selectAimedCheckpoint("detect", third + (0, 0, 128), down);
    check(editor.cpc.selected == 1 && sameArea(editor.cpc.draft.points, thirdHit.points) &&
          editor.cpc.editExisting, "clear all areas allows redetecting the original platform");
    editor openCJ\checkpointCreation::_action("undo");
    check(editor.cpc.draft.points.size == 0 && editor.cpc.editExisting,
          "Undo replacement restores the cleared checkpoint");
    editor openCJ\checkpointCreation::_action("undo");
    check(sameArea(editor.cpc.draft.points, thirdHit.points) && !editor.cpc.editExisting,
          "Undo clear restores its original areas and browsing intent");
    editor.cpc.rows[2] = editor.cpc.rows[0];
    revision = editor.cpc.revision;
    editor openCJ\checkpointCreation::selectAimedCheckpoint("detect", first + (0, 0, 128), down);
    check(editor.cpc.revision == revision && editor.cpc.selected == 1,
          "overlapping checkpoints require explicit selection without mutation");
    editor.cpc.rows = [];
    editor.cpc.rows[0] = openCJ\checkpointCreation::_encode(firstCheckpoint);
    editor.cpc.selected = 0;
    editor.cpc.draft = openCJ\checkpointCreation::_decode(editor.cpc.rows[0]);
    editor openCJ\checkpointCreation::selectAimedCheckpoint("detect", third + (0, 0, 128), down);
    check(editor.cpc.selected == 1 && editor.cpc.rows.size == 1 &&
          !editor.cpc.draft.double && editor.cpc.draft.alternatives.size == 0,
          "a shot at an unassigned platform still starts a fresh next checkpoint");
    editor openCJ\checkpointCreation::_action("undo");
    check(editor.cpc.selected == 0 && editor.cpc.draft.double,
          "Undo new detection restores the confirmed checkpoint");
    elevated = openCJ\checkpointCreation::_empty();
    elevated.points = [];
    for (i = 0; i < firstHit.points.size; i++)
    {
        elevated.points[i] = firstHit.points[i] + (0, 0, 64);
    }
    check(!openCJ\checkpointCreation::aimedAreaMatches(elevated, firstHit),
          "a different landing height cannot select a checkpoint above the shot");
}

checkUnavailableStates(editor)
{
    eye = (-554.897949, -46.286156, -569.875);
    down = (90, 0, 0);
    original = openCJ\checkpointCreation::_decode(openCJ\checkpointCreation::_encode(editor.cpc.draft));
    editor.cpc.testing = true;
    editor openCJ\checkpointCreation::selectAimedCheckpoint("detect", eye, down);
    editor.cpc.testing = false;
    check(openCJ\checkpointNetwork::sameCheckpoint(editor.cpc.draft, original), "test mode rejects selection");
    editor.cpcOperation = spawnStruct();
    editor openCJ\checkpointCreation::selectAimedCheckpoint("alternative", eye, down);
    editor.cpcOperation = undefined;
    check(openCJ\checkpointNetwork::sameCheckpoint(editor.cpc.draft, original), "database operation rejects selection");
    editor.permissions = 0;
    editor openCJ\checkpointCreation::selectAimedCheckpoint("detect", eye, down);
    editor.permissions = level.permissionCatalogue["cpedit"].flag;
    check(openCJ\checkpointNetwork::sameCheckpoint(editor.cpc.draft, original), "revoked editor permission rejects selection");
    editor.cpc.suspended = true;
    editor openCJ\checkpointCreation::selectAimedCheckpoint("detect", eye, down);
    editor.cpc.suspended = undefined;
    check(openCJ\checkpointNetwork::sameCheckpoint(editor.cpc.draft, original), "suspended editor rejects selection");
    level.openCJBuilderCanEdit = true;
    editor openCJ\checkpointCreation::selectAimedCheckpoint("detect", eye, down);
    level.openCJBuilderCanEdit = undefined;
    check(openCJ\checkpointNetwork::sameCheckpoint(editor.cpc.draft, original), "workshop CPC restriction remains effective");
    editor.cpc.insertAfter = 0;
    editor openCJ\checkpointCreation::selectAimedCheckpoint("alternative", eye, down);
    editor.cpc.insertAfter = undefined;
    check(openCJ\checkpointNetwork::sameCheckpoint(editor.cpc.draft, original), "pending insertion refuses alternative action");
    while (editor.cpc.draft.alternatives.size < 7)
    {
        editor.cpc.draft.alternatives[editor.cpc.draft.alternatives.size] = editor.cpc.draft.points;
    }
    previousPoints = editor.cpc.draft.points;
    editor openCJ\checkpointCreation::selectAimedCheckpoint("alternative", eye, down);
    check(editor.cpc.draft.alternatives.size == 7 && sameArea(previousPoints, editor.cpc.draft.points),
          "area limit refuses an extra aimed alternative");
}

checkStandingDetection(editor)
{
    landing = (-4947.176758, -987.563171, -535.875);
    editor.cpc.alternativeBlocked = undefined;
    editor.cpc.selected = editor.cpc.rows.size;
    editor.cpc.draft = openCJ\checkpointCreation::_empty();
    editor setOrigin(landing + (0, 0, 1));
    wait .5;
    check(editor isOnGround(), "standing detection fixture reaches the landing");
    editor openCJ\checkpointCreation::_action("detect");
    check(editor.cpc.draft.points.size >= 3 &&
          openCJ\checkpointArea::contains(editor.cpc.draft.points, landing, true),
          "existing standing detection remains available");
    editor.cpc.rows = [];
    editor.cpc.selected = 0;
    editor openCJ\checkpointCreation::_action("confirm");
    editor openCJ\checkpointCreation::_action("detect");
    check(editor.cpc.selected == 1 && editor.cpc.rows.size == 1,
          "standing Detect after Confirm starts the next checkpoint");
}

// Bots bypass the network-move hook that emits button callbacks. Set their real
// button state and invoke the retained production callback at each press; run
// the actual timer/collision loop and observe queued travel without executing it.
checkInputLoop(editor)
{
    landing = (-4947.176758, -987.563171, -535.875);
    editor.cpc.rows = [];
    editor.cpc.selected = 0;
    editor.cpc.draft = openCJ\checkpointCreation::_empty();
    editor.cpc.editExisting = undefined;
    editor openCJ\buttonPress::resetButtons();
    editor setOrigin(landing + (0, 0, 256));
    editor setVelocity((0, 0, 0));
    editor.health = 100;
    editor takeAllWeapons();
    editor giveWeapon("deserteagle_mp");
    editor giveWeapon("rpg_mp");
    editor setWeaponAmmoClip("rpg_mp", 0);
    editor setWeaponAmmoStock("rpg_mp", 0);
    editor setSpawnWeapon("rpg_mp");
    editor botWeapon("rpg_mp");
    editor freezeControls(false);
    editor botLookAt(landing, .05);
    editor thread openCJ\checkpointCreation::_selectionLoop();
    wait .2;
    revision = editor.cpc.revision;
    check(editor isPlayerReady(), "gesture fixture has a ready playing account");
    press(editor, "fire");
    wait .6;
    check(editor.cpc.revision == revision, "RPG fire never selects a platform");
    editor botAction("-fire");
    editor setSpawnWeapon("deserteagle_mp");
    editor botWeapon("deserteagle_mp");
    wait .1;
    press(editor, "fire");
    wait .6;
    check(editor.cpc.revision == revision, "pistol fire no longer selects a platform");
    editor botAction("-fire");
    editor botAction("+ads");
    wait .6;
    check(editor.cpc.revision == revision, "Aim no longer adds an alternative");
    editor botAction("-ads");
    press(editor, "activate");
    editor botLookAt(editor.origin + (1000, 0, 1000), .05);
    wait .1;
    check(editor.cpc.revision == revision + 1 &&
          openCJ\checkpointArea::contains(editor.cpc.draft.points, landing, true),
          "single Use selects at the next update, with the aim of the press");
    revision = editor.cpc.revision;
    wait .6;
    check(editor.cpc.revision == revision, "holding Use does not repeat selection");
    editor botAction("-activate");
    editor botLookAt(landing, .05);
    wait .1;
    press(editor, "frag");
    wait .1;
    check(editor.cpc.selectionInputs.size == 1 && editor.cpc.revision == revision,
          "Frag waits for its double-tap window before adding an alternative");
    wait .3;
    check(editor.cpc.draft.alternatives.size == 1 && editor.cpc.revision == revision + 1,
          "single Frag adds exactly one alternative after the window");
    revision = editor.cpc.revision;
    wait .4;
    check(editor.cpc.revision == revision, "holding Frag does not add more alternatives");
    editor botAction("-frag");
    wait .1;
    editor openCJ\buttonPress::resetButtons();
    editor.eventQueue = [];
    press(editor, "activate");
    wait .1;
    editor botAction("-activate");
    wait .1;
    press(editor, "activate");
    wait .1;
    editor botAction("-activate");
    wait .1;
    check(!isDefined(editor.eventQueue["load"]) && editor.cpc.selectionInputs.size == 0,
          "double Use selects in the editor and does not load");
    revision = editor.cpc.revision;
    editor openCJ\buttonPress::resetButtons();
    editor.eventQueue = [];
    press(editor, "frag");
    wait .1;
    editor botAction("-frag");
    wait .1;
    press(editor, "frag");
    wait .1;
    editor botAction("-frag");
    wait .4;
    check(editor.cpc.revision == revision && isDefined(editor.eventQueue["aimTeleport"]) &&
          editor.cpc.selectionInputs.size == 0,
          "double Frag queues the normal teleport and cancels alternative selection");
    editor openCJ\buttonPress::resetButtons();
    editor.eventQueue = [];
    editor openCJ\checkpointCreation::queueSelectionInput("alternative", 300);
    editor.cpc.selectionInputs[0].deadlineMs = getTime();
    editor.buttons_lastFrag = getTime() - 300;
    editor openCJ\checkpointCreation::processSelectionInputs();
    check(editor.cpc.revision == revision && editor.cpc.selectionInputs.size == 1,
          "the exact Frag double-tap boundary cannot fire the single tap early");
    editor maps\mp\gametypes\_callbacksetup::CodeCallback_FragButton();
    check(editor.cpc.selectionInputs.size == 0 && isDefined(editor.eventQueue["aimTeleport"]),
          "a second Frag at the exact boundary wins and teleports");
    editor openCJ\buttonPress::resetButtons();
    editor.eventQueue = [];
    editor.buttons_lastUse = getTime() - 100;
    editor maps\mp\gametypes\_callbacksetup::CodeCallback_UseButton();
    check(!isDefined(editor.eventQueue["load"]) && editor.cpc.selectionInputs.size == 1,
          "a Use shortly after another queues a selection instead of a load");
    editor openCJ\buttonPress::resetButtons();
    editor.cpc.testing = true;
    editor.buttons_lastUse = getTime() - 100;
    editor maps\mp\gametypes\_callbacksetup::CodeCallback_UseButton();
    editor.cpc.testing = false;
    check(isDefined(editor.eventQueue["load"]) && editor.eventQueue["load"] == 0,
          "double Use still loads in test mode");
    editor.eventQueue = [];
    editor openCJ\checkpointCreation::queueSelectionInput("detect", 500);
    editor openCJ\checkpointCreation::queueSelectionInput("alternative", 300);
    editor.buttons_lastMelee = getTime();
    editor maps\mp\gametypes\_callbacksetup::CodeCallback_MeleeButton();
    check(editor.cpc.selectionInputs.size == 0 && isDefined(editor.eventQueue["save"]),
          "double Melee save cancels both pending selection gestures");
    editor openCJ\buttonPress::resetButtons();
    editor.eventQueue = [];
    press(editor, "activate");
    wait .1;
    press(editor, "fire");
    wait .1;
    editor botAction("-activate");
    editor botAction("-fire");
    wait .1;
    check(isDefined(editor.eventQueue["load"]) && editor.eventQueue["load"] == 1,
          "Use plus Fire retains the secondary load");
    revision = editor.cpc.revision;
    editor openCJ\buttonPress::resetButtons();
    editor.eventQueue = [];
    editor.cpcOperation = spawnStruct();
    press(editor, "frag");
    wait .1;
    editor botAction("-frag");
    editor.cpcOperation = undefined;
    wait .6;
    check(editor.cpc.revision == revision, "a press during database work is not replayed later");
    editor openCJ\buttonPress::resetButtons();
    press(editor, "frag");
    wait .1;
    editor botAction("-frag");
    editor.cpcOperation = spawnStruct();
    wait .6;
    editor.cpcOperation = undefined;
    wait .1;
    check(editor.cpc.revision == revision && editor.cpc.selectionInputs.size == 0,
          "a delayed selection is consumed if database work starts before its deadline");
    editor openCJ\buttonPress::resetButtons();
    press(editor, "frag");
    wait .1;
    editor botAction("-frag");
    editor.cpc.testing = true;
    wait .4;
    editor.cpc.testing = false;
    check(editor.cpc.revision == revision && editor.cpc.selectionInputs.size == 0,
          "entering test mode prevents a pending alternative from replaying");
    editor openCJ\buttonPress::resetButtons();
    press(editor, "frag");
    wait .1;
    editor botAction("-frag");
    editor notify("cpc_stopped");
    wait .6;
    check(editor.cpc.revision == revision, "closing CPC cancels the gesture-processing loop");
    editor openCJ\buttonPress::resetButtons();
}

press(editor, action)
{
    editor botAction("+" + action);
    wait .05;
    if (action == "activate")
    {
        editor maps\mp\gametypes\_callbacksetup::CodeCallback_UseButton();
    }
    else if (action == "frag")
    {
        editor maps\mp\gametypes\_callbacksetup::CodeCallback_FragButton();
    }
    else if (action == "fire")
    {
        editor maps\mp\gametypes\_callbacksetup::CodeCallback_AttackButton();
    }
}

// The map's named brush is a real collision entity, not a synthetic box.
checkMovingSelection(editor)
{
    platform = getEnt("yellow", "targetname");
    check(isDefined(platform), "moving platform exists");
    if (!isDefined(platform))
    {
        return;
    }
    checkpoint = openCJ\checkpointCreation::_empty();
    checkpoint.platformRef = openCJ\checkpointMoving::reference(platform);
    checkpoint.points = openCJ\checkpointMoving::points(checkpoint);
    center = openCJ\checkpointCreation::_center(checkpoint.points);
    editor openCJ\checkpointCreation::selectAimedCheckpoint("detect", center + (0, 0, 64), (90, 0, 0));
    check(isDefined(editor.cpc.draft.platformRef) &&
          editor.cpc.draft.platformRef == checkpoint.platformRef,
          "aimed moving platform retains its stable whole-platform reference");
    editor openCJ\checkpointCreation::_action("confirm");
    check(editor.cpc.rows.size == 1, "moving selection waits for and accepts Confirm");
    editor openCJ\checkpointCreation::selectAimedCheckpoint("alternative", center + (0, 0, 64), (90, 0, 0));
    check(editor.cpc.selected == 0 && editor.cpc.draft.platformRef == checkpoint.platformRef &&
          editor.cpc.draft.alternatives.size == 0,
          "rejected moving alternative preserves confirmed platform selection");
    editor openCJ\checkpointCreation::_action("new");
    editor openCJ\checkpointCreation::selectAimedCheckpoint("detect", center + (0, 0, 64), (90, 0, 0));
    check(editor.cpc.selected == 0 && editor.cpc.rows.size == 1 &&
          editor.cpc.draft.platformRef == checkpoint.platformRef,
          "shot reselects an existing moving checkpoint by stable platform reference");
    editor openCJ\checkpointCreation::_action("undo");
    check(editor.cpc.selected == 1 && !isDefined(editor.cpc.draft.platformRef),
          "Undo moving selection restores the empty append slot");
    editor.cpc.selected = 0;
    staticCheckpoint = openCJ\checkpointCreation::_empty();
    staticCheckpoint.points = checkpoint.points;
    staticCheckpoint.alternatives[0] = checkpoint.points;
    editor.cpc.rows[0] = openCJ\checkpointCreation::_encode(staticCheckpoint);
    editor.cpc.draft = staticCheckpoint;
    editor openCJ\checkpointCreation::selectAimedCheckpoint("detect", center + (0, 0, 64), (90, 0, 0));
    check(editor.cpc.selected == 1 && editor.cpc.draft.platformRef == checkpoint.platformRef &&
          editor.cpc.draft.alternatives.size == 0,
          "moving platform can start the next checkpoint after a confirmed multi-area selection");
}

sameArea(first, second)
{
    if (first.size != second.size)
    {
        return false;
    }
    for (i = 0; i < first.size; i++)
    {
        if (first[i] != second[i])
        {
            return false;
        }
    }
    return true;
}

check(condition, description)
{
    level.shotChecks++;
    if (condition)
    {
        printf("CPC SHOT PASS " + description + "\n");
    }
    else
    {
        level.shotFailures++;
        printf("CPC SHOT FAIL " + description + "\n");
    }
}
