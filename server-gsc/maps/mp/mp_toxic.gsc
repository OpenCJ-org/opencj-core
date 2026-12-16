// mp_toxic by Toxic, Funk and Skazy. OpenCJ cleanup of the original map script:
// - the "Map created by" lines printed to everyone every five minutes are removed; the
//   finish messages now name the mappers instead;
// - finish and roof messages only reach the player who landed there, once per connection;
// - the map no longer changes the server's fall damage settings, which OpenCJ owns;
// - teleports and the hard route's "Wrong Way!" return check contact and validate the
//   player, and the return no longer freezes and later unfreezes the player's controls;
// - each hard section keeps its own shortcut state per player, forgotten on a position
//   load and the other travel boundaries, instead of one field shared by both sections;
// - an unused teleport variant with a fading black screen and an unused connect handler
//   are removed.
/*
░░░░░░░░░░░░░░░░░░░▒▓▓█████████████▓▓▒░░░░░░░░░░░░░░░░░░░░░░
░░░░░░░░░░░░░░▒████▓▓▒▒░▒▒▒░▒▒▒▒▒▒▓▓████▓▒░░░░░░░░░░░░░░░░░░
░░░░░░░░░░░▒███▓░░░░░░░░░░░░░░░░░░░░░░▒███████▓▓▒░░░░░░░░░░░
░░░░░░░░░▒██▓░░░░▒▒███▓▓▒░░░░░░░░░░░░░▓▓▒▒▒▒▒▓██████▓░░░░░░░
░░░░░░░▒██▓░░░▓███▓▒░░░░░░░░▒▒▒▒▒▒▒▒▒▒░░░░░░▒▓▓███▓████▒▒░░░
░░░░░░██▓░░▒▓██▓░░▒▓██████▓░░░░░░░▒░░░░░░▒██▓▒░░░▓███▒▓▒░░░░
░░░░░██░░▓███▒░░▒██▒░░░░▒▒██▓░░░░░░░░░░░██▒░░░░▒████▒█░░░░░░
░░░░██░▒▓▒▓▓░░░██░░░░░░░░░░░█▓░░░░░░░░░██░░░░░░▒███░░█▒░░░░░
░░░▓█░░░░░░░░░██░░░░░░░░░░░░▓█░░░░░░░░██░░░░░░░░░░░░░█▒░░░░░
░░░█▓░░░░░░░░░█▒░░████░░░░░░░█▒░░░░░░░██░░░░░░░░░░░░███░░░░░
░░▒█░░░░░░░▒▓▒█▓░▓████▓░░░░░▒█░░░░░░░░▒█▒░░░░░░░░░░██░█▒░░░░
░░██░░░░░▒▓▒▓▒██▒▒▓▓▓░░░░░░░██░░░░░░░░░▒████▓███████▓░█▒░░░░
░░█▓░░░░░▒░░░▒░▒██▓▒░░░░░▒██▓░░░░░░░░░░░░░░██▓░░░░░░▒██▓░░░░
░░█░░░░░░░░░▓▒░░░░▒▓██████▓░░░░░░░░░░░░░░▒██░░░▓█▓▓▒░░░██░░░
░▒█░░░░░░░░░░░░░░░░░░░░░░░░░░▓▒▓▒▒▒▒▒▓▓▓▓██░░▓█▓░▒▒██▒░░██░░
░▓█░░░░░░░░░░░░░░░░░░░░░░░░░░▒▒▒▒▒▒▓▓▒░░██░░██▓░▒░▒░██░░▒█░░
░██░░░░░░░░░░░░░░░░░░░░░░░▒▓▒▒▒▒▒▒▒▒░░░██░░▓█░█▓░█▒█▓█▓░░█░░
░██░░░░░░░░░░░░░░░░░░░░░░░░░▒▒▒▒▒░▒▒░░▓█▓░░██░█▒▒█▒█▒▓█░░█░░
░██░░░░░░░░░░░░░░░░░░░░░░░░▒░░░░░░░░░░▓█░░░█▒░░░░▒▒░░▒█░▓█░░
░▒█░░░░░░░░░░░░░░░░░░░░░░░░▒▒▒▒▒▒▒▒▒▒░░█▒░░█▒░░░░░░░░▓█░█▓░░
░░█▓░▒▒░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░▓█░░█▒░░░░░░░░█░▒█░░░
░░▓█░░▒░░▒▒░░▒░░░░░░░░░░░░░░░░░░░░░░░░░░█░░█▒░░░░░░░█▓░█▓░░░
░░░█▒░░▒░░▒░░▒▒░░░░░░░░░░░░░░░░░░░░░░░░░█░░█▒░░░░░░▓█░░█░░░░
░░░██░░░▒░▒░░░▒▒░░░░░░░░░░░░░░░░░░░░░░░░█░░█▒░░░░░░██░░█░░░░
░░░░█▓░░░▒░▒░░░░▒▒░░░░░▒▒▒▒▒▒░░░░░░░░░░▒█░▒█░░░░░░░█▒░░█▓░░░
░░░░▓█░░░░▒▒░░░░░▒▒░░░░░░▒▒▒▓▓▓▒░░░░░░░██░██░░░░░░░██░░▓█░░░
░░░░░██░░░▒░▒░░░░░▒░░░░░░░░▒░▒▒▓█▒░░░░▒█░░█▓▒▓▓▓▒░░▓█░░░█▒░░
░░░░░▒█▒░░░▒▒▒░░░░▒░░░░░░░░░░▒▒▒░▒▓░░░██░▒█░░░░▒▓▓░░██░░█▒░░
░░░░░░▒█▒░░░▒░▒░░░▒░░░░░░▒▒▒░░░░▒▒░░░▒█░░██░░░░░░░█░▒█░░█▒░░
░░░░░░░▓█░░░▒░▒░░░░▒▒░░░░▓▒▒▓▓▓▒░░▓▒░██░░██▒▒▒▒▓▒▓▓███░░█▒░░
░░░░░░░░██░░░▒░▒░░░░░▒▒░░░░░░░░▓█▓░░░█▓░░██░▓█░█░█░░█▒░░█▒░░
░░░░░░░░░██░░░░▒▒░░░░░░▒▒░░░░░░░░▒█▓░█▓░░▓█▒▒█▒█░█▒██░░▒█░░░
░░░░░░░░░░██▒░░░░▒░░░▒░░░▒▒░░░░░░░░▒▓██░░░██░░░░▒▒██░░░██░░░
░░░░░░░░░░░▓██░░░░░░░░▒▒░░░▒░░░░░░░░░▓█░░░░▓███▓▓██░░░██░░░░
░░░░░░░░░░░░░▓██▒░░░░░░▒▒▒▒▒░░░░░░░░░░██░░░░░░▒▒▒░░░░██░░░░░
░░░░░░░░░░░░░░░▓███▒░░░░░░░▒▒▒▒▒▒▒▒░░░░▓██▒░░░░░░░▒███░░░░░░
░░░░░░░░░░░░░░░░░▒▓███▓▒░░░░░░░▒░░▒▒▒▒░░░▒██▓██████▓░░░░░░░░
░░░░░░░░░░░░░░░░░░░░░▒████▓▒▒░░░░░░░░░░░░░░░▓██▒░░░░░░░░░░░░
░░░░░░░░░░░░░░░░░░░░░░░░░▒▓████▓░░░░░░░▓█████▒░░░░░░░░░░░░░░
░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░▒█████████▒░░░░░░░░░░░░░░░░░░░
░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░▒▒▒░░░░░░░░░░░░░░░░░░░░░░░
*/
#include maps\mp\_maptools;

