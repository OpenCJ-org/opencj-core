// mp_mario by _DanTheMan_: the zone mechanics. OpenCJ cleanup of the original script:
// - the Bullet Bill pickup no longer hands out the Bullet Bill launcher; it says
//   "You found the secret!" to the finder instead;
// - the Bullet Bill chase in the danger zone, which never worked (its model is not
//   precached, so it stopped with a script error), is not started: it would have shaken
//   everyone near the blast and set g_knockback for the whole server;
// - the koopa shell ride keeps its tuning in constants instead of server-wide dvars, no
//   longer prints debug numbers to everyone, gives the shell back when no cockpit is
//   free, and ends at a position load or any other OpenCJ travel boundary;
// - the end flag scene no longer freezes controls, and a travel boundary ends it
//   without moving the player back afterwards;
// - the debug print while holding a bob-omb and the unused power star scene are removed;
// - handlers ignore anything that is not an active player.
maps_setup()
{
    level.paintZone = [];
    paintZone = getEntArray("paintZone", "targetname");

    for(i = 0;i < paintZone.size;i++)
    {
        level.paintZone[paintZone[i].script_noteworthy]["origin"] = paintZone[i].origin;
        level.paintZone[paintZone[i].script_noteworthy]["angles"] = paintZone[i].angles;
        paintZone[i] delete();
    }

    thread fishtank();
    thread trapdoor();

    thread qBlocks();
    thread breakableBox();
    thread bobomb();
    thread bulletBill();
    thread flag_pull();
}

// only run scripts when players have a need for them
player_detect(player_detector)
{
    if (isDefined(player_detector) && isDefined(player_detector.active))
    {
        // this trigger already detects players
        return;
    }

    for (;;)
    {
        player_detector.active = false;

        player_detector waittill("trigger", user);
        if (!maps\mp\_opencj_map_players::canActivate(user))
        {
            continue;
        }

        player_detector.active = true;
        player_detector notify("player_detected");

        while (isDefined(user) && user isTouching(player_detector))
        {
            wait 2;
        }
    }
}

// codes unique to a map go after here

// 1st floor castle fish tanks
fishtank(fish, player_detector)
{
    if(!isDefined(fish))
    {
        player_detector = getEnt("fish_player_detect", "targetname");
        thread player_detect(player_detector);

        fish = getEntArray("fish_tank", "targetname");
        for(i = 0;i < fish.size;i++)
            thread fishtank(fish[i], player_detector);

        wait 0.05;

        for(i = 0;i < fish.size;i += int(fish.size/4))
            getEnt(fish[i].target, "targetname") delete();

        return;
    }

    start = fish.origin;
    forward = anglesToForward(getEnt(fish.target, "targetname").angles)*randomIntRange(50, 116);
    time = randomIntRange(30, 41)/10;

    for(;;)
    {
        if(!player_detector.active)
            player_detector waittill("player_detected");

        fish moveTo(start + forward, time, 0.35, 0.35);
        wait time - 0.35;
        fish rotateYaw(180, 0.7);
        wait 0.25;

        fish moveTo(start, time, 0.35, 0.35);
        wait time - 0.35;
        fish rotateYaw(180, 0.7);
        wait 0.25;
    }
}

// 1st floor castle boss room trap door, shared by everyone in the room
trapdoor()
{
    trigger = getEnt("trapdoor", "targetname");
    door_l = getEnt(trigger.target, "targetname");
    door_r = getEnt(door_l.target, "targetname");

    door_l.origin = (-1345.3, 1516.62, 184);
    door_r.origin = (-1163.92, 1697.64, 184);

    // the entire room is at a 45 degree angle; doing it this way will fix the rotatePitch
    door_l.angles = (0, 45, 0);
    door_r.angles = (0, 45, 0);

    for (;;)
    {
        trigger waittill("trigger", user);
        if (!maps\mp\_opencj_map_players::canActivate(user))
        {
            continue;
        }

        // player saved in the door; let him fall through
        if (user isTouching(door_l) || user isTouching(door_r))
        {
            door_l notSolid();
            door_r notSolid();
            wait 1;
            door_l solid();
            door_r solid();
        }

        door_l rotatePitch(-10, 0.25, 0.05, 0.08);
        door_r rotatePitch(10, 0.25, 0.05, 0.08);
        door_l waittill("rotatedone");

        door_l rotatePitch(100, 0.8, 0.2);
        door_r rotatePitch(-100, 0.8, 0.2);
        door_l waittill("rotatedone");

        door_l rotatePitch(-90, 0.6, 0.05, 0.125);
        door_r rotatePitch(90, 0.6, 0.05, 0.125);
        door_l waittill("rotatedone");

        door_l.angles = (0, 45, 0);
        door_r.angles = (0, 45, 0);
    }
}

