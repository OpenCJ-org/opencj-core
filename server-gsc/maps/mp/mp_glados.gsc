#include maps\mp\_utility;
#include common_scripts\utility;
// map & scripts by Rextrus (steam: "/id/rextrus")
// Rextrus.com
// OpenCJ cleanup of the map messages:
// - the welcome line with the website, 10 seconds after connecting, is removed;
// - finish messages reach only the finishing player and credit Rextrus;
// - roof and shortcut messages reach only the player who landed them;
// - the G-L-A-D-O-S letter secret that opens the Beach is back, without the GUID VIP bypass.
main()
{
    maps\mp\_load::main();

    level._effect["laser_orange"] = loadfx("glados/laser_orange");
    level._effect["laser_blue"] = loadfx("glados/laser_blue");
    level._effect["laser_purple"] = loadfx("glados/laser_purple");
    level._effect["laser_small_purple"] = loadfx("glados/laser_small_purple");
    level._effect["laser_small_orange"] = loadfx("glados/laser_small_orange");
    level._effect["laser_small_orange_big"] = loadfx("glados/laser_small_orange_big");
    level._effect["laser_small_blue"] = loadfx("glados/laser_small_blue");
    level._effect["laser_small_green"] = loadfx("glados/laser_small_green");
    level._effect["red_light"] = loadfx("glados/red_light");
    level._effect["gear_smoke"] = loadfx("glados/gear_smoke");

    level.smiley = false;
    level.lobbySecret = false;

    // Light at the end of easy way
    level.lightsOn = [];
    level.lightsOn[0] = false;
    level.lightsOn[1] = false;
    level.lightsOn[2] = false;
    level.lightsOn[3] = false;
    level.lightsOn[4] = false;

    // stairs movement
    level.stairs = [];
    level.stairs[0] = false; // Advanced way
    level.stairs[1] = false; // Easy way
    level.stairs[2] = false; // Easy way (the second)
    level.stairs[3] = false; // Hard way

    // artifact door variable
    level.art1 = false;
    level.art1_open = false;

    level.isDoorMoving = [];
    level.isDoorMoving[0] = false;
    level.isDoorMoving[1] = false;

    level.secretMovementDone = false;

    game["allies"] = "marines";
    game["axis"] = "opfor";
    game["attackers"] = "allies";
    game["defenders"] = "axis";
    game["allies_soldiertype"] = "desert";
    game["axis_soldiertype"] = "desert";

    setdvar("env_fog", "0");
    setdvar("r_glowbloomintensity0",".1");
    setdvar("r_glowbloomintensity1",".1");
    setdvar("r_glowskybleedintensity0",".1");
    setdvar("compassmaxrange","1900");
    setdvar( "r_specularcolorscale", "1.86" );

    maps\mp\mp_glados_easy::init();
    maps\mp\mp_glados_hard::init();
    maps\mp\mp_glados_bonus::init();
    maps\mp\mp_glados_inter::init();
    maps\mp\mp_glados_advanced::init();
    maps\mp\mp_glados_extra::init();

    // main lobby
    level.portal_inter_lobby = getEnt("portal_inter_lobby", "targetname");
    level.portal_easy_lobby = getEnt("portal_easy_lobby", "targetname");
    level.portal_adv_lobby = getEnt("portal_adv_lobby", "targetname");
    level.portal_hard_lobby = getEnt("portal_hard_lobby", "targetname");

    triggerCustomFX("laser_small_orange", level.portal_adv_lobby.origin, (0,90,0), 0);
    triggerCustomFX("laser_small_purple", level.portal_hard_lobby.origin, level.portal_hard_lobby.angles, 0);
    triggerCustomFX("laser_small_blue", level.portal_inter_lobby.origin, (0,90,0), 0);
    triggerCustomFX("laser_small_green", level.portal_easy_lobby.origin, (0,90,0), 0);

    thread lobbySecretDoor();
    initBeachLetters();

    thread startWay("beach_start", "^3Beach", 4);
    thread finishWay("beach_fin", "^3Beach", 4, "Beach", "", 1, "", "", -1, -1);

    thread onPlayerConnect();
    thread teleporter();
}

onPlayerConnect() {
    level endon("game_ended");

    while(1) {
        level waittill("connected", player);

        player thread initPlayerStuff();
    }
}

initPlayerStuff()
{
    self ensurePlayerState();
}

// Triggers can precede the connection listener; never reset an existing route timer.
ensurePlayerState()
{
    if (isDefined(self.FinishedWay))
    {
        return;
    }
    self.FinishedWay = [];
    self.waytime = [];
    self.top = [];
    self.bot = [];
    routeCount = 7;
    for (i = 0; i < routeCount; i++)
    {
        self.FinishedWay[i] = true;
        self.top[i] = false;
        self.bot[i] = false;
    }
}