main()
{
	level._effect[ "chimney_smoke_original" ] = loadfx( "codjumper/toxic_smoke");
	level._effect["toxic_fire"] = loadfx ("codjumper/toxic_fire");
	level._effect[ "monitor_light" ] = loadfx( "codjumper/monitor_light");
	level._effect[ "jet_afterburner" ] = loadfx( "codjumper/thruster");
	level._effect[ "chimney_smoke" ] = loadfx( "codjumper/chimney_smoke");
	level._effect[ "vent_smoke" ] = loadfx( "codjumper/vent_smoke");
	level._effect[ "mody4_beam" ] = loadfx( "codjumper/mody4_beam");
	level._effect[ "laser_impact" ] = loadfx( "codjumper/laser_impact");
	level._effect[ "spotlight" ] = loadfx( "codjumper/spotlight");
	level._effect[ "spotlight_broken" ] = loadfx( "codjumper/spotlight_broken");

	
    maps\mp\_load::main();
	
	game["allies"] = "marines";
	game["axis"] = "opfor";
	game["attackers"] = "axis";
	game["defenders"] = "allies";
	game["allies_soldiertype"] = "desert";
	game["axis_soldiertype"] = "desert";
	
	setdvar("r_drawdecals", "1" );
	setdvar( "r_specularcolorscale", "2" );

	thread setupTeleports();

	thread setupdoors();
	
    maps\mp\toxic_inter::main();
	
	
	thread setupeffects();
	thread setupscreen();
	
	thread setupMessages();
	thread antirigs();
	
	
}

