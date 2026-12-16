// mp_portal by _DanTheMan_. OpenCJ cleanup of the original map script:
// - the "awesome person" lightning strike, which let four listed GUIDs freeze and
//   kill any player they looked at, is removed;
// - the forced 125 FPS and the forced decal, film tweak and normal map settings are
//   removed, as is the moving-platform save helper for other mods' save positions;
// - the admin switch-off around portal and turret damage, the anti-lag kill trigger
//   at the first crusher and the round-end music and team name changes are removed;
// - portals use OpenCJ's placement and its map API's knockback emulation instead of freezing the
//   player and changing g_knockback for everyone; the frame charge explosion only
//   hurts the player who planted it, and turrets only hurt the player they target;
// - fall teleports, portals and the strafe meter only answer a player who touches them.
// The credits at GLaDOS stay as the mapper wrote them.
#include maps\mp\_utility;
#include common_scripts\utility;

main()
{
    preCacheShader("ui_portal_aperture");
    preCacheModel("portal_light_rail_platform");
    preCacheModel("portal_energy");
    preCacheModel("portal_door_lit");
    preCacheModel("portal_door_unlit");
    preCacheModel("portal_glados_lit");
    preCacheModel("portal_glados_unlit");
    preCacheModel("portal_turret_inactive");
    preCacheModel("portal_turret_eye_active");
    preCacheModel("tag_flash");
    preCacheModel("projectile_rpg7");

    maps\mp\mp_portal_fxs::main();
    maps\createart\mp_portal_art::main();
    maps\mp\_load::main();

    ambientPlay("portal_ambient");

    game["allies"] = "marines";
    game["axis"] = "opfor";
    game["attackers"] = "axis";
    game["defenders"] = "allies";
    game["allies_soldiertype"] = "desert";
    game["axis_soldiertype"] = "desert";

    level.cred = getCredits();

    thread onConnectedPlayer();

    portalTriggers = getEntArray("portal_blue", "targetname");
    for (i = 0; i < portalTriggers.size; i++)
    {
        portal = [];
        portal["blue"] = portalTriggers[i];
        portal["red"] = getEnt(portal["blue"].target, "targetname");
        portal["red_org"] = getEnt(portal["red"].target, "targetname");
        portal["red_push"] = getEnt(portal["red_org"].target, "targetname");
        portal["blue_org"] = getEnt(portal["red_push"].target, "targetname");
        portal["blue_push"] = getEnt(portal["blue_org"].target, "targetname");

        thread portal(portal, "blue", "red");
        thread portal(portal, "red", "blue");
    }

    thread get_tnt(getEnt("get_tnt", "targetname"));
    thread exploding_glass(getEnt("exploding_glass", "targetname"));
    thread GLaDOS(getEnt("glados", "targetname"));

    // The original teleported at once, without a wait. The short cooldown only
    // ignores repeated notifications of the same touch.
    fallTeleportCooldownSeconds = 0.1;
    maps\mp\_opencj_map_players::teleports("portal_teleport", fallTeleportCooldownSeconds, false);

    startEach("portal_offset", ::offset);
    startEach("portal_platform", ::platform);
    startEach("light_beam", ::light_beam);
    startEach("portal_energy", ::energy);
    startEach("crush", ::crush);
    startEach("door_error", ::door_error);
    startEach("door_noerror", ::door_noerror);
    startEach("phys_door", ::phys_door);
    startEach("turret", ::turret);
    startEach("gap", ::gap);
}

// Start one handler thread for each entity with this targetname.
startEach(targetName, handler)
{
    entities = getEntArray(targetName, "targetname");
    for (i = 0; i < entities.size; i++)
    {
        thread [[handler]](entities[i]);
    }
}

// Make each portal wait for a user
portal(portal, type1, type2)
{
    portal[type1] playLoopSound("portal_loop");

    for (;;)
    {
        portal[type1] waittill("trigger", user);

        if (!maps\mp\_opencj_map_players::canActivate(user))
        {
            continue;
        }
        if (isDefined(user.portal) && user.portal)
        {
            continue;
        }
        if (!(user isTouching(portal[type1])))
        {
            continue;
        }
        thread doPortal(user, portal, type1, type2);
    }
}

