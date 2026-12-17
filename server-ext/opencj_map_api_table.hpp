// OpenCJ mapper API: the engine functions and methods that map scripts may use.
//
// This table is the single source for the engine's map-script check
// (cod4x-server/src/opencj_mapapi.cpp) and for the generated mapper documentation
// (dev-tools/scripts/build_mapper_docs.py). Edit it here only.
//
// "Map scripts" are every script that is not OpenCJ's own: the map's fastfile and
// IWD scripts, stock CoD4 helper scripts such as maps\mp\_load, and OpenCJ's
// tracked map overrides in server-gsc/maps/mp.
//
// OCJ_MAP_FUNCTION(name, policy, category, description)
// OCJ_MAP_METHOD(name, policy, category, description)
//
//   name         lower-case GSC name.
//   policy       OCJ_ALLOW: works as in stock CoD4.
//                OCJ_REFUSE: does nothing and returns undefined.
//                OCJ_REFUSE_EMPTY_STRING: does nothing and returns "".
//                OCJ_REFUSE_ZERO: does nothing and returns 0.
//                OCJ_WRAP: works with the limits its description names (see the
//                lists below and opencj_mapapi.cpp).
//   category     groups the entry in the documentation.
//   description  one plain sentence for mappers: what it does, or why it is not
//                allowed.
//
// A built-in that is not listed here does nothing in map scripts and returns
// undefined. Every refused call site is logged once when the map loads.
//
// OCJ_MAP_COMPAT_SCRIPT(path) names a stock (or old mod) script that old maps call
// but OpenCJ does not run. In a map's own scripts, a reference to it compiles to
// OpenCJ's stand-in ocj/compat/<path>, which offers the functions old maps use. CoD4's
// own stock scripts keep using the real file.

#ifndef OCJ_MAP_FUNCTION
#define OCJ_MAP_FUNCTION(name, policy, category, description)
#endif
#ifndef OCJ_MAP_METHOD
#define OCJ_MAP_METHOD(name, policy, category, description)
#endif
#ifndef OCJ_MAP_COMPAT_SCRIPT
#define OCJ_MAP_COMPAT_SCRIPT(path)
#endif
#ifndef OCJ_MAP_SHARED_FIELD
#define OCJ_MAP_SHARED_FIELD(name)
#endif
#ifndef OCJ_MAP_READABLE_DVAR
#define OCJ_MAP_READABLE_DVAR(name)
#endif
#ifndef OCJ_MAP_SERVER_DVAR
#define OCJ_MAP_SERVER_DVAR(name)
#endif
#ifndef OCJ_MAP_MOVEMENT_DVAR
#define OCJ_MAP_MOVEMENT_DVAR(name)
#endif
#ifndef OCJ_MAP_CLIENT_DVAR
#define OCJ_MAP_CLIENT_DVAR(pattern)
#endif
#ifndef OCJ_MAP_WEAPON
#define OCJ_MAP_WEAPON(map, weapon)
#endif
#ifndef OCJ_CORE_READABLE_DVAR
#define OCJ_CORE_READABLE_DVAR(name)
#endif
#ifndef OCJ_MAP_RESERVED_EVENT
#define OCJ_MAP_RESERVED_EVENT(name)
#endif

// ---------------------------------------------------------------- maths
OCJ_MAP_FUNCTION("abs", OCJ_ALLOW, "maths", "Absolute value of a number.")
OCJ_MAP_FUNCTION("acos", OCJ_ALLOW, "maths", "Arc cosine, in degrees.")
OCJ_MAP_FUNCTION("asin", OCJ_ALLOW, "maths", "Arc sine, in degrees.")
OCJ_MAP_FUNCTION("atan", OCJ_ALLOW, "maths", "Arc tangent, in degrees.")
OCJ_MAP_FUNCTION("ceil", OCJ_ALLOW, "maths", "Rounds a number up.")
OCJ_MAP_FUNCTION("cos", OCJ_ALLOW, "maths", "Cosine of an angle in degrees.")
OCJ_MAP_FUNCTION("floor", OCJ_ALLOW, "maths", "Rounds a number down.")
OCJ_MAP_FUNCTION("float", OCJ_ALLOW, "maths", "Turns a value into a decimal number.")
OCJ_MAP_FUNCTION("int", OCJ_ALLOW, "maths", "Turns a value into a whole number.")
OCJ_MAP_FUNCTION("max", OCJ_ALLOW, "maths", "The larger of two numbers.")
OCJ_MAP_FUNCTION("min", OCJ_ALLOW, "maths", "The smaller of two numbers.")
OCJ_MAP_FUNCTION("pow", OCJ_ALLOW, "maths", "A number raised to a power.")
OCJ_MAP_FUNCTION("sin", OCJ_ALLOW, "maths", "Sine of an angle in degrees.")
OCJ_MAP_FUNCTION("sqrt", OCJ_ALLOW, "maths", "Square root.")
OCJ_MAP_FUNCTION("tan", OCJ_ALLOW, "maths", "Tangent of an angle in degrees.")
OCJ_MAP_FUNCTION("randomfloat", OCJ_ALLOW, "maths", "Random decimal number from 0 up to a maximum.")
OCJ_MAP_FUNCTION("randomfloatrange", OCJ_ALLOW, "maths", "Random decimal number between two values.")
OCJ_MAP_FUNCTION("randomint", OCJ_ALLOW, "maths", "Random whole number from 0 up to a maximum.")
OCJ_MAP_FUNCTION("randomintrange", OCJ_ALLOW, "maths", "Random whole number between two values.")

// ---------------------------------------------------------------- vectors and angles
OCJ_MAP_FUNCTION("anglestoforward", OCJ_ALLOW, "vectors", "Forward direction of a set of angles.")
OCJ_MAP_FUNCTION("anglestoright", OCJ_ALLOW, "vectors", "Right direction of a set of angles.")
OCJ_MAP_FUNCTION("anglestoup", OCJ_ALLOW, "vectors", "Up direction of a set of angles.")
OCJ_MAP_FUNCTION("combineangles", OCJ_ALLOW, "vectors", "Combines two rotations.")
OCJ_MAP_FUNCTION("distance", OCJ_ALLOW, "vectors", "Distance between two points.")
OCJ_MAP_FUNCTION("distance2d", OCJ_ALLOW, "vectors", "Horizontal distance between two points.")
OCJ_MAP_FUNCTION("distancesquared", OCJ_ALLOW, "vectors", "Squared distance between two points.")
OCJ_MAP_FUNCTION("length", OCJ_ALLOW, "vectors", "Length of a vector.")
OCJ_MAP_FUNCTION("lengthsquared", OCJ_ALLOW, "vectors", "Squared length of a vector.")
OCJ_MAP_FUNCTION("pointonsegmentnearesttopoint", OCJ_ALLOW, "vectors", "Nearest point on a line segment.")
OCJ_MAP_FUNCTION("vectoradd", OCJ_ALLOW, "vectors", "Adds two vectors.")
OCJ_MAP_FUNCTION("vectordot", OCJ_ALLOW, "vectors", "Dot product of two vectors.")
OCJ_MAP_FUNCTION("vectorfromlinetopoint", OCJ_ALLOW, "vectors", "Vector from a line to a point.")
OCJ_MAP_FUNCTION("vectorlerp", OCJ_ALLOW, "vectors", "Point between two vectors.")
OCJ_MAP_FUNCTION("vectornormalize", OCJ_ALLOW, "vectors", "Vector of length 1 in the same direction.")
OCJ_MAP_FUNCTION("vectortoangles", OCJ_ALLOW, "vectors", "Angles that point along a vector.")
OCJ_MAP_FUNCTION("closer", OCJ_ALLOW, "vectors", "Whether the first point is closer to a reference point than the second.")