doarrayFX(targname,lastnum)
{
	i = 0;
	sarray = [];
	while(i!=lastnum)
	{
		numstr = i + 1;
		var_name = "";
		var_name = targname + numstr;
		sarray[i] = getent(var_name,"targetname");
		i = i+1;
	}
	return sarray;
}

setupeffects()
{
	///////////////////////////////////////////////////HARD///////////////////////////////////////////////////
	chimneyArray = [];
	chimney_3 = getent("chimney_3","targetname");
	chimney_4 = getent("chimney_4","targetname");
	chimney_5 = getent("chimney_5","targetname");
	chimney_6 = getent("chimney_6","targetname");
	chimneyArray[0] = chimney_3;
	chimneyArray[1] = chimney_4;
	chimneyArray[2] = chimney_5;
	chimneyArray[3] = chimney_6;
	
	monitor_light = getent("monitor_light_fx","targetname"); 
	fireArray = doarrayFX("fire_hard_",9); 
	smokeHardArray = doarrayFX("smoke_hard_",7); 
	///////////////////////////////////////////////////HARD///////////////////////////////////////////////////
	
	
	///////////////////////////////////////////////////Inter///////////////////////////////////////////////////

	
	//codjumper/thruster
	spotlightArray = doarrayFX("spotlight_inter_",19);					//codjumper/spotlight
	spotlightBrokenArray = doarrayFX("spotlight_broken_inter_",4);		//codjumper/spotlight_broken
	laser_inter = getEnt("laser_inter", "targetname"); 	//codjumper/mody4_beam
	fire_inter = getEnt("fire_inter", "targetname");	//codjumper/laser_impact
	smokeLargeArray = doarrayFX("smoke_large_inter_",3);	//codjumper/vent_smoke
	
	thrusterArray = doarrayFX("thruster_inter_",32); 	//codjumper/thruster
	chimneySmokeArray = doarrayFX("smoke_inter_",32); 	//codjumper/chimney_smoke

	
	allHardFX = chimneyArray;
	allHardFX[allHardFx.size] = monitor_light;
	for(i=0; i< fireArray.size; i++){
		allHardFX[allHardFX.size] = fireArray[i];}
	for(i=0; i< smokeHardArray.size; i++){
		allHardFX[allHardFX.size] = smokeHardArray[i];}
/////////////////////////////////////////////////////////////////////////////////////////////////////////
	//triggerFX_custom("chimney_smoke_original",chimney_1,0);
	//triggerFX_custom("chimney_smoke_original",chimney_2,0);
	triggerFX_custom("chimney_smoke_original",chimney_3,0);
	triggerFX_custom("chimney_smoke_original",chimney_4,0);
	triggerFX_custom("chimney_smoke_original",chimney_5,0);
	triggerFX_custom("chimney_smoke_original",chimney_6,0);
	triggerFX_custom("monitor_light",monitor_light,0);
	for(i=0; i< fireArray.size; i++){
		triggerFX_custom("toxic_fire",fireArray[i], 0);}
	
	for(i=0; i< smokeHardArray.size; i++){
		triggerFX_custom("chimney_smoke",smokeHardArray[i], 0);}
		
/////////////////////////////////////////////////////////////////////////////////////////////////////////
	
		
	allInterFx = thrusterArray;
	for(i=0; i< chimneySmokeArray.size; i++){
		allInterFx[allInterFx.size] = chimneySmokeArray[i];}
	allInterFx[allInterFx.size] = laser_inter;
	allInterFx[allInterFx.size] = fire_inter;
	for(i=0; i< smokeLargeArray.size; i++){
		allInterFx[allInterFx.size] = smokeLargeArray[i];}
	for(i=0; i< spotlightArray.size; i++){
		allInterFx[allInterFx.size] = spotlightArray[i];}
	for(i=0; i< spotlightBrokenArray.size; i++){
		allInterFx[allInterFx.size] = spotlightBrokenArray[i];}
		
		///////////////////////////////////////////////////////////////////////////////////////////////////
	for(i=0; i< spotlightArray.size; i++){
		triggerFX_custom("spotlight",spotlightArray[i], 0);}
		
	for(i=0; i< spotlightBrokenArray.size; i++){
		triggerFX_custom("spotlight_broken",spotlightBrokenArray[i], 0);}
		
	for(i=0; i< chimneySmokeArray.size; i++){
		triggerFX_custom("chimney_smoke",chimneySmokeArray[i], 0);}

	for(i=0; i< thrusterArray.size; i++){
		triggerFX_custom("jet_afterburner",thrusterArray[i], 0);}
		
	triggerFX_custom("mody4_beam",laser_inter,0);
	
	triggerFX_custom("laser_impact",fire_inter,0);
	
	for(i=0; i< smokeLargeArray.size; i++){
		triggerFX_custom("vent_smoke",smokeLargeArray[i], 0);}


	//thread interEffects();
}

