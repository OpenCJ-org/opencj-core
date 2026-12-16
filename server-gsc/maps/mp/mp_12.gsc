// mp_12. OpenCJ cleanup of the original map script:
// - a found fumo is told only to the player who found it, and only players can find one;
// - the teleports use OpenCJ's checked placement, which clears carried speed.
// - the anti-halfbeat zones (trig_hb) are removed: OpenCJ detects halfbeat itself.
// The TV room videos that the fumos unlock for everyone are the mapper's and stay unchanged.
main()
{
    initGlobals();
    setupTransporter();
    setupCollectibles();
    setupCinema();
}

initGlobals()
{
    level.isPlaying = 0;
    level.cirnoFumoFound = 0;
    level.okuuFumoFound = 0;
    level.yuyuFumoFound = 0;
    level.reimuFumoFound = 0;
}

// The original teleported at once, without a cooldown.
setupTransporter()
{
    cooldownSeconds = 0;
    ocj\map::ocjTeleporters("enter", ocj\map::ocjTeleportOptions(cooldownSeconds, false, undefined));
}

setupCollectibles()
{
    thread cirno_fumo_collectible();
    thread okuu_fumo_collectible();
    thread yuyu_fumo_collectible();
    thread reimu_fumo_collectible();
}

setupCinema()
{
    thread playCirnoVideo();
    thread playOkuuVideo();
}

cirno_fumo_collectible()
{
    findFumo("cirno_fumo_trigger", "^5Cirno");
    level.cirnoFumoFound = 1;
}

okuu_fumo_collectible()
{
    findFumo("okuu_fumo_trigger", "^2Okuu");
    level.okuuFumoFound = 1;
}

yuyu_fumo_collectible()
{
    findFumo("yuyu_fumo_trigger", "^6Yuyu");
    level.yuyuFumoFound = 1;
}

reimu_fumo_collectible()
{
    findFumo("reimu_fumo_trigger", "^1Reimu");
    level.reimuFumoFound = 1;
}

// Each fumo is found once per map, by the first player who uses it; that player hears
// the fumo sound and is told.
findFumo(triggerName, fumoName)
{
    trigger = getEnt(triggerName, "targetname");
    for (;;)
    {
        trigger waittill("trigger", player);
        if (ocj\map::ocjCanActivate(player))
        {
            break;
        }
    }
    player playLocalSound("fumo");
    player iPrintLn("^6" + player.name + "^7 has found the " + fumoName + "^7 fumo!");
}


