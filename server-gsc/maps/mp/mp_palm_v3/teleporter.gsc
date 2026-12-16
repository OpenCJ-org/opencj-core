main()
{
	entrances = GetEntArray("entrance", "targetname");
    for(i = 0; i < entrances.size; i++) {
        entrances[i] thread teleport();
	}
}

teleport()
{
    if (!isDefined(self.script_noteworthy))
    {
        return;
    }
    route = self.script_noteworthy;
    destination = getEnt(route + "_start", "targetname");
    if (!isDefined(destination))
    {
        return;
    }
    if (route == "challenge")
    {
        thread challenge_flicker(self);
    }
    for (;;)
    {
        self waittill("trigger", player);
        if (self ocj\map::ocjTeleportPlayer(player, destination, ocj\map::ocjTeleportOptions(0.1, false, undefined)))
        {
            if (isDefined(level.routes[route]))
            {
                player iPrintLnBold("^7You entered ^2" + level.routes[route] + "^7!");
            }
            self playSoundToPlayer("teleport_exit", player);
            // The burst is shared world FX. Keep its old global allocation rate,
            // independently of how many players can use the teleport.
            if (!isDefined(self.nextEffectMs) || getTime() >= self.nextEffectMs)
            {
                self.nextEffectMs = getTime() + 100;
                thread teleport_effect(destination.origin);
            }
        }
    }
}

challenge_flicker(trigger)
{
	object = GetEnt("challenge_teleport", "targetname");

	trigger PlayLoopSound("teleport_hum");

	position = getEnt("challenge_teleport_light", "targetname");
    if (!isDefined(object) || !isDefined(position))
    {
        return;
    }
    effect = spawnFX(level._effect["green_light"], position.origin,
                     anglesToForward(position.angles), anglesToUp(position.angles));
    wait 0.25;
    triggerFX(effect);

	while(true) {
		wait(RandomFloatRange(0.20,0.40));
		object hide();
		effect hide();
		trigger StopLoopSound();
		wait(RandomFloatRange(0.10, 1.00));
		object show();
		effect show();
		trigger PlayLoopSound("teleport_hum");
	}
}

teleport_effect(origin)
{
	effect = SpawnFX(level._effect[ "teleport_particles" ], origin);
	wait(0.1);
	TriggerFX(effect);
	wait(2);
	effect delete();
}
