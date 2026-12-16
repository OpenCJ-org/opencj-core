// mp_eb_xmas by ROTANT & TrikX (Explicit Bouncers seasonal map). OpenCJ cleanup of the
// original map script:
// - the admin zone teleport for listed GUIDs and the GUID exceptions of the two death rooms
//   and of the slenderman room are removed; everyone dies there, as every other player did;
// - the forced film tweak graphics settings sent to every connecting player are removed;
// - the seven weapon vending machines no longer give weapons;
// - the four player model switches after the finish (Price, Al-Asad, Zakhaev, pilot) are
//   removed: OpenCJ owns player models and shop skins; their triggers stay silent;
// - the welcome lines at spawn and the "Map By ROTANT & TrikX" HUD are removed; the
//   creator credit ends the finish messages, the end-room pads keep the other credits;
// - the Xfire contacts and the website pad in the end room are silent;
// - finish messages and credit pads reach only the player
//   who touched them, finishes once per connection, pads with a cooldown per player;
// - the letter keyboard keeps a text per player and shows it only to that player:
//   the original showed every player's typing to everyone when Enter was shot;
// - the earthquake machine shakes only the player who started it, with a cooldown per player;
// - teleports move only a player touching the trigger, at once, with a cooldown per player;
// - each player shoots the combination to the end room in their own order: another
//   player's shots no longer count, and a position load starts the order again.
main()
{
    maps\mp\mp_eb_xmas_fx::main();
    maps\createfx\mp_eb_xmas_fx::main();
    maps\mp\_load::main();
    maps\mp\_door::main();

    // Slenderman blinds his victim with the stock flashbang effect. Stock game modes
    // precache it; OpenCJ does not, and the effect fails without it.
    precacheShellShock("flashbang");

    music = getEnt("xmas", "targetname");
    if (isDefined(music))
    {
        music playLoopSound("xmas");
    }

    game["allies"] = "sas";
    game["axis"] = "russian";
    game["attackers"] = "allies";
    game["defenders"] = "axis";
    game["allies_soldiertype"] = "woodland";
    game["axis_soldiertype"] = "woodland";

    setdvar("r_specularcolorscale", "1");
    setdvar("r_glowbloomintensity0", ".25");
    setdvar("r_glowbloomintensity1", ".25");
    setdvar("r_glowskybleedintensity0", ".3");
    setdvar("compassmaxrange", "1800");

    // The original teleporter waited 0.1 seconds before and after each teleport.
    teleportCooldownSeconds = 0.1;
    maps\mp\_opencj_map_players::teleports("enter", teleportCooldownSeconds, false);

    thread modelRoomDoor();
    thread finishMessage("msfin", "^3You ^1finished ^3the Map^1!!!", "^7Map by ^1ROTANT ^7& ^1TrikX");
    thread finishMessage("end", "Weldone ^1&&1^7, you have found the finish!",
                         "This Part Of The Map Is By ^1ROTANT ^7- ^1E^7xplicit ^1B^7ouncers");
    thread deathRoom("deathjail");
    thread deathRoom("deathjail2");
    thread slenderman();
    thread combination();
    thread quake();
    creditPads();
    keyboard();
}

// A shared door: one opening at a time for everyone.
modelRoomDoor()
{
    trigger = getEnt("trigOpen", "targetname");
    door = getEnt("door_01", "targetname");
    if (!isDefined(trigger) || !isDefined(door))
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
        wait 0.1;
        door moveY(-128, 1.3);
        door waittill("movedone");
        wait 2;
        door moveY(128, 1.3);
        door waittill("movedone");
    }
}

// Each player sees their own finish message once per connection. OpenCJ already
// announces finishes to everyone. "&&1" in the first line stands for the player's name.
finishMessage(targetName, firstLine, creditLine)
{
    trigger = getEnt(targetName, "targetname");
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
        if (!isDefined(player.ebXmasFinished))
        {
            player.ebXmasFinished = [];
        }
        if (isDefined(player.ebXmasFinished[targetName]))
        {
            continue;
        }
        player.ebXmasFinished[targetName] = true;
        player iPrintLnBold(replaceName(firstLine, player.name));
        player iPrintLnBold(creditLine);
    }
}

replaceName(text, playerName)
{
    marker = "&&1";
    for (i = 0; i + marker.size <= text.size; i++)
    {
        if (getSubStr(text, i, i + marker.size) == marker)
        {
            return getSubStr(text, 0, i) + playerName + getSubStr(text, i + marker.size, text.size);
        }
    }
    return text;
}