qBlocks(qBlock, player_detector)
{
    if(!isDefined(qBlock))
    {
        qBlock = getEntArray("qBlock", "targetname");
        for(i = 0;i < qBlock.size;i++)
        {
            qBlock[i].dark = getEnt(qBlock[i].target, "targetname");
            qBlock[i].med = getEnt(qBlock[i].dark.target, "targetname");
            qBlock[i].dark hide();
            qBlock[i].med hide();

            thread qBlocks(qBlock[i]);
        }
        return;
    }

    state = 0;
    for(;;)
    {
        wait 0.1;

        if(!state)
        {
            state = 1;
            qBlock hide();
            qBlock.med show();
        }
        else if(state == 1)
        {
            state = 2;
            qBlock.med hide();
            qBlock.dark show();
        }
        else
        {
            state = 0;
            qBlock.dark hide();
            qBlock show();
        }
    }
}

// BREAKABLE BOX

breakableBox(box)
{
    level.cockpits = getEntArray("cockpit", "targetname");

    if (!isDefined(box))
    {
        box = getEntArray("box", "targetname");
        for (i = 0; i < box.size; i++)
        {
            thread breakableBox(box[i]);
        }
        return;
    }

    tag_origin = getEnt(box.target, "targetname");
    tag_origin.angles = (0, 90, 0);
    trigger = getEnt(tag_origin.target, "targetname");

    color = box.script_noteworthy;

    for (;;)
    {
        trigger waittill("trigger", user);
        if (!maps\mp\_opencj_map_players::canActivate(user))
        {
            continue;
        }

        tag_origin playSound("m_box_explode");

        drop = spawn("script_model", tag_origin.origin);
        drop setModel("tag_origin");
        switch (color)
        {
            case "yellow":
                playFX(level.boxYellowFX, tag_origin.origin);
                playFXOnTag(level.boxYellowSideFX, tag_origin, "tag_origin");
                box hide();
                wait 0.3;

                playFXOnTag(level.drop_shellFX, drop, "tag_origin");
                wait 1.45;
                drop setModel("m_koopa_shell");
                wait 0.05;
                break;
        }
        // The original left the dropped shell behind when nobody could ride it, one more
        // entity per hit. Only a ride keeps it now, and the ride deletes it.
        rideStarted = false;
        if (maps\mp\_opencj_map_players::canActivate(user) && !isDefined(user.ridingShell))
        {
            rideStarted = user startKoopaShell(drop);
        }
        if (!rideStarted)
        {
            drop delete();
        }
        wait 2;
        box show();
    }
}

// KOOPA SHELL

// Puts the player into a free cockpit to ride the shell. Returns false when every
// cockpit is in use; the original then failed with a script error.
startKoopaShell(shell)
{
    cockpit = undefined;
    for (i = 0; i < level.cockpits.size; i++)
    {
        if (!isDefined(level.cockpits[i].inUse))
        {
            cockpit = level.cockpits[i];
            break;
        }
    }
    if (!isDefined(cockpit))
    {
        return false;
    }

    // The ride's end at a travel boundary needs the map's reset registered.
    self maps\mp\mp_mario::preparePlayer();
    cockpit.inUse = true;
    cockpit.vel = (0, 0, 0);
    cockpit.start = cockpit.origin;

    ride = spawnStruct();
    ride.cockpit = cockpit;
    ride.shell = shell;
    self.marioShellRide = ride;
    self.ridingShell = true;

    self thread koopa_shell(ride);
    return true;
}

