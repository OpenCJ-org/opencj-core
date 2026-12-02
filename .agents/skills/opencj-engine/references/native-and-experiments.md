# Native interfaces and experiments

## Adding a native function or method

1. Implement it in `server-ext/` (a `gsc_*` or `opencj_*` file that matches its
   feature) or, when it needs engine internals, in
   `cod4x-server/src/opencj_main.cpp`.
2. Register it: `server-ext/functions.hpp` (`{"name", handler, developer}`) for
   functions, `server-ext/methods.hpp` for methods (`self name(...)`), or a
   `Scr_AddFunction`/`Scr_AddMethod` line in `opencj_main.cpp`. GSC names are
   case-insensitive; keep names unique across both tables. Use `#ifdef COD4`
   / `#ifndef COD4` where CoD2 differs.
3. Document it above the handler: the GSC call form, arguments and units, the
   return value and failure result (`// GSC: self setRPGPushSpeed(<speed>) ...`).
4. Validate before use (R11):
   - methods: refuse non-player entities and out-of-range indices
     (`isClientEntity`, `Scr_ObjectError("Not a player")`);
   - arguments: `Scr_GetNumParam`, type checks, range checks written so NaN
     fails (`value >= min && value <= max`), string length limits;
   - per-player state: reset it when a client connects to the slot.
5. Return through `Scr_Add*` exactly once on every path.
6. Add the reference doc in `docs/reference/native/` (or the feature's page)
   and a focused test. Ship it with the GSC that calls it (see the deployment
   rule).

## Callbacks into scripts

Engine events reach GSC through `opencj_callbacks[]`, loaded from
`maps/mp/gametypes/_callbacksetup` (`CodeCallback_StartJump`,
`CodeCallback_RPGFired`, `CodeCallback_PlayerCommand`, `CodeCallback_MovementState`
and others), which forward to `server-gsc/opencj/events/*.gsc`.

- A missing label loads as 0; check it before calling.
- Keep the argument order stable; scripts index them positionally.
- Never call into the script VM from a worker thread. Workers queue results;
  the main game thread delivers them (the SQL pool does this).
- Report repeated events once and re-arm on the documented reset (load, spawn,
  run start), as the fast-FPS finding does.

## Hot-path and lifetime rules

- `Pmove` and per-command code run for every client command; no allocation,
  logging per command, or blocking I/O there. Bound log lines (one line for
  many refusals).
- Anything per client is sized `MAX_CLIENTS` and cleared on connect.
- Asynchronous work carries an owner token (client slot plus a generation or
  request ID); a late result for a reused slot is dropped (R12).
- Queues and caches have named limits and a defined response at capacity
  (R13).

## Isolated experiments with probe plugins

For questions about engine behaviour (movement, timing, collision) measure in a
throwaway server, never on a server players use:

- Own container or process, no published ports, no database, LAN only,
  `dedicated 1`, the script callbacks that reach accounts emptied in a private
  copy of the scripts.
- A small CoD4x plugin (`plugin_load` of a `.so` built against the engine's
  plugin headers) runs the code under test on a server frame and prints
  results. `dev-tools/tests/run-usercmd-time.py` is the public model of a
  harness that builds a probe plugin and loads it.
- Engine functions that are exported (for example `Pmove`) can be called
  directly with synthetic `playerState_t`/`pmove_t`; see
  `cj-movement-mechanics` references/measuring.md for the setup pitfalls
  (dvars re-registered by the engine, weapon precache, `oldcmd`, jump
  callbacks).
- Keep experiment code, logs and results in ignored `dev-tools/local/`; move
  only reusable findings into skills or docs, with scope and limits.

## Reading binaries you do not have source for

- The stock 1.7 client (`iw3mp.exe`) and parts of the server have no source.
  The public CoD4x client source (`CoD4x_Client_pub`) replaces only part of
  the client.
- Disassemble privately, outside tracked files. Record addresses and describe
  behaviour in your own words; never copy decompiled code or large listings
  into the repository or skills.
- Confirm a reading with a measurement or a recorded trace before documenting
  it as fact, and mark code-derived claims as such.
