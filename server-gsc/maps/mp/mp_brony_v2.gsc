// mp_brony_v2 by Wisp. OpenCJ cleanup of the original map script:
// - the welcome and hint lines two seconds after spawning are removed. The "Map by Wisp"
//   credit now shows when a finish teleports the player to the end, and the "walk back to
//   skip the drop" hint when a player takes the drop below the spawn;
// - teleports and the end-room credits only reach the player who touches them.
main()
{
    maps\mp\_load::main();

    game["allies"] = "marines";
    game["axis"] = "opfor";
    game["attackers"] = "axis";
    game["defenders"] = "allies";
    game["allies_soldiertype"] = "desert";
    game["axis_soldiertype"] = "desert";

    teleports();
    credits();
}

// The original waited 0.1 seconds after each teleport.
teleports()
{
    cooldownSeconds = 0.1;
    // Each way's finish and roof teleports lead to the end rooms.
    endDestinations = strTok("easyfin interfin interplusfin hardfin advfin botfin remakefin " +
                             "omgfin kackyfin potatofin secretfin easyroof interroof interplusroof " +
                             "advroof botroof omgroof potatoroof secretroof", " ");
    triggers = getEntArray("teleport", "targetname");
    for (i = 0; i < triggers.size; i++)
    {
        message = undefined;
        destinationName = triggers[i].target;
        if (isDefined(destinationName) && destinationName == "spawn1")
        {
            // The first teleport of the drop below the spawn.
            message = "^3Walk back from the spawn to skip the drop";
        }
        else if (isDefined(destinationName) && isInArray(endDestinations, destinationName))
        {
            message = "^7Map by ^2Wisp";
        }
        triggers[i] thread ocj\map::ocjTeleporter(undefined, ocj\map::ocjTeleportOptions(cooldownSeconds, false, message));
    }
}

isInArray(names, name)
{
    for (i = 0; i < names.size; i++)
    {
        if (names[i] == name)
        {
            return true;
        }
    }
    return false;
}

// The thanks in the end room; the original repeated each at most every 3 seconds.
credits()
{
    creditSeconds = 3;
    texts = [];
    texts["credits1"] = "Thanks to ^2Funk ^7for creating all the ^3skies!";
    texts["credits2"] = "Thanks to ^2Funk ^7For creating some of the ^4extra textures in use";
    texts["credits3"] = "Thanks to ^2Funk ^7For everything. This map would probably ^1not happen ^7without him";
    texts["credits4"] = "Thanks to ^4everyone ^7For the continuous ^5support throughout this project";
    texts["credits5"] = "^3 2/20/2021-12/26/2022";
    texts["credits6"] = "Thanks to ^4everyone who ^6Tested ^7throughout this project. Their names are shown in the walls at the end of each way";
    texts["credits7"] = "Thanks to ^5Styx|db ^7for creating the ^9Remake Way ^7 taken from ^4mp_il_jump";
    texts["credits8"] = "Thanks to ^3Dexter ^7for creating the ^5OMG Way";
    texts["credits9"] = "Thanks to ^2Fart ^7for co-creating the ^1Kacky Way ^7with me. He did an ^3AMAZING ^7job capturing the essence of ^1Kacky";
    names = getArrayKeys(texts);
    for (i = 0; i < names.size; i++)
    {
        ocj\map::ocjMessageZones(names[i], texts[names[i]], creditSeconds);
    }
}
