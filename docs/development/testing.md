# Tests and prerequisites

Run commands from the core root on Linux. Start with the portable checks:

```sh
python3 -B dev-tools/scripts/test.py portable
```

This validates the test catalogue, then runs the explicitly reviewed setup,
discovery, SQL-client, SQL-extraction, name-policy, client-build, console transport, GeoIP and Discord unit tests plus source/asset checks. It requires
Python 3, Git and Bash on Linux, but no Docker, initialized installation, database credentials,
game assets or network access. SQL-client and backup-stream tests use short-lived Python child processes;
Discord uses a temporary Unix socket. Failures,
empty unit suites and skipped unit tests produce a nonzero exit status.

Migration preservation tests also exercise the real 2 GiB free-space reserve.
If `/tmp` is a smaller memory-backed filesystem, as on a small Debian VM, run
with `TMPDIR=/var/tmp` to use disk-backed temporary storage with more than 2 GiB free.
This changes test scratch storage, not the installer's asset staging directory.

The setup tests cover interactive prompt defaults, width, color opt-out and redirected output.
They check resume announcements from saved installation records and quiet progress in plain output.
They verify section numbering for each server in a host plan, single-instance restore and
adding a server that shares a database. Discord settings and the host website have separate headings.
DNS tests exercise website and game names with no resolver cache utility installed.
They check single-key copy examples and the port-change command for IPv4, IPv6 and unknown addresses.
They check Ubuntu/Debian Docker repository selection, security-only
APT policies and required/current/unknown kernel reboot states with mocked host commands.
Recovery checks cover a running release's container-only links, preserved drafts and rejection
of unexpected configuration links. They also check root-versus-sudo hardening defaults and refusal without
administrator login/sudo proof. They also run real Bash processes: the idle timer
is present only in interactive SSH login shells, is not exported to child scripts,
and expires at a prompt after a foreground command finishes. The PTY expiry check
uses the production profile generator with a one-second fixture timer; a separate
check verifies that the configured 60-minute default produces 3600 seconds.
Wizard tests use synthetic source paths and mock network/administration boundaries. They check
development-path derivation, CSV player shutdown guards, confirmed host-key persistence with OpenSSH banner comments,
changed-key refusal, compatibility with explicit known_hosts paths, and read-only source
privilege selection before export. Privilege selection never retries an export operation.
These portable checks do not reload SSH or perform a real network login.

CI uses this same command. A portable pass is not an engine, database,
compiled-client or performance pass.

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
| Setup/configuration/target selection | `setup-unit`, `server-setup`, `setup-recovery` |
| Test registration or launcher | `discovery-unit` |
| Version bump or release note | `release-notes-unit` |
| GeoIP parsing and import | `geoip-unit`, `geoip-database`, `geoip-engine` |
| Private name-policy maintenance | `name-policy-unit` |
| Persistent SQL-client transport and cleanup | `database-client-unit` |
| Fresh schema, permissions or backup | `database-bootstrap`, `database-volume` |
| Player permissions, kicks and bans | `permissions-unit`, `permissions-sql`, `focused-gsc` |
| Admin unlock and admin codes | `permissions-unit`, `admin-codes-sql`, `focused-gsc` |
| Login tokens, account creation or the installation log | `login-tokens-sql` |
| Chat limits, command budget or chat retention | `focused-gsc`, `chat-retention-sql` |
| Nightly run pruning (abandoned and empty runs) or its settings | `setup-unit`, `run-pruning-sql` |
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
| Menus or notification artwork | `compiled-menus`, `demo-menu-source`, `notification-assets` |
| Query growth or capacity | `capacity` |
| Shared route-catalogue refresh ownership | `map-routes`, `focused-gsc` |
| Tutorial mode, automatic FPS or landing targets | `tutorial-mode` |
| Old school mode, its checkpoint allowance or per-player jump height | `old-school`, `checkpoint-engine` |
| TAS mode, `!tas` or TAS auto | `tas-mode`, `notification-sql`, `notifications-engine` |
| FPS mode detection or fast frames | `native-unit`, `focused-gsc` |
| Discord bridge | `discord-socket` |
| Website generator | `web-unit` |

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
permission/workshop/operation locks, test mode and insertion restrictions.
Fixture-only boundaries observe chat replies and the route-opening handoff;
actual player startup, database publication and physical key binds are not exercised.

