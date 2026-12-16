// mp_miner_r4 (Miner R4) by R4d0xZz. OpenCJ cleanup of the original map script:
// - the "Minecraft Mod Menu" for two listed GUIDs (maps\mp\menu\*: player kill, freeze,
//   teleport and weapon options, jukebox, lobby dvars, menu HUDs) is removed;
// - the welcome intro on every spawn (frozen and hidden player, HUD and gun switched off,
//   cutscene weapon, teleport to the spawn, beretta and RPG handed out) is removed;
// - the forced 125 FPS until the minecart and the forced fog and light settings are
//   removed; its decals on and shadows and specular off stay as map choices
//   (ocjDecals, ocjShadows, ocjSpecular) for players whose settings are Map; the
//   map's film colour grading and day and night cycle stay;
// - the pickaxe and sword pickups and their gun offset are removed; the box still opens;
// - the old CJ mod save blocker over the pistons and the game music changes are removed;
// - the rain no longer announces itself to everyone or restarts the map ambience;
// - the finish no longer freezes, blurs and messages every player on the map: only the
//   finishing player sees the mapper's finish text, once per connection, with the credit;
// - the spawn crystals teleport only a player touching them, with a cooldown per player.
main()
{
    ocj\map::ocjDecals(true);
    ocj\map::ocjShadows(false);
    ocj\map::ocjSpecular(false);
    maps\mp\_load::main();

    game["allies"] = "marines";
    game["axis"] = "opfor";
    game["attackers"] = "axis";
    game["defenders"] = "allies";
    game["allies_soldiertype"] = "desert";
    game["axis_soldiertype"] = "desert";

    level.rain01 = loadFx("mp_minecraft_r4/mc_rain");
    level.rain02 = loadFx("mp_minecraft_r4/mc_rain");
    level.rain03 = loadFx("mp_minecraft_r4/mc_rain");
    level.rain04 = loadFx("mp_minecraft_r4/mc_rain");

    ambientPlay("ambient01");

    // setExpFog(<startDist>, <halfwayDist>, <red>, <green>, <blue>, <transition time>)
    setExpFog(600, 700, 0.7, 0.7, 0.7, 1);
    level.fognearplane = 600;
    level.fogexphalfplane = 700;

    thread boxOpen();
    thread pistonInit();
    thread moverRedstone();
    thread onPlayerConnect();
    thread crystalTeleports();
    thread deathTriggers();
    thread setupSounds();
    thread dayNight();
    thread randomRain();
    thread portalEntranceFx();
    thread crystalFx();
    thread minecartToVillage();
    thread crystalSpin("crystal_1");
    thread crystalBob("crystal_1");
    thread crystalSpin("crystal_2");
    thread crystalBob("crystal_2");
    thread sky();
    thread finishMessage();
}

onPlayerConnect()
{
    for (;;)
    {
        level waittill("connected", player);
        player thread onPlayerSpawned();
    }
}

// The map's colour grading. The original set it, with OpenCJ-owned graphics settings,
// every quarter second; once per spawn keeps the look without the constant traffic.
onPlayerSpawned()
{
    self endon("disconnect");

    for (;;)
    {
        self waittill("spawned_player");
        self setClientDvars("r_filmtweakenable", 1,
                            "r_filmusetweaks", 1,
                            "r_filmtweakcontrast", 1.2,
                            "r_filmtweakbrightness", 0,
                            "r_filmtweakinvert", 0,
                            "r_filmtweakdesaturation", 0);
    }
}

// The village finish. Each player sees the mapper's finish text once per connection;
// OpenCJ already announces finishes to everyone.
finishMessage()
{
    trigger = getEnt("vill_finish", "targetname");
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
        if (isDefined(player.minerFinished))
        {
            continue;
        }
        player.minerFinished = true;
        player thread showFinishText();
    }
}

showFinishText()
{
    self endon("disconnect");

    self iPrintLnBold("^7Congratulations, you finished ^2mp_miner_r4^7! Map by ^2R4d0xZz");
    wait 3;
    self iPrintLnBold(" Thanks for playing ");
    wait 1;
    self iPrintLnBold(" Sorry for taking so long and not include the features I wanted, " +
                      "but life and work stay in the first place. ");
    wait 4;
    self iPrintLnBold(" Maybe I finish the map later on, but just not right now =) ");
    wait 4;
    self iPrintLnBold(" But I hope you enjoyed it non the less ! ");
}

