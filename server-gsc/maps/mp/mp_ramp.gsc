// mp_ramp. OpenCJ cleanup of the original map script:
// - the "Beta Map" HUD on every spawn, the per-player RPG shot counter and the
//   connection timer are removed;
// - the boost pads use OpenCJ's knockback emulation instead of changing g_knockback
//   for everyone and raising the player's health (the original never restored
//   g_knockback, so the first boost changed knockback for every player); a pad
//   touched far from its origin still gives no boost but no longer freezes the
//   player's controls;
// - teleports move only a player touching the trigger, at once, keeping the view as
//   the original did, with a cooldown per player instead of freezing the player;
// - the unused precache of the CoDJumper mod's banner (cjbanner) is removed. The map's
//   fastfile still holds that material, whose image only the CoDJumper mod shipped;
//   OpenCJ's IWD has a transparent stand-in image so the client can load the map;
// - the 333 finish tells only the finisher, once per connection, without the map's
//   own time, placement and RPG count, and no longer announces the finish to everyone;
// - the two secrets are tracked per player, so another player's first secret no
//   longer reveals the code; a wrong code tells only the player who shot it;
// - the code lock no longer gives a Desert Eagle, and it unlocks the space fighter once;
// - the space fighter stays a vehicle for its pilot only: other players can no longer
//   damage it or kill its pilot through it, its unused cannons that damaged other
//   players are removed, and its explosion no longer shakes other players; its health
//   bar, which could no longer change and used materials the map never precached,
//   is removed; boarding pauses the run like noclip, and a position load or any other
//   OpenCJ travel boundary ends the flight and gives the pilot back their model, weapons
//   (no longer taken: the RPG stays, disabled) and own camera;
// - the debug broadcast at the end of the game is removed.
#include maps\mp\_utility;

main()
{
	thread maps\mp\_load::main();
	level._effect[ "beacon_glows" ] = loadfx( "misc/tp" );
	level._effect["finish"] = loadfx("test/finish");
	level._effect["1000fx"] = loadfx("ramp/1000fps");
	level._effect["333fx"] = loadfx("ramp/333fps");
	level.fx_spacefighter_contrail = loadfx("spacefighter_contrail");
	level.fx_spacefighter_burner = loadfx("spacefighter_afterburner");
	level.fx_spacefighter_explosion = loadfx("spacefighter_explosion");

	boosts();
	teleports();
	thread spins();
	thread trap();
	thread passa();
	thread blocks();
	thread blocks2();
	thread fx();
	thread secrets();
	thread finishMessage("end333", "Congratulations you have completed 333 FPS way");
	thread thing();
	fin = getEnt("fin", "targetname");
	ent = maps\mp\_utility::createOneshotEffect( "finish" );
	ent.v[ "origin" ] =  (fin.origin);
	ent.v[ "angles" ] = ( 180, 180, -90 );
	ent.v[ "fxid" ] = "finish";
	ent.v[ "delay" ] = -15;
	fx1000 = getEnt("1000fx", "targetname");
	entb = maps\mp\_utility::createOneshotEffect( "1000fx" );
	entb.v[ "origin" ] =  (fx1000.origin);
	entb.v[ "angles" ] = ( -90, 180, 0 );
	entb.v[ "fxid" ] = "1000fx";
	entb.v[ "delay" ] = -15;
	fx333 = getEnt("333fx", "targetname");
	entc = maps\mp\_utility::createOneshotEffect( "333fx" );
	entc.v[ "origin" ] =  (fx333.origin);
	entc.v[ "angles" ] = ( -90, 180, 0 );
	entc.v[ "fxid" ] = "333fx";
	entc.v[ "delay" ] = -15;
}

// The pads keep their original push directions. Most push along the line from their
// target to the pad; three use the pad's origin minus a fixed offset.
boosts()
{
    thread boostPads("push", undefined, (0, 60, 500));
    thread boostPads("push2", undefined, (0, 500, 0));
    thread boostPads("push3332", undefined, (0, -500, 0));
    names = strTok("boost boostbounce bounceboost trig1 trig2 trig3 trig4 trig5 " +
                   "push333 push3333 trig16 trig20", " ");
    for (i = 0; i < names.size; i++)
    {
        thread boostPads(names[i], true, undefined);
    }
}

boostPads(targetName, useTargetDirection, pushAwayFrom)
{
    pads = getEntArray(targetName, "targetname");
    for (i = 0; i < pads.size; i++)
    {
        pads[i] thread boostPad(useTargetDirection, pushAwayFrom);
    }
}

