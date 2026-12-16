// mp_mario by _DanTheMan_. OpenCJ cleanup of the original map script:
// - the RPG taken away on every spawn and the Bullet Bill launcher handed out instead are
//   removed: OpenCJ owns the equipment;
// - the forced distortion setting on connect is removed; decals stay on through
//   ocjDecals, for players whose decal setting is Map;
// - the unused admin-menu hook that moved players between zones (level.players), the
//   old CJ-mod save juggling, the unused play timer and debug prints are removed;
// - teleports move only a player touching the trigger, through OpenCJ's placement;
// - warps, paintings and the end flag no longer freeze controls: a painting holds the
//   player with a link instead, and a position load or any other OpenCJ travel boundary
//   ends a warp, painting or flag scene without moving the player afterwards;
// - a door no longer stops working when the player who opened it leaves the server.
#include maps\mp\_utility;
#include maps\mp\gametypes\_hud_util;
#include common_scripts\utility;

#include maps\mp\mp_mario_music;

main()
{
    ocj\map::ocjDecals(true);
    preCacheMenu("mario_menu");
    preCacheItem("m_bulletbill");
    preCacheModel("m_bobomb_body");
    preCacheModel("m_bobomb_leftfoot");
    preCacheModel("m_bobomb_rightfoot");
    preCacheModel("m_powerstar");
    preCacheModel("m_koopa_shell");
    // The screen fade's shader. OpenCJ and stock game modes precache it too, but the map
    // should not depend on that.
    preCacheShader("white");

    maps\mp\mp_mario_fx::main();
    maps\createart\mp_mario_art::main();

    setDvar("compassmaxrange", "8000");

    game["allies"] = "marines";
    game["axis"] = "opfor";
    game["attackers"] = "axis";
    game["defenders"] = "allies";
    game["allies_soldiertype"] = "desert";
    game["axis_soldiertype"] = "desert";

    level.castleTrigger = getEnt("castleTrigger", "targetname");

    level.pictureFX = loadFX("mario/picture");
    level.frameFX = loadFX("mario/frame");

    level.starFX = loadFX("mario/star_sparkle");

    level.smokeFX = loadFX("mario/smoke");
    level.trailFX = loadFX("mario/trail");
    level.explosionFX = loadFX("mario/explosion");
    level.explosionRealFX = loadFX("mario/explosion_real");

    level.boxYellowFX = loadFX("mario/box_yellow");
    level.boxYellowSideFX = loadFX("mario/box_yellow_side");

    level.bombResizeFX = loadFX("mario/bomb_resize");
    level.bombTrailFX = loadFX("mario/bobomb_trail");

    level.shellSparkleFX = loadFX("mario/shell_sparkle");
    level.shellTrailFX = loadFX("mario/shell_trail");
    level.drop_shellFX = loadFX("mario/drop_shell");

    music_setup();
    maps\mp\mp_mario_maps::maps_setup();

    picture = getEntArray("picture", "targetname");
    for (i = 0; i < picture.size; i++)
    {
        thread paintings(picture[i]);
    }

    // A warp fades the screen around the move; a teleport simply moves the player.
    warp = getEntArray("warp", "targetname");
    for (i = 0; i < warp.size; i++)
    {
        thread warp(warp[i]);
    }

    // The original moved the player on every touch, without a cooldown.
    teleportCooldownSeconds = 0.05;
    ocj\map::ocjTeleporters("teleport", ocj\map::ocjTeleportOptions(teleportCooldownSeconds, false, undefined));

    doorBasic = getEntArray("doorBasic", "targetname");
    for (i = 0; i < doorBasic.size; i++)
    {
        thread doorBasic(doorBasic[i]);
    }

    doorSlide = getEntArray("doorSlide", "targetname");
    for (i = 0; i < doorSlide.size; i++)
    {
        thread doorSlide(doorSlide[i]);
    }

    thread onPlayerConnect();
}

onPlayerConnect()
{
    level endon("game_ended");

    for (;;)
    {
        level waittill("connected", player);
        player preparePlayer();
        player thread onPlayerSpawn();
    }
}

// The map's own per-player state: the screen fade, the zone and the music. The map's
// handlers also call this, so a player is always prepared before they use it.
preparePlayer()
{
    if (isDefined(self.m_screen))
    {
        return;
    }
    self.m_screen = newClientHudElem(self);
    self.m_screen.alignX = "center";
    self.m_screen.alignY = "middle";
    self.m_screen.horzAlign = "fullscreen";
    self.m_screen.vertAlign = "fullscreen";
    self.m_screen.x = 320;
    self.m_screen.y = 240;
    self.m_screen.alpha = 0;
    self.m_screen.sort = 1;
    self.m_screen.color = (1, 1, 1);
    self.m_screen.hideWhenInMenu = false;
    self.m_screen setShader("white", 640, 480);

    self.zone = "classic";
    self.music = true;
    self.musicTrack = "";

    // OpenCJ calls this at every travel boundary (position loads, spawns, spectating,
    // death, disconnect, demos): openCJ\mapBoost::cancel.
    self ocj\map::ocjOnPositionLoad(::cancelTravel);
}