### Engine protocol and upstream regressions

Run `python3 -B dev-tools/tests/run-snapshot-recovery.py` in an initialized
Compose development checkout. The `native-protocol` group compiles current
production functions and headers into temporary 32-bit fixture executables.
It checks stale-packet/snapshot recovery, selective reliable acknowledgements
(including truncated and overflowing lengths), known quaternion rotations,
and matching voice/client layouts across the engine and plugin headers.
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
match; see [native/script deployment](../operations/native-scripts.md).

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

The tutorial auto-FPS runner accepts a candidate engine path inside the checkout,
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
client renders the fastfile correctly. The recording trace tool accepts an explicit export or a synthetic
database run/clip; it is a diagnostic, not a standard regression suite.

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

### Hidden map pictures

Install `dev-tools/requirements-art.txt` on the Linux build host, then run the
catalogue's `map-pictures-unit` command. Synthetic DXT1, DXT5 and RGB textures
check that a question mark keeps each original header and length. Synthetic map
folders check that only listed pictures are replaced, under their own names, that
the map's IWD stays unchanged, that another map version is refused without
touching earlier output, that rebuilds are byte-identical and that invalid list
entries are rejected. The group does not load game assets or start a game; whether
the game shows the override is checked in game, as the
[add-map skill](../../.agents/skills/add-opencj-map/references/explicit-pictures.md) describes.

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

### Movement command time limit

`run-usercmd-time.py` builds `usercmd-time-engine.cpp` as a plugin and loads it into
an isolated server with one synthetic client. It checks that a movement command
dated up to five seconds ahead of server time is accepted, that one dated a
millisecond further is refused, and that 200 refusals from one client write a
single log line. It calls the engine's time check directly. It does not send a
movement packet, so it does not prove that `SV_UserMove` applies the check; the
cost of refused commands was measured separately on the development server.

### Map finish handlers

The Blue2 and Descent runners use the shared isolated-server harness and require
their named map assets. Real synthetic clients exercise first and repeated
finish flags; non-player entities are rejected, as are Descent spectators.
Blue2 also triggers all 13 former weapon pickups with a non-player actor to
detect residual player-weapon calls. These checks cover handler state and script
errors, not client presentation or database records. Descent's map script no
longer owns a separate start timer; OpenCJ owns run timing.

### Command browser

The command-menu runner exercises registration, alias ranking, live permissions,
list/detail pages and real menu/search notifications with a synthetic client.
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
Ordinary chat, including `...`, `!!!` and `$5`, still reaches the other player.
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
production [fast-frame rules](../reference/gameplay/fps-modes.md). It checks that
3 hax frames in a row in a 125 run, 500/1000 frames in a row and a clean step from
a steady cap to 142/167/200 are found; that steady 125/250/333, normal switches, a
weak PC at 125, a weak or stuttering PC at 333, clock nudges at 125 and 333 (three
within 0.1 s included), alternating frames, lag jumps, repeated times and spawns
find nothing new; and that
a finding is reported once until re-armed. `engine-input.cpp` checks that the
engine measures the simulated command time and calls the script with the right
arguments once per finding. The focused `fps-fast-frames.gsc` fixture checks in
the real VM how findings change 125, mix, hax and tutorial runs. No real game
client is used, so actual client frame times, including honest clock corrections,
are not measured.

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
current expectations, including tutorial exclusions, then compare historical and
current queries on 300 repeatable competitive corpora. Tutorial rows are excluded
from historical equivalence because the frozen queries predate that feature.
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
public main servers, which name the server. The setup suite checks that a private
server has no active bridge, that applying public access enables its saved bridge,
and that an interrupted repair of an older private installation can resume. The
watchdog and `opencj status` do not report a silenced private bridge as down. The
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

### Release installer

The `server-setup` group launches actual independent installations using the
single-script setup implementation. Supply licensed game and compiled mod asset
directories explicitly. It builds images in Docker, uses separate volumes,
networks, ports and synthetic data, and checks actual game-protocol replies.
It covers repeat-run process/data preservation, rejected bootstrap/DDL and unsafe
gameplay privileges, independent
and shared databases, real SSH forwarding with disposable keys, and a synthetic
optional website project. It removes only resources it created; cleanup failure
makes the run fail. Evidence stays under ignored `dev-tools/local/`.