// The two cells of the former admin room kill everyone who enters.
deathRoom(targetName)
{
    trigger = getEnt(targetName, "targetname");
    if (!isDefined(trigger))
    {
        return;
    }
    for (;;)
    {
        trigger waittill("trigger", player);
        if (maps\mp\_opencj_map_players::canActivate(player))
        {
            player suicide();
        }
    }
}

// Slenderman's room blinds and kills a player who is still inside two seconds after entering.
slenderman()
{
    trigger = getEnt("slenderman", "targetname");
    if (!isDefined(trigger))
    {
        return;
    }
    for (;;)
    {
        trigger waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player) || isDefined(player.ebXmasSlenderman))
        {
            continue;
        }
        player thread slendermanCatch(trigger);
    }
}

slendermanCatch(trigger)
{
    self endon("disconnect");

    self.ebXmasSlenderman = true;
    catchSeconds = 2;
    wait catchSeconds;
    // A player who loaded a position or left the room in the meantime got away.
    if (maps\mp\_opencj_map_players::canActivate(self) && self isTouching(trigger))
    {
        flashSeconds = 6;
        rumbleSeconds = 0.75;
        self thread maps\mp\_flashgrenades::applyFlash(flashSeconds, rumbleSeconds);
        self suicide();
    }
    self.ebXmasSlenderman = undefined;
}

// Shooting the four marks and the gunner in order, then the second mark again, opens the
// way to the end room below. Each player has their own place in the order; a mark shot
// out of order is ignored, as in the original. The last shot moves the player, keeping
// their view.
combination()
{
    names = strTok("door3_trig1 door3_trig2 door3_trig3 door3_trig4 gunner_trig door3_trig2", " ");
    marks = [];
    for (i = 0; i < names.size; i++)
    {
        marks[i] = getEnt(names[i], "targetname");
        if (!isDefined(marks[i]))
        {
            return;
        }
    }
    // The second mark appears twice in the order, so it gets two listeners; a shot
    // advances only the one whose place is next for that player.
    for (i = 0; i < marks.size; i++)
    {
        marks[i] thread combinationMark(i, marks.size);
    }
}

combinationMark(place, markCount)
{
    endRoom = (6488, -15544, -408);
    for (;;)
    {
        self waittill("trigger", shooter);
        if (!maps\mp\_opencj_map_players::canActivate(shooter))
        {
            continue;
        }
        if (!isDefined(shooter.ebXmasCombinationPlace))
        {
            shooter.ebXmasCombinationPlace = 0;
        }
        if (shooter.ebXmasCombinationPlace != place)
        {
            continue;
        }
        // OpenCJ calls this at every position load and other travel boundaries.
        shooter.mapMovementReset = ::forgetCombination;
        shooter.ebXmasCombinationPlace++;
        if (shooter.ebXmasCombinationPlace < markCount)
        {
            continue;
        }
        shooter openCJ\mapBoost::cancel();
        shooter setOriginAndAngles(endRoom, shooter getPlayerAngles());
    }
}

forgetCombination()
{
    self.ebXmasCombinationPlace = undefined;
}

// Pressing use on the end room's earthquake machine shakes the screen of the player who pressed it.
quake()
{
    trigger = getEnt("earthquake", "targetname");
    if (!isDefined(trigger))
    {
        return;
    }
    // The original allowed the next earthquake three seconds after the last one.
    cooldownSeconds = 3;
    for (;;)
    {
        trigger waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player)
            || trigger maps\mp\_opencj_map_players::isCoolingDown(player))
        {
            continue;
        }
        trigger maps\mp\_opencj_map_players::startCooldown(player, cooldownSeconds);
        player thread shakeScreen();
    }
}

// The engine's earthquake has no player argument: every client within its radius of the
// source shakes. So a short quake is started at this player's eyes every tenth of a second
// with a small radius, fading as the original eight-second quake did (as on mp_unbelievable).
shakeScreen()
{
    self notify("eb_xmas_quake");
    self endon("eb_xmas_quake");
    self endon("disconnect");
    // The original waited a second before the earthquake started.
    wait 1;
    if (!maps\mp\_opencj_map_players::canActivate(self))
    {
        return;
    }
    self playLocalSound("elm_quake_sub_rumble");
    quakeScale = 0.7;
    quakeSeconds = 8;
    refreshSeconds = 0.1;
    // Each short quake outlasts the next refresh, so the shake does not drop out between them.
    pieceSeconds = 0.5;
    // Large enough for the player's movement until the next refresh, small enough to leave
    // other players out.
    quakeRadius = 128;
    for (elapsedSeconds = 0; elapsedSeconds < quakeSeconds; elapsedSeconds += refreshSeconds)
    {
        remainingScale = quakeScale * (1 - elapsedSeconds / quakeSeconds);
        earthquake(remainingScale, pieceSeconds, self getEye(), quakeRadius);
        wait refreshSeconds;
    }
}

