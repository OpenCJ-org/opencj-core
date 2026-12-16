// mp_qube by Calum. OpenCJ cleanup of the original map script:
// - the mod menu for listed GUIDs with its weapons and settings, the welcome HUD,
//   the admin switch-off around boosts and the rifle given at the secrets are removed;
// - boosts use OpenCJ's knockback emulation instead of changing g_knockback for everyone;
//   a boost touched far from its origin no longer freezes the player's controls;
// - the welcome line printed to every connecting player is removed;
// - finishes no longer announce the player to everyone; the secrets tell only their finder;
// - the end-room credits and jokes reach only the touching player, with a cooldown per player;
// - teleports move only a player touching the trigger, at once, with a cooldown per player.
#include maps\mp\_utility;
#include maps\mp\gametypes\_hud_util;
#include common_scripts\utility;

main()
{

	maps\mp\_load::main();
	maps\mp\calbum::bumba();
	maps\mp\calbum::calum();
	maps\mp\calbum::easy();
	// The original teleporter waited 0.1 seconds before and after each teleport.
	teleportCooldownSeconds = 0.1;
	maps\mp\_opencj_map_players::teleports("enter", teleportCooldownSeconds, false);
	maps\mp\qubebumba::hghg();
	
	level.calfx = loadFX("calfx");
	level.cal1fx = loadFX("cal1");
	level.cal2fx = loadFX("cal2");
	level.cal3fx = loadFX("cal3");
	level.cal4fx = loadFX("cal4");
	level.a="";
	
	
	
	game["allies"] = "sas";
	game["axis"] = "russian";
	game["attackers"] = "allies";
	game["defenders"] = "axis";
	game["allies_soldiertype"] = "woodland";
	game["axis_soldiertype"] = "woodland";


////threads////

	speed   = getEntArray("speed", "targetname");
	for(i = 0;i < speed.size;i++)
        thread speed(speed[i]);

	thread ball();
	thread ring();
	thread ring1();
	thread stair();
	thread yellow();

	endRoomMessages("hard", "^1");
	endRoomMessages("easy", "^3");
	endRoomMessages("inter", "^4");
	thread secretMessage("secret");
	thread secretMessage("easysecret");
	thread eztp();
	keepViewTeleport("1set", "1settp", "^1Well done! Now try 350");
	keepViewTeleport("2set", "2settp", "^1Well done! Now try 360");
	keepViewTeleport("3set", "3settp", "^1Well done! Now try 370");
	keepViewTeleport("4set", "3settp", undefined);
	thread msgeasy();
	thread msginter();
	thread msghard();
	keepViewTeleport("ezfin", "spawn", undefined);
	keepViewTeleport("intfin", "spawn1", undefined);
	keepViewTeleport("ezfin1", "spawn2", undefined);
	keepViewTeleport("intfin1", "spawn3", undefined);

	
	// PRECACHE+ //


    preCacheModel("prop_flag_russian");
    preCacheModel("prop_flag_american");
    preCacheModel("com_plasticcase_green_big");
    precachemodel("bc_military_tire05_big");
    precachemodel("com_junktire");

    preCacheShader("gradient_center");
    precacheShader("comm1");

	level.WaterFX = loadfx("explosions/grenadeExp_water");
	level.yelcircle = loadfx( "misc/ui_pickup_available" );
	level.redcircle = loadfx( "misc/ui_pickup_unavailable" );
	level.fxxx1 = loadfx("fire/jet_afterburner");
	level.expbullt = loadfx("explosions/grenadeExp_concrete_1");
	level.fxsmoke = loadfx ("smoke/smoke_trail_white_heli");
	level.flamez = loadfx("fire/tank_fire_engine");
	level.boomerz = loadfx("explosions/tanker_explosion");
	level.fxsmokes=loadfx ("smoke/smoke_trail_black_heli");
	level.firework=loadfx("explosions/aerial_explosion_large");
	level.explode=loadfx("explosions/aerial_explosion");
	level.bfx = loadfx ("explosions/clusterbomb");
	level.C4FXid = loadfx( "misc/light_c4_blink" );
	level.claymoreFXid = loadfx( "misc/claymore_laser" );
	level.artilleryFX = loadfx("explosions/artilleryExp_dirt_brown");
	level.rpgeffect = loadfx("smoke/smoke_geotrail_rpg");
	
	precacheItem("frag_grenade_short_mp");
	precacheItem("destructible_car");
}


playerLinkTo(linkTo)
{
	self setOrigin(linkTo.origin-(0,0,35));
	self linkTo(linkTo);
}

getClosest(origin,ents)
{
	index=0;
	dist=distance(origin,ents[index].origin);
	for(k=1;k < ents.size;k++)
	{
		temp_dist=distance(origin,ents[k].origin);
		if(temp_dist < dist)
		{
			dist=temp_dist;
			index=k;
		}
	}
	return ents[index];
}

