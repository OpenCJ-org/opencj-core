# Tests and prerequisites

Run commands from the core root on Linux. Start with the portable checks:

```sh
python3 -B dev-tools/scripts/test.py portable
```

This validates the test catalogue, then runs the explicitly reviewed setup,
discovery, SQL-client, SQL-extraction, migration, name-policy, client-build, development-deploy, console transport, GeoIP and Discord unit tests plus source/asset checks. It requires
Python 3, Git and Bash on Linux, but no Docker, initialized installation, database credentials,
game assets or network access. SQL-client and backup-stream tests use short-lived Python child processes;
Discord uses a temporary Unix socket. Failures,
empty unit suites and skipped unit tests produce a nonzero exit status.

CI runs this command through `dev-tools/scripts/ci_checks.py`, together with a
whitespace check of the pushed commit and a secret scan of its history. A
portable pass is not an engine, database, compiled-client or performance pass.

## Check a commit before it is pushed

```sh
python3 -B dev-tools/scripts/ci_checks.py [COMMIT...]
```

This runs every check of the GitHub "Core checks" workflow on each commit
(default `HEAD`) in a clean temporary worktree, so uncommitted and untracked
files can neither hide a failure nor cause one. It runs every check even after
one fails and prints one line per check, showing a check's own output only
when it fails; a run takes about 15 seconds. The first run
downloads the pinned gitleaks release, verifies its checksum and caches it under
`~/.cache/opencj-ci`. The workflow runs the same script with `--in-place`, so
add or change CI checks in that script, not in the workflow.

Agents run it on the exact commit to be pushed (for a merge into main, the merge
commit) and report its result before saying a change is ready to push. The
`.githooks/pre-push` hook runs it on every pushed commit as a backstop;
`git push --no-verify` skips the hook.

## Find the right tests

```sh
python3 -B dev-tools/scripts/test.py list
python3 -B dev-tools/scripts/test.py list focused-gsc
python3 -B dev-tools/scripts/test.py check
```

The maintained [catalogue](../../dev-tools/tests/catalogue.json) groups every
test source, fixture and helper by purpose. Each group records its command,
prerequisites and effects. `list GROUP` shows those details and its files.
Commands containing uppercase placeholders require your own reviewed inputs.
`--root DIR` (before the command) lists, checks and runs another checkout's
`dev-tools/tests/catalogue.json` with this runner.

The launcher executes only `portable` groups. You can select a subset, such as
`portable setup-unit geoip-unit`; an unknown or nonportable group is rejected
before any test starts. Run integration and diagnostic commands explicitly
after preparing their prerequisites. There is no automatic “run everything”
command that starts databases, imports player data or launches game servers.

Do not recursively import every Python file or assume `--help` is harmless on
old scripts. Several integration files execute work at import time or use
positional arguments without an argument parser. GSC and C/C++ files are inputs
to their listed harnesses, not standalone commands.

| Change | Catalogue group |
| --- | --- |
| Development setup and target selection | `setup-unit` |
| Test registration or launcher | `discovery-unit` |
| Version bump or release note | `release-notes-unit` |
| GeoIP parsing and import | `geoip-unit`, `geoip-database`, `geoip-engine` |
| Private name-policy maintenance | `name-policy-unit` |
| Persistent SQL-client transport and cleanup | `database-client-unit` |
| Migration history, status or reconcile | `migrations-unit` |
| Development server deployment tool | `dev-deploy-unit` |
| Fresh schema, permissions or backup | `database-bootstrap`, `database-volume` |
| Player permissions, kicks and bans | `permissions-unit`, `permissions-sql`, `focused-gsc` |
| Admin unlock and admin codes | `permissions-unit`, `admin-codes-sql`, `focused-gsc` |
| Login tokens, account creation or the installation log | `login-tokens-sql` |
| Chat limits, command budget or chat retention | `focused-gsc`, `chat-retention-sql` |
| Challenge routes, shop or finish ranking | `feature-sql`, `notification-sql` |
| Challenge catalogue keys, ranks and progress | `focused-gsc` |
| Notification and finish-sound lifetimes | `notifications-engine` |
| Save ownership or SQL pool | `sql-adapter` |
| Native demo upload/download or cancellation | `sql-adapter`, `demo-storage` |
| Demo view receipts | `demo-view-sql` |
| Demo playback or camera | `demo-engine`, `camera-engine`, `native-unit`, `demo-storage` |
| Checkpoint editor/contact/HUD | `checkpoint-engine`, `checkpoint-matching`, `focused-gsc` |
| Player visibility or ping sampling | `native-unit`, `focused-gsc` |
| Platform or movement code | `platform-engine`, `movement-engine`, `sticky-walls`, `native-unit` |
| Client build scripts and private Windows helper | `client-build-unit`, `client-build-windows` and an actual asset build |
| Menus or notification artwork | `compiled-menus`, `menu-expressions-unit`, `menu-materials-unit`, `demo-menu-source`, `notification-assets` |
| Query growth or capacity | `capacity` |
| Shared route-catalogue refresh ownership | `map-routes`, `focused-gsc` |
| Assists (Auto FPS, autostrafe), their TAS marking or bounce reports | `assists` |
| Strafe trainer (`!strafetrainer`) | `strafe-trainer` |
| Player guide: lessons, overview, first-spawn steps or release notes in game | `player-guide`, `assists`, `guide-movement-unit` |
| Old school mode, its checkpoint allowance or per-player jump height | `old-school`, `checkpoint-engine` |
| TAS mode, `!tas` or TAS auto | `tas-mode`, `notification-sql`, `notifications-engine` |
| FPS mode detection or fast frames | `native-unit`, `focused-gsc` |
| Discord bridge | `discord-socket` |
| Stock game-mode globals for map scripts, such as `level.players` | `stock-map-globals` |
| Script stand-ins for the add-map check | `script-standins` |

### Noclip speed controls

The `noclip-controls.gsc` fixture in `movement-engine` uses real bot usercmd inputs
and the production noclip update to measure linked-origin displacement. It checks
10% Crouch speed, 8x Sprint speed, Crouch priority, immediate modifier release,
Aim neutrality, forward/vertical travel, stopping, UFO base-speed scaling and the
existing assisted-travel/start/restore guards. It uses the shared GSC harness on
`mp_killhouse`, accepts `--binary` and `--scripts`, and needs no gameplay database.
This does not validate a human client's key bindings, rendering or network feel.

### CPC outline concurrency