It does not install Docker onto the host, configure a real rented VM, exercise
Claude's not-yet-supplied website or connect a human game client. The portable
setup tests additionally exercise rejected inputs, archive traversal/special
files, missing/checksummed downloads, secret boundaries and edited-file
preservation. They do not establish live network behavior.

## Operational setup and migration checks

Run `server-setup` as root only on a disposable Ubuntu 24.04 or Debian 13 host. It creates
restricted Linux service accounts as well as isolated Docker resources; running
it against an administrator's workstation does not prove fresh-host provisioning.
The `setup-unit` group (including `test_operations_setup.py`: off-site retention,
download modes, HTTPS routing, prompts, shared assets, firewall rules, crash alerts
and map validation) covers account-scoped backup receiver SSH configuration and repeat setup, transfer checksums, runtime retry preservation,
accepted-database replacement refusal, player guards, topology dependencies,
website grant boundaries and backup stream/retention limits. Migration reader tests cover
export membership, cutover receipt checks and repeat confirmation, bounded source lock contention, vault commands and private export downloads, scoped SSH configuration and rollback, saved-plan
conversion, agent ownership and recovery of a database started for an offline source export. Prompt checks exercise the SteamCMD-to-source handoff at narrow
terminal widths and execute the displayed multiline command against a synthetic argument recorder.

For a fresh-host acceptance exercise, use `sudo opencj install --plan PRIVATE_PLAN`
on a disposable Ubuntu VM without Docker. Supply a synthetic migration source and
select main, an independent acceptance copy, a clean map-test database and the
actual website. Check table inventories, runtime hashes, restricted Linux/SQL
accounts, HTTP generation, repeat preservation and configured systemd timers.
Exercise an interrupted unaccepted import separately, then rerun without `--plan`.
Only after synthetic migration passes should an explicitly authorized production
rehearsal export real data; its source must resume with the captured map and
original database write settings. Keep all exports and evidence private and remove
only owned fixture resources. These checks are not a 32-player soak or human
in-game validation.

## Setup recovery and Steam acquisition

`setup-unit` includes deferred configuration, unknown console status, older migration
prefixes, damaged gzip input, interrupted asset publication, shared-writer fencing,
Steam download completion/privacy and receiver mount refusal. `test_release_groups.py`
covers `upgrade NAME` with mixed releases: only the named database group is fenced and
upgraded, the `opencj` link and host jobs stay unchanged, a plain upgrade leaves a
group staged by another checkout alone, and commands, `install` and `add-server` from
the wrong checkout are refused before they change anything. These are offline
checks with synthetic files and mocked administrative commands.

On a disposable Ubuntu 24.04 or Debian 13 host, after building a reviewed release image and
supplying licensed game/client assets, run:

```sh
sudo python3 -B dev-tools/tests/run-setup-recovery.py --disposable-host \
  --game-dir GAME_DIR --mod-dir MOD_DIR --image RELEASE_IMAGE
```

This runs real Docker/MySQL configuration, restore and refresh paths with two games
sharing one synthetic database and a separate snapshot source. It upgrades only the
snapshot source's database group first and checks that the shared pair keeps its
release, containers and records, that the `opencj` link and watchdog unit stay as they
were, and that commands for the older pair are refused. It also interrupts
an upgrade after file replacement, resumes it with a synthetic next migration, rebuilds a
newer commit of the same release while restoring its map, verifies separate
runtime grants and fills a temporary 1 GiB receiver filesystem as an unprivileged
user. Only operator answers and the already-completed image build are substituted.
It creates and removes fixture users, containers, volumes and a systemd mount unit;
it changes the disposable host's `opencj` command link. Never run it on a live host.
Private results stay under the fixture's ignored `dev-tools/local/` directory.

SteamCMD needs a separate authenticated test: choose `steamcmd` as fresh game assets,
sign in only through the terminal, and verify an actual server using the resulting
assets. `steam_assets.py --instance-dir INSTANCE_DIR --image RELEASE_IMAGE
--bootstrap-only` checks official downloads, non-root SteamCMD startup and self-update
without a Steam account. It cannot prove account licensing, a complete game download,
master-list registration or a real player's authentication. The full flow removes
Steam login/cache state after successful asset publication.

## Agent instructions and skills