// Each player is pushed once per touch of a pad.
boostPad(useTargetDirection, pushAwayFrom)
{
    for (;;)
    {
        self waittill("trigger", player);
        if (!ocj\map::ocjCanActivate(player))
        {
            continue;
        }
        if (isDefined(player.speed))
        {
            continue;
        }
        player thread pushPlayer(self, useTargetDirection, pushAwayFrom);
    }
}

pushPlayer(trigger, useTargetDirection, pushAwayFrom)
{
    self endon("disconnect");

    self.speed = true;

    // As in the original, a touch far from the pad's origin gives no boost. The original
    // also froze the player's controls there for 0.1 seconds against load glitches; OpenCJ
    // owns position loads, and the delayed unfreeze could release a newer lock.
    maxBoostDistance = 400;
    if (distance(trigger.origin, self.origin) <= maxBoostDistance)
    {
        // The original passed these vectors as the damage direction.
        if (isDefined(useTargetDirection) && useTargetDirection)
        {
            target = getEnt(trigger.target, "targetname");
            direction = trigger.origin - target.origin;
        }
        else
        {
            direction = trigger.origin - pushAwayFrom;
        }
        padSpeed = int(strTok(trigger.script_noteworthy, ",")[0]);
        // The original damage and g_knockback were both (speed * 9) - 3000.
        knockback = (padSpeed * 9) - 3000;
        self ocj\map::ocjDamageKnockback(knockback, direction, knockback);
    }

    while (self isTouching(trigger))
    {
        wait 0.05;
    }

    self.speed = undefined;
}

// The original froze the player, waited 0.1 seconds, moved them without changing
// their view and then ignored the teleport for 0.5 seconds.
teleports()
{
    cooldownSeconds = 0.5;
    keepView = true;
    names = strTok("tp tp2 nono startp1000 startp333", " ");
    for (i = 0; i < names.size; i++)
    {
        ocj\map::ocjTeleporters(names[i], ocj\map::ocjTeleportOptions(cooldownSeconds, keepView, undefined));
    }
    // The reset trigger under the spinning bars sends players back to their start.
    reset = getEnt("resettrigger", "targetname");
    if (isDefined(reset))
    {
        resetStart = spawnStruct();
        resetStart.origin = (-2384, 4584, 2896);
        resetStart.angles = (0, 0, 0);
        reset thread ocj\map::ocjTeleporter(resetStart, ocj\map::ocjTeleportOptions(cooldownSeconds, keepView, undefined));
    }
}

thing()
{
thing = getent("thing2", "targetname");
org = getent ("orgend","targetname");

thing thread ra_rotate();

}

// The two secrets are found in order, by each player on their own. The second one
// tells the code for the lock near the spawn.
secrets()
{
    first = getEnt("s1", "targetname");
    second = getEnt("s2", "targetname");
    if (!isDefined(first) || !isDefined(second))
    {
        return;
    }
    first thread firstSecret();
    second thread secondSecret();
}

firstSecret()
{
    for (;;)
    {
        self waittill("trigger", player);
        if (!ocj\map::ocjCanActivate(player) || isDefined(player.rampFoundFirstSecret))
        {
            continue;
        }
        player.rampFoundFirstSecret = true;
        player iPrintLnBold("Well done you have found the 1st secret.");
    }
}

secondSecret()
{
    for (;;)
    {
        self waittill("trigger", player);
        if (!ocj\map::ocjCanActivate(player) || !isDefined(player.rampFoundFirstSecret))
        {
            continue;
        }
        // As in the original, the pair can be found again from the first secret.
        player.rampFoundFirstSecret = undefined;
        player iPrintLnBold("Well done you have found the 2nd secret.");
        player iPrintLnBold("Secret code is " + level.passworda);
    }
}

blocks()
{
	block = getentarray("blocks", "targetname");
	for( i=0 ; i < block.size ; i++)
		{
			block[i] thread up();
			wait 0.2;
		}
}
blocks2()
{

	block = getentarray("blocks2", "targetname");
	blocktrig = getent("trigblocks2", "targetname");
	for(;;)
		{
			blocktrig waittill ("trigger");
			block[0] movez(277, 0.5);
			block[1] movez(277, 0.5);
			block[2] movez(277, 0.5);
			block[3] movez(277, 0.5);
			block[3] waittill ("movedone");
			block[1] movez(277, 0.5);
			block[2] movez(277, 0.5);
			block[3] movez(277, 0.5);
			block[3] waittill ("movedone");
			block[2] movez(277, 0.5);
			block[3] movez(277, 0.5);
			block[3] waittill ("movedone");
			block[3] movez(277, 0.5);
			block[3] waittill ("movedone");
			wait 2;
			block[3] movez(-277, 0.3);
			block[3] waittill ("movedone");
			block[2] movez(-277, 0.3);
			block[3] movez(-277, 0.3);
			block[3] waittill ("movedone");
			block[1] movez(-277, 0.3);
			block[2] movez(-277, 0.3);
			block[3] movez(-277, 0.3);
			block[3] waittill ("movedone");
			block[0] movez(-277, 0.3);
			block[1] movez(-277, 0.3);
			block[2] movez(-277, 0.3);
			block[3] movez(-277, 0.3);
			block[3] waittill ("movedone");
			wait 2;
		}

}
fx()
{
glow = getent ("glow","targetname");
glow2 = getent ("glow2","targetname");

 maps\mp\_fx::loopfx("beacon_glows", (glow.origin), 3, (glow.origin) + (0, 0, 90) );
 maps\mp\_fx::loopfx("beacon_glows", (glow2.origin), 3, (glow2.origin) + (0, 0, 90) );

}

