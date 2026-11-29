main()
{
    maps\mp\_load::main();
    thread onPlayerConnect();
    thread easytp();
    thread easyplustp();
    thread intertp();
    thread hardtp();
    thread advtp();
    thread challtp();
    thread endtp();
    thread hardrigfix();
    thread advrigfix();

    visionSetNaked("mp_rift");
}

onPlayerConnect()
{
    for(;;)
    {
        level waittill("connected", player);
        player thread antihb();
    }
}

// Preserve the mapper's threshold, penalty and sampling cadence. History belongs
// to one uninterrupted visit to a restricted zone, never to a previous load.
antihb()
{
    self notify("rift_limiter_replaced");
    self endon("rift_limiter_replaced");
    self endon("disconnect");
    self.mapMovementReset = ::resetHalfBeatHistory;
    self resetHalfBeatHistory();
    triggers = getEntArray("trig_hb", "targetname");
    sampleSeconds = 0.1;
    for (;;)
    {
        self updateHalfBeatRestriction(triggers);
        wait sampleSeconds;
    }
}

resetHalfBeatHistory()
{
    self.riftMovementHistory = undefined;
}

// Read and apply the current sample without yielding or scheduling a later impulse.
updateHalfBeatRestriction(triggers)
{
    if (!maps\mp\_opencj_map_players::canActivate(self))
    {
        self resetHalfBeatHistory();
        return;
    }
    zone = undefined;
    for (i = 0; i < triggers.size; i++)
    {
        if (isDefined(triggers[i]) && self isTouching(triggers[i]))
        {
            zone = triggers[i];
            break;
        }
    }
    if (!isDefined(zone))
    {
        self resetHalfBeatHistory();
        return;
    }
    velocity = self getVelocity();
    grounded = self isOnGround();
    history = self.riftMovementHistory;
    if (!isDefined(history) || !isDefined(history.zone) || history.zone != zone)
    {
        history = spawnStruct();
        history.zone = zone;
        history.velocity = velocity;
        if (grounded)
        {
            history.lastGroundMs = getTime();
        }
        self.riftMovementHistory = history;
        return;
    }
    if (grounded)
    {
        history.lastGroundMs = getTime();
    }
    // Diagonal/forward input remains allowed exactly as in the original limiter.
    pureSideInput = (self moveLeftButtonPressed() || self moveRightButtonPressed())
                   && !(self moveLeftButtonPressed() && self moveRightButtonPressed())
                   && !self forwardButtonPressed() && !self backButtonPressed();
    sidewaysSpeedThreshold = 215;
    speedPenalty = 25;
    recentJumpWindowMs = 1000;
    recentGroundContact = isDefined(history.lastGroundMs)
                          && getTime() - history.lastGroundMs <= recentJumpWindowMs;
    xSpeed = abs(velocity[0]);
    ySpeed = abs(velocity[1]);
    previousXSpeed = abs(history.velocity[0]);
    previousYSpeed = abs(history.velocity[1]);
    acceleratingPastThreshold = (xSpeed > sidewaysSpeedThreshold && xSpeed > previousXSpeed)
                               || (ySpeed > sidewaysSpeedThreshold && ySpeed > previousYSpeed);
    if (pureSideInput && !grounded && (acceleratingPastThreshold || recentGroundContact))
    {
        adjustedX = velocity[0];
        adjustedY = velocity[1];
        if (xSpeed > previousXSpeed)
        {
            adjustedX -= speedPenalty;
            if (velocity[0] < 0)
            {
                adjustedX = velocity[0] + speedPenalty;
            }
        }
        if (ySpeed > previousYSpeed)
        {
            adjustedY -= speedPenalty;
            if (velocity[1] < 0)
            {
                adjustedY = velocity[1] + speedPenalty;
            }
        }
        self setVelocity((adjustedX, adjustedY, velocity[2]));
    }
    history.velocity = velocity;
}

easytp()
{
    trigger = getEnt("easy_tp", "targetname");
    destination = getEnt("easy_origin", "targetname");
    if (!isDefined(trigger) || !isDefined(destination))
    {
        return;
    }
    trigger maps\mp\_opencj_map_players::transporter(0.5, false, undefined, destination);
}

easyplustp()
{
    trigger = getEnt("easyplustp", "targetname");
    destination = getEnt("easyplus_origin", "targetname");
    if (!isDefined(trigger) || !isDefined(destination))
    {
        return;
    }
    trigger maps\mp\_opencj_map_players::transporter(0.5, false, undefined, destination);
}

intertp()
{
    trigger = getEnt("inter_tp", "targetname");
    destination = getEnt("inter_origin", "targetname");
    if (!isDefined(trigger) || !isDefined(destination))
    {
        return;
    }
    trigger maps\mp\_opencj_map_players::transporter(0.5, false, undefined, destination);
}

hardtp()
{
    trigger = getEnt("hard_tp", "targetname");
    destination = getEnt("hard_origin", "targetname");
    if (!isDefined(trigger) || !isDefined(destination))
    {
        return;
    }
    trigger maps\mp\_opencj_map_players::transporter(0.5, false, undefined, destination);
}

advtp()
{
    trigger = getEnt("adv_tp", "targetname");
    destination = getEnt("adv_origin", "targetname");
    if (!isDefined(trigger) || !isDefined(destination))
    {
        return;
    }
    trigger maps\mp\_opencj_map_players::transporter(0.5, false, undefined, destination);
}

challtp()
{
    trigger = getEnt("chall_tp", "targetname");
    destination = getEnt("chall_origin", "targetname");
    if (!isDefined(trigger) || !isDefined(destination))
    {
        return;
    }
    trigger maps\mp\_opencj_map_players::transporter(0.5, false, undefined, destination);
}

endtp()
{
    triggers = [];
    triggers[0] = getEnt("ez_endtp", "targetname");
    triggers[1] = getEnt("int_endtp", "targetname");
    triggers[2] = getEnt("hard_endtp", "targetname");
    triggers[3] = getEnt("adv_endtp", "targetname");
    triggers[4] = getEnt("chall_endtp", "targetname");
    triggers[5] = getEnt("ezplus_endtp", "targetname");

    end_origin = getEnt("end_origin", "targetname");

    for(i = 0; i < triggers.size; i++)
    {
        triggers[i] thread teleportPlayer(end_origin);
    }
}

teleportPlayer(destination)
{
    if (!isDefined(self) || !isDefined(destination))
    {
        return;
    }
    maps\mp\_opencj_map_players::transporter(0.5, false, undefined, destination);
}

hardrigfix()
{
    bounce = getEnt("hardbouncerigfix", "targetname");
    bounce rotatePitch(180, 0.26, 0.15, 0.1);
}

advrigfix()
{
    bounce = getEnt("advrigfix", "targetname");
    bounce rotatePitch(180, 0.26, 0.15, 0.1);
}
