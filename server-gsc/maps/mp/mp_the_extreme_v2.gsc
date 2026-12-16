
//scripts by  Arkani, Blade and Fr33g !t, thanks to IzNoGoD too!
//visit vistic-clan.net and 3xp-clan.com

//map by Arkani
// My Steam http://steamcommunity.com/id/rextrus

//thanks to Ultimate for permission to create a second version
// His Steam: http://steamcommunity.com/id/LitkuReiska

// OpenCJ cleanup of the original map scripts:
// - the weapon pickups, the camera and player model menus with their forced client
//   settings, the map's saved leaderboard and the GUID exceptions of the letter funnel
//   and the artifact doors are removed;
// - the welcome shown after spawning is removed; the mapper credit stays in the end
//   room, without the Steam contact;
// - finish times, roofs, secrets, letters, artifacts and the end room messages reach
//   only the player who reaches them; the taunts and jokes stay removed;
// - the bounce pads no longer force view kick and hardcore HUD settings on the player
//   and no longer leave a health reward;
// - teleports act at once while the player touches them, without holding the trigger
//   for everyone; the fall loop and the letter funnel still keep the player's speed.
#include maps\mp\_utility;
#include maps\mp\gametypes\_hud_util;
#include common_scripts\utility;

main()
{
    maps\mp\_load::main();
    maps\mp\mp_the_extreme_v2_cameras::init();
    maps\mp\mp_the_extreme_v2_leaderboard::init();
    maps\mp\mp_the_extreme_v2_motions::init();
    maps\mp\mp_the_extreme_v2_music::init();

    game["allies"] = "marines";
    game["axis"] = "opfor";
    game["attackers"] = "allies";
    game["defenders"] = "axis";
    game["allies_soldiertype"] = "desert";
    game["axis_soldiertype"] = "desert";

    // The six letters of A.R.K.A.N.I are found once for the whole server.
    level.letters = 0;
    level.extremeLettersFound = [];
    level.hawkbrush = false;

    setdvar("r_specularcolorscale","5");
    setdvar("r_glowbloomintensity0",".25");
    setdvar("r_glowbloomintensity1",".25");
    setdvar("r_glowskybleedintensity0",".3");
    setdvar("compassmaxrange","1800");

    setdvar("jump_slowdownenable","0");
    setDvar("bg_fallDamageMaxHeight", 9999);
    setDvar("bg_fallDamageMinHeight", 9998);

    thread teleporter();
    endMessages();
    thread easy_roof();
    thread bouncer("speed", 13);
    thread bouncer("speed2", 14);
    thread bouncer("speed3", 5);
    thread bouncer("speed4", 9);
    thread bouncer("speed8", 7);
    thread bouncer("speed7", 2);

    bounce  = getEntArray("speed5", "targetname");

    for(i = 0;i < bounce.size;i++)
    {
        bounce[i] thread bounce();
    }

    thread potato_secret();
    thread pro();
    thread fin_funk();
    thread explus();
    thread explusend();

    thread artifact("art_acti1");
    thread artifact("art_acti2");
    thread artifact("art_acti3");
    thread door1();
    thread door2();
    thread door3();

    thread cheater();
    thread eztp("bringtotop", "top_origin");
    thread eztp("bringtobottom", "bot_origin");
    thread extopreset();
    thread exbottomland();
    thread extopland();
    thread intertopreset();
    thread interbottomland();
    thread intertopland();
    thread detroit();
    thread end_interpluslastTOP();
}

// The map's per-player progress. Triggers can fire before a connecting player was
// set up, so every handler makes sure the state exists. Spawning does not reset it.
ensurePlayerState()
{
    if (isDefined(self.extremeStateReady))
    {
        return;
    }
    self.extremeStateReady = true;
    self.keys = 0;
    self.artifactsFound = [];
    self.door1 = false;
    self.door2 = false;
    self.door3 = false;
    self.easy_roof = false;
    self.pro = false;
    self.end_interpluslastTOP = false;
    self.fin_funk = false;
    self.ex_bot = false;
    self.ex_top = false;
    self.int_bot = false;
    self.int_top = false;
    self.blade = false;
    self.potato_secret = false;
    self.extrplus = false;
    self.extrplusfin = false;
}