triggerFX_custom(fxName, OriginName, delay)
{
    if(delay > 0) wait delay;
	org = OriginName.origin;
    up = AnglesToUp(OriginName.angles);
    forward = AnglesToForward(OriginName.angles);
	if(fxName == "toxic_fire"){
		myFX = SpawnFX(level._effect[fxName], org);
		TriggerFX(myFX);
		wait 0.05;}
	else{
    myFX = SpawnFX(level._effect[fxName], org, forward, up);
    TriggerFX(myFX);
	wait 0.05;}
}

setupTeleports()
{
    doteleport("enter_hard");
	doteleport("enter_easy");
	doteleport("enter_inter");
    doteleport("endorigin_easy");
	doteleport("endorigin_inter");
	doteleport("endorigin_hard");
}

doteleport(tname)
{
    ents = getentarray(tname, "targetname");
    for(i = 0; i < ents.size; i++)
        ents[i] thread transporter();
}

// Keeps the player's view relative to the teleport: the yaw offset from the nearest
// 90 degree direction and the pitch carry over to the destination's yaw.
transporter()
{
    destination = getEnt(self.target, "targetname");
    if (!isDefined(destination))
    {
        return;
    }
    teleportCooldownSeconds = 0.05;
    keepViewAngles = false;
    for (;;)
    {
        self waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player))
        {
            continue;
        }
        yawOffset = int(player.angles[1]);
        viewAngles = player getPlayerAngles();
        if (yawOffset < 0)
        {
            yawOffset = 90 - ((-1 * yawOffset) % 90);
        }
        else
        {
            yawOffset %= 90;
        }
        if (yawOffset >= 45)
        {
            yawOffset = -1 * (90 - yawOffset);
        }
        placement = spawnStruct();
        placement.origin = destination.origin;
        placement.angles = (viewAngles[0], destination.angles[1] + yawOffset, 0);
        self maps\mp\_opencj_map_players::teleportPlayer(player, teleportCooldownSeconds,
            keepViewAngles, placement);
    }
}

