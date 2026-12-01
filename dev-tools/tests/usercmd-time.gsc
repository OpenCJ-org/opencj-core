// Adds the one connected client that usercmd-time-engine.cpp runs its checks for.
main()
{
    if (getCvarInt("opencj_isolated_demo_test") != 1)
    {
        return;
    }
    wait 1;
    addTestClient();
}