`checkpoint-outline.gsc` in `checkpoint-engine` deletes areas while the real
outline renderer is suspended between command batches. It checks independent
preview geometry, completion after one or seven deletions, preservation of
confirmed rows and Undo. The shared GSC harness runs it on `mp_killhouse`; no
human client or gameplay database is used. It reproduces a server script error
when the preview shares the editor's mutable alternative array.

### CPC crosshair selection

The `checkpoint-shot.gsc` fixture in `checkpoint-engine` uses `mp_dark` for
static flat/sloped collision, airborne selection, alternatives, confirmation,
properties, undo, draft reload, standing detection and unavailable-editor guards.
The same fixture checks shot navigation to existing checkpoints/alternatives,
Undo, pending properties/new geometry/insertions, clear-all replacement intent,
ambiguous overlaps and vertically separated areas.
`mp_qube` checks stable moving-platform references and alternative restrictions.
The fixture sets real bot button states and invokes retained production button
callbacks explicitly: bots bypass the engine's network-move callback hook. It runs
the actual timer and collision code, checks single Use/Frag delays and first-tap aim,
held inputs, double-tap load/teleport cancellation, secondary load, busy/test-state
cancellation and close. Fire and Aim cannot select. It does not establish physical
client key timing or rendering.
The shared GSC harness accepts `--binary` and `--scripts` for the exact release.
Only isolated synthetic accounts and private fixture drafts are used.
The insertion and replacement fixtures also check retained selection after
Confirm/Apply, before/after insertion, deletion at every route position,
predecessor selection with properties, Undo and draft reload. The panel fixture
checks that a retained finish still offers editing and finalization within the
HUD text limit. Crosshair and command fixtures distinguish confirmed browsing
(including rotated alternatives) from explicit/pending edits, check automatic
append versus area replacement, and retain explicit Edit through save/reload and Undo.

Reopening tests preserve prior-session pending area deletions and confirmed rows,
announce the recovered work, and allow one Undo to the confirmed selection. They
also cover clean rotated alternatives, unchanged explicit Edit, pending append
properties and an unfinished insertion.

The `checkpoint-commands.gsc` fixture in `checkpoint-engine` executes the real
command registry, checkpoint selection, forward/backward alternative cycling,
Undo, confirmation and isolated draft save/reload. It checks explicit `!cpc open`
routing, `!cpc discard <route>` removal with its backup and shared-draft refusal,
help, wrong-prefix and unknown-action rejection, argument counts,
permission/workshop/operation locks, dry run and insertion restrictions, and
`!cpc check`, `!cpc dryrun` and the reply to the old `!cpc test`.
Fixture-only boundaries observe chat replies and the route-opening handoff;
actual player startup, database publication and physical key binds are not exercised.

### Trigger-linked checkpoints

The `checkpoint-trigger.gsc` fixture in `checkpoint-engine` uses `mp_dark`'s real
`enter` teleport triggers and transporter script with a bot. It first shows the
reported failure: the map moves the bot away before a plain area inside the trigger
sees it. It then checks that the linked checkpoint counts the fire once and not after
a load, which triggers can be linked (damage triggers cannot), teleport recognition
by target and by an observed move, automatic linking, `!cp link` and `!cp unlink`,
the draft encoding, the panel line width, map moves allowed only in a dry run, the
dry-run report and `!cpc check`: teleports, missing links, and floors found by a
trace near the teleport destination, with the area raised (floating) and lowered
(under the floor, with the suggested added height). On `mp_qube` it checks that an
unlinked area on a script brush is reported with its link command. It calls the
contact and check functions directly; a scored run, chat output, damage triggers
and a human client are not exercised.

The publication fixture also changes a route with a finished run, an unfinished
run with a save and a spawned test client running it: inserting before the first
checkpoint, removing it and retiring a middle one keep the runs active and the
demo playable, move the saves and the online player to the replacing checkpoint,
and still refuse dropping the finish.

### Engine protocol and upstream regressions

Run `python3 -B dev-tools/tests/run-snapshot-recovery.py` in an initialized
Compose development checkout. The `native-protocol` group compiles current
production functions and headers into temporary 32-bit fixture executables.
It checks stale-packet/snapshot recovery, selective reliable acknowledgements
(including truncated and overflowing lengths), that a map change waits
until players have confirmed the reliable commands sent before it (at most one
second, ignoring bots and connecting players), known quaternion rotations, and matching voice/client layouts across
the engine and plugin headers.
The malformed-length fixture has its own two-second alarm in addition to the
runner's process deadlines. Inputs stay in memory; no packets, game server,
database or game assets are used. These checks do not validate real-client
connectivity, model rendering, plugin behavior or bot weapon selection.

The separate `bot-weapon-selection` fixture uses a real engine and a synthetic
client to verify `switchToWeapon` and `setSpawnWeapon` retain their selections
through subsequent bot movement ticks. Run its catalogue command with `--binary`
and `--scripts` to select an exact candidate engine and deployed-script artifact.

## Integration prerequisites and isolation