//////////////////////////////////////////////////////////
///////////////////////////////////////////////////

setupdoors()
{
	//thread dodoor("door_left_up", 128, 48);
	//thread dodoor("door_left_down",-128, 48);
	//thread dodoor("door_right_up",128, -48);
	//thread dodoor("door_right_down",-128, -48);
	//thread dodoor_rotate("door_rotate_down",90, -40);
	//thread dodoor_rotate("door_rotate_up",-90, 40);
	//thread dosupport("door_support_left",48);
	//thread dosupport("door_support_right",-48);
	
	thread dodoor("door_left_up", 128, -48);
	thread dodoor("door_left_down",-128, -48);
	thread dodoor("door_right_up",128, 48);
	thread dodoor("door_right_down",-128, 48);
	thread dodoor_rotate("door_rotate_down",-90, -40);
	thread dodoor_rotate("door_rotate_up",90, 40);
	thread dosupport("door_support_left",-48);
	thread dosupport("door_support_right",48);
}

dodoor(tname,val, outside)
{
	trig = getent("doortrig", "targetname");
	train = getent(tname,"targetname");
	if (!isdefined(train.speed)) 
		train.speed = 100;
	while(true)
	{
		trig waittill ("trigger");
		
		train moveY (outside,2,1,1,train.speed);
		train waittill("movedone");

		train moveZ (val,2,1,1,train.speed);
		train waittill("movedone");
		
		wait 4;
		
		train moveZ (val*(-1),2,1,1,train.speed);
		train waittill("movedone");
		
		train moveY (outside*(-1),2,1,1,train.speed);
		train waittill("movedone");
		wait 2;

		
	}
}

dodoor_rotate(doorname,rotate_angle, distance)
{
    trig = getent("doortrig", "targetname");
    train = getent(doorname, "targetname");
	if (!isdefined(train.speed)) 
		train.speed = 100;
    train.startangles = train.angles;

    while(true)
    {
        trig waittill("trigger");
		train moveZ (distance,2,1,1,train.speed);
		train waittill("movedone");

        train rotateto((rotate_angle, 0, 0), 2);
        train waittill("rotatedone");
        wait 4;
        train rotateto(train.startangles, 2);
        train waittill("rotatedone");
		train moveZ ((-1)*distance,2,1,1,train.speed);
		train waittill("movedone");
		wait 2;
    }
}
dosupport(supportname,distance)
{
    trig = getent("doortrig", "targetname");
    train = getent(supportname, "targetname");
	if (!isdefined(train.speed)) 
		train.speed = 100;
    train.startangles = train.angles;

    while(true)
    {
        trig waittill("trigger");
		train moveY (distance,2,1,1,train.speed);
		train waittill("movedone");

        wait 8;

		train moveY ((-1)*distance,2,1,1,train.speed);
		train waittill("movedone");
		wait 2;
    }
}
/////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
setupscreen()
{
	rotation = doarray("tv",128);
	//thread doscreen("tv_trigger",rotation,(1/16)*25);
	thread doscreen(rotation,(1/16));
	
	/*
	darab = 4;  //#count
	ido = 0.01; //#time
	valtozo = doarray("screen",5);
	screen = doarray("fade",darab);
	thread doTV("fade_trigger",screen,ido,valtozo);
	*/
}
/*
doscreen(trigname,screenarray,timer)
{
	trig = getent(trigname,"targetname");
	n = 0;
	while(true)
	{
		trig waittill("trigger", player);
		if(n+1 == screenarray.size)
		{
			screenarray[n] hide();
			n = 0;
			screenarray[n] show();
			wait timer;
		}
		screenarray[n+1] show();
		screenarray[n] hide();
		n = n + 1;
		wait timer;
	}
}

*/
doscreen(screenarray,timer)
{
	n = 0;
	while(true)
	{
		if(n+1 == screenarray.size)
		{
			screenarray[n] hide();
			n = 0;
			screenarray[n] show();
			wait timer;
		}
		screenarray[n+1] show();
		screenarray[n] hide();
		n = n + 1;
		wait timer;
	}
}
//////////////////////////////////////////////////////////////////////

