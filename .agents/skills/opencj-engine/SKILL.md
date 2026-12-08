---
name: opencj-engine
description: Change, build, test, pin or investigate the OpenCJ game server engine - the cod4x-server and libcod submodules and the server-ext C++ extensions compiled into CoD4x - including native GSC functions and methods, engine hooks and callbacks, the SQL pool, movement and FPS code, plugins and probe plugins for isolated experiments, reading the stock 1.7 client without copying it, the separate engine commit and core gitlink update, and deploying a matching engine and script release. Use for any C or C++ engine work, native interfaces called by GSC, engine regressions and upstream CoD4x merges. Also use opencj-coding-guidelines for code.
---

# OpenCJ engine

The game server is a fork of CoD4x (`cod4x-server`, branch `opencj`) with
OpenCJ code compiled in from `server-ext/` in the core repository. `libcod` is
the CoD2 implementation only. Movement code (`bg_*`) is shared prediction code
that the client runs too, so most movement changes cannot be made on the
server alone (see `cj-movement-mechanics`).

Read `opencj-coding-guidelines`, the core instructions and
`cod4x-server/.github/copilot-instructions.md` first. Preserve upstream code
outside deliberately changed OpenCJ blocks. Before building, deploying or
starting servers, read the private operator notes: build output locations and
which binary a running server uses are installation-specific.

## References

- [references/build-test-pin.md](references/build-test-pin.md): layout, build,
  candidate engines, test harnesses, the engine commit and gitlink, upstream
  merges, deployment with matching scripts.
- [references/native-and-experiments.md](references/native-and-experiments.md):
  adding native GSC functions and methods, callbacks into scripts, safety
  rules for natives, probe plugins and isolated throwaway servers, reading the
  stock client and server binaries.

Maintained docs: `docs/operations/native-scripts.md` (deploy native and GSC
together), `docs/reference/native/` (helpers, memory, download cvars),
`docs/reference/database/sql-adapter.md`, `docs/development/testing.md`
("Engine protocol and upstream regressions", "Integration prerequisites").

## Rules that are easy to break

- **Two commits, two repositories.** Commit engine source inside
  `cod4x-server` on its checked-out branch, then commit the core gitlink
  (`git add cod4x-server`) separately, usually titled "Pin the engine ...".
  Never publish a core pin whose engine commit is not on the engine remote.
  Pushing is the user's decision.
- **Do not reset submodules.** Keep the pinned revision and the branch it is
  on; a remote default branch is not a substitute. Do not initialize nested
  submodules recursively.
- **Clean builds after header changes.** The legacy makefile does not track
  every header dependency; `dev-tools/scripts/build.sh` runs `make clean_all`
  then `make DEBUG=true`.
- **Building can stop the game.** `python dev.py build` stops the development
  game server before its clean build. Capture and restore the active map.
  Development servers have no connected-player check or occupancy gate;
  the operator's player-based restart restriction applies only to rented
  servers. Build a separate candidate when preserving a running build matters.
- **Natives and scripts ship together.** GSC that calls a new native must
  never run against an older binary; a map rotation that loads edited scripts
  against the old engine breaks the server.
- **Server-only movement changes cause misprediction.** Change shared movement
  in both server and client builds, or keep the change server-side by design
  (like the RPG push).
- **Natives validate everything.** Entity type and index bounds, argument
  count and types, string lengths, client state. Return the documented safe
  value on bad input; never crash the server on a script mistake.
- **No blocking in the frame.** Database, file and network work belongs on the
  existing worker pools with bounded queues (R13).

## Workflow

1. Find the existing hook: grep `server-ext/` and `cod4x-server/src/opencj_*`
   before adding a new one, and read the matching reference doc.
2. Make the change in the smallest OpenCJ block; mark upstream edits clearly.
3. Build a candidate and run the narrowest harness that exercises it (see the
   test table in the build reference); prefer an isolated throwaway server
   over the development server.
4. Commit the engine, then the core gitlink and the GSC, docs and tests that
   depend on it. Report which harnesses ran on which binary.
5. Deployment is a separate, operator-approved step following
   `docs/operations/native-scripts.md`.