trap()
{
trapdoor = getEnt("trap1", "targetname");
traptrig = getEnt("trap1trig", "targetname");

for(;;)
	{
		traptrig waittill("trigger");
		trapdoor rotateRoll(90, 0.2);
		wait 3;
		trapdoor rotateRoll(-90, 0.2);
		wait 0.5;
	}
}
spins()
{
thing = getentarray("thing", "targetname");
  if(isdefined(thing))
  {
   for(i=0;i<thing.size;i++)
   {
    thing[i] thread ra_rotate();
   }
  }
}
ra_rotate()
{
speed = 1;
for(;;)
	{
		self rotateRoll(360,speed);
		wait ((speed)-0.1);
	}
}

// Each player sees their own finish message once per connection. OpenCJ already
// announces finishes to everyone and times the run.
finishMessage(targetName, message)
{
    trigger = getEnt(targetName, "targetname");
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
        if (!isDefined(player.rampFinished))
        {
            player.rampFinished = [];
        }
        if (isDefined(player.rampFinished[targetName]))
        {
            continue;
        }
        player.rampFinished[targetName] = true;
        player iPrintLnBold(message);
    }
}

passa()
{
	level.passworda = "";
	level.a = randomIntRange(0, 53);
	level.passworda = int(tableLookup( "mp/passwords.csv", 0, level.a, 1 ));
	thread combinationLock();
}


combinationLock()
{
   codebuttons = getentarray("codebuttons","targetname");
   for(i=0;i<codebuttons.size;i++)
   {
      codebuttons[i] thread saveInput();
   }

   //unlock
   unlockTrigger = getent("trigUnlock","targetname");
   unlockTrigger thread unlock();

   level.input = "";
}

// The digits typed so far are shared by everyone shooting the lock, as in the original.
saveInput()
{
    for (;;)
    {
        self waittill("damage", amount, attacker);
        level.input += self.script_noteworthy;
        if (int(level.input) > int(43543453453453))
        {
            level.input = "";
            if (isDefined(attacker) && isPlayer(attacker))
            {
                attacker iPrintLn("Try again");
            }
        }
    }
}

unlock()
{
    for (;;)
    {
        self waittill("trigger", player);
        if (!isDefined(player) || !isPlayer(player))
        {
            continue;
        }
        if (int(level.input) == int(level.passworda))
        {
            player iPrintLnBold("yay");
            if (!isDefined(level.rampFighterUnlocked))
            {
                level.rampFighterUnlocked = true;
                thread mainfi();
            }
            level.input = "";
        }
        else
        {
            player iPrintLnBold("Try again");
            level.input = "";
        }
    }
}

up()
{
	for(;;)
		{
			self movez(64, 0.2);
			self waittill ("movedone");
			self movez(-64, 0.2);
			self waittill ("movedone");
			wait 4;
		}
}

// The space fighter behind the code lock. Only its pilot flies it; nothing in the
// flight touches other players.
mainfi()
{
	level.spaceFighterHealth = 1000;

	spacefighter_trigger = getEnt( "spacefighter_trig", "targetname" );
	spacefighter_trigger thread waitForPilot();
}

waitForPilot()
{
	fighter = getEnt("fighter", "targetname");
	fighter.isSpaceFighter = true;
	fighter thread preFlight();

	while(1)
	{
		self waittill("trigger", player);

		if(fighter.hasPilot)
			continue;

		if(!isDefined(player) || !isPlayer(player) || !isAlive(player))
			continue;

		if(isDefined(player.isPiloting))
			continue;

		if(player.sessionstate != "playing")
			continue;

		if(isDefined(player.pers["isBot"]))
			continue;

		if(player getStance() == "prone")
			continue;

		fighter.hasPilot = true;
		fighter.owner = player;
		player.isPiloting = true;
		player thread pilotFighter(fighter);
	}
}