finishWay(trigger, way, var, finishName, finishdvar, finishdvarvalue, speedName, speeddvar, speeddvarvalue, achievementTime) {
    level endon("game_ended");

    // check if everything is defined
    parameters = [];
    parameters[0] = way;
    parameters[1] = var;
    parameters[2] = finishName;
    parameters[3] = finishdvar;
    parameters[4] = finishdvarvalue;
    parameters[5] = speedName;
    parameters[6] = speeddvar;
    parameters[7] = speeddvarvalue;
    parameters[8] = achievementTime;
    parameters[9] = trigger;

    for(i = 0; i < parameters.size; i++) {
        if(!isdefined(parameters[i])) {
            //iPrintLn(parameters[i] + " is not defined, could not print timer");
            return;
        }
    }

    trig = getent(trigger, "targetname");

    while(1) {
        trig waittill("trigger", player);
        if (!maps\mp\_opencj_map::isPlayerActor(player))
        {
            continue;
        }
        player ensurePlayerState();
        if(isdefined(player.FinishedWay[var]) && !player.FinishedWay[var]
            && isDefined(player.waytime[var])) {
            number = getTime() - player.waytime[var];
            // OpenCJ announces every finish itself; this is the map's own line.
            player iPrintLnBold("You finished " + way + " ^7way in ^5" + realtime(number) + "^7. Map by ^5Rextrus");
            player.FinishedWay[var] = true;
            player.waytime[var] = undefined;
        }
    }
}

startWay(trigger, way, var) {
    level endon("game_ended");

    if(!isDefined(trigger) || !isDefined(way) || !isdefined(var))
    {
        return;
    }

    trig = getent(trigger, "targetname");

    while(1) {
        trig waittill("trigger", player);
        if (!maps\mp\_opencj_map::isPlayerActor(player))
        {
            continue;
        }
        player ensurePlayerState();
        if(isdefined(player.FinishedWay[var]) && player.FinishedWay[var] == true) {
            player iprintln("You have chosen " + way + "^7 way");
            player iprintln("Have ^5Fun^7");
            player.waytime[var] = getTime();
            player.FinishedWay[var] = false;
        }
    }
}

lobbySecretDoor() {
    trigger = getent("lobbySecTrigger", "targetname");

    while(1) {
        trigger waittill("trigger");
        if(isdefined(level.lobbySecret) && !level.lobbySecret) {
            level.lobbySecret = true;

            thread movementlobbySecretDoor("lobbySec1", 90, 2, 0.4, 0.4);
            wait 0.5;
            thread movementlobbySecretDoor("lobbySec2", 90, 2, 0.4, 0.4);
            wait 0.5;
            thread movementlobbySecretDoor("lobbySec3", 90, 2, 0.4, 0.4);
            wait 11;
            level.lobbySecret = false;
        }
    }
}
movementlobbySecretDoor(pillar, angle, time, acc, accs) {
    brush = getEnt(pillar, "targetname");

    brush rotatePitch(90, 2, 0.4, 0.4);
    brush movez(1, 2);
    wait 10;
    brush rotatePitch(-90, 2, 0.4, 0.4);
    brush movez(-1, 2);
}

// Six floating letters spell GLaDOS. Once every letter has been found, by anyone,
// the floor in the lobby opens and leads to the Beach route for all players until
// the map changes, as in the original map.
initBeachLetters()
{
    level.letter = [];
    letterBrushes = strTok("letter_g letter_l letter_a letter_d letter_o letter_s", " ");
    letterNames = strTok("G L A D O S", " ");
    for (i = 0; i < letterBrushes.size; i++)
    {
        level.letter[i] = false;
        thread floatLetter(letterBrushes[i]);
        trigger = getEnt("letter_" + i, "targetname");
        if (isDefined(trigger))
        {
            trigger thread letterTrigger(i, letterNames[i]);
        }
    }
    thread beachEntrance();
}

floatLetter(brushName)
{
    letter = getEnt(brushName, "targetname");
    if (!isDefined(letter))
    {
        return;
    }
    for (;;)
    {
        letter moveZ(20, 1, 0.3, 0.3);
        letter waittill("movedone");
        letter moveZ(-20, 1, 0.3, 0.3);
        letter waittill("movedone");
    }
}

// The finder is told privately; only the Beach opening changes the map for everyone.
letterTrigger(letterIndex, letterName)
{
    // The original ignored every player for half a second after a press.
    pressCooldownSeconds = 0.5;
    for (;;)
    {
        self waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player)
            || maps\mp\_opencj_map_players::isCoolingDown(player))
        {
            continue;
        }
        maps\mp\_opencj_map_players::startCooldown(player, pressCooldownSeconds);
        if (level.letter[letterIndex])
        {
            player iPrintLnBold("This letter has been ^5found^7 already");
            continue;
        }
        level.letter[letterIndex] = true;
        player iPrintLnBold("You found the letter ^5" + letterName + "^7!");
        if (allLettersFound())
        {
            thread openBeach();
        }
    }
}