// ---------------------------------------------------------------- values and text
OCJ_MAP_FUNCTION("getarraykeys", OCJ_ALLOW, "values", "The keys of an array.")
OCJ_MAP_FUNCTION("isarray", OCJ_ALLOW, "values", "Whether a value is an array.")
OCJ_MAP_FUNCTION("isdefined", OCJ_ALLOW, "values", "Whether a value is defined.")
OCJ_MAP_FUNCTION("isentity", OCJ_ALLOW, "values", "Whether a value is an entity.")
OCJ_MAP_FUNCTION("isfloat", OCJ_ALLOW, "values", "Whether a value is a decimal number.")
OCJ_MAP_FUNCTION("isint", OCJ_ALLOW, "values", "Whether a value is a whole number.")
OCJ_MAP_FUNCTION("isstring", OCJ_ALLOW, "values", "Whether a value is a string.")
OCJ_MAP_FUNCTION("isvector", OCJ_ALLOW, "values", "Whether a value is a vector.")
OCJ_MAP_FUNCTION("spawnstruct", OCJ_ALLOW, "values", "Creates an empty struct for the map's own data.")
OCJ_MAP_FUNCTION("getsubstr", OCJ_ALLOW, "text", "Part of a string.")
OCJ_MAP_FUNCTION("issubstr", OCJ_ALLOW, "text", "Whether a string contains another.")
OCJ_MAP_FUNCTION("strtok", OCJ_ALLOW, "text", "Splits a string into parts.")
OCJ_MAP_FUNCTION("tolower", OCJ_ALLOW, "text", "Lower-case copy of a string.")
OCJ_MAP_FUNCTION("toupper", OCJ_ALLOW, "text", "Upper-case copy of a string.")
OCJ_MAP_FUNCTION("strcolorstrip", OCJ_ALLOW, "text", "A string without colour codes.")
OCJ_MAP_FUNCTION("timetostring", OCJ_ALLOW, "text", "Formats a time as text.")
OCJ_MAP_FUNCTION("tablelookup", OCJ_ALLOW, "text", "Looks up a value in a string table shipped with the map.")
OCJ_MAP_FUNCTION("tablelookupistring", OCJ_ALLOW, "text", "Looks up a localized string in a string table shipped with the map.")

// ---------------------------------------------------------------- time
OCJ_MAP_FUNCTION("gettime", OCJ_ALLOW, "time", "Server time in milliseconds.")

// ---------------------------------------------------------------- entities
OCJ_MAP_FUNCTION("getent", OCJ_ALLOW, "entities", "Finds one entity by a key and value, for example its targetname.")
OCJ_MAP_FUNCTION("getentarray", OCJ_ALLOW, "entities", "Finds all entities with a key and value.")
OCJ_MAP_FUNCTION("getentbynum", OCJ_ALLOW, "entities", "Finds an entity by its number.")
OCJ_MAP_FUNCTION("getbrushmodelcenter", OCJ_ALLOW, "entities", "Centre of a brush model.")
OCJ_MAP_FUNCTION("isalive", OCJ_ALLOW, "entities", "Whether an entity is alive.")
OCJ_MAP_FUNCTION("isplayer", OCJ_ALLOW, "entities", "Whether an entity is a player.")
OCJ_MAP_FUNCTION("spawn", OCJ_ALLOW, "entities", "Creates a script entity such as a script_model or trigger.")
OCJ_MAP_FUNCTION("positionwouldtelefrag", OCJ_ALLOW, "entities", "Whether a player standing at a point would overlap another player.")
OCJ_MAP_METHOD("delete", OCJ_ALLOW, "entities", "Removes an entity the map owns.")
OCJ_MAP_METHOD("hide", OCJ_ALLOW, "entities", "Hides an entity.")
OCJ_MAP_METHOD("show", OCJ_ALLOW, "entities", "Shows a hidden entity.")
OCJ_MAP_METHOD("hidepart", OCJ_ALLOW, "entities", "Hides part of a model.")
OCJ_MAP_METHOD("showpart", OCJ_ALLOW, "entities", "Shows part of a model.")
OCJ_MAP_METHOD("showallparts", OCJ_ALLOW, "entities", "Shows all parts of a model.")
OCJ_MAP_METHOD("showtoplayer", OCJ_ALLOW, "entities", "Shows an entity to one player only.")
OCJ_MAP_METHOD("solid", OCJ_ALLOW, "entities", "Makes an entity solid.")
OCJ_MAP_METHOD("notsolid", OCJ_ALLOW, "entities", "Makes an entity passable.")
OCJ_MAP_METHOD("setcontents", OCJ_ALLOW, "entities", "Sets what an entity collides with.")
OCJ_MAP_METHOD("setmodel", OCJ_ALLOW, "entities", "Changes an entity's model.")
OCJ_MAP_METHOD("attach", OCJ_ALLOW, "entities", "Attaches a model to an entity.")
OCJ_MAP_METHOD("detach", OCJ_ALLOW, "entities", "Removes an attached model.")
OCJ_MAP_METHOD("detachall", OCJ_ALLOW, "entities", "Removes all attached models.")
OCJ_MAP_METHOD("getattachsize", OCJ_ALLOW, "entities", "Number of attached models.")
OCJ_MAP_METHOD("getattachmodelname", OCJ_ALLOW, "entities", "Name of an attached model.")
OCJ_MAP_METHOD("getattachtagname", OCJ_ALLOW, "entities", "Tag of an attached model.")
OCJ_MAP_METHOD("getattachignorecollision", OCJ_ALLOW, "entities", "Whether an attached model ignores collision.")
OCJ_MAP_METHOD("getentitynumber", OCJ_ALLOW, "entities", "An entity's number.")
OCJ_MAP_METHOD("getorigin", OCJ_ALLOW, "entities", "An entity's position.")
OCJ_MAP_METHOD("gettagorigin", OCJ_ALLOW, "entities", "Position of a tag on a model.")
OCJ_MAP_METHOD("gettagangles", OCJ_ALLOW, "entities", "Angles of a tag on a model.")
OCJ_MAP_METHOD("linkto", OCJ_ALLOW, "entities", "Links an entity to another so it moves with it.")
OCJ_MAP_METHOD("unlink", OCJ_ALLOW, "entities", "Removes a link.")
OCJ_MAP_METHOD("enablelinkto", OCJ_ALLOW, "entities", "Allows a trigger to be linked.")
OCJ_MAP_METHOD("clonebrushmodeltoscriptmodel", OCJ_ALLOW, "entities", "Copies a brush model's shape to a script model.")
OCJ_MAP_METHOD("setcandamage", OCJ_ALLOW, "entities", "Whether an entity takes damage.")
OCJ_MAP_METHOD("radiusdamage", OCJ_ALLOW, "entities", "Damages entities around a point.")

// ---------------------------------------------------------------- triggers
OCJ_MAP_METHOD("istouching", OCJ_ALLOW, "triggers", "Whether an entity touches another, for example a player a trigger.")
OCJ_MAP_METHOD("sethintstring", OCJ_ALLOW, "triggers", "Text shown when a player looks at a use trigger.")
OCJ_MAP_METHOD("setcursorhint", OCJ_ALLOW, "triggers", "Icon shown when a player looks at a use trigger.")
OCJ_MAP_METHOD("usetriggerrequirelookat", OCJ_ALLOW, "triggers", "Use trigger works only while the player looks at it.")
OCJ_MAP_METHOD("setteamfortrigger", OCJ_ALLOW, "triggers", "Limits a trigger to a team.")