preFlight()
{
	self.hp = level.spaceFighterHealth;
	self.hasPilot = false;
	self.owner = undefined;
	self.originalOrigin = self.origin;
	self.originalAngles = self.angles;
}

pilotFighter(fighter)
{
self endon("end_fighter");

	self startFlight(fighter);
	self detachAll();
	self setModel("");
	self setOrigin(fighter.origin + vector_scale(anglesToForward(fighter.angles), 10) + (0,0,100));
	self setPlayerAngles(fighter.angles);
	self linkTo(fighter);
	self setClientDvar("cg_thirdperson", 1);
	self setClientDvar("cg_thirdpersonrange", "700");
	wait .05;

	self iprintlnbold("You are piloting a Fighter");
	self iprintlnbold("Read the lower left for instructions");
	self iprintln("^2Hold F for speed boost");
	self iprintln("^2Hold G to keep a straight heading while looking around");

	fighter thread fighterFX();
	fighter thread monitorPilot();

	while(1)
	{
		wait 0.05;
		if(!isdefined(self))
			return;

		self thread angleFighter(fighter);
		self thread moveFighter(fighter);
	}
}

fighterFX()
{
self endon("end_fighter");

	while(1)
	{
		wait .1;
		if(self.owner UseButtonPressed())
		{
			playfxontag(level.fx_spacefighter_contrail, self, "tag_right_wingtip");
			playfxontag(level.fx_spacefighter_contrail, self, "tag_left_wingtip");
		}
		playfxontag(level.fx_spacefighter_burner, self, "tag_engine_right");
		playfxontag(level.fx_spacefighter_burner, self, "tag_engine_left");
	}
}

angleFighter(fighter)
{
	// Allow player to look around
	if(self FragButtonPressed())
	{
		self.isViewingFighter = true;
		return;
	}

	if(!self FragButtonPressed() && isDefined(self.isViewingFighter))
	{
		self.isViewingFighter = undefined;
		self setPlayerAngles(fighter.angles);
		return;
	}

	angles = self getPlayerAngles();
	if(angles != fighter.angles)
		fighter rotateTo(angles, .15, .05, .05);
}

moveFighter(fighter)
{
	forward = vector_scale(anglesToForward(fighter.angles), 300);
	forward2 = vector_scale(anglesToForward(fighter.angles), 650);

	if(self UseButtonPressed())
		fighter moveto(fighter.origin + forward2, .15);
	else
		fighter moveto(fighter.origin + forward, .15);
}

// Flying is not running: like noclip, boarding pauses the player's run, and a position
// load back to a save from before the flight resumes it. OpenCJ ends the flight at every
// travel boundary (position loads, spawning, spectating, death, noclip, demos and editor
// travel) as a ride (ocjStartRide), which calls endFlightAtTravel. Weapons stay with the player, only disabled.
startFlight(fighter)
{
    self.pilotedFighter = fighter;
    self ocj\map::ocjStartRide(::endFlightAtTravel);
    self disableWeapons();
}

// Called by OpenCJ before it moves the pilot; it must not wait.
endFlightAtTravel()
{
    fighter = self.pilotedFighter;
    self endFlight();
    if (isDefined(fighter))
    {
        fighter thread returnToHangar();
    }
}

// Free the pilot and give back their weapons.
endFlight()
{
    // OpenCJ gives the pilot back their model and camera.
    self ocj\map::ocjEndRide();
    if (!isDefined(self.isPiloting))
    {
        return;
    }
    self notify("end_fighter");
    self.isPiloting = undefined;
    self.pilotedFighter = undefined;
    self unlink();
    self enableWeapons();
}

// The flight ends when the pilot leaves the server or travels. The original also ended
// it when another player shot the fighter down, and then killed the pilot for that player.
monitorPilot()
{
    self endon("end_fighter");

    for (;;)
    {
        wait 0.05;
        if (!isDefined(self.owner))
        {
            thread endFighter(self);
        }
    }
}

endFighter(fighter)
{
    fighter thread explodeFighter();
    fighter returnToHangar();
}

// The fighter goes back to where it was parked and takes the next pilot.
returnToHangar()
{
    self notify("end_fighter");
    self.owner = undefined;
    self hide();
    wait .05;

    self.origin = self.originalOrigin;
    self.angles = self.originalAngles;
    wait .05;

    self show();
    self thread preFlight();
}

// The explosion is seen and heard by everyone; it no longer shakes other players.
explodeFighter()
{
	self stopLoopSound();
	playFx(level.fx_spacefighter_explosion, self.origin);
	self playsound("explo_metal_rand");
}