Use a [separate test worktree and database](../setup/development.md#separate-test-installations).
Keep its `COMPOSE_PROJECT_NAME` and `DATABASE_VOLUME` set in the shell used for
tests. A separate project name does not isolate an explicitly named external
volume. Database runners resolve the selected project's `db` service and refuse
a missing or ambiguous target. Never select a live gameplay database.

Use synthetic data. Route/shop checks need administrative access for fixture
setup; they roll back or remove their own rows. Other runners create temporary
schemas, accounts or containers. Keep output in ignored `dev-tools/local/`;
raw logs, recordings and database exports remain private.

Build the Compose services needed by the selected runner. Native protocol tests
need the `build` image, but no game server. Engine fixtures need a matching CoD4
binary, licensed game/maps and compiled mod assets. They launch their own server
and do not require a live server restart. Test scripts and native interfaces must
match; see [native/script deployment](../development/native-scripts.md).

Runners start their containers through `dev-tools` Compose with the checkout's
own `dev-tools/.env`, which mounts `SOURCE_ROOT` as `/workspace`. In a worktree
that file must name the worktree: with a copy of the main checkout's file the
containers mount the main checkout, the fixture server cannot find its home
there and stops with "steamclient.so: cannot open shared object file". Engine
fixtures in a worktree also need `cod4x-server` checked out there (a worktree of
the submodule) with a built or copied engine in `cod4x-server/bin`.

The `sql-adapter` and `run-history-175.py` runners accept `--engine PATH` to test
a separate candidate without replacing the deployed executable. The candidate must be inside the
core checkout so the Compose container can read it. A missing or external path
is rejected before any fixture resources are created.

The history-save runner also tests latest-run lookup ownership with real SQL,
and that `!rp` passes over newer empty and archived runs to the newest saved one.
It delays completed replies to verify run changes and overlapping requests, and
occupies native workers to prove obsolete queued lookups are cancelled before
execution. Mode-change and disconnect scenarios call their production cancellation
boundaries; the final restore handoff is observed in the fixture copy. These cases
do not verify client rendering or a physical network disconnect.

The SQL adapter fixture also uploads and downloads a small synthetic clip. It
checks destroyed/reused native IDs, map teardown, malformed payloads and missing
chunks without running the capacity benchmark.

The platform support runner uses the shared isolated GSC runner and accepts
`--binary PATH` (also `--engine PATH`) and `--scripts PATH`. Choose one fixture
variant per run; conflicting flags and invalid prerequisites are rejected before
creating a fixture server. Each run records source and engine hashes privately;
gameplay database callbacks remain disabled.

The aim-teleport runner uses the measured `mp_dark` fixture. Its optional
`--engine PATH` selects an existing candidate inside the checkout; another map
is rejected because the fixture's platform and wall coordinates would be invalid.

The player-name runner accepts `--binary PATH` and `--scripts PATH` and requires
`mp_killhouse`. It creates a separate schema and account, uses synthetic names,
and removes its private configuration afterward. It does not read deployment
credentials or replay old migrations over the current schema. Its record-panel scenarios
hold real SQL replies in the fixture copy and verify obsolete run/instance replies,
superseded checkpoint results, queued cancellation and result cleanup.

The FPS-registration runner uses the stock `mp_killhouse` map by default and
accepts `--binary PATH` and `--scripts PATH`. It runs the actual handshake
with synthetic client IO and reports each assertion; it does not verify a
human client's menu rendering.

The moon movement runner accepts `--binary PATH` and `--scripts PATH` through
the shared GSC harness. It requires `mp_to_the_moon` because its scenarios use
that map's ramps. The report records engine and script hashes, and the fixture
compares native trajectories while isolating account, UI, and database services.
Its reset-trigger scenario sends synthetic contact notifications through the real
map listener and load-request handler. It verifies immediate queueing, no later
load after another player action, and rejection of non-player/dead actors; it
does not test the spatial bounds of the map's reset brushes.

The auto-FPS runner (`run-tutorial-autofps.py`) accepts a candidate engine path inside the checkout,
either as a host path or its `/workspace/...` container path. Its native plugin
checks the composed controller's takeoff, heading, rise, strafe-change, RPG-rise
and clock-reset decisions, weak 333 confirmation, mouse jitter/reversal and
observed cap changes. A bounded synthetic queue checks requested/applied switch
times along a full-Pmove trajectory. A normal-jump impulse followed by full Pmove
must keep 333 well past the apex measured by the engine while speed favors it,
like the same flight without takeoff metadata.
Independent future-Pmove cases check the choice at 48 and 96 ms delivery horizons
under the observed cap.
Independent full `Pmove` grids compare standard FPS across speed, world heading
and wish angle, both at a constant relative strafe angle and with supplied held
or turning mouse input. The fixture precaches its weapon in its own script copy
and rejects unexpected collision contacts. It does not duplicate AutoFPS's
acceleration calculation as an oracle. These are synthetic free-flight checks,
not a recorded-player trajectory or network measurement.

The paired GSC fixture checks mode flags and the native script API; neither
proves that a real client applies the requested
`com_maxfps` value.

The `camera-engine` runner builds its probe from tracked source by default.
The `native-unit` command requires g++ with C++17 and 32-bit development libraries,
but no game assets. The `demo-storage` command uses the Compose build image to
check native storage and script return values without a game server or database.
The shared GSC runner empties the engine callbacks, so the production start-up
(`opencj/events/init.gsc`) and connection steps (`events/playerconnect.gsc`) do
not run. Each fixture calls the `onInit` and `onPlayerConnect` functions of the
modules its code reaches; when a feature makes existing code read another
module's state, add that module's steps to the fixtures that reach it. A script
runtime error about an undefined `level.` or player value is usually such a gap.
Focused GSC commands name their fixture and completion marker;
checkpoint contact uses `mp_futile_fixed`, not the stock map used by the other
focused fixtures. Its synthetic graph cases also exercise the real saved-position
ancestor traversal across rejoined branches, alternative areas and a malformed
cycle, without database writes. Real-player landing cases check expected-successor
priority, fast-contact reservation, coincident-current-area suppression and paused
runs. Only the scoring handoff is observed; these cases do not persist progress.
The save-history native fixture checks invalid inputs, non-player
calls and stale selections without a database. HUD observation wrappers are
installed only in the fixture copy.

The focused `challenge-state.gsc` fixture executes catalogue definitions,
rank boundaries, progress labels and mode-icon selection without a database.
Permanent challenge keys are checked through the produced definitions, so source
formatting and helper layout do not affect that contract.

The scoreboard connection runner exercises the production connection hook in
an otherwise isolated engine callback, then verifies the connecting, joined
and disconnected snapshots. Its shared harness accepts `--binary` and
`--scripts`. The focused `scoreboard-points.gsc` fixture separately checks
stable point ordering and every team split across the supported scroll range.
These VM tests do not verify human-client rendering.

The notification engine group uses the shared GSC runner's `--binary` and
`--scripts` inputs and requires `mp_killhouse`. It copies only schema and routines
from the selected Compose database into a separate disposable MySQL container.
Its synthetic runs exercise exact record categories, preference persistence,
late replies, completion-sound delivery and HUD cleanup for 32 players. Set `OPENCJ_TEST_ASSET_DIR` to a
directory inside the checkout to select an explicit `mod.ff` and `z_opencj.iwd`;
otherwise it uses the installation's compiled assets. Temporary credentials and
containers are removed after success or failure. This engine check does not
establish how the effect looks or sounds in a human game client.

The GeoIP engine fixture exercises atlas selectors, login announcements and
country fallback behavior without a database. It defaults to the complete
working script tree; `--scripts` can select a complete prepared release
containing `opencj/` and `maps/`. Supply matching compiled assets explicitly:

```sh
python3 -B dev-tools/tests/run-geoip-smoke.py --asset-dir COMPILED_MOD_DIR mp_killhouse
```

It snapshots the selected binary and assets, records their hashes with script
hashes, and uses the shared isolated-server cleanup path. This fixture does not
test database GeoIP queries or client rendering.

Build the GeoIP updater image before its database integration test:

```sh
docker build -t opencj-geoip-updater:latest server-db/tools/geoip
python3 -B dev-tools/tests/run-geoip-database.py --image opencj-geoip-updater:latest
```

This uses synthetic input; no MaxMind account or download is needed.
Capacity testing needs two available CPU cores and substantial runtime.
`run-query-capacity.py --cpu-set` can select a different available pair.

Checkpoint editor, migration and command-menu launchers use the shared isolated GSC runner.
Prepared script releases may be read-only; observation hooks modify only the
runner's owned writable copies.
They accept `--binary` and `--scripts` to select the artifacts under review,
validate prerequisites before launch, and retain their actual hashes in private
evidence. Gameplay database callbacks remain disabled in these fixtures.
The route-list fixture records chat messages only in its source copy; it checks
pending/completed labels, throttling and an unavailable database without connecting
to a gameplay database.

Compiled menu checks require actual Unlinker output from the build being reviewed.
They inspect command controls and route geometry, and replay startup commands with
controlled FPS/max-packets values to check registration and repeated startup.
The replay models immediate/deferred commands; it does not run the game client.
The source-only demo-menu check verifies asset registration, response actions and
toolbar geometry. Menu startup, initial overlay output and closing/restoring the
normal menu are exercised by the demo engine fixture through forwarding native
IO observers in its private script copy. Neither check establishes that a human
client renders the fastfile correctly.

## Maintaining the test set

Register new or moved tests in the catalogue in the same change. The checker
compares it with Git's tracked and nonignored test inventory, including component
`test_*.py` files, without importing integration code. Ignored experiments are
not discovered. Keep fixtures with their owning group and shared helpers in
`support`; each executable group needs a maintained command.

Repair still-relevant tests when their setup, schema or interfaces change.
Remove completed one-off comparisons and obsolete acceptance snapshots instead
of retaining broken scripts with an “old” label. Preserve useful compatibility
and regression checks; age or an issue number alone is not a reason to delete
them. Recover historical investigation material through Git or private recovery
records, not through the current test entry point.

Report exactly which groups ran, which inputs/builds they used, and what remains
unverified. Passing a listed command once does not establish that other groups
pass or that future changes preserve the result.

### HUD settings and checkpoint indicators

The catalogue's HUD-settings fixture runs real menu-response handling and native
HUD creation on a synthetic client. It covers marker modes, moving-platform
translation, cancellation of further platform lookups, the 16-marker capacity
and cleanup after the visible set shrinks. Observation hooks forward material,
waypoint and platform-center calls to the real engine methods. This checks
server behavior and selected materials; it does not inspect client rendering.

The HUD-display fixture observes the native command boundary only in its private
script copy. It checks rapid 333/250/125 FPS-overlay changes sent reliably to the
player and followers, follow/spawn/free-spectator refreshes, and suppression of
unchanged values. It does not prove real-client rendering or recovery from packet
loss. FPS classification, history and the existing 200 ms fallback debounce are
unchanged by the overlay transport checks.

### Checkpoint publication

Run `python3 -B dev-tools/tests/run-checkpoint-publication.py` to exercise real GSC
publication against a temporary schema-only copy of the selected database. All
route and player rows are synthetic. The test checks repeated publication,
alternative connections, checkpoint ID and historical-statistics preservation,
rejected requirement/color edits, bounded recovery-name lookup, retirement, and
rollback after a partial write.
Graph loading uses the real database, with fixture-only hooks rejecting each of
its checkpoint and metadata queries in turn. Checks cover retaining the previous
graph and layout epoch, an empty first-load result, and recovery after reads resume.
Known synthetic routes verify their connections, alternative groups, reachable
finishes and step counts independently of the loader traversal. Returned-row
corruption checks reject missing, self-linked and cyclic alternative leaders
without replacing the playable graph or changing stored data.
Finalization checks keep publication, editor closure and run-creation SQL real.
They verify that rejected publication retains the editor, a failed refresh after
commit retains the published rows and allows retry, and successful finalization
creates a fresh run. Normal graph-refresh and gameplay presentation callbacks
are observed; the failed-refresh case enters the real loader. These checks do not
exercise the player's actual spawn or HUD rendering.
The engine account is restricted to that fixture schema. The runner deletes its
schema, account and temporary credential file on exit; logs and draft snapshots
remain under ignored `dev-tools/local/`. Both publication fixtures simulate a lost
reply after a real commit and verify
that retries retain one set of route/checkpoint IDs. This does not exercise a live
player's editor UI, actual network transport failures or concurrent publishers.

The same runner accepts the section-network fixture:

```sh
python3 -B dev-tools/tests/run-checkpoint-publication.py --fixture dev-tools/tests/checkpoint-network.gsc --completion-marker "NETWORK SELFTEST COMPLETE"
```

This exercises shared-section publication, repeated publication, pending-edit
rejection, alternating-manifest recovery, damaged snapshot preservation and a
missing opening. It also drives split, merge, rejoin and rename through real
section files and SQL. Fixture-only hooks observe editor reopening, navigation
and graph-refresh calls; they do not replace the persistence or command logic.
The file-open hook simulates failed approach/manifest writes and checks that the
pending edit remains recoverable. Rename checks distinguish a committed change,
a rollback and an unresolved reply while retaining recovery drafts. A rejected
graph-refresh callback verifies that a committed rename stays saved without
relabeling the still-active graph. These are
simulated failures at those boundaries, not operating-system disk faults.
It uses the same owned schema/account and isolated file tree.

### Finish audio conversion

The portable `audio-converter-unit` group checks channel-preserving resampling,
quiet PCM bytes, silent input, invalid metadata and decoder-handle cleanup using
a synthetic decoder boundary. It does not require libsndfile or source audio.
For an actual MP3 conversion, run the converter with libsndfile and an explicit
`--output-dir` as described in the [audio source guide](../../client-mod/audio-source/README.md).
Compare both resulting WAVs and retain their Pixabay notice when packaging them.

### Bouncer artwork builder

Install `dev-tools/requirements-art.txt` on the Linux build host, then run the
catalogue's `bouncer-art-unit` command. Synthetic DXT1 images and ZIP archives
exercise header/length preservation, selected-entry replacement, failed-build
preservation and source/output aliases. This group does not load game assets or
replace deployed map files. A real rebuild additionally requires the original
IWD and the [artwork procedure](../../client-mod/assets/map-previews/README.md).

### Saves on moving platforms

The save-position fixture also checks the platform a save is loaded relative to,
with real script entities: the saved slot's entity is used only while it is still
the named platform, another entity in that slot is ignored, a deleted platform makes
the save not loadable, a platform spawned again under its name is found, and
clearing the native history forgets remembered platforms. It calls the lookup
directly; standing on a platform, saving and loading through player commands is not
exercised, and unscored saves (number -1) are not tracked.

### End-of-map vote

The focused `end-map-vote.gsc` fixture uses one real engine client. It checks that
a playing player is kept frozen from the start of the vote and a spectator is left
alone, that a player who connects during the vote is shown it, that a ballot counts
only once the player is logged in, and that a vote menu reported as closed is shown
again, at most once per second and not after the vote. Opening a menu and freezing
controls are observed in the fixture's script copy. The compiled menu's own report
that it was closed, and the vote's phases and timing, are not exercised.

### Joining players' menu data

The focused `join-menu-data.gsc` fixture (`join-menu-data` group) uses one real
engine client. It checks that a player who joins before the end-of-map vote is
sent neither the map list page nor the vote's slots, only the vote's phase and
the empty search field, and that the page is sent when the map list opens and the
slots, votes and winning slot when the vote is shown, also to a player who joins
during the vote. The two menus' client cvar writes are observed in the
fixture's script copy. A test client gets no reliable commands, so the
engine's queue, the wait before the connection steps and the compiled menus are
not exercised; a real client's first join is checked with the private headless
client.

### Settings at login

The focused `settings-at-login.gsc` fixture (`settings-at-login` group) lets a new
account's login answer before halfBeat's connection step has run. It checks that
the settings wait, so halfBeat's update function does not stop the server with a
script runtime error, and that they are applied and the login reported once the
connection steps end. The fixture runs halfBeat's step and sets the flag that the
end of `events/playerConnected` sets; the login report is observed in its script
copy. The real connection steps, the database and the client are not exercised.

### Crash guards

The focused `crash-guards.gsc` fixture (`crash-guards` group) calls the production
functions in the states that stopped the server with a script runtime error: a
search key a client names itself (`/inputkey f1`), chat, AFK state, older saves
and commands that name a player while that player is still logging in, a restored
run's older saves after the run was stopped, escaping text without a database
connection, a lone `=` in a teleport trigger's options and two moving platforms
with one name. It also checks that `doNextFrame` waits a real server frame. On
scripts without these guards it stops at the first error. The demo, clip and
movement-key paths that now wait a frame (a test client cannot play demos), the
vote fixes and real clients are not exercised.

### Strafe trainer

`run-strafe-trainer.py` builds `strafe-trainer-engine.cpp` as a plugin and loads it into
an isolated server. For each frame rate, speed, heading and strafe key combination
it runs one real movement command with the trainer on and compares the range the
trainer reports with an independent sweep that holds every wish angle through full
Pmove with real key presses and view angles. It also checks that movement is
identical with the trainer on and off. It does not draw the strip or exercise the
HUD script; how it looks and follows the mouse is checked in game.

### Movement command time limit

`run-usercmd-time.py` builds `usercmd-time-engine.cpp` as a plugin and loads it into
an isolated server with one synthetic client. It checks that a movement command
dated up to five seconds ahead of server time is accepted, that one dated a
millisecond further is refused, and that 200 refusals from one client write a
single log line. It calls the engine's time check directly. It does not send a
movement packet, so it does not prove that `SV_UserMove` applies the check; the
cost of refused commands was measured separately on the development server.

### Movement command defaults

`run-usercmd-default.py` builds `usercmd-default-engine.cpp` as a plugin and loads
it into an isolated server with one synthetic client. The client sends the first
movement command of a packet as a change from a default command; its sprint,
crouch, prone, lean and aim button bits come from the snapshot the client
acknowledged, while the weapon and view angles keep the stock default from the
server's current state. The plugin makes that snapshot and the current state
disagree and passes real movement packets to `SV_UserMove`: an unchanged
command, a command that only presses forward, and two commands in one packet.
It checks that held sprint and crouch arrive held, that a released sprint is not
read as held, that no-delta packets and snapshots the server no longer stores
keep the stock buttons, and that an unchanged weapon and view angle still come
from the current state. The real client's own encoder and network timing are
not covered; those were checked in game with a diagnostic log.

### Map finish handlers

The Blue2 and Descent runners use the shared isolated-server harness and require
their named map assets. Real synthetic clients exercise first and repeated
finish flags; non-player entities are rejected, as are Descent spectators.
Blue2 also triggers all 13 former weapon pickups with a non-player actor to
detect residual player-weapon calls. These checks cover handler state and script
errors, not client presentation or database records. Descent's map script no
longer owns a separate start timer; OpenCJ owns run timing.

### Mapper API

`map-api-boundary` plants map scripts in an isolated server and checks that they
reach only the mapper API: they cannot replace OpenCJ's scripts, refused calls do
nothing and are logged once, OpenCJ's fields stay invisible, the map dvar store is
capped, planted test credentials (database login, `rcon_password`, `g_password`,
`sv_privatepassword`) stay unreadable while a readable control setting shows the probe
works, SQL, file, log, console, Discord, kick, ban and client command calls are refused, a map's own `g_gravity` and `g_speed` reach OpenCJ and are applied to a
player (the isolated server's bots do not move, so the physical effect needs a real
client), and map scripts cannot call OpenCJ's scripts. It also compiles and starts
every example in `dev-tools/tests/mapper-api-examples`. Give `--examples` when the
examples to check are not the checkout's own. See the
[internals reference](../reference/maps/mapper-api-internals.md) for what each rule
protects.

The map runners (`run-map-messages.py`, `run-map-trigger-ownership.py`,
`run-map-script-cleanup.py`) start one isolated server per map. `--jobs N` runs N
maps at once (default 4; each server has its own container and port), and every
map runs even when one fails, so one run lists all failed maps. Their fixtures
compile with OpenCJ's private field names and cannot name the fields map scripts
set, so the runners install `map-field-access.gsc` as `ocj/testaccess.gsc` in the
fixture's copy: a fixture reads a map's field with
`ocj\testAccess::mapField(object, "name")` and sets it with `setMapField`. Add a
field to that file before a fixture uses it.

### Map script stand-ins

The add-map check uses `run-map-script-check.py` to load a new map once and list
everything its scripts miss. Normally the first missing script file or function
stops the load, which hides the rest. The runner starts an isolated server with
`+set opencj_map_script_standins 1`. The engine then links each call that map code
makes into a missing script file, or to a missing function, to an empty stand-in
that returns undefined. It logs one `OPENCJ_SCRIPT_STANDIN` line per map, file and
function, and the map keeps loading. A second load with `developer_script 1`
reports the map's first script runtime error. Give it installed map names or a
candidate `--map-folder` inside the checkout; it installs nothing.

The same load lists what the mapper API refuses: each engine call a map file makes
that does nothing in map scripts (by file, with the reason), each reference to
OpenCJ's own scripts, and the server settings the scripts read but cannot see.
A map is clean only when nothing is missing and nothing is refused.

The setting is off by default and write protected after start-up, so scripts and
rcon cannot change it. Gameplay servers keep it off: a map that runs without its
missing teleporters, kill zones or blockers can play differently from what its
mapper built. Calls from OpenCJ's mod folder, or from scripts named under
`openCJ/`, `ocj/` or `maps/mp/gametypes/`, never get stand-ins.

`script-standins` covers the switch: off keeps the compile error; on gives
stand-ins for a missing file, a missing local function and functions missing
from existing files, over two full loads with each line logged once; OpenCJ's
call keeps its error; a script cannot switch it on. Syntax errors and other
compile errors still stop the load at the first one.

### Stock map globals

Map scripts written for stock game modes loop over `level.players`. The
`stock-map-globals` runner requires mp_toxic and keeps the engine's connect and
disconnect callbacks with OpenCJ's own handlers; in its script copy the handlers
lose only their calls into other components, which need the database-backed
start-up. Synthetic clients connect, leave, reconnect and leave before their
connect handler resumes, and the list is checked after each step. mp_toxic's
original Inter platform script then loops over the list for its 60 idle seconds.
The trigger is fired by notify, so trigger volumes and player touch are not
covered. `developer_script` stays off because mp_toxic runs `maps\mp\_load::main()`
twice, which only a stock assert rejects; script runtime errors still stop the
server.

### Command browser

The command-menu runner exercises registration, settings without a command,
alias ranking, live permissions, list/detail pages and real menu/search
notifications with a synthetic client.
It initializes SQL cancellation constants without connecting to a database.
Its empty-chat check covers dispatch before command-token indexing. Debug teleport
cases exercise real handlers: malformed and overflowing coordinates and invalid
entity indices preserve state, while valid movement marks the run assisted.
These commands require ordinary signed decimal integers, without leading zeros
or a plus sign; this rejects numeric prefixes and overflow before conversion is
used for movement.
The player-teleport cases pass an explicit synthetic target to the production
operation. They verify rejected-spawn completion and ordinary movement, not
fuzzy player-name matching or a full successful login/spawn lifecycle. The fixture
uses the shared runner's engine/source selection, bounded wait and owned-container
cleanup; it does not inspect the client's rendered menu.

### Numeric input boundaries

The native-helper fixture checks that config string indices outside the engine
table are refused instead of stopping the server. It also checks complete signed decimal integers, the signed
32-bit boundaries and finite floating-point input. It rejects numeric prefixes,
whitespace, overflow, underflow and non-finite values. Valid signs, leading
integer zeros and decimal exponents remain supported. Its settings cases call
the production parser to check that rejected numbers cannot bypass setting
limits; no account or database records are used.

### Graphics menu

The graphics-menu fixture sends real menu notifications to a synthetic client.
It checks pending edits, Apply/Cancel, unloaded settings, rejected values,
visibility choices and graphics callback values. A forwarding hook records
client cvar writes; all fixture settings are session-only. This checks server
handling and requested values, not the client's rendered graphics.

### Client video restart

`run-vid-restart.py` builds `vid-restart-engine.cpp` as a plugin and loads it
into an isolated server with one synthetic client. On request from the fixture
script, the plugin passes `vdr` commands to the engine's client command handler,
as a real client's command arrives after `vid_restart`. The fixture checks that
nothing is sent before login, that the Esc menu and the marked client-dvar
settings are sent again with their current values, that settings which change
server state are not run again, and that repeated restarts are combined. It
observes requested client values, not what the client then shows, and it does
not send network packets. An engine without the callback fails the fixture.

### Chat that looks like a command

`run-chat-commands.py` builds `chat-commands-engine.cpp` as a plugin and loads it
into an isolated server with two synthetic clients. On request from the fixture
script, the plugin hands a `say` or `say_team` line to the engine's client command
handler as the game client's chat field sends it (the text as one quoted argument
behind a chat marker character), outside the game frame. Both verbs are checked:
unknown, misspelled and `!`, `$`, `.` or `/` prefixed command words, an unknown
`!vote` action and too many words reach no player, are not stored for other
servers and are not passed to Discord, and the sender gets "Command not found" or
the usage privately; a dead player is told that commands are not available.
A registered command whose name starts with a digit, like the camera's `!3p`,
runs and is hidden too. Ordinary chat, including `...`, `!!!` and `$5`, still
reaches the other player.
What players receive is recorded in the fixture's script copy; no database is
used, so the relay and Discord are checked at the calls that would send to them.
It does not send network packets or show what a real client displays.

