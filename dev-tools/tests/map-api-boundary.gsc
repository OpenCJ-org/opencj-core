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
    // Long enough for the planted map scripts' checks.
    wait 6;
    printf("MAP API CORE SECRET=[" + level.mapApiSecret + "]\n");
    printf("MAP API REAL KNOCKBACK=[" + getDvar("g_knockback") + "]\n");
    printf("MAP API REAL TIMESCALE=[" + getDvar("timescale") + "]\n");
    printf("MAP API FIXTURE COMPLETE failures=0\n");
}

reportForgedMenuResponse()
{
    self endon("disconnect");
    self waittill("menuresponse", menu, response);
    printf("MAP API FORGED MENU RESPONSE ARRIVED " + menu + " " + response + "\n");
}
