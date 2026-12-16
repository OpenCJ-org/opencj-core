// Sonic - scripted and mapped by _DanTheMan_. OpenCJ cleanup of the original map script:
// - com_maxfps 125, forced every frame, is removed; the forced decals stay on through
//   ocjDecals, for players whose decal setting is Map;
// - the springs and speed pads use OpenCJ's knockback emulation instead of changing
//   g_knockback for everyone and raising the player's health; a pad touched far from
//   its origin still gives no boost but no longer freezes the player's controls, and
//   the switch-off of old admin mods around a boost is removed;
// - the map's own run timer, its placement ranking, the finish broadcast and the
//   end-of-game ranking screen and game text changes are removed: OpenCJ times runs;
// - the "Super Sonic" reward after a finish with all seven emeralds is removed: it took
//   the player's weapons, gave a super sonic weapon and an RPG and boosted every jump;
// - the Xfire contacts are dropped from the end credits; the credits stay;
// - falling into the void band below the course still returns the player to the last
//   ground they stood on, with OpenCJ's placement and without freezing them, and a
//   position load forgets that ground;
// - the "white" screen flash material is precached, so the emerald flash and the
//   fade into the end credits work (the original's connect handler failed without it).
#include common_scripts\utility;

main()
{
    ocj\map::ocjDecals(true);
    // The emerald flash and the fade to the end credits. The original never precached
    // it, so its connect handler failed on OpenCJ and no player saw either.
    preCacheShader("white");
    preCacheShader("mtl_sonic_cjlogo");
    emeraldColours = strTok("blue,green,pink,purple,red,silver,yellow", ",");
    for (i = 0; i < emeraldColours.size; i++)
    {
        preCacheShader("mtl_sonic_emerald_" + emeraldColours[i]);
        preCacheShader("mtl_sonic_emerald_" + emeraldColours[i] + "_dark");
    }
    preCacheShader("mtl_sonic_youpwn");
    preCacheShader("mtl_sonic_yousuck");
    level._emeraldSparkle = loadFX("sonic/emerald_sparkle");
    level._signSparkle = loadFX("sonic/sign_sparkle");

    maps\mp\_load::main();

    maps\mp\_compass::setupMiniMap("compass_map_mp_sonic");
    setDvar("compassmaxrange", "8000");

    game["allies"] = "marines";
    game["axis"] = "opfor";
    game["attackers"] = "axis";
    game["defenders"] = "allies";
    game["allies_soldiertype"] = "desert";
    game["axis_soldiertype"] = "desert";

    level.sonicCredits = getCredits();

    thread onConnectedPlayer();
    thread music_change();

    getEnt("theEnd", "targetname") thread sign_spin();

    speedPads = getEntArray("speed", "targetname");
    for (i = 0; i < speedPads.size; i++)
    {
        thread speed(speedPads[i]);
    }
    emeralds = getEntArray("emerald", "targetname");
    for (i = 0; i < emeralds.size; i++)
    {
        thread emerald(emeralds[i]);
    }

    thread bonus_content(getEntArray("bonus_content", "targetname"), getEntArray("standard_content", "targetname"));
}

// The map's per-player state, normally set up when the player connects.
initPlayer(player)
{
    if (isDefined(player.sonicInitialized))
    {
        return;
    }
    player.sonicInitialized = true;
    player.hasAllEmeralds = false;
    player.hasEmerald = [];

    player.fullscreenShader = newClientHudElem(player);
    player.fullscreenShader.alignX = "center";
    player.fullscreenShader.alignY = "middle";
    player.fullscreenShader.horzAlign = "fullscreen";
    player.fullscreenShader.vertAlign = "fullscreen";
    player.fullscreenShader.x = 320;
    player.fullscreenShader.y = 240;
    player.fullscreenShader.alpha = 0;
    player.fullscreenShader.sort = 1;
    player.fullscreenShader.color = (0, 0, 0);
    player.fullscreenShader.hideWhenInMenu = false;
    player.fullscreenShader setShader("white", 640, 480);

    player.muted = true;
    player.startedMusic = false;
    player.song_choice = 0;
    player.play_intro = false;
}

// A spring or speed pad pushes each player once per touch.
speed(trigger)
{
    for (;;)
    {
        trigger waittill("trigger", player);
        if (!ocj\map::ocjCanActivate(player))
        {
            continue;
        }
        if (isDefined(player.speed))
        {
            continue;
        }
        player thread pushPlayer(trigger);
    }
}