addletter(which)
{
   letter = getent(which, "targetname");

    for(;;)
    {
        letter movez(20, 1, 0.3, 0.3);
        letter waittill("movedone");
        letter  movez(-20, 1, 0.3, 0.3);
        letter waittill("movedone");
    }
}
intertopreset()
{
    reset = getent("interreset", "targetname");

    for(;;)
    {
        reset waittill("trigger", who);
        if (!maps\mp\_opencj_map_players::canActivate(who))
        {
            continue;
        }
        who ensurePlayerState();
        who.int_bot = false;
    }
}
interbottomland()
{
    bottom = getent("interbot", "targetname");

    for(;;)
    {
        bottom waittill("trigger", who);
        if (!maps\mp\_opencj_map_players::canActivate(who))
        {
            continue;
        }
        who ensurePlayerState();
        who.int_bot = true;
    }
}
intertopland()
{
    top = getent("intertop", "targetname");

    for(;;)
    {
        top waittill("trigger", who);
        if (!maps\mp\_opencj_map_players::canActivate(who))
        {
            continue;
        }
        who ensurePlayerState();
        if(!who.int_top && !who.int_bot)
        {
            who iPrintLnBold(who.name+" has landed ^5Inter Roof!");
            who.int_top = true;
        }
    }
}
extopreset()
{
    reset = getent("extremetopreset", "targetname");

    for(;;)
    {
        reset waittill("trigger", who);
        if (!maps\mp\_opencj_map_players::canActivate(who))
        {
            continue;
        }
        who ensurePlayerState();
        who.ex_bot = false;
    }
}
exbottomland()
{
    bottom = getent("extremebot", "targetname");

    for(;;)
    {
        bottom waittill("trigger", who);
        if (!maps\mp\_opencj_map_players::canActivate(who))
        {
            continue;
        }
        who ensurePlayerState();
        who.ex_bot = true;
    }
}
extopland()
{
    top = getent("extremetop", "targetname");

    for(;;)
    {
        top waittill("trigger", who);
        if (!maps\mp\_opencj_map_players::canActivate(who))
        {
            continue;
        }
        who ensurePlayerState();
        if(!who.ex_top && !who.ex_bot)
        {
            who iPrintLnBold(who.name+" has landed ^5Extreme Roof!");
            who.ex_top = true;
        }
    }
}
calculateTimes(time)
{
    fintime = [];
   fintime["min"] = int(time / 1000 / 60);
   fintime["sec"] = int((time - fintime["min"] * 60 * 1000) / 1000);
   if(fintime["sec"] < 10){
        temp = fintime["sec"];
        fintime["sec"] = "0";
        fintime["sec"] += temp;
   }

   fintime["msec"] = int((time - (fintime["min"] * 60 * 1000) - (int(fintime["sec"]) * 1000)));
    return fintime;
}
explus()
{
    trig = getEnt("extrplus", "targetname");

    for(;;)
    {
        trig waittill( "trigger", who );
        if (!maps\mp\_opencj_map_players::canActivate(who))
        {
            continue;
        }
        who ensurePlayerState();
        if(!who.extrplus)
        {
            who.timestart = getTime();
            who.extrplus=true;
            who.extrplusfin = false;
        }
    }
}