// Transport the user to the other portal while keeping momentum. The original froze
// the player for a frame to clear their speed and pushed them out with a damage impulse
// under a changed g_knockback. OpenCJ's placement clears the speed, and the knockback
// emulation gives the same push to this player alone, in the same frame, so a later
// position load always wins.
doPortal(user, portal, type1, type2)
{
    portal[type1 + "_org"] playSound("portal_enter_" + type1);

    user.portal = true;

    exitSpeed = portalExitSpeed(user getVelocity(), portal[type1 + "_org"].origin - portal[type1 + "_push"].origin);
    exitOrigin = portal[type2 + "_org"];
    exitDirection = exitOrigin.origin - portal[type2 + "_push"].origin;

    user openCJ\mapBoost::cancel();
    user setOriginAndAngles(exitOrigin.origin, exitOrigin.angles);

    // The original called the damage callback with 100 damage while g_knockback was
    // set to this value. The formula is the mapper's own; see the note in the original.
    knockbackScale = (exitSpeed * 9) - 3000;
    user pushOutOfPortal(exitDirection, knockbackScale);

    exitOrigin playSound("portal_exit_" + type2);

    push = 2 * exitOrigin.origin - portal[type2 + "_push"].origin;

    // A player still inside the exit portal after 0.3 seconds, or lying in it, is
    // moved out of it, as in the original.
    for (i = 0; isDefined(user) && user isTouching(portal[type2]); i++)
    {
        if (i >= 3 || user getStance() == "prone")
        {
            user setOrigin(push);
            break;
        }

        wait 0.1;
    }

    if (isDefined(user))
    {
        user.portal = false;
    }
}

// The push of openCJ\mapApi::emulateKnockback(100, direction, knockbackScale): 100
// damage counts as 30 for knockback and holds the knockback for twice that many
// milliseconds. The shared helper computes those as fractions, which setPMFlags
// rejects with a script error for this damage, so they are whole numbers here.
pushOutOfPortal(direction, knockbackScale)
{
    knockbackDamage = 30;
    knockbackTimeMs = 60;
    knockbackSpeed = knockbackDamage * knockbackScale / 250.0;
    self addVelocity(vectorScale(vectorNormalize(direction), knockbackSpeed));
    if (self getPMTime() == 0)
    {
        // PMF_TIME_KNOCKBACK, as in openCJ\mapApi::emulateKnockback.
        flagTimeKnockback = 256;
        self setPMFlags(self getPMFlags() | flagTimeKnockback, knockbackTimeMs);
    }
}

// The entry speed along the portal's axis, at least 400, as the original computed it.
portalExitSpeed(velocity, angle)
{
    velocity = (abs(velocity[0]), abs(velocity[1]), abs(velocity[2]));

    // X
    if (angle[0] && !angle[1] && !angle[2])
    {
        speed = velocity[0];
    }
    // Y
    else if (!angle[0] && angle[1] && !angle[2])
    {
        speed = velocity[1];
    }
    // Z
    else if (!angle[0] && !angle[1] && angle[2])
    {
        speed = velocity[2];
    }
    // Tilted
    else
    {
        // Tilted X
        horizontalSpeed = velocity[0];
        // Tilted Y
        if (!angle[0] && angle[1] && angle[2])
        {
            horizontalSpeed = velocity[1];
        }
        speed = (horizontalSpeed + velocity[2]) / 2;
    }

    minimumSpeed = 400;
    if (speed < minimumSpeed)
    {
        speed = minimumSpeed;
    }
    return speed;
}

// Rotate the light beams on moving platforms
light_beam(light_beam)
{
	light_beam_detail = getEnt(light_beam.target, "targetname");

	rotate = 0;
	if(light_beam.script_noteworthy == "x")
		rotate = 1;

	for(;;)
	{
		if(!rotate)
		{
			light_beam        rotateRoll(360, 10);
			light_beam_detail rotateRoll(-360, 10);
		}

		else
		{
			light_beam        rotatePitch(360, 10);
			light_beam_detail rotatePitch(-360, 10);
		}

		wait 10;
	}
}

// Move platform along designated path
platform(platform)
{
	platform_model        = spawn("script_model", platform.origin);
	platform_model          setModel("portal_light_rail_platform");
	platform_model.angles = platform.angles;

	thread platform_energy(platform);

	platform playLoopSound("portal_platform_loop");

	platform_model linkTo(platform);

	path = [];

	for(targ = platform.target;(isDefined(targ) && targ != "");targ = getEnt(targ, "targetname").target)
		path[path.size] = getEnt(targ, "targetname");

	int = 1;
	for(i = 0;;i += int)
	{
		s = distance(platform.origin, path[i].origin)/80;

		if(s > 0)
			platform moveTo(path[i].origin, s, s/2.1, s/2.1);

		else
			s = 0.05;

		if((i == (path.size - 1) || (!i && int < 0)) && path[path.size - 1].origin != path[0].origin)
			int *= -1;

		else if(i == (path.size - 1) && path[path.size - 1].origin == path[0].origin)
			i = 0;

		x = 1;
		if(s == 0.05)
			x = 0;

		wait s + x; // Add delay
	}
}

// Energize platform
platform_energy(platform)
{
	for(;;)
	{
		playFX(level._effect["platform"], platform.origin);
		wait 0.05;
	}
}