// ---------------------------------------------------------------- movers
OCJ_MAP_METHOD("moveto", OCJ_ALLOW, "movers", "Moves an entity to a point over time.")
OCJ_MAP_METHOD("movex", OCJ_ALLOW, "movers", "Moves an entity along x over time.")
OCJ_MAP_METHOD("movey", OCJ_ALLOW, "movers", "Moves an entity along y over time.")
OCJ_MAP_METHOD("movez", OCJ_ALLOW, "movers", "Moves an entity along z over time.")
OCJ_MAP_METHOD("movegravity", OCJ_ALLOW, "movers", "Throws an entity under gravity.")
OCJ_MAP_METHOD("rotateto", OCJ_ALLOW, "movers", "Rotates an entity to angles over time.")
OCJ_MAP_METHOD("rotatepitch", OCJ_ALLOW, "movers", "Rotates an entity's pitch over time.")
OCJ_MAP_METHOD("rotateyaw", OCJ_ALLOW, "movers", "Rotates an entity's yaw over time.")
OCJ_MAP_METHOD("rotateroll", OCJ_ALLOW, "movers", "Rotates an entity's roll over time.")
OCJ_MAP_METHOD("rotatevelocity", OCJ_ALLOW, "movers", "Spins an entity at a speed for a time.")
OCJ_MAP_METHOD("physicslaunch", OCJ_ALLOW, "movers", "Throws a physics model.")

// ---------------------------------------------------------------- vehicles and turrets
OCJ_MAP_FUNCTION("spawnhelicopter", OCJ_ALLOW, "vehicles", "Creates a helicopter for map scenery.")
OCJ_MAP_FUNCTION("spawnvehicle", OCJ_ALLOW, "vehicles", "Creates a vehicle for map scenery.")
OCJ_MAP_METHOD("setspeed", OCJ_ALLOW, "vehicles", "Vehicle speed.")
OCJ_MAP_METHOD("setvehgoalpos", OCJ_ALLOW, "vehicles", "Where a vehicle drives or flies to.")
OCJ_MAP_METHOD("setyawspeed", OCJ_ALLOW, "vehicles", "How fast a vehicle turns.")
OCJ_MAP_METHOD("setmaxpitchroll", OCJ_ALLOW, "vehicles", "How far a helicopter tilts.")
OCJ_MAP_METHOD("setneargoalnotifydist", OCJ_ALLOW, "vehicles", "Distance at which a vehicle reports reaching its goal.")
OCJ_MAP_METHOD("settargetyaw", OCJ_ALLOW, "vehicles", "Direction a vehicle turns to.")
OCJ_MAP_METHOD("cleartargetyaw", OCJ_ALLOW, "vehicles", "Clears a vehicle's target direction.")
OCJ_MAP_METHOD("setgoalyaw", OCJ_ALLOW, "vehicles", "Direction a vehicle faces at its goal.")
OCJ_MAP_METHOD("cleargoalyaw", OCJ_ALLOW, "vehicles", "Clears a vehicle's goal direction.")
OCJ_MAP_METHOD("setturningability", OCJ_ALLOW, "vehicles", "How sharply a vehicle turns.")
OCJ_MAP_METHOD("sethoverparams", OCJ_ALLOW, "vehicles", "How a helicopter hovers.")
OCJ_MAP_METHOD("setdamagestage", OCJ_ALLOW, "vehicles", "Damage look of a vehicle.")
OCJ_MAP_METHOD("setturrettargetent", OCJ_ALLOW, "vehicles", "What a scenery turret aims at.")
OCJ_MAP_METHOD("setturrettargetvec", OCJ_ALLOW, "vehicles", "Where a scenery turret aims.")
OCJ_MAP_METHOD("clearturrettarget", OCJ_ALLOW, "vehicles", "Stops a scenery turret aiming.")

// ---------------------------------------------------------------- effects, visions and fog
OCJ_MAP_FUNCTION("loadfx", OCJ_ALLOW, "effects", "Loads an effect at map start.")
OCJ_MAP_FUNCTION("playfx", OCJ_ALLOW, "effects", "Plays an effect at a point.")
OCJ_MAP_FUNCTION("playfxontag", OCJ_ALLOW, "effects", "Plays an effect on a model tag.")
OCJ_MAP_FUNCTION("playloopedfx", OCJ_ALLOW, "effects", "Plays an effect again and again.")
OCJ_MAP_FUNCTION("spawnfx", OCJ_ALLOW, "effects", "Creates an effect entity.")
OCJ_MAP_FUNCTION("triggerfx", OCJ_ALLOW, "effects", "Starts an effect entity.")
OCJ_MAP_FUNCTION("physicsexplosionsphere", OCJ_ALLOW, "effects", "Pushes physics models away from a point.")
OCJ_MAP_FUNCTION("physicsexplosioncylinder", OCJ_ALLOW, "effects", "Pushes physics models away from an axis.")
OCJ_MAP_FUNCTION("physicsjolt", OCJ_ALLOW, "effects", "Shakes physics models.")
OCJ_MAP_FUNCTION("visionsetnaked", OCJ_ALLOW, "effects", "Changes the map's vision for everyone.")
OCJ_MAP_FUNCTION("visionsetnight", OCJ_ALLOW, "effects", "Changes the map's night vision.")
OCJ_MAP_FUNCTION("setexpfog", OCJ_ALLOW, "effects", "Changes the map's fog.")
OCJ_MAP_FUNCTION("earthquake", OCJ_REFUSE, "effects", "Shakes every player in a radius, so one player can shake everybody; use ocjScreenShake for one player.")
OCJ_MAP_METHOD("setpulsefx", OCJ_ALLOW, "effects", "Pulsing text effect on a HUD element.")
OCJ_MAP_METHOD("shellshock", OCJ_ALLOW, "effects", "Plays a shellshock effect on one player.")
OCJ_MAP_METHOD("stopshellshock", OCJ_ALLOW, "effects", "Ends a shellshock effect.")
OCJ_MAP_METHOD("setdepthoffield", OCJ_ALLOW, "effects", "Depth of field for one player.")
OCJ_MAP_METHOD("playrumbleonentity", OCJ_ALLOW, "effects", "Controller rumble at an entity.")
OCJ_MAP_METHOD("playrumblelooponentity", OCJ_ALLOW, "effects", "Repeating controller rumble at an entity.")
OCJ_MAP_METHOD("stoprumble", OCJ_ALLOW, "effects", "Stops a rumble.")
OCJ_MAP_FUNCTION("playrumbleonposition", OCJ_ALLOW, "effects", "Controller rumble at a point.")

