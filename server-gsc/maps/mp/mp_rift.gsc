// mp_rift. OpenCJ cleanup: the anti-halfbeat zones (trig_hb) are removed, because
// OpenCJ detects halfbeat itself.
main()
{
    maps\mp\_load::main();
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