// Move energy ball along designated path
energy(energy)
{
	trigger = spawn("trigger_radius", energy.origin, 0, 12, 12);

	model1 = spawn("script_model", energy.origin);
	model2 = spawn("script_model", energy.origin);
	model2.angles = (0, 180, 0);
	model1 setModel("portal_energy");
	model2 setModel("portal_energy");

	thread energy_rotate(energy, model1, model2);
	thread death(trigger);

	energy playLoopSound("portal_energy_loop");

	trigger enableLinkTo();
	trigger linkTo(energy);
	model1 linkTo(energy);
	model2 linkTo(energy);

	path = [];

	for(targ = energy.target;(isDefined(targ) && targ != "");targ = getEnt(targ, "targetname").target)
		path[path.size] = getEnt(targ, "targetname");

	int = 1;

	wait randomIntRange(1, 3); // Add delay to seperate Energy Ball paths

	for(i = 0;;i += int)
	{
		// Move energy ball through portals
		// The original read path[-1] when a ball turned back at its first point, which
		// stopped that ball with a script error; check the bounds first.
		nextIndex = i + int;
		if(nextIndex >= 0 && nextIndex < path.size && isSubStr(path[i].targetname, "portal") && isSubStr(path[nextIndex].targetname, "portal"))
		{
			i += int;
			energy.origin = path[i].origin;
		}

		s = distance(energy.origin, path[i].origin)/380;

		if(s > 0)
		{
			energy moveTo(path[i].origin, s);

			thread energy_hit(path[i], s);
		}

		else
			s = 0.05;

		if((i == (path.size - 1) || (!i && int < 0)) && path[path.size - 1].origin != path[0].origin)
			int *= -1;

		else if(i == (path.size - 1) && path[path.size - 1].origin == path[0].origin)
			i = 0;

		wait s + 0.0125; // Add delay to make it finish path properly
	}
}

energy_hit(hitPos, time)
{
	wait time;

	hitPos playSound("portal_energy_bounce");
}

// Rotate energy ball
energy_rotate(energy, model1, model2)
{
	x = 0;
	z = 0;

	for(int = 90;;)
	{
		if(x == 180)
			int = -90;
		else if(x == -180)
			int = 90;

		x += int;
		z += int;

		energy rotateTo((x, energy.angles[1], z), 0.25);

		wait 0.2;
	}
}

// Kill players that touch the trigger
death(trigger)
{
	for(;;)
	{
		trigger waittill("trigger", user);

		if(isDefined(user) && isPlayer(user) && isAlive(user))
			user suicide();
	}
}

// Offset a player's origin by a fixed world distance: a seamless portal that keeps
// the player's speed on purpose.
offset(trigger)
{
    a = getEnt(trigger.target, "targetname");
    b = getEnt(a.target, "targetname");

    offset_org = a.origin - b.origin;
    offset_ang = a.angles - b.angles;

    trigger2 = b;
    if (isDefined(b.target) && b.target != "")
    {
        trigger2 = getEnt(b.target, "targetname");
    }

    for (;;)
    {
        trigger waittill("trigger", user);

        if (!maps\mp\_opencj_map_players::canActivate(user) || !(user isTouching(trigger)))
        {
            continue;
        }

        user openCJ\mapBoost::cancel();
        user setOrigin(user getOrigin() - offset_org);
        user setPlayerAngles(user getPlayerAngles() - offset_ang);

        if (trigger2 != b)
        {
            while (isDefined(user) && user isTouching(trigger2))
            {
                wait 0.05;
            }
        }
    }
}

// Crush players
crush(trig)
{
	trigger[0] = trig;
	trigger[1] = getEnt(trigger[0].target, "targetname");
	trigger[2] = getEnt(trigger[1].target, "targetname");
	crush[0]   = getEnt(trigger[2].target, "targetname");
	crush[0].org = crush[0].origin;
	crush[1]   = getEnt(crush[0].target, "targetname");
	crush[1].org = crush[1].origin;
	crush[2]   = getEnt(crush[1].target, "targetname").origin;

	trigger[1] enableLinkTo();
	trigger[1] linkTo(crush[0]);
	trigger[2] enableLinkTo();
	trigger[2] linkTo(crush[1]);

	s = distance(crush[0].org, crush[2])/64;
	if(s < 0.05)
		s = 1;

	mobile = true;
	if(isDefined(crush[1].script_noteworthy) && crush[1].script_noteworthy == "immobile")
		mobile = false;

	entNum = trigger[0] getEntityNumber();
	thread crush_user_trigger(trigger, entNum);

	for(;;)
	{
		trigger[0].bloody = false;

		trigger[0] waittill("trigger" + entNum);

		crush[0] moveTo(crush[2], s/4, 0.05);
		if(mobile)
			crush[1] moveTo(crush[2], s/4, 0.05);

		wait s/4;

		crush[0] playSound("portal_metal_impact");
		if(mobile)
			crush[1] playSound("portal_metal_impact");

		wait 2.5;

		if(trigger[0].bloody)
		{
			playFX(level._effect["blood"], crush[2]);
			trigger[2] playSound("portal_human_crush");
		}

		crush[0] moveTo(crush[0].org, s, 0.15, 0.15);
		if(mobile)
			crush[1] moveTo(crush[1].org, s, 0.15, 0.15);

		wait s;
	}
}