onPlayerSpawn()
{
    self endon("disconnect");

    for (;;)
    {
        self waittill("spawned_player");
        if (self.musicTrack != "m_music_classic")
        {
            self music_setMusic("m_music_classic");
        }
    }
}

// Ends the player's warp, painting, shell ride or flag scene at an OpenCJ travel boundary, so a
// position load always wins and nothing moves or unfreezes the player afterwards.
cancelTravel()
{
    self notify("mario_travel_cancelled");
    self endPaintingView();
    self maps\mp\mp_mario_maps::endKoopaShell();
    self maps\mp\mp_mario_maps::endFlagView();
    if (isDefined(self.m_screen))
    {
        self.m_screen.alpha = 0;
    }
    self.teleporting = undefined;
}

// sets up frame for user contact
paintings(picture)
{
    frame = getEnt(picture.target, "targetname");
    fxTag = getEnt(frame.target, "targetname");
    thirdPerson_ent = getEnt(fxTag.target, "targetname");
    thirdPerson = [];
    thirdPerson["origin"] = thirdPerson_ent.origin;
    thirdPerson["angles"] = thirdPerson_ent.angles;
    thirdPerson_ent delete();

    if (!isDefined(picture.script_index))
    {
        picture.script_index = -1;
    }

    for (;;)
    {
        frame waittill("trigger", user);
        if (!ocj\map::ocjCanActivate(user))
        {
            continue;
        }
        if (!isDefined(user.teleporting))
        {
            user thread paintings_user(picture, frame, fxTag, thirdPerson);
        }
    }
}

// player detection and ripple effects
paintings_user(picture, frame, fxTag, thirdPerson)
{
    self endon("disconnect");
    self endon("mario_travel_cancelled");

    self preparePlayer();
    self.teleporting = true;

    fxTag.origin = mergeVec(fxTag.origin, self eye(), picture.script_index);
    wait 0.05;

    // actually jumped into the picture, bigger ripple
    if (self isTouching(picture))
    {
        playFXOnTag(level.pictureFX, fxTag, "tag_origin");
        self playLocalSound("m_painting");
        self teleportSpecial(picture.script_noteworthy, thirdPerson);
        return;
    }

    // just touching the picture frame, smaller ripple
    playFXOnTag(level.frameFX, fxTag, "tag_origin");

    while (self isTouching(frame))
    {
        // jumped in
        if (self isTouching(picture))
        {
            fxTag.origin = mergeVec(fxTag.origin, self eye(), picture.script_index);
            wait 0.05;

            playFXOnTag(level.pictureFX, fxTag, "tag_origin");
            self playLocalSound("m_painting");
            self teleportSpecial(picture.script_noteworthy, thirdPerson);
            return;
        }

        wait 0.05;
    }
    self.teleporting = undefined;
}

warp(trigger)
{
    zone = trigger.script_noteworthy;

    for (;;)
    {
        trigger waittill("trigger", user);
        if (!ocj\map::ocjCanActivate(user))
        {
            continue;
        }
        if (!isDefined(user.teleporting))
        {
            user thread teleportSpecial(zone);
        }
    }
}

// Moves the player to a zone after the screen fade. A travel boundary during the fade
// cancels the move (cancelTravel).
teleportSpecial(zone, thirdPerson)
{
    self endon("disconnect");
    self endon("mario_travel_cancelled");

    self preparePlayer();
    self.teleporting = true;

    self.zone = zone;

    if (!isDefined(thirdPerson) && !isSubStr(zone, "castle"))
    {
        self thread music_stop();
        self playLocalSound("m_warp");
    }

    self fade(thirdPerson);

    destination = level.paintZone[zone];
    self setOriginAndAngles(destination["origin"], destination["angles"]);

    if (!isSubStr(zone, "castle"))
    {
        wait 0.25;
        self music_setMusic("m_music_" + zone);
    }

    self.teleporting = undefined;
}

// fade out the screen, plus third person the area if defined
fade(thirdPerson)
{
    if (isDefined(thirdPerson))
    {
        // The original froze the player's controls here. A link holds the player at the
        // viewing spot instead, so OpenCJ's own control locks are never released early.
        self.marioPaintingHolder = spawn("script_origin", thirdPerson["origin"]);
        self setOriginAndAngles(thirdPerson["origin"], thirdPerson["angles"]);
        self linkTo(self.marioPaintingHolder);
        self setClientDvars("cg_thirdPerson", "1", "cg_thirdPersonRange", "250");

        wait 0.5;

        self.m_screen.color = (1, 1, 1);
        self.m_screen fadeOverTime(0.75);
        self.m_screen.alpha = 1;

        wait 1;

        self endPaintingView();
        self.m_screen fadeOverTime(0.75);
        self.m_screen.alpha = 0;
        return;
    }

    self.m_screen.color = (0, 0, 0);
    self.m_screen fadeOverTime(0.5);
    self.m_screen.alpha = 1;

    wait 1;

    self.m_screen fadeOverTime(0.5);
    self.m_screen.alpha = 0;
}