// The ride as the mapper left it, unfinished: it has no way out of its own. A position
// load or any other OpenCJ travel boundary ends it (endKoopaShell, through
// maps\mp\mp_mario::cancelTravel).
koopa_shell(ride)
{
    self endon("disconnect");
    self endon("mario_travel_cancelled");

    cockpit = ride.cockpit;
    shell = ride.shell;

    self setOrigin(cockpit.origin - (0, 0, 1));
    wait 0.05;

    shell.origin = cockpit.origin - (0, 0, 26);
    shell.angles = self.angles;
    playFXOnTag(level.shellTrailFX, shell, "tag_fx");

    // The original set these as server dvars (velrate, maxspeed, decelrate).
    velocityRate = 20;
    maxSpeed = 400;
    decelerationRate = 80;

    for (;;)
    {
        if (self.origin != cockpit.origin)
        {
            offset = self.origin - cockpit.origin;
            cockpit.vel += (offset[0] * velocityRate, offset[1] * velocityRate, 0);

            if (cockpit.vel[0] > maxSpeed)
            {
                cockpit.vel = (maxSpeed, cockpit.vel[1], cockpit.vel[2]);
            }
            else if (cockpit.vel[0] < -1 * maxSpeed)
            {
                cockpit.vel = (-1 * maxSpeed, cockpit.vel[1], cockpit.vel[2]);
            }
            if (cockpit.vel[1] > maxSpeed)
            {
                cockpit.vel = (cockpit.vel[0], maxSpeed, cockpit.vel[2]);
            }
            else if (cockpit.vel[1] < -1 * maxSpeed)
            {
                cockpit.vel = (cockpit.vel[0], -1 * maxSpeed, cockpit.vel[2]);
            }

            self setOrigin(cockpit.origin - (0, 0, 1));
        }
        else
        {
            length = length((cockpit.vel[0], cockpit.vel[1], 0));
            ratio = length / maxSpeed;
            if (length > 0)
            {
                velFracX = maxSpeed * (cockpit.vel[0] / length);
                velFracY = maxSpeed * (cockpit.vel[1] / length);
                if (ratio > 0.502)
                {
                    cockpit.vel -= (velFracX, velFracY, 0) / decelerationRate;
                }
                else if (ratio < 0.49)
                {
                    cockpit.vel += (velFracX, velFracY, 0) / decelerationRate;
                }
                else if (ratio != 0.5)
                {
                    cockpit.vel = (velFracX, velFracY, 0) / 2 + (0, 0, cockpit.vel[2]);
                }
            }
        }

        target = cockpit.origin + cockpit.vel;
        dest = playerPhysicsTrace(cockpit.origin, target);
        dist1 = distance(cockpit.origin, target);
        dist2 = distance(cockpit.origin, dest);
        if (dist2 > 0)
        {
            time = dist2 / dist1;
            cockpit moveTo(dest, time);
            shell moveTo(dest - (0, 0, 26), time);
            shell rotateTo(vectorToAngles(cockpit.vel), 0.1);
        }

        wait 0.05;
    }
}

// Ends the player's shell ride, if any: deletes the shell and frees the cockpit.
endKoopaShell()
{
    ride = self.marioShellRide;
    if (!isDefined(ride))
    {
        return;
    }
    self.marioShellRide = undefined;
    self.ridingShell = undefined;
    ride.shell delete();
    ride.cockpit.origin = ride.cockpit.start;
    ride.cockpit.inUse = undefined;
}

// BOB-OMB