### Specular replication across maps

The specular runner accepts a matching engine through --binary and starts its
own minimal game scripts. It verifies a map override, a map restart without an
override, a second map's fractional value, and a return to the default.
It requires all four stages, uses bounded waits and Docker commands, and records
the selected binary and fixture hashes. Cleanup is attempted even if reading the final logs fails. The test checks server values and replicated
configstrings; client rendering still requires an in-game check.

### Measurement tool

The measurement runner uses the shared engine/source selection and defaults to
mp_killhouse. It places a synthetic player above an actual multiplayer spawn,
then checks a real weapon trace, axis distances, rounding, misses, cancellation
and lifecycle cleanup through synthetic death, spawn and disconnect notifications.
No historical experimental binary is needed. The check covers server calculations
and HUD state, not rendered text placement or a physical network disconnect.

### Server browser

The focused server-list fixture checks safe addresses, row decoding, atlas pages
and country selectors, case-insensitive codes, unknown/cleared flags, selection
bounds and Join decisions. Fixture-only hooks observe the client cvar batch and
connect command. It does not run SQL or inspect human-client rendering.
Compiled menu comparison separately verifies all ten flag/fallback pairs.

The focused permission fixture exercises workshop registration, raw console and chat dispatch,
locked and revoked access, public seat status, fall recovery, blocked CPC aliases and internals,
and practice-only runs. Two isolated engine clients exercise the map callbacks. The
optional builder map has its own geometry, ownership and UI integration fixtures.