doarray(targname,lastnum)
{
	i = 0;
	sarray = [];
	while(i!=lastnum)
	{
		numstr = i + 1;
		var_name = "";
		var_name = targname + numstr;
		sarray[i] = getent(var_name,"targetname");
		sarray[i] hide();
		i = i+1;
	}
	return sarray;
}
/*
doTV(trigname,screenarray,timer,valtozo)
{
	trig = getent(trigname,"targetname");
	n = 0;
	m = 0;
	swapper = false;
	while(true)
	{
		trig waittill("trigger", player);
		if(swapper == false)
		{
			screenarray[n+1] show();
			screenarray[n] hide();
			n = n + 1;
			wait timer;
			if(n+1==screenarray.size)
			{
					if(m==valtozo.size)
				{
					m = 0;
				}
				thread doswapscreen(valtozo,m);
				swapper = true;
				m = m + 1;
			}
		}
		else
		{
			screenarray[n-1] show();
			screenarray[n] hide();
			n = n - 1;
			wait timer;
				if(n==0)
			{
				swapper = false;
				wait 2;
			}
		}
	}
}

doswapscreen(valtozo, m)
{
	fadearray = valtozo;
	for(i=0; i<fadearray.size; i++)
		fadearray[i] hide();
	fadearray[m] show();
}
*/
setupMessages()
{
    getent("end_easy", "targetname") thread doEnd("finish_easy", "Congrats ", "^7, You've finished ^2Easy ^7way!");
    getent("end_inter", "targetname") thread doEnd("finish_inter", "Congrats ", "^7, You've finished ^4Inter ^7way!");
    getent("end_hard", "targetname") thread doEnd("finish_hard", "Congrats ", "^7, You've finished ^1Hard ^7way!");
    getent("roof_easy_1", "targetname") thread doRoof("easyroof1", " ^7Has landed ^2Easy^7 ^2Bottom ^7Roof!");
    getent("roof_easy_2", "targetname") thread doRoof("easyroof2", " ^7Has landed ^2Easy^7 ^4Top ^7Roof!");
    getent("roof_easy_3", "targetname") thread doRoof("easyroof3", " ^7Has landed ^2Easy^7 ^2Bottom ^7Antenna!");
    getent("roof_easy_4", "targetname") thread doRoof("easyroof4", " ^7Has landed ^2Easy^7 ^2Middle ^7Antenna!");
    getent("roof_easy_5", "targetname") thread doRoof("easyroof5", " ^7Has landed ^2Easy^7 ^4Top^7 of Antenna!");
    getent("roof_easy_6", "targetname") thread doRoof("easyroof6", " ^7Has landed ^2Easy^7 ^1Satellite!");
    getent("roof_inter_1", "targetname") thread doRoof("interroof1", " ^7Has landed ^4Inter^7 Roof!");
	getent("roof_inter_2", "targetname") thread doRoof("interroof2", " ^7Has landed ^4Inter^7 Cube!");
    getent("roof_hard_1", "targetname") thread doRoof("hardroof1", " ^7Has landed ^1Hard^7 Roof!");
    getent("roof_hard_2", "targetname") thread doRoof("hardroof2", " ^7Has landed ^1Hard^7 ^1Right ^7Roof!");
    getent("roof_hard_3", "targetname") thread doRoof("hardroof3", " ^7Has landed ^1Hard^7 ^6Top ^7Roof!");
}