bobomb(origin, angles)
{
    if(!isDefined(origin))
    {
        bobombs = getEntArray("bobomb", "targetname");
        for(i = 0;i < bobombs.size;i++)
            thread bobomb(bobombs[i].origin, bobombs[i].angles);
        return;
    }

    origin += (0, 0, 14.5);

    body = spawn("script_model", origin);
    body setModel("m_bobomb_body");
    body.angles = angles;
    body.startOrigin = origin;
    body.startAngles = angles;
    body.speed = 25;
    body.bob = 20;
    body.rotamt = 45;
    body.currentZ = 0;
    body.zScale = 1;
    body.normal = (0, 0, 0);
    body.following = undefined;
    body.pickedUp = undefined;
    body.thrown = false;
    clip = spawn("trigger_radius", origin + (0, 0, 6), 0, 11, 18);
    clip enableLinkTo();
    clip linkTo(body);
    trigger = spawn("trigger_radius", origin + (0, 0, 6), 0, 160, 60);
    trigger enableLinkTo();
    trigger linkTo(body);
    leftfoot = spawn("script_model", origin);
    leftfoot setModel("m_bobomb_leftfoot");
    leftfoot.angles = angles;
    leftfoot.rotamt = 50;
    leftfoot.rotback = 25;
    leftfoot.rotspeed = 0.6;
    leftfoot.currentZ = 0;
    rightfoot = spawn("script_model", origin);
    rightfoot setModel("m_bobomb_rightfoot");
    rightfoot.angles = angles;

    thread bobomb_move(body, leftfoot, rightfoot);
    thread bobomb_rotateBody(body, leftfoot);
    thread bobomb_rotateFeet(body, leftfoot, rightfoot);
    thread bobomb_clip(body, clip);
    thread bobomb_trigger(body, leftfoot, rightfoot, trigger);
    thread bobomb_explosion(body, leftfoot, rightfoot, clip, trigger);
}

bobomb_move(body, leftfoot, rightfoot)
{
    body endon("explosion");

    dest = undefined;
    for(;;)
    {
        if(isDefined(body.following))
        {
            body.rotamt = (vectorToAngles(body.following.origin - body.origin)[1]- (body.angles[1] + 90));
            if(body.rotamt >= 360)
                body.rotamt -= 360;
            else if(body.rotamt <= -180)
                body.rotamt += 360;
            body.rotamt /= leftfoot.rotspeed;
        }

        if(!isDefined(body.pickedUp) && !body.thrown)
        {
            dir = anglesToForward((0, body.angles[1] + 90, 0));
            point1 = body.origin + (0, 0, 10);
            point3 =  body.origin + dir*12 - (0, 0, 10);
            trace = bulletTrace(point1, point3, true, body);

            body.normal = bulletTrace(point3 + (0, 0, 16), point3 - (0, 0, 25), false, body)["normal"];
            groundNormalZ = bulletTrace(body.origin - (0, 0, 14), body.origin - (0, 0, 15), false, body)["normal"][2];

            if(groundNormalZ == -1)
            {
                dest = bulletTrace(trace["position"], trace["position"] - (0, 0, 100), true, body)["position"] + (0, 0, 10);
                // don't let it go any higher
                if(dest[2] > body.origin[2])
                    dest = body.origin;
            }
            else
                dest = trace["position"] + (0, 0, 10);

            if(!groundNormalZ)
                dest += (0, 0, 1);

            // if slant is walkable, angle the bobomb up the slant to the degree that he is facing it
            if(body.normal[2] > 0.45)
            {
                body.currentZ = 90*(1 - body.normal[2]);
                leftfoot.currentZ = body.currentZ;
                a = body.angles[1] + 90;
                if(a >= 360)
                    a -= 360;
                b = vectorToAngles(body.normal)[1];
                c = b - a;
                if(c < 0)
                    c += 360;
                if(c > 180)
                    c = 360 - c;

                body.zScale = c/90 - 1;
            }
            else if(dest[2] > body.origin[2] && groundNormalZ != 0)
                dest = body.origin;

            time = distance(body.origin, dest)/body.speed;
            if(body.normal[2] <= 0.45)
            {
                time /= 3;
                dest = (dest - body.origin)/(3, 3, 1) + body.origin;
            }
            if((!isDefined(trace["entity"]) || !isPlayer(trace["entity"])) && time > 0)
            {
                body moveTo(dest, time);
                leftfoot moveTo(dest, time);
                rightfoot moveTo(dest, time);
            }
        }
        else if(!body.thrown)
        {
            vector = capsuleCollisionTrace(body.pickedUp maps\mp\mp_mario::eye(), body.pickedUp getPlayerAngles(), 80, 11, 18, body);
            body.origin = vector;
            leftfoot.origin = vector;
            rightfoot.origin = vector;
        }

        wait 0.05;
    }
}

