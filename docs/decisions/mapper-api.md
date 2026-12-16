# Mapper API decisions

Status: accepted. This page records the choices and their reasons; the
[internals reference](../reference/maps/mapper-api-internals.md) describes how they
are built and tested, and the [mapper page](../mappers/mapper-api.md) what mappers
see.

## The boundary

- **Map scripts may only use the mapper API.** Map scripts come from third parties
  and run inside OpenCJ's server. Anything they can call, they can misuse: server
  commands, other players' games, files, the database, passwords, runs and saves.
- **Allow-lists, never block-lists.** A new engine function, dvar or event is closed
  to maps until someone adds it on purpose. One table
  (`server-ext/opencj_map_api_table.hpp`) is the only place that opens anything.
- **A refused call does nothing.** It returns an empty value and the map keeps
  running; no script thread is stopped, because stopping threads breaks maps in
  ways that are hard to see. Each refused call is logged once per file and map
  load, so log analysis can find maps that depend on something refused. CoD4's own
  stock scripts are not logged: they are the same on every map.
- **OpenCJ's scripts always win.** A map cannot replace an OpenCJ script, not with a
  `.gsx` file, a loose file, its IWD or its fastfile.
- **Separate variables.** OpenCJ's own fields are invisible to map scripts, so a map
  cannot read or fake run state by setting a field with the same name.
- **No map menus.** Menus can run console commands in players' games.
- **Map scripts cannot call OpenCJ's own scripts** (`openCJ\...`), only `ocj\map`.
  CoD4's stock scripts from the stock fastfiles may, because they call
  `_callbacksetup::AbortLevel`.

## Keeping old maps working

- **Only scripts change, never map files.** A map that needs changes gets a tracked
  override script in core (`server-gsc/maps/mp/<map>.gsc`) that uses the API.
- **Old names keep working** through overrides that call the API, and through
  stand-ins in `ocj/compat` for stock or old-mod helper scripts that maps call
  (`_flashgrenades`, `_codjumper`, `_damagefeedback`, `_gameobjects`, `_globallogic`,
  `_hud_message`, `_shellshock`). The compiler sends those references to the
  stand-ins only from map code, so CoD4's own scripts keep their real helpers.
- **A missing or broken script reference** is caught by the add-map check for now;
  an engine stand-in that lets the map load anyway is researched separately.
- `mp_jm_offices` fails to load (it calls a script our mod does not have) and stays
  out of the pool for now.

## Graphics

- **Maps do not set client graphics dvars; they state a preference.** Old maps forced
  `r_drawDecals`, `r_specular` or `sm_enable` on every spawn. A map calls `ocjDecals`,
  `ocjSpecular` or `ocjShadows` instead, and the choice applies only to players whose
  setting is Map. Off and On stay the player's own choice. Without a map preference,
  Map shows decals (as stock CoD4 does) but no specular and no dynamic shadows: a map
  made to shine or cast shadows asks for them (mp_eb_explicitbouncers, which never
  asked, shines red with specular). Decals treat the unset default as Map, so
  mp_portal's portals show for everyone; specular and shadows leave an unset setting
  alone. Of the eight graphics rows with a Map choice, only decals, specular and
  shadows were forced by cleaned maps; mp_palm_v3's forced blur is left out on purpose.
- **A map's fastfile may need another mod's images.** mp_ramp's fastfile holds the
  CoDJumper mod's `cjbanner` material; without its image the client cannot load the
  map. OpenCJ's IWD ships a transparent `images/cjbanner.iwi` stand-in.

## Movement

- **Maps never change `g_knockback`, not even briefly.** Old maps raised it, damaged
  the player and set it back: that pushes every player hit in between. A map's
  value goes into its own dvar store, and its damage then pushes only the damaged
  player with that strength.
- **A push matches the mod the map was made for, not only its own script.** Old CJ
  mods sometimes changed a map's damage. The 2009 CoDJumper mod (codjumperv3_12b)
  dealt mp_portal's portal hit as 999 damage ("MP_PORTAL FIX"), which doubles the
  push; mp_portal's override passes 999 so the map plays as in its videos. When a
  converted push feels wrong, check the era's CJ mods before changing numbers.
- **`g_speed` and `g_gravity` are map movement settings.** OpenCJ applies a map's
  values to each player together with its own modes (speed mode). `jump_height`
  is refused (a higher jump makes an old school map), and so are sprint, fall
  damage, jump slowdown and player-blocking dvars (OpenCJ sets those per mode).
- **Map teleports go through OpenCJ's checks.** `setOrigin`, `setPlayerAngles`,
  `setOriginAndAngles` and a player's `spawn` from a map do nothing while the
  player spectates, is in noclip, edits checkpoints or watches a demo, and they
  cancel OpenCJ's boost and jump measurement like a load does.
- **Teleport API**: simple default forms; `keepOffset` (not "relative"); one table
  of defaults (`ocjTeleportOptions`); `sound` is a bool, default off, and plays
  OpenCJ's one teleport sound. `ocjOnPositionLoad` is not called on teleports.
- **Rides** (`ocjStartRide`/`ocjEndRide`) are allowed only tightly: a ride marks the
  run and ends on any load.
- Automatic protection of moving platforms is a separate follow-up.

## Player experience

- **Screen shakes are per player.** A map shakes one player's screen with
  `ocjScreenShake`; `earthquake` does nothing, and the map-wide quakes of old maps
  were changed to shake only the player who started them. No player setting for
  shakes.
- **Map audio is the player's choice**: `mapmusic` and `mapsounds`, both on by
  default; `!mapaudio` switches both and is not a setting of its own.
  `ambientPlay` follows `mapmusic`.
- **Map deaths** respawn the player after 0.5 s with the line "Death trigger" and
  the normal death sound.
- **No weapons from maps**, apart from reviewed exceptions the map's gameplay needs:
  `portal_gun_mp` (mp_eb_explicitbouncers, mp_gamejump) and `pickaxe_mp`
  (mp_miner_r4).
- `mp_ocj_builder` is OpenCJ's own map: its server logic lives in core
  (`openCJ/builder`) and starts only on that map.

## Names

- Everything for mappers starts with `ocj`: Radiant targetnames `ocj_teleport`,
  `ocj_nosave`, `ocj_load`, `ocj_message`; functions `ocj*` in the module `ocj\map`.
- The mapper page is generated from the API's source and the table, in plain
  language (overview, examples, details), and a check keeps it current.
