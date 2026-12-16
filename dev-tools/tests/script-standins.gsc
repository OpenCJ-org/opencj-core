// Runs the map-code stand-in probe on two loads in one server process: the
// first load loads the map again, which compiles every script again, so the
// runner can check that no stand-in is logged twice.
main()
{
    if (getCvarInt("opencj_isolated_demo_test") != 1)
    {
        return;
    }

    loads = getCvarInt("script_standins_test_loads") + 1;
    setDvar("script_standins_test_loads", loads);
    failures = maps\mp\standin_probe::run() + getCvarInt("script_standins_test_failures");

    if (loads == 1)
    {
        setDvar("script_standins_test_failures", failures);
        wait 0.5;
        // A full map load, as map rotation does.
        execex("map " + getCvar("mapname"));
        return;
    }
    printf("SCRIPT STANDINS COMPLETE failures=" + failures + " loads=" + loads + "\n");
}