// OpenCJ announces every finish itself; the map's own time goes to the player only.
explusend()
{
    trigger = getent("explusend", "targetname");

    for(;;)
    {
        trigger waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player))
        {
            continue;
        }
        player ensurePlayerState();
        if(!player.extrplus || player.extrplusfin)
        {
            continue;
        }
        player.extrplusfin = true;
        player.timeend = getTime() - player.timestart;
        player.timeend = calculateTimes(player.timeend);
        player iPrintLnBold(player.name+" ^7 has finished ^5Extreme PLUS ^7Way in " + player.timeend["min"] + ":" +player.timeend["sec"] + "!");
        player.extrplus=false;
    }
}
bounce()
{
    for(;;)
    {
        self waittill("trigger", p);
        if (!maps\mp\_opencj_map_players::canActivate(p))
        {
            continue;
        }

        if(!isDefined(p.bouncing))
        {
            p thread player_bounce(self);
        }
    }
}

player_bounce(trigger)
{
    self endon("disconnect");
    self.bouncing = true;

    vel = self getVelocity();

    temp0 = (((vel[0] < 350 && vel[0] > 0) || (vel[0] > -350 && vel[0] < 0)));
    temp1 = (((vel[1] < 350 && vel[1] > 0) || (vel[1] > -350 && vel[1] < 0)));

    if((!temp0 && !temp1) || vel[2] > -350)
    {
        wait 1;

        self.bouncing = undefined;
        return;
    }

    self openCJ\mapApi::emulateKnockback(1000, (0,0,1), (vel[2]*-9)-500);

    while(self isTouching(trigger))
    {
        wait 0.05;
    }

    self.bouncing = undefined;
}

// The fall loop under the easy end: falling through one trigger moves the player to
// the other one and keeps their speed, so the fall builds speed for the speed5 bounce.
eztp(triggerName, destinationName)
{
    trigger = getEnt(triggerName, "targetname");
    destination = getEnt(destinationName, "targetname");
    if (!isDefined(trigger) || !isDefined(destination))
    {
        return;
    }

    for (;;)
    {
        trigger waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player) || !(player isTouching(trigger)))
        {
            continue;
        }
        player openCJ\mapBoost::cancel();
        player setOrigin(destination.origin);
    }
}

// Damage is only the push here. The original also forced the player's view kick
// and hardcore HUD client settings and kept the added health; neither stays.
bouncer(which, height)
{
    trigger = getEnt (which, "targetname");
    if (!isDefined(trigger))
    {
        return;
    }

    while(1)
    {
        trigger waittill ("trigger", who);
        if (!maps\mp\_opencj_map_players::canActivate(who))
        {
            continue;
        }
        who maps\mp\_opencj_map::damageBoost(height, (-90, 0, 0));
    }
}

// The end room credits and thanks, each shown to the touching player at most every
// 3 seconds. The original's other numbered messages were jokes and taunts.
endMessages()
{
    messages = [];
    messages[0] = "Thanks to ^5Moug^7 for creating jumps with me!";
    messages[1] = "Thanks to ^5Fr33g !t^7, ^5Blade ^7and ^5IzNoGoD^7 for script helping!";
    messages[5] = "^5Special ^7Thanks: ^1Funk ^7for doing ^6Walkthroughs^7 and ^5Map Trailer^7!";
    messages[6] = "Thanks to the ^1CoD^7Jumper Community for being active!";
    messages[7] = "Map by ^5Arkani";
    messages[8] = "^5Special ^7Thanks: ^1Drizzjeh ^7 and ^1Xploz ^7for doing ^6Walkthroughs^7!";
    messages[9] = "Thanks for playing this map! I hope you enjoyed ^2mp_the_extreme_v2^7!";
    messageSeconds = 3;
    numbers = getArrayKeys(messages);
    for (i = 0; i < numbers.size; i++)
    {
        triggerName = "message_" + numbers[i];
        maps\mp\_opencj_map_players::messageTriggers(triggerName, messages[numbers[i]], messageSeconds);
    }
}

potato_secret()
{
    trigger = getent("potato_secret", "targetname");

    for(;;)
    {
        trigger waittill("trigger", who);
        if (!maps\mp\_opencj_map_players::canActivate(who))
        {
            continue;
        }
        who ensurePlayerState();
        if(!who.potato_secret)
        {
            who.potato_secret = true;
            who iPrintLnBold(who.name+" found the ^3Potato ^7Secret!");
        }
    }
}

