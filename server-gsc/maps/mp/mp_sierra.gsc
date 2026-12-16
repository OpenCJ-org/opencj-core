// mp_sierra by Funk, co-created by Stagox and Skorpiik. OpenCJ cleanup of the original map script:
// - the weapon pickups, character models and GUID welcomes were removed by an earlier cleanup;
// - the welcome lines on every spawn and the creator lines every 15 minutes are removed;
// - the map's own route timers, checkpoint checks and best TEST time are removed, because
//   OpenCJ times runs; each finish now gives a message to the finishing player only;
// - the 3xP' Clan advert in the end room is removed; the end-room credits stay;
// - teleports, found collectables, secret door checks, hints and music messages only reach
//   the player who touches them; the reward-room checks answer at once instead of after three
//   seconds, so their teleport cannot undo a later position load;
// - the music room (formerly maps\mp\funk_music) lives here, so stopping the House Mix works.
main()
{
    musicRoom();
    maps\mp\_load::main();

    game["allies"] = "marines";
    game["axis"] = "opfor";
    game["attackers"] = "axis";
    game["defenders"] = "allies";
    game["allies_soldiertype"] = "desert";
    game["axis_soldiertype"] = "desert";

    setdvar("r_specularcolorscale","9");
    setdvar("r_glowbloomintensity0",".25");
    setdvar("r_glowbloomintensity1",".25");
    setdvar("r_glowskybleedintensity0",".3");
    setdvar("compassmaxrange","1800");

    thread fx();
    teleports();
    elevators();
    thread secretPipes();
    collectables();
    rewardChecks();
    routeChoices();
    finishMessages();
    endRoomMessages();
    hints();

    level._effect["blue_light"] = loadfx("codjumper/blue_light");
    level._effect["red_light"] = loadfx("codjumper/red_light");
    level._effect["green_light"] = loadfx("codjumper/green_light");
    level._effect["purple_light"] = loadfx("codjumper/purple_light");
    level._effect["yellow_light"] = loadfx("codjumper/yellow_light");
    level._effect["white_light"] = loadfx("codjumper/white_light");
    level._effect["cyan_light"] = loadfx("codjumper/cyan_light");

    wait 1;
    if (isDefined(game) && isDefined(game["music"]) && isDefined(game["music"]["suspense"]))
    {
        for (i = 0; i < game["music"]["suspense"].size; i++)
        {
            game["music"]["suspense"][i] = "null";
        }
    }
}

// The original teleporters waited 0.1 seconds after each teleport.
teleports()
{
    cooldownSeconds = 0.1;
    triggers = getEntArray("teleport", "targetname");
    for (i = 0; i < triggers.size; i++)
    {
        message = undefined;
        if (isDefined(triggers[i].target) && triggers[i].target == "shrinetp1_end")
        {
            message = "^6<3<3<3 ^7LEGENDS ^6<3<3<3";
        }
        if (triggers[i].classname == "trigger_damage")
        {
            triggers[i] thread shotTeleport(cooldownSeconds, message);
        }
        else
        {
            triggers[i] thread maps\mp\_opencj_map_players::transporter(cooldownSeconds, false, message);
        }
    }

    // The FUN room's finish also takes the player back to the end room.
    funEnd = getEnt("fun_end", "targetname");
    if (isDefined(funEnd))
    {
        funEnd thread maps\mp\_opencj_map_players::transporter(0, false);
    }

    // Shooting the sign in the end room sends the player to the sauna.
    finland = getEnt("finland", "targetname");
    sauna = getEnt("auto24", "targetname");
    if (isDefined(finland) && isDefined(sauna))
    {
        finland thread shotTeleport(0, "^4T^7O^4R^7I^4L^7L^4E^7!", sauna);
    }
}

// A damage trigger is shot from a distance, so the shooter is usually not touching it.
// Teleport the shooter at once, through the same placement as OpenCJ's touch teleports.
shotTeleport(cooldownSeconds, message, destination)
{
    if (!isDefined(destination) && isDefined(self.target))
    {
        destination = getEnt(self.target, "targetname");
    }
    if (!isDefined(destination))
    {
        return;
    }
    for (;;)
    {
        self waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player))
        {
            continue;
        }
        if (self maps\mp\_opencj_map_players::isCoolingDown(player))
        {
            continue;
        }
        player openCJ\mapBoost::cancel();
        player setOriginAndAngles(destination.origin, destination.angles);
        self maps\mp\_opencj_map_players::startCooldown(player, cooldownSeconds);
        if (isDefined(message))
        {
            player iPrintLnBold(message);
        }
    }
}