// We need to get ALL entities that touch the trigger while the machine is crushing, or only the first user will die
crush_user_trigger(trigger, entNum)
{
    for (;;)
    {
        trigger[0] waittill("trigger", user);

        if (!maps\mp\_opencj_map_players::canActivate(user))
        {
            continue;
        }

        trigger[0] notify("trigger" + entNum);

        if (!isDefined(user.crushing))
        {
            thread crush_user(trigger, user);
        }
    }
}

crush_user(trigger, user)
{
	user.crushing = true;

	for(;user isTouching(trigger[0]) && isDefined(user) && isPlayer(user);)
	{
		if(user isTouching(trigger[1]) && user isTouching(trigger[2]) && isAlive(user))
		{
			user suicide();
			trigger[2] playSound("portal_human_crush");
			trigger[0].bloody = true;
			break;
		}

		wait 0.05;
	}

	if(isDefined(user) && isPlayer(user)) // Player may have disconnected
		user.crushing = undefined;
}

door_error(door)
{
    trigger = getEnt(door.target, "targetname");
    spark = getEnt(trigger.target, "targetname");
    doorKey = door getEntityNumber() + "";

    origin = door.origin;

    door_lit = spawn("script_model", door.origin);
    door_unlit = spawn("script_model", door.origin);
    door_lit setModel("portal_door_lit");
    door_unlit setModel("portal_door_unlit");
    door_lit linkTo(door);
    door_unlit linkTo(door);

    for (;;)
    {
        trigger waittill("trigger", user);

        if (!maps\mp\_opencj_map_players::canActivate(user))
        {
            continue;
        }

        if (!isDefined(user.madeDoorOpen))
        {
            user.madeDoorOpen = [];
        }

        // Each player sees the broken door try to open once; the door is shared,
        // so one attempt at a time.
        if (!isDefined(user.madeDoorOpen[doorKey]))
        {
            user.madeDoorOpen[doorKey] = true;

            door moveTo(origin + (0, 0, 24), 1, 0.5);
            wait 1;
            playFX(level._effect["spark"], spark.origin);
            spark playSound("portal_metal_stress");
            spark playSound("portal_spark");
            wait 0.125;
            door moveTo(origin, 0.25, 0.05);
            wait 0.24;
            door playSound("portal_metal_impact");
        }

        wait 5;
    }
}

// A shared door that opens for anyone at it and slams shut. The original also started
// the crusher check for its doorway, but that check failed with a script error on its
// missing middle trigger, so this door never killed anyone; it still does not.
door_noerror(door)
{
    trigger = getEnt(door.target, "targetname");
    crush = getEnt(trigger.target, "targetname");

    origin = door.origin;
    crush_org = crush.origin;

    door_lit = spawn("script_model", door.origin);
    door_unlit = spawn("script_model", door.origin);
    door_lit setModel("portal_door_lit");
    door_unlit setModel("portal_door_unlit");
    door_lit linkTo(door);
    door_unlit linkTo(door);

    for (;;)
    {
        trigger waittill("trigger", user);

        if (!maps\mp\_opencj_map_players::canActivate(user))
        {
            continue;
        }

        crush.origin -= (0, 0, 128);

        door moveTo(origin + (0, 0, 128), 2.3, 0.5);
        wait 0.7;
        door playSound("portal_metal_stress");
        wait 2.6;
        door moveTo(origin, 0.5, 0.05);
        wait 0.2;
        crush.origin = crush_org;
        wait 0.4;
        door playSound("portal_metal_impact");

        wait 3;
    }
}

phys_door(door)
{
	if(!(isDefined(door.script_noteworthy) && door.script_noteworthy != ""))
		return;

	inside_trig  = getEnt(door.target, "targetname");
	outside_trig = getEnt(inside_trig.target, "targetname");

	inside_trig  enableLinkTo();
	outside_trig enableLinkTo();

	inside_trig  linkTo(door);
	outside_trig linkTo(door);

	ang_to    = door.angles[1] + int(door.script_noteworthy);
	ang_start = -1*ang_to;

	thread phys_door_trig(door, inside_trig,  ang_to);
	thread phys_door_trig(door, outside_trig, ang_start);
}

phys_door_trig(door, trigger, angles)
{
	r = 15;

	for(;;)
	{
		trigger waittill("trigger");

		if((angles == -90 && !((door.angles[1] < 270 && door.angles[1] > 255) || (door.angles[1] < -100 && door.angles[1] > -120))) || (angles == 90 && !((door.angles[1] < 7 && door.angles[1] > -7) || (door.angles[1] < 367 && door.angles[1] > 357))))
			door rotateYaw(angles/r, 0.05);
	}
}

get_tnt(trigger)
{
    for (;;)
    {
        trigger waittill("trigger", user);

        if (!maps\mp\_opencj_map_players::canActivate(user))
        {
            continue;
        }

        if (!isDefined(user.has_tnt))
        {
            user.has_tnt = true;
            user playLocalSound("weap_pickup");

            user iPrintLn("^3Frame Charge ^7acquired");
        }
    }
}

