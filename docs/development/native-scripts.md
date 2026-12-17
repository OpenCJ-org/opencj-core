# Deploy native and GSC changes together

GSC can call new native functions only after a matching engine is deployed.
If a running server reads directly from an edited checkout, an automatic map
rotation can load newer scripts against its old executable.

## Prepare a compatible release

1. Identify the running executable and the exact scripts it loads.
2. Before an API-dependent edit, pin the runtime to a separate known-good script
   release. Do not replace existing pins without checking what they contain.
3. Build a separate candidate executable. The engine makefile rebuilds the
   objects whose headers changed; build clean when the objects come from an
   older makefile or another compiler.
4. Create a release copy containing only intended script changes. Validate that
   exact binary/script pair on an isolated server.
5. Include matching compiled client assets and database migrations when the
   changed interface requires them. Retain rollback material privately.

If validation is incomplete, leave the running release pinned to its known-good
version. Do not switch it to an unfinished working tree.

## Deploy to the development server

Use the shared tool, not a script of your own:

```sh
python3 -B dev-tools/scripts/dev_deploy.py --integration WORKTREE --dry-run
python3 -B dev-tools/scripts/dev_deploy.py --integration WORKTREE --note "who: what and why"
python3 -B dev-tools/scripts/dev_deploy.py --rollback
```

`WORKTREE` is a core checkout whose committed `HEAD` is the integration to run
and whose `cod4x-server/bin/cod4x18_dedrun` is built from it. Before the server
stops, the tool refuses an integration that lacks core `main` or engine
`opencj` (rebase or merge them in first), has uncommitted changes, or has an
engine older than its last commit; one that would drop commits the server runs
now, which it lists (merge them in; `--allow-drop` replaces them only when that
is intended); and a database history the integration's migration tool refuses.
It then copies the release to `dev-tools/local/runtime/releases/<commit>`,
stops the server, applies pending migrations, installs the engine, switches the
script links and starts the server on the map it ran. A failure after the stop
puts the previous engine and links back and starts the server again. It does
not install compiled client assets; follow the [client assets](client-assets.md)
procedure for those.

`dev-tools/local/runtime/deployment.json` records what runs: the core and engine
commits, the branch, the note, the time and the deployment before it, which
`--rollback` restores (scripts and engine; applied migrations stay). Several
sessions can work on the development server, so read that record before
building an integration and build on top of what it names. Only one deployment
runs at a time. The development server may be restarted for this; rented servers
follow their operator's procedure instead.

## Apply and verify on other installations

Capture the current map and follow the operator's restart policy for that
server. Apply the tested
executable, script release and associated assets together; preserve credentials and unrelated
configuration. Restart only the intended service, restore its captured map,
and inspect startup and a representative feature.

A full server-process restart is required when loaded client fastfile metadata
changes; see [client assets](client-assets.md). A map restart alone is not proof
that cached package information was refreshed.

Record deployed revisions, hashes, runtime links and rollback locations in
private operating records. Later deployments must inspect and preserve unrelated
release pins. Build and test work should never silently deploy unfinished code.