bobomb_rotateBody(body, leftfoot)
{
    body endon("explosion");

    body.angles -= (body.bob/2, 0, 0);
    for(;;)
    {
        body.angles = (body.bob/-2, body.angles[1], body.currentZ*body.zScale);
        body rotateVelocity((body.bob/leftfoot.rotspeed, body.rotamt, 0), leftfoot.rotspeed);
        body waitForZ(leftfoot.rotspeed);

        body.angles = (body.bob/2, body.angles[1], body.currentZ*body.zScale);
        body rotateVelocity((-1*body.bob/leftfoot.rotspeed, body.rotamt, 0), leftfoot.rotspeed);
        body waitForZ(leftfoot.rotspeed);
    }
}

bobomb_rotateFeet(body, leftfoot, rightfoot)
{
    body endon("explosion");

    for(;;)
    {
        leftfoot.rotspeed = 0.55 - (body.speed - 25)/240;
        leftfoot.rotback = 25;
        leftfoot.rotamt = 60;

        leftfoot.angles = (0, body.angles[1], body.angles[2] + leftfoot.rotamt - leftfoot.rotback + leftfoot.currentZ*body.zScale);
        rightfoot.angles = (0, body.angles[1], body.angles[2] - leftfoot.rotback + leftfoot.currentZ*body.zScale);

        leftfoot rotateVelocity((0, body.rotamt, -1*leftfoot.rotamt/leftfoot.rotspeed), leftfoot.rotspeed);
        rightfoot rotateVelocity((0, body.rotamt, leftfoot.rotamt/leftfoot.rotspeed), leftfoot.rotspeed);
        leftfoot waitForZ(leftfoot.rotspeed);

        leftfoot.angles = (0, body.angles[1], body.angles[2] - leftfoot.rotback + leftfoot.currentZ*body.zScale);
        rightfoot.angles = (0, body.angles[1], body.angles[2] + leftfoot.rotamt - leftfoot.rotback + leftfoot.currentZ*body.zScale);

        leftfoot rotateVelocity((0, body.rotamt, leftfoot.rotamt/leftfoot.rotspeed), leftfoot.rotspeed);
        rightfoot rotateVelocity((0, body.rotamt, -1*leftfoot.rotamt/leftfoot.rotspeed), leftfoot.rotspeed);
        leftfoot waitForZ(leftfoot.rotspeed);
    }
}

// Nudges a player who walks into the bob-omb out of it; the original comment says this
// keeps players from getting stuck, as a solid clip would.
bobomb_clip(body, clip)
{
    body endon("explosion");

    pushDistance = 12;
    for (;;)
    {
        clip waittill("trigger", user);
        if (!maps\mp\_opencj_map_players::canActivate(user))
        {
            continue;
        }
        separation = distance(user.origin, clip.origin);
        if (separation == 0)
        {
            continue;
        }
        awayDirection = (user.origin - clip.origin) / separation;
        pushEnd = user.origin + (awayDirection[0] * pushDistance, awayDirection[1] * pushDistance, 0);
        user setOrigin(playerPhysicsTrace(user.origin, pushEnd));
    }
}

