// Fixture for run-map-script-check.py: gives the map's own scripts time to
// start, then reports that the load got through. The runner reads the
// engine's stand-in lines and errors from the log.
main()
{
    if (getCvarInt("opencj_isolated_demo_test") != 1)
    {
        return;
    }
    wait 5;
    printf("MAP SCRIPT CHECK COMPLETE failures=0\n");
}