Run `python3 -B dev-tools/scripts/test.py portable agent-skills-unit` for shared
Codex/Claude discovery, canonical metadata and local Claude imports. The checks
use temporary synthetic skill directories and the current repository; they need
Python and Linux symlink support, with no network or application services.
They verify configuration integrity, not model compliance or gameplay.

`agent-loaders-windows` runs `dev-tools/tests/test_agent_loaders.ps1` under
Windows PowerShell 5.1 or later. It creates an owned temporary home, verifies
identical loaders for every entry of a two-skill catalogue, full original
preservation, removal of legacy duplicates,
repeat installation and rejected traversal input, then injects a move failure
to verify rollback. It removes only its temporary home; no real agent settings
or SSH connection are used. In an SSH-only administrative workspace, read the
test and installer into memory and pass the installer as `-InstallerScript`.
See [agent configuration](agents.md) for the maintained installation procedure.

## Fresh game files during migration

`setup-unit` covers the fresh SteamCMD choice, maps-only export validation,
source-selection retry rejection, base-file preservation and download failure
before source maintenance.

Run `sudo python3 -B dev-tools/tests/run-fresh-game-migration.py --game-dir GAME_DIR
--mod-dir MOD_DIR --map MAP_NAME` on Linux with Docker, rsync and the explicitly
supplied licensed files. It starts two network-isolated MySQL 8.0 containers
with synthetic data and copies one real map/mod package into owned staging.
It verifies the database snapshot/restore, independent subsequent writes,
unchanged fresh base files, map/draft transfer, repeated import preservation and
refusal to overwrite a newer editor draft. Containers, volumes, copied files
and credentials are removed; a private result remains under `dev-tools/local`.

This exercises resume after game-file publication. It does not repeat interactive
Steam authentication/download, source-server cutover or in-game acceptance. Use
the existing SteamCMD and server-setup/recovery scenarios for those boundaries.


## Encrypted recovery export

The `setup-unit` group includes offline file selection, archive/path boundaries,
hidden password prompts, noninteractive/deferred handoffs, retry preservation,
bounded subprocess failures and database-state restoration. These tests mock
external encryption/administration and do not establish cryptographic correctness.

Run `sudo python3 -B dev-tools/tests/run-encrypted-recovery.py` on Linux with Docker
Compose, a cached `mysql:8.0` image, GnuPG, gzip and rsync. It generates a disposable
installation with synthetic secrets, website credentials and checkpoint drafts.
Root is required to reproduce production secret-file ownership. Only its database service starts; no licensed game assets, game engine, host
service or live installation is used. An internal Docker network and distinct
volume isolate the fixture. A second, network-isolated MySQL container restores
the decrypted dump and checks rows, a view and a stored procedure.

It also generates a protected automatic-backup key, removes that private key from
the installation, and executes the nightly dump with no password prompt. It checks
legacy gzip conversion, repeat key preservation, public-key import for unattended
setup, rejection of private-key inputs, encrypted local rsync transport, receiver
retention and restoration of the received ciphertext with the offline key. SSH
authentication is not exercised by this local transport fixture. The portable
`setup-unit` checks cover missing/replaced recipients, plaintext-upload refusal,
failed dumps, interrupted conversion and stream time/space/size limits.

The integration checks actual GnuPG encryption/decryption, rejection of wrong
passwords and modified ciphertext, file permissions, exact recovered files,
existing-export preservation, independent later SQL writes and restoration of an
on-demand database's stopped state. It removes its containers, network, volumes,
credentials and generated files, retaining only a private result under
`dev-tools/local/`. It does not test a rented-host rebuild, user password-manager
integration, or real gameplay; these remain operator acceptance steps.


### Protected fast downloads

`python3 -B dev-tools/tests/run_fast_downloads.py --tomcrypt-library /path/to/pinned-engine/lib/libtomcrypt.a`
compiles the production native signer and runs an isolated nginx service on a
loopback port. Supply the 32-bit library produced by the pinned engine build;
Linux, gcc multilib and Docker Compose are required. It checks the native HMAC
against Python, HTTP byte ranges, invalid/expired/wrong-IP tickets, path restrictions,
32 simultaneous synthetic transfers, readiness failure on key mismatch, and rotation.
Owned containers, networks and temporary files are removed on success or failure.
This proves the native/HTTP contract, not real client download UX or internet throughput.