pushPlayer(trigger)
{
    self endon("disconnect");

    self.speed = true;

    // As in the original, a touch far from the pad's origin gives no boost. The original
    // also froze the player's controls there for 0.1 seconds against load glitches; OpenCJ
    // owns position loads, and the delayed unfreeze could release a newer lock.
    maxBoostDistance = 400;
    if (distance(trigger.origin, self.origin) <= maxBoostDistance)
    {
        target = getEnt(trigger.target, "targetname");
        settings = strTok(trigger.script_noteworthy, ",");
        padSpeed = int(settings[0]);
        // The original damage and g_knockback were both (speed * 9) - 3000.
        knockback = (padSpeed * 9) - 3000;
        self ocj\map::ocjDamageKnockback(knockback, (trigger.origin - target.origin), knockback);
        trigger playSound(settings[1]);
    }

    while (self isTouching(trigger))
    {
        wait 0.05;
    }

    self.speed = undefined;
}

emerald(emeraldModel)
{
    wait 2;
    if (getDvarInt("sv_cheats"))
    {
        emeraldModel delete();
        return;
    }

    thread emerald_rotate(emeraldModel);
    thread emerald_float(emeraldModel);

    tok = strTok(emeraldModel.script_noteworthy, ",");
    color = (int(tok[0]) / 255, int(tok[1]) / 255, int(tok[2]) / 255);

    trigger = spawn("trigger_radius", emeraldModel.origin, 0, 32, 32);

    playLoopedFX(level._emeraldSparkle, 40, emeraldModel.origin);

    for (;;)
    {
        trigger waittill("trigger", player);
        if (!ocj\map::ocjCanActivate(player))
        {
            continue;
        }
        initPlayer(player);
        if (isDefined(player.hasEmerald[tok[3]]) || isDefined(player.noFlash))
        {
            continue;
        }
        player.hasEmerald[tok[3]] = true;
        player.fullscreenShader.color = color;
        player.fullscreenShader.alpha = 1;
        player.fullscreenShader fadeOverTime(1);
        player.fullscreenShader.alpha = 0;

        allEmeraldsCount = 7;
        if (player.hasEmerald.size == allEmeraldsCount)
        {
            player.hasAllEmeralds = true;
        }
    }
}

emerald_rotate(emerald)
{
	for(;;)
	{
		emerald rotateYaw(360, 5);
		wait 4.9;
	}
}

emerald_float(emerald)
{
	start_org = emerald.origin;
	max_org = emerald.origin + (0, 0, 32);

	for(;;)
	{
		emerald moveTo(max_org, 1.5, 0.7, 0.7);
		wait 1.4;
		emerald moveTo(start_org, 1.5, 0.7, 0.7);
		wait 1.4;
	}
}

// The end sign is one shared model, so it spins for one player at a time. It answers
// a first finish, and a later one once the player has all seven emeralds.
sign_spin()
{
    trigger = getEnt(self.target, "targetname");

    for (;;)
    {
        trigger waittill("trigger", player);
        if (!ocj\map::ocjCanActivate(player))
        {
            continue;
        }
        initPlayer(player);
        firstFinish = !isDefined(player.finished);
        retryWithAllEmeralds = !firstFinish && player.tryAgain && player.hasAllEmeralds;
        if (!firstFinish && !retryWithAllEmeralds)
        {
            continue;
        }

        playFX(level._signSparkle, self.origin);
        self playSound("sonic_sign_spin");

        // Spin away from the side the player hit.
        signIsFurtherX = self.origin[0] > player.origin[0];
        signIsFurtherY = self.origin[1] > player.origin[1];
        spinDirection = 1;
        if (signIsFurtherX == signIsFurtherY)
        {
            spinDirection = -1;
        }
        spinSeconds = 1.75;
        turnSeconds = 0.25;
        for (spun = 0; spun < spinSeconds; spun += turnSeconds)
        {
            self.angles = (0, 0, 0);
            self rotateYaw(360 * spinDirection, turnSeconds);
            wait turnSeconds;
        }

        if (isDefined(player))
        {
            player thread theEnd();
        }
    }
}