pro()
{
    trigger = getent("pro", "targetname");

    for(;;)
    {
        trigger waittill("trigger", who);
        if (!maps\mp\_opencj_map_players::canActivate(who))
        {
            continue;
        }
        who ensurePlayerState();
        if(!who.pro)
        {
            who.pro = true;
            who iPrintLnBold(who.name+" is ^5Pro^7!");
        }
    }
}

end_interpluslastTOP()
{
    trigger = getent("end_interpluslastTOP", "targetname");

    for(;;)
    {
        trigger waittill("trigger", who);
        if (!maps\mp\_opencj_map_players::canActivate(who))
        {
            continue;
        }
        who ensurePlayerState();
        if(!who.end_interpluslastTOP)
        {
            who.end_interpluslastTOP = true;
            who iPrintLnBold(who.name+" landed ^5Inter+ TOP ^7 \n how the fucking hell? ;)");
        }
    }
}

// The Funk secret sends the player back down to the elevator. The finder first gets
// 11 seconds to look at the picture, as in the original; later touches send at once.
fin_funk()
{
    trigger = getent("fin_funk", "targetname");
    brush = getent("hawk", "targetname");
    target = getent("ele1","targetname");
    if (!isDefined(trigger) || !isDefined(brush) || !isDefined(target))
    {
        return;
    }
    pictureSeconds = 11;
    teleportCooldownSeconds = 1;

    for(;;)
    {
        trigger waittill("trigger", who);
        if (!maps\mp\_opencj_map_players::canActivate(who))
        {
            continue;
        }
        who ensurePlayerState();
        if(!who.fin_funk && !level.hawkbrush)
        {
            who.fin_funk = true;
            who iPrintLnBold(who.name+" found ^5F^7u^5n^7k ^5S^7e^5c^7r^5e^7t!");
            who iPrintLnBold("Here you go with a nice picture of 3xP' Hawk!");
            thread showHawkPicture(brush);
            trigger maps\mp\_opencj_map_players::startCooldown(who, pictureSeconds);
            continue;
        }
        trigger maps\mp\_opencj_map_players::teleportPlayer(who, teleportCooldownSeconds, false, target);
    }
}

// One picture shared by everyone: it slides out for 10 seconds, then back.
showHawkPicture(brush)
{
    level.hawkbrush = true;
    wait 1;
    brush movex(-3, 1);
    wait 10;
    brush movex(3, 1);
    level.hawkbrush = false;
}

teleporter()
{
    // The original waited 0.05 seconds before each teleport.
    teleportCooldownSeconds = 0.05;
    maps\mp\_opencj_map_players::teleports("teleport", teleportCooldownSeconds, false);

    skipDoors = getentarray("teleport2","targetname");
    for(i = 0; i < skipDoors.size; i++)
    {
        skipDoors[i] thread bhopSkip();
    }
}

// Pressing Use twice within five seconds in one of these doors skips the bhop.
bhopSkip()
{
    target = getent(self.target,"targetname");
    if (!isDefined(target))
    {
        return;
    }

    for(;;)
    {
        self waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player) || isDefined(player.extremeSkipPending))
        {
            continue;
        }
        player thread confirmBhopSkip(self, target);
    }
}

// The player must still stand in the door when they confirm, so a position load in
// between is never undone by the skip.
confirmBhopSkip(door, target)
{
    self endon("disconnect");
    self.extremeSkipPending = true;

    windowSeconds = 5;
    frameSeconds = 0.05;
    elapsedSeconds = 0;
    asked = false;
    confirmed = false;
    while (elapsedSeconds < windowSeconds)
    {
        if (self useButtonPressed())
        {
            if (asked)
            {
                confirmed = true;
                break;
            }
            self iPrintLnBold("Are you sure you want to ^5skip^7 the BHop?");
            asked = true;
            wait 1;
            continue;
        }
        elapsedSeconds += frameSeconds;
        wait frameSeconds;
    }

    if (confirmed)
    {
        door maps\mp\_opencj_map_players::teleportPlayer(self, frameSeconds, false, target);
    }
    else
    {
        self iPrintLn("Delay outtimed");
    }
    self.extremeSkipPending = undefined;
}