mute()
{
	for(;!isDefined(game["gamestarted"]);)
		wait 0.05;
	wait 0.05;

	for(i = 0;i < game["music"]["suspense"].size;i++)
		game["music"]["suspense"][i] = "null";
}
///////////////////////////////////
///////////////////////////////

speed( trigger )
{
	if( !isDefined( trigger ) )
		return;

	while(1)
	{
		trigger waittill( "trigger", player );
		if( !maps\mp\_opencj_map_players::canActivate( player ) )
		{
			continue;
		}
		if( isDefined( player.speed ) )
			continue;
		player thread PushPlayer( trigger );
	}
}

PushPlayer( trigger )
{
	self endon("disconnect");

	self.speed = true;

	// As in the original, a touch far from the boost's origin gives no boost. The original
	// also froze the player's controls there for 0.1 seconds against load glitches; OpenCJ
	// owns position loads, and the delayed unfreeze could release a newer lock.
	maxBoostDistance = 400;
	if(distance(trigger.origin, self.origin) <= maxBoostDistance)
	{
		target = getEnt(trigger.target, "targetname");
		speed = int(strTok(trigger.script_noteworthy, ",")[0]);

		self openCJ\mapApi::emulateKnockback((speed*9)-3000, (trigger.origin - target.origin), (speed*9)-3000);
	}

	while(self isTouching(trigger))
		wait 0.05;

	self.speed = undefined;
}

ball(){
ball = getent("ball","targetname");



while(1){


ball moveX(-632,1);
wait 1;
ball moveY(320,1);
wait 1;
ball moveX(-384,1);
wait 1;
ball moveY(-624,1);
wait 1;
ball moveX(-416,1);
wait 1;
ball moveY(-464,1);
wait 1;
ball moveX(-400,1);
wait 1;
ball moveY(672,1);
wait 1;
ball moveX(448,1);
wait 1;
ball moveY(416,1);
wait 1;
ball moveX(-736,1);
wait 1;
ball moveY(-592,1);
wait 1;
ball moveX(-416,1);
wait 1;
ball moveY(592,1);
wait 1;
ball movex(-240,1);
wait 1;
ball moveY(-784,1);
wait 1;
ball movex(640,1);
wait 1;
ball moveY(-576,1);
wait 1;
ball movex(-464,1);
wait 1;
ball movey(-480,1);
wait 1;
//back//
ball movey(480,1);
wait 1;
ball movex(464,1);
wait 1;
ball moveY(576,1);
wait 1;
ball movex(-640,1);
wait 1;
ball moveY(784,1);
wait 1;
ball movex(240,1);
wait 1;
ball moveY(-592,1);
wait 1;
ball moveX(416,1);
wait 1;
ball moveY(592,1);
wait 1;
ball moveX(736,1);
wait 1;
ball moveY(-416,1);
wait 1;
ball moveX(-448,1);
wait 1;
ball moveY(-672,1);
wait 1;
ball moveX(400,1);
wait 1;
ball moveY(464,1);
wait 1;
ball moveX(416,1);
wait 1;
ball moveY(624,1);
wait 1;
ball moveX(384,1);
wait 1;
ball moveY(-320,1);
wait 1;
ball moveX(632,1);
wait 1;

}
}


ring(){
ring = getent("ring","targetname");

while(1){
ring moveX(502,3,1,1);
ring waittill("movedone");
wait 1;
ring moveX(-502,3,1,1);
ring waittill("movedone");
wait 1;
}
}
ring1(){
ring = getent("ring1","targetname");

while(1){
ring moveX(-502,3,1,1);
ring waittill("movedone");
wait 1;
ring moveX(502,3,1,1);
ring waittill("movedone");
wait 1;
}
}

stair(){
trig = getent("stairtrig","targetname");
stair = getent("stair","targetname");
stair1 = getent("stair1","targetname");
stair2 = getent("stair2","targetname");
stair3 = getent("stair3","targetname");
stair4 = getent("stair4","targetname");
stair5 = getent("stair5","targetname");
stair6 = getent("stair6","targetname");
stair7 = getent("stair7","targetname");
stair8 = getent("stair8","targetname");
stair9 = getent("stair9","targetname");
stair10 = getent("stair10","targetname");
stair11 = getent("stair11","targetname");
stair12 = getent("stair12","targetname");

openCJ\mapApi::protectMovingPlatform("stair", 1, 12); // This will protect 'stair', 'stair1', ... 'stair12'

while(1){

trig waittill("trigger",user);



stair moveZ(8,2);
stair1 moveZ(16,2);
stair2 moveZ(24,2);
stair3 moveZ(32,2);
stair4 moveZ(40,2);
stair5 moveZ(48,2);
stair6 moveZ(56,2);
stair7 moveZ(64,2);
stair8 moveZ(72,2);
stair9 moveZ(80,2);
stair10 moveZ(88,2);
stair11 moveZ(96,2);
stair12 moveZ(104,2);
wait 5;
stair12 moveZ(-104,2);
stair11 moveZ(-96,2);
stair10 moveZ(-88,2);
stair9 moveZ(-80,2);
stair8 moveZ(-72,2);
stair7 moveZ(-64,2);
stair6 moveZ(-56,2);
stair5 moveZ(-48,2);
stair4 moveZ(-40,2);
stair3 moveZ(-32,2);
stair2 moveZ(-24,2);
stair1 moveZ(-16,2);
stair moveZ(-8,2);
wait 3;
}
}

