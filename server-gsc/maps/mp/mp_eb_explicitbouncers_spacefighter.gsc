// The spacefighters of mp_eb_explicitbouncers, from the map's maps/mp/_spacefighter.gsc
// (spacefighter by Kylee and Insane). OpenCJ keeps the flight for the pilot alone:
// - the cannons are removed: they damaged other players near the shot (through
//   level.players) and other fighters;
// - other players can no longer damage a fighter, shoot it down or get the pilot's kill;
// - the fighter health bar and the cannon crosshair are removed with the damage and the
//   cannons they showed; their materials were never precached on OpenCJ either;
// - the team change guard is removed, as OpenCJ has no team choice;
// - a crash no longer shakes the screens of other players near the wreck;
// - a crash ends the flight and kills the pilot as the original intended; the pilot gets
//   their OpenCJ model back instead of the stock team model the original asked for;
// - boarding pauses the run like noclip, and a position load or any other OpenCJ travel
//   boundary ends the flight and gives the pilot back their model, weapons and own camera.
#include maps\mp\_utility;

main()
{
    triggers = getEntArray("spacefighter_trig", "targetname");
    for (i = 0; i < triggers.size; i++)
    {
        triggers[i] thread waitForPilot();
    }
}

// Each spacefighter takes one pilot at a time.
waitForPilot()
{
    fighter = getEnt(self.target, "targetname");
    if (!isDefined(fighter))
    {
        return;
    }
    fighter.isSpaceFighter = true;
    fighter thread preFlight();

    for (;;)
    {
        self waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player))
        {
            continue;
        }
        if (fighter.hasPilot || isDefined(player.isPiloting))
        {
            continue;
        }
        if (isDefined(player.pers["isBot"]) || player getStance() == "prone")
        {
            continue;
        }
        fighter.hasPilot = true;
        fighter.owner = player;
        player.isPiloting = true;
        player thread pilotFighter(fighter);
    }
}

preFlight()
{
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
    self setOrigin(fighter.origin + vector_scale(anglesToForward(fighter.angles), 10) + (0, 0, 100));
    self setPlayerAngles(fighter.angles);
    self linkTo(fighter);
    self setClientDvar("cg_thirdperson", 1);
    self setClientDvar("cg_thirdpersonrange", "700");
    wait 0.05;

    self iPrintLnBold("You are piloting a ^6Fighter");
    self iPrintLnBold("Read the ^6lower left^7 for instructions");
    self iPrintLn("Hold ^6F ^7for speed boost");
    self iPrintLn("Spacefighter coded and created by ^6Kylee ^7and ^6Insane");

    fighter thread fighterFX();
    fighter thread monitorEngineSound();
    fighter thread monitorPilot();
    fighter thread monitorCollision();

    for (;;)
    {
        wait 0.05;
        if (!isDefined(self))
        {
            return;
        }
        self thread angleFighter(fighter);
        self thread moveFighter(fighter);
    }
}

fighterFX()
{
    self endon("end_fighter");

    for (;;)
    {
        wait 0.1;
        if (self.owner useButtonPressed())
        {
            playFxOnTag(level.fx_spacefighter_contrail, self, "tag_right_wingtip");
            playFxOnTag(level.fx_spacefighter_contrail, self, "tag_left_wingtip");
        }
        // The original named an effect the map never loaded; this is the afterburner it loads.
        playFxOnTag(level.fx_spacefighter_burner, self, "tag_engine_right");
        playFxOnTag(level.fx_spacefighter_burner, self, "tag_engine_left");
    }
}

monitorEngineSound()
{
    self endon("end_fighter");

    self playLoopSound("spacefighter_engine_low");
    self.isLowSound = true;
    for (;;)
    {
        wait 0.05;
        if (isDefined(self.owner) && self.owner useButtonPressed() && self.isLowSound)
        {
            self stopLoopSound();
            self playLoopSound("spacefighter_engine_high");
            self.isLowSound = false;
        }
        if (isDefined(self.owner) && !self.owner useButtonPressed() && !self.isLowSound)
        {
            self stopLoopSound();
            self playLoopSound("spacefighter_engine_low");
            self.isLowSound = true;
        }
    }
}

angleFighter(fighter)
{
    // Holding the frag button lets the pilot look around without steering.
    if (self fragButtonPressed())
    {
        self.isViewingFighter = true;
        return;
    }
    if (isDefined(self.isViewingFighter))
    {
        self.isViewingFighter = undefined;
        self setPlayerAngles(fighter.angles);
        return;
    }
    angles = self getPlayerAngles();
    if (angles != fighter.angles)
    {
        fighter rotateTo(angles, 0.15, 0.05, 0.05);
    }
}

moveFighter(fighter)
{
    forward = vector_scale(anglesToForward(fighter.angles), 300);
    boostedForward = vector_scale(anglesToForward(fighter.angles), 650);
    if (self useButtonPressed())
    {
        fighter moveTo(fighter.origin + boostedForward, 0.15);
    }
    else
    {
        fighter moveTo(fighter.origin + forward, 0.15);
    }
}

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

// A fighter whose nose, wings or engines touch the world crashes.
monitorCollision()
{
    self endon("end_fighter");

    wait 0.5;
    tags = strTok("tag_engine_right tag_left_wingtip tag_right_wingtip tag_engine_left", " ");
    for (;;)
    {
        wait 0.05;
        for (i = 0; i < tags.size; i++)
        {
            trace = bulletTrace(self getTagOrigin("tag_origin"), self getTagOrigin(tags[i]), false, self);
            if (trace["fraction"] != 1 && trace["surfacetype"] != "default")
            {
                thread endFighter(self);
            }
        }
    }
}

// Flying is not running: like noclip, boarding pauses the player's run, and a position
// load back to a save from before the flight resumes it. OpenCJ ends the flight at every
// travel boundary (position loads, spawning, spectating, death, noclip, demos and editor
// travel) through mapMovementReset.
startFlight(fighter)
{
    self.pilotedFighter = fighter;
    self openCJ\cheating::setCheating(true);
    self.mapMovementReset = ::endFlightAtTravel;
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

// Give the pilot back their model, weapons and own camera.
endFlight()
{
    self.mapMovementReset = undefined;
    if (!isDefined(self.isPiloting))
    {
        return;
    }
    self notify("end_fighter");
    self.isPiloting = undefined;
    self.pilotedFighter = undefined;
    self unlink();
    self enableWeapons();
    self openCJ\playerModels::setPlayerModel();
    self openCJ\camera::apply();
}

// A crash, or a pilot who left: the fighter explodes and goes back to its hangar. A
// crash kills the pilot, as in the original; the flight ends first, so the death finds
// no flight left to end.
endFighter(fighter)
{
    pilot = fighter.owner;
    fighter notify("end_fighter");
    fighter.owner = undefined;
    if (isDefined(pilot) && isDefined(pilot.isPiloting))
    {
        pilot endFlight();
        pilot suicide();
    }
    fighter thread explodeFighter();
    fighter returnToHangar();
}

// The fighter goes back to where it was parked and takes the next pilot.
returnToHangar()
{
    self notify("end_fighter");
    self.owner = undefined;
    self hide();
    wait 0.05;

    self.origin = self.originalOrigin;
    self.angles = self.originalAngles;
    wait 0.05;

    self show();
    self thread preFlight();
}

explodeFighter()
{
    self stopLoopSound();
    playFx(level.fx_spacefighter_explosion, self.origin);
    self playSound("explo_metal_rand");
}


