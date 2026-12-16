// A script must not be able to switch stand-ins on: the setting only takes a
// value given when the server starts.
main()
{
    if (getCvarInt("opencj_isolated_demo_test") != 1)
    {
        return;
    }
    setDvar("opencj_map_script_standins", 1);
    failures = 0;
    if (getCvarInt("opencj_map_script_standins") != 0)
    {
        failures++;
        printf("SCRIPT STANDINS FAIL a script switched stand-ins on\n");
    }
    printf("SCRIPT STANDINS COMPLETE failures=" + failures + "\n");
}