// ---------------------------------------------------------------- sounds and music
OCJ_MAP_FUNCTION("ambientplay", OCJ_WRAP, "sounds", "Starts the map's background track for players with map music on.")
OCJ_MAP_FUNCTION("ambientstop", OCJ_WRAP, "sounds", "Stops the map's background track.")
OCJ_MAP_FUNCTION("musicplay", OCJ_WRAP, "sounds", "Starts map music for players with map music on.")
OCJ_MAP_FUNCTION("musicstop", OCJ_WRAP, "sounds", "Stops map music.")
OCJ_MAP_FUNCTION("soundexists", OCJ_ALLOW, "sounds", "Whether a sound exists.")
OCJ_MAP_METHOD("playsound", OCJ_WRAP, "sounds", "Plays a sound at an entity, for players with map sounds on.")
OCJ_MAP_METHOD("playsoundasmaster", OCJ_WRAP, "sounds", "Plays a sound at an entity at full volume, for players with map sounds on.")
OCJ_MAP_METHOD("playsoundtoplayer", OCJ_WRAP, "sounds", "Plays a sound at an entity for one player, if their map sounds are on.")
OCJ_MAP_METHOD("playloopsound", OCJ_WRAP, "sounds", "Plays a repeating sound at an entity, for players with map sounds on.")
OCJ_MAP_METHOD("stoploopsound", OCJ_ALLOW, "sounds", "Stops a repeating sound.")
OCJ_MAP_METHOD("playlocalsound", OCJ_WRAP, "sounds", "Plays a sound for one player only, if their map sounds are on.")
OCJ_MAP_METHOD("stoplocalsound", OCJ_ALLOW, "sounds", "Stops a sound for one player.")

// ---------------------------------------------------------------- messages and HUD
OCJ_MAP_FUNCTION("iprintln", OCJ_ALLOW, "messages", "Message for every player at the bottom left. Prefer player iPrintLn.")
OCJ_MAP_FUNCTION("iprintlnbold", OCJ_ALLOW, "messages", "Message for every player in the centre. Prefer player iPrintLnBold.")
OCJ_MAP_METHOD("iprintln", OCJ_ALLOW, "messages", "Message for one player at the bottom left.")
OCJ_MAP_METHOD("iprintlnbold", OCJ_ALLOW, "messages", "Message for one player in the centre.")
OCJ_MAP_FUNCTION("newhudelem", OCJ_ALLOW, "hud", "Creates a HUD element every player sees.")
OCJ_MAP_FUNCTION("newclienthudelem", OCJ_ALLOW, "hud", "Creates a HUD element for one player.")
OCJ_MAP_FUNCTION("newteamhudelem", OCJ_ALLOW, "hud", "Creates a HUD element for one team.")
OCJ_MAP_METHOD("destroy", OCJ_ALLOW, "hud", "Removes a HUD element.")
OCJ_MAP_METHOD("settext", OCJ_ALLOW, "hud", "Text of a HUD element.")
OCJ_MAP_METHOD("setshader", OCJ_ALLOW, "hud", "Picture of a HUD element.")
OCJ_MAP_METHOD("setvalue", OCJ_ALLOW, "hud", "Number shown by a HUD element.")
OCJ_MAP_METHOD("settimer", OCJ_ALLOW, "hud", "Count-down shown by a HUD element.")
OCJ_MAP_METHOD("settimerup", OCJ_ALLOW, "hud", "Count-up shown by a HUD element.")
OCJ_MAP_METHOD("settenthstimer", OCJ_ALLOW, "hud", "Count-down in tenths shown by a HUD element.")
OCJ_MAP_METHOD("settenthstimerup", OCJ_ALLOW, "hud", "Count-up in tenths shown by a HUD element.")
OCJ_MAP_METHOD("setclock", OCJ_ALLOW, "hud", "Clock shown by a HUD element.")
OCJ_MAP_METHOD("setclockup", OCJ_ALLOW, "hud", "Clock counting up shown by a HUD element.")
OCJ_MAP_METHOD("setplayernamestring", OCJ_ALLOW, "hud", "Player name shown by a HUD element.")
OCJ_MAP_METHOD("setmapnamestring", OCJ_ALLOW, "hud", "Map name shown by a HUD element.")
OCJ_MAP_METHOD("setgametypestring", OCJ_ALLOW, "hud", "Game type name shown by a HUD element.")
OCJ_MAP_METHOD("setwaypoint", OCJ_ALLOW, "hud", "Turns a HUD element into a world waypoint.")
OCJ_MAP_METHOD("fadeovertime", OCJ_ALLOW, "hud", "Fades a HUD element.")
OCJ_MAP_METHOD("moveovertime", OCJ_ALLOW, "hud", "Moves a HUD element.")
OCJ_MAP_METHOD("scaleovertime", OCJ_ALLOW, "hud", "Resizes a HUD element.")
OCJ_MAP_METHOD("clearalltextafterhudelem", OCJ_ALLOW, "hud", "Frees text used by HUD elements.")
OCJ_MAP_FUNCTION("objective_add", OCJ_ALLOW, "hud", "Adds a compass objective.")
OCJ_MAP_FUNCTION("objective_delete", OCJ_ALLOW, "hud", "Removes a compass objective.")
OCJ_MAP_FUNCTION("objective_icon", OCJ_ALLOW, "hud", "Icon of a compass objective.")
OCJ_MAP_FUNCTION("objective_position", OCJ_ALLOW, "hud", "Position of a compass objective.")
OCJ_MAP_FUNCTION("objective_onentity", OCJ_ALLOW, "hud", "Makes a compass objective follow an entity.")
OCJ_MAP_FUNCTION("objective_state", OCJ_ALLOW, "hud", "State of a compass objective.")
OCJ_MAP_FUNCTION("objective_team", OCJ_ALLOW, "hud", "Team that sees a compass objective.")
OCJ_MAP_FUNCTION("objective_current", OCJ_ALLOW, "hud", "Marks compass objectives as current.")
OCJ_MAP_FUNCTION("setmapcenter", OCJ_ALLOW, "hud", "Centre of the compass map.")
OCJ_MAP_FUNCTION("getnorthyaw", OCJ_ALLOW, "hud", "Direction of north on the compass.")

// ---------------------------------------------------------------- loading assets at map start
OCJ_MAP_FUNCTION("precachemodel", OCJ_ALLOW, "precache", "Loads a model at map start.")
OCJ_MAP_FUNCTION("precacheshader", OCJ_ALLOW, "precache", "Loads a picture at map start.")
OCJ_MAP_FUNCTION("precachestring", OCJ_ALLOW, "precache", "Loads a localized string at map start.")
OCJ_MAP_FUNCTION("precacheshellshock", OCJ_ALLOW, "precache", "Loads a shellshock at map start.")
OCJ_MAP_FUNCTION("precacheitem", OCJ_ALLOW, "precache", "Loads a weapon at map start.")
OCJ_MAP_FUNCTION("precacherumble", OCJ_ALLOW, "precache", "Loads a rumble at map start.")
OCJ_MAP_FUNCTION("precacheheadicon", OCJ_ALLOW, "precache", "Loads a head icon at map start.")
OCJ_MAP_FUNCTION("precachestatusicon", OCJ_ALLOW, "precache", "Loads a scoreboard icon at map start.")
OCJ_MAP_FUNCTION("precachemenu", OCJ_REFUSE, "precache", "Map menus can run console commands on players' games, so maps may not use menus.")

// ---------------------------------------------------------------- traces
OCJ_MAP_FUNCTION("bullettrace", OCJ_ALLOW, "traces", "Traces a line through the world.")
OCJ_MAP_FUNCTION("bullettracepassed", OCJ_ALLOW, "traces", "Whether a line is free.")
OCJ_MAP_FUNCTION("sighttracepassed", OCJ_ALLOW, "traces", "Whether one point can see another.")
OCJ_MAP_FUNCTION("physicstrace", OCJ_ALLOW, "traces", "Traces a box through the world.")
OCJ_MAP_FUNCTION("playerphysicstrace", OCJ_ALLOW, "traces", "Traces a player-sized box through the world.")
OCJ_MAP_METHOD("sightconetrace", OCJ_ALLOW, "traces", "How visible a point is from an entity.")