bobomb_trigger(body, leftfoot, rightfoot, trigger)
{
    body endon("explosion");

    for (;;)
    {
        trigger waittill("trigger", user);
        if (!maps\mp\_opencj_map_players::canActivate(user))
        {
            continue;
        }
        if (!isDefined(body.pickedUp))
        {
            if (!isDefined(body.following))
            {
                // make sure the bobomb is looking in the general direction of the user
                dist1 = distance(body.origin, user.origin);
                dist2 = distance(body.origin + anglesToForward(body.angles + (0, 90, 0))*dist1, user.origin);
                if ((!dist1 || dist2/dist1 < 0.67) && user getTotalVelocity() > 0)
                {
                    body.following = user;
                    body.speed = 110;
                    thread bobomb_countdown(body);
                }
            }
            if (user useButtonPressed())
            {
                dist1 = distance(user.origin, body.origin);
                dist2 = distance(user.origin + anglesToForward(user.angles)*dist1, body.origin);
                if (dist1 < 80 && (!dist1 || dist2/dist1 < 0.67))
                {
                    body.following = user;
                    body.pickedUp = user;
                    body.thrown = false;
                    thread bobomb_beingHeld(user, leftfoot, rightfoot, body);
                    thread bobomb_countdown(body);
                }
            }
        }
    }
}

getTotalVelocity()
{
    vel = self getVelocity();
    return abs(vel[0]) + abs(vel[1]) + abs(vel[2]);
}

bobomb_beingHeld(user, leftfoot, rightfoot, body)
{
    body endon("explosion");

    while (isDefined(user) && user useButtonPressed())
    {
        wait 0.05;
    }
    while (isDefined(user) && !user useButtonPressed())
    {
        wait 0.05;
    }

    if (isDefined(user))
    {
        thread bobomb_thrown(user, leftfoot, rightfoot, body);
    }

    wait 0.5;
    // if we don't wait, the player may instantly pick up the bobomb again out of the air
    body.pickedUp = undefined;
}

bobomb_thrown(user, leftfoot, rightfoot, body)
{
    body endon("explosion");

    body.thrown = true;

    vel = user getVelocity()*1.45;
    body moveGravity(vel, 2);
    leftfoot moveGravity(vel, 4.9);
    rightfoot moveGravity(vel, 4.9);

    org1 = body.origin;
    for(;;)
    {
        org2 = org1;
        org1 = body.origin;
        org3 = org1 + (org1 - org2)*1.5;
        if(!bulletTracePassed(org1, org3, true, body))
        {
            body.origin = body.origin;
            leftfoot.origin = leftfoot.origin;
            rightfoot.origin = rightfoot.origin;

            body notify("impact");
            body notify("explosion");
        }
        wait 0.05;
    }
}

bobomb_countdown(body)
{
    if(isDefined(body.countdown))
        return;
    body.countdown = true;

    body endon("impact");
    playFXOnTag(level.bombTrailFX, body, "tag_origin");
    wait 55;
    body notify("explosion");
}

bobomb_explosion(body, leftfoot, rightfoot, clip, trigger)
{
    for(;;)
    {
        body waittill("explosion");

        playFXOnTag(level.bombResizeFX, body, "tag_origin");
        wait 0.25;
        playFX(level.explosionRealFX, body.origin + (0, 0, 10));

        body hide();
        leftfoot hide();
        rightfoot hide();

        body.origin = body.startOrigin;
        body.angles = body.startAngles;
        body.speed = 25;
        body.bob = 20;
        body.rotamt = 45;
        body.currentZ = 0;
        body.zScale = 1;
        body.normal = (0, 0, 0);
        body.following = undefined;
        body.pickedUp = undefined;
        body.thrown = false;
        body.countdown = undefined;
        leftfoot.origin = body.startOrigin;
        leftfoot.angles = body.startAngles;
        leftfoot.rotamt = 50;
        leftfoot.rotback = 25;
        leftfoot.rotspeed = 0.6;
        leftfoot.currentZ = 0;
        rightfoot.origin = body.startOrigin;
        rightfoot.angles = body.startAngles;

        wait 3;

        // wait for players to not be looking

        body show();
        leftfoot show();
        rightfoot show();

        thread bobomb_move(body, leftfoot, rightfoot);
        thread bobomb_rotateBody(body, leftfoot);
        thread bobomb_rotateFeet(body, leftfoot, rightfoot);
        thread bobomb_clip(body, clip);
        thread bobomb_trigger(body, leftfoot, rightfoot, trigger);
    }
}

waitForZ(time)
{
    oldz = self.currentZ;
    wait 0.05;
    for(i = 0;oldZ == self.currentZ && i/20 < time;i++)
        wait 0.05;
}

