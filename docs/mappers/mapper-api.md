# OpenCJ mapper API

The functions your map scripts can use on OpenCJ servers. This page is generated
from OpenCJ's source; do not edit `mapper-api.md` itself (see
[Keeping this page current](#keeping-this-page-current)).

## Quick reference

Put `#include ocj\map;` at the top of your map script, then call these by name:

| Call | What it does |
| --- | --- |
| [`ocjTeleportOptions(cooldownSeconds, keepAngles, message)`](#ocjteleportoptionscooldownseconds-keepangles-message) | The options of a teleport, filled with the defaults. |
| [`ocjTeleporters(targetName, options)`](#ocjteleporterstargetname-options) | Makes every trigger with this targetname a teleporter to the entity its target names. |
| [`trigger ocjTeleporter(destination, options)`](#trigger-ocjteleporterdestination-options) | Makes one trigger a teleporter. |
| [`trigger ocjTeleportPlayer(player, destination, options)`](#trigger-ocjteleportplayerplayer-destination-options) | From your own trigger loop: teleports a player who touches this trigger, with this trigger's cooldown. |
| [`player ocjTeleport(destination, options)`](#player-ocjteleportdestination-options) | Teleports the player now, from the map's own logic, for example after a shot or a puzzle. |
| [`player ocjTeleportBy(offset, options)`](#player-ocjteleportbyoffset-options) | Moves the player by a fixed distance, for example into a copy of the same room. |
| [`ocjNoSaveZones(targetName)`](#ocjnosavezonestargetname) | Makes every trigger with this targetname a no-save zone: players cannot save while they touch it. |
| [`trigger ocjNoSaveZone()`](#trigger-ocjnosavezone) | Makes one trigger a no-save zone. |
| [`ocjLoadZones(targetName)`](#ocjloadzonestargetname) | Makes every trigger with this targetname a load zone: touching it loads the player's last save, like the load key. |
| [`trigger ocjLoadZone()`](#trigger-ocjloadzone) | Makes one trigger a load zone. |
| [`player ocjLoadPosition()`](#player-ocjloadposition) | Loads the player's last save, as if they pressed the load key. |
| [`ocjMessageZones(targetName, text, cooldownSeconds)`](#ocjmessagezonestargetname-text-cooldownseconds) | Shows a message to each player who touches a trigger with this targetname. |
| [`trigger ocjMessageZone(text, cooldownSeconds)`](#trigger-ocjmessagezonetext-cooldownseconds) | Shows a message to each player who touches this trigger. |
| [`player ocjOnPositionLoad(function)`](#player-ocjonpositionloadfunction) | Calls your function each time OpenCJ moves this player back: a position load, respawn, run restart, death, spectating, noclip, a demo or checkpoint editing. |
| [`player ocjKnockback(direction, speed)`](#player-ocjknockbackdirection-speed) | Pushes the player in a direction. |
| [`player ocjDamageKnockback(damage, direction, knockback)`](#player-ocjdamageknockbackdamage-direction-knockback) | Pushes the player the way damage with a raised g_knockback did in old maps. |
| [`player ocjDamageBoost(pulseCount, direction)`](#player-ocjdamageboostpulsecount-direction) | Launches the player with repeated damage pushes, like the damage launchers of old maps, without hurting them. |
| [`player ocjSpeedBoost(scale)`](#player-ocjspeedboostscale) | Speeds the player up while they stay on the ground, for ramps and boost pads. |
| [`player ocjPlayMusic(alias)`](#player-ocjplaymusicalias) | Plays a music track for this player only, if their map music setting is on. |
| [`player ocjStopMusic()`](#player-ocjstopmusic) | Stops the music ocjPlayMusic plays for this player. |
| [`ocjDecals(enabled)`](#ocjdecalsenabled) | Turns decals on or off for players whose decal setting is Map, the default. |
| [`ocjSpecular(enabled)`](#ocjspecularenabled) | Turns specular shine on or off for players whose specular setting is Map. |
| [`ocjShadows(enabled)`](#ocjshadowsenabled) | Turns dynamic shadows on or off for players whose shadow setting is Map. |
| [`player ocjScreenShake(strength, seconds)`](#player-ocjscreenshakestrength-seconds) | Shakes this player's screen, and nobody else's. |
| [`player ocjFade(seconds)`](#player-ocjfadeseconds) | Fades this player's screen to black and back, for scares and scene changes. |
| [`player ocjStartRide(endFunction)`](#player-ocjstartrideendfunction) | Starts a ride: the player flies or drives a map vehicle. |
| [`player ocjEndRide()`](#player-ocjendride) | Ends the player's ride when your map ends it itself, for example on landing. |
| [`ocjProtectMover(name, firstIndex, lastIndex)`](#ocjprotectmovername-firstindex-lastindex) | Protects moving platforms against players standing inside them and blocking them. |
| [`ocjCanActivate(player)`](#ocjcanactivateplayer) | Whether a player may use a map mechanism now: alive, playing, not in noclip and not watching a demo. |
| [`trigger ocjIsCoolingDown(player)`](#trigger-ocjiscoolingdownplayer) | Whether this trigger still ignores the player after ocjStartCooldown. |
| [`trigger ocjStartCooldown(player, seconds)`](#trigger-ocjstartcooldownplayer-seconds) | Makes this trigger ignore the player for a time. |

**No script needed:** name a trigger in Radiant and OpenCJ handles it on its own:

| `targetname` | What it does |
| --- | --- |
| `ocj_teleport` | Teleports the touching player to the entity its `target` names (a `script_origin`: its origin and angles). Options go in the trigger's `script_noteworthy`, as words: `keepangles`, `keepspeed`, `keepoffset`, `ground`, `stand`, `sound`, `maxspeed=286`, `cooldown=0.5`. |
| `ocj_nosave` | Players cannot save while they touch it. Loading still works. |
| `ocj_load` | Loads the touching player's last save, like the load key. Use it instead of kill triggers. |
| `ocj_message` | Shows the text in its `script_noteworthy` to the touching player. |

Your scripts can also use CoD4's own functions listed under
[Engine functions](#engine-functions). [Examples](#examples) shows complete map
scripts.

## Examples

Each example is a complete map script. OpenCJ's tests load every one of them, so
they stay correct.

### Teleporters with the map's own targetnames

Every trigger named teleport1 sends the player to the script_origin its target names, with the default options: the destination's view, speed cleared, a short cooldown.

```c
#include ocj\map;

main()
{
    maps\mp\_load::main();
    ocjTeleporters("teleport1");
}
```

### A teleporter that keeps the view and only takes slow, standing players

Only players standing on the ground and slower than 286 units per second are teleported; they keep looking where they looked.

```c
#include ocj\map;

main()
{
    maps\mp\_load::main();
    options = ocjTeleportOptions();
    options.keepAngles = true;
    options.requireGround = true;
    options.requireStand = true;
    options.maxGroundSpeed = 286;
    options.message = "Route 2";
    ocjTeleporters("route2_start", options);
}
```

### No-save zones, load zones and hints

Players cannot save on the lava platforms, touching the lava loads their last save, and a hint shows near the hard jump.

```c
#include ocj\map;

main()
{
    maps\mp\_load::main();
    ocjNoSaveZones("lava_platforms");
    ocjLoadZones("lava");
    ocjMessageZones("hard_jump_hint", "Strafe left before the jump");
}
```

### A bounce pad

Each player who touches the pad is pushed up and forward.

```c
#include ocj\map;

main()
{
    maps\mp\_load::main();
    pads = getEntArray("bounce_pad", "targetname");
    for (i = 0; i < pads.size; i++)
    {
        pads[i] thread bouncePad();
    }
}

bouncePad()
{
    for (;;)
    {
        self waittill("trigger", player);
        if (!ocjCanActivate(player) || self ocjIsCoolingDown(player))
        {
            continue;
        }
        self ocjStartCooldown(player, 0.5);
        player ocjKnockback((0.3, 0, 1), 900);
    }
}
```

### A door that closes again when the player loads

The secret door opens for the player who found the switch, and closes again for them when they load a position, respawn or restart their run.

```c
#include ocj\map;

main()
{
    maps\mp\_load::main();
    switchTrigger = getEnt("secret_switch", "targetname");
    if (isDefined(switchTrigger))
    {
        switchTrigger thread secretSwitch();
    }
}

secretSwitch()
{
    for (;;)
    {
        self waittill("trigger", player);
        if (!ocjCanActivate(player) || isDefined(player.foundSecret))
        {
            continue;
        }
        player.foundSecret = true;
        player iPrintLnBold("You found the secret!");
        player ocjOnPositionLoad(::forgetSecret);
    }
}

forgetSecret()
{
    self.foundSecret = undefined;
    self ocjOnPositionLoad(undefined);
}
```

### Teleport the player who shoots a target

A teleport started by the map's own logic instead of a touch.

```c
#include ocj\map;

main()
{
    maps\mp\_load::main();
    target = getEnt("shoot_me", "targetname");
    destination = getEnt("shot_destination", "targetname");
    if (isDefined(target) && isDefined(destination))
    {
        target thread teleportShooter(destination);
    }
}

teleportShooter(destination)
{
    for (;;)
    {
        self waittill("damage", damage, attacker);
        if (isPlayer(attacker))
        {
            attacker ocjTeleport(destination);
        }
    }
}
```

### A scare for one player

The player who opens the crypt sees the screen shake and fade to black, nobody else.

```c
#include ocj\map;

main()
{
    maps\mp\_load::main();
    crypt = getEnt("crypt_door", "targetname");
    if (isDefined(crypt))
    {
        crypt thread scare();
    }
}

scare()
{
    for (;;)
    {
        self waittill("trigger", player);
        if (!ocjCanActivate(player) || self ocjIsCoolingDown(player))
        {
            continue;
        }
        self ocjStartCooldown(player, 10);
        player ocjScreenShake(0.4, 1);
        player thread ocjFade(2);
    }
}
```

## ocj functions

### ocjTeleportOptions(cooldownSeconds, keepAngles, message)

The options of a teleport, filled with the defaults. The three most used options can be given right away.

| Parameter | Meaning |
| --- | --- |
| `cooldownSeconds` | Optional: sets the cooldownSeconds option. |
| `keepAngles` | Optional: sets the keepAngles option. |
| `message` | Optional: sets the message option. |

| Option | Default and meaning |
| --- | --- |
| `keepAngles` | false: the player looks where the destination faces. true: the player keeps looking where they looked. |
| `keepSpeed` | false: the player arrives standing still. true: the player keeps their speed, turned with the view when keepAngles is false. |
| `keepOffset` | false: the player arrives at the destination. true: the player keeps where they were inside the trigger; 20 units left of the trigger's centre arrives 20 units left of the destination. |
| `requireGround` | false. true: only players standing on the ground are teleported. |
| `requireStand` | false. true: only standing players are teleported, not crouching or lying ones. |
| `maxGroundSpeed` | undefined. A number: only players moving slower than this on the ground (units per second) are teleported. |
| `cooldownSeconds` | 0.5: how long the same trigger ignores the same player after teleporting them. |
| `message` | undefined. Text: shown to the teleported player. |
| `sound` | false. true: plays OpenCJ's teleport sound for the teleported player. |

Returns a struct. Change only the options you need, then pass it on.

```c
options = ocjTeleportOptions();
options.keepAngles = true;
ocjTeleporters("teleport1", options);
```

### ocjTeleporters(targetName, options)

Makes every trigger with this targetname a teleporter to the entity its target names.

| Parameter | Meaning |
| --- | --- |
| `targetName` | The triggers' targetname in Radiant. |
| `options` | Optional, from ocjTeleportOptions(). |

```c
ocjTeleporters("teleport1");
```

### trigger ocjTeleporter(destination, options)

Makes one trigger a teleporter.

| Parameter | Meaning |
| --- | --- |
| `destination` | Optional: an entity or struct with origin and angles. Without it, the entity the trigger's target names. |
| `options` | Optional, from ocjTeleportOptions(). |

```c
getEnt("secret_door", "targetname") ocjTeleporter(getEnt("secret_room", "targetname"));
```

### trigger ocjTeleportPlayer(player, destination, options)

From your own trigger loop: teleports a player who touches this trigger, with this trigger's cooldown.

| Parameter | Meaning |
| --- | --- |
| `player` | The player who touched the trigger. |
| `destination` | Optional: an entity or struct with origin and angles. Without it, the entity the trigger's target names. |
| `options` | Optional, from ocjTeleportOptions(). |

Returns true if the player was teleported, false if a rule refused it.

```c
self waittill("trigger", player);
if (player.hasKey)
{
    self ocjTeleportPlayer(player);
}
```

### player ocjTeleport(destination, options)

Teleports the player now, from the map's own logic, for example after a shot or a puzzle.

| Parameter | Meaning |
| --- | --- |
| `destination` | An entity or struct with origin and angles. |
| `options` | Optional, from ocjTeleportOptions(). keepOffset has no trigger here and is ignored. |

Returns true if the player was teleported, false if a rule refused it.

```c
attacker ocjTeleport(getEnt("shot_destination", "targetname"));
```

### player ocjTeleportBy(offset, options)

Moves the player by a fixed distance, for example into a copy of the same room.

| Parameter | Meaning |
| --- | --- |
| `offset` | How far to move the player, as a vector. |
| `options` | Optional, from ocjTeleportOptions(). Set keepSpeed and keepAngles to make the move invisible. |

Returns true if the player was moved, false if a rule refused it.

```c
options = ocjTeleportOptions();
options.keepSpeed = true;
options.keepAngles = true;
player ocjTeleportBy((0, 2048, 0), options);
```

### ocjNoSaveZones(targetName)

Makes every trigger with this targetname a no-save zone: players cannot save while they touch it. Loading still works.

| Parameter | Meaning |
| --- | --- |
| `targetName` | The triggers' targetname in Radiant. |

```c
ocjNoSaveZones("lava_area");
```

### trigger ocjNoSaveZone()

Makes one trigger a no-save zone.

### ocjLoadZones(targetName)

Makes every trigger with this targetname a load zone: touching it loads the player's last save, like the load key. Use it instead of kill triggers.

| Parameter | Meaning |
| --- | --- |
| `targetName` | The triggers' targetname in Radiant. |

```c
ocjLoadZones("lava");
```

### trigger ocjLoadZone()

Makes one trigger a load zone.

### player ocjLoadPosition()

Loads the player's last save, as if they pressed the load key. Without a save, the player goes back to the start like a normal load.

Returns true if the load was requested, false if the player cannot be moved now.

```c
player ocjLoadPosition();
```

### ocjMessageZones(targetName, text, cooldownSeconds)

Shows a message to each player who touches a trigger with this targetname.

| Parameter | Meaning |
| --- | --- |
| `targetName` | The triggers' targetname in Radiant. |
| `text` | The message. |
| `cooldownSeconds` | Optional: how long a trigger waits before showing the message to the same player again. Default 2. |

```c
ocjMessageZones("hint", "Strafe left here");
```

### trigger ocjMessageZone(text, cooldownSeconds)

Shows a message to each player who touches this trigger.

| Parameter | Meaning |
| --- | --- |
| `text` | The message. |
| `cooldownSeconds` | Optional. Default 2. |

### player ocjOnPositionLoad(function)

Calls your function each time OpenCJ moves this player back: a position load, respawn, run restart, death, spectating, noclip, a demo or checkpoint editing. Use it to reset the player's map progress, such as a section they entered or a vehicle they fly. Map teleports do not call it. It stays set until you pass undefined.

| Parameter | Meaning |
| --- | --- |
| `function` | A function of your map script, called as player [[function]](), or undefined. |

```c
player ocjOnPositionLoad(::leaveShortcutSection);
```

### player ocjKnockback(direction, speed)

Pushes the player in a direction.

| Parameter | Meaning |
| --- | --- |
| `direction` | The direction of the push, as a vector. |
| `speed` | The push in units per second. |

```c
player ocjKnockback((0, 0, 1), 600);
```

### player ocjDamageKnockback(damage, direction, knockback)

Pushes the player the way damage with a raised g_knockback did in old maps. The damage counts 30 percent (at most 60), so the push is 0.3 times damage times knockback divided by 250 units per second.

| Parameter | Meaning |
| --- | --- |
| `damage` | The damage the old map dealt. |
| `direction` | The direction of the push, as a vector. |
| `knockback` | The value the old map set g_knockback to. |

### player ocjDamageBoost(pulseCount, direction)

Launches the player with repeated damage pushes, like the damage launchers of old maps, without hurting them.

| Parameter | Meaning |
| --- | --- |
| `pulseCount` | How many pushes. |
| `direction` | The direction of the pushes, as angles. |

### player ocjSpeedBoost(scale)

Speeds the player up while they stay on the ground, for ramps and boost pads. Ends when they leave the ground or load.

| Parameter | Meaning |
| --- | --- |
| `scale` | How much faster, for example 1.5. |

### player ocjPlayMusic(alias)

Plays a music track for this player only, if their map music setting is on. For a jukebox or music room; music every player hears uses musicPlay. Switching map music off stops it.

| Parameter | Meaning |
| --- | --- |
| `alias` | The track's sound alias. |

```c
player ocjPlayMusic("my_map_track1");
```

### player ocjStopMusic()

Stops the music ocjPlayMusic plays for this player.

```c
player ocjStopMusic();
```

### ocjDecals(enabled)

Turns decals on or off for players whose decal setting is Map, the default. For maps that draw with decals, such as mp_portal's portals; players can still choose Off or On. Call it in main().

| Parameter | Meaning |
| --- | --- |
| `enabled` | true to draw decals, false to hide them. |

```c
ocjDecals(true);
```

### ocjSpecular(enabled)

Turns specular shine on or off for players whose specular setting is Map. Without this call those players see no specular, so call ocjSpecular(true) in main() for a map made to shine.

| Parameter | Meaning |
| --- | --- |
| `enabled` | true for the map's specular shine, false for none. |

```c
ocjSpecular(true);
```

### ocjShadows(enabled)

Turns dynamic shadows on or off for players whose shadow setting is Map. Without this call those players see none, so call ocjShadows(true) in main() for a map made with them.

| Parameter | Meaning |
| --- | --- |
| `enabled` | true for the map's dynamic shadows, false for none. |

```c
ocjShadows(true);
```

### player ocjScreenShake(strength, seconds)

Shakes this player's screen, and nobody else's.

| Parameter | Meaning |
| --- | --- |
| `strength` | How strong, as for earthquake(): 0.1 is light, 0.5 strong. |
| `seconds` | How long. |

```c
player ocjScreenShake(0.3, 1);
```

### player ocjFade(seconds)

Fades this player's screen to black and back, for scares and scene changes. Safe for players sensitive to flashes.

| Parameter | Meaning |
| --- | --- |
| `seconds` | How long the whole fade lasts. |

```c
player ocjFade(2);
```

### player ocjStartRide(endFunction)

Starts a ride: the player flies or drives a map vehicle. While riding, the player cannot pass checkpoints, finish or save (as in noclip), until they load a position from before the ride. OpenCJ ends the ride when the player loads, respawns, dies, spectates or edits checkpoints: it calls your end function, then gives the player back their model and camera.

| Parameter | Meaning |
| --- | --- |
| `endFunction` | A function of your map script that removes the vehicle and frees the player, called as player [[endFunction]](). |

Returns true if the ride started, false if the player cannot ride now.

```c
if (pilot ocjStartRide(::endFlight))
{
    pilot linkTo(fighter);
}
```

### player ocjEndRide()

Ends the player's ride when your map ends it itself, for example on landing. Your end function is not called; OpenCJ gives the player back their model and camera.

### ocjProtectMover(name, firstIndex, lastIndex)

Protects moving platforms against players standing inside them and blocking them.

| Parameter | Meaning |
| --- | --- |
| `name` | The platform's targetname. |
| `firstIndex` | Optional: with lastIndex, also protects name + firstIndex up to name + lastIndex. |
| `lastIndex` | Optional, see firstIndex. |

```c
ocjProtectMover("lift", 1, 3); // lift, lift1, lift2, lift3
```

### ocjCanActivate(player)

Whether a player may use a map mechanism now: alive, playing, not in noclip and not watching a demo.

| Parameter | Meaning |
| --- | --- |
| `player` | The player to check. |

### trigger ocjIsCoolingDown(player)

Whether this trigger still ignores the player after ocjStartCooldown.

| Parameter | Meaning |
| --- | --- |
| `player` | The player. |

### trigger ocjStartCooldown(player, seconds)

Makes this trigger ignore the player for a time.

| Parameter | Meaning |
| --- | --- |
| `player` | The player. |
| `seconds` | How long. |

## Engine functions

These engine functions work in map scripts. "With limits" means the function works,
within the rules its description names.

### Maths

| Call | Allowed | What it does |
| --- | --- | --- |
| `abs()` | yes | Absolute value of a number. |
| `acos()` | yes | Arc cosine, in degrees. |
| `asin()` | yes | Arc sine, in degrees. |
| `atan()` | yes | Arc tangent, in degrees. |
| `ceil()` | yes | Rounds a number up. |
| `cos()` | yes | Cosine of an angle in degrees. |
| `floor()` | yes | Rounds a number down. |
| `float()` | yes | Turns a value into a decimal number. |
| `int()` | yes | Turns a value into a whole number. |
| `max()` | yes | The larger of two numbers. |
| `min()` | yes | The smaller of two numbers. |
| `pow()` | yes | A number raised to a power. |
| `sin()` | yes | Sine of an angle in degrees. |
| `sqrt()` | yes | Square root. |
| `tan()` | yes | Tangent of an angle in degrees. |
| `randomfloat()` | yes | Random decimal number from 0 up to a maximum. |
| `randomfloatrange()` | yes | Random decimal number between two values. |
| `randomint()` | yes | Random whole number from 0 up to a maximum. |
| `randomintrange()` | yes | Random whole number between two values. |

### Vectors

| Call | Allowed | What it does |
| --- | --- | --- |
| `anglestoforward()` | yes | Forward direction of a set of angles. |
| `anglestoright()` | yes | Right direction of a set of angles. |
| `anglestoup()` | yes | Up direction of a set of angles. |
| `combineangles()` | yes | Combines two rotations. |
| `distance()` | yes | Distance between two points. |
| `distance2d()` | yes | Horizontal distance between two points. |
| `distancesquared()` | yes | Squared distance between two points. |
| `length()` | yes | Length of a vector. |
| `lengthsquared()` | yes | Squared length of a vector. |
| `pointonsegmentnearesttopoint()` | yes | Nearest point on a line segment. |
| `vectoradd()` | yes | Adds two vectors. |
| `vectordot()` | yes | Dot product of two vectors. |
| `vectorfromlinetopoint()` | yes | Vector from a line to a point. |
| `vectorlerp()` | yes | Point between two vectors. |
| `vectornormalize()` | yes | Vector of length 1 in the same direction. |
| `vectortoangles()` | yes | Angles that point along a vector. |
| `closer()` | yes | Whether the first point is closer to a reference point than the second. |

### Values

| Call | Allowed | What it does |
| --- | --- | --- |
| `getarraykeys()` | yes | The keys of an array. |
| `isarray()` | yes | Whether a value is an array. |
| `isdefined()` | yes | Whether a value is defined. |
| `isentity()` | yes | Whether a value is an entity. |
| `isfloat()` | yes | Whether a value is a decimal number. |
| `isint()` | yes | Whether a value is a whole number. |
| `isstring()` | yes | Whether a value is a string. |
| `isvector()` | yes | Whether a value is a vector. |
| `spawnstruct()` | yes | Creates an empty struct for the map's own data. |

### Text

| Call | Allowed | What it does |
| --- | --- | --- |
| `getsubstr()` | yes | Part of a string. |
| `issubstr()` | yes | Whether a string contains another. |
| `strtok()` | yes | Splits a string into parts. |
| `tolower()` | yes | Lower-case copy of a string. |
| `toupper()` | yes | Upper-case copy of a string. |
| `strcolorstrip()` | yes | A string without colour codes. |
| `timetostring()` | yes | Formats a time as text. |
| `tablelookup()` | yes | Looks up a value in a string table shipped with the map. |
| `tablelookupistring()` | yes | Looks up a localized string in a string table shipped with the map. |

### Time

| Call | Allowed | What it does |
| --- | --- | --- |
| `gettime()` | yes | Server time in milliseconds. |

### Entities

| Call | Allowed | What it does |
| --- | --- | --- |
| `getent()` | yes | Finds one entity by a key and value, for example its targetname. |
| `getentarray()` | yes | Finds all entities with a key and value. |
| `getentbynum()` | yes | Finds an entity by its number. |
| `getbrushmodelcenter()` | yes | Centre of a brush model. |
| `isalive()` | yes | Whether an entity is alive. |
| `isplayer()` | yes | Whether an entity is a player. |
| `spawn()` | yes | Creates a script entity such as a script_model or trigger. |
| `positionwouldtelefrag()` | yes | Whether a player standing at a point would overlap another player. |
| `<entity> delete()` | yes | Removes an entity the map owns. |
| `<entity> hide()` | yes | Hides an entity. |
| `<entity> show()` | yes | Shows a hidden entity. |
| `<entity> hidepart()` | yes | Hides part of a model. |
| `<entity> showpart()` | yes | Shows part of a model. |
| `<entity> showallparts()` | yes | Shows all parts of a model. |
| `<entity> showtoplayer()` | yes | Shows an entity to one player only. |
| `<entity> solid()` | yes | Makes an entity solid. |
| `<entity> notsolid()` | yes | Makes an entity passable. |
| `<entity> setcontents()` | yes | Sets what an entity collides with. |
| `<entity> setmodel()` | yes | Changes an entity's model. |
| `<entity> attach()` | yes | Attaches a model to an entity. |
| `<entity> detach()` | yes | Removes an attached model. |
| `<entity> detachall()` | yes | Removes all attached models. |
| `<entity> getattachsize()` | yes | Number of attached models. |
| `<entity> getattachmodelname()` | yes | Name of an attached model. |
| `<entity> getattachtagname()` | yes | Tag of an attached model. |
| `<entity> getattachignorecollision()` | yes | Whether an attached model ignores collision. |
| `<entity> getentitynumber()` | yes | An entity's number. |
| `<entity> getorigin()` | yes | An entity's position. |
| `<entity> gettagorigin()` | yes | Position of a tag on a model. |
| `<entity> gettagangles()` | yes | Angles of a tag on a model. |
| `<entity> linkto()` | yes | Links an entity to another so it moves with it. |
| `<entity> unlink()` | yes | Removes a link. |
| `<entity> enablelinkto()` | yes | Allows a trigger to be linked. |
| `<entity> clonebrushmodeltoscriptmodel()` | yes | Copies a brush model's shape to a script model. |
| `<entity> setcandamage()` | yes | Whether an entity takes damage. |
| `<entity> radiusdamage()` | yes | Damages entities around a point. |

### Triggers

| Call | Allowed | What it does |
| --- | --- | --- |
| `<entity> istouching()` | yes | Whether an entity touches another, for example a player a trigger. |
| `<entity> sethintstring()` | yes | Text shown when a player looks at a use trigger. |
| `<entity> setcursorhint()` | yes | Icon shown when a player looks at a use trigger. |
| `<entity> usetriggerrequirelookat()` | yes | Use trigger works only while the player looks at it. |
| `<entity> setteamfortrigger()` | yes | Limits a trigger to a team. |

### Movers

| Call | Allowed | What it does |
| --- | --- | --- |
| `<entity> moveto()` | yes | Moves an entity to a point over time. |
| `<entity> movex()` | yes | Moves an entity along x over time. |
| `<entity> movey()` | yes | Moves an entity along y over time. |
| `<entity> movez()` | yes | Moves an entity along z over time. |
| `<entity> movegravity()` | yes | Throws an entity under gravity. |
| `<entity> rotateto()` | yes | Rotates an entity to angles over time. |
| `<entity> rotatepitch()` | yes | Rotates an entity's pitch over time. |
| `<entity> rotateyaw()` | yes | Rotates an entity's yaw over time. |
| `<entity> rotateroll()` | yes | Rotates an entity's roll over time. |
| `<entity> rotatevelocity()` | yes | Spins an entity at a speed for a time. |
| `<entity> physicslaunch()` | yes | Throws a physics model. |

### Vehicles

| Call | Allowed | What it does |
| --- | --- | --- |
| `spawnhelicopter()` | yes | Creates a helicopter for map scenery. |
| `spawnvehicle()` | yes | Creates a vehicle for map scenery. |
| `<entity> setspeed()` | yes | Vehicle speed. |
| `<entity> setvehgoalpos()` | yes | Where a vehicle drives or flies to. |
| `<entity> setyawspeed()` | yes | How fast a vehicle turns. |
| `<entity> setmaxpitchroll()` | yes | How far a helicopter tilts. |
| `<entity> setneargoalnotifydist()` | yes | Distance at which a vehicle reports reaching its goal. |
| `<entity> settargetyaw()` | yes | Direction a vehicle turns to. |
| `<entity> cleartargetyaw()` | yes | Clears a vehicle's target direction. |
| `<entity> setgoalyaw()` | yes | Direction a vehicle faces at its goal. |
| `<entity> cleargoalyaw()` | yes | Clears a vehicle's goal direction. |
| `<entity> setturningability()` | yes | How sharply a vehicle turns. |
| `<entity> sethoverparams()` | yes | How a helicopter hovers. |
| `<entity> setdamagestage()` | yes | Damage look of a vehicle. |
| `<entity> setturrettargetent()` | yes | What a scenery turret aims at. |
| `<entity> setturrettargetvec()` | yes | Where a scenery turret aims. |
| `<entity> clearturrettarget()` | yes | Stops a scenery turret aiming. |

### Effects

| Call | Allowed | What it does |
| --- | --- | --- |
| `loadfx()` | yes | Loads an effect at map start. |
| `playfx()` | yes | Plays an effect at a point. |
| `playfxontag()` | yes | Plays an effect on a model tag. |
| `playloopedfx()` | yes | Plays an effect again and again. |
| `spawnfx()` | yes | Creates an effect entity. |
| `triggerfx()` | yes | Starts an effect entity. |
| `physicsexplosionsphere()` | yes | Pushes physics models away from a point. |
| `physicsexplosioncylinder()` | yes | Pushes physics models away from an axis. |
| `physicsjolt()` | yes | Shakes physics models. |
| `visionsetnaked()` | yes | Changes the map's vision for everyone. |
| `visionsetnight()` | yes | Changes the map's night vision. |
| `setexpfog()` | yes | Changes the map's fog. |
| `<entity> setpulsefx()` | yes | Pulsing text effect on a HUD element. |
| `<entity> shellshock()` | yes | Plays a shellshock effect on one player. |
| `<entity> stopshellshock()` | yes | Ends a shellshock effect. |
| `<entity> setdepthoffield()` | yes | Depth of field for one player. |
| `<entity> playrumbleonentity()` | yes | Controller rumble at an entity. |
| `<entity> playrumblelooponentity()` | yes | Repeating controller rumble at an entity. |
| `<entity> stoprumble()` | yes | Stops a rumble. |
| `playrumbleonposition()` | yes | Controller rumble at a point. |

### Sounds

| Call | Allowed | What it does |
| --- | --- | --- |
| `ambientplay()` | with limits | Starts the map's background track for players with map music on. |
| `ambientstop()` | with limits | Stops the map's background track. |
| `musicplay()` | with limits | Starts map music for players with map music on. |
| `musicstop()` | with limits | Stops map music. |
| `soundexists()` | yes | Whether a sound exists. |
| `<entity> playsound()` | with limits | Plays a sound at an entity, for players with map sounds on. |
| `<entity> playsoundasmaster()` | with limits | Plays a sound at an entity at full volume, for players with map sounds on. |
| `<entity> playsoundtoplayer()` | with limits | Plays a sound at an entity for one player, if their map sounds are on. |
| `<entity> playloopsound()` | with limits | Plays a repeating sound at an entity, for players with map sounds on. |
| `<entity> stoploopsound()` | yes | Stops a repeating sound. |
| `<entity> playlocalsound()` | with limits | Plays a sound for one player only, if their map sounds are on. |
| `<entity> stoplocalsound()` | yes | Stops a sound for one player. |

### Messages

| Call | Allowed | What it does |
| --- | --- | --- |
| `iprintln()` | yes | Message for every player at the bottom left. Prefer player iPrintLn. |
| `iprintlnbold()` | yes | Message for every player in the centre. Prefer player iPrintLnBold. |
| `<entity> iprintln()` | yes | Message for one player at the bottom left. |
| `<entity> iprintlnbold()` | yes | Message for one player in the centre. |

### Hud

| Call | Allowed | What it does |
| --- | --- | --- |
| `newhudelem()` | yes | Creates a HUD element every player sees. |
| `newclienthudelem()` | yes | Creates a HUD element for one player. |
| `newteamhudelem()` | yes | Creates a HUD element for one team. |
| `<entity> destroy()` | yes | Removes a HUD element. |
| `<entity> settext()` | yes | Text of a HUD element. |
| `<entity> setshader()` | yes | Picture of a HUD element. |
| `<entity> setvalue()` | yes | Number shown by a HUD element. |
| `<entity> settimer()` | yes | Count-down shown by a HUD element. |
| `<entity> settimerup()` | yes | Count-up shown by a HUD element. |
| `<entity> settenthstimer()` | yes | Count-down in tenths shown by a HUD element. |
| `<entity> settenthstimerup()` | yes | Count-up in tenths shown by a HUD element. |
| `<entity> setclock()` | yes | Clock shown by a HUD element. |
| `<entity> setclockup()` | yes | Clock counting up shown by a HUD element. |
| `<entity> setplayernamestring()` | yes | Player name shown by a HUD element. |
| `<entity> setmapnamestring()` | yes | Map name shown by a HUD element. |
| `<entity> setgametypestring()` | yes | Game type name shown by a HUD element. |
| `<entity> setwaypoint()` | yes | Turns a HUD element into a world waypoint. |
| `<entity> fadeovertime()` | yes | Fades a HUD element. |
| `<entity> moveovertime()` | yes | Moves a HUD element. |
| `<entity> scaleovertime()` | yes | Resizes a HUD element. |
| `<entity> clearalltextafterhudelem()` | yes | Frees text used by HUD elements. |
| `objective_add()` | yes | Adds a compass objective. |
| `objective_delete()` | yes | Removes a compass objective. |
| `objective_icon()` | yes | Icon of a compass objective. |
| `objective_position()` | yes | Position of a compass objective. |
| `objective_onentity()` | yes | Makes a compass objective follow an entity. |
| `objective_state()` | yes | State of a compass objective. |
| `objective_team()` | yes | Team that sees a compass objective. |
| `objective_current()` | yes | Marks compass objectives as current. |
| `setmapcenter()` | yes | Centre of the compass map. |
| `getnorthyaw()` | yes | Direction of north on the compass. |

### Precache

| Call | Allowed | What it does |
| --- | --- | --- |
| `precachemodel()` | yes | Loads a model at map start. |
| `precacheshader()` | yes | Loads a picture at map start. |
| `precachestring()` | yes | Loads a localized string at map start. |
| `precacheshellshock()` | yes | Loads a shellshock at map start. |
| `precacheitem()` | yes | Loads a weapon at map start. |
| `precacherumble()` | yes | Loads a rumble at map start. |
| `precacheheadicon()` | yes | Loads a head icon at map start. |
| `precachestatusicon()` | yes | Loads a scoreboard icon at map start. |

### Traces

| Call | Allowed | What it does |
| --- | --- | --- |
| `bullettrace()` | yes | Traces a line through the world. |
| `bullettracepassed()` | yes | Whether a line is free. |
| `sighttracepassed()` | yes | Whether one point can see another. |
| `physicstrace()` | yes | Traces a box through the world. |
| `playerphysicstrace()` | yes | Traces a player-sized box through the world. |
| `<entity> sightconetrace()` | yes | How visible a point is from an entity. |

### Players

| Call | Allowed | What it does |
| --- | --- | --- |
| `<entity> getvelocity()` | yes | A player's velocity. |
| `<entity> getplayerangles()` | yes | Where a player looks. |
| `<entity> geteye()` | yes | Position of a player's eyes. |
| `<entity> getstance()` | yes | Whether a player stands, crouches or lies down. |
| `<entity> iscrouching()` | yes | Whether a player crouches. |
| `<entity> isproning()` | yes | Whether a player lies down. |
| `<entity> isstanding()` | yes | Whether a player stands. |
| `<entity> isonground()` | yes | Whether a player stands on the ground. |
| `<entity> isonladder()` | yes | Whether a player is on a ladder. |
| `<entity> ismantling()` | yes | Whether a player is climbing over an edge. |
| `<entity> isinads()` | yes | Whether a player aims down the sights. |
| `<entity> playerads()` | yes | How far a player aims down the sights. |
| `<entity> getnormalhealth()` | yes | A player's health as a fraction. |
| `<entity> usebuttonpressed()` | yes | Whether a player holds the use key. |
| `<entity> attackbuttonpressed()` | yes | Whether a player holds the attack key. |
| `<entity> adsbuttonpressed()` | yes | Whether a player holds the aim key. |
| `<entity> aimbuttonpressed()` | yes | Whether a player holds the aim key. |
| `<entity> meleebuttonpressed()` | yes | Whether a player holds the melee key. |
| `<entity> fragbuttonpressed()` | yes | Whether a player holds the grenade key. |
| `<entity> secondaryoffhandbuttonpressed()` | yes | Whether a player holds the special grenade key. |
| `<entity> jumpbuttonpressed()` | yes | Whether a player holds the jump key. |
| `<entity> reloadbuttonpressed()` | yes | Whether a player holds the reload key. |
| `<entity> leanleftbuttonpressed()` | yes | Whether a player holds lean left. |
| `<entity> leanrightbuttonpressed()` | yes | Whether a player holds lean right. |
| `<entity> holdbreathbuttonpressed()` | yes | Whether a player holds the hold-breath key. |
| `<entity> forwardbuttonpressed()` | yes | Whether a player moves forward. |
| `<entity> backbuttonpressed()` | yes | Whether a player moves back. |
| `<entity> moveleftbuttonpressed()` | yes | Whether a player moves left. |
| `<entity> moverightbuttonpressed()` | yes | Whether a player moves right. |
| `<entity> leftbuttonpressed()` | yes | Whether a player moves left. |
| `<entity> rightbuttonpressed()` | yes | Whether a player moves right. |
| `<entity> buttonpressed()` | yes | Whether a key is held (test servers only in stock CoD4). |
| `<entity> setorigin()` | with limits | Moves an entity, or a player OpenCJ allows to be moved, to a point. |
| `<entity> setplayerangles()` | with limits | Turns the view of a player OpenCJ allows to be moved. |
| `<entity> setoriginandangles()` | with limits | Moves a player OpenCJ allows to be moved and turns the view at once. |
| `<entity> setvelocity()` | yes | Sets a player's velocity. |
| `<entity> setmovespeedscale()` | yes | Scales a player's ground speed. |
| `<entity> allowjump()` | yes | Allows or stops jumping. |
| `<entity> allowsprint()` | yes | Allows or stops sprinting. |
| `<entity> allowads()` | yes | Allows or stops aiming down the sights. |
| `<entity> freezecontrols()` | yes | Freezes or frees a player's controls. |
| `<entity> finishplayerdamage()` | with limits | Damages a player; a g_knockback the map stored pushes only this player. |
| `<entity> suicide()` | yes | Kills a player, for example in a death trigger. |
| `<entity> cloneplayer()` | yes | Leaves a copy of a player's body. |
| `<entity> startragdoll()` | yes | Lets a body fall as a ragdoll. |
| `<entity> setviewmodel()` | yes | Changes a player's arms model. |
| `<entity> getviewmodel()` | yes | A player's arms model. |
| `<entity> viewkick()` | yes | Kicks one player's view. |
| `<entity> spawn()` | with limits | OpenCJ decides when players spawn; in old maps this moves the player like setOriginAndAngles. |
| `<entity> setclientdvar()` | with limits | Changes one of the listed visual settings in a player's game. |
| `<entity> setclientdvars()` | with limits | Changes several of the listed visual settings in a player's game. |

### Weapons

| Call | Allowed | What it does |
| --- | --- | --- |
| `<entity> getcurrentweapon()` | yes | The weapon a player holds. |
| `<entity> getcurrentoffhand()` | yes | A player's current grenade type. |
| `<entity> hasweapon()` | yes | Whether a player has a weapon. |
| `<entity> getweaponslist()` | yes | A player's weapons. |
| `<entity> getweaponslistprimaries()` | yes | A player's main weapons. |
| `<entity> getweaponammoclip()` | yes | Ammunition in a weapon's clip. |
| `<entity> getweaponammostock()` | yes | Spare ammunition of a weapon. |
| `<entity> getammocount()` | yes | Total ammunition of a weapon. |
| `<entity> giveweapon()` | with limits | Gives a player one of the reviewed weapons of this map. |
| `<entity> takeweapon()` | with limits | Takes one of the reviewed weapons of this map from a player. |
| `<entity> switchtoweapon()` | with limits | Makes a player hold one of the reviewed weapons of this map. |
| `<entity> givemaxammo()` | with limits | Fills the ammunition of one of the reviewed weapons of this map. |
| `<entity> givestartammo()` | with limits | Gives one of the reviewed weapons of this map its starting ammunition. |
| `<entity> setweaponammoclip()` | with limits | Ammunition in the clip of one of the reviewed weapons of this map. |
| `<entity> setweaponammostock()` | with limits | Spare ammunition of one of the reviewed weapons of this map. |
| `<entity> disableweapons()` | yes | Lowers a player's weapon. |
| `<entity> enableweapons()` | yes | Raises a player's weapon again. |
| `weaponclass()` | yes | Class of a weapon. |
| `weapontype()` | yes | Type of a weapon. |
| `weaponfiretime()` | yes | Time between a weapon's shots. |
| `weaponclipsize()` | yes | Clip size of a weapon. |
| `getweaponmodel()` | yes | Model of a weapon. |

### Settings

| Call | Allowed | What it does |
| --- | --- | --- |
| `getdvar()` | with limits | Reads one of the map's own settings, or one of the few server settings maps may read. |
| `getdvarint()` | with limits | Like getDvar, as a whole number. |
| `getdvarfloat()` | with limits | Like getDvar, as a decimal number. |
| `setdvar()` | with limits | Stores a setting in the map's own store; changes no server setting except the few listed. |

### Debug

| Call | Allowed | What it does |
| --- | --- | --- |
| `print()` | yes | Writes to the server console in developer mode. |
| `println()` | yes | Writes a line to the server console in developer mode. |
| `assert()` | yes | Stops a thread with an error when a condition is false (developer mode). |
| `assertex()` | yes | Like assert, with a message. |
| `assertmsg()` | yes | Stops a thread with a message (developer mode). |

## Music and sounds

Use CoD4's own calls; OpenCJ sends their audio only to the players who want it.

- `musicPlay`, `musicStop`, `ambientPlay` and `ambientStop` follow each player's
  `mapmusic` setting. A player who switches map music on later hears the ambient
  track again, but not a `musicPlay` that already started.
- `playSound`, `playSoundAsMaster`, `playLoopSound`, `playLocalSound` and
  `playSoundToPlayer` follow each player's `mapsounds` setting.
- Music for one player only (a jukebox or music room) uses
  `player ocjPlayMusic(alias)` and `player ocjStopMusic()`, which follow `mapmusic`.
  Switching a setting off also stops what is still playing.
- To shake a player's screen, use `player ocjScreenShake(strength, seconds)`. It
  shakes only that player; `earthquake` does nothing in map scripts.

## Settings (dvars)

- `setDvar` stores the value in your map's own store (at most 64 names, 64
  characters per name and 256 per value). `getDvar` reads it back. Nothing
  else on the server changes, except:
  - these server settings, which `setDvar` really changes: `compassmaxrange`, `r_specularcolorscale`;
  - these map movement settings, which OpenCJ applies to each player with its
    own modes: `g_gravity`, `g_speed`.
- `getDvar`, `getDvarInt` and `getDvarFloat` read your map's own store first,
  then only these server settings: `mapname`, `g_gametype`, `g_gravity`, `g_speed`, `jump_height`, `g_knockback`. Anything
  else reads as `""` or `0`.
- `setClientDvar` and `setClientDvars` change only these visual settings in
  players' games (`*` matches any ending): `r_filmtweak*`, `r_filmusetweaks`, `r_filmenable`, `r_glow*`, `r_specular*`, `r_blur`, `r_distortion`, `r_dof*`, `r_drawdecals`, `r_lighttweaksun*`, `sm_*`, `fx_enable`, `cg_gun_*`.
  `setClientDvars` does nothing if any of its names is not listed.

## Weapons

Map scripts may give, take and switch only these weapons, on these maps, because the
map's gameplay depends on them:

- `mp_eb_explicitbouncers`: `portal_gun_mp`
- `mp_gamejump`: `portal_gun_mp`
- `mp_miner_r4`: `pickaxe_mp`

## How OpenCJ runs your scripts

- A call that is not on this page does nothing and returns an empty value. The server
  log names your file and the call once when the map loads.
- `level` and player fields your scripts set are your own.
- `setDvar` stores a value for your map only; see [Settings (dvars)](#settings-dvars).
- OpenCJ moves players only when its rules allow it: never while they spectate, are in
  noclip, edit checkpoints (a checkpoint dry run excepted) or watch a demo.
- A checkpoint inside one of your teleport triggers counts when the trigger fires,
  because the teleport moves the player before they land. Give each teleport trigger
  a `target` naming its destination, as `ocj_teleport` does, so the checkpoint editor
  recognizes it and links the checkpoint by itself.
- Players choose whether they hear your map's music and sounds (the `mapmusic` and
  `mapsounds` settings, both on by default; `!mapaudio` switches both).

## Not allowed

These calls do nothing in map scripts, and neither does any engine function that is
not listed on this page. A call that returns a value gives `""` or `0`.

- **Effects:** `earthquake()`
- **Precache:** `precachemenu()`
- **Players:** `<entity> getguid()`, `<entity> getstat()`, `<entity> setstat()`, `<entity> setrank()`, `<entity> allowspectateteam()`, `<entity> setperk()`, `<entity> unsetperk()`, `<entity> clearperks()`, `<entity> openmenu()`, `<entity> openmenunomouse()`, `<entity> closemenu()`, `<entity> closeingamemenu()`, `<entity> setclientcvar()`, `<entity> setclientcvars()`
- **Weapons:** `<entity> takeallweapons()`, `<entity> switchtooffhand()`
- **Settings:** `setarchive()`, `makedvarserverinfo()`
- **Server:** `exec()`, `execex()`, `addscriptcommand()`, `kick()`, `ban()`, `map()`, `map_restart()`, `exitlevel()`, `addtestclient()`, `removetestclient()`, `removealltestclients()`, `logprint()`, `logstring()`, `<entity> clientcommand()`, `<entity> sv_gamesendservercommand()`
- **Files:** `openfile()`, `closefile()`, `fprintln()`, `fprintfields()`, `freadln()`, `fs_fopen()`, `fs_fclose()`, `fs_readline()`, `fs_writeline()`, `fs_testfile()`, `fs_remove()`, `fs_fcloseall()`

Map menus are not supported. For a screen shake, use
`player ocjScreenShake(strength, seconds)`.

## Keeping this page current

`dev-tools/scripts/build_mapper_docs.py` writes this page from:

- `server-ext/opencj_map_api_table.hpp`, the engine's own list of what map scripts may
  call;
- the comments above each function in `server-gsc/ocj/map.gsc`;
- the example scripts in `dev-tools/tests/mapper-api-examples/`;
- `docs/mappers/mapper-api.template.md` for the fixed text.

Run it after changing any of them. `python3 -B dev-tools/scripts/build_mapper_docs.py
--check` fails when this page or the generated parts of the table are out of date; the
test suite and the pre-commit hook run it.