// ---------------------------------------------------------------- players
OCJ_MAP_METHOD("getvelocity", OCJ_ALLOW, "players", "A player's velocity.")
OCJ_MAP_METHOD("getplayerangles", OCJ_ALLOW, "players", "Where a player looks.")
OCJ_MAP_METHOD("geteye", OCJ_ALLOW, "players", "Position of a player's eyes.")
OCJ_MAP_METHOD("getstance", OCJ_ALLOW, "players", "Whether a player stands, crouches or lies down.")
OCJ_MAP_METHOD("iscrouching", OCJ_ALLOW, "players", "Whether a player crouches.")
OCJ_MAP_METHOD("isproning", OCJ_ALLOW, "players", "Whether a player lies down.")
OCJ_MAP_METHOD("isstanding", OCJ_ALLOW, "players", "Whether a player stands.")
OCJ_MAP_METHOD("isonground", OCJ_ALLOW, "players", "Whether a player stands on the ground.")
OCJ_MAP_METHOD("isonladder", OCJ_ALLOW, "players", "Whether a player is on a ladder.")
OCJ_MAP_METHOD("ismantling", OCJ_ALLOW, "players", "Whether a player is climbing over an edge.")
OCJ_MAP_METHOD("isinads", OCJ_ALLOW, "players", "Whether a player aims down the sights.")
OCJ_MAP_METHOD("playerads", OCJ_ALLOW, "players", "How far a player aims down the sights.")
OCJ_MAP_METHOD("getnormalhealth", OCJ_ALLOW, "players", "A player's health as a fraction.")
OCJ_MAP_METHOD("usebuttonpressed", OCJ_ALLOW, "players", "Whether a player holds the use key.")
OCJ_MAP_METHOD("attackbuttonpressed", OCJ_ALLOW, "players", "Whether a player holds the attack key.")
OCJ_MAP_METHOD("adsbuttonpressed", OCJ_ALLOW, "players", "Whether a player holds the aim key.")
OCJ_MAP_METHOD("aimbuttonpressed", OCJ_ALLOW, "players", "Whether a player holds the aim key.")
OCJ_MAP_METHOD("meleebuttonpressed", OCJ_ALLOW, "players", "Whether a player holds the melee key.")
OCJ_MAP_METHOD("fragbuttonpressed", OCJ_ALLOW, "players", "Whether a player holds the grenade key.")
OCJ_MAP_METHOD("secondaryoffhandbuttonpressed", OCJ_ALLOW, "players", "Whether a player holds the special grenade key.")
OCJ_MAP_METHOD("jumpbuttonpressed", OCJ_ALLOW, "players", "Whether a player holds the jump key.")
OCJ_MAP_METHOD("reloadbuttonpressed", OCJ_ALLOW, "players", "Whether a player holds the reload key.")
OCJ_MAP_METHOD("leanleftbuttonpressed", OCJ_ALLOW, "players", "Whether a player holds lean left.")
OCJ_MAP_METHOD("leanrightbuttonpressed", OCJ_ALLOW, "players", "Whether a player holds lean right.")
OCJ_MAP_METHOD("holdbreathbuttonpressed", OCJ_ALLOW, "players", "Whether a player holds the hold-breath key.")
OCJ_MAP_METHOD("forwardbuttonpressed", OCJ_ALLOW, "players", "Whether a player moves forward.")
OCJ_MAP_METHOD("backbuttonpressed", OCJ_ALLOW, "players", "Whether a player moves back.")
OCJ_MAP_METHOD("moveleftbuttonpressed", OCJ_ALLOW, "players", "Whether a player moves left.")
OCJ_MAP_METHOD("moverightbuttonpressed", OCJ_ALLOW, "players", "Whether a player moves right.")
OCJ_MAP_METHOD("leftbuttonpressed", OCJ_ALLOW, "players", "Whether a player moves left.")
OCJ_MAP_METHOD("rightbuttonpressed", OCJ_ALLOW, "players", "Whether a player moves right.")
OCJ_MAP_METHOD("buttonpressed", OCJ_ALLOW, "players", "Whether a key is held (test servers only in stock CoD4).")
OCJ_MAP_METHOD("setorigin", OCJ_WRAP, "players", "Moves an entity, or a player OpenCJ allows to be moved, to a point.")
OCJ_MAP_METHOD("setplayerangles", OCJ_WRAP, "players", "Turns the view of a player OpenCJ allows to be moved.")
OCJ_MAP_METHOD("setoriginandangles", OCJ_WRAP, "players", "Moves a player OpenCJ allows to be moved and turns the view at once.")
OCJ_MAP_METHOD("setvelocity", OCJ_ALLOW, "players", "Sets a player's velocity.")
OCJ_MAP_METHOD("setmovespeedscale", OCJ_ALLOW, "players", "Scales a player's ground speed.")
OCJ_MAP_METHOD("allowjump", OCJ_ALLOW, "players", "Allows or stops jumping.")
OCJ_MAP_METHOD("allowsprint", OCJ_ALLOW, "players", "Allows or stops sprinting.")
OCJ_MAP_METHOD("allowads", OCJ_ALLOW, "players", "Allows or stops aiming down the sights.")
OCJ_MAP_METHOD("freezecontrols", OCJ_ALLOW, "players", "Freezes or frees a player's controls.")
OCJ_MAP_METHOD("finishplayerdamage", OCJ_WRAP, "players", "Damages a player; a g_knockback the map stored pushes only this player.")
OCJ_MAP_METHOD("suicide", OCJ_ALLOW, "players", "Kills a player, for example in a death trigger.")
OCJ_MAP_METHOD("cloneplayer", OCJ_ALLOW, "players", "Leaves a copy of a player's body.")
OCJ_MAP_METHOD("startragdoll", OCJ_ALLOW, "players", "Lets a body fall as a ragdoll.")
OCJ_MAP_METHOD("setviewmodel", OCJ_ALLOW, "players", "Changes a player's arms model.")
OCJ_MAP_METHOD("getviewmodel", OCJ_ALLOW, "players", "A player's arms model.")
OCJ_MAP_METHOD("viewkick", OCJ_ALLOW, "players", "Kicks one player's view.")
OCJ_MAP_METHOD("getguid", OCJ_REFUSE_EMPTY_STRING, "players", "Map privileges for particular players have no place on OpenCJ; returns an empty string.")
OCJ_MAP_METHOD("getstat", OCJ_REFUSE_ZERO, "players", "Player statistics belong to OpenCJ; returns 0.")
OCJ_MAP_METHOD("setstat", OCJ_REFUSE, "players", "Player statistics belong to OpenCJ.")
OCJ_MAP_METHOD("setrank", OCJ_REFUSE, "players", "Player ranks belong to OpenCJ.")
OCJ_MAP_METHOD("spawn", OCJ_WRAP, "players", "OpenCJ decides when players spawn; in old maps this moves the player like setOriginAndAngles.")
OCJ_MAP_METHOD("allowspectateteam", OCJ_REFUSE, "players", "Teams and spectating belong to OpenCJ.")
OCJ_MAP_METHOD("setperk", OCJ_REFUSE, "players", "Perks change movement and belong to OpenCJ.")
OCJ_MAP_METHOD("unsetperk", OCJ_REFUSE, "players", "Perks change movement and belong to OpenCJ.")
OCJ_MAP_METHOD("clearperks", OCJ_REFUSE, "players", "Perks change movement and belong to OpenCJ.")
OCJ_MAP_METHOD("setclientdvar", OCJ_WRAP, "players", "Changes one of the listed visual settings in a player's game.")
OCJ_MAP_METHOD("setclientdvars", OCJ_WRAP, "players", "Changes several of the listed visual settings in a player's game.")
OCJ_MAP_METHOD("openmenu", OCJ_REFUSE, "players", "Map menus can run console commands on players' games, so maps may not use menus.")
OCJ_MAP_METHOD("openmenunomouse", OCJ_REFUSE, "players", "Map menus can run console commands on players' games, so maps may not use menus.")
OCJ_MAP_METHOD("closemenu", OCJ_REFUSE, "players", "Menus belong to OpenCJ.")
OCJ_MAP_METHOD("closeingamemenu", OCJ_REFUSE, "players", "Menus belong to OpenCJ.")

