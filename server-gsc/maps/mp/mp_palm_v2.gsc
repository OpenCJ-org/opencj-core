// mp_palm_v2 by Furi. OpenCJ cleanup of the original map script:
// - the welcome on the start platform and the credits shown after spawning are removed;
//   the testers' thanks moved to the end room, and the Easy route's FPS note is shown
//   when the player takes the Easy teleport;
// - finish, roof and end-room messages reach only the player who touches them, once
//   per connection; the crude jokes of the end and secret rooms stay removed;
// - teleports use the shared helper instead of the map's own _teleport script: they act
//   only while the player touches them, without the 0.1 second delay;
// - the music menu, which changed the music for every player, stays removed.
main()
{
    maps\mp\_load::main();

    game["allies"] = "marines";
    game["axis"] = "opfor";
    game["attackers"] = "axis";
    game["defenders"] = "allies";
    game["allies_soldiertype"] = "desert";
    game["axis_soldiertype"] = "desert";

    setdvar("r_specularcolorscale", "9");

    setdvar("r_glowbloomintensity0", ".25");
    setdvar("r_glowbloomintensity1", ".25");
    setdvar("r_glowskybleedintensity0", ".3");
    setdvar("compassmaxrange", "1800");
    setdvar("jump_slowdownEnable", "0");
    setdvar("bg_falldamagemaxheight", "9999");
    setdvar("bg_falldamageminheight", "9998");

    teleports();
    messages();
}

teleports()
{
    // The original waited 0.1 seconds before and after each teleport.
    cooldownSeconds = 0.1;
    easyRouteNote = "Easy will require 250-125 FPS";
    triggers = getEntArray("enter", "targetname");
    for (i = 0; i < triggers.size; i++)
    {
        message = undefined;
        if (isDefined(triggers[i].target) && triggers[i].target == "easy")
        {
            message = easyRouteNote;
        }
        triggers[i] thread maps\mp\_opencj_map_players::transporter(cooldownSeconds, false, message);
    }
}

messages()
{
    credit = "Map created by ^1Furi";
    thread showOnce("msgfinishedeasy", textLines(" you finished ^2Easy Way!", credit), true);
    thread showOnce("msginter", textLines(" you finished ^4Inter Way!", credit), true);
    thread showOnce("msghardfinish", textLines(" has finished ^1Hard Way!", credit), true);
    thread showOnce("msgeasyroof", textLines(" you landed on ^2Easy ^7roof!"), true);
    thread showOnce("msginterroof", textLines(" you landed on ^4Inter ^7roof!"), true);
    thread showOnce("msghardroof", textLines(" has landed on ^1Hard ^7roof!"), true);

    // The end room, reached from the finishes.
    thread showOnce("msgpro", textLines(" is ^4Pro^7!"), true);
    thanks = "Thanks to Wez, V!RuS, Sycotic, Thee and Bone for Testing and Mapping help!";
    thread showOnce("msgthanks", textLines("Hope you ^1Enjoyed ^7mp_palm_v2!", thanks), false);
}

textLines(first, second)
{
    lines = [];
    lines[0] = first;
    if (isDefined(second))
    {
        lines[1] = second;
    }
    return lines;
}

// Shows the lines once per connection to the player who reaches the trigger. When
// startsWithName is true, the first line follows the player's name.
showOnce(triggerName, lines, startsWithName)
{
    trigger = getEnt(triggerName, "targetname");
    if (!isDefined(trigger))
    {
        return;
    }
    for (;;)
    {
        trigger waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player))
        {
            continue;
        }
        if (!isDefined(player.palmMessagesShown))
        {
            player.palmMessagesShown = [];
        }
        if (isDefined(player.palmMessagesShown[triggerName]))
        {
            continue;
        }
        player.palmMessagesShown[triggerName] = true;
        for (i = 0; i < lines.size; i++)
        {
            line = lines[i];
            if (i == 0 && startsWithName)
            {
                line = player.name + line;
            }
            player iPrintLnBold(line);
        }
    }
}
