# Development setup

Use the separate development setup for Windows or Linux. It builds the Linux
engine in Docker and prepares a private local database. OpenCJ has no host
service, scheduled task or automatic restart policy; you control it with
`dev.py`. For an operational server, use the [server installer](server.md).

## Prerequisites

- An x86_64 Windows or Linux machine, Git and Python 3.10 or later on PATH.
- Docker Engine with Compose v2.20 or later on Linux, or
  [Docker Desktop with Linux containers](https://docs.docker.com/desktop/setup/install/windows-install/)
  on Windows. Start Docker before running setup. Setup checks these dependencies;
  it does not install host packages or change system services.
- A complete core checkout. Setup initializes only a missing pinned
  `cod4x-server` submodule and preserves an existing engine checkout and changes.
  Do not initialize optional nested engine submodules with `--recursive`.
- Licensed CoD4 assets: `main/`, `zone/`, matching CoD4x support IWDs and
  **Linux** Steam bridge libraries, including `steamclient.so`. A Windows game
  installation alone does not supply those Linux libraries. Supply the authorized
  server assets separately; setup does not download proprietary game files.
- Matching compiled OpenCJ `mod.ff` and IWD files. Windows CoD4 Mod Tools remains
  a separate prerequisite for rebuilding client fastfiles.

Keep checkout shell scripts as LF (the repository attributes specify this).
The container provides the 32-bit compiler and MySQL client; neither needs to be
installed on the host. Only the game port is published, on loopback by default.

## Prepare once

From the core root, on Windows PowerShell:

```powershell
python dev-tools/scripts/setup-dev.py --game-dir "D:/Games/CoD4-server" --mod-dir "D:/Games/OpenCJ-assets"
```

On Linux:

```sh
python3 dev-tools/scripts/setup-dev.py --game-dir "$GAME_DIR" --mod-dir "$MOD_DIR"
```

If omitted, `--mod-dir` defaults to `GAME_DIR/mods/opencj`. The initial map is
`mp_killhouse`; select another installed map with `--map`. Use `--port` to change
the default 28961 and `--bind-ip` to publish on a LAN/VPN address.

Setup creates ignored `dev-tools/.env` and
`dev-tools/local/runtime/mods/opencj/opencj-dev.cfg`, with generated credentials.
Keep both files. It builds the images and missing engine, prepares a dedicated
database volume, and initializes an empty owned schema with every numbered
migration and the gameplay permission policy. It creates no player data.

When setup finishes, a database that was stopped is stopped again. A running
database stays running; the game server is not started or restarted by setup.
Rerunning without arguments preserves configuration, credentials and data,
checks the migration ledger and builds a missing engine. Existing engine output
is kept; use `dev.py build` after source changes. Setup arguments apply only to
a fresh installation; edit the private configuration for later changes.

An existing volume without this checkout/project's ownership label is only
verified, never bootstrapped. A partial or outdated schema fails with its data
preserved: use the documented migration/recovery procedure instead of retrying
destructive initialization.

On Windows, runtime files and Linux symlinks live in a project-specific Docker
volume. The server reads the editable host configuration on each start.
Source and asset directories remain bind mounts. The development containers
use container UID 0 on Windows to write the Linux volume; no Windows
administrator account or OpenCJ service is created.

## Daily commands

Run from `dev-tools`, using `python3` on Linux or `python` on Windows:

| Command | Effect |
| --- | --- |
| `python dev.py up` | Starts the database, waits for health, verifies migrations, then starts the server. |
| `python dev.py down` | Stops/removes this project's containers and network, preserving volumes and data. |
| `python dev.py restart` | Starts/checks the database before recreating the game server. |
| `python dev.py build` | Stops the game server and clean-builds the native engine; run `up` afterward. |
| `python dev.py status` | Shows running and stopped containers without starting anything. |
| `python dev.py logs` | Follows the server log; Ctrl+C stops following. |
| `python dev.py check` | Checks Compose configuration and the running database's tables/routines. |
| `python dev.py db-shell` | Opens a shell using the gameplay database account. |

Connect your game client to `127.0.0.1:28961` for the defaults. For a remote
client, select a reachable bind address and handle your own firewall settings.
No automatic backups or schema upgrades are performed. Ordinary `down` retains
the database and Windows runtime volume; do not use `down --volumes` or remove
volumes to stop development. See [database safety](../operations/database.md).

For an existing development checkout, run `scripts/setup-dev.py` once to build
the database-tools image before using the updated lifecycle commands.
The lower-level `dev.py init` remains available for configuration-only setup.

## Separate test installations

Use a separate source worktree, project, database volume and port. Set
`COMPOSE_PROJECT_NAME` before first setup; the generated `.env` records it and
defaults `DATABASE_VOLUME` to `PROJECT_database`.

Linux:

```sh
COMPOSE_PROJECT_NAME=opencj-test python3 dev-tools/scripts/setup-dev.py --game-dir "$GAME_DIR" --mod-dir "$MOD_DIR" --port 28962
```

Windows PowerShell:

```powershell
$env:COMPOSE_PROJECT_NAME = "opencj-test"
python dev-tools/scripts/setup-dev.py --game-dir "D:/Games/CoD4-server" --mod-dir "D:/Games/OpenCJ-assets" --port 28962
Remove-Item Env:COMPOSE_PROJECT_NAME
```

For later commands the saved settings are sufficient. Shell environment values
override `.env`; clear stale project/volume overrides before switching checkouts.
Changing only the project on an older installation does not change its
explicitly named external database volume. Never point disposable tests at
a live volume.

## Existing databases and verification

Back up first, stop writers and use `server-db/tools/migrate.py status` and the
[database upgrade procedure](../operations/database.md). The supported
`adopt-020` operation recognizes only its specific historical schema.

Portable setup tests cover generated Windows settings and failure/preservation
behavior. Docker integration on Linux is separate from end-to-end Docker
Desktop validation. A successful container start is not proof of a human client
connection, map compatibility or a Windows Mod Tools build. See the
[test guide](../development/testing.md) for the checks and their limits.