allLettersFound()
{
    for (i = 0; i < level.letter.size; i++)
    {
        if (!level.letter[i])
        {
            return false;
        }
    }
    return true;
}

// Each letter flips only once, so only the sixth find can call this.
openBeach()
{
    brush = getEnt("glados_secret_brush", "targetname");
    // The open floor changes the lobby for every player, so everyone is told.
    iPrintLnBold("All ^5Letters^7 have been found");
    iPrintLnBold("The ^5Beach^7 is now opened");
    brush moveZ(-2, 1, 0.5, 0.3);
    wait 1;
    brush moveX(-96, 2, 0.2, 0.3);
    wait 2;
    level.secretMovementDone = true;
}

beachEntrance()
{
    trigger = getEnt("glados_secret_trig", "targetname");
    destination = getEnt("glados_secret", "targetname");
    if (!isDefined(trigger) || !isDefined(destination))
    {
        return;
    }
    // The original ignored every player for a second after each teleport.
    teleportCooldownSeconds = 1;
    for (;;)
    {
        trigger waittill("trigger", player);
        if (!level.secretMovementDone)
        {
            continue;
        }
        if (trigger maps\mp\_opencj_map_players::teleportPlayer(player, teleportCooldownSeconds, false, destination))
        {
            player iPrintLnBold("Welcome to the ^5Beach^7!");
        }
    }
}

addstairs(trigger, stair, steps, time, cooldown, up, down, stair_number) {
    trig = getent(trigger, "targetname");

    for(;;) {
        trig waittill("trigger");

        if(!isdefined(level.stairs[stair_number]) || !level.stairs[stair_number]) {
            level.stairs[stair_number] = true;
            for(i=0; i<steps; i++) {
                step[i] = getent(stair+i,"targetname");
                step[i] movez(i*up, .5 + (.1 * i));
            }
            wait time;
            for(i=0; i<steps; i++) {
                step[i] = getent(stair+i,"targetname");
                step[i] movez(i*down, .5 + (.1 * i));
            }
            wait 7;
            level.stairs[stair_number] = false;
        }
    }
}

triggerCustomFX(fxid, origin, angle, delay) {
    wait 0.05;
    if (delay > 0)
    {
        wait delay;
    }

    up = AnglesToUp(angle);
    forward = AnglesToForward(angle);

    level.fx = SpawnFX(level._effect[fxid], origin, forward, up);
    TriggerFX(level.fx);
}

teleporter() {
    tele = getentarray("teleport", "targetname");
    if(isdefined(tele)) {
        for(i=0;i<tele.size;i++)
        {
            tele[i] thread portMe();
        }
    }
}

portMe()
{
    maps\mp\_opencj_map::transporter(0.1, false);
}

realtime(number) {
    if(number == 999999999) {
        playertime = "???";
        return playertime;
    }

    seconds = int(number/1000);
    hours = int(seconds/3600);
    seconds = seconds%3600;
    minutes = int(seconds/60);
    seconds = seconds%60;

    if(seconds <= 9)
    {
        seconds = "0" + seconds;
    }
    if(minutes <= 9)
    {
        minutes = "0" + minutes;
    }
    if(hours <= 9)
    {
        hours = "0" + hours;
    }

     playertime =  "" + hours + ":" + minutes + ":" + seconds;

    return playertime;
}

topLandPreset(trigger, var) {
    trig = getent(trigger, "targetname");

    while(1) {
        trig waittill("trigger", player);
        if (!maps\mp\_opencj_map::isPlayerActor(player))
        {
            continue;
        }

        player ensurePlayerState();
        if(isdefined(player.bot[var]) && player.bot[var])
        {
            player.bot[var] = false;
        }
    }
}

topLandCheck(trigger, var) {
    trig = getent(trigger, "targetname");

    while(1) {
        trig waittill("trigger", player);
        if (!maps\mp\_opencj_map::isPlayerActor(player))
        {
            continue;
        }

        player ensurePlayerState();
        if(isdefined(player.bot[var]) && !player.bot[var])
        {
            player.bot[var] = true;
        }
    }
}

topLand(trigger, var, way, achievementName, dvar, dvarvalue) {
    trig = getent(trigger, "targetname");

    while(1) {
        trig waittill("trigger", player);
        if (!maps\mp\_opencj_map::isPlayerActor(player))
        {
            continue;
        }

        player ensurePlayerState();
        if(isDefined(player.top[var]) && !player.top[var] && !player.bot[var]) {
            player iPrintLnBold("You landed the " + way + "^7 roof");
            player.top[var] = true;
        }
    }
}

topLandNoAchievement(trigger, var, way) {
    trig = getent(trigger, "targetname");

    while(1) {
        trig waittill("trigger", player);
        if (!maps\mp\_opencj_map::isPlayerActor(player))
        {
            continue;
        }

        player ensurePlayerState();
        if(isDefined(player.top[var]) && !player.top[var]) {
            player iPrintLnBold("You landed the " + way + "^7 roof");
            player.top[var] = true;
        }
    }
}