// The armory elevator and the secret elevator are shared by everyone: one ride at a time.
elevators()
{
    level.eleReady = true;
    eles = getEntArray("trigger_armoryele", "targetname");
    for (i = 0; i < eles.size; i++)
    {
        eles[i] thread armoryele();
    }
    thread secretele();
}

armoryele()
{
    object = getent("armoryele","targetname");
    while(1)
    {
        self waittill("trigger" , player);
        if(level.eleReady) {
            level.eleReady = false;
            wait(1);
            object movez(-444, 4, 1, 2);
            object waittill("movedone");
            wait(3);
            object movez(444, 4, 1, 2);
            object waittill("movedone");
            wait(1);
            level.eleReady = true;
        }
    }
}

secretele()
{
    trigger = getent("trigger_secretele","targetname");
    object = getent("secretele","targetname");
    while(1)
    {
        trigger waittill ("trigger" , player);
        wait(2);
        object movez(608, 5, 1, 2);
        object waittill("movedone");
        wait(2);
        object movez(-608, 5, 1, 2);
        object waittill("movedone");
        wait(1);
    }
}

// One use opens the pipes in the end room for everyone, for the rest of the map.
secretPipes()
{
    trigger = getEnt("trigger_pipes", "targetname");
    leftPipe = getEnt("pipes1", "targetname");
    rightPipe = getEnt("pipes2", "targetname");
    if (!isDefined(trigger) || !isDefined(leftPipe) || !isDefined(rightPipe))
    {
        return;
    }
    for (;;)
    {
        trigger waittill("trigger", player);
        if (maps\mp\_opencj_map_players::canActivate(player))
        {
            break;
        }
    }
    leftPipe movex(56, 3, 1, 2);
    rightPipe movex(-56, 3, 1, 2);
    rightPipe waittill("movedone");
    if (isDefined(player))
    {
        player iPrintLn("The door to the ^6SECRET ^7area is now open!");
    }
    wait 1;
    if (isDefined(player))
    {
        player iPrintLn("Access it from the END room!");
    }
}

// Collectables are shared: each one counts once for the whole server, and the secret doors
// and reward rooms open when everyone together has found all of a kind.
collectables()
{
    level.buttons_count = [];
    level.buttons_count["^6BHOP^7"] = 0;
    level.buttons_count["^2EASY^7"] = 0;
    level.buttons_count["^4INTERMEDIATE^7"] = 0;
    level.buttons_count["^1HARD^7"] = 0;
    level.buttons_count["^3Gold Bar^7"] = 0;

    level.buttons_arr = [];
    level.buttons_arr["^6BHOP^7"] = getEntArray("button", "targetname");
    level.buttons_arr["^2EASY^7"] = getEntArray("easy_button", "targetname");
    level.buttons_arr["^4INTERMEDIATE^7"] = getEntArray("inter_button", "targetname");
    level.buttons_arr["^1HARD^7"] = getEntArray("hard_button", "targetname");
    level.buttons_arr["^3Gold Bar^7"] = getEntArray("grav_button", "targetname");

    routes = getArrayKeys(level.buttons_arr);
    for (i = 0; i < routes.size; i++)
    {
        for (j = 0; j < level.buttons_arr[routes[i]].size; j++)
        {
            level.buttons_arr[routes[i]][j] thread collectable(routes[i]);
        }
    }
}

// The bhop collectables end a bhop stage and also send the player back up.
collectable(route)
{
    found = false;
    bhopReturn = getEnt("auto15", "targetname");
    for (;;)
    {
        self waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player))
        {
            continue;
        }
        if (route == "^6BHOP^7")
        {
            self maps\mp\_opencj_map_players::teleportPlayer(player, 0, false, bhopReturn);
        }
        if (found)
        {
            continue;
        }
        found = true;
        level.buttons_count[route]++;
        player iPrintLn(level.buttons_count[route] + " of " + level.buttons_arr[route].size +
                        " collectables found for " + route + " secret!");
    }
}

