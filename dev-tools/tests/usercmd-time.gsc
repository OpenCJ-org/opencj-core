// Adds the one connected client that the movement-command engine tests
// (usercmd-time-engine.cpp, usercmd-default-engine.cpp) run their checks for.
main()
{
    if (getCvarInt("opencj_isolated_demo_test") != 1)
    {
        return;
    }
    wait 1;
    addTestClient();
}
