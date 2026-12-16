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

// The map's own g_gravity and g_speed, applied to one player by OpenCJ. The isolated
// server spawns the player directly, so this calls what OpenCJ's spawn calls, then
// measures the real fall: 400 units/s/s for 0.25 s is 100 units/s down, where the
// server's 800 would give 200.
checkMapMovement()
{
    printf("MAP API MAP GRAVITY=[" + openCJ\mapApi::mapGravity() + "]\n");
    printf("MAP API MAP SPEED=[" + openCJ\mapApi::mapSpeed() + "]\n");
    self botStop();
    self.sessionTeam = "allies";
    self.sessionState = "playing";
    self.pers["team"] = "allies";
    self spawn((0, 0, 20000), (0, 0, 0));
    self openCJ\mapApi::applyMapGravity();
    self setVelocity((0, 0, 0));
    wait 0.25;
    fallSpeed = (self getVelocity())[2];
    matches = fallSpeed < -80 && fallSpeed > -120;
    printf("MAP API FALL SPEED=[" + fallSpeed + "]\n");
    printf("MAP API FALL MATCHES MAP GRAVITY=[" + matches + "]\n");
}