rewardChecks()
{
    thread secretDoor("secretroom", "secretdoor", "^6BHOP^7", -192);
    thread secretDoor("hardtrigger", "harddoor", "^1HARD^7", 184);
    thread rewardTeleport("easytrigger", "auto18", "^2EASY^7", "collectables");
    thread rewardTeleport("intertrigger", "auto21", "^4INTERMEDIATE^7", "collectables");
    thread rewardTeleport("gravtrigger", "auto19", "^3Gold Bar^7", "^3Gold Bars^7");
}

// The door opens for everyone once all collectables of its kind are found, and stays open.
secretDoor(triggerName, doorName, route, moveHeight)
{
    trigger = getEnt(triggerName, "targetname");
    door = getEnt(doorName, "targetname");
    if (!isDefined(trigger) || !isDefined(door))
    {
        return;
    }
    // The original showed its status lines one second apart; one line now says the same.
    deniedSeconds = 3;
    for (;;)
    {
        trigger waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player))
        {
            continue;
        }
        if (level.buttons_count[route] == level.buttons_arr[route].size)
        {
            break;
        }
        if (trigger maps\mp\_opencj_map_players::isCoolingDown(player))
        {
            continue;
        }
        trigger maps\mp\_opencj_map_players::startCooldown(player, deniedSeconds);
        player iPrintLnBold("^7Only ^6" + level.buttons_count[route] + "/" + level.buttons_arr[route].size +
                            " ^7collectables found! ^1Access Denied");
    }
    player iPrintLnBold("^7All collectables found! ^2Access Granted");
    door movez(moveHeight, 3, 1, 2);
    door waittill("movedone");
    trigger delete();
}

// A reward room lets in each player who asks once all collectables of its kind are found.
rewardTeleport(triggerName, destinationName, route, itemName)
{
    trigger = getEnt(triggerName, "targetname");
    destination = getEnt(destinationName, "targetname");
    if (!isDefined(trigger) || !isDefined(destination))
    {
        return;
    }
    answerSeconds = 3;
    for (;;)
    {
        trigger waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player))
        {
            continue;
        }
        if (trigger maps\mp\_opencj_map_players::isCoolingDown(player))
        {
            continue;
        }
        if (level.buttons_count[route] == level.buttons_arr[route].size)
        {
            if (trigger maps\mp\_opencj_map_players::teleportPlayer(player, answerSeconds, false, destination))
            {
                player iPrintLnBold("^7All " + itemName + " ^7found! ^2Access Granted");
            }
            continue;
        }
        trigger maps\mp\_opencj_map_players::startCooldown(player, answerSeconds);
        player iPrintLnBold("^7Only ^6" + level.buttons_count[route] + "/" + level.buttons_arr[route].size +
                            " ^7" + itemName + " found! ^1Access Denied");
    }
}

// The route starts confirm the player's choice in the corner, as the original did.
routeChoices()
{
    choiceSeconds = 2;
    thread choiceMessage("easy_start", "You chose ^2EASY ^7way!", choiceSeconds);
    thread choiceMessage("inter_start", "You chose ^4INTERMEDIATE ^7way!", choiceSeconds);
    thread choiceMessage("hard_start", "You chose ^1HARD ^7way!", choiceSeconds);
    thread choiceMessage("test_start", "You chose ^3TEST ^7way!", choiceSeconds);
    thread choiceMessage("fun_start", "You chose ^3FUN ^7room!", choiceSeconds);
    thread choiceMessage("funky_start", "You chose ^5mp_funky SECRET ^7way!", choiceSeconds);
    bhopChoiceSeconds = 5;
    thread choiceMessage("bhopsecret", "^7You chose ^6Bhop SECRET ^7way!", bhopChoiceSeconds);
}

choiceMessage(triggerName, message, cooldownSeconds)
{
    trigger = getEnt(triggerName, "targetname");
    if (!isDefined(trigger))
    {
        return;
    }
    for (;;)
    {
        trigger waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player))
        {
            continue;
        }
        if (trigger maps\mp\_opencj_map_players::isCoolingDown(player))
        {
            continue;
        }
        trigger maps\mp\_opencj_map_players::startCooldown(player, cooldownSeconds);
        player iPrintLn(message);
    }
}

finishMessages()
{
    thread finishMessage("easy_end", "^7You finished the ^2EASY ^7way!");
    thread finishMessage("inter_end", "^7You finished the ^4INTERMEDIATE ^7way!");
    thread finishMessage("hard_end", "^7You finished the ^1HARD ^7way!");
    thread finishMessage("test_end", "^7You finished the ^3TEST ^7way!");
    thread finishMessage("fun_end", "^7You reached the top of the ^3FUN ^7room!");
    thread finishMessage("funky_end", "^7You finished the ^5mp_funky SECRET ^7way!");
}

