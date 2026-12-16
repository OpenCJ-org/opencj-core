# Mapper API internals

How OpenCJ limits map scripts to the mapper API, where each rule is enforced, and
what to check before changing it. The reasons behind the rules are in the
[decisions](../../decisions/mapper-api.md); what mappers see is the generated
[mapper page](../../mappers/mapper-api.md).

## Parts

| Part | File | Role |
| --- | --- | --- |
| Engine boundary | `cod4x-server/src/opencj_mapapi.cpp`, `.hpp` | Script classes, lookups, call filter, field privacy, events, dvar store, wrappers, audio, shakes. |
| API table | `server-ext/opencj_map_api_table.hpp` | The only list of what map scripts may use. Parts of it are generated. |
| Mapper module | `server-gsc/ocj/map.gsc` | The `ocj*` functions maps call. Compiles with map field names. |
| Stand-ins | `server-gsc/ocj/compat/...` | Old helper scripts maps call, rebuilt on the API. |
| OpenCJ's side | `server-gsc/opencj/mapapi.gsc` | What the module asks OpenCJ to do: checks, teleports, zones, rides, knockback, movement settings. |
| Map audio | `server-gsc/opencj/mapaudio.gsc` | The `mapmusic` and `mapsounds` settings and `!mapaudio`. |
| Overrides | `server-gsc/maps/mp/<map>.gsc` | Cleaned-up scripts of pool maps, written against the API. |
| Docs | `docs/mappers/mapper-api.template.md`, `dev-tools/scripts/build_mapper_docs.py` | Generate the mapper page and the table's generated sections. |

## Script classes

Every compiled script gets one class, decided when it is read
(`OpenCJ_MapApi_ReadScript`, called by `Scr_LoadScriptInternal`):

- **CORE**: `openCJ/...` and `maps/mp/gametypes/...` from OpenCJ's mod folder. No
  limits. Their custom field names are private.
- **API**: `ocj/...` from the mod folder. No call limits, map field names. This is
  the bridge: it may call OpenCJ's scripts and natives, and maps may call it.
- **MAP**: everything else, including CoD4's stock scripts and the tracked
  overrides in `maps/mp`. Only the table's functions work.

CoD4's stock gametype helpers that OpenCJ's mod folder does not replace are MAP
scripts too, also when OpenCJ calls them (`_hud`, `_hud_message` from
`openCJ\mapPatches`, `_gameobjects` from `cj.gsc`). Their calls are limited like a
map's and their fields are map fields: OpenCJ may call them but must not set or
read their fields itself. Refusals inside them are not logged.

Where a script may be read from is fixed by its name: OpenCJ's names only from the
mod folder (loose files and its IWDs, never `usermaps`), stock names from the
mod folder or the stock fastfiles. `.gsx` files are looked up under the same rules,
so a map cannot plant one. Whether a MAP script came from a stock fastfile is
remembered (`currentScriptFromStock`): those may reference `_callbacksetup`.

### Stand-ins in the add-map check

The add-map check (`dev-tools/tests/run-map-script-check.py`) starts the engine with
`opencj_map_script_standins 1`, which gives map scripts empty stand-ins for missing
script files and functions (`src/opencj_script_standin.c`). Its rule for which
callers get stand-ins is narrower than the MAP class on purpose: a caller under
`openCJ/`, `ocj/` or `maps/mp/gametypes/`, or any file from OpenCJ's mod folder,
gets none. So OpenCJ's own tracked overrides are MAP scripts for the API (limited
like the map they replace) but keep their compile errors in the check (a mistake in
our own override must fail). Keep both rules: one rule for both questions would
either exempt our overrides from the API or hide errors in them. The loader compiles
generated stand-ins as MAP scripts. Gameplay servers never turn stand-ins on.

## Calls

- The compiler asks `Scr_GetFunction`/`Scr_GetMethod` for every built-in; the hook
  returns the table's answer for MAP code: the real function, a wrapper, or a
  refusal stub that returns an empty value (`""` or `0` where the table says so).
- The compiler caches built-in lookups; the cache is cleared whenever a MAP file
  is entered, so a lookup made for one class is never reused for another.
- Refusals are logged once per file, call and map load (`LogRefusedBuiltin`), not
  for stock-fastfile scripts.
- References from MAP code to CORE scripts are refused at compile time
  (`OpenCJ_MapApi_MayReference`), except from stock-fastfile scripts.
- References from non-stock MAP code to the scripts listed as
  `OCJ_MAP_COMPAT_SCRIPT` are compiled to `ocj/compat/<path>`.

## Fields and events

- CORE custom field names are compiled as `"\x01" + name` at the three compiler
  sites that name fields. Engine class fields (registered before compiling),
  `script_*` keys and `players` stay shared (`OCJ_MAP_SHARED_FIELD`).
- Consequence for OpenCJ code: a struct the `ocj` module creates has map field
  names. OpenCJ code must not set or read its fields; pass values as parameters
  (as `ocjTeleportOptions(cooldown, keepAngles, message)` does) or call a function
  in the module.