### Map and route catalogues

The focused map-catalogue fixture checks route deduplication, color decoding,
menu palette selection, labels, bounded overview rows, and failed/empty reads.
Synthetic metadata is combined with real installed-map discovery to verify
ordinary and uber-admin map-pool access. It uses no database and does not test
SQL execution or client menu rendering.

The map-routes runner separately checks refresh ownership with real native SQL
jobs in a disposable schema. Controlled SELECT queries make queued and running
cancellation observable, and a fixture-only wrapper holds a completed reply to
exercise the request-version guard. It checks that obsolete queued reads never
execute, a cancelled running read settles within the fixture deadline, newer
results remain visible, and the pool drains. Running queries retain the native
adapter's SQL/socket limits; cancellation does not interrupt an active MySQL call.
The controlled queries do not verify the production route-selection SQL.

The map-menu fixture exercises the real browser with three installed stock maps,
including page boundaries, case-insensitive search, clearing selection, route
overview state, and obsolete listeners after disconnect or map end. A two-row
fixture page exercises pagination; the normal twenty-row setting is checked
before that override. A forwarding hook records requested client cvar values.
Notifications are synthetic and client rendering is not observed.

### Voting

The focused voting fixture checks map-pool selection, overlapping installed names with
only the longer name in the pool, identical replies for missing and out-of-pool maps,
exact and partial lookup,
uber-admin cooldowns, normal ballot counts, end-vote button validation, vote transfers and the closed voting
phase, the yes votes a map vote (60%, rounded up) and an extension (more than
half) need, a map vote failing as soon as yes cannot reach its target, the
five-minute pause after a failed map vote, the protected first minutes of a map,
the exemptions for a player alone and for uber-admins, and a disconnecting
player's ballot no longer counting. It runs with three test clients
(`sv_maxclients 3`). Synthetic disconnect events test listener cancellation; replacement vote
objects test timer cancellation and ownership after a wait. It uses real engine
entities and installed maps, but does not run a map transition, physically
disconnect a client, render the menu or write to the database.