// Each player sees their own finish message once per connection. OpenCJ already
// announces finishes to everyone and times the runs.
finishMessage(targetName, message)
{
    trigger = getEnt(targetName, "targetname");
    if (!isDefined(trigger))
    {
        return;
    }
    for (;;)
    {
        trigger waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player))
        {
            continue;
        }
        if (!isDefined(player.sierraFinished))
        {
            player.sierraFinished = [];
        }
        if (isDefined(player.sierraFinished[targetName]))
        {
            continue;
        }
        player.sierraFinished[targetName] = true;
        player iPrintLnBold(message);
    }
}

// The mapper's credits, greetings and jokes in the end room, at the funky secret's end and
// at two spots along the routes, shown only to the touching player.
endRoomMessages()
{
    messageSeconds = 5;
    messages = [];
    messages["creator"] = "Map created by ^1Funk";
    messages["cocreator"] = "Co-Creators: \n^3Stagox \n^3Skorpiik";
    messages["drizz"] = "'\'Noodles are nicer when boiled'\'\n - Drizzjeh";
    messages["treax"] = "'\'Noob is great'\'\n - Treaxer";
    messages["toxic"] = "'\'Tits getting big lately'\'\n - Toxic";
    messages["credits1"] = "Thank you to ^2Noob^7, ^2Skazy^7, ^2Boat^7, ^2BUSH1DO ^7and ^2Ultimate ^7for all of their mapping and scripting help!";
    messages["credits2"] = "Thank you to ^4NoobAim^7, ^4Moug^7, ^4Drizzjeh ^7and ^4Treaxer ^7for their constant testing!";
    messages["credits3"] = "Special thank you to ^6Drizzjeh ^7for making the ^4Intermediate ^7way Walkthrough!";
    messages["credits4"] = "Special thank you to ^6NoobAim ^7for performing the ^1Hard ^7way Walkthrough!";
    messages["credits5"] = "Thanks to all other testers for their feedback!";
    // The map info sign beside the spawn answers only a player who presses Use on it.
    messages["mapinfo"] = "^1mp_sierra ^7created by ^1Funk^7\nv1.1\nReleased in 6.8.2018";
    messages["hawk"] = "^5hawk pls";
    messages["frisbee"] = "^5frisbee <3";
    messages["funky1"] = "^7Originally made in 2016, I hope you enjoyed!";
    messages["funky2"] = "^7Rest in Pepperonis ^5mp_funky^7!";
    messages["jack1"] = "^7Only Jack0p could land this...";
    messages["jack2"] = "^7Oh it's you... Welcome, Jack0p!";
    names = getArrayKeys(messages);
    for (i = 0; i < names.size; i++)
    {
        maps\mp\_opencj_map_players::messageTriggers(names[i], messages[names[i]], messageSeconds);
    }
    thread pawz();
}

// Greets the touching player by name; the original repeated it at most every 30 seconds.
pawz()
{
    trigger = getEnt("pawz", "targetname");
    if (!isDefined(trigger))
    {
        return;
    }
    greetingSeconds = 30;
    for (;;)
    {
        trigger waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player))
        {
            continue;
        }
        if (trigger maps\mp\_opencj_map_players::isCoolingDown(player))
        {
            continue;
        }
        trigger maps\mp\_opencj_map_players::startCooldown(player, greetingSeconds);
        player iPrintLnBold("^6" + player.name + " ^7> Pawz");
    }
}

hints()
{
    // Shooting this sign on the hard way points stuck players to the walkthrough.
    hintSeconds = 5;
    maps\mp\_opencj_map_players::messageTriggers("hardwt",
        "^7Check out the ^1Hard ^7way walkthrough if you are having trouble!", hintSeconds);
}

// The music room: each player starts and stops their own mix. Playing one mix does not
// stop another that is still playing, as in the original.
musicRoom()
{
    thread musicSwitch(1, "^6Synthwave Mix", 914);
    thread musicSwitch(2, "^1Drum & Bass Mix", 818);
    thread musicSwitch(3, "^5House Mix", 909);
    thread musicSwitch(4, "^3Trap & Moombah Mix", 959);
}

