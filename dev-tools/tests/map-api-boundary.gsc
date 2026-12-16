// Companion fixture for run-map-api-boundary.py. Most checks live in the planted map
// scripts and the runner. This OpenCJ-side script adds a client, keeps a level field
// and waits for a menu response, so the runner can see whether a map script reached
// OpenCJ's state, and says when the isolated server has run long enough.
main()
{
    level.mapApiSecret = "core secret";
    wait 0.5;
    player = addTestClient();
    player thread reportForgedMenuResponse();
    if (isDefined(getMapDvar("g_gravity")))
    {
        wait 1;
        player checkMapMovement();
    }
    // Long enough for the planted map scripts' checks.
    wait 6;
    printf("MAP API CORE SECRET=[" + level.mapApiSecret + "]\n");
    printf("MAP API REAL KNOCKBACK=[" + getDvar("g_knockback") + "]\n");
    printf("MAP API REAL TIMESCALE=[" + getDvar("timescale") + "]\n");
    printf("MAP API REAL GRAVITY=[" + getDvar("g_gravity") + "]\n");
    printf("MAP API FIXTURE COMPLETE failures=0\n");
}

reportForgedMenuResponse()
{
    self endon("disconnect");
    self waittill("menuresponse", menu, response);
    printf("MAP API FORGED MENU RESPONSE ARRIVED " + menu + " " + response + "\n");
}

// The map's own g_gravity and g_speed reach OpenCJ and are applied to one player
// without a script error. The isolated server's bots do not move, so the physical
// fall is not measured here; that needs a real client.
checkMapMovement()
{
    // The isolated server skips OpenCJ's start-up, where speed mode sets its limits.
    if (!isDefined(level.speedMode))
    {
        level.speedMode = [];
        level.speedMode["normal"] = 190;
        level.speedMode["minspeed"] = 1;
        level.speedMode["maxspeed"] = 500;
    }
    printf("MAP API MAP GRAVITY=[" + openCJ\mapApi::mapGravity() + "]\n");
    printf("MAP API MAP SPEED=[" + openCJ\mapApi::mapSpeed() + "]\n");
    self.sessionTeam = "allies";
    self.sessionState = "playing";
    self.pers["team"] = "allies";
    spawnPoints = getEntArray("mp_dm_spawn", "classname");
    self spawn(spawnPoints[0].origin, (0, 0, 0));
    self openCJ\mapApi::applyMapGravity();
    self openCJ\speedMode::applySpeedMode();
    printf("MAP API MOVEMENT APPLIED\n");
}
