// mp_restyled_v3 by Skazy; easy way by db and Noob. OpenCJ cleanup of the original map script:
// - the credit broadcast at map start and every 15 minutes is removed; the mapper's own
//   end-room credit triggers, which the original never started, now show those credits
//   to the player who walks over them;
// - teleports, wrong-way returns and the music buttons only act on a playing player;
//   the wrong-way returns and the route state they use are kept per player.
// The map's own finish and joke messages stay disabled, as the mapper left them.
main()
{
    game["allies"] = "sas";
    game["axis"] = "russian";
    game["attackers"] = "allies";
    game["defenders"] = "axis";
    game["allies_soldiertype"] = "woodland";
    game["axis_soldiertype"] = "woodland";
    maps\mp\_load::main();

    setdvar("r_glowbloomintensity0", ".25");
    setdvar("r_glowbloomintensity1", ".25");
    setdvar("r_glowskybleedintensity0", ".3");
    setdvar("compassmaxrange", "1800");
    setdvar("jump_slowdownEnable", "0");
    setdvar("bg_falldamagemaxheight", "9999");
    setdvar("bg_falldamageminheight", "9998");
    setdvar("r_specularcolorscale", "1.5");

    rotate("rotate1", 360);
    rotate("rotate2", -360);
    rotate("rotate_hard_a", -360);
    rotate("rotate_hard_b", 360);
    rotate("remix", -360);

    setupTeleports();
    thread setupMusic();
    endRoomCredits();

    thread routeSide("getback_hard_left", "hard_left", 0);
    thread routeSide("getback_hard_left", "hard_right", 1);
    thread routeSide("getback_hard_right", "hard_right", 0);
    thread routeSide("getback_hard_right", "hard_left", 1);
    thread routeSide("setback_hard", "hard_left", 1);
    thread routeSide("setback_hard", "hard_right", 1);
    thread wrongWayTeleport("enter_getback_hard_left", "gohere_getback_hard_left", "hard_left", true);
    thread wrongWayTeleport("enter_getback_hard_right", "gohere_getback_hard_right", "hard_right", true);

    thread routeSide("getback_hard_2", "hard_2", 0);
    thread routeSide("setback_hard_2", "hard_2", 1);
    thread wrongWayTeleport("enter_getback_hard_2", "gohere_getback_hard_2", "hard_2", false);

    thread routeSide("getback_bhop", "bhop", 0);
    thread routeSide("setback_bhop", "bhop", 1);
    thread wrongWayTeleport("enter_getback_bhop", "gohere_getback_bhop", "bhop", false);

    thread routeSide("getback_inter", "inter", 0);
    thread routeSide("setback_inter", "inter", 1);
    thread wrongWayTeleport("enter_getback_inter", "gohere_getback_inter", "inter", false);
}

// Rotate every brush of this name one full turn in 15 seconds, renewed every half second.
rotate(targetName, degrees)
{
    brushes = getEntArray(targetName, "targetname");
    for (i = 0; i < brushes.size; i++)
    {
        brushes[i] thread rotateForever(degrees);
    }
}

rotateForever(degrees)
{
    for (;;)
    {
        self rotateYaw(degrees, 15);
        wait 0.5;
    }
}

// The original waited 0.1 seconds after each teleport.
setupTeleports()
{
    cooldownSeconds = 0.1;
    names = strTok("enter_easy enter_hard_a enter_hard_beg_a enter_hard_beg_b enter_hard " +
        "enter_hard2 enter_hard3 enter_hard3_2 enter_music enter_pissoff enter_pissoff_2 " +
        "enter_bhop enter_bhop_2 enter_bhop_2_2 enter_bhop_3 enter_bhop_4 enter_bhop_end " +
        "enter_inter enter_inter1 enter_inter2 enter_ele enter_secret enter_eleway " +
        "enter_eleway_2", " ");
    for (i = 0; i < names.size; i++)
    {
        maps\mp\_opencj_map_players::teleports(names[i], cooldownSeconds, false);
    }
}