// The two crystals in the spawn room lead to the same start. The original waited
// 4.9 seconds after each teleport for everyone and kept the player's view.
crystalTeleports()
{
    destination = spawnStruct();
    destination.origin = (-36, 144, 37);
    cooldownSeconds = 4.9;
    names = strTok("crystal_tp_1 crystal_tp_2", " ");
    for (i = 0; i < names.size; i++)
    {
        trigger = getEnt(names[i], "targetname");
        if (isDefined(trigger))
        {
            trigger thread ocj\map::ocjTeleporter(destination, ocj\map::ocjTeleportOptions(cooldownSeconds, true, undefined));
        }
    }
}

// The lava kills whoever falls in, as in the original.
deathTriggers()
{
    triggers = getEntArray("death_trig", "targetname");
    for (i = 0; i < triggers.size; i++)
    {
        triggers[i] thread deathTrigger();
    }
}

deathTrigger()
{
    for (;;)
    {
        self waittill("trigger", player);
        if (!ocj\map::ocjCanActivate(player))
        {
            continue;
        }
        player playLocalSound("fzzz");
        player suicide();
    }
}

// The chest opens for ten seconds. It used to offer a pickaxe while open.
boxOpen()
{
    box = getEnt("box", "targetname");
    boxSound = getEnt("sound_box", "target");
    trigger = getEnt("box_trigger", "targetname");
    if (!isDefined(box) || !isDefined(boxSound) || !isDefined(trigger))
    {
        return;
    }
    openSeconds = 10;
    for (;;)
    {
        trigger setHintString("Press ^3&&1 ^7to open the box");
        trigger waittill("trigger");
        trigger setHintString("");

        box rotateVelocity((-85, 0, 0), 1, 0.5, 0.5);
        boxSound playSound("box_open");
        wait 1;
        wait openSeconds;

        box rotateVelocity((85, 0, 0), 1, 0.5, 0.5);
        boxSound playSound("box_close");
        wait 2;
    }
}

moverRedstone()
{
    mover01 = getEnt("mover_red_01", "targetname");
    mover02 = getEnt("mover_red_02", "targetname");
    mover03 = getEnt("mover_red_03", "targetname");
    for (;;)
    {
        mover01 moveX(-36, 0.4, 0.02, 0.02);
        mover01 playSound("piston_up");
        mover01 waittill("movedone");
        wait 0.1;

        mover02 moveX(-36, 0.4, 0.02, 0.02);
        mover02 playSound("piston_up");
        mover02 waittill("movedone");
        wait 0.1;

        mover03 moveX(-36, 0.4, 0.02, 0.02);
        mover03 playSound("piston_up");
        mover03 waittill("movedone");
        wait 1;

        mover01 moveX(36, 0.4, 0.02, 0.02);
        mover01 playSound("piston_down");
        mover01 waittill("movedone");
        wait 0.1;

        mover02 moveX(36, 0.4, 0.02, 0.02);
        mover02 playSound("piston_down");
        mover02 waittill("movedone");
        wait 0.1;

        mover03 moveX(36, 0.4, 0.02, 0.02);
        mover03 playSound("piston_down");
        mover03 waittill("movedone");
        wait 0.5;
    }
}