// Releases the painting's viewing spot and third-person view, if the player has them.
endPaintingView()
{
    if (!isDefined(self.marioPaintingHolder))
    {
        return;
    }
    self unlink();
    self.marioPaintingHolder delete();
    self.marioPaintingHolder = undefined;
    self setClientDvars("cg_thirdPerson", "0", "cg_thirdPersonRange", "120");
}

doorBasic(trigger1)
{
    trigger2 = getEnt(trigger1.target, "targetname");
    door = getEnt(trigger2.target, "targetname");

    for (;;)
    {
        trigger1 waittill("trigger", user);
        if (!ocj\map::ocjCanActivate(user))
        {
            continue;
        }

        // user stuck inside the door
        if (user isTouching(door))
        {
            door notSolid();
            door thread solidOnLeave(user);
        }

        if (user isTouching(trigger2))
        {
            door rotateYaw(90, 1, 0.125, 0.125);
            door waittill("rotatedone");

            wait 2;

            waitForLeaveTrigger(user, trigger1, "castle1");

            door rotateYaw(-90, 0.8, 0.5, 0.0625);
        }
        else
        {
            door rotateYaw(-90, 1, 0.125, 0.125);
            door waittill("rotatedone");

            wait 2;

            waitForLeaveTrigger(user, trigger1, "castle1");

            door rotateYaw(90, 0.6, 0.5, 0.0625);
        }

        // the door will shut, even if someone ran back into the doorway
        door notSolid();

        door waittill("rotatedone");

        door notify("solid");
        door solid();
    }
}

doorSlide(trigger)
{
    door_l = getEnt(trigger.script_noteworthy + trigger.script_index, "targetname");
    door_l_start = door_l.origin;
    door_l_end_ent = getEnt(door_l.target, "targetname");
    door_l_end = door_l_end_ent.origin;
    door_l_end_ent delete();

    door_r = getEnt(trigger.script_noteworthy + (trigger.script_index + 1), "targetname");
    door_r_start = door_r.origin;
    door_r_end_ent = getEnt(door_r.target, "targetname");
    door_r_end = door_r_end_ent.origin;
    door_r_end_ent delete();

    for (;;)
    {
        trigger waittill("trigger", user);
        if (!ocj\map::ocjCanActivate(user))
        {
            continue;
        }

        if (user isTouching(door_l))
        {
            door_l notSolid();
            door_l thread solidOnLeave(user);
        }
        if (user isTouching(door_r))
        {
            door_r notSolid();
            door_r thread solidOnLeave(user);
        }

        trigger playSound("m_door_open");

        door_l moveTo(door_l_end, 0.80);
        door_r moveTo(door_r_end, 0.80);

        door_l waittill("movedone");

        wait 1;

        waitForLeaveTrigger(user, trigger, "castle1");

        trigger playSound("m_door_close");

        door_l moveTo(door_l_start, 0.80);
        door_r moveTo(door_r_start, 0.80);

        door_l notSolid();
        door_r notSolid();

        door_l waittill("movedone");

        door_l notify("solid");
        door_l solid();
        door_r notify("solid");
        door_r solid();
    }
}

// The door's own thread waits here for the player who opened it to leave the doorway.
// A player who blocks it for more than five seconds is warped to the castle. The
// original ended the door's thread when that player left the server, and the door
// stopped working; a missing player now simply ends the wait.
waitForLeaveTrigger(user, trigger, paintZone)
{
    blockingChecks = 10;
    for (i = 0; isDefined(user) && user isTouching(trigger); i++)
    {
        if (i > blockingChecks)
        {
            user iPrintLn("You have been ^2moved^7 for ^2potential blocking");
            user thread teleportSpecial(paintZone);
            break;
        }
        wait 0.5;
    }
}

// become solid once a user is not inside it
solidOnLeave(user)
{
    self endon("solid");

    while (isDefined(user) && user isTouching(self))
    {
        wait 1;
    }

    self solid();
}

// merge two vectors, incorporating i from vector 1 into vector 2
mergeVec(vec1, vec2, i)
{
    switch (i)
    {
        case 0:
            return (vec1[0], vec2[1], vec2[2]);
        case 1:
            return (vec2[0], vec1[1], vec2[2]);
        case 2:
            return (vec2[0], vec2[1], vec1[2]);
        default:
            return vec1;
    }
}

// returns the player's eye position
eye()
{
    eye = self.origin + (0, 0, 60);

    if (self getStance() == "crouch")
    {
        eye = self.origin + (0, 0, 40);
    }
    else if (self getStance() == "prone")
    {
        eye = self.origin + (0, 0, 11);
    }

    return eye;
}
