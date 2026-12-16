// mp_skypia_v1 by -=JuMp=-Cyg X-1. OpenCJ cleanup of the original map script:
// - teleports use the shared helper instead of the bundled maps\mp\teleporter.gsc,
//   which waited 0.1 seconds before moving whoever touched it and made every player
//   wait; now only a player touching the trigger is moved, at once, a later load
//   always wins, and each player has their own cooldown.
main()
{

	maps\mp\_load::main();
	// The original teleporter waited 0.1 seconds before and after each teleport.
	teleportCooldownSeconds = 0.1;
	ocj\map::ocjTeleporters("enter", ocj\map::ocjTeleportOptions(teleportCooldownSeconds, false, undefined));
	trigger_init();


	game["allies"] = "marines";
	game["axis"] = "opfor";
	game["attackers"] = "axis";
	game["defenders"] = "allies";
	game["allies_soldiertype"] = "desert";
	game["axis_soldiertype"] = "desert";

	setdvar("compassmaxrange","1800");

}

trigger_init()
{
	soundtriggers = getentarray( "sound_trigger", "targetname" );

	for( i = 0; i < soundtriggers.size; i++ )
		soundtriggers[i] thread trigger_sound();
}

trigger_sound()
{
	self.wait_for_retrigger = false;
	soundpos = getent( self.target, "targetname" );

	while( 1 )
	{
		if( !self.wait_for_retrigger )
		{
			self waittill( "trigger" );
			self.wait_for_retrigger = true;
			soundpos thread play_the_sound( self, soundpos.script_noteworthy );
		}
		wait 0.1;
	}
}

play_the_sound( used_trigger, sound )
{
		self playsound( sound );
		wait 250;
		used_trigger.wait_for_retrigger = false;
}