// BULLET BILL

// The danger zone in front of the three Bullet Bill launchers. The original chased a
// player in the zone with a Bullet Bill, but that never worked: the Bullet Bill model
// (m_bulletbill) is not precached, so the chase stopped with a script error right after
// its warning sound. That dead chase is not started; the pickup behind the zone stays.
bulletBill()
{
    danger_zone = getEnt("danger_zone", "targetname");
    bulletBill_get = getEnt(danger_zone.target, "targetname");
    bulletBill_getOBJ = getEnt(bulletBill_get.target, "targetname");

    bulletBill_get thread bulletBill_get(bulletBill_getOBJ, bulletBill_get);
}
bulletBill_get(obj, trigger)
{
    obj hide();

    for (;;)
    {
        trigger waittill("trigger", user);
        if (!maps\mp\_opencj_map_players::canActivate(user))
        {
            continue;
        }
        if (!isDefined(user.marioFoundBulletBill) && !isDefined(user.marioViewingBulletBill))
        {
            user thread bulletBill_getOBJ(obj, trigger);
        }
    }
}

// Shows the Bullet Bill to the touching player, who takes it with Use. The original
// then gave the Bullet Bill launcher in place of the RPG on every spawn, and its chase
// spared the finder.
bulletBill_getOBJ(obj, trigger)
{
    self endon("disconnect");

    self.marioViewingBulletBill = true;
    obj showToPlayer(self);

    while (isPlayer(self) && self isTouching(trigger) && !isDefined(self.marioFoundBulletBill))
    {
        if (self useButtonPressed())
        {
            self playLocalSound("weap_pickup");
            self.marioFoundBulletBill = true;
            self iPrintLnBold("You found the secret!");
        }
        wait 0.05;
    }

    obj hide();
    self.marioViewingBulletBill = undefined;
}

// END FLAG

// The flag at the end of the classic course. One player at a time watches the flag
// come down; the flag and its camera are shared, the scene is that player's own.
flag_pull()
{
    flag = getEnt("flag_pull", "targetname");
    pole = getEnt(flag.target, "targetname");
    camera = getEnt(pole.target, "targetname");

    start = flag.origin;
    end = start - (0, 0, 266);

    for (;;)
    {
        pole waittill("trigger", user);
        if (!maps\mp\_opencj_map_players::canActivate(user))
        {
            continue;
        }

        user maps\mp\mp_mario::preparePlayer();
        user maps\mp\mp_mario_music::music_stop();

        // doFlag always ends in endFlagView, which sends this: at the end of the scene,
        // or from maps\mp\mp_mario::cancelTravel, which OpenCJ also calls when the player
        // dies, spectates or leaves. There is no yield before this wait.
        user thread doFlag(flag, camera, end);
        level waittill("mario_flag_released");

        wait 0.75;

        wait 6;

        if (isDefined(user))
        {
            user thread maps\mp\mp_mario_music::music_playMusic();
        }

        flag moveTo(start, 1.3);
        flag waittill("movedone");
    }
}

doFlag(flag, camera, end)
{
    self endon("disconnect");
    self endon("mario_travel_cancelled");

    scene = spawnStruct();
    scene.camera = camera;
    scene.cameraStart = camera.origin;
    scene.origin = self.origin;
    scene.angles = self.angles;
    // The clone stands in for the player at the pole. clonePlayer crashes the server for
    // a player without a body model, so such a player gets no clone.
    if (self.model != "")
    {
        scene.clone = self clonePlayer(1);
    }
    scene.solid = spawn("trigger_radius", self.origin - (0, 0, 12), 0, 16, 84);
    // keep the clone stuck in the sky
    scene.solid setContents(1);
    self.marioFlag = scene;

    wait 0.05;

    // The original froze the player's controls here; the links below hold the player.
    self setClientDvar("cg_gun_x", -50);
    self setClientDvar("cg_thirdPerson", false);
    self disableWeapons();

    self hide();
    self thread watch_entity(flag, "flag_done");
    self floatTo(flag, camera, 600);
    self linkTo(camera);

    wait 0.75;

    camera linkTo(flag);

    self playLocalSound("m_classic_fin");
    flag moveTo(end, 1.3);

    wait 1.75;

    self endFlagView();
    self setOriginAndAngles(scene.origin, scene.angles);
}