// The frame charge blows the glass away for everyone, once. The original also killed
// every player within 200 units of it and forced the effects setting of every player
// within 500 units; now only the player who planted it can die in the blast.
exploding_glass(glass)
{
    debree = getEnt(glass.target, "targetname");
    tnt = getEnt(debree.target, "targetname");
    tnt_obj = getEnt(tnt.target, "targetname");
    trigger = getEnt(tnt_obj.target, "targetname");

    debree hide();
    tnt hide();

    planter = undefined;
    for (;;)
    {
        trigger waittill("trigger", user);

        if (!maps\mp\_opencj_map_players::canActivate(user))
        {
            continue;
        }

        if (isDefined(user.has_tnt))
        {
            planter = user;
            break;
        }

        user iPrintLn("You do not have a ^3Frame Charge");
    }

    planter iPrintLn("^3Frame Charge ^7set for ^310 ^7seconds");

    tnt playSound("detpack_plant");

    tnt show();
    tnt_obj delete();
    trigger delete();

    wait 0.5;

    tnt playLoopSound("bomb_tick");
    wait 10;
    tnt stopLoopSound();

    blastRadius = 200;
    if (isDefined(planter) && isAlive(planter) && distance(planter.origin, tnt.origin) <= blastRadius)
    {
        planter suicide();
    }

    playFXOnTag(level._effect["tnt_explode"], tnt, "polysurface153");
    tnt playSound("car_explode_close");

    wait 0.05;

    debree show();

    glass delete();
    tnt delete();
}

// Spawn turret
turret(point)
{
    turret = [];
    turret["ent"] = spawn("script_model", point.origin);
    turret["ent"].angles = point.angles + (0, 90, 0);
    turret["eye"] = spawn("script_model", point.origin);
    turret["eye"].angles = point.angles + (0, 90, 0);
    turret["ent"] setModel("portal_turret_inactive");
    turret["eye"] setModel("portal_turret_eye_active");
    turret["eye"] hide();
    turret["tag_flash"] = spawn("script_model", point.origin + (0, 0, 34.5));
    turret["tag_flash"].angles = point.angles;
    turret["tag_flash"].ang = point.angles;
    turret["tag_flash"] setModel("tag_flash");
    turret["ent"].targets = 0;

    turret["ent"].sweeping = false;

    // Turret may need to shoot at glass
    turret["ent"].forceShoot[0] = false;
    trigger = getEnt(point.target, "targetname");
    if (isDefined(trigger.target) && trigger.target != "")
    {
        turret["ent"].forceShoot[0] = true;
        turret["ent"].forceShoot[1] = getEnt(trigger.target, "targetname");
    }

    thread turret_laser(turret, trigger);

    for (;;)
    {
        trigger waittill("trigger", user);

        if (maps\mp\_opencj_map_players::canActivate(user) && !isTargeted(user))
        {
            thread turret_player(turret, user, trigger);
        }

        wait 0.05;
    }
}

isTargeted(player)
{
    return isDefined(player.targeted) && player.targeted;
}

// Attack a player for entering target zone. Only that player is hurt, also when
// another player stands in the line of fire.
turret_player(turret, player, trigger)
{
    player endon("disconnect");

    player.targeted = true;

    if (!turret["ent"].targets && !turret["ent"].sweeping)
    {
        turret["ent"] playSound("portal_turret_machine_active");
        turret["ent"] playSound("portal_turret_machine_deploy");
        turret_voice(turret, "deploy");
        turret["ent"] playLoopSound("portal_turret_loop");
        turret["eye"] show();

        wait 0.25;
    }

    level notify("turret_finished_sweep");

    turret["ent"].targets++;

    for (pos = player.origin; player isTouching(trigger); pos = player.origin)
    {
        // Turret cannot have accuracy of an aimbot
        attackPos = pos + (randomInt(15), randomInt(15), randomInt(15) + (eye(player) - pos)[2]);

        // At the glass the turret shoots at the player through it, without hurting them
        // unless the real shot gets through.
        forced = (turret["ent"].forceShoot[0] && player isTouching(turret["ent"].forceShoot[1]));
        aimed = forced;
        if (!forced)
        {
            trace = bulletTrace(turret["ent"].origin + (0, 0, 36), attackPos, true, turret["ent"]);
            aimed = isDefined(trace["entity"]) && trace["entity"] == player;
        }

        if (aimed && isAlive(player))
        {
            turret["ent"] playSound("portal_turret_shoot");
            playFXOnTag(level._effect["turret_shoot"], turret["tag_flash"], "tag_turret");

            trace = bulletTrace(turret["ent"].origin + (0, 0, 36), attackPos, true, turret["ent"]);

            if (!(isDefined(trace["entity"]) && trace["entity"] == player && isAlive(player)))
            {
                wait 0.05;
            }
            else
            {
                turretDamage = 10;
                player finishPlayerDamage(player, level, turretDamage, 0, "MOD_RIFLE_BULLET", "barrett_mp",
                                          trace["position"], trace["position"] - turret["eye"].origin, "head", 1);

                wait 0.05;

                playFX(level._effect["turret_shoot_human"], trace["position"]);
            }
        }

        wait 0.05;
    }

    turret["ent"].targets--;

    // Targets may be less than 0 because of an error
    if (turret["ent"].targets < 0)
    {
        turret["ent"].targets = 0;
    }

    player.targeted = false;

    // Do a final sweep for players
    if (!turret["ent"].targets && !turret["ent"].sweeping)
    {
        turret["ent"].sweeping = true;

        thread turret_sweep(turret);

        level waittill("turret_finished_sweep");

        if (turret["ent"].sweeping)
        {
            turret["ent"] playSound("portal_turret_machine_ping");
            turret["ent"].sweeping = false;
        }
    }
}