yellow(){
trig = getent("yellowtrig","targetname");
yellow = getent("yellow","targetname");
yellow1 = getent("yellow1","targetname");
yellow2 = getent("yellow2","targetname");

openCJ\mapApi::protectMovingPlatform("yellow", 1, 2); // This will protect 'yellow', 'yellow1', 'yellow2'

while(1){

trig waittill("trigger",user);
yellow2 moveZ(192,1);
wait 0.5;
yellow1 moveZ(128,1);
wait 0.5;
yellow moveZ(64,1);
wait 10;
yellow2 moveZ(-192,1);
wait 0.5;
yellow1 moveZ(-128,1);
wait 0.5;
yellow moveZ(-64,1);

}
}

door(){
door = getent("doortrig3","targetname");
left = getent("left","targetname");
leftmid = getent("leftmid","targetname");
right = getent("right","targetname");
rightmid = getent("rightmid","targetname");

while(1){
door waittill("trigger",user);

left moveX(-128,2);
leftmid moveX(-64,2);
right moveX(64,2);
rightmid moveX(128,2);
wait 3;
left moveX(128,2);
leftmid moveX(64,2);
right moveX(-64,2);
rightmid moveX(-128,2);
wait 2;
}
}

msgHard()
{
trigger = getent ("msghard", "targetname");
 
while (1)
{
 trigger waittill ("trigger", player );
if(!isDefined(player.finishedHard))
{
player.finishedhard = 1;

}
}
}

msgeasy()
{
trigger = getent ("msgeasy", "targetname");
 
while (1)
{
 trigger waittill ("trigger", player );
if(!isDefined(player.finishedeasy))
{
player.finishedeasy = 1;

}
}
}
msginter()
{
trigger = getent ("msginter", "targetname");
 
while (1)
{
 trigger waittill ("trigger", player );
if(!isDefined(player.finishedinter))
{
player.finishedinter = 1;

}
}
}

// Credits and jokes on the pads of the three end rooms, one line per pad.
// The original made everyone wait 5 seconds after a message; the cooldown is now per player.
endRoomMessages(routeName, colour)
{
    cooldownSeconds = 5;
    lines = [];
    lines[1] = "Map made by Calum!";
    lines[2] = "Thanks to Xenon, pcbouncer and Bone for script and mapping help!";
    lines[3] = "Thanks to all the people who tested the map!";
    lines[4] = "Bumba made no effort!";
    lines[5] = "Calum is ^4Scottish!";
    lines[6] = "Jack is a farmer!";
    for (padNumber = 1; padNumber <= 6; padNumber++)
    {
        maps\mp\_opencj_map_players::messageTriggers(routeName + padNumber,
            colour + lines[padNumber], cooldownSeconds);
    }
}

// The secret triggers fire once per map. Only the player who found the secret is told.
secretMessage(targetName)
{
    trigger = getEnt(targetName, "targetname");
    if (!isDefined(trigger))
    {
        return;
    }
    for (;;)
    {
        trigger waittill("trigger", user);
        if (!maps\mp\_opencj_map_players::canActivate(user))
        {
            continue;
        }
        user iPrintLn("^1" + user.name + "^7 has found the secret");
    }
}

easyspawn(){
trig = getent("easyspawn","targetname");
while(1){
trig waittill("trigger",user);
user iprintlnbold ("^3All possible 125");
wait 1;
}
}

eztp(){
trig=getent("eztp","targetname");
origin=getent("eztpo","targetname");

while(1){
trig waittill("tigger",user);
user setorigin(origin.origin);
user iprintlnbold ("^3All possible 125");
wait .5;
}
}

// Long jump sets and the exits of the finish rooms. Like the original setOrigin, the
// player keeps their view angles. The original waited a second before moving the
// player and a second after, for everyone; the shared helper moves only a player
// touching the trigger, at once, and gives that player the second as a cooldown.
keepViewTeleport(triggerName, destinationName, message)
{
    trigger = getEnt(triggerName, "targetname");
    destination = getEnt(destinationName, "targetname");
    if (!isDefined(trigger) || !isDefined(destination))
    {
        return;
    }
    cooldownSeconds = 1;
    preserveAngles = true;
    trigger thread maps\mp\_opencj_map_players::transporter(cooldownSeconds, preserveAngles,
        message, destination);
}
