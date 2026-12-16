// Test only. OpenCJ's fixtures compile with OpenCJ's private field names, so they cannot
// name the fields map scripts set. The map test runners install this file as
// ocj/testaccess.gsc in the fixture's copy, where it compiles with map field names.
// A fixture reads a map's field with mapField(object, "name") and sets it with
// setMapField or setMapFieldElement. Add a field below before a fixture uses it.
mapField(object, name)
{
    switch (toLower(name))
    {
        case "aphexfinished":
            return object.aphexFinished;
        case "bronymessagesseen":
            return object.bronyMessagesSeen;
        case "chancefinished":
            return object.chanceFinished;
        case "christmasfinished":
            return object.christmasFinished;
        case "descentfinished":
            return object.descentFinished;
        case "extrplus":
            return object.extrPlus;
        case "extrplusfin":
            return object.extrPlusFin;
        case "finished":
            return object.finished;
        case "finished_easy":
            return object.finished_easy;
        case "finishedroutes":
            return object.finishedRoutes;
        case "finishedway":
            return object.finishedWay;
        case "haspilot":
            return object.hasPilot;
        case "input":
            return object.input;
        case "inuse":
            return object.inUse;
        case "ispiloting":
            return object.isPiloting;
        case "keys":
            return object.keys;
        case "legacyfinished":
            return object.legacyFinished;
        case "marioflag":
            return object.marioFlag;
        case "mariopaintingholder":
            return object.marioPaintingHolder;
        case "marioshellride":
            return object.marioShellRide;
        case "minecraftfinished":
            return object.minecraftFinished;
        case "minerfinished":
            return object.minerFinished;
        case "modyv2reached":
            return object.modyV2Reached;
        case "modyv4finished":
            return object.modyV4Finished;
        case "mosaicfinished":
            return object.mosaicFinished;
        case "owner":
            return object.owner;
        case "palmmessagesshown":
            return object.palmMessagesShown;
        case "passworda":
            return object.passworda;
        case "portal":
            return object.portal;
        case "qubefinished":
            return object.qubeFinished;
        case "rampfighterunlocked":
            return object.rampFighterUnlocked;
        case "restyledroute":
            return object.restyledRoute;
        case "ruinsfinished":
            return object.ruinsFinished;
        case "seasonsfinished":
            return object.seasonsFinished;
        case "secretmovementdone":
            return object.secretMovementDone;
        case "sierrafinished":
            return object.sierraFinished;
        case "skyfinished":
            return object.skyFinished;
        case "speed":
            return object.speed;
        case "splinterfinished":
            return object.splinterFinished;
        case "sunsetreached":
            return object.sunsetReached;
        case "teleporting":
            return object.teleporting;
        case "trigs":
            return object.trigs;
        case "voidfinished":
            return object.voidFinished;
        case "waytime":
            return object.wayTime;
    }
    unknownMapField(name);
    return undefined;
}

setMapField(object, name, value)
{
    switch (toLower(name))
    {
        case "aphexfinished":
            object.aphexFinished = value;
            return;
        case "bronymessagesseen":
            object.bronyMessagesSeen = value;
            return;
        case "chancefinished":
            object.chanceFinished = value;
            return;
        case "christmasfinished":
            object.christmasFinished = value;
            return;
        case "descentfinished":
            object.descentFinished = value;
            return;
        case "extrplus":
            object.extrPlus = value;
            return;
        case "extrplusfin":
            object.extrPlusFin = value;
            return;
        case "finished":
            object.finished = value;
            return;
        case "finished_easy":
            object.finished_easy = value;
            return;
        case "finishedroutes":
            object.finishedRoutes = value;
            return;
        case "finishedway":
            object.finishedWay = value;
            return;
        case "haspilot":
            object.hasPilot = value;
            return;
        case "input":
            object.input = value;
            return;
        case "inuse":
            object.inUse = value;
            return;
        case "ispiloting":
            object.isPiloting = value;
            return;
        case "keys":
            object.keys = value;
            return;
        case "legacyfinished":
            object.legacyFinished = value;
            return;
        case "marioflag":
            object.marioFlag = value;
            return;
        case "mariopaintingholder":
            object.marioPaintingHolder = value;
            return;
        case "marioshellride":
            object.marioShellRide = value;
            return;
        case "minecraftfinished":
            object.minecraftFinished = value;
            return;
        case "minerfinished":
            object.minerFinished = value;
            return;
        case "modyv2reached":
            object.modyV2Reached = value;
            return;
        case "modyv4finished":
            object.modyV4Finished = value;
            return;
        case "mosaicfinished":
            object.mosaicFinished = value;
            return;
        case "owner":
            object.owner = value;
            return;
        case "palmmessagesshown":
            object.palmMessagesShown = value;
            return;
        case "passworda":
            object.passworda = value;
            return;
        case "portal":
            object.portal = value;
            return;
        case "qubefinished":
            object.qubeFinished = value;
            return;
        case "rampfighterunlocked":
            object.rampFighterUnlocked = value;
            return;
        case "restyledroute":
            object.restyledRoute = value;
            return;
        case "ruinsfinished":
            object.ruinsFinished = value;
            return;
        case "seasonsfinished":
            object.seasonsFinished = value;
            return;
        case "secretmovementdone":
            object.secretMovementDone = value;
            return;
        case "sierrafinished":
            object.sierraFinished = value;
            return;
        case "skyfinished":
            object.skyFinished = value;
            return;
        case "speed":
            object.speed = value;
            return;
        case "splinterfinished":
            object.splinterFinished = value;
            return;
        case "sunsetreached":
            object.sunsetReached = value;
            return;
        case "teleporting":
            object.teleporting = value;
            return;
        case "trigs":
            object.trigs = value;
            return;
        case "voidfinished":
            object.voidFinished = value;
            return;
        case "waytime":
            object.wayTime = value;
            return;
    }
    unknownMapField(name);
}