turret_sweep(turret)
{
	level endon("turret_finished_sweep");

	wait 2;

	turret_voice(turret, "autosearch");

	wait 3;

	turret["ent"] playSound("portal_turret_machine_retract");
	turret_voice(turret, "retire");
	turret["ent"] stopLoopSound();
	turret["eye"] hide();

	turret["ent"].sweeping = false;

	level notify("turret_finished_sweep");
}

// Point the turret's laser at the players it targets.
turret_laser(turret, trigger)
{
    for (;;)
    {
        while (!turret["ent"].targets)
        {
            wait 0.05;
        }

        thread turret_laser_tracer(turret);

        while (turret["ent"].targets)
        {
            players = getEntArray("player", "classname");
            for (i = 0; i < players.size; i++)
            {
                if (!isTargeted(players[i]))
                {
                    continue;
                }
                eye = eye(players[i]);

                force = (turret["ent"].forceShoot[0] && players[i] isTouching(turret["ent"].forceShoot[1]));
                if (force)
                {
                    trace["entity"] = players[i];
                    trace["position"] = eye;
                }
                else
                {
                    trace = bulletTrace(turret["ent"].origin + (0, 0, 36), eye, true, turret["ent"]);
                }

                if (isDefined(trace["entity"]) && trace["entity"] == players[i] && isAlive(players[i]))
                {
                    angles = vectorToAngles(eye - turret["tag_flash"].origin);

                    turret["tag_flash"].angles = angles;
                }
            }

            wait 0.05;
        }

        thread turret_laser_sweep(turret);
        thread turret_laser_targets(turret);

        level waittill("turret_laser_finished_sweep");

        wait 0.05;
    }
}

turret_laser_targets(turret)
{
	level endon("turret_laser_finished_sweep");

	for(;!turret["ent"].targets;)
		wait 0.05;

	level notify("turret_laser_finished_sweep");
}

turret_laser_sweep(turret)
{
	level endon("turret_laser_finished_sweep");

	turret["tag_flash"] rotateTo(turret["tag_flash"].ang, 0.125);
	wait 0.125;
	turret["tag_flash"] rotateRoll(15, 0.6, 0.4);
	turret["tag_flash"] rotateYaw(16, 0.5, 0.4);
	wait 0.35;
	turret["tag_flash"] rotateRoll(-30, 1.2, 0.8);
	turret["tag_flash"] rotateYaw(-34, 1, 0.8);
	wait 0.75;
	turret["tag_flash"] rotateRoll(30, 1.2, 0.8);
	turret["tag_flash"] rotateYaw(0.05, 0.05);
	wait 0.675;
	turret["tag_flash"] rotateRoll(0.05, 0.05);
	turret["tag_flash"] rotateYaw(34, 1, 0.8);
	wait 0.4;
	turret["tag_flash"] rotateRoll(30, 1.2, 0.8);
	turret["tag_flash"] rotateYaw(16, 0.8, 0.7);
	wait 0.8;
	turret["tag_flash"] rotateRoll(15, 0.6, 0.4);
	turret["tag_flash"] rotateYaw(16, 0.5, 0.4);
	wait 0.4;
	turret["tag_flash"] rotateRoll(-30, 1.2, 0.8);
	turret["tag_flash"] rotateYaw(-34, 1, 0.8);
	wait 0.4;
	turret["tag_flash"] rotateTo(turret["tag_flash"].ang, 0.125, 0.05, 0.05);
	wait 0.125;

	level notify("turret_laser_finished_sweep");
}

// Play the actual laser FX
turret_laser_tracer(turret)
{
	level endon("turret_laser_finished_sweep");

	for(;;)
	{
		playFXOnTag(level._effect["turret_laser"], turret["tag_flash"], "tag_turret");

		wait 0.05;
	}
}

// Sound alias didn't want to work - this plays the sound, as if comming from the entity
turret_voice(turret, sound)
{
    soundalias = "portal_turret_" + sound + "_";

    players = getEntArray("player", "classname");
    for (i = 0; i < players.size; i++)
    {
        distance = distance(players[i].origin, turret["ent"].origin);

        if (distance <= 1000)
        {
            // Adding 0.5 floor rounds it
            decay = 10 - int(distance * 0.009 + 0.5);

            players[i] playLocalSound(soundalias + decay);
        }
    }
}

