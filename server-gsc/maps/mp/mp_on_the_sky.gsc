// mp_on_the_sky by Skazy. OpenCJ cleanup of the original map scripts (mp_on_the_sky.gsc,
// textscripts1.gsc and the sixteen _teleport*.gsc files, which this file replaces):
// - the welcome, credit and tester messages shown ten seconds after touching the spawn
//   area are removed; the credits and tester thanks now follow each finish message;
// - finish messages only reach the player who finished, once per connection;
// - teleports move the touching player at once instead of after 0.1 seconds.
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

    // The original scripts waited 0.1 seconds after each teleport.
    teleportCooldownSeconds = 0.1;
    teleportNames = strTok("enter enter_2 enter_3 enter_4 enter_5 enter_6 enter_7 enter_8 enter_9 " +
        "enter_10 enter_11 enter_12 enter_13 enter_14 enter_easy125 enter_easy333", " ");
    for (i = 0; i < teleportNames.size; i++)
    {
        ocj\map::ocjTeleporters(teleportNames[i], ocj\map::ocjTeleportOptions(teleportCooldownSeconds, false, undefined));
    }

    creditForBounces = "^4M^7ap ^4m^7ade by ^1Sk^7a^2zy^7, ^4S^7pecial ^4t^7hanks ^4to ^1Ru^7leZ^2zzz^7";
    thread finishMessage("end333", "^2Easy^1333 way!", creditForBounces);
    thread finishMessage("end125", "^2Easy^4125 way!", creditForBounces);
    thread finishMessage("endinter", "^4Intermediate way!",
        "^4M^7ap ^4m^7ade by ^1Sk^7a^2zy^7, ^4Intermediate ^1way ^4m^7ade ^4by^7: ^1Ru^7leZ^2zzz^7");
    thread finishMessage("endhard", "^1Hard way!",
        creditForBounces + " ^4F^7or ^4M^7aking ^4B^7ounces ^4as w^7ell");
    thread finishMessage("endadv", "^1Advanced way!",
        "^4M^7ap ^4m^7ade by ^1Sk^7a^2zy^7, ^4S^7pecial ^4t^7hanks ^4to ^1Ru^7leZ^2zzz");
}

// OpenCJ already announces finishes to everyone; the map tells only the finishing player.
finishMessage(triggerName, routeName, credit)
{
    trigger = getEnt(triggerName, "targetname");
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
        if (!isDefined(player.skyFinished))
        {
            player.skyFinished = [];
        }
        if (isDefined(player.skyFinished[triggerName]))
        {
            continue;
        }
        player.skyFinished[triggerName] = true;
        player iPrintLnBold("^4C^7ongrats^7, ^4you^7'^4ve ^4f^7inished " + routeName);
        player iPrintLnBold(credit);
        player iPrintLn("Also Thanks to: ke^1V.^7 , ^1lethal^7be^4ast^7, ^2F^7u^3ri^7, ^1Noob^7A^4im^7, " +
            "^1Dut^7ch^4Noob^7 and ^1St^7ag^4ox ");
        player iPrintLn("Tested by: ^1Sk^7a^2zy^7, ^1Ru^7leZ^2zzz^7, ke^1V.^7, ^1B^7i^2rd^7, ^7We^1ed");
    }
}