// Finish messages for the player who landed, once per connection, with the mapper credit.
doEnd(item, msg1, msg2)
{
    while (true)
    {
        self waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player))
        {
            continue;
        }
        if (!player hastrigger(item) && player isOnGround())
        {
            player addtrigger(item);
            player iPrintLnBold(msg1 + player.name + msg2);
            player iPrintLnBold("^7Map created by ^1Toxic^7, ^1Funk ^7and ^1Skazy");
        }
    }
}
// Roof messages for the player who landed, once per connection.
doRoof(item, msg)
{
    while (true)
    {
        self waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player))
        {
            continue;
        }
        if (!player hastrigger(item) && player isOnGround())
        {
            player addtrigger(item);
            player iPrintLnBold(player.name + msg);
        }
    }
}


///////////////////////
antirigs()
{
	antirig_hard1_start = getent("antirig_hard1_start","targetname");
	antirig_hard2_start = getent("antirig_hard2_start","targetname");
	
	thread antirig_start(antirig_hard1_start,"antirig_hard1");
	thread antirig_stop("antirig_hard1");
	thread antirig_rig(antirig_hard1_start,"antirig_hard1");
	
	thread antirig_start(antirig_hard2_start,"antirig_hard2");
	thread antirig_stop("antirig_hard2");
	thread antirig_rig(antirig_hard2_start,"antirig_hard2");
	
	
}
// Touching a section's start marks the player as inside that section.
antirig_start(trigger, tname)
{
    for (;;)
    {
        trigger waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player))
        {
            continue;
        }
        player enterShortcutSection(tname);
    }
}

// Touching a section's normal exit marks the player as having passed it properly.
antirig_stop(tname)
{
    trigger = getEnt(tname + "_stop", "targetname");
    for (;;)
    {
        trigger waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player))
        {
            continue;
        }
        player leaveShortcutSection(tname);
    }
}

// A player who reaches the shortcut after a section's start, without passing its exit, is
// sent back to the start with their view kept. The placement clears their speed, so the
// original's short control freeze is not needed.
antirig_rig(startTrig, tname)
{
    trig = getEnt(tname + "_rig", "targetname");
    teleportCooldownSeconds = 0.05;
    keepViewAngles = true;
    for (;;)
    {
        trig waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player) || !(player isInShortcutSection(tname)))
        {
            continue;
        }
        if (trig maps\mp\_opencj_map_players::teleportPlayer(player, teleportCooldownSeconds,
            keepViewAngles, startTrig))
        {
            // The placement is a travel boundary, which forgets every section, but the
            // player is back at this section's start and so inside it again.
            player enterShortcutSection(tname);
            player iPrintLn("^1Wrong Way!");
        }
    }
}

// Each hard section keeps its own state per player. The original shared one field
// between both sections, so the second section's shortcut could send back a player who
// had only started the first, and a position load kept the old state. Position loads
// and the other travel boundaries call mapMovementReset (openCJ\mapBoost::cancel).
enterShortcutSection(sectionName)
{
    if (!isDefined(self.toxicShortcutSections))
    {
        self.toxicShortcutSections = [];
    }
    self.toxicShortcutSections[sectionName] = true;
    self.mapMovementReset = ::resetShortcutSections;
}

leaveShortcutSection(sectionName)
{
    if (isDefined(self.toxicShortcutSections))
    {
        self.toxicShortcutSections[sectionName] = undefined;
    }
}

isInShortcutSection(sectionName)
{
    return isDefined(self.toxicShortcutSections) && isDefined(self.toxicShortcutSections[sectionName]);
}

resetShortcutSections()
{
    self.toxicShortcutSections = undefined;
}