- Consequence for tests: a CORE fixture cannot set a map's fields either. Runners
  install small test-only helpers under `ocj/` in the fixture's copy
  (`ocj/testaccess.gsc`, `ocj/testrecorder.gsc`) to reach map fields and to
  forward what map scripts print.
- `notify` from MAP code is checked at run time (`OpenCJ_VM_Notify`, by code
  range): events OpenCJ or the engine use (`OCJ_MAP_RESERVED_EVENT`) do nothing.

## Dvars

- `setDvar` from MAP code writes the map's own store: at most 64 names, names up to
  64 characters, values up to 256. `getDvar*` reads the store first, then only the
  real dvars listed `OCJ_MAP_READABLE_DVAR`. `compassmaxrange` is the only real
  server dvar a map changes.
- `g_speed` and `g_gravity` stay in the store; `opencj/mapapi.gsc` reads them with
  `getMapDvar` and applies them per player (speed with speed mode, gravity with
  `setGravity` at spawn and whenever the map changes the value).
- `setClientDvar` from MAP code works only for names matching
  `OCJ_MAP_CLIENT_DVAR`.
- OpenCJ's own scripts read real dvars only through the generated
  `OCJ_CORE_READABLE_DVAR` list plus the `opencj_` prefix. The database natives
  read `db_*` themselves; `hasJoinPassword()` replaces reading `g_password`.

## Wrappers

| Map call | What happens |
| --- | --- |
| `finishPlayerDamage` with a stored `g_knockback` | The hit has no engine knockback; OpenCJ pushes only that player, `min(int(damage × 0.3), 60) × knockback / 250` units/s, with whole-number damage as the engine uses; no push for damage of 0 or less. |
| `setOrigin`, `setPlayerAngles`, `setOriginAndAngles`, player `spawn` | Nothing while OpenCJ blocks map movement for that player (set every frame by `whileAlive`); otherwise moves and marks the player so OpenCJ cancels boosts and jump measurement. |
| weapon calls | Only `OCJ_MAP_WEAPON` weapons on their maps. |
| `musicPlay`, `ambientPlay` | Sent per player, only to players with `mapmusic` on. The ambient track is configstring 821 (`n\<alias>\t\<end time>`), sent per player; its shared value stays empty and `setMapAudio` sends it again when a setting changes or a player joins. |
| `playSound`, `playSoundAsMaster`, `playLoopSound` | The engine's sound, remembered by entity number; the snapshot of a player with `mapsounds` off leaves the event out or clears the loop sound. |
| `playLocalSound`, `playSoundToPlayer` | Nothing for a player with `mapsounds` off. |

`ocjScreenShake` uses `shakeScreenForPlayer`: the engine's earthquake event, which
the snapshots of all other players leave out (`OpenCJ_MapApi_HideSnapshotEntity`).

## Changing things

| Change | Also do | Tests |
| --- | --- | --- |
| Allow, wrap or refuse an engine function | Edit the table entry and its plain-language description; a wrapper also needs `WrapperFor`. Run `build_mapper_docs.py`, then rebuild the engine from clean (`make clean_all`): the makefile does not rebuild when the table header changes. | `run-map-api-boundary.py` (refusals scenario), the map groups below. |
| Add an `ocj*` function | Doc comment with `@summary`, `@call`, `@param`, `@example`; an example under `dev-tools/tests/mapper-api-examples` for anything mappers will copy. | Boundary examples scenario. |
| OpenCJ reads a new real dvar | `build_mapper_docs.py` regenerates `OCJ_CORE_READABLE_DVAR`; rebuild the engine from clean, or OpenCJ reads `""`. Reading `db_*`, passwords or rcon is refused and must stay so. | `build_mapper_docs.py --check`. |
| New event name used by OpenCJ | Regenerated into the reserved events. | Boundary refusals scenario. |
| New stand-in script | `OCJ_MAP_COMPAT_SCRIPT` entry plus the file in `ocj/compat`. | Boundary reference scenario. |
| Rename a field OpenCJ shares with maps | Avoid: only engine class fields, `script_*` and `players` are shared on purpose. | Privacy scenario. |
| New tracked override | Write it against `ocj\map`; never call `openCJ\...` (the map would fail to load). | `run-map-script-cleanup.py`, `run-map-messages.py`, `run-map-trigger-ownership.py`. |
| Change the engine's script lookup | Re-run the takeover scenario: it plants map `.gsx` files. | Boundary takeover scenario. |

Runners: `dev-tools/tests/run-map-api-boundary.py` (takeover, refusals, privacy,
limits, movement settings, reference, examples), `run-map-script-check.py` (one map or
package: missing scripts and what the API refuses), `run-stock-level-players.py`,
`run-map-trigger-ownership.py`, `run-map-messages.py`, `run-map-script-cleanup.py`.

## Known limits

- A syntax error in a map script still stops the map from loading; the add-map
  check reports the first one per file.
- Map audio and one-player shakes are filtered in the server's snapshots; bots do
  not receive snapshots, so they are checked with a real client.
- The sound and shake filters match an entity by number, event time and type.
  Only an event entity of the same type that reuses the slot within the same
  server frame could be misjudged.