setMapFieldElement(object, name, key, value)
{
    switch (toLower(name))
    {
        case "aphexfinished":
            object.aphexFinished[key] = value;
            return;
        case "bronymessagesseen":
            object.bronyMessagesSeen[key] = value;
            return;
        case "chancefinished":
            object.chanceFinished[key] = value;
            return;
        case "christmasfinished":
            object.christmasFinished[key] = value;
            return;
        case "descentfinished":
            object.descentFinished[key] = value;
            return;
        case "extrplus":
            object.extrPlus[key] = value;
            return;
        case "extrplusfin":
            object.extrPlusFin[key] = value;
            return;
        case "finished":
            object.finished[key] = value;
            return;
        case "finished_easy":
            object.finished_easy[key] = value;
            return;
        case "finishedroutes":
            object.finishedRoutes[key] = value;
            return;
        case "finishedway":
            object.finishedWay[key] = value;
            return;
        case "haspilot":
            object.hasPilot[key] = value;
            return;
        case "input":
            object.input[key] = value;
            return;
        case "inuse":
            object.inUse[key] = value;
            return;
        case "ispiloting":
            object.isPiloting[key] = value;
            return;
        case "keys":
            object.keys[key] = value;
            return;
        case "legacyfinished":
            object.legacyFinished[key] = value;
            return;
        case "marioflag":
            object.marioFlag[key] = value;
            return;
        case "mariopaintingholder":
            object.marioPaintingHolder[key] = value;
            return;
        case "marioshellride":
            object.marioShellRide[key] = value;
            return;
        case "minecraftfinished":
            object.minecraftFinished[key] = value;
            return;
        case "minerfinished":
            object.minerFinished[key] = value;
            return;
        case "modyv2reached":
            object.modyV2Reached[key] = value;
            return;
        case "modyv4finished":
            object.modyV4Finished[key] = value;
            return;
        case "mosaicfinished":
            object.mosaicFinished[key] = value;
            return;
        case "owner":
            object.owner[key] = value;
            return;
        case "palmmessagesshown":
            object.palmMessagesShown[key] = value;
            return;
        case "passworda":
            object.passworda[key] = value;
            return;
        case "portal":
            object.portal[key] = value;
            return;
        case "qubefinished":
            object.qubeFinished[key] = value;
            return;
        case "rampfighterunlocked":
            object.rampFighterUnlocked[key] = value;
            return;
        case "restyledroute":
            object.restyledRoute[key] = value;
            return;
        case "ruinsfinished":
            object.ruinsFinished[key] = value;
            return;
        case "seasonsfinished":
            object.seasonsFinished[key] = value;
            return;
        case "secretmovementdone":
            object.secretMovementDone[key] = value;
            return;
        case "sierrafinished":
            object.sierraFinished[key] = value;
            return;
        case "skyfinished":
            object.skyFinished[key] = value;
            return;
        case "speed":
            object.speed[key] = value;
            return;
        case "splinterfinished":
            object.splinterFinished[key] = value;
            return;
        case "sunsetreached":
            object.sunsetReached[key] = value;
            return;
        case "teleporting":
            object.teleporting[key] = value;
            return;
        case "trigs":
            object.trigs[key] = value;
            return;
        case "voidfinished":
            object.voidFinished[key] = value;
            return;
        case "waytime":
            object.wayTime[key] = value;
            return;
    }
    unknownMapField(name);
}

// A fixture asked for a field this file does not list: a test bug.
unknownMapField(name)
{
    printf("MAP FIELD ACCESS: unknown field " + name + "; add it to map-field-access.gsc\n");
}

// The ocj module's cooldown table, for the ownership fixture's recycled-slot check.
cooldownEntry(player, slot)
{
    if (!isDefined(player.ocjCooldowns))
    {
        return undefined;
    }
    return player.ocjCooldowns[slot];
}

setCooldownEntry(player, slot, entry)
{
    if (!isDefined(player.ocjCooldowns))
    {
        player.ocjCooldowns = [];
    }
    player.ocjCooldowns[slot] = entry;
}

clearCooldowns(player)
{
    player.ocjCooldowns = undefined;
}

hasCooldowns(player)
{
    return isDefined(player.ocjCooldowns);
}

// The keys mp_phoenix's door checks.
giveDoorKeys(player, count)
{
    player.keys = [];
    for (i = 1; i <= count; i++)
    {
        player.keys["key" + i] = 1;
    }
}