musicSwitch(track, title, lengthSeconds)
{
    trigger = getEnt("funk" + track, "targetname");
    if (!isDefined(trigger))
    {
        return;
    }
    switchSeconds = 0.25;
    for (;;)
    {
        trigger waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player))
        {
            continue;
        }
        if (trigger maps\mp\_opencj_map_players::isCoolingDown(player))
        {
            continue;
        }
        trigger maps\mp\_opencj_map_players::startCooldown(player, switchSeconds);
        if (isDefined(player.sierraTrack) && player.sierraTrack == track)
        {
            player notify("sierra_music_changed");
            player.sierraTrack = undefined;
            player playLocalSound("blank");
            player iPrintLn("^3Music ^1Stopped");
            continue;
        }
        player thread playTrack(track, title, lengthSeconds);
    }
}

// The track counts as playing until it ends or the player picks or stops another.
playTrack(track, title, lengthSeconds)
{
    self notify("sierra_music_changed");
    self endon("sierra_music_changed");
    self endon("disconnect");
    ambientStop(0);
    self iPrintLn("^7Now playing: " + title);
    self playLocalSound("funk" + track);
    self.sierraTrack = track;
    wait lengthSeconds;
    self.sierraTrack = undefined;
}

//FX Stuff
triggerCustomFX(fxid, origin, angle, delay){
    wait 0.05;
    if(delay > 0) wait delay;
 
    up = AnglesToUp(angle);
    forward = AnglesToForward(angle);
 
    level.fx = SpawnFX(level._effect[fxid], origin, forward, up);
    TriggerFX(level.fx);
}