// Three hidden artifacts per player open the secret rooms in the lobby.
artifact(triggerName)
{
    trig = getEnt(triggerName, "targetname");
    if (!isDefined(trig))
    {
        return;
    }

    while(1)
    {
        trig waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player))
        {
            continue;
        }
        player ensurePlayerState();
        if (isDefined(player.artifactsFound[triggerName]))
        {
            continue;
        }
        player.artifactsFound[triggerName] = true;
        player.keys++;

        player iprintlnBold("^3Congratulations ^2" + player.name + " ^3you have found an ^5Artifact^1!");
        player iprintlnBold("You have found ^5" + player.keys + " ^7out of ^53 ^7Artifacts!");
    }
}

// Each artifact door is one shared door: its listener waits until it has closed again.
door1()
{
    door = getent("secret_dooor", "targetname");
    trig = getent("art_secret", "targetname");

    while(1)
    {
        trig waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player))
        {
            continue;
        }
        player ensurePlayerState();
        if (player.keys < 1)
        {
            trig showDoorHint(player, "^7To open this door, you must find at least ^61 ^7hidden ^6Artifact!");
            continue;
        }
        if(!player.door1)
        {
            if(player.keys == 1)
            {
                player iprintlnbold("You have found ^1" + player.keys + " ^7Artifact! Come on in!");
            }
            else
            {
                player iprintlnbold("You have found ^1" + player.keys + " ^7Artifacts! Come on in!");
            }
            player.door1 = true;
        }

        door rotateyaw(90, 1.5, 0.7, 0.7);
        door waittill("rotatedone");
        wait 2;
        door rotateyaw(-90, 1.5, 0.7, 0.7);
        wait 1;
        door waittill("rotatedone");
    }
}
door2()
{
    door = getent("secret_door_lobby2", "targetname");
    trig = getent("art_secret2", "targetname");

    while(1)
    {
        trig waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player))
        {
            continue;
        }
        player ensurePlayerState();
        if (player.keys < 2)
        {
            trig showDoorHint(player, "^7To open this door, you must find at least ^62 ^7hidden ^6Artifacts!");
            continue;
        }
        if(!player.door2)
        {
            player iprintlnbold("You have found ^1" + player.keys + " ^7Artifacts! Come on in!");
            player.door2 = true;
        }
        door moveZ(248, 4, 0.7, 0.7);
        door waittill("movedone");
        wait 3;
        door moveZ(-248, 4, 0.7, 0.7);
        door waittill("movedone");
    }
}

door3()
{
    door = getent("secret_door_lobby3", "targetname");
    trig = getent("art_secret3", "targetname");

    while(1)
    {
        trig waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player))
        {
            continue;
        }
        player ensurePlayerState();
        if (player.keys < 3)
        {
            trig showDoorHint(player, "^7To open this door, you must find ^63 ^7hidden ^6Artifacts!");
            continue;
        }
        if(!player.door3)
        {
            player iprintlnbold("You have found ^1" + player.keys + " ^7Artifacts! Come on in!");
            player.door3 = true;
        }

        door moveZ(248, 4, 0.7, 0.7);
        door waittill("movedone");
        wait 3;
        door moveZ(-248, 4, 0.7, 0.7);
        door waittill("movedone");
    }
}

// The original repeated this hint at most every 5 seconds, but held the door for
// everyone while it waited. The wait is now the player's own.
showDoorHint(player, message)
{
    hintSeconds = 5;
    if (maps\mp\_opencj_map_players::isCoolingDown(player))
    {
        return;
    }
    maps\mp\_opencj_map_players::startCooldown(player, hintSeconds);
    player iprintlnbold(message);
}