// Ends the player's flag scene, if any, and gives the flag to the next player. It does
// not move the player: the scene's own end puts them back at the pole.
endFlagView()
{
    scene = self.marioFlag;
    if (!isDefined(scene))
    {
        return;
    }
    self.marioFlag = undefined;
    self notify("flag_done");

    self unlink();
    if (isDefined(scene.mover))
    {
        scene.mover delete();
    }
    self show();
    self enableWeapons();
    self setClientDvar("cg_gun_x", 0);

    scene.camera unlink();
    scene.camera.origin = scene.cameraStart;
    if (isDefined(scene.clone))
    {
        scene.clone delete();
    }
    scene.solid delete();

    level notify("mario_flag_released");
}

watch_entity(entity, end)
{
    self endon("disconnect");
    self endon(end);

    for (;;)
    {
        self setPlayerAngles(vectorToAngles((0, 0, -76) + entity.origin - self.origin));
        wait 0.05;
    }
}

// Glides the player from the flag towards the camera on a mover, which the flag scene
// owns so that endFlagView can delete it if the scene ends early.
floatTo(start, entity, speed)
{
    distance = distance(self.origin, entity.origin);

    fixedOrg = (entity.origin - (entity.origin - (start.origin - (0, 0, 76)))/3);

    // put the player a little out of his head, so we dont see the inside of our body
    self setOrigin(start.origin - (start.origin - (entity.origin - (0, 0, 76)))/7);

    move = spawn("script_origin", self.origin);
    self.marioFlag.mover = move;
    self linkTo(move);

    time = distance/speed;
    move moveTo(fixedOrg, time, time/4, time/4);
    wait time - 0.1;

    self unlink();
    move delete();
    self.marioFlag.mover = undefined;
}

capsuleCollisionTrace(start, angles, distance, colSize, height, ignore_ent)
{

    forward = anglestoforward( angles );
    end = start + forward*( distance + colSize);

    if(!isDefined(height))
        height = colSize;

    r = 16; //player radius
    h = 15; //height above start: player height-eye (actual number would be 12)

    trace = bullettrace( start, end, false, ignore_ent );


    if( trace["fraction"] == 1 )    //no wall interfering
        return start + forward*distance - forward*colSize;


    q = trace["position"];


    u = trace["normal"];
    a = vectordot( u, (start-q) ) - colSize;


    wall_angles = vectortoangles( u*-1 );
    dir = sign( normalize_angle( angles[1] - wall_angles[1] ) );


    v = vectorprod( (0,0,1), u );
    w = vectorprod( u, v );

    c = vectordot( (q-start), w );

    touchingplayer = ( a <= (r+colSize) && c < h );

    if( touchingplayer )
        b = sqrt( (r+colSize)*(r+colSize) - a*a );
    else
        b = abs(vectordot( q - start, v ));


    updatedpos = start - u*a - b*v*dir + w*c;

    t = physicstrace( updatedpos + u, updatedpos - v*dir*colSize + u );

    //check if another wall is interfering at updatedpos
    if( (updatedpos - v*dir*colSize + u) != t )
    {
        if( touchingplayer )
            updatedpos = start - u*a + b*v*dir + w*c ;  //switch to other side if player is in way
        else
            updatedpos = t + v*dir*colSize - u; //move away from second wall
    }

    return updatedpos;
}
sign(x)
{
    if (x >= 0)
        return 1;
    return -1;
}
normalize_angle(angle)
{
    while(abs(angle) > 180)
        angle += 360 * sign(angle)*-1;
    return angle;
}
vectorprod(vec1, vec2)
{
    return ((vec1[1]*vec2[2]-vec1[2]*vec2[1]), (vec1[2]*vec2[0]-vec1[0]*vec2[2]), (vec1[0]*vec2[1]-vec1[1]*vec2[0]));
}