// Shooting or knifing the button sends the shared minecart on its round trip.
minecartToVillage()
{
    minecartModel = getEnt("minecart_model", "targetname");
    minecart = getEnt("minecart_clip", "targetname");
    enterTrigger = getEnt("dmg_start", "targetname");
    door = getEnt("door_up", "targetname");

    minecartModel linkTo(minecart);

    for (;;)
    {
        enterTrigger waittill("trigger");
        wait 0.5;
        enterTrigger playSound("button_in");
        wait 0.5;

        minecart moveTo((4192, 684, 678), 4.5, 1, 0);
        door moveZ(60, 1, 0.1, 0.1);
        wait 0.5;
        enterTrigger playSound("button_out");
        wait 0.9;
        door moveZ(-60, 1, 0.1, 0.1);
        minecart waittill("movedone");

        minecart rotateTo((0, 90, 0), 0.4, 0, 0);
        minecart moveTo((2392, 684, 678), 5, 0, 0);
        minecart waittill("movedone");

        minecart rotateTo((0, 0, 0), 0.4, 0, 0);
        minecart moveTo((2390, 1200, 678), 3, 0, 0);
        minecart waittill("movedone");

        minecart rotateTo((0, -90, 0), 0.4, 0, 0);
        minecart moveTo((3118, 1200, 678), 3.5, 0, 0);
        minecart waittill("movedone");

        minecart rotateTo((0, 0, 0), 0.4, 0, 0);
        minecart moveTo((3118, 1337, 678), 1, 0, 0);
        minecart waittill("movedone");

        minecart rotateTo((0, -90, 0), 0.4, 0, 0);
        minecart moveTo((3417, 1337, 678), 1.5, 0, 0);
        minecart waittill("movedone");

        minecart rotateTo((0, -180, 0), 0.4, 0, 0);
        minecart moveTo((3417, 1200, 678), 1, 0, 0);
        minecart waittill("movedone");

        minecart rotateTo((0, -270, 0), 0.4, 0, 0);
        minecart moveTo((3267, 1200, 678), 1.5, 0, 0.5);
        minecart waittill("movedone");
        wait 2;

        // The way back.
        minecart moveTo((2390, 1200, 678), 3.5, 0, 0);
        minecart waittill("movedone");

        minecart rotateTo((0, -180, 0), 0.4, 0, 0);
        minecart moveTo((2390, 684, 678), 2, 1, 0);
        minecart waittill("movedone");

        minecart rotateTo((0, -90, 0), 0.4, 0, 0);
        minecart moveTo((4192, 684, 678), 6, 0.01, 0.5);
        minecart waittill("movedone");

        minecart rotateTo((0, -180, 0), 0.4, 0, 0);
        minecart moveTo((4192, -184, 678), 5, 1, 0);
        wait 0.5;
        door moveZ(60, 1, 0.1, 0.1);
        wait 4;
        door moveZ(-60, 1, 0.1, 0.1);
        minecart waittill("movedone");

        minecart rotateTo((0, 0, 0), 0.01, 0, 0);
        wait 0.1;
    }
}

pistonInit()
{
    thread redstoneTorches("redstonetorch_on_01", "redstonetorch_off_01");
    thread redstoneTorches("redstonetorch_off_02", "redstonetorch_on_02");

    thread piston("piston01", 0.3, 0.3);
    thread piston("piston02", 0.4, 0.5);
    wait 1;
    thread piston("piston03", 0.5, 0.4);
    thread piston("piston04", 0.3, 0.4);
    wait 0.5;
    thread piston("piston05", 0.3, 0.3);
    wait 1;
    thread piston("piston06", 0.3, 0.3);
    thread piston("piston07", 0.3, 0.3);
}

// Two torch models blink in turn; the first one starts hidden.
redstoneTorches(firstHiddenName, firstShownName)
{
    firstHidden = getEnt(firstHiddenName, "targetname");
    firstShown = getEnt(firstShownName, "targetname");
    blinkSeconds = 0.55;
    for (;;)
    {
        firstHidden hide();
        firstShown show();
        wait blinkSeconds;
        firstShown hide();
        firstHidden show();
        wait blinkSeconds;
    }
}

piston(targetName, upSeconds, downSeconds)
{
    pistonBlock = getEnt(targetName, "targetname");
    for (;;)
    {
        pistonBlock moveZ(27, upSeconds, 0.01, 0.01);
        pistonBlock playSound("piston_up");
        pistonBlock waittill("movedone");

        pistonBlock moveZ(-27, downSeconds, 0.01, 0.01);
        pistonBlock playSound("piston_down");
        pistonBlock waittill("movedone");
    }
}

