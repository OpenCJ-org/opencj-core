// OpenCJ's own script (this fixture, in the mod folder) calls a function the
// map file standin_target lacks, which map code calls too. OpenCJ's call must
// keep its compile error even with stand-ins on.
main()
{
    if (getCvarInt("opencj_isolated_demo_test") != 1)
    {
        return;
    }
    maps\mp\standin_target::missingFar();
    maps\mp\standin_probe::run();
    printf("SCRIPT STANDINS COMPLETE failures=0\n");
}
