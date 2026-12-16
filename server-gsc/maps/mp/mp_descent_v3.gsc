// mp_descent_v3 by 3xP' Viruz, continuing =.VaRtaZiaN.='s Descent series. OpenCJ cleanup:
// - the map's own speedrun system (timer, rankings, GUID player models and trails, rocket
//   check) and its server movement settings were removed earlier; OpenCJ owns runs;
// - the per-player route tracker that only fed that system's finish lines, shown to
//   everyone, is removed with them;
// - end-room messages only reach the touching player, with a cooldown per player instead
//   of one wait for everyone;
// - the teleports back to the spawn happen on contact through the shared helper.
#include maps\mp\_utility;
#include maps\mp\gametypes\_hud_util;
#include common_scripts\utility;

main()
{

maps\mp\_load::main();


//-------------------------------------------------------------------------------------------
//---THREAD-FUNCTIONS------------------------------------------------------------------------
//-------------------------------------------------------------------------------------------

    thread setupmsgTriggers();
    thread setupSpawnTeleports(6, (16410,4880,26696), (0,180,0));


//-------------------------------------------------------------------------------------------
//---SET-DVARS-------------------------------------------------------------------------------
//-------------------------------------------------------------------------------------------

    setdvar("r_specularcolorscale", "9" );
    setdvar("r_glowbloomintensity0",".25");
    setdvar("r_glowbloomintensity1",".25");
    setdvar("r_glowskybleedintensity0",".3");
    setdvar("compassmaxrange","2000");
    setdvar("sm_enable", "1");
    setdvar("sm_sunSampleSizeNear", "3");
    
//-------------------------------------------------------------------------------------------
//---PRECACHE-STUFF--------------------------------------------------------------------------
//-------------------------------------------------------------------------------------------
    
    //3xP Model FX
    level._effect[ "bolt_long" ]  = loadfx( "Viruzfx/lightning_bolt_long_runner" );
    level._effect[ "bolt" ]  = loadfx( "Viruzfx/lightning_bolt_runner" );
    level._effect[ "bolt_impact" ]  = loadfx( "Viruzfx/lightning_bolt_impact_runner" );
    level._effect[ "particle_bg" ]  = loadfx( "Viruzfx/particle_background" );
    level._effect[ "electrical_sparks" ]  = loadfx( "Viruzfx/electrical_sparks" );

//-------------------------------------------------------------------------------------------
//---SPAWN-EFFECTS---------------------------------------------------------------------------
//-------------------------------------------------------------------------------------------

    self.spawndelay = 8;
//electrical sparks links rechts
    thread triggerCustomFX("electrical_sparks", (12982,4166,26842), (270,0,0), self.spawndelay - 2);
    thread triggerCustomFX("electrical_sparks", (12983,5514,26842), (270,0,0), self.spawndelay - 2);
//bolt rechts oben
    thread triggerCustomFX("bolt_long", (12982,5506,27000), (285,90,0), self.spawndelay + 0.3);
    thread triggerCustomFX("bolt_impact", (12982,5093,27107), (270,0,0), self.spawndelay + 0.3);
//bolt rechts
    thread triggerCustomFX("bolt", (12982,5506,27000), (270,90,0), self.spawndelay + 0.15);
    thread triggerCustomFX("bolt_impact", (12982,5121,27000), (270,0,0), self.spawndelay + 0.15);
//bolt rechts unten
    thread triggerCustomFX("bolt_long", (12982,5506,27000), (255,90,0), self.spawndelay);
    thread triggerCustomFX("bolt_impact", (12982,5093,26896), (270,0,0), self.spawndelay);
//bolt links oben
    thread triggerCustomFX("bolt_long", (12983,4174,27000), (285,270,0), self.spawndelay + 0.3);
    thread triggerCustomFX("bolt_impact", (12982,4587,27107), (270,0,0), self.spawndelay + 0.3);
//bolt links
    thread triggerCustomFX("bolt", (12983,4174,27000), (270,270,0), self.spawndelay + 0.15);
    thread triggerCustomFX("bolt_impact", (12982,4559,27000), (270,0,0), self.spawndelay + 0.15);
//bolt links unten
    thread triggerCustomFX("bolt_long", (12983,4174,27000), (255,270,0), self.spawndelay);
    thread triggerCustomFX("bolt_impact", (12982,4578,26896), (270,0,0), self.spawndelay);
//Logo Background center
    thread triggerCustomFX("particle_bg", (12982,4839,27000), (270,180,0), self.spawndelay + 4);
}