// The end credits and the emeralds the player found, shown only to that player.
theEnd()
{
    self endon("disconnect");

    self.noFlash = true;

    self.finished = true;
    self.tryAgain = !(self.hasAllEmeralds);

    self.fullscreenShader.color = (0,0,0);

    self.fullscreenShader fadeOverTime(2);
    self.fullscreenShader.alpha = 1;
    wait 2;

    credits = level.sonicCredits;
    lastCredit = credits.size - 1;
    self.credText = [];

    for (i = 0; i < credits.size; i++)
    {
        end = (i == lastCredit);

        name = "";
        if (!i)
        {
            name = " " + self.name + ",";
        }

        self.credText[i] = newClientHudElem(self);
        self.credText[i].alignX = "center";
        self.credText[i].alignY = "middle";
        self.credText[i].horzAlign = "fullscreen";
        self.credText[i].vertAlign = "fullscreen";
        self.credText[i].x = 320;
        self.credText[i].y = 500;
        self.credText[i].alpha = 1;
        self.credText[i].sort = 2;
        self.credText[i].fontscale = 1.4;
        self.credText[i].color = (1, 1, 1);
        self.credText[i].glowColor = (0.5, 1, 0.5);
        self.credText[i].glowAlpha = 1;
        self.credText[i].hideWhenInMenu = false;
        self.credText[i] setText(credits[i][0] + name);
        self.credText[i] setPulseFX(100, 6000000, 1000);

        time = 12;
        dest = -20;
        if (end)
        {
            time = 8.331;
            dest = 139;

            self.credShader = newClientHudElem(self);
            self.credShader.alignX = "center";
            self.credShader.alignY = "middle";
            self.credShader.horzAlign = "fullscreen";
            self.credShader.vertAlign = "fullscreen";
            self.credShader.x = 320;
            self.credShader.y = 550;
            self.credShader.alpha = 1;
            self.credShader.sort = 2;
            self.credShader.hideWhenInMenu = false;
            self.credShader setShader("mtl_sonic_cjlogo", 256, 128);
            self.credShader moveOverTime(time);
            self.credShader.y = 189;
        }

        self.credText[i] moveOverTime(time);
        self.credText[i].y = dest;
        if (end)
        {
            break;
        }
        wait credits[i][1];
    }

    wait 10;

    // Without all emeralds, show the ones found lit and the missing ones dark.
    emeraldColours = strTok("blue,green,pink,purple,red,silver,yellow", ",");
    self.credEmerald = [];
    if (self.tryAgain)
    {
        for (i = 0; i < emeraldColours.size; i++)
        {
            shader = "mtl_sonic_emerald_" + emeraldColours[i] + "_dark";
            if (isDefined(self.hasEmerald[emeraldColours[i]]))
            {
                shader = "mtl_sonic_emerald_" + emeraldColours[i];
            }
            self.credEmerald[i] = newClientHudElem(self);
            self.credEmerald[i].alignX = "center";
            self.credEmerald[i].alignY = "middle";
            self.credEmerald[i].horzAlign = "fullscreen";
            self.credEmerald[i].vertAlign = "fullscreen";
            self.credEmerald[i].x = 320;
            self.credEmerald[i].y = 340;
            self.credEmerald[i].alpha = 0;
            self.credEmerald[i].sort = 2;
            self.credEmerald[i].hideWhenInMenu = false;
            self.credEmerald[i] setShader(shader, 256, 256);
            self.credEmerald[i] fadeOverTime(1);
            self.credEmerald[i].alpha = 1;
        }
    }

    str = "suck";
    shaderWidth = 256;
    shaderHeight = 56;
    height = 400;
    if (!self.tryAgain)
    {
        str = "pwn";
        shaderWidth = 512;
        shaderHeight = 256;
        height = 350;
    }
    self.credStatus = newClientHudElem(self);
    self.credStatus.alignX = "center";
    self.credStatus.alignY = "middle";
    self.credStatus.horzAlign = "fullscreen";
    self.credStatus.vertAlign = "fullscreen";
    self.credStatus.x = 320;
    self.credStatus.y = height;
    self.credStatus.alpha = 0;
    self.credStatus.sort = 2;
    self.credStatus.hideWhenInMenu = false;
    self.credStatus setShader("mtl_sonic_you" + str, shaderWidth, shaderHeight);
    self.credStatus fadeOverTime(1);
    self.credStatus.alpha = 1;

    wait 6;

    self.credText[lastCredit] fadeOverTime(5);
    self.credText[lastCredit].alpha = 0;
    self.credShader fadeOverTime(5);
    self.credShader.alpha = 0;
    self.fullscreenShader fadeOverTime(5);
    self.fullscreenShader.alpha = 0;
    for (i = 0; i < self.credEmerald.size; i++)
    {
        self.credEmerald[i] fadeOverTime(5);
        self.credEmerald[i].alpha = 0;
    }
    self.credStatus fadeOverTime(5);
    self.credStatus.alpha = 0;

    wait 7;

    for (i = 0; i < self.credText.size; i++)
    {
        self.credText[i] destroy();
    }
    self.credShader destroy();
    for (i = 0; i < self.credEmerald.size; i++)
    {
        self.credEmerald[i] destroy();
    }
    self.credStatus destroy();

    self.noFlash = undefined;
}

