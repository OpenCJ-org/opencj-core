// mp_aphex by Noxe. OpenCJ cleanup of the original map script:
// - the forced client graphics settings (specular maps and their colour scale) are removed;
//   decals stay on through ocjDecals, for players whose decal setting is Map;
// - the "Map by Noxe" credit 35 seconds after spawning, repeated every 20 minutes,
//   now ends each finish message instead;
// - teleports, the bhop pad hint and finish messages only reach the player who touches them.
main()
{
    ocj\map::ocjSpecular(true); // The original forced specular on.
    ocj\map::ocjDecals(true);
    level._effect["effect_1"] = loadfx("misc/water_level_edge");
    level._effect["effect_2"] = loadfx("impacts/water_splash_bodydump");

    maps\mp\_load::main();

    thread waterEdge((10995.77, 5673.09, 401.56), (1, 0, 0));
    thread waterEdge((10493.80, 5688.10, 401.60), (1, 0, 0));
    thread waterEdge((10744.80, 5690.10, 401.60), (1, 0, 0));
    splashSeconds = 5;
    maps\mp\_fx::loopfx("effect_2", (10787.27, 6058.94, 9.79), splashSeconds, (10787.27, 6058.94, 109.79));

    // The waterfall loop plays three times over itself on purpose: that is how loud the mapper made it.
    waterfall = (10752, 5664, 402.5);
    ambientSound(waterfall, "mp_aphex_waterfall");
    ambientSound(waterfall, "mp_aphex_waterfall");
    ambientSound(waterfall, "mp_aphex_waterfall");
    ambientSound(waterfall, "mp_aphex_birds");
    ambientSound((10952, 5664, 402.5), "mp_aphex_birds");

    // The original scripts waited 0.1 seconds after each teleport.
    teleportCooldownSeconds = 0.1;
    ocj\map::ocjTeleporters("enter", ocj\map::ocjTeleportOptions(teleportCooldownSeconds, false, undefined));

    // The original showed this hint once per life; OpenCJ players rarely die, so use a cooldown.
    bhopHintSeconds = 30;
    ocj\map::ocjMessageZones("bhop_trigger", "^2Bhop on pad", bhopHintSeconds);

    thread finishMessage("easy_finish", "Easy");
    thread finishMessage("inter_finish", "Inter");
    thread finishMessage("hard_finish", "Hard");
}

// Each player hears the applause and sees their own finish message once per connection.
// OpenCJ already announces finishes to everyone.
finishMessage(targetName, routeName)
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
        if (!isDefined(player.aphexFinished))
        {
            player.aphexFinished = [];
        }
        if (isDefined(player.aphexFinished[targetName]))
        {
            continue;
        }
        player.aphexFinished[targetName] = true;
        player iPrintLnBold("^7You finished the ^2" + routeName + " ^7route! Map by ^5Noxe");
        player playLocalSound("applause");
    }
}

waterEdge(origin, flowDirection)
{
    fx = spawnFx(level._effect["effect_1"], origin, (0, 0, 1), flowDirection);
    repeatSeconds = 5;
    for (;;)
    {
        triggerFx(fx);
        wait repeatSeconds;
    }
}

ambientSound(origin, alias)
{
    speaker = spawn("script_origin", origin);
    speaker playLoopSound(alias);
}