// The pads in the end room credit the mappers and the winner of the map name contest.
// The pads with the old Xfire contacts (square6) and the website (square7) stay silent.
creditPads()
{
    // The original pads waited four seconds after each message.
    messageSeconds = 4;
    maps\mp\_opencj_map_players::messageTriggers("square3", "^6TrikX ^7is a ^6GOD^7!!!", messageSeconds);
    maps\mp\_opencj_map_players::messageTriggers("square4", "^6ROTANT ^7is a ^6GOD^7!!!", messageSeconds);
    maps\mp\_opencj_map_players::messageTriggers("square5",
        "Congratulations to ^6Energie ^7for winning the map name contest!", messageSeconds);
}

// The end room's keyboard: shooting a key adds its character to the shooter's own text,
// and Enter shows the whole text to the shooter. The S key was never connected in the
// original and stays without effect.
keyboard()
{
    keys = [];
    letters = strTok("A B C D E F G H I L M N O P Q R T U V Z W Y K J X", " ");
    for (i = 0; i < letters.size; i++)
    {
        keys[letters[i]] = letters[i];
    }
    for (digit = 0; digit <= 9; digit++)
    {
        keys[digit + ""] = digit + "";
    }
    keys["SPACE"] = " ";
    keys["COMMA"] = ",";
    keys["FULLSTOP"] = ".";
    keys["COLON"] = ":";
    keys["EXCLAMATION"] = "!";
    keys["MINUS"] = "-";
    keys["OPENB"] = "(";
    keys["CLOSEB"] = ")";
    keys["AT"] = "@";
    keys["EQUAL"] = "=";
    names = getArrayKeys(keys);
    for (i = 0; i < names.size; i++)
    {
        thread keyboardKey(names[i], keys[names[i]]);
    }
    thread keyboardDelete();
    thread keyboardEnter();
}

// The original ignored each key for half a second after it was shot.
keyboardCooldownSeconds()
{
    return 0.5;
}

// Bounds the text a player can type, so a long text cannot overflow a print.
keyboardMaxCharacters()
{
    return 100;
}

keyboardKey(keyName, character)
{
    button = getEnt("button" + keyName, "targetname");
    if (!isDefined(button))
    {
        return;
    }
    for (;;)
    {
        button waittill("trigger", player);
        if (!button canPressKey(player))
        {
            continue;
        }
        text = typedText(player);
        if (text.size < keyboardMaxCharacters())
        {
            text += character;
        }
        player.ebXmasTyped = text;
        player iPrintLn(text);
    }
}

keyboardDelete()
{
    button = getEnt("buttonCANC", "targetname");
    if (!isDefined(button))
    {
        return;
    }
    for (;;)
    {
        button waittill("trigger", player);
        if (!button canPressKey(player))
        {
            continue;
        }
        text = typedText(player);
        if (text.size > 0)
        {
            text = getSubStr(text, 0, text.size - 1);
        }
        player.ebXmasTyped = text;
        player iPrintLn(text);
    }
}

keyboardEnter()
{
    button = getEnt("buttonENTER", "targetname");
    if (!isDefined(button))
    {
        return;
    }
    // The original kept the Enter key busy for three seconds after showing the text.
    enterCooldownSeconds = 3;
    for (;;)
    {
        button waittill("trigger", player);
        if (!maps\mp\_opencj_map_players::canActivate(player)
            || button maps\mp\_opencj_map_players::isCoolingDown(player))
        {
            continue;
        }
        button maps\mp\_opencj_map_players::startCooldown(player, enterCooldownSeconds);
        player iPrintLnBold(typedText(player));
        player.ebXmasTyped = "";
    }
}

// Called on a key: whether this player may press it now. Starts the key's cooldown if so.
canPressKey(player)
{
    if (!maps\mp\_opencj_map_players::canActivate(player)
        || self maps\mp\_opencj_map_players::isCoolingDown(player))
    {
        return false;
    }
    self maps\mp\_opencj_map_players::startCooldown(player, keyboardCooldownSeconds());
    return true;
}

typedText(player)
{
    if (!isDefined(player.ebXmasTyped))
    {
        return "";
    }
    return player.ebXmasTyped;
}


