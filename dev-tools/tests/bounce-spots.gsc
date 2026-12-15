// Bounce spots: their draft and database text forms, the limits the editor and
// loader enforce, the comparisons publishing, migration, reset and shared routes
// use, the face middle !cp bounce last snaps to (on mp_bouncer_training's bounce
// faces), and the engine's getLastBounce for a player who has not bounced.
// The isolated GSC runner disables gameplay database callbacks; nothing here writes SQL.
main()
{
    if(getCvarInt("opencj_isolated_demo_test") != 1)
    {
        return;
    }
    level.bounceSpotChecks = 0;
    level.bounceSpotFailures = 0;
    wait 1;

    checkSpotText();
    checkDraftStorage();
    checkComparisons();
    checkMigrationKeepsIds();
    checkFaceMiddle();

    player = addTestClient();
    check(isDefined(player), "isolated client is available");
    if(isDefined(player))
    {
        wait 0.2;
        check(!isDefined(player getLastBounce()), "a player who has not bounced has no last bounce");
    }
    printf("BOUNCE SPOTS COMPLETE failures=" + level.bounceSpotFailures + " checks=" +
           level.bounceSpotChecks + "\n");
}

check(passed, label)
{
    level.bounceSpotChecks++;
    if(passed)
    {
        printf("BOUNCE SPOTS PASS: " + label + "\n");
        return;
    }
    level.bounceSpotFailures++;
    printf("BOUNCE SPOTS FAIL: " + label + "\n");
}

// A 69 degree bounce face leaning towards -x, as many CJ bounces are.
bounceNormal()
{
    return vectorNormalize((-0.93, 0.05, 0.36));
}

spotAt(x)
{
    return openCJ\checkpointBounce::newSpot((x, 64.25, -12.5), bounceNormal());
}

squareCheckpoint(offsetX)
{
    checkpoint = openCJ\checkpointCreation::_empty();
    checkpoint.points[0] = (offsetX, 0, 0);
    checkpoint.points[1] = (offsetX + 100, 0, 0);
    checkpoint.points[2] = (offsetX + 100, 100, 0);
    checkpoint.points[3] = (offsetX, 100, 0);
    return checkpoint;
}

checkSpotText()
{
    spot = spotAt(-1234.5);
    restored = openCJ\checkpointBounce::decodeSpot(openCJ\checkpointBounce::encodeSpot(spot));
    check(isDefined(restored) && restored.origin == spot.origin && restored.normal == spot.normal,
          "a spot survives its text form exactly");
    check(!isDefined(openCJ\checkpointBounce::decodeSpot("0,0,0;0,0,1")),
          "walkable ground is not a bounce face");
    check(!isDefined(openCJ\checkpointBounce::decodeSpot("0,0,0;1,0,0")),
          "a wall is not a bounce face");
    check(!isDefined(openCJ\checkpointBounce::decodeSpot("0,0,0;0.5,0,0.3")),
          "a normal that is not unit length is rejected");
    check(!isDefined(openCJ\checkpointBounce::decodeSpot("0,0,0")), "a spot needs a normal");

    spots = [];
    check(!isDefined(openCJ\checkpointBounce::encodeSpots(spots)), "no spots store NULL");
    check(openCJ\checkpointBounce::decodeSpots(undefined).size == 0, "NULL loads as no spots");
    for(i = 0; i < 4; i++)
    {
        spots[i] = spotAt(i * 100);
    }
    text = openCJ\checkpointBounce::encodeSpots(spots);
    loaded = openCJ\checkpointBounce::decodeSpots(text);
    check(isDefined(loaded) && openCJ\checkpointBounce::sameSpots(loaded, spots),
          "four spots survive the database text form");
    check(text.size <= 512, "four spots fit the bounceSpots column (" + text.size + " characters)");
    check(!isDefined(openCJ\checkpointBounce::decodeSpots(text + "|" +
                         openCJ\checkpointBounce::encodeSpot(spotAt(900)))),
          "a fifth stored spot is rejected");
    check(!isDefined(openCJ\checkpointBounce::decodeSpots(text + "|0,0,0;0,0,1")),
          "an invalid stored spot rejects the column");
}

