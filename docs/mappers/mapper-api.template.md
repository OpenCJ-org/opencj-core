# OpenCJ mapper API

The functions your map scripts can use on OpenCJ servers. This page is generated
from OpenCJ's source; do not edit `mapper-api.md` itself (see
[Keeping this page current](#keeping-this-page-current)).

## Quick reference

Put `#include ocj\map;` at the top of your map script, then call these by name:

{{OCJ_SUMMARY}}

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

{{EXAMPLES}}

## ocj functions

{{OCJ_FUNCTIONS}}

## Engine functions

These engine functions work in map scripts. "With limits" means the function works,
within the rules its description names.

{{ENGINE_FUNCTIONS}}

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

{{DVAR_RULES}}

## Weapons

Map scripts may give, take and switch only these weapons, on these maps, because the
map's gameplay depends on them:

{{MAP_WEAPONS}}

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

{{NOT_ALLOWED}}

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