setupSounds()
{
    ent = maps\mp\_createfx::createLoopSound();
    ent.v["origin"] = (2126, -2088, 298);
    ent.v["angles"] = (0, 0, 0);
    ent.v["soundalias"] = "lava";

    ent = maps\mp\_createfx::createLoopSound();
    ent.v["origin"] = (-2028, 1400, 288);
    ent.v["angles"] = (0, 0, 0);
    ent.v["soundalias"] = "portal";

    ent = maps\mp\_createfx::createLoopSound();
    ent.v["origin"] = (-288, -282, -45);
    ent.v["angles"] = (0, 0, 0);
    ent.v["soundalias"] = "water";
}

// Needed for the distance fog, or it would look ugly.
sky()
{
    skyBrush = getEnt("sky", "targetname");
    skyBrush moveX(-7850, 0.0001);
}

// Rain falls now and then for everyone. OpenCJ stops map ambience after start-up, so
// the rain no longer swaps the ambience track, and it no longer announces itself.
randomRain()
{
    origin1 = getEnt("rain01", "targetname").origin;
    origin2 = getEnt("rain02", "targetname").origin;
    origin3 = getEnt("rain03", "targetname").origin;
    origin4 = getEnt("rain04", "targetname").origin;
    for (;;)
    {
        wait randomIntRange(180, 600);

        fxA = spawnFx(level.rain01, origin1);
        triggerFx(fxA);
        fxB = spawnFx(level.rain02, origin2);
        triggerFx(fxB);
        fxC = spawnFx(level.rain03, origin3);
        triggerFx(fxC);
        fxD = spawnFx(level.rain04, origin4);
        triggerFx(fxD);

        wait randomIntRange(30, 110);

        fxA delete();
        fxB delete();
        fxC delete();
        fxD delete();
    }
}

portalEntranceFx()
{
    names = strTok("portal_fx_1 portal_fx_2 portal_fx_3", " ");
    for (i = 0; i < names.size; i++)
    {
        origin = getEnt(names[i], "targetname").origin;
        effectName = "portal" + (i + 1);
        level._effect[effectName] = loadFx("mp_minecraft_r4/portal_entrance");
        maps\mp\_fx::loopfx(effectName, origin, 3, origin + (0, 0, 90));
    }
}

crystalFx()
{
    names = strTok("crystal_fx_1 crystal_fx_2", " ");
    for (i = 0; i < names.size; i++)
    {
        origin = getEnt(names[i], "targetname").origin;
        effectName = "crystal" + (i + 1);
        level._effect[effectName] = loadFx("mp_minecraft_r4/ender_crystal");
        maps\mp\_fx::loopfx(effectName, origin, 1, origin + (0, 0, 90));
    }
}

crystalSpin(targetName)
{
    crystal = getEnt(targetName, "targetname");
    for (;;)
    {
        crystal rotateVelocity((20, 140, 40), 12);
        wait 11.9;
    }
}

crystalBob(targetName)
{
    crystal = getEnt(targetName, "targetname");
    for (;;)
    {
        crystal moveZ(20, 1, 0.3, 0.3);
        crystal waittill("movedone");
        crystal moveZ(-20, 1, 0.3, 0.3);
        wait 1.05;
    }
}