// The end credits: each line and the seconds until the next one starts.
getCredits()
{
    cred = [];
    cred[0] = "Congratulations:0";
    cred[1] = "you have completed Sonic!:2";
    cred[2] = "Mapping and scripting by _DanTheMan_:0";
    cred[3] = "Most textures & sounds (c) Sega:2";
    cred[4] = "Thanks to Cad for some ideas/graphics:2";
    cred[5] = "The End";

    // The original paced the credits with this divisor; kept as the mapper set it.
    paceDivisor = 2.353;
    for (c = 0; c < cred.size; c++)
    {
        cred[c] = strTok(cred[c], ":");
        if (cred[c].size > 1 && cred[c][1] != "")
        {
            cred[c][1] = (int(cred[c][1]) + 1) / paceDivisor;
        }
        else
        {
            cred[c][1] = 0;
        }
    }

    return cred;
}

onConnectedPlayer()
{
    level endon("game_ended");

    for (;;)
    {
        level waittill("connected", player);
        initPlayer(player);
        player thread onSpawnPlayer();
    }
}

onSpawnPlayer()
{
    self endon("disconnect");

    // OpenCJ calls this at every position load and other travel boundaries.
    self ocj\map::ocjOnPositionLoad(::forgetSafeGround);
    for (;;)
    {
        self waittill("spawned_player");
        self thread returnFromVoid();
    }
}

forgetSafeGround()
{
    self.sonicSafeGround = undefined;
}

// Below the course is a void band. A player falling into it goes back to the last
// ground they stood on for a few frames, as in the original.
returnFromVoid()
{
    self endon("death");
    self endon("killed_player");
    self endon("joined_spectators");
    self endon("disconnect");
    self notify("sonic_void_watch");
    self endon("sonic_void_watch");

    voidTop = 224;
    voidBottom = 192;
    groundFramesBeforeSafe = 5;
    groundFrames = 0;
    self.sonicSafeGround = undefined;
    for (;;)
    {
        groundFrames++;
        if (groundFrames > groundFramesBeforeSafe && self isOnGround() && self.origin[2] > voidTop)
        {
            groundFrames = 0;
            self.sonicSafeGround = self.origin;
        }

        inVoid = self.origin[2] <= voidTop && self.origin[2] > voidBottom;
        if (inVoid && isDefined(self.sonicSafeGround) && ocj\map::ocjCanActivate(self))
        {
            self setOriginAndAngles(self.sonicSafeGround, self getPlayerAngles());
        }

        wait 0.05;
    }
}

play_music(old_track)
{
    self endon("new_song");
    self endon("disconnect");

    if (self.muted)
    {
        return;
    }

    // 1337 is the original's marker for "no track was playing".
    if (isDefined(old_track) && old_track != 1337)
    {
        if (self.play_intro)
        {
            self stopLocalSound("amb_sonic_" + old_track + "_intro");
        }
        else
        {
            self stopLocalSound("amb_sonic_" + old_track);
        }
    }

    self.play_intro = true;
    self.startedMusic = true;

    music = [];
    music[0] = 14.49;
    music[1] = 38.44;
    music[2] = 13.72;
    music[3] = 36.09;

    choice = self.song_choice;
    for (;;)
    {
        if (self.play_intro)
        {
            self ocj\map::ocjPlayMusic("amb_sonic_" + choice + "_intro");
            wait music[choice * 2];
            self.play_intro = false;
        }

        self ocj\map::ocjPlayMusic("amb_sonic_" + choice);
        wait music[1 + (choice * 2)];
    }
}

// Two buttons pick the player's own music track, a third one stops it.
music_change(button, num)
{
    if(!isDefined(button) && !isDefined(num))
    {
        thread music_change(getEnt("button0", "targetname"), 0);
        thread music_change(getEnt("button1", "targetname"), 1);
        thread music_change(getEnt("button2", "targetname"), 2);
        return;
    }

    for (;;)
    {
        button waittill("trigger", player);
        if (!ocj\map::ocjCanActivate(player))
        {
            continue;
        }
        initPlayer(player);
        if (num == 2)
        {
            player notify("new_song");
            if (player.play_intro)
            {
                player stopLocalSound("amb_sonic_" + player.song_choice + "_intro");
            }
            else
            {
                player stopLocalSound("amb_sonic_" + player.song_choice);
            }
            player.startedMusic = false;
            player.muted = true;
        }
        else if (player.song_choice != num || player.muted)
        {
            old_track = 1337;
            if (!player.muted)
            {
                old_track = player.song_choice;
            }
            player.muted = false;
            player.song_choice = num;
            player notify("new_song");
            player thread play_music(old_track);
        }
    }
}

bonus_content(bonus_content, standard_content)
{
	wait 2;

	if(!getDvarInt("sv_cheats"))
		for(i = 0;i < standard_content.size;i++)
			standard_content[i] delete();

	else
		for(i = 0;i < bonus_content.size;i++)
			bonus_content[i] delete();
}