playOkuuVideo()
{

    FRAME_COUNT = 1071;
    FPS = 10;
    INSTANT = 0.00000001;

    IMAGE_COUNT = 31;
    FRAME_SIZE_X = 1200;
    FRAME_SIZE_Y = 400;
    FRAME_COUNT_X = 7;
    FRAME_COUNT_Y = 5;

    for (i = 0; i < FRAME_COUNT; i++) {
        frameTimes[i] = 1/FPS;
    }

    frameTimes[0]=0.8999999999999999;frameTimes[82]=0.2;frameTimes[85]=0.30000000000000004;frameTimes[91]=0.2;frameTimes[93]=0.2;frameTimes[100]=0.2;frameTimes[101]=0.6;frameTimes[105]=0.2;frameTimes[114]=0.2;frameTimes[131]=0.2;frameTimes[139]=0.2;frameTimes[150]=0.2;frameTimes[151]=0.2;frameTimes[167]=0.2;frameTimes[168]=0.2;frameTimes[171]=0.2;frameTimes[213]=0.2;frameTimes[224]=0.2;frameTimes[236]=0.30000000000000004;frameTimes[237]=0.2;frameTimes[240]=0.9999999999999999;frameTimes[258]=0.2;frameTimes[268]=0.2;frameTimes[305]=0.2;frameTimes[308]=0.2;frameTimes[311]=0.6;frameTimes[328]=0.2;frameTimes[331]=0.2;frameTimes[338]=0.2;frameTimes[340]=0.30000000000000004;frameTimes[342]=0.2;frameTimes[343]=0.30000000000000004;frameTimes[360]=0.2;frameTimes[363]=0.2;frameTimes[365]=0.2;frameTimes[366]=0.2;frameTimes[367]=0.2;frameTimes[369]=0.2;frameTimes[371]=0.30000000000000004;frameTimes[373]=0.4;frameTimes[387]=0.2;frameTimes[393]=0.2;frameTimes[394]=0.2;frameTimes[405]=0.2;frameTimes[410]=0.2;frameTimes[411]=0.2;frameTimes[412]=0.30000000000000004;frameTimes[414]=0.2;frameTimes[426]=0.2;frameTimes[427]=0.5;frameTimes[428]=0.2;frameTimes[433]=0.30000000000000004;frameTimes[435]=0.30000000000000004;frameTimes[436]=0.2;frameTimes[437]=0.5;frameTimes[452]=0.2;frameTimes[454]=0.2;frameTimes[456]=0.30000000000000004;frameTimes[457]=0.2;frameTimes[458]=0.2;frameTimes[459]=0.2;frameTimes[474]=0.2;frameTimes[479]=0.30000000000000004;frameTimes[482]=0.30000000000000004;frameTimes[484]=0.2;frameTimes[485]=0.2;frameTimes[486]=0.2;frameTimes[488]=0.2;frameTimes[500]=1.2;frameTimes[503]=0.4;frameTimes[504]=0.2;frameTimes[505]=0.2;frameTimes[506]=0.7999999999999999;frameTimes[514]=0.30000000000000004;frameTimes[546]=0.2;frameTimes[550]=0.2;frameTimes[557]=0.2;frameTimes[558]=0.2;frameTimes[566]=0.2;frameTimes[569]=0.2;frameTimes[574]=0.2;frameTimes[575]=0.2;frameTimes[578]=0.6;frameTimes[586]=0.30000000000000004;frameTimes[590]=0.5;frameTimes[597]=0.30000000000000004;frameTimes[601]=0.2;frameTimes[603]=0.2;frameTimes[605]=0.2;frameTimes[607]=0.2;frameTimes[609]=0.2;frameTimes[611]=0.2;frameTimes[612]=0.2;frameTimes[628]=0.2;frameTimes[632]=0.8999999999999999;frameTimes[633]=0.6;frameTimes[650]=0.2;frameTimes[658]=0.2;frameTimes[664]=0.2;frameTimes[689]=0.2;frameTimes[691]=0.30000000000000004;frameTimes[692]=0.2;frameTimes[695]=0.30000000000000004;frameTimes[697]=0.2;frameTimes[699]=0.2;frameTimes[705]=0.2;frameTimes[707]=0.2;frameTimes[722]=0.2;frameTimes[724]=0.2;frameTimes[727]=0.2;frameTimes[728]=0.30000000000000004;frameTimes[742]=0.2;frameTimes[745]=0.30000000000000004;frameTimes[759]=0.2;frameTimes[760]=0.30000000000000004;frameTimes[764]=0.4;frameTimes[777]=0.2;frameTimes[781]=0.2;frameTimes[783]=0.2;frameTimes[785]=0.7;frameTimes[786]=0.5;frameTimes[787]=0.4;frameTimes[791]=0.2;frameTimes[795]=0.2;frameTimes[803]=0.2;frameTimes[816]=0.2;frameTimes[819]=0.2;frameTimes[821]=0.2;frameTimes[825]=0.2;frameTimes[827]=0.2;frameTimes[828]=0.2;frameTimes[831]=0.2;frameTimes[835]=0.2;frameTimes[878]=0.2;frameTimes[883]=0.2;frameTimes[922]=0.2;frameTimes[926]=0.2;frameTimes[954]=0.30000000000000004;frameTimes[956]=0.2;frameTimes[970]=0.2;frameTimes[972]=0.30000000000000004;frameTimes[980]=0.30000000000000004;frameTimes[982]=0.2;frameTimes[1015]=0.2;frameTimes[1018]=0.4;frameTimes[1019]=0.4;frameTimes[1070]=4.6;

    for(f = 1; f <= IMAGE_COUNT; f++) {
        getent("frameokuuvid" + f, "targetname") hide();
    }

    for(;;) {
        getEnt("okuu_video_trigger", "targetname") waittill("trigger", player);
        if(level.okuuFumoFound == 1 && level.reimuFumoFound == 1 && level.isPlaying == 0) {
            level.isPlaying = 1;
            getEnt("tvroom_sound", "targetname") playLoopSound("okuuvid");
            break;
        }
    }

    for(f = 1; f <= IMAGE_COUNT; f++) {
        frameSequence = getent("frameokuuvid" + f, "targetname");
        frameSequence show();

        origStart = frameSequence getOrigin();

        for(j=0; j < FRAME_COUNT_X; j++){
            for(i=0; i < FRAME_COUNT_Y; i++) {
                frameIndex = (f-1) * FRAME_COUNT_X*FRAME_COUNT_Y + j*FRAME_COUNT_Y + i;

                if (frameIndex+1 >= FRAME_COUNT)
                    break;

                o = frameSequence getOrigin();

                frameSequence moveTo((origStart[0] - i * FRAME_SIZE_X, o[1], origStart[2] + j * FRAME_SIZE_Y), INSTANT);
                wait frameTimes[frameIndex];
            }
        }

        frameSequence hide();
        frameSequence moveTo(origStart, INSTANT);

    }
    getEnt("tvroom_sound", "targetname") stopLoopSound();
    level.isPlaying = 0;
}

playCirnoVideo()
{
    FRAME_COUNT = 440;
    FPS = 10;
    INSTANT = 0.00000001;

    IMAGE_COUNT = 13;
    FRAME_SIZE_X = 1200;
    FRAME_SIZE_Y = 400;
    FRAME_COUNT_X = 7;
    FRAME_COUNT_Y = 5;

    frameTimes = [];

    for (i = 0; i < FRAME_COUNT; i++) {
        frameTimes[i] = 1/FPS;
    }


    for(f = 1; f <= IMAGE_COUNT; f++) {
        getent("framecirno" + f, "targetname") hide();
    }

    for(;;) {
        getEnt("cirno_video_trigger", "targetname") waittill("trigger", player);
        if(level.cirnoFumoFound == 1 && level.yuyuFumoFound == 1 && level.isPlaying == 0) {
            level.isPlaying = 1;
            getEnt("tvroom_sound", "targetname") playLoopSound("cirno");
            break;
        }
    }

    for(f = 1; f <= IMAGE_COUNT; f++) {
        frameSequence = getent("framecirno" + f, "targetname");
        frameSequence show();

        origStart = frameSequence getOrigin();

        for(j=0; j < FRAME_COUNT_X; j++){
            for(i=0; i < FRAME_COUNT_Y; i++) {
                frameIndex = (f-1) * FRAME_COUNT_X*FRAME_COUNT_Y + j*FRAME_COUNT_Y + i;

                if (frameIndex+1 >= FRAME_COUNT)
                    break;

                o = frameSequence getOrigin();

                frameSequence moveTo((origStart[0] - i * FRAME_SIZE_X, o[1], origStart[2] + j * FRAME_SIZE_Y), INSTANT);
                wait frameTimes[frameIndex];
            }
        }

        frameSequence hide();
        frameSequence moveTo(origStart, INSTANT);

    }
    getEnt("tvroom_sound", "targetname") stopLoopSound();
    level.isPlaying = 0;
}