//-------------------------------------------------------------------------------------------
//---TELEPORT--------------------------------------------------------------------------------
//-------------------------------------------------------------------------------------------

setupSpawnTeleports(count, pos, angle) {
    destination = spawnStruct();
    destination.origin = pos;
    destination.angles = angle;
    // The original moved the player every time a trigger fired.
    teleportCooldownSeconds = 0;
    keepViewAngles = false;
    for (i = 0; i < count; i++) {
        trigger = getEnt("spawntp" + i, "targetname");
        if (!isDefined(trigger)) {
            continue;
        }
        trigger thread maps\mp\_opencj_map_players::transporter(teleportCooldownSeconds,
            keepViewAngles, undefined, destination);
    }
}

//-------------------------------------------------------------------------------------------
//---SPAWN-FX-WITH-ANGLES--------------------------------------------------------------------
//-------------------------------------------------------------------------------------------

playCustomFX(fxid, origin, angle, delay)
{
    wait 0.05;
    if(delay > 0) wait delay;

    up = AnglesToUp(angle);
    forward = AnglesToForward(angle);

    PlayFX(level._effect[fxid], origin, forward, up);
}

triggerCustomFX(fxid, origin, angle, delay)
{
    wait 0.05;
    if(delay > 0) wait delay;

    up = AnglesToUp(angle);
    forward = AnglesToForward(angle);

    level.fx = SpawnFX(level._effect[fxid], origin, forward, up);
    TriggerFX(level.fx);
}

//-------------------------------------------------------------------------------------------
//---TEXT-MSG--------------------------------------------------------------------------------
//-------------------------------------------------------------------------------------------

setupMsg() {
    self.msg = [];
    self.msg[0] = "^2" + self.name + " ^7is so nice and good looking!";
    self.msg[1] = "Map by ^53xP' ^7Viruz!";
    self.msg[2] = "Thanks to ^2-.VaRtaZiaN.- ^7for letting me continue his great mapseries!";
    self.msg[3] = "Thanks to ^2Fr33g !t^7,^2 ZeeZ^7 & ^2Noob^7!";
    self.msg[4] = "u do ^2hax, ^7i got much proof, omgee!";
    self.msg[5] = "^2Drizzjeh ^7rocking much bouncerinos!";
    self.msg[6] = "^2" + self.name + " ^7landed ^1Classic Hard ^7Roof";
    self.msg[7] = "^2" + self.name + " ^7landed ^4Combined Hard ^7Roof";
    self.msg[8] = "^2" + self.name + " ^7landed ^5Easy/Inter ^7Roof";
}

setupmsgTriggers()
{
    thread msg("mainhardroof", 6);
    thread msg("hardroof", 7);
    thread msg("easyroof", 8);

    for (i = 0; i < 9; i++) {
        thread msg("mainhardmsg" + (i+1), i);
        thread msg("hardmsg" + (i+1), i);
        thread msg("easymsg" + (i+1), i);
    }
}

// The message for one end-room trigger, for the player who walks over it. The original
// waited 5 seconds for everyone after each message; the wait is now per player.
msg(triggername, msgnumber) {
    ent = getent(triggername, "targetname");
    if (!isDefined(ent)) {
        return;
    }
    messageSeconds = 5;
    while (1) {
        ent waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player)) {
            continue;
        }
        if (ent maps\mp\_opencj_map_players::isCoolingDown(player)) {
            continue;
        }
        ent maps\mp\_opencj_map_players::startCooldown(player, messageSeconds);
        player setupMsg();
        player iPrintLnBold(player.msg[msgnumber]);
    }
}