// Day and night cycle by neko: the film tint of every player follows a 24-hour clock that
// advances one minute every half second. It only ran where the game listed its players in
// level.players. A player is sent the tint only when it changes, not twice a second.
dayNight()
{
    // Morning, day, evening and night.
    lightTint[0] = (1.5, 1.4, 1.4);
    lightTint[1] = (1.05, 1.04, 1.02);
    lightTint[2] = (1.05, 1.06, 1);
    lightTint[3] = (0.8, 0.9, 1.2);
    darkTint[0] = (0.6, 0.75, 0.9);
    darkTint[1] = (1.05, 1.06, 1.2);
    darkTint[2] = (1.3, 0.8, 0.2);
    darkTint[3] = (0.2, 0.25, 0.5);
    sunLight[0] = 1.2;
    sunLight[1] = 1.6;
    sunLight[2] = 1.2;
    sunLight[3] = 0.3;

    minutesPerDay = 1440;
    sunriseMinute = 6 * 60 + 30;
    sundownMinute = 20 * 60;
    transitionMinutes = 10;
    // The higher the exponent, the more sudden the change between day and night.
    fadeExponent = 10;
    secondsPerMinute = 0.5;

    phaseStart[0] = sunriseMinute;
    phaseStart[1] = sunriseMinute + transitionMinutes;
    phaseStart[2] = sundownMinute;
    phaseStart[3] = sundownMinute + transitionMinutes;
    phaseLength = [];
    for (phase = 0; phase < 4; phase++)
    {
        nextPhase = (phase + 1) % 4;
        phaseLength[phase] = wrapMinute(phaseStart[nextPhase] - phaseStart[phase], minutesPerDay);
    }

    minuteOfDay = 12 * 60;
    for (;;)
    {
        weight = [];
        weight[1] = phaseWeight(minuteOfDay, fadeExponent, phaseLength[1], phaseStart[1], minutesPerDay);
        weight[3] = phaseWeight(minuteOfDay, fadeExponent, phaseLength[3], phaseStart[3], minutesPerDay);
        // Morning and evening share the rest; whichever is nearer gets it.
        middleOfSunrise = phaseStart[0] + transitionMinutes / 2;
        middleOfSundown = phaseStart[3] + transitionMinutes / 2;
        nearerSundown = minuteDistance(minuteOfDay, middleOfSunrise, minutesPerDay) >
                        minuteDistance(minuteOfDay, middleOfSundown, minutesPerDay);
        weight[nearerSundown * 2] = 1 - weight[1] - weight[3];
        weight[!nearerSundown * 2] = 0;

        sendDayTint(lightTint, darkTint, sunLight, weight);

        wait secondsPerMinute;
        minuteOfDay++;
        if (minuteOfDay >= minutesPerDay)
        {
            minuteOfDay = 0;
        }
    }
}

// How much of a phase shows at this minute: 1 in its middle, fading towards its ends.
phaseWeight(minuteOfDay, fadeExponent, length, start, minutesPerDay)
{
    if (minuteOfDay < length + start - minutesPerDay)
    {
        minuteOfDay += minutesPerDay;
    }
    halfLength = length / 2;
    middle = start + halfLength;
    offset = minuteOfDay / halfLength - middle / halfLength;
    power = offset;
    for (i = 1; i < fadeExponent; i++)
    {
        power *= offset;
    }
    weight = 1 - power;
    weight = int(weight * (weight > 0) * 100) / 100;
    return weight;
}

minuteDistance(firstMinute, secondMinute, minutesPerDay)
{
    distanceMinutes = wrapMinute(firstMinute - secondMinute, minutesPerDay);
    if (distanceMinutes > 770)
    {
        distanceMinutes = minutesPerDay - distanceMinutes;
    }
    return abs(distanceMinutes);
}

wrapMinute(minute, minutesPerDay)
{
    while (minute >= minutesPerDay)
    {
        minute -= minutesPerDay;
    }
    while (minute < 0)
    {
        minute += minutesPerDay;
    }
    return minute;
}

sendDayTint(lightTint, darkTint, sunLight, weight)
{
    fullLightTint = "";
    fullDarkTint = "";
    fullSunLight = 0;
    for (axis = 0; axis < 3; axis++)
    {
        lightComponent = 0;
        darkComponent = 0;
        for (phase = 0; phase < 4; phase++)
        {
            lightComponent += lightTint[phase][axis] * weight[phase];
            darkComponent += darkTint[phase][axis] * weight[phase];
        }
        fullLightTint += lightComponent + " ";
        fullDarkTint += darkComponent + " ";
    }
    for (phase = 0; phase < 4; phase++)
    {
        fullSunLight += sunLight[phase] * weight[phase];
    }

    if (!isDefined(level.players))
    {
        return;
    }
    tint = fullLightTint + "|" + fullDarkTint + "|" + fullSunLight;
    for (i = 0; i < level.players.size; i++)
    {
        player = level.players[i];
        if (!isDefined(player) || (isDefined(player.minerDayTint) && player.minerDayTint == tint))
        {
            continue;
        }
        player.minerDayTint = tint;
        player setClientDvars("r_filmtweaklighttint", fullLightTint,
                              "r_filmtweakdarktint", fullDarkTint,
                              "r_lighttweaksunlight", fullSunLight);
    }
}