fx()
{
    triggerCustomFX( "blue_light", (6548, 4096, -1184), (270,0,0), 0);
    triggerCustomFX( "blue_light", (6548, 3648, -1184), (270,0,0), 0);
    triggerCustomFX( "blue_light", (946, 96, 484), (270,0,0), 0);
    triggerCustomFX( "blue_light", (946, -96, 484), (270,0,0), 0);
    triggerCustomFX( "blue_light", (24128, 6144, -9342), (270,0,0), 0);
    triggerCustomFX( "blue_light", (13476, -21295, -13336), (270,0,0), 0);
    triggerCustomFX( "blue_light", (-133, -64, -195), (270,0,0), 0);
    triggerCustomFX( "blue_light", (-133, 64, -195), (270,0,0), 0);
   
    triggerCustomFX( "red_light", (1352, 7408, -2420), (270,0,0), 0);
    triggerCustomFX( "red_light", (1352, 6768, -2420), (270,0,0), 0);
    triggerCustomFX( "red_light", (1106, 96, 1028), (270,0,0), 0);
    triggerCustomFX( "red_light", (1106, -96, 1028), (270,0,0), 0);
    triggerCustomFX( "red_light", (-6560, 12896, -6014), (270,0,0), 0);
    triggerCustomFX( "red_light", (-7296, 12160, -6014), (270,0,0), 0);
    triggerCustomFX( "red_light", (-8192, 18336, -6782), (270,0,0), 0);
    triggerCustomFX( "red_light", (-13884, 21184, -7696), (270,0,0), 0);
    triggerCustomFX( "red_light", (-13952, 21248, -7696), (270,0,0), 0);
    triggerCustomFX( "red_light", (-13472, 26208, -7230), (270,0,0), 0);
    triggerCustomFX( "red_light", (-11756, 26924, -10366), (270,0,0), 0);
    triggerCustomFX( "red_light", (-6336, 28288, -11198), (270,0,0), 0);
    triggerCustomFX( "red_light", (-6372, 28512, -11296), (270,0,0), 0);
    triggerCustomFX( "red_light", (-6372, 28576, -11296), (270,0,0), 0);
    triggerCustomFX( "red_light", (14464, 7472, -21310), (270,0,0), 0);
    triggerCustomFX( "red_light", (14064, 7760, -21758), (270,0,0), 0);
    triggerCustomFX( "red_light", (19768, 20248, -19646), (270,0,0), 0);
    triggerCustomFX( "red_light", (20016, 20288, -19262), (270,0,0), 0);
	triggerCustomFX( "red_light", (8203, -3200, 616), (270,0,0), 0);
   
    triggerCustomFX( "green_light", (786, 96, 100), (270,0,0), 0);
    triggerCustomFX( "green_light", (786, -96, 100), (270,0,0), 0);
    triggerCustomFX( "green_light", (1508, -256, 836), (270,0,0), 0);
    triggerCustomFX( "green_light", (-498, -309, 38), (270,0,0), 0);
    triggerCustomFX( "green_light", (1020, 376, 2146), (270,0,0), 0);
    triggerCustomFX( "green_light", (-288, -286, 2624), (270,0,0), 0);
    triggerCustomFX( "green_light", (462, 106, 2160), (270,0,0), 0);
    triggerCustomFX( "green_light", (608, 88, 2146), (270,0,0), 0);
    triggerCustomFX( "green_light", (492, -710, 2000), (270,0,0), 0);
    triggerCustomFX( "green_light", (702, 0, 1701), (270,0,0), 0);
    triggerCustomFX( "green_light", (7653, -7661, -23383), (270,0,0), 0);
    triggerCustomFX( "green_light", (7550, -4896, -24072), (270,0,0), 0);
    triggerCustomFX( "green_light", (7872, -5340, -24072), (270,0,0), 0);
	triggerCustomFX( "green_light", (8200, -3425, 616), (270,0,0), 0);
   
    triggerCustomFX( "purple_light", (-504, -128, 1344), (270,0,0), 0);
    triggerCustomFX( "purple_light", (-504, 128, 1344), (270,0,0), 0);
    triggerCustomFX( "purple_light", (68, 336, 2928), (270,0,0), 0);
    triggerCustomFX( "purple_light", (68, 544, 2928), (270,0,0), 0);
    triggerCustomFX( "purple_light", (2006, -5076, -1264), (270,0,0), 0);
    triggerCustomFX( "purple_light", (2038, -5076, -1264), (270,0,0), 0);
    triggerCustomFX( "purple_light", (2070, -5076, -1264), (270,0,0), 0);
    triggerCustomFX( "purple_light", (8160, -8032, -6462), (270,0,0), 0);
    triggerCustomFX( "purple_light", (8160, -9376, -6462), (270,0,0), 0);
    triggerCustomFX( "purple_light", (3232, 7568, -3742), (270,0,0), 0);
    triggerCustomFX( "purple_light", (3424, 7568, -3742), (270,0,0), 0);
	triggerCustomFX( "purple_light", (7720, -3427, 616), (270,0,0), 0);
   
    triggerCustomFX( "yellow_light", (-360, -1020, 200), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-216, -1020, 200), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-360, 1020, 200), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-216, 1020, 200), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-119, -327, 2198), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (1248, 544, 848), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (1248, 576, 848), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (1248, 608, 848), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-9568, -7876, -5904), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-9532, -7840, -5904), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-11484, -7808, -5792), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-11520, -7772, -5792), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-10052, -6624, -5488), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-10016, -6660, -5488), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-11240, -4772, -5912), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-12080, -5228, -5520), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-12044, -5264, -5520), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-15676, -7232, -7040), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-15484, -8508, -6544), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-15620, -8640, -6544), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-15744, -8764, -7040), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-15876, -8896, -7040), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-16192, -6724, -6384), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-16972, -5524, -7484), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-16324, -5248, -6304), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-19904, -2788, -6544), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-22560, -5884, -8032), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-22524, -5920, -8032), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-24800, -2596, -8632), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-25540, -320, -8544), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-25504, -356, -8544), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-24500, 864, -8392), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-24464, 828, -8392), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-22944, 1060, -8352), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (-19799, 352, -9904), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (7192, -7664, -23403), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (4608, 18944, -14975), (270,0,0), 0);
    triggerCustomFX( "yellow_light", (1780, -9, 12054), (270,0,0), 0);
	triggerCustomFX( "yellow_light", (7976, -3427, 616), (270,0,0), 0);
   
    triggerCustomFX( "white_light", (2688, 3968, 268), (270,0,0), 0);  
    triggerCustomFX( "white_light", (1018, -343, 2146), (270,0,0), 0);
    triggerCustomFX( "white_light", (-88, 0, -282), (270,0,0), 0);
    triggerCustomFX( "white_light", (-84, 313, 6), (270,0,0), 0);
 
    triggerCustomFX( "cyan_light", (1248, -528, 848), (270,0,0), 0);
    triggerCustomFX( "cyan_light", (1248, -560, 848), (270,0,0), 0);
    triggerCustomFX( "cyan_light", (1248, -592, 848), (270,0,0), 0);
    triggerCustomFX( "cyan_light", (75, -748, 32), (270,0,0), 0);
	triggerCustomFX( "cyan_light", (8203, -2944, 616), (270,0,0), 0);
}