### Permissions, kicks and bans

`permissions-unit` checks that the [permission table](../reference/permissions.md),
the GSC catalogue, every command registration and the SQL bit numbers agree; it
reads source only. `permissions-sql` bootstraps a disposable database and calls
the grant, ban, unban, mute, unmute and name-reset functions through the gameplay
account, covering every refusal code, the 7-day limits, blank reasons, uber
protection and denied direct writes. For mutes it also checks that a timed mute
reaches other accounts from the same address or game installation, that unmuting
one of them lifts it, and, by rerunning migration 036 on the earlier layout, that
running mutes are carried over. The focused `permission-rules.gsc` fixture checks masks,
duration and reason parsing, target lookup and uber protection with real engine
clients. None of them connects a banned client to the engine connection check.

### Admin unlock

The focused `admin-unlock.gsc` fixture uses two real engine clients. It checks that
loaded and newly granted permissions stay locked, that a locked uber-admin keeps
its protection but cannot issue codes, that the code window's announcement plus
code unlocks, that whatever follows the announcement is never run as a command or
sent as chat (it counts as an attempt also when it cannot be a code),
that a console command with a code is not accepted, that a code never reaches the
engine's command handler or chat, lockouts, the unlock surviving a map change only for the
same account, installation and address, the 12-hour reconnect unlock (same identity
only, once per disconnect, refused when expired, from the future, without a code
or during a lockout, and cleared by !admin lock and by revoking codes), and that
code-shaped words from an account with permissions are kept out of chat. The fake
database answers at once, so a reconnect check that is cancelled while it waits
for the database is not exercised. The database, the CoD4x player ID and the
address are replaced in the fixture's script copy; a reference value checks that
the game hashes a code as the database does. It does not load the compiled menu,
so the code window itself, pasting into it and a real map change are not exercised.
It also tests explicit development opt-in, exact account/installation allowlisting,
unchanged permission masks, production rejection, copied-token rejection, removal
and revocation, and absence of remembered development unlocks.