// GLaDOS fires a rocket at each living player within 850 units of her. Each rocket
// only reaches the player it chases.
GLaDOS(point)
{
    // GLaDOS model is WAY too big for CoD4Radiant >.> Solution: Spawn it via script
    GLaDOS = spawn("script_model", point.origin);
    GLaDOS setModel("portal_glados_unlit");
    GLaDOS_lit = spawn("script_model", point.origin);
    GLaDOS_lit setModel("portal_glados_lit");

    rocketLauncher = getEnt(point.target, "targetname");

    attackRange = 850;
    for (;;)
    {
        wait 0.05;

        players = getEntArray("player", "classname");
        for (i = 0; i < players.size; i++)
        {
            player = players[i];
            if (!maps\mp\_opencj_map_players::canActivate(player))
            {
                continue;
            }
            if (distance2D(point.origin, player.origin) > attackRange)
            {
                continue;
            }
            if (!isDefined(player.rocketTarget) || !player.rocketTarget)
            {
                thread GLaDOS_rocket(point.origin, rocketLauncher, player);
            }
        }
    }
}

GLaDOS_rocket(point, rocketLauncher, player)
{
	player.rocketTarget = true;
	if(isDefined(player.finished))
		return;

	s = 500;
	flipTime = 500;
	pitch = 180 * (-2*randomInt(2) + 1);
	roll = 180 * (-2*randomInt(2) + 1);
	gain = 10;

	rocket = spawn("script_model", rocketLauncher.origin);
	rocket.angles = (270, 0, 0);
	rocket setModel("projectile_rpg7");

	origin = player.origin + (0, 0, 40);

	playFX(level._effect["rocket_launch"], rocketLauncher.origin);
	rocketLauncher playSound("weap_rpg_fire_plr");
	// If the player is not in sight, we want this to go up until we see him, rather than aiming it at him
	if(bulletTracePassed(rocket.origin + (0, 0, 100), origin, false, rocket))
		rocket rotateTo(vectorToAngles(player.origin + (0, 0, 40) - rocket.origin), 1, 0.05, 0.94);
	rocket moveTo(rocket.origin + (0, 0, 100), 1, 0.05, 0.94);
	wait 1;

	playFxOnTag(level._effect["rocket_trail"], rocket, "tag_fx");
	rocket playLoopSound("weap_rpg_loop");

	rocket.knifeDeath = false;
	rocket thread rocket_destroyed(player, point, s*1.75);

	startSpinTime = 0;
	lastSpinTime = 0;
	ns = 0;
	for(rocket.life = 0;rocket.knifeDeath || rocket.life < 10;rocket.life += 0.05)
	{
		wait 0.05;

		if(!rocket.knifeDeath)
		{
			trace = bulletTrace(rocket.origin, rocket.origin + (anglesToForward(rocket.angles)*9999), true, rocket)["position"];

			origin = trace;
			if(isDefined(player) && isPlayer(player) && bulletTracePassed(rocket.origin, player.origin + (0, 0, 40), false, rocket))
			{
				origin = player.origin + (0, 0, 40);
				rocket.angles = vectorToAngles(origin - rocket.origin);
			}

			rocket moveTo(origin, distance(rocket.origin, origin)/s);

			if(distance(rocket.origin, trace) <= 20)
				break;
		}

		else
		{
			if(!ns)
				ns = distance(player.origin, point)/s - 1;

			if(!startSpinTime)
				startSpinTime = getTime();

			if(!lastSpinTime)
				lastSpinTime = startSpinTime - flipTime/2;

			if(getTime() - startSpinTime >= ns*1000)
			{
				break;
			}

			if(getTime() - lastSpinTime >= flipTime/2)
			{
				lastSpinTime = getTime();
				rocket rotatePitch(pitch, flipTime/1000);
				rocket rotateYaw(roll, flipTime/1000);
				roll += (-2*(roll < 0) + 1)*gain;
			}
		}
	}

	self notify("rocket_destroyed");

	rocket stopLoopSound();
	rocket playSound("rocket_explode_metal");
	playFX(level._effect["rocket_explode"], rocket.origin);

	if(isDefined(player) && isPlayer(player) && distance(rocket.origin, player.origin) < 100 &&
	   bulletTracePassed(rocket.origin, player.origin, false, rocket))
	{
		player thread theEnd();
	}

	wait 0.05;

	rocket delete();

	wait 1;

	player.rocketTarget = false;
}

rocket_destroyed(owner, point, s)
{
	self endon("rocket_destroyed");

	wait 0.05;

	self setCanDamage(true);

	for(;;)
	{
		self waittill("damage", damage, other, direction_vec, P, type);

		if(type == "MOD_MELEE" && other == owner)
		{
			self.knifeDeath = true;
			self moveTo(point, distance(owner.origin, point)/s);
			break;
		}
	}
}

