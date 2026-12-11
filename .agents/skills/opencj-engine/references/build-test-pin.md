# Build, test, pin and deploy

## Layout

| Path | What it is |
| --- | --- |
| `cod4x-server/` | Submodule: OpenCJ's CoD4x fork (`.gitmodules` branch `opencj`). OpenCJ blocks live in `src/opencj_*.cpp`/`.c` plus marked edits in upstream files. |
| `cod4x-server/src/opencj_main.cpp` | Registers natives (includes `server-ext/functions.hpp` and `methods.hpp` tables), engine-side methods such as `setRPGPushSpeed`, and the script callbacks (`CodeCallback_*` in `maps/mp/gametypes/_callbacksetup`). |
| `server-ext/` (core) | OpenCJ C++ compiled into the CoD4x binary: the makefile sets `OPENCJ_EXT_DIR=../server-ext` and builds every `*.cpp` there. SQL pool, demos, FPS evidence, auto-FPS, movement, platforms, visibility, bans, Discord socket, save positions. |
| `libcod/` | Submodule: CoD2 only. CoD4 helpers that once came from the libcod plugin are now in `server-ext/gsc_cod4_helpers.cpp` (`docs/reference/native/helpers.md`). |
| `server-gsc/maps/mp/gametypes/_callbacksetup.gsc` | Script side of engine callbacks; forwards to `server-gsc/opencj/events/`. |

## Build

- The Compose `build` service (`dev-tools/compose.yaml`) runs
  `dev-tools/scripts/build.sh` in the 32-bit build image: `make clean_all`,
  `make DEBUG=true`, output `cod4x-server/bin/cod4x18_dedrun`.
- `python dev.py build` (from `dev-tools`) stops the development game server
  and clean-builds; run `up` afterwards. Treat it as a restart: follow the
  workspace restart rules and the private operator notes.
- Header changes need a clean build; the makefile tracks only some header
  dependencies (see its OpenCJ dependency lines near the end). Add a dependency
  line when a new header is shared by several objects.
- Build a **candidate** for testing without touching the deployed binary.
  Runners that accept `--engine PATH` / `--binary PATH` need it inside the
  core checkout so the Compose container can read it; keep candidates in
  ignored `dev-tools/local/`.

## Test harnesses

`python3 -B dev-tools/scripts/test.py list <group>` prints each group's command
and prerequisites. Engine-related groups:

| Change | Groups |
| --- | --- |
| Network protocol, snapshots, reliable commands, client layouts | `native-protocol` (compiled fixtures, no game server) |
| Native helpers, visibility, FPS stability, movement input, fast FPS rules | `native-unit` |
| Movement, platforms, sticky walls, teleports, measurement | `movement-engine`, `platform-engine`, `sticky-walls` |
| Movement command time limit | `usercmd-time-limit` (builds a probe plugin) |
| SQL pool, saves, demo and clip transfer | `sql-adapter`, `demo-storage` |
| Demo playback, camera | `demo-engine`, `camera-engine` |
| Tutorial auto-FPS, autostrafe, RPG push, bounce assists | `tutorial-mode` (bounce suite: `--stock-binary` compares stock movement with an engine without the assists) |
| Per-player jump height | `old-school` |
| Bots | `bot-weapon-selection` |
| Memory | `native-memory` |
| Discord socket | `discord-socket` |

Focused GSC fixtures run in an isolated server through a shared runner, for
example:

```sh
python3 -B dev-tools/tests/run-demo-viewing-24.py mp_killhouse \
    --fixture dev-tools/tests/old-school.gsc --completion-marker "OLD SCHOOL COMPLETE"
```

Engine fixtures need a matching binary, licensed game files, maps and compiled
mod assets; they start their own server and never need a live restart. A
fixture that reports no completion marker failed, whatever the exit code.

## Commit, pin and publish

1. In `cod4x-server`: check `git status` and the current branch; commit only
   the engine change with a focused message.
2. In core: `git add cod4x-server` plus the dependent GSC, docs and tests;
   commit ("Pin the engine ..." when the pin is the point). Keep behaviour
   fixes and mechanical changes separate.
3. Before anything is published, the engine commit must be on the engine
   remote (`git branch -r --contains <sha>` after the user pushes). The user
   pushes; never mirror-push and never push recovery refs.
4. Upstream CoD4x merges: review upstream changes privately first, merge on a
   separate branch, keep OpenCJ blocks intact, and add focused regressions
   (`native-protocol` covers several earlier upstream fixes).

## Deploy (operator step)

Follow `docs/operations/native-scripts.md`: identify the running binary and
script release, pin a known-good script release before API-dependent edits,
validate the exact binary/script pair on an isolated server, then apply engine,
scripts, client assets and migrations together. Capture the active map,
restart only the intended service, and restore the map. Only rented servers
require a player check and an occupancy-based restart restriction; development
servers do not. A fastfile
change also needs a full server process restart (`docs/operations/client-assets.md`).
Record deployed revisions and rollback material privately.