checkDraftStorage()
{
    checkpoint = squareCheckpoint(0);
    check(checkpoint.bounceSpots.size == 0, "new checkpoints have no bounce spots");
    legacyRow = "0:0:p0,0,0;100,0,0;100,100,0;0,100,0";
    check(openCJ\checkpointCreation::_encode(checkpoint) == legacyRow,
          "a checkpoint without spots keeps the existing draft row");

    alternative = [];
    alternative[0] = (300, 0, 0);
    alternative[1] = (400, 0, 0);
    alternative[2] = (400, 100, 0);
    alternative[3] = (300, 100, 0);
    checkpoint.alternatives[0] = alternative;
    checkpoint.allowOldSchool = true;
    checkpoint.heightAbove = 24;
    for(count = 1; count <= 4; count++)
    {
        checkpoint.bounceSpots[count - 1] = spotAt(count * 10);
        row = openCJ\checkpointCreation::_encode(checkpoint);
        restored = openCJ\checkpointCreation::_decode(row);
        label = "draft roundtrip with " + count + " spots";
        check(isDefined(restored) && restored.bounceSpots.size == count &&
                  restored.alternatives.size == 1 && restored.allowOldSchool &&
                  restored.heightAbove == 24,
              label + " keeps spots, areas and requirements");
        check(isDefined(restored) && openCJ\checkpointNetwork::sameCheckpoint(checkpoint, restored),
              label + " compares equal");
        check(row.size < 1024, label + " stays far below the 2048-byte line limit (" +
                                   row.size + " bytes)");
    }
    fifth = openCJ\checkpointCreation::_encode(checkpoint) + "|b" +
            openCJ\checkpointBounce::encodeSpot(spotAt(500));
    check(!isDefined(openCJ\checkpointCreation::_decode(fifth)), "a fifth draft spot is rejected");
    check(!isDefined(openCJ\checkpointCreation::_decode(legacyRow + "|b0,0,0;0,0,1")),
          "a draft spot on walkable ground is rejected");
    check(!isDefined(openCJ\checkpointCreation::_decode("0:0:b" +
                         openCJ\checkpointBounce::encodeSpot(spotAt(0)))),
          "a draft row must start with an area");
    legacy = openCJ\checkpointCreation::_decode(legacyRow + ":1:1:1:-:24:1");
    check(isDefined(legacy) && legacy.bounceSpots.size == 0 && legacy.allowOldSchool,
          "a draft row from before bounce spots has none");
}

checkComparisons()
{
    first = squareCheckpoint(0);
    first.bounceSpots[0] = spotAt(10);
    second = openCJ\checkpointCreation::_decode(openCJ\checkpointCreation::_encode(first));
    second.bounceSpots[0] = spotAt(20);
    check(!openCJ\checkpointNetwork::sameCheckpoint(first, second),
          "shared-route comparison sees a moved bounce spot");
    check(!openCJ\checkpointMigration::sameRequirements(first, second),
          "migration refuses alternative areas with different bounce spots");
    second.bounceSpots = [];
    check(!openCJ\checkpointNetwork::sameCheckpoint(first, second),
          "shared-route comparison sees a removed bounce spot");

    // Reset rebuilds drafts from the loaded checkpoints, which carry the spots.
    active = spawnStruct();
    active.area = first.points;
    active.allowDoubleRPG = false;
    active.onGround = true;
    active.allowSave = true;
    active.isEleAllowed = false;
    active.isOldSchoolAllowed = false;
    active.bounceSpots = first.bounceSpots;
    group = openCJ\checkpointReset::draftFromActive(active);
    check(openCJ\checkpointBounce::sameSpots(group.bounceSpots, first.bounceSpots),
          "reset keeps the loaded bounce spots");
    check(openCJ\checkpointReset::sameRequirements(group, active),
          "reset groups areas with the same spots");
    active.bounceSpots = [];
    check(!openCJ\checkpointReset::sameRequirements(group, active),
          "reset refuses areas with different spots");
}

