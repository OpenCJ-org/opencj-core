// mp_brony by NoobAim. OpenCJ cleanup of the original map script:
// - finish, end-room credit and secret room messages only reach the player who touches
//   them, still once per connection, instead of every player;
// - the insane route hint no longer shares its once-only flag with the easy finish;
// - the gold Desert Eagle, M40A3 and R700 pickups in the end and secret rooms are removed;
// - teleports happen on contact through the shared helper instead of after a delay.
main()
{
    maps\mp\_load::main();

    game["allies"] = "marines";
    game["axis"] = "opfor";
    game["attackers"] = "allies";
    game["defenders"] = "axis";
    game["allies_soldiertype"] = "desert";
    game["axis_soldiertype"] = "desert";

    setdvar("r_specularcolorscale", "1");

    setdvar("r_glowbloomintensity0", ".1");
    setdvar("r_glowbloomintensity1", ".1");
    setdvar("r_glowskybleedintensity0", ".1");
    setdvar("compassmaxrange", "1900");

    setdvar("r_specularcolorscale", "1.86");

    // The original waited 0.1 seconds before and after each teleport.
    teleportCooldownSeconds = 0.1;
    ocj\map::ocjTeleporters("teleport", ocj\map::ocjTeleportOptions(teleportCooldownSeconds, false, undefined));

    messages = [];
    // Easy, inter and hard end rooms: the finish, then the mapper credit and thanks.
    messages["text1easy"] = "You landed on Easy roof, Nice Job!!";
    messages["text2easy"] = "Map made by: ^2NoobAim";
    messages["text3easy"] = "Thanks to: Silver Surfer, pcbouncer and WeZ for the mapping help.";
    messages["text4easy"] = "Thanks to:^0[Ninja]^5Aura^1<3,PipaDK,pcbouncer and Silver Surfer for testing.";
    messages["text1inter"] = "You landed on Inter roof, Nice Job!!";
    messages["text2inter"] = "Map made by: ^2NoobAim";
    messages["text3inter"] = "Thanks to: Silver Surfer, pcbouncer and WeZ for the mapping help.";
    messages["text4inter"] = "Thanks to:^0[Ninja]^5Aura^1<3,PipaDK,pcbouncer and Silver Surfer for testing.";
    messages["text1hard"] = "You finished the hard way, Great Job!!";
    messages["text2hard"] = "Map made by: ^2NoobAim";
    messages["text3hard"] = "Thanks to: Silver Surfer, pcbouncer and WeZ for the mapping help.";
    messages["text4hard"] = "Thanks to:^0[Ninja]^5Aura^1<3,PipaDK,pcbouncer and Silver Surfer for testing.";
    messages["text5hard"] = "Map contains over 2000 lights O.O";
    messages["text6hard"] = "Hard way looks Fugly.";
    // The insane route: its start hint and its finish.
    messages["insaneintro"] = "All jumps are no RPG, good luck. U will need it.";
    messages["textinsane"] = "You beat the map. (Clap Clap).";
    // The [Ninja]Aura secret room.
    messages["auratext1"] = "[Ninja]Aura<3 was here.";
    messages["auratext2"] = "Aura is all around u.";
    messages["auratext3"] = "Aura is a good friend.";
    messages["auratext4"] = "U found the [Ninja]Aura<3 secret, Amazing.";

    triggerNames = getArrayKeys(messages);
    for (i = 0; i < triggerNames.size; i++)
    {
        thread messageOnce(triggerNames[i], messages[triggerNames[i]]);
    }
}

// Each player sees the message the first time they touch the trigger in a connection,
// as in the original script, and nobody else sees it.
messageOnce(targetName, message)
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
        if (!isDefined(player.bronyMessagesSeen))
        {
            player.bronyMessagesSeen = [];
        }
        if (isDefined(player.bronyMessagesSeen[targetName]))
        {
            continue;
        }
        player.bronyMessagesSeen[targetName] = true;
        player iPrintLnBold(message);
    }
}