// ---------------------------------------------------------------- weapons
OCJ_MAP_METHOD("getcurrentweapon", OCJ_ALLOW, "weapons", "The weapon a player holds.")
OCJ_MAP_METHOD("getcurrentoffhand", OCJ_ALLOW, "weapons", "A player's current grenade type.")
OCJ_MAP_METHOD("hasweapon", OCJ_ALLOW, "weapons", "Whether a player has a weapon.")
OCJ_MAP_METHOD("getweaponslist", OCJ_ALLOW, "weapons", "A player's weapons.")
OCJ_MAP_METHOD("getweaponslistprimaries", OCJ_ALLOW, "weapons", "A player's main weapons.")
OCJ_MAP_METHOD("getweaponammoclip", OCJ_ALLOW, "weapons", "Ammunition in a weapon's clip.")
OCJ_MAP_METHOD("getweaponammostock", OCJ_ALLOW, "weapons", "Spare ammunition of a weapon.")
OCJ_MAP_METHOD("getammocount", OCJ_ALLOW, "weapons", "Total ammunition of a weapon.")
OCJ_MAP_METHOD("giveweapon", OCJ_WRAP, "weapons", "Gives a player one of the reviewed weapons of this map.")
OCJ_MAP_METHOD("takeweapon", OCJ_WRAP, "weapons", "Takes one of the reviewed weapons of this map from a player.")
OCJ_MAP_METHOD("takeallweapons", OCJ_REFUSE, "weapons", "A player's weapons belong to OpenCJ.")
OCJ_MAP_METHOD("switchtoweapon", OCJ_WRAP, "weapons", "Makes a player hold one of the reviewed weapons of this map.")
OCJ_MAP_METHOD("switchtooffhand", OCJ_REFUSE, "weapons", "A player's weapons belong to OpenCJ.")
OCJ_MAP_METHOD("givemaxammo", OCJ_WRAP, "weapons", "Fills the ammunition of one of the reviewed weapons of this map.")
OCJ_MAP_METHOD("givestartammo", OCJ_WRAP, "weapons", "Gives one of the reviewed weapons of this map its starting ammunition.")
OCJ_MAP_METHOD("setweaponammoclip", OCJ_WRAP, "weapons", "Ammunition in the clip of one of the reviewed weapons of this map.")
OCJ_MAP_METHOD("setweaponammostock", OCJ_WRAP, "weapons", "Spare ammunition of one of the reviewed weapons of this map.")
OCJ_MAP_METHOD("disableweapons", OCJ_ALLOW, "weapons", "Lowers a player's weapon.")
OCJ_MAP_METHOD("enableweapons", OCJ_ALLOW, "weapons", "Raises a player's weapon again.")
OCJ_MAP_FUNCTION("weaponclass", OCJ_ALLOW, "weapons", "Class of a weapon.")
OCJ_MAP_FUNCTION("weapontype", OCJ_ALLOW, "weapons", "Type of a weapon.")
OCJ_MAP_FUNCTION("weaponfiretime", OCJ_ALLOW, "weapons", "Time between a weapon's shots.")
OCJ_MAP_FUNCTION("weaponclipsize", OCJ_ALLOW, "weapons", "Clip size of a weapon.")
OCJ_MAP_FUNCTION("getweaponmodel", OCJ_ALLOW, "weapons", "Model of a weapon.")

// ---------------------------------------------------------------- server settings
OCJ_MAP_FUNCTION("getdvar", OCJ_WRAP, "settings", "Reads one of the map's own settings, or one of the few server settings maps may read.")
OCJ_MAP_FUNCTION("getdvarint", OCJ_WRAP, "settings", "Like getDvar, as a whole number.")
OCJ_MAP_FUNCTION("getdvarfloat", OCJ_WRAP, "settings", "Like getDvar, as a decimal number.")
OCJ_MAP_FUNCTION("setdvar", OCJ_WRAP, "settings", "Stores a setting in the map's own store; changes no server setting except the few listed.")
OCJ_MAP_FUNCTION("setarchive", OCJ_REFUSE, "settings", "Changes how the server stores settings.")
OCJ_MAP_FUNCTION("makedvarserverinfo", OCJ_REFUSE, "settings", "Changes what the server shows in server lists.")

// ---------------------------------------------------------------- debug output
OCJ_MAP_FUNCTION("print", OCJ_ALLOW, "debug", "Writes to the server console in developer mode.")
OCJ_MAP_FUNCTION("println", OCJ_ALLOW, "debug", "Writes a line to the server console in developer mode.")
OCJ_MAP_FUNCTION("assert", OCJ_ALLOW, "debug", "Stops a thread with an error when a condition is false (developer mode).")
OCJ_MAP_FUNCTION("assertex", OCJ_ALLOW, "debug", "Like assert, with a message.")
OCJ_MAP_FUNCTION("assertmsg", OCJ_ALLOW, "debug", "Stops a thread with a message (developer mode).")

