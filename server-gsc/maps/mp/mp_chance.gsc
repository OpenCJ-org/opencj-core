// mp_chance by ata. OpenCJ cleanup of the original map script:
// - the teleports use OpenCJ's checked placement at once instead of the map's generic
//   maps\mp\teleporter script, whose delayed teleport could undo a later position load;
// - each way's finish message, with the mapper credit, shows once per player for that way
//   (the original showed only the first finish of any way) and ignores non-player actors.
main()
{
    maps\mp\_load::main();
    // The original waited 0.1 seconds before and after each teleport.
    teleportCooldownSeconds = 0.1;
    ocj\map::ocjTeleporters("enter", ocj\map::ocjTeleportOptions(teleportCooldownSeconds, false, undefined));
    thread finishMessage("end1", "hard");
    thread finishMessage("end2", "medium");
    thread finishMessage("end3", "easy");
}

// OpenCJ already announces finishes to everyone; this one is for the finisher.
finishMessage(targetName, routeName)
{
    trigger = getEnt(targetName, "targetname");
    if (!isDefined(trigger))
    {
        return;
    }
    for (;;)
    {
        trigger waittill("trigger", player);
        if (!ocj\map::ocjCanActivate(player))
        {
            continue;
        }
        if (!isDefined(player.chanceFinished))
        {
            player.chanceFinished = [];
        }
        if (isDefined(player.chanceFinished[targetName]))
        {
            continue;
        }
        player.chanceFinished[targetName] = true;
        player iPrintLnBold("^1Congratulations, ^4" + player.name + ", ^1you have completed " + routeName + " way!");
        player iPrintLnBold("^1Map created by ^4ata");
    }
}