theEnd()
{
	self endon("disconnect");

	if(isDefined(self.finished))
	{
		self suicide();
		return;
	}

	self.finished = true;

	self.credBack = newClientHudElem(self);
	self.credBack.alignX = "center";
	self.credBack.alignY = "middle";
	self.credBack.horzAlign = "fullscreen";
	self.credBack.vertAlign = "fullscreen";
	self.credBack.x = 320;
	self.credBack.y = 240;
	self.credBack.alpha = 0;
	self.credBack.sort = 1;
	self.credBack.color = (0,0,0);
	self.credBack.hideWhenInMenu = false;
	self.credBack setShader("white", 640, 480);

	self.credBack fadeOverTime(2);
	self.credBack.alpha = 1;
	wait 2;

	self.credText = [];

	for(i = 0;i < level.cred.size;i++)
	{
		end = !level.cred[i][1];

		name = "";
		if(!i)
			name = self.name + ",";

		self.credText[level.cred[i][0]] = newClientHudElem(self);
		self.credText[level.cred[i][0]].alignX = "center";
		self.credText[level.cred[i][0]].alignY = "middle";
		self.credText[level.cred[i][0]].horzAlign = "fullscreen";
		self.credText[level.cred[i][0]].vertAlign = "fullscreen";
		self.credText[level.cred[i][0]].x = 320;
		self.credText[level.cred[i][0]].y = 500;
		self.credText[level.cred[i][0]].alpha = 1;
		self.credText[level.cred[i][0]].sort = 2;
		self.credText[level.cred[i][0]].fontscale = 1.4;
		self.credText[level.cred[i][0]].color = (1, 1, 1);
		self.credText[level.cred[i][0]].hideWhenInMenu = true;
		self.credText[level.cred[i][0]] setText(level.cred[i][0] + name);

		time = 12;
		dest = -20;
		if(end)
		{
			time = time/2;
			dest = 240;
		}

		self.credText[level.cred[i][0]] moveOverTime(time);
		self.credText[level.cred[i][0]].y = dest;
		if(!end)
			wait level.cred[i][1];

		else
			break;
	}

	wait 10;

	self.credText[level.cred[5][0]] fadeOverTime(5);
	self.credText[level.cred[5][0]].alpha = 0;
	wait 7;

	for(i = 0;i < self.credText.size;i++)
		self.credText[level.cred[i][0]] destroy();
	self.credBack destroy();
	self suicide();
}

// Tell the player how far and how fast they strafed across the gap.
gap(point)
{
    trigger = getEnt(point.target, "targetname");
    point = (point.origin[0], 0, 0);

    for (;;)
    {
        trigger waittill("trigger", user);

        if (!maps\mp\_opencj_map_players::canActivate(user) || isDefined(user.inGapTrig))
        {
            continue;
        }

        distance = distance((user.origin[0], 0, 0), point);
        velocity = user getVelocity()[0] * -1;
        velocity *= (velocity > 0);

        // Two decimals, as the original showed them. The original failed with a script
        // error on a whole distance, which has no decimal part.
        int = int(distance);
        parts = strTok(distance + "", ".");
        dec = "";
        if (parts.size > 1)
        {
            dec = "." + getSubStr(parts[1], 0, 2);
            if (dec.size == 2)
            {
                dec += "0";
            }
        }

        user iPrintLn("You've just strafed ^1" + int + dec + "^7 units at ^1" + int(velocity) + "^7 units per second");
        thread gap_user(trigger, user);
    }
}

gap_user(trigger, user)
{
	user.inGapTrig = true;

	for(;user isTouching(trigger);)
		wait 0.05;

	user.inGapTrig = undefined;
}

// Wait for connected players
onConnectedPlayer()
{
    for (;;)
    {
        level waittill("connected", player);

        player.portal = false;
        player.targeted = false;
    }
}

// Find and return the players eye
eye(player)
{
	eye = player.origin + (0, 0, 60);

	if(player getStance() == "crouch")
		eye = player.origin + (0, 0, 40);

	else if(player getStance() == "prone")
		eye = player.origin + (0, 0, 11);

	return eye;
}

// Return credits as array
getCredits()
{
	cred = [];
	cred[0] = "Congratulations :0";
	cred[1] = "you have completed Portal!:2";
	cred[2] = "Mapping and scripting by _DanTheMan_:1";
	cred[3] = "All music, models, and textures (c) Valve:2";
	cred[4] = "Thanks to Infinite, Cadster, and CoDJumper.com:2";
	cred[5] = "The End";

	for(c = 0;c < cred.size;c++)
	{
		cred[c] = strTok(cred[c], ":");
		if(cred[c].size > 1 && cred[c][1] != "")
			cred[c][1] = (int(cred[c][1])+1)/2.353;

		else
			cred[c][1] = 0;
	}

	return cred;
}