// Migration matches checkpoints by place: adding spots keeps the checkpoint's ID,
// like an allowance. The deleted neighbour makes this observable, because an
// unmatched row there would get a new ID instead.
checkMigrationKeepsIds()
{
    publishedRows = [];
    for(i = 0; i < 4; i++)
    {
        checkpoint = squareCheckpoint(i * 200);
        checkpoint.finish = i == 3;
        publishedRows[i] = openCJ\checkpointCreation::_encode(checkpoint);
    }
    bouncing = openCJ\checkpointCreation::_decode(publishedRows[1]);
    bouncing.bounceSpots[0] = spotAt(150);
    editedRows = [];
    editedRows[0] = publishedRows[0];
    editedRows[1] = openCJ\checkpointCreation::_encode(bouncing);
    editedRows[2] = publishedRows[3];
    migrationPlan = openCJ\checkpointMigration::plan(publishedRows, editedRows);
    actualMapping = "none";
    if(isDefined(migrationPlan))
    {
        actualMapping = "";
        for(i = 0; i < migrationPlan.mapping.size; i++)
        {
            actualMapping += migrationPlan.mapping[i] + " ";
        }
    }
    check(actualMapping == "0 1 3 ", "adding a bounce spot keeps checkpoint IDs (" +
                                          actualMapping + ")");
}

// A bounce face of mp_bouncer_training: the tutorial bounce engine test finds
// a wide 0.361 face at (-512 -2576 165). Trace from just above it: higher up the
// column has other surfaces.
bounceFaceHit(x, y)
{
    topUnits = 165 + 48;
    bottomUnits = 165 - 64;
    return bulletTrace((x, y, topUnits), (x, y, bottomUnits), false, undefined);
}

// Hits anywhere on one face snap to one middle, and that middle is on the face.
checkFaceMiddle()
{
    if (getCvar("mapname") != "mp_bouncer_training")
    {
        check(false, "face middle checks need mp_bouncer_training");
        return;
    }
    first = bounceFaceHit(-512, -2576);
    check(first["fraction"] < 1 && openCJ\checkpointBounce::isBounceNormal(first["normal"]),
          "the fixture column hits a bounce face");
    if (first["fraction"] == 1 || !openCJ\checkpointBounce::isBounceNormal(first["normal"]))
    {
        return;
    }
    normal = first["normal"];
    middle = openCJ\checkpointBounce::faceMiddle(first["position"], normal);
    check(openCJ\checkpointBounce::_isOnFace(middle, normal, first["position"]),
          "the face middle lies on the face");
    alongContour = vectorNormalize((normal[1], 0 - normal[0], 0));
    sameMiddleUnits = 2;
    offsets = [];
    offsets[0] = vectorScale(alongContour, 20);
    offsets[1] = vectorScale(alongContour, -20);
    for (i = 0; i < offsets.size; i++)
    {
        other = bounceFaceHit(first["position"][0] + offsets[i][0],
                              first["position"][1] + offsets[i][1]);
        sameFace = other["fraction"] < 1 && vectorDot(other["normal"], normal) >= 0.999;
        otherMiddle = first["position"];
        if (sameFace)
        {
            otherMiddle = openCJ\checkpointBounce::faceMiddle(other["position"], normal);
        }
        check(sameFace && distance(otherMiddle, middle) <= sameMiddleUnits,
              "a hit 20 units along the face snaps to the same middle (off by " +
                  distance(otherMiddle, middle) + " units)");
    }
    check(distance(openCJ\checkpointBounce::faceMiddle(middle, normal), middle) <= sameMiddleUnits,
          "snapping the middle again keeps it");
}