// ---------------------------------------------------------------- not allowed
OCJ_MAP_FUNCTION("exec", OCJ_REFUSE, "server", "Runs console commands on the server.")
OCJ_MAP_FUNCTION("execex", OCJ_REFUSE, "server", "Runs console commands on the server.")
OCJ_MAP_FUNCTION("addscriptcommand", OCJ_REFUSE, "server", "Adds console commands to the server.")
OCJ_MAP_FUNCTION("kick", OCJ_REFUSE, "server", "Removes a player from the server.")
OCJ_MAP_FUNCTION("ban", OCJ_REFUSE, "server", "Bans a player from the server.")
OCJ_MAP_FUNCTION("map", OCJ_REFUSE, "server", "Changes the map.")
OCJ_MAP_FUNCTION("map_restart", OCJ_REFUSE, "server", "Restarts the map.")
OCJ_MAP_FUNCTION("exitlevel", OCJ_REFUSE, "server", "Ends the map.")
OCJ_MAP_FUNCTION("addtestclient", OCJ_REFUSE, "server", "Adds bots to the server.")
OCJ_MAP_FUNCTION("removetestclient", OCJ_REFUSE, "server", "Removes bots from the server.")
OCJ_MAP_FUNCTION("removealltestclients", OCJ_REFUSE, "server", "Removes bots from the server.")
OCJ_MAP_FUNCTION("logprint", OCJ_REFUSE, "server", "Writes to the server log that OpenCJ's tools read.")
OCJ_MAP_FUNCTION("logstring", OCJ_REFUSE, "server", "Writes to the server log that OpenCJ's tools read.")
OCJ_MAP_FUNCTION("openfile", OCJ_REFUSE, "files", "Opens files on the server.")
OCJ_MAP_FUNCTION("closefile", OCJ_REFUSE, "files", "Closes files on the server.")
OCJ_MAP_FUNCTION("fprintln", OCJ_REFUSE, "files", "Writes files on the server.")
OCJ_MAP_FUNCTION("fprintfields", OCJ_REFUSE, "files", "Writes files on the server.")
OCJ_MAP_FUNCTION("freadln", OCJ_REFUSE, "files", "Reads files on the server.")
OCJ_MAP_FUNCTION("fs_fopen", OCJ_REFUSE, "files", "Opens files on the server.")
OCJ_MAP_FUNCTION("fs_fclose", OCJ_REFUSE, "files", "Closes files on the server.")
OCJ_MAP_FUNCTION("fs_readline", OCJ_REFUSE, "files", "Reads files on the server.")
OCJ_MAP_FUNCTION("fs_writeline", OCJ_REFUSE, "files", "Writes files on the server.")
OCJ_MAP_FUNCTION("fs_testfile", OCJ_REFUSE, "files", "Looks for files on the server.")
OCJ_MAP_FUNCTION("fs_remove", OCJ_REFUSE, "files", "Deletes files on the server.")
OCJ_MAP_FUNCTION("fs_fcloseall", OCJ_REFUSE, "files", "Closes files on the server.")
OCJ_MAP_METHOD("clientcommand", OCJ_REFUSE, "server", "Runs commands as if a player typed them.")
OCJ_MAP_METHOD("sv_gamesendservercommand", OCJ_REFUSE, "server", "Sends raw commands to a player's game.")
OCJ_MAP_METHOD("setclientcvar", OCJ_REFUSE, "players", "Changes settings in a player's game.")
OCJ_MAP_METHOD("setclientcvars", OCJ_REFUSE, "players", "Changes settings in a player's game.")

// ---------------------------------------------------------------- stand-ins for scripts old maps call
OCJ_MAP_COMPAT_SCRIPT("maps/mp/_flashgrenades")
OCJ_MAP_COMPAT_SCRIPT("maps/mp/gametypes/_codjumper")
OCJ_MAP_COMPAT_SCRIPT("maps/mp/gametypes/_damagefeedback")
OCJ_MAP_COMPAT_SCRIPT("maps/mp/gametypes/_gameobjects")
OCJ_MAP_COMPAT_SCRIPT("maps/mp/gametypes/_globallogic")
OCJ_MAP_COMPAT_SCRIPT("maps/mp/gametypes/_hud_message")
OCJ_MAP_COMPAT_SCRIPT("maps/mp/gametypes/_shellshock")

// ---------------------------------------------------------------- dvars
// setDvar in a map script stores the value in the map's own dvar store (at most 64
// names, emptied at map change) and never changes a real dvar, except these:
OCJ_MAP_SERVER_DVAR("compassmaxrange")
// How strongly materials shine; the engine resets it at every map start and sends it
// to players (docs/reference/native/specular-scale.md).
OCJ_MAP_SERVER_DVAR("r_specularcolorscale")
// Map movement settings: stored like any map dvar; OpenCJ applies them to each
// player together with its own modes.
OCJ_MAP_MOVEMENT_DVAR("g_gravity")
OCJ_MAP_MOVEMENT_DVAR("g_speed")
// getDvar in a map script reads the map's own store first, then these real dvars.
// Anything else reads as "" (getDvarInt and getDvarFloat as 0).
OCJ_MAP_READABLE_DVAR("mapname")
OCJ_MAP_READABLE_DVAR("g_gametype")
OCJ_MAP_READABLE_DVAR("g_gravity")
OCJ_MAP_READABLE_DVAR("g_speed")
OCJ_MAP_READABLE_DVAR("jump_height")
OCJ_MAP_READABLE_DVAR("g_knockback")
// setClientDvar and setClientDvars change only these settings in players' games (a
// trailing * matches any ending). setClientDvars does nothing if any name is refused.
OCJ_MAP_CLIENT_DVAR("r_filmtweak*")
OCJ_MAP_CLIENT_DVAR("r_filmusetweaks")
OCJ_MAP_CLIENT_DVAR("r_filmenable")
OCJ_MAP_CLIENT_DVAR("r_glow*")
OCJ_MAP_CLIENT_DVAR("r_specular*")
OCJ_MAP_CLIENT_DVAR("r_blur")
OCJ_MAP_CLIENT_DVAR("r_distortion")
OCJ_MAP_CLIENT_DVAR("r_dof*")
OCJ_MAP_CLIENT_DVAR("r_drawdecals")
OCJ_MAP_CLIENT_DVAR("r_lighttweaksun*")
OCJ_MAP_CLIENT_DVAR("sm_*")
OCJ_MAP_CLIENT_DVAR("fx_enable")
OCJ_MAP_CLIENT_DVAR("cg_gun_*")

// ---------------------------------------------------------------- weapons
// Map scripts may give, take and switch only these weapons, on these maps, because
// the map's gameplay depends on them (decided 2026-12-16).
OCJ_MAP_WEAPON("mp_eb_explicitbouncers", "portal_gun_mp")
OCJ_MAP_WEAPON("mp_gamejump", "portal_gun_mp")
OCJ_MAP_WEAPON("mp_miner_r4", "pickaxe_mp")

// ---------------------------------------------------------------- shared fields
// OpenCJ's own scripts compile their custom field names to private names that map
// scripts cannot reach. These names stay shared on purpose: OpenCJ keeps them up to
// date for maps, as stock CoD4 game modes do, and never relies on their contents.
OCJ_MAP_SHARED_FIELD("players")