`admin-codes-sql` bootstraps a disposable database and, through the gameplay
account, checks who may issue a code, its shape and stored hash, per-installation
codes, replacement, lockouts that double, who may revoke codes and denied direct
writes.

### Login tokens and installations

`login-tokens-sql` bootstraps a disposable database, rebuilds the table layout from
before migrations 034 and 035 with synthetic accounts and runs those two migration
files again. It checks that existing accounts still log in, that only hashes are
stored, that an installation already in use counts as known, account creation and
duplicate tokens, and the installation log's results. It reapplies the runtime
permissions after the rerun, as an upgrade does, because replacing a routine drops
its grants. The game's own login and the server log line are not exercised.

### FPS fast frames

`fps-fast-frames.cpp` in `native-unit` feeds synthetic command times through the
production [fast-frame rules](../reference/gameplay/fps-modes.md). A frame-time
matrix runs every frame time from 1 to 60 ms against an independent statement of
the rule (8, 4 and 3 ms are 125/250/333, everything else up to 50 ms is hax): three
frames in the air or on slick ground after 125, 250 or 333 prove exactly that, two
prove nothing, cycled binds, standing at 1000 and loads before the jump hide
nothing, walking counts only 500/1000, standing nothing, hax frames alternating with
125/250/333 frames are caught, and honest clock nudges at 20 and 30 snapshots a
second prove only their category. Further scenarios check that
3 hax frames in a row (1000/500/200/167/142) in any run, also right after cycling
binds, a steady cap below 125 in the air, and too many odd frames (1, 8, 1, 8 ms,
5, 3, 5, 3 ms and similar) are found; that steady 125/250/333, normal switches, a
weak PC at 125, a PC dipping irregularly at 333, clock nudges at 125, 250 and 333
(three within 0.1 s included, and on a fast LAN server), sparse alternation, lag
jumps, repeated times and spawns find nothing new; that standing and walking
frames count only at 500/1000 while moving, while takeoffs, landings, bunny hops
and slick ground count, and that a switch on the ground before a jump is caught in
the air; that a load decides nothing until the next air frame; and that a finding
is reported once until re-armed. `engine-input.cpp` checks that the engine passes
the simulated command time and the player's ground state, looks for slick ground
only when that decides, and calls the script with the right arguments once per
finding. The focused `fps-fast-frames.gsc` fixture checks in the real VM how
findings change 125, mix and hax runs; `fps-settings-prevent.gsc` also
checks that an averaged frame time after a stutter or alt-tab and a reported FPS
change no run. No real game client is used, so actual client frame times, including
honest clock corrections, are not measured.

