// mp_spirits by Moug and Boat. OpenCJ cleanup of the original map script:
// - finish, roof and end-room messages and the thank-you wall in the spawn room keep
//   their text and still reach only the touching player, now with a cooldown per
//   player instead of one wait for everyone;
// - teleports happen on contact through the shared helper instead of the map's own
//   maps\mp\_teleport, which moved the player after a delay.
main()
{
    maps\mp\_load::main();

    // The map's own teleport script waited 0.1 seconds before and after each teleport.
    teleportCooldownSeconds = 0.1;
    maps\mp\_opencj_map_players::teleports("enter", teleportCooldownSeconds, false);

    game["allies"] = "marines";
    game["axis"] = "opfor";
    game["attackers"] = "allies";
    game["defenders"] = "axis";
    game["allies_soldiertype"] = "desert";
    game["axis_soldiertype"] = "desert";

    setdvar("r_specularcolorscale", "8");

    // The original waited 5 seconds after each message, for every player on the trigger.
    messageSeconds = 5;
    messages = [];
    messages["blueend"] = "^4Congrats!^7You Finshed ^4Easy Way!^7Map By ^4Moug ^7and ^4Boat!";
    messages["blueroof"] = "^7ooooo^4shit!^7You Landed ^4Easy Roof^7....^4GGM8";
    messages["redend"] = "^1Congrats!^7You Finshed ^1Inter Way!^7Map By ^1Moug ^7and ^1Boat!";
    messages["redroof"] = "^7ooooo^1shit! ^7You Landed ^1Inter Roof^7....^1GGM8";
    messages["justquit"] = "^1Just ^7Quit ^4Mate";
    messages["purpleend"] = "^6Congrats!^7You Finshed ^6Hard Way!^7Map By ^6Moug ^7and ^6Boat!";
    messages["purpleroof"] = "^7ooooo^6shit! ^7You Landed ^6Hard Roof^7....^6DAYUUMMM UR PRO";

    triggerNames = getArrayKeys(messages);
    for (i = 0; i < triggerNames.size; i++)
    {
        maps\mp\_opencj_map_players::messageTriggers(triggerNames[i], messages[triggerNames[i]],
                                                     messageSeconds);
    }

    // The thank-you wall in the spawn room, where the finishes return the players.
    thanks = [];
    thanks["team"] = "Thanks to ^5Viruz Freegit ^7and ^5ZeeZ ^7For ^4Bounce^1Builder!";
    thanks["easythanks"] = "Thanks to ^5Noob ^7and ^5Hanfbauer";
    thanks["interthanks"] = "Thanks to ^1Blankscar ^7for Making Bounces and Also Thanks to "
                            + "^3Fustol ^7and ^5Chappie ^7for ^1Testing";
    thanks["hardthanks"] = "Thanks to ^1Gheetah ^5Noobaim ^4Skorpiik ^7for Testing and Helping "
                           + "With Bounce Ideas";
    thanks["threexpthanks"] = "Thanks to ^53xP ^7Clan For Continuous ^1Support ^7and ^4Testing";
    triggerNames = getArrayKeys(thanks);
    for (i = 0; i < triggerNames.size; i++)
    {
        maps\mp\_opencj_map_players::messageTriggers(triggerNames[i], thanks[triggerNames[i]],
                                                     messageSeconds);
    }
    // The original waited only 2 seconds after Boat's thanks.
    boatThanksSeconds = 2;
    maps\mp\_opencj_map_players::messageTriggers("boatsmansauce",
        "Thanks to ^53xP Boat ^7 For All The ^6Great Mapping ^7and I Will ^1Love ^7Him ^5Forever "
        + "^7and ^4Ever ^7and ^3Ever", boatThanksSeconds);
}