easy_roof()
{
    trigger = getent("ez_roof", "targetname");

    for(;;)
    {
        trigger waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player))
        {
            continue;
        }
        player ensurePlayerState();
        if(!player.easy_roof)
        {
            player.easy_roof = true;
            player iPrintLn(player.name+" landed on ^2Easy ^7Way Roof!");
        }
    }
}

// Sends a player without an artifact out of the secret rooms.
cheater()
{
    trigger = getEnt("cheater", "targetname");
    target = getent("spawn_origin","targetname");
    if (!isDefined(trigger) || !isDefined(target))
    {
        return;
    }
    cooldownSeconds = 1;

    while(1)
    {
        trigger waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player))
        {
            continue;
        }
        player ensurePlayerState();
        if (player.keys > 0)
        {
            continue;
        }
        if (trigger maps\mp\_opencj_map_players::teleportPlayer(player, cooldownSeconds, false, target))
        {
            player iPrintLnBold("^3You ^1tried to get into the secret room by cheating! NOOB!");
        }
    }
}

detroit()
{
    thread arkani();
    thread addletter("lettera");
    thread addletter("letterr");
    thread addletter("letterk");
    thread addletter("lettera2");
    thread addletter("lettern");
    thread addletter("letteri");
    thread letter("lettera_trig", "A");
    thread letter("letterr_trig", "R");
    thread letter("letterk_trig", "K");
    thread letter("lettera2_trig", "A");
    thread letter("lettern_trig", "N");
    thread letter("letteri_trig", "I");
}

// The funnel to the Detroit secret room opens once all six letters were found.
// It keeps the player's speed, as the original did.
arkani()
{
    trigger = getent("detroit_trig", "targetname");
    target = getent("detroit", "targetname");
    if (!isDefined(trigger) || !isDefined(target))
    {
        return;
    }
    letterCount = 6;
    enterCooldownSeconds = 1;
    hintCooldownSeconds = 5;

    for(;;)
    {
        trigger waittill("trigger", who);
        if (!maps\mp\_opencj_map_players::canActivate(who)
            || trigger maps\mp\_opencj_map_players::isCoolingDown(who))
        {
            continue;
        }

        if(level.letters == letterCount)
        {
            if (!(who isTouching(trigger)))
            {
                continue;
            }
            trigger maps\mp\_opencj_map_players::startCooldown(who, enterCooldownSeconds);
            who iPrintLnBold("Congratulations, "+who.name+" you found all 6 Letters of ^5A.R.K.A.N.I!\n^7 You can now enter the^5 Secret^7 Room!");
            who openCJ\mapBoost::cancel();
            who setOrigin(target.origin);
            who iPrintLn(who.name+" found the ^5Detroit Secret^7!");
            continue;
        }
        trigger maps\mp\_opencj_map_players::startCooldown(who, hintCooldownSeconds);
        who iprintlnbold("To enter this funnel, you need to find ^5all 6^7 hidden letters on this map!");
        if(level.letters != 1)
        {
            who iprintlnbold("^5"+level.letters+" ^7letters have been found already.");
        }
        else
        {
            who iprintlnbold("^5"+level.letters+" ^7letter has been found already.");
        }
    }
}

// A letter counts once for the whole server; the finder is told, not everyone.
letter(triggerName, label)
{
    trig = getEnt(triggerName, "targetname");
    if (!isDefined(trig))
    {
        return;
    }
    while(1)
    {
        trig waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player))
        {
            continue;
        }
        if (!isDefined(level.extremeLettersFound[triggerName]))
        {
            level.extremeLettersFound[triggerName] = true;
            level.letters++;
            player iPrintLn(player.name+" found the letter ^5" + label + "^7!");
        }
        else
        {
            player iprintlnBold("This letter has been ^1found^7 already!");
        }
    }
}