// ---------------------------------------------------------------- reserved events
// Events map scripts may not send, because the engine or OpenCJ's scripts wait for
// them. Maps can still wait for them. The OpenCJ part between the markers is
// generated from OpenCJ's scripts by dev-tools/scripts/build_mapper_docs.py.
OCJ_MAP_RESERVED_EVENT("begin")
OCJ_MAP_RESERVED_EVENT("connected")
OCJ_MAP_RESERVED_EVENT("connecting")
OCJ_MAP_RESERVED_EVENT("death")
OCJ_MAP_RESERVED_EVENT("disconnect")
OCJ_MAP_RESERVED_EVENT("game_ended")
OCJ_MAP_RESERVED_EVENT("joined_spectators")
OCJ_MAP_RESERVED_EVENT("joined_team")
OCJ_MAP_RESERVED_EVENT("menuresponse")
OCJ_MAP_RESERVED_EVENT("spawned")
OCJ_MAP_RESERVED_EVENT("spawned_player")
OCJ_MAP_RESERVED_EVENT("spawned_spectator")
// BEGIN GENERATED OPENCJ EVENTS
OCJ_MAP_RESERVED_EVENT("assists_menu_closed")
OCJ_MAP_RESERVED_EVENT("begin")
OCJ_MAP_RESERVED_EVENT("bounce_hints_resize")
OCJ_MAP_RESERVED_EVENT("builder_session_closed")
OCJ_MAP_RESERVED_EVENT("challenge_menu_refresh")
OCJ_MAP_RESERVED_EVENT("checkpoint_pointer_refresh")
OCJ_MAP_RESERVED_EVENT("client_init_finished")
OCJ_MAP_RESERVED_EVENT("collected")
OCJ_MAP_RESERVED_EVENT("command_teleport_changed")
OCJ_MAP_RESERVED_EVENT("connected")
OCJ_MAP_RESERVED_EVENT("connecting")
OCJ_MAP_RESERVED_EVENT("cpc_started")
OCJ_MAP_RESERVED_EVENT("cpc_stopped")
OCJ_MAP_RESERVED_EVENT("death")
OCJ_MAP_RESERVED_EVENT("deletebody")
OCJ_MAP_RESERVED_EVENT("deleted")
OCJ_MAP_RESERVED_EVENT("demo_request")
OCJ_MAP_RESERVED_EVENT("disconnect")
OCJ_MAP_RESERVED_EVENT("finishsoundstop")
OCJ_MAP_RESERVED_EVENT("fpschange")
OCJ_MAP_RESERVED_EVENT("fpshistory_clear")
OCJ_MAP_RESERVED_EVENT("fpshistory_fpschanged")
OCJ_MAP_RESERVED_EVENT("fpshistory_ongroundchange")
OCJ_MAP_RESERVED_EVENT("fpshistory_pending")
OCJ_MAP_RESERVED_EVENT("game_ended")
OCJ_MAP_RESERVED_EVENT("guide_closed")
OCJ_MAP_RESERVED_EVENT("guide_steps_replaced")
OCJ_MAP_RESERVED_EVENT("helpers_closed")
OCJ_MAP_RESERVED_EVENT("history_load_cancelled")
OCJ_MAP_RESERVED_EVENT("history_load_changed")
OCJ_MAP_RESERVED_EVENT("jumpstats_restart")
OCJ_MAP_RESERVED_EVENT("loading_screen_prepared")
OCJ_MAP_RESERVED_EVENT("map_ended")
OCJ_MAP_RESERVED_EVENT("measure_finished")
OCJ_MAP_RESERVED_EVENT("measured")
OCJ_MAP_RESERVED_EVENT("menuresponse")
OCJ_MAP_RESERVED_EVENT("mysqlquerydone")
OCJ_MAP_RESERVED_EVENT("notificationcheckpointstop")
OCJ_MAP_RESERVED_EVENT("notificationflashstop")
OCJ_MAP_RESERVED_EVENT("opencj_map_boost_cancelled")
OCJ_MAP_RESERVED_EVENT("progressbarupdated")
OCJ_MAP_RESERVED_EVENT("reloadconnectionbans")
OCJ_MAP_RESERVED_EVENT("resetaddtimeuntil")
OCJ_MAP_RESERVED_EVENT("search_changed")
OCJ_MAP_RESERVED_EVENT("second_passed")
OCJ_MAP_RESERVED_EVENT("server_list_load")
OCJ_MAP_RESERVED_EVENT("setalot_")
OCJ_MAP_RESERVED_EVENT("shop_inspect_started")
OCJ_MAP_RESERVED_EVENT("shop_inspect_stopped")
OCJ_MAP_RESERVED_EVENT("spawned")
OCJ_MAP_RESERVED_EVENT("spawned_player")
OCJ_MAP_RESERVED_EVENT("spawned_spectator")
OCJ_MAP_RESERVED_EVENT("stophealthregen")
OCJ_MAP_RESERVED_EVENT("stopnadetimer")
OCJ_MAP_RESERVED_EVENT("trigger")
OCJ_MAP_RESERVED_EVENT("tutorial_air_peak")
OCJ_MAP_RESERVED_EVENT("uidreceived")
OCJ_MAP_RESERVED_EVENT("uidstored")
OCJ_MAP_RESERVED_EVENT("unmutecountdown")
OCJ_MAP_RESERVED_EVENT("update_timelimithud")
OCJ_MAP_RESERVED_EVENT("vid_restart_reapply")
OCJ_MAP_RESERVED_EVENT("vote_finished")
// END GENERATED OPENCJ EVENTS

// ---------------------------------------------------------------- OpenCJ's dvar reads
// The dvars OpenCJ's own scripts (and its tests) may read, generated from their
// literal getDvar/getCvar calls by dev-tools/scripts/build_mapper_docs.py. OpenCJ's
// own opencj_* dvars are always readable. Secrets are never on this list: the natives
// that need them read them directly.
// BEGIN GENERATED OPENCJ READABLE DVARS
OCJ_CORE_READABLE_DVAR("capacity_database")
OCJ_CORE_READABLE_DVAR("capacity_extended_reads")
OCJ_CORE_READABLE_DVAR("capacity_frames")
OCJ_CORE_READABLE_DVAR("capacity_query_profile")
OCJ_CORE_READABLE_DVAR("capacity_ticks")
OCJ_CORE_READABLE_DVAR("capacity_workers")
OCJ_CORE_READABLE_DVAR("cg_thirdperson")
OCJ_CORE_READABLE_DVAR("cl_allowdownload")
OCJ_CORE_READABLE_DVAR("cl_wwwdownload")
OCJ_CORE_READABLE_DVAR("fs_basepath")
OCJ_CORE_READABLE_DVAR("fs_game")
OCJ_CORE_READABLE_DVAR("fs_homepath")
OCJ_CORE_READABLE_DVAR("g_gametype")
OCJ_CORE_READABLE_DVAR("g_gravity")
OCJ_CORE_READABLE_DVAR("g_knockback")
OCJ_CORE_READABLE_DVAR("history175_database")
OCJ_CORE_READABLE_DVAR("history192_database")
OCJ_CORE_READABLE_DVAR("history192_db_port")
OCJ_CORE_READABLE_DVAR("jump_height")
OCJ_CORE_READABLE_DVAR("mainlobby")
OCJ_CORE_READABLE_DVAR("mapname")
OCJ_CORE_READABLE_DVAR("net_port")
OCJ_CORE_READABLE_DVAR("notify72_database")
OCJ_CORE_READABLE_DVAR("r_specularcolorscale")
OCJ_CORE_READABLE_DVAR("scr_cj_timelimit")
OCJ_CORE_READABLE_DVAR("script_standins_test_failures")
OCJ_CORE_READABLE_DVAR("script_standins_test_loads")
OCJ_CORE_READABLE_DVAR("sql_adapter_accepted")
OCJ_CORE_READABLE_DVAR("sql_adapter_checks")
OCJ_CORE_READABLE_DVAR("sql_adapter_failures")
OCJ_CORE_READABLE_DVAR("sv_allowdownload")
OCJ_CORE_READABLE_DVAR("sv_cheats")
OCJ_CORE_READABLE_DVAR("sv_hostname")
OCJ_CORE_READABLE_DVAR("sv_maxclients")
OCJ_CORE_READABLE_DVAR("sv_wwwbaseurl")
OCJ_CORE_READABLE_DVAR("sv_wwwdownload")
OCJ_CORE_READABLE_DVAR("timescale")
// END GENERATED OPENCJ READABLE DVARS

#undef OCJ_MAP_FUNCTION
#undef OCJ_MAP_METHOD
#undef OCJ_MAP_COMPAT_SCRIPT
#undef OCJ_MAP_SHARED_FIELD
#undef OCJ_MAP_RESERVED_EVENT
#undef OCJ_MAP_READABLE_DVAR
#undef OCJ_MAP_SERVER_DVAR
#undef OCJ_MAP_MOVEMENT_DVAR
#undef OCJ_MAP_CLIENT_DVAR
#undef OCJ_MAP_WEAPON
#undef OCJ_CORE_READABLE_DVAR