// The mapper's end rooms hold these credits; each reaches only the player who walks
// over it, at most every 7 seconds, as the original's unused end-room script intended.
endRoomCredits()
{
    creditSeconds = 7;
    rooms = strTok("ez inter hard", " ");
    for (i = 0; i < rooms.size; i++)
    {
        thanks = "^6Thanks for playing the map <3";
        if (rooms[i] == "hard")
        {
            thanks = "^1If you finished it legit, you're a madlad.";
        }
        maps\mp\_opencj_map_players::messageTriggers("end1_" + rooms[i], thanks, creditSeconds);
        maps\mp\_opencj_map_players::messageTriggers("end2_" + rooms[i], "^7Map made by ^1Skazy.",
            creditSeconds);
        maps\mp\_opencj_map_players::messageTriggers("end3_" + rooms[i],
            "^2Easy ^7way made by ^1db ^7and ^1Noob.", creditSeconds);
        maps\mp\_opencj_map_players::messageTriggers("end4_" + rooms[i],
            "^7Special thanks to: ^1Funk^7,^1Doodie ^7and ^1IzNoGoD.", creditSeconds);
    }
}

// Each wrong-way pit remembers per player which side of the route they last stood on.
// A player who has not touched any of these triggers counts as 1, as the original set
// every value to 1 on connect.
routeState(player, stateName)
{
    if (!isDefined(player.restyledRoute) || !isDefined(player.restyledRoute[stateName]))
    {
        return 1;
    }
    return player.restyledRoute[stateName];
}

routeSide(triggerName, stateName, value)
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
        if (!isDefined(player.restyledRoute))
        {
            player.restyledRoute = [];
        }
        player.restyledRoute[stateName] = value;
    }
}

wrongWayTeleport(triggerName, destinationName, stateName, showMessage)
{
    trigger = getEnt(triggerName, "targetname");
    destination = getEnt(destinationName, "targetname");
    if (!isDefined(trigger) || !isDefined(destination))
    {
        return;
    }
    // The original waited 0.1 seconds after each return.
    cooldownSeconds = 0.1;
    for (;;)
    {
        trigger waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player) || routeState(player, stateName) != 0)
        {
            continue;
        }
        moved = trigger maps\mp\_opencj_map_players::teleportPlayer(player, cooldownSeconds, false,
            destination);
        if (moved && showMessage)
        {
            player iPrintLn("^1Wrong Way!");
        }
    }
}

getMusicDuration(song)
{
    switch (song)
    {
        case "song1":
            return 7;
        case "song2":
            return 7;
    }
}

getMusicTitle(song)
{
    switch (song)
    {
        case "song1":
            return "Horvud 1 yeet";
        case "song2":
            return "Horvud 2 yeet";
    }
}

playMusic(song)
{
    self endon("disconnect");
    self notify("song_playing");
    self endon("song_playing");

    if (isDefined(self.songhud))
    {
        self.songhud destroy();
    }
    self.songhud = newClientHudElem(self);
    self.songhud.alignX = "center";
    self.songhud.alignY = "middle";
    self.songhud.horzalign = "center";
    self.songhud.vertalign = "middle";
    self.songhud.alpha = 1;
    self.songhud.x = 0;
    self.songhud.y = 45;
    self.songhud.font = "objective";
    self.songhud.fontscale = 2;
    self.songhud.glowalpha = 1;
    self.songhud.glowcolor = (0.0, 0.0, 0.0);
    self.songhud setPulseFX(40, 5400, 200);

    self stopLocalSound("song1");
    self stopLocalSound("song2");

    if (song == "none")
    {
        self.songhud.label = &"Music stopped";
        self.songplaying = undefined;
        return;
    }
    self.songhud.label = &"Now Playing: ";
    self.songhud setText(getMusicTitle(song));
    self playLocalSound(song);
    self.songplaying = song;
    wait getMusicDuration(song);
    nextSong = "song" + (randomInt(2) + 1);
    while (nextSong == song)
    {
        nextSong = "song" + (randomInt(2) + 1);
    }
    self thread playMusic(nextSong);
}

musicTrigger(song)
{
    for (;;)
    {
        self waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player))
        {
            continue;
        }
        if (isDefined(player.songplaying) && player.songplaying == song)
        {
            continue;
        }
        player thread playMusic(song);
    }
}

setupMusic()
{
    for (i = 1; i <= 2; i++)
    {
        trigger = getEnt("music" + i, "targetname");
        if (isDefined(trigger))
        {
            trigger thread musicTrigger("song" + i);
        }
    }
    trigger = getEnt("musicoff", "targetname");
    if (isDefined(trigger))
    {
        trigger thread musicTrigger("none");
    }
}