### Chat limits and retention

The focused `chat-limits.gsc` fixture uses two real engine clients. It checks the
four-line burst, the refill of one line every two seconds, that a long pause restores one
burst only, that `!pm` spends the same allowance, and that the 31st command in a
second is dropped before it reaches chat. For the end-of-map vote it checks that
chat and commands are refused, that only a vote button reaches the engine, that a
queued suicide is dropped and that runs count as paused; the vote menu itself and
its timing are not exercised. Synthetic relay rows check oldest-first
display, the receiving player's ignore list and the next poll's starting row. The
`!mute` and `!unmute` commands are checked against a stand-in database: the request
sent, a refused mute, rejected durations and the session-only mute. With a join
password set, chat still reaches the server's own players but is not stored for
other servers. Outgoing
lines and SQL requests are recorded in the fixture's script copy; it uses no
database, so it checks only that the relay *asks* for the eight newest rows.
It also sends upper- and mixed-case chat commands, and commands from a dead and
from a not-yet-logged-in client, and counts what the dispatcher still passes to
the engine's command handler: chat never, other commands only `mr` and, once
logged in, `score`. The engine handler itself is replaced by a counter, so the
engine's reaction to those commands is not exercised.

`chat-retention-sql` bootstraps a disposable database and, through the gameplay
account, checks that new rows are timestamped, that `pruneChatMessages()` deletes
only rows older than 14 days in bounded batches, that the relay's query returns the
newest eight rows oldest first, and that gameplay cannot delete chat rows directly.
Neither test sends a flood through the network or measures a client's command queue.

### Leaderboard menus

The focused boards fixture executes production row decoding and demo-button
handling with synthetic SQL results. It checks totals, pages, column meanings,
empty versus failed reads, FPS labels, client column values and selected demo IDs. Fixture-only
boundaries supply SQL rows and record playback requests; no database or demo
playback starts. Query-equivalence tests separately execute generated SQL.
Client rendering and physical disconnects are not observed.

### Query comparison fixtures

The query helper reads literal SQL assignments/returns with explicit fixture
bindings. It ignores comments and harmless GSC spacing or string wrapping, and
rejects missing or ambiguous queries and unbound expressions. It is not a GSC
interpreter; engine fixtures separately exercise the real builders.

Board/checkpoint comparisons retain the historical competitive corpus, including
tie ordering and latest-save filtering. Finish-ranking checks run the maintained
current expectations, then compare historical and current queries on 300
repeatable competitive corpora.
The runners require the capacity suite's disposable database/schema; their
fixture tables and output must never be directed at gameplay data.

### Download initialization

The download-cvar smoke test uses the shared isolated-engine preparation and
binary/script selection. It executes the real cvar initializer before any client
connects, verifies systeminfo publication, then repeats the checks after a real
map restart. Both stages are required. Server file/HTTP hosting stays disabled.
An optional cvar-script revision records its resolved commit and file hash for
historical comparisons; it changes only the fixture copy.


### Discord bridge

The portable `discord-socket` group runs the real listener on a private temporary
socket. It checks line framing across split reads, malformed lines, replacing a
game connection and the socket and folder permissions. It also checks event
parsing, text escaping for both directions, the mention allow list and the
configuration parser. It checks the wording of every channel message, that
moderation messages and renames never go to the public channel, map changes
named after a recent vote, map pool changes, and the online/offline messages of
public main servers, which name the server. The
listener reports connects and disconnects, but the 30-second offline delay itself
runs in the Discord client. It needs neither discord.py nor a Discord account, so it
does not exercise the Discord client, a real channel, the compiled engine natives
or the game scripts. The `notifications-engine` group checks which first finishes
and level-ups the game sends, with TAS runs left out.

### Development setup

The `setup-unit` checks exercise generated browser IDs and addresses for local,
DNS, numeric, wildcard and nondefault-port setups, saved automatic selection,
repeat-run preservation, long project IDs and the browser's 64-character address
limit. Network-route lookup is mocked in portable tests. These checks validate
generated configuration; actual database heartbeats require a disposable game
and database installation.

The `setup-unit` group includes development setup checks for Windows identity
and Compose settings, independent project/volume defaults, volume ownership,
configuration preservation, database-before-server ordering, failed schema
checks and restoration of the database's previous running state. Guided setup
checks additionally cover Docker reuse, unsupported host refusal, WSL reboot
handling, published installer metadata, narrow Steam container mounts, login
cache cleanup, incomplete download refusal and asset/notice publication.

A real SteamCMD bootstrap can be exercised with
`development_download.acquire_game(bootstrap_only=True)` from the scripts
directory in a disposable checkout/project. It downloads the verified bootstrap,
runs SteamCMD's self-update and quit without an account, and cleans its container
and volume. This does not prove authenticated game acquisition. A full download
requires an interactive terminal and an authorized Steam account; never put
its password or Steam Guard code in a test fixture or captured setup log.

Docker host installation must be tested on a disposable Windows or Ubuntu host.
Mocked commands do not establish successful WSL/elevation/reboot handling or a
real Docker Desktop installation. Do not exercise host installation on the live
server merely to test the setup script.

For actual setup validation, use a disposable worktree and project as described
in [development setup](../setup/development.md#separate-test-installations).
Run the new setup, verify both services are stopped, then exercise `up`,
`down`, and `restart` with the database initially stopped. Insert a synthetic
marker in that disposable database and verify it survives repeat setup and
down/up. Check that configuration hashes stay unchanged. Also reject an
incomplete migration ledger without starting gameplay. Remove only that test
project's containers, network and explicitly selected volumes afterward.

Verify a selected external usermaps directory is mounted read-only, that a newly
added map file is visible without copying, and that a custom starting map resolves
from that directory. On Windows, additionally verify bind paths containing spaces and
the runtime volume's Linux symlinks. Simulating Windows configuration in Linux
unit tests or running the Windows Compose overlay on Linux is not an actual
Windows/Docker Desktop pass. Neither check establishes a human game connection.